package io.github.bitdevcode.sahayak

import android.security.keystore.KeyPermanentlyInvalidatedException
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.ProviderException
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Pure JVM unit tests for `KeystoreBiometricManager` verifying:
 * 1. StrongBox-to-TEE fallback when `KeyGenerator.generateKey()` fails.
 * 2. StrongBox-to-TEE fallback when `Cipher.init()` fails (deleting the broken StrongBox key first).
 * 3. `KeyPermanentlyInvalidatedException` detection, automatic Keystore alias deletion, and
 *    `"key_invalidated"` fallback code.
 * 4. Deterministic `Arrays.fill(0)` wiping of plaintext `bio_slot_secret` after enrollment and unlock.
 * 5. Stale alias cleanup on replacement and `deleteBiometricKey`.
 */
class KeystoreBiometricManagerTest {
    private class InMemoryKeystoreBackend(
        var strongBoxSupported: Boolean = true,
        var failStrongBoxKeyGen: Boolean = false,
        var failStrongBoxCipherInit: Boolean = false,
        var throwInvalidatedOnDecryptInit: Boolean = false,
    ) : KeystoreCipherBackend {
        val keys = linkedMapOf<String, SecretKey>()
        val deletedAliases = mutableListOf<String>()
        private val strongBoxAliases = mutableSetOf<String>()

        override fun supportsStrongBox(): Boolean = strongBoxSupported

        override fun generateAesGcmKey(alias: String, useStrongBox: Boolean): SecretKey {
            if (useStrongBox && failStrongBoxKeyGen) {
                throw ProviderException("Simulated StrongBox keygen failure")
            }
            val keyGen = KeyGenerator.getInstance("AES").apply { init(256) }
            val key = keyGen.generateKey()
            keys[alias] = key
            if (useStrongBox) {
                strongBoxAliases.add(alias)
            } else {
                strongBoxAliases.remove(alias)
            }
            return key
        }

        override fun loadKey(alias: String): SecretKey? = keys[alias]

        override fun initEncryptCipher(secretKey: SecretKey): Cipher {
            val isStrongBoxKey = keys.entries.any { (alias, k) ->
                k === secretKey && strongBoxAliases.contains(alias)
            }
            if (isStrongBoxKey && failStrongBoxCipherInit) {
                throw ProviderException("Simulated StrongBox Cipher.init failure")
            }
            val iv = ByteArray(12) { index -> (0xA0 + index).toByte() }
            return Cipher.getInstance("AES/GCM/NoPadding").apply {
                init(Cipher.ENCRYPT_MODE, secretKey, GCMParameterSpec(128, iv))
            }
        }

        override fun initDecryptCipher(secretKey: SecretKey, ivBytes: ByteArray): Cipher {
            if (throwInvalidatedOnDecryptInit) {
                throw KeyPermanentlyInvalidatedException("Simulated new fingerprint enrollment")
            }
            return Cipher.getInstance("AES/GCM/NoPadding").apply {
                init(Cipher.DECRYPT_MODE, secretKey, GCMParameterSpec(128, ivBytes))
            }
        }

        override fun deleteKey(alias: String) {
            deletedAliases.add(alias)
            keys.remove(alias)
            strongBoxAliases.remove(alias)
        }
    }

    private class FakePromptGateway(
        var capability: BiometricCapability = BiometricCapability.AVAILABLE,
        var failAuthCode: Int? = null,
    ) : BiometricPromptGateway {
        override fun getBiometricCapability(): BiometricCapability = capability

        override fun authenticate(
            title: String,
            subtitle: String,
            negativeButtonText: String,
            cipher: Cipher,
            onSuccess: (Cipher) -> Unit,
            onError: (errorCode: Int, message: String) -> Unit,
        ) {
            val err = failAuthCode
            if (err != null) {
                onError(err, "Simulated biometric error")
            } else {
                onSuccess(cipher)
            }
        }
    }

    private class FakeRustBioBridge : RustBioBridge {
        var header: BiometricSlotHeaderJni? = null
        var throwOnReadHeader: Boolean = false
        var enrollStatus: Int = RustBioJni.STATUS_OK
        var unlockStatus: Int = RustBioJni.STATUS_OK
        var capturedEnrolledSecretRef: ByteArray? = null
        var capturedEnrolledSecretCopy: ByteArray? = null
        var capturedUnlockedSecretRef: ByteArray? = null
        var capturedUnlockedSecretCopy: ByteArray? = null

        override fun initAndroidRuntime(backoffManager: BackoffMacManager): Int = RustBioJni.STATUS_OK

        override fun readBiometricSlotHeader(vaultPath: String): BiometricSlotHeaderJni? {
            if (throwOnReadHeader) {
                throw RuntimeException("Simulated JNI header read failure")
            }
            return header
        }

        override fun enrollBiometricSlot(
            vaultPath: String,
            keyAlias: String,
            securityLevel: String,
            ivBytes: ByteArray,
            wrappedBioSecretBytes: ByteArray,
            plaintextBioSecretBytes: ByteArray,
            nowUnixS: Long,
        ): Int {
            capturedEnrolledSecretRef = plaintextBioSecretBytes
            capturedEnrolledSecretCopy = plaintextBioSecretBytes.copyOf()
            if (enrollStatus == RustBioJni.STATUS_OK) {
                header = BiometricSlotHeaderJni(
                    keyAlias = keyAlias,
                    securityLevel = securityLevel,
                    ivBytes = ivBytes.copyOf(),
                    wrappedBioSecretBytes = wrappedBioSecretBytes.copyOf(),
                )
            }
            return enrollStatus
        }

        override fun unlockWithBiometricSecret(
            vaultPath: String,
            backoffPath: String,
            plaintextBioSecretBytes: ByteArray,
        ): Int {
            capturedUnlockedSecretRef = plaintextBioSecretBytes
            capturedUnlockedSecretCopy = plaintextBioSecretBytes.copyOf()
            return unlockStatus
        }
    }

    @Test
    fun strongBoxKeyGenFailureFallsBackCleanlyToTee() {
        val backend = InMemoryKeystoreBackend(
            strongBoxSupported = true,
            failStrongBoxKeyGen = true,
        )
        val manager = KeystoreBiometricManager(
            keystoreBackend = backend,
            promptGateway = FakePromptGateway(),
            rustBioBridge = FakeRustBioBridge(),
        )

        val prepared = manager.prepareEncryptCipherWithFallback("sahayak_bio_v1_test_keygen")
        assertEquals(KeystoreBiometricManager.SECURITY_LEVEL_TEE, prepared.securityLevel)
        assertTrue(backend.deletedAliases.contains("sahayak_bio_v1_test_keygen"))
        assertNotNull(backend.keys["sahayak_bio_v1_test_keygen"])
    }

    @Test
    fun strongBoxCipherInitFailureDeletesFailedKeyAndFallsBackToTee() {
        val backend = InMemoryKeystoreBackend(
            strongBoxSupported = true,
            failStrongBoxKeyGen = false,
            failStrongBoxCipherInit = true,
        )
        val manager = KeystoreBiometricManager(
            keystoreBackend = backend,
            promptGateway = FakePromptGateway(),
            rustBioBridge = FakeRustBioBridge(),
        )

        val prepared = manager.prepareEncryptCipherWithFallback("sahayak_bio_v1_test_cipher_init")
        assertEquals(KeystoreBiometricManager.SECURITY_LEVEL_TEE, prepared.securityLevel)
        assertTrue(
            "Failed StrongBox key alias must be deleted before TEE regeneration",
            backend.deletedAliases.contains("sahayak_bio_v1_test_cipher_init"),
        )
        assertNotNull(backend.keys["sahayak_bio_v1_test_cipher_init"])
    }

    @Test
    fun enrollAndUnlockRoundTripWipesPlaintextBioSecretBuffersInFinally() {
        val backend = InMemoryKeystoreBackend(strongBoxSupported = true)
        val bridge = FakeRustBioBridge()
        val manager = KeystoreBiometricManager(
            keystoreBackend = backend,
            promptGateway = FakePromptGateway(),
            rustBioBridge = bridge,
            aliasGenerator = { "sahayak_bio_v1_roundtrip" },
        )

        var enrollResult: BiometricOperationResult? = null
        manager.enableBiometricUnlock(
            vaultPath = "/tmp/vault.sahayak",
            nowUnixS = 1_765_000_000L,
            promptTitle = "Enable",
            promptSubtitle = "Subtitle",
            negativeButtonText = "Cancel",
        ) { enrollResult = it }

        assertEquals(
            BiometricOperationResult.Success(KeystoreBiometricManager.SECURITY_LEVEL_STRONGBOX),
            enrollResult,
        )
        val enrolledRef = requireNotNull(bridge.capturedEnrolledSecretRef)
        val enrolledCopy = requireNotNull(bridge.capturedEnrolledSecretCopy)
        assertEquals(32, enrolledCopy.size)
        assertTrue(
            "Plaintext bioSecret array must be zeroized in finally after enrollment",
            enrolledRef.all { it == 0.toByte() },
        )

        var unlockResult: BiometricOperationResult? = null
        manager.unlockWithBiometrics(
            vaultPath = "/tmp/vault.sahayak",
            backoffPath = "/tmp/backoff_state.json",
            promptTitle = "Unlock",
            promptSubtitle = "Subtitle",
            negativeButtonText = "Password",
        ) { unlockResult = it }

        assertEquals(
            BiometricOperationResult.Success(KeystoreBiometricManager.SECURITY_LEVEL_STRONGBOX),
            unlockResult,
        )
        val unlockedRef = requireNotNull(bridge.capturedUnlockedSecretRef)
        val unlockedCopy = requireNotNull(bridge.capturedUnlockedSecretCopy)
        assertArrayEquals(enrolledCopy, unlockedCopy)
        assertTrue(
            "Plaintext bioSecret array must be zeroized in finally after unlock",
            unlockedRef.all { it == 0.toByte() },
        )
    }

    @Test
    fun permanentlyInvalidatedKeyDeletesAliasAndReturnsKeyInvalidatedCode() {
        val backend = InMemoryKeystoreBackend(strongBoxSupported = false)
        val bridge = FakeRustBioBridge()
        val manager = KeystoreBiometricManager(
            keystoreBackend = backend,
            promptGateway = FakePromptGateway(),
            rustBioBridge = bridge,
            aliasGenerator = { "sahayak_bio_v1_invalidated" },
        )

        manager.enableBiometricUnlock(
            vaultPath = "/tmp/vault.sahayak",
            nowUnixS = 1_765_000_000L,
            promptTitle = "Enable",
            promptSubtitle = "Subtitle",
            negativeButtonText = "Cancel",
        ) {}

        // Simulate new fingerprint enrollment invalidating the Keystore key.
        backend.throwInvalidatedOnDecryptInit = true

        var unlockResult: BiometricOperationResult? = null
        manager.unlockWithBiometrics(
            vaultPath = "/tmp/vault.sahayak",
            backoffPath = "/tmp/backoff_state.json",
            promptTitle = "Unlock",
            promptSubtitle = "Subtitle",
            negativeButtonText = "Password",
        ) { unlockResult = it }

        val failure = unlockResult as? BiometricOperationResult.Failure
        assertNotNull(failure)
        assertEquals(KeystoreBiometricManager.CODE_KEY_INVALIDATED, failure?.code)
        assertFalse(
            "Invalidated Keystore alias must be removed automatically",
            backend.keys.containsKey("sahayak_bio_v1_invalidated"),
        )
        assertTrue(backend.deletedAliases.contains("sahayak_bio_v1_invalidated"))
    }

    @Test
    fun deleteBiometricKeyAndCleanupStaleAliasRemoveKeystoreEntries() {
        val backend = InMemoryKeystoreBackend(strongBoxSupported = false)
        val bridge = FakeRustBioBridge()
        val manager = KeystoreBiometricManager(
            keystoreBackend = backend,
            promptGateway = FakePromptGateway(),
            rustBioBridge = bridge,
            aliasGenerator = { "sahayak_bio_v1_cleanup" },
        )

        manager.enableBiometricUnlock(
            vaultPath = "/tmp/vault.sahayak",
            nowUnixS = 1_765_000_000L,
            promptTitle = "Enable",
            promptSubtitle = "Subtitle",
            negativeButtonText = "Cancel",
        ) {}

        assertEquals("sahayak_bio_v1_cleanup", manager.readActiveBiometricAlias("/tmp/vault.sahayak"))
        assertTrue(manager.deleteBiometricKey("/tmp/vault.sahayak"))
        assertFalse(backend.keys.containsKey("sahayak_bio_v1_cleanup"))

        backend.generateAesGcmKey("sahayak_bio_v1_stale_replace", useStrongBox = false)
        assertTrue(manager.cleanupStaleAlias("sahayak_bio_v1_stale_replace"))
        assertFalse(backend.keys.containsKey("sahayak_bio_v1_stale_replace"))
    }

    @Test
    fun cleanupStaleAliasRejectsNonBiometricNamespaces() {
        val backend = InMemoryKeystoreBackend(strongBoxSupported = false)
        backend.generateAesGcmKey(BackoffMacManager.BACKOFF_MAC_ALIAS, useStrongBox = false)
        backend.generateAesGcmKey("sahayak_vault_sentinel_abc", useStrongBox = false)

        val manager = KeystoreBiometricManager(
            keystoreBackend = backend,
            promptGateway = FakePromptGateway(),
            rustBioBridge = FakeRustBioBridge(),
        )

        assertFalse(manager.cleanupStaleAlias(BackoffMacManager.BACKOFF_MAC_ALIAS))
        assertFalse(manager.cleanupStaleAlias("sahayak_vault_sentinel_abc"))
        assertFalse(manager.cleanupStaleAlias(""))
        assertFalse(manager.cleanupStaleAlias("unrelated_alias"))

        assertTrue(backend.deletedAliases.isEmpty())
        assertTrue(backend.keys.containsKey(BackoffMacManager.BACKOFF_MAC_ALIAS))
        assertTrue(backend.keys.containsKey("sahayak_vault_sentinel_abc"))
    }

    @Test
    fun captureAndCommitStaleBiometricCleanupDeletesCapturedKeyOnce() {
        val backend = InMemoryKeystoreBackend(strongBoxSupported = false)
        val bridge = FakeRustBioBridge()
        val manager = KeystoreBiometricManager(
            keystoreBackend = backend,
            promptGateway = FakePromptGateway(),
            rustBioBridge = bridge,
            aliasGenerator = { "sahayak_bio_v1_old_vault" },
        )

        manager.enableBiometricUnlock(
            vaultPath = "/tmp/vault.sahayak",
            nowUnixS = 1_765_000_000L,
            promptTitle = "Enable",
            promptSubtitle = "Subtitle",
            negativeButtonText = "Cancel",
        ) {}

        assertTrue(manager.captureActiveBiometricAliasForCleanup("/tmp/vault.sahayak"))
        assertTrue(backend.keys.containsKey("sahayak_bio_v1_old_vault"))

        assertTrue(manager.commitStaleBiometricCleanup(deleteCaptured = true))
        assertFalse(backend.keys.containsKey("sahayak_bio_v1_old_vault"))
        assertTrue(backend.deletedAliases.contains("sahayak_bio_v1_old_vault"))

        // Cache must be cleared after commit so a second commit is a no-op.
        assertFalse(manager.commitStaleBiometricCleanup(deleteCaptured = true))
    }

    @Test
    fun captureAndCommitStaleBiometricCleanupFalsePreservesKeyAndClearsCache() {
        val backend = InMemoryKeystoreBackend(strongBoxSupported = false)
        val bridge = FakeRustBioBridge()
        val manager = KeystoreBiometricManager(
            keystoreBackend = backend,
            promptGateway = FakePromptGateway(),
            rustBioBridge = bridge,
            aliasGenerator = { "sahayak_bio_v1_preserved" },
        )

        manager.enableBiometricUnlock(
            vaultPath = "/tmp/vault.sahayak",
            nowUnixS = 1_765_000_000L,
            promptTitle = "Enable",
            promptSubtitle = "Subtitle",
            negativeButtonText = "Cancel",
        ) {}

        assertTrue(manager.captureActiveBiometricAliasForCleanup("/tmp/vault.sahayak"))
        assertFalse(manager.commitStaleBiometricCleanup(deleteCaptured = false))
        assertTrue(backend.keys.containsKey("sahayak_bio_v1_preserved"))
        assertFalse(backend.deletedAliases.contains("sahayak_bio_v1_preserved"))

        // Subsequent commit(true) must not delete the preserved key because the cache was cleared.
        assertFalse(manager.commitStaleBiometricCleanup(deleteCaptured = true))
        assertTrue(backend.keys.containsKey("sahayak_bio_v1_preserved"))
    }

    @Test
    fun unlockWithBiometricsHandlesNullAndThrowingSlotHeaderGracefully() {
        val backend = InMemoryKeystoreBackend(strongBoxSupported = false)
        val bridge = FakeRustBioBridge()
        val manager = KeystoreBiometricManager(
            keystoreBackend = backend,
            promptGateway = FakePromptGateway(),
            rustBioBridge = bridge,
        )

        var nullHeaderResult: BiometricOperationResult? = null
        manager.unlockWithBiometrics(
            vaultPath = "/tmp/vault.sahayak",
            backoffPath = "/tmp/backoff_state.json",
            promptTitle = "Unlock",
            promptSubtitle = "Subtitle",
            negativeButtonText = "Password",
        ) { nullHeaderResult = it }

        val nullFailure = nullHeaderResult as? BiometricOperationResult.Failure
        assertNotNull(nullFailure)
        assertEquals(KeystoreBiometricManager.CODE_BIOMETRIC_UNAVAILABLE, nullFailure?.code)

        bridge.throwOnReadHeader = true
        var throwingHeaderResult: BiometricOperationResult? = null
        manager.unlockWithBiometrics(
            vaultPath = "/tmp/vault.sahayak",
            backoffPath = "/tmp/backoff_state.json",
            promptTitle = "Unlock",
            promptSubtitle = "Subtitle",
            negativeButtonText = "Password",
        ) { throwingHeaderResult = it }

        val throwingFailure = throwingHeaderResult as? BiometricOperationResult.Failure
        assertNotNull(throwingFailure)
        assertEquals(KeystoreBiometricManager.CODE_BIOMETRIC_UNAVAILABLE, throwingFailure?.code)
        assertFalse(manager.deleteBiometricKey("/tmp/vault.sahayak"))
        assertFalse(manager.captureActiveBiometricAliasForCleanup("/tmp/vault.sahayak"))
    }
}
