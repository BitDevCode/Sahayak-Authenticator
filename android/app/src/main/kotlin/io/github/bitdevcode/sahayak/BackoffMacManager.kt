package io.github.bitdevcode.sahayak

import android.content.Context
import android.os.SystemClock
import android.provider.Settings
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.nio.charset.StandardCharsets
import java.security.KeyStore
import java.security.MessageDigest
import javax.crypto.KeyGenerator
import javax.crypto.Mac
import javax.crypto.SecretKey

/**
 * Hardware-backed Android Keystore integrity & monotonic clock provider invoked from Rust
 * (`AndroidBackoffIntegrityProvider`) over JNI to authenticate `backoff_state.json`.
 *
 * Security properties:
 * - Uses a non-exportable `HmacSHA256` key in `AndroidKeyStore` with `userAuthenticationRequired = false`
 *   so failed unlock attempts can be verified and recorded while the vault is locked.
 * - Constant-time MAC verification via `MessageDigest.isEqual`.
 * - Tracks initialized `vault_id` sentinels in `AndroidKeyStore` so deleting `backoff_state.json`
 *   on disk triggers tamper escalation in Rust instead of silently resetting failed attempts.
 */
class BackoffMacManager(
    private val context: Context,
) {
    private val keyStoreLock = Any()

    /**
     * Returns `[bootCount, elapsedRealtimeMs, wallEpochS]` for Rust's hybrid monotonic/wall clock.
     *
     * Invoked directly from Rust via JNI signature `()[J`.
     */
    fun getClockSnapshot(): LongArray {
        val bootCount = try {
            Settings.Global.getInt(context.contentResolver, Settings.Global.BOOT_COUNT, 0)
                .coerceAtLeast(0)
                .toLong()
        } catch (_: SecurityException) {
            0L
        }
        val elapsedRealtimeMs = SystemClock.elapsedRealtime().coerceAtLeast(0L)
        val wallEpochS = System.currentTimeMillis() / 1000L
        return longArrayOf(bootCount, elapsedRealtimeMs, wallEpochS)
    }

    /**
     * Computes a 32-byte `HmacSHA256` authentication tag over `payload`.
     *
     * Invoked directly from Rust via JNI signature `([B)[B`.
     */
    fun computeMac(payload: ByteArray): ByteArray {
        val key = getOrCreateHmacKey()
        val mac = Mac.getInstance(HMAC_ALGORITHM)
        mac.init(key)
        return mac.doFinal(payload)
    }

    /**
     * Verifies `expectedMac` against `payload` in constant time.
     *
     * Invoked directly from Rust via JNI signature `([B[B)Z`.
     */
    fun verifyMac(payload: ByteArray, expectedMac: ByteArray): Boolean {
        if (expectedMac.size != HMAC_SHA256_BYTES) {
            return false
        }
        val computed = computeMac(payload)
        return MessageDigest.isEqual(computed, expectedMac)
    }

    /**
     * Returns `true` if a hardware-backed sentinel key exists for `vaultId`.
     *
     * Invoked directly from Rust via JNI signature `(Ljava/lang/String;)Z`.
     */
    fun hasVaultSentinel(vaultId: String): Boolean {
        val alias = sentinelAlias(vaultId)
        synchronized(keyStoreLock) {
            val ks = loadAndroidKeyStore()
            return ks.containsAlias(alias)
        }
    }

    /**
     * Registers a non-exportable sentinel key in `AndroidKeyStore` for `vaultId`.
     *
     * Invoked directly from Rust via JNI signature `(Ljava/lang/String;)V`.
     */
    fun registerVaultSentinel(vaultId: String) {
        val alias = sentinelAlias(vaultId)
        synchronized(keyStoreLock) {
            val ks = loadAndroidKeyStore()
            if (ks.containsAlias(alias)) {
                return
            }
            val spec = KeyGenParameterSpec.Builder(
                alias,
                KeyProperties.PURPOSE_SIGN,
            )
                .setKeySize(256)
                .setUserAuthenticationRequired(false)
                .build()
            val keyGenerator = KeyGenerator.getInstance(HMAC_ALGORITHM, ANDROID_KEYSTORE)
            keyGenerator.init(spec)
            keyGenerator.generateKey()
        }
    }

    private fun getOrCreateHmacKey(): SecretKey {
        synchronized(keyStoreLock) {
            val ks = loadAndroidKeyStore()
            val existing = ks.getKey(BACKOFF_MAC_ALIAS, null) as? SecretKey
            if (existing != null) {
                return existing
            }
            val spec = KeyGenParameterSpec.Builder(
                BACKOFF_MAC_ALIAS,
                KeyProperties.PURPOSE_SIGN or KeyProperties.PURPOSE_VERIFY,
            )
                .setKeySize(256)
                .setUserAuthenticationRequired(false)
                .build()
            val keyGenerator = KeyGenerator.getInstance(HMAC_ALGORITHM, ANDROID_KEYSTORE)
            keyGenerator.init(spec)
            return keyGenerator.generateKey()
        }
    }

    private fun loadAndroidKeyStore(): KeyStore =
        KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }

    companion object {
        private const val ANDROID_KEYSTORE = "AndroidKeyStore"
        private const val BACKOFF_MAC_ALIAS = "sahayak_backoff_mac_v1"
        private const val SENTINEL_PREFIX = "sahayak_vault_sentinel_"
        private const val HMAC_ALGORITHM = KeyProperties.KEY_ALGORITHM_HMAC_SHA256
        private const val HMAC_SHA256_BYTES = 32

        internal fun sentinelAlias(vaultId: String): String {
            val digest = MessageDigest.getInstance("SHA-256")
                .digest(vaultId.toByteArray(StandardCharsets.UTF_8))
            val hex = buildString(digest.size * 2) {
                for (b in digest) {
                    append(String.format("%02x", b))
                }
            }
            return "$SENTINEL_PREFIX$hex"
        }
    }
}
