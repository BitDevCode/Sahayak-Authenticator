package io.github.bitdevcode.sahayak

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey

/**
 * Pure JVM unit tests for `BackoffMacManager`:
 * 1. `sentinelAlias` determinism, prefix formatting, SHA-256 hex length, and isolation from the
 *    biometric key namespace (`KeystoreBiometricManager.KEY_ALIAS_PREFIX`).
 * 2. `computeMac` / `verifyMac` constant-time verification and rejection of wrong lengths or
 *    tampered payloads/MACs.
 * 3. `getClockSnapshot` clamping and fallback when reading `BOOT_COUNT` throws `SecurityException`.
 */
class BackoffMacManagerTest {
    private fun generateTestHmacKey(): SecretKey =
        KeyGenerator.getInstance("HmacSHA256").apply { init(256) }.generateKey()

    @Test
    fun sentinelAliasIsDeterministicPrefixedSha256AndNamespaceIsolated() {
        val aliasA1 = BackoffMacManager.sentinelAlias("vault-primary-uuid")
        val aliasA2 = BackoffMacManager.sentinelAlias("vault-primary-uuid")
        val aliasB = BackoffMacManager.sentinelAlias("vault-secondary-uuid")

        assertEquals(aliasA1, aliasA2)
        assertNotEquals(aliasA1, aliasB)
        assertTrue(aliasA1.startsWith(BackoffMacManager.SENTINEL_PREFIX))
        assertFalse(aliasA1.startsWith(KeystoreBiometricManager.KEY_ALIAS_PREFIX))

        val suffix = aliasA1.removePrefix(BackoffMacManager.SENTINEL_PREFIX)
        assertEquals(64, suffix.length)
        assertTrue(Regex("^[0-9a-f]{64}$").matches(suffix))
    }

    @Test
    fun verifyMacAcceptsValidTagAndRejectsWrongLengthOrTamperedInputs() {
        val key = generateTestHmacKey()
        val manager = BackoffMacManager(
            bootCountProvider = { 1 },
            elapsedRealtimeProvider = { 10_000L },
            currentTimeMillisProvider = { 1_765_000_000_000L },
            hmacKeyProvider = { key },
            hasSentinelStore = { false },
            registerSentinelStore = {},
        )

        val payload = """{"vault_id":"v1","failed_attempts":3}""".toByteArray(Charsets.UTF_8)
        val mac = manager.computeMac(payload)
        assertEquals(32, mac.size)
        assertTrue(manager.verifyMac(payload, mac))

        // Reject malformed MAC lengths immediately.
        assertFalse(manager.verifyMac(payload, ByteArray(0)))
        assertFalse(manager.verifyMac(payload, mac.copyOf(31)))
        assertFalse(manager.verifyMac(payload, mac + byteArrayOf(0x00)))

        // Reject 1-bit flipped MAC.
        val flippedMac = mac.copyOf().also { it[0] = (it[0].toInt() xor 0x01).toByte() }
        assertFalse(manager.verifyMac(payload, flippedMac))

        // Reject tampered payload.
        val tamperedPayload = payload.copyOf().also { it[it.lastIndex] = (it[it.lastIndex].toInt() xor 0x01).toByte() }
        assertFalse(manager.verifyMac(tamperedPayload, mac))
    }

    @Test
    fun getClockSnapshotClampsNegativeValuesAndFallsBackOnSecurityException() {
        val key = generateTestHmacKey()

        val normalManager = BackoffMacManager(
            bootCountProvider = { 7 },
            elapsedRealtimeProvider = { 45_123L },
            currentTimeMillisProvider = { 1_765_000_123_999L },
            hmacKeyProvider = { key },
            hasSentinelStore = { false },
            registerSentinelStore = {},
        )
        assertArrayEquals(
            longArrayOf(7L, 45_123L, 1_765_000_123L),
            normalManager.getClockSnapshot(),
        )

        val clampedManager = BackoffMacManager(
            bootCountProvider = { -4 },
            elapsedRealtimeProvider = { -99L },
            currentTimeMillisProvider = { 1_765_000_500_000L },
            hmacKeyProvider = { key },
            hasSentinelStore = { false },
            registerSentinelStore = {},
        )
        assertArrayEquals(
            longArrayOf(0L, 0L, 1_765_000_500L),
            clampedManager.getClockSnapshot(),
        )

        val restrictedManager = BackoffMacManager(
            bootCountProvider = { throw SecurityException("BOOT_COUNT access denied") },
            elapsedRealtimeProvider = { 88_000L },
            currentTimeMillisProvider = { 1_765_000_900_000L },
            hmacKeyProvider = { key },
            hasSentinelStore = { false },
            registerSentinelStore = {},
        )
        assertArrayEquals(
            longArrayOf(0L, 88_000L, 1_765_000_900L),
            restrictedManager.getClockSnapshot(),
        )
    }

    @Test
    fun vaultSentinelOperationsDelegateUsingDerivedAlias() {
        val key = generateTestHmacKey()
        val storedSentinels = mutableSetOf<String>()
        val manager = BackoffMacManager(
            bootCountProvider = { 1 },
            elapsedRealtimeProvider = { 1_000L },
            currentTimeMillisProvider = { 1_765_000_000_000L },
            hmacKeyProvider = { key },
            hasSentinelStore = { alias -> storedSentinels.contains(alias) },
            registerSentinelStore = { alias -> storedSentinels.add(alias) },
        )

        assertFalse(manager.hasVaultSentinel("vault-alpha"))
        manager.registerVaultSentinel("vault-alpha")
        assertTrue(manager.hasVaultSentinel("vault-alpha"))
        assertFalse(manager.hasVaultSentinel("vault-beta"))
        assertTrue(storedSentinels.contains(BackoffMacManager.sentinelAlias("vault-alpha")))
    }
}
