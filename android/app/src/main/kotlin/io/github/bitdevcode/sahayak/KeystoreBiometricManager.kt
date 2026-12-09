package io.github.bitdevcode.sahayak

import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import android.security.keystore.StrongBoxUnavailableException
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import androidx.fragment.app.FragmentActivity
import java.security.KeyStore
import java.security.ProviderException
import java.security.SecureRandom
import java.util.Arrays
import java.util.UUID
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Capability reported to Flutter for Settings and Lock screen affordances.
 */
enum class BiometricCapability(val wireValue: String) {
    AVAILABLE("available"),
    NONE_ENROLLED("none_enrolled"),
    UNAVAILABLE("unavailable"),
}

/**
 * Outcome of biometric enrollment or unlock operations returned over MethodChannel.
 *
 * Notice: NEVER carries plaintext keys, IVs, or wrapped biometric secrets back to Dart.
 */
sealed class BiometricOperationResult {
    data class Success(val securityLevel: String? = null) : BiometricOperationResult()

    data class Failure(
        val code: String,
        val message: String,
    ) : BiometricOperationResult()
}

/**
 * Result of preparing a hardware-backed AES-256-GCM encryption cipher (StrongBox or TEE fallback).
 */
data class PreparedEncryptCipher(
    val keyAlias: String,
    val securityLevel: String,
    val cipher: Cipher,
)

/**
 * Hardware Keystore + Cipher abstraction allowing pure JVM unit tests to verify StrongBox-to-TEE
 * fallback on both key generation and `Cipher.init()`, plus `KeyPermanentlyInvalidatedException` cleanup.
 */
interface KeystoreCipherBackend {
    fun supportsStrongBox(): Boolean

    fun generateAesGcmKey(alias: String, useStrongBox: Boolean): SecretKey

    fun loadKey(alias: String): SecretKey?

    fun initEncryptCipher(secretKey: SecretKey): Cipher

    fun initDecryptCipher(secretKey: SecretKey, ivBytes: ByteArray): Cipher

    fun deleteKey(alias: String)
}

/**
 * Abstraction over AndroidX `BiometricPrompt` + `BiometricManager` for deterministic JVM testing.
 */
interface BiometricPromptGateway {
    fun getBiometricCapability(): BiometricCapability

    fun authenticate(
        title: String,
        subtitle: String,
        negativeButtonText: String,
        cipher: Cipher,
        onSuccess: (Cipher) -> Unit,
        onError: (errorCode: Int, message: String) -> Unit,
    )
}

/**
 * Production Android Keystore AES-256-GCM implementation with `BIOMETRIC_STRONG` gating
 * and mandatory `setInvalidatedByBiometricEnrollment(true)`.
 */
class AndroidKeystoreCipherBackend(
    private val context: Context,
) : KeystoreCipherBackend {
    override fun supportsStrongBox(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.P &&
            context.packageManager.hasSystemFeature(PackageManager.FEATURE_STRONGBOX_KEYSTORE)

    override fun generateAesGcmKey(alias: String, useStrongBox: Boolean): SecretKey {
        val builder = KeyGenParameterSpec.Builder(
            alias,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(AES_KEY_BITS)
            .setUserAuthenticationRequired(true)
            .setInvalidatedByBiometricEnrollment(true)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            builder.setUserAuthenticationParameters(
                0,
                KeyProperties.AUTH_BIOMETRIC_STRONG,
            )
        } else {
            @Suppress("DEPRECATION")
            builder.setUserAuthenticationValidityDurationSeconds(-1)
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            builder.setIsStrongBoxBacked(useStrongBox)
        }

        val keyGenerator = KeyGenerator.getInstance(
            KeyProperties.KEY_ALGORITHM_AES,
            ANDROID_KEYSTORE,
        )
        keyGenerator.init(builder.build())
        return keyGenerator.generateKey()
    }

    override fun loadKey(alias: String): SecretKey? {
        val ks = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
        return ks.getKey(alias, null) as? SecretKey
    }

    override fun initEncryptCipher(secretKey: SecretKey): Cipher {
        val cipher = Cipher.getInstance(AES_GCM_TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, secretKey)
        return cipher
    }

    override fun initDecryptCipher(secretKey: SecretKey, ivBytes: ByteArray): Cipher {
        val cipher = Cipher.getInstance(AES_GCM_TRANSFORMATION)
        cipher.init(Cipher.DECRYPT_MODE, secretKey, GCMParameterSpec(GCM_TAG_BITS, ivBytes))
        return cipher
    }

    override fun deleteKey(alias: String) {
        val ks = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
        if (ks.containsAlias(alias)) {
            ks.deleteEntry(alias)
        }
    }

    companion object {
        private const val ANDROID_KEYSTORE = "AndroidKeyStore"
        private const val AES_GCM_TRANSFORMATION = "AES/GCM/NoPadding"
        private const val AES_KEY_BITS = 256
        private const val GCM_TAG_BITS = 128
    }
}

/**
 * Production AndroidX `BiometricPrompt` gateway enforcing Class 3 (`BIOMETRIC_STRONG`) only.
 */
class AndroidBiometricPromptGateway(
    private val activity: FragmentActivity,
) : BiometricPromptGateway {
    override fun getBiometricCapability(): BiometricCapability {
        val manager = BiometricManager.from(activity.applicationContext)
        return when (manager.canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_STRONG)) {
            BiometricManager.BIOMETRIC_SUCCESS -> BiometricCapability.AVAILABLE
            BiometricManager.BIOMETRIC_ERROR_NONE_ENROLLED -> BiometricCapability.NONE_ENROLLED
            else -> BiometricCapability.UNAVAILABLE
        }
    }

    override fun authenticate(
        title: String,
        subtitle: String,
        negativeButtonText: String,
        cipher: Cipher,
        onSuccess: (Cipher) -> Unit,
        onError: (errorCode: Int, message: String) -> Unit,
    ) {
        val executor = ContextCompat.getMainExecutor(activity)
        val prompt = BiometricPrompt(
            activity,
            executor,
            object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                    val authedCipher = result.cryptoObject?.cipher
                    if (authedCipher != null) {
                        onSuccess(authedCipher)
                    } else {
                        onError(-1, "Hardware crypto object missing after biometric authentication")
                    }
                }

                override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                    onError(errorCode, errString.toString())
                }
            },
        )
        val promptInfo = BiometricPrompt.PromptInfo.Builder()
            .setTitle(title)
            .setSubtitle(subtitle)
            .setNegativeButtonText(negativeButtonText)
            .setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_STRONG)
            .build()
        prompt.authenticate(promptInfo, BiometricPrompt.CryptoObject(cipher))
    }
}

/**
 * Orchestrates hardware-backed biometric enrollment, unlock, invalidation cleanup, and StrongBox
 * fallback while keeping plaintext `bio_slot_secret` and slot metadata strictly out of Dart memory.
 */
class KeystoreBiometricManager(
    private val keystoreBackend: KeystoreCipherBackend,
    private val promptGateway: BiometricPromptGateway,
    private val rustBioBridge: RustBioBridge = RustBioJni,
    private val secureRandom: SecureRandom = SecureRandom(),
    private val aliasGenerator: () -> String = { "$KEY_ALIAS_PREFIX${UUID.randomUUID()}" },
) {
    private val staleAliasLock = Any()
    private var pendingStaleBiometricAlias: String? = null

    fun getBiometricCapability(): BiometricCapability = promptGateway.getBiometricCapability()

    /**
     * Generates an AES-256-GCM key and initializes an encryption `Cipher`, wrapping BOTH
     * `generateAesGcmKey()` AND `initEncryptCipher()` in StrongBox-to-TEE fallback.
     */
    internal fun prepareEncryptCipherWithFallback(alias: String): PreparedEncryptCipher {
        if (keystoreBackend.supportsStrongBox()) {
            try {
                val strongBoxKey = keystoreBackend.generateAesGcmKey(alias, useStrongBox = true)
                val strongBoxCipher = keystoreBackend.initEncryptCipher(strongBoxKey)
                return PreparedEncryptCipher(
                    keyAlias = alias,
                    securityLevel = SECURITY_LEVEL_STRONGBOX,
                    cipher = strongBoxCipher,
                )
            } catch (ex: Exception) {
                if (!isStrongBoxFallbackException(ex)) {
                    runCatching { keystoreBackend.deleteKey(alias) }
                    throw ex
                }
                // Delete any partially created StrongBox key before regenerating in TEE.
                runCatching { keystoreBackend.deleteKey(alias) }
            }
        }

        val teeKey = keystoreBackend.generateAesGcmKey(alias, useStrongBox = false)
        val teeCipher = keystoreBackend.initEncryptCipher(teeKey)
        return PreparedEncryptCipher(
            keyAlias = alias,
            securityLevel = SECURITY_LEVEL_TEE,
            cipher = teeCipher,
        )
    }

    /**
     * Enrolls or replaces the biometric unlock slot for an already-unlocked vault.
     *
     * On authentication success, generates a fresh 32-byte `bio_slot_secret`, wraps it with
     * the authenticated hardware cipher, passes `(iv, wrapped, plaintext)` directly to Rust over JNI,
     * and deterministically wipes `bio_slot_secret` in `finally`.
     */
    fun enableBiometricUnlock(
        vaultPath: String,
        nowUnixS: Long,
        promptTitle: String,
        promptSubtitle: String,
        negativeButtonText: String,
        onComplete: (BiometricOperationResult) -> Unit,
    ) {
        if (promptGateway.getBiometricCapability() != BiometricCapability.AVAILABLE) {
            onComplete(
                BiometricOperationResult.Failure(
                    code = CODE_BIOMETRIC_UNAVAILABLE,
                    message = "Strong biometric authentication is not available on this device",
                ),
            )
            return
        }

        val previousAlias = readBiometricSlotHeaderSafely(vaultPath)?.keyAlias

        val newAlias = aliasGenerator()
        val prepared = try {
            prepareEncryptCipherWithFallback(newAlias)
        } catch (ex: Exception) {
            onComplete(
                BiometricOperationResult.Failure(
                    code = CODE_KEYSTORE_ERROR,
                    message = "Failed to initialize hardware biometric key: ${ex.javaClass.simpleName}",
                ),
            )
            return
        }

        promptGateway.authenticate(
            title = promptTitle,
            subtitle = promptSubtitle,
            negativeButtonText = negativeButtonText,
            cipher = prepared.cipher,
            onSuccess = { authedCipher ->
                val bioSecret = ByteArray(BIO_SECRET_BYTES)
                try {
                    secureRandom.nextBytes(bioSecret)
                    val wrappedBioSecret = authedCipher.doFinal(bioSecret)
                    val ivBytes = authedCipher.iv
                    if (ivBytes == null || ivBytes.size != GCM_IV_BYTES) {
                        runCatching { keystoreBackend.deleteKey(prepared.keyAlias) }
                        onComplete(
                            BiometricOperationResult.Failure(
                                code = CODE_KEYSTORE_ERROR,
                                message = "Unexpected AES-GCM IV length from Android Keystore",
                            ),
                        )
                        return@authenticate
                    }

                    val status = rustBioBridge.enrollBiometricSlot(
                        vaultPath = vaultPath,
                        keyAlias = prepared.keyAlias,
                        securityLevel = prepared.securityLevel,
                        ivBytes = ivBytes,
                        wrappedBioSecretBytes = wrappedBioSecret,
                        plaintextBioSecretBytes = bioSecret,
                        nowUnixS = nowUnixS,
                    )
                    if (status == RustBioJni.STATUS_OK) {
                        if (
                            previousAlias != null &&
                            previousAlias != prepared.keyAlias &&
                            previousAlias.startsWith(KEY_ALIAS_PREFIX)
                        ) {
                            runCatching { keystoreBackend.deleteKey(previousAlias) }
                        }
                        onComplete(BiometricOperationResult.Success(prepared.securityLevel))
                    } else {
                        runCatching { keystoreBackend.deleteKey(prepared.keyAlias) }
                        onComplete(mapJniFailure(status))
                    }
                } catch (ex: Exception) {
                    runCatching { keystoreBackend.deleteKey(prepared.keyAlias) }
                    onComplete(
                        BiometricOperationResult.Failure(
                            code = CODE_KEYSTORE_ERROR,
                            message = "Biometric enrollment encryption failed: ${ex.javaClass.simpleName}",
                        ),
                    )
                } finally {
                    Arrays.fill(bioSecret, 0.toByte())
                }
            },
            onError = { errorCode, message ->
                runCatching { keystoreBackend.deleteKey(prepared.keyAlias) }
                val code = if (isUserCancelCode(errorCode)) CODE_USER_CANCELLED else CODE_AUTH_ERROR
                onComplete(BiometricOperationResult.Failure(code = code, message = message))
            },
        )
    }

    /**
     * Unlocks an existing vault using biometrics by reading slot metadata directly from Rust,
     * decrypting `wrapped_bio_secret` via `BiometricPrompt`, passing `bio_slot_secret` to Rust
     * over JNI, and zeroizing the Kotlin byte buffer in `finally`.
     */
    fun unlockWithBiometrics(
        vaultPath: String,
        backoffPath: String,
        promptTitle: String,
        promptSubtitle: String,
        negativeButtonText: String,
        onComplete: (BiometricOperationResult) -> Unit,
    ) {
        if (promptGateway.getBiometricCapability() != BiometricCapability.AVAILABLE) {
            onComplete(
                BiometricOperationResult.Failure(
                    code = CODE_BIOMETRIC_UNAVAILABLE,
                    message = "Strong biometric authentication is not available on this device",
                ),
            )
            return
        }

        val header = readBiometricSlotHeaderSafely(vaultPath)
        if (header == null) {
            onComplete(
                BiometricOperationResult.Failure(
                    code = CODE_BIOMETRIC_UNAVAILABLE,
                    message = "Biometric unlock is not enabled for this vault",
                ),
            )
            return
        }

        val secretKey = try {
            keystoreBackend.loadKey(header.keyAlias)
        } catch (ex: Exception) {
            onComplete(
                BiometricOperationResult.Failure(
                    code = CODE_KEYSTORE_ERROR,
                    message = "Failed to load biometric key: ${ex.javaClass.simpleName}",
                ),
            )
            return
        }

        if (secretKey == null) {
            onComplete(
                BiometricOperationResult.Failure(
                    code = CODE_KEY_INVALIDATED,
                    message = "Biometric key is missing; please unlock with your master password",
                ),
            )
            return
        }

        val decryptCipher = try {
            keystoreBackend.initDecryptCipher(secretKey, header.ivBytes)
        } catch (_: KeyPermanentlyInvalidatedException) {
            if (header.keyAlias.startsWith(KEY_ALIAS_PREFIX)) {
                runCatching { keystoreBackend.deleteKey(header.keyAlias) }
            }
            onComplete(
                BiometricOperationResult.Failure(
                    code = CODE_KEY_INVALIDATED,
                    message = "Device biometrics changed; unlock with your master password to re-enable biometrics",
                ),
            )
            return
        } catch (ex: Exception) {
            onComplete(
                BiometricOperationResult.Failure(
                    code = CODE_KEYSTORE_ERROR,
                    message = "Failed to initialize biometric decrypt cipher: ${ex.javaClass.simpleName}",
                ),
            )
            return
        }

        promptGateway.authenticate(
            title = promptTitle,
            subtitle = promptSubtitle,
            negativeButtonText = negativeButtonText,
            cipher = decryptCipher,
            onSuccess = { authedCipher ->
                var bioSecret: ByteArray? = null
                try {
                    bioSecret = authedCipher.doFinal(header.wrappedBioSecretBytes)
                    val status = rustBioBridge.unlockWithBiometricSecret(
                        vaultPath = vaultPath,
                        backoffPath = backoffPath,
                        plaintextBioSecretBytes = bioSecret,
                    )
                    if (status == RustBioJni.STATUS_OK) {
                        onComplete(BiometricOperationResult.Success(header.securityLevel))
                    } else {
                        onComplete(mapJniFailure(status))
                    }
                } catch (_: KeyPermanentlyInvalidatedException) {
                    if (header.keyAlias.startsWith(KEY_ALIAS_PREFIX)) {
                        runCatching { keystoreBackend.deleteKey(header.keyAlias) }
                    }
                    onComplete(
                        BiometricOperationResult.Failure(
                            code = CODE_KEY_INVALIDATED,
                            message = "Device biometrics changed; unlock with your master password",
                        ),
                    )
                } catch (ex: Exception) {
                    onComplete(
                        BiometricOperationResult.Failure(
                            code = CODE_AUTH_ERROR,
                            message = "Biometric decryption failed: ${ex.javaClass.simpleName}",
                        ),
                    )
                } finally {
                    bioSecret?.let { Arrays.fill(it, 0.toByte()) }
                }
            },
            onError = { errorCode, message ->
                val code = if (isUserCancelCode(errorCode)) CODE_USER_CANCELLED else CODE_AUTH_ERROR
                onComplete(BiometricOperationResult.Failure(code = code, message = message))
            },
        )
    }

    /**
     * Deletes the Android Keystore key associated with the vault's current biometric slot.
     *
     * Dart calls FRB `disable_biometric_slot` immediately afterwards to strip the header slot
     * and re-seal the vault payload with a fresh 24-byte `payload_nonce`.
     */
    fun deleteBiometricKey(vaultPath: String): Boolean {
        val header = readBiometricSlotHeaderSafely(vaultPath) ?: return false
        if (!header.keyAlias.startsWith(KEY_ALIAS_PREFIX)) {
            return false
        }
        runCatching { keystoreBackend.deleteKey(header.keyAlias) }
        return true
    }

    /**
     * Captures the active biometric key alias before a `Replace` backup restore so stale Keystore
     * keys can be deleted cleanly after the replacement succeeds.
     */
    internal fun readActiveBiometricAlias(vaultPath: String): String? =
        readBiometricSlotHeaderSafely(vaultPath)?.keyAlias

    /**
     * Reads the vault's active biometric key alias over JNI and caches it strictly inside Kotlin
     * memory for post-restore cleanup, returning only whether a valid biometric alias was captured.
     */
    fun captureActiveBiometricAliasForCleanup(vaultPath: String): Boolean {
        val alias = readBiometricSlotHeaderSafely(vaultPath)?.keyAlias
            ?.takeIf { it.startsWith(KEY_ALIAS_PREFIX) }
        synchronized(staleAliasLock) {
            pendingStaleBiometricAlias = alias
        }
        return alias != null
    }

    /**
     * Completes a previously captured stale biometric alias cleanup.
     *
     * When `deleteCaptured` is `true`, deletes the cached `sahayak_bio_v1_*` Keystore key and
     * clears the cache. When `false`, discards the cached alias without deleting any key.
     */
    fun commitStaleBiometricCleanup(deleteCaptured: Boolean): Boolean {
        val alias = synchronized(staleAliasLock) {
            val captured = pendingStaleBiometricAlias
            pendingStaleBiometricAlias = null
            captured
        } ?: return false
        if (!deleteCaptured) {
            return false
        }
        return cleanupStaleAlias(alias)
    }

    /**
     * Removes a previously captured stale alias (for example, after replacing a local vault).
     * Strictly restricted to biometric key aliases (`KEY_ALIAS_PREFIX`) so backoff MAC and
     * vault sentinel keys in Android Keystore can never be deleted via this method.
     */
    internal fun cleanupStaleAlias(keyAlias: String): Boolean {
        if (!keyAlias.startsWith(KEY_ALIAS_PREFIX)) {
            return false
        }
        runCatching { keystoreBackend.deleteKey(keyAlias) }
        return true
    }

    private fun readBiometricSlotHeaderSafely(vaultPath: String): BiometricSlotHeaderJni? =
        runCatching { rustBioBridge.readBiometricSlotHeader(vaultPath) }.getOrNull()

    private fun isStrongBoxFallbackException(ex: Throwable): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P && ex is StrongBoxUnavailableException) {
            return true
        }
        return ex is ProviderException ||
            ex.javaClass.simpleName == "StrongBoxUnavailableException"
    }

    private fun isUserCancelCode(errorCode: Int): Boolean =
        errorCode == BiometricPrompt.ERROR_NEGATIVE_BUTTON ||
            errorCode == BiometricPrompt.ERROR_USER_CANCELED ||
            errorCode == BiometricPrompt.ERROR_CANCELED

    private fun mapJniFailure(status: Int): BiometricOperationResult.Failure =
        when (status) {
            RustBioJni.STATUS_VAULT_LOCKED -> BiometricOperationResult.Failure(
                code = CODE_VAULT_LOCKED,
                message = "Vault must be unlocked before modifying biometric settings",
            )
            RustBioJni.STATUS_LOCKED_OUT -> BiometricOperationResult.Failure(
                code = CODE_LOCKED_OUT,
                message = "Vault is temporarily locked out due to repeated failed attempts",
            )
            RustBioJni.STATUS_AUTH_FAILED -> BiometricOperationResult.Failure(
                code = CODE_AUTH_FAILED,
                message = "Biometric verification did not match the vault key",
            )
            RustBioJni.STATUS_BIOMETRIC_UNAVAILABLE -> BiometricOperationResult.Failure(
                code = CODE_BIOMETRIC_UNAVAILABLE,
                message = "Biometric slot is unavailable for this vault",
            )
            else -> BiometricOperationResult.Failure(
                code = CODE_INTERNAL_ERROR,
                message = "Native biometric operation failed with status $status",
            )
        }

    companion object {
        const val KEY_ALIAS_PREFIX = "sahayak_bio_v1_"

        const val SECURITY_LEVEL_STRONGBOX = "strongbox"
        const val SECURITY_LEVEL_TEE = "tee"

        const val CODE_BIOMETRIC_UNAVAILABLE = "biometric_unavailable"
        const val CODE_KEY_INVALIDATED = "key_invalidated"
        const val CODE_USER_CANCELLED = "user_cancelled"
        const val CODE_AUTH_ERROR = "auth_error"
        const val CODE_AUTH_FAILED = "auth_failed"
        const val CODE_VAULT_LOCKED = "vault_locked"
        const val CODE_LOCKED_OUT = "locked_out"
        const val CODE_KEYSTORE_ERROR = "keystore_error"
        const val CODE_INTERNAL_ERROR = "internal_error"

        private const val BIO_SECRET_BYTES = 32
        private const val GCM_IV_BYTES = 12
    }
}
