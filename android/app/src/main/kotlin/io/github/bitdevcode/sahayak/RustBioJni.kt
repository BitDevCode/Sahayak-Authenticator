package io.github.bitdevcode.sahayak

/**
 * Biometric slot metadata read directly from a `.sahayak` vault header over JNI.
 *
 * Kept strictly within Kotlin + Rust memory and never forwarded across the Dart FFI boundary.
 */
data class BiometricSlotHeaderJni(
    val keyAlias: String,
    val securityLevel: String,
    val ivBytes: ByteArray,
    val wrappedBioSecretBytes: ByteArray,
) {
    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is BiometricSlotHeaderJni) return false
        return keyAlias == other.keyAlias &&
            securityLevel == other.securityLevel &&
            ivBytes.contentEquals(other.ivBytes) &&
            wrappedBioSecretBytes.contentEquals(other.wrappedBioSecretBytes)
    }

    override fun hashCode(): Int {
        var result = keyAlias.hashCode()
        result = 31 * result + securityLevel.hashCode()
        result = 31 * result + ivBytes.contentHashCode()
        result = 31 * result + wrappedBioSecretBytes.contentHashCode()
        return result
    }

    override fun toString(): String =
        "BiometricSlotHeaderJni(keyAlias=$keyAlias, securityLevel=$securityLevel, " +
            "ivLen=${ivBytes.size}, wrappedLen=${wrappedBioSecretBytes.size})"
}

/**
 * Injectable contract mirroring the native `sahayak-bridge` JNI entrypoints so JVM unit tests
 * can verify Keystore, StrongBox fallback, and invalidation flows without loading native `.so` binaries.
 */
interface RustBioBridge {
    fun initAndroidRuntime(backoffManager: BackoffMacManager): Int

    fun readBiometricSlotHeader(vaultPath: String): BiometricSlotHeaderJni?

    fun enrollBiometricSlot(
        vaultPath: String,
        keyAlias: String,
        securityLevel: String,
        ivBytes: ByteArray,
        wrappedBioSecretBytes: ByteArray,
        plaintextBioSecretBytes: ByteArray,
        nowUnixS: Long,
    ): Int

    fun unlockWithBiometricSecret(
        vaultPath: String,
        backoffPath: String,
        plaintextBioSecretBytes: ByteArray,
    ): Int
}

/**
 * JNI entrypoint declarations matching `rust/bridge/src/jni_bio_bridge.rs`.
 *
 * All sensitive biometric secret buffers stay strictly between Android Keystore (Kotlin) and
 * `sahayak-bridge` (Rust) and never enter Dart memory.
 */
object RustBioJni : RustBioBridge {
    const val STATUS_OK: Int = 0
    const val STATUS_VAULT_LOCKED: Int = 1
    const val STATUS_LOCKED_OUT: Int = 2
    const val STATUS_AUTH_FAILED: Int = 3
    const val STATUS_BIOMETRIC_UNAVAILABLE: Int = 4
    const val STATUS_INVALID_INPUT: Int = 5
    const val STATUS_NOT_INITIALIZED: Int = 6
    const val STATUS_INTERNAL_ERROR: Int = 7

    @Volatile
    private var nativeLibraryLoaded: Boolean = false

    fun ensureLibraryLoaded() {
        if (!nativeLibraryLoaded) {
            synchronized(this) {
                if (!nativeLibraryLoaded) {
                    System.loadLibrary("sahayak_bridge")
                    nativeLibraryLoaded = true
                }
            }
        }
    }

    external fun nativeInitAndroidRuntime(backoffManager: BackoffMacManager): Int

    external fun nativeReadBiometricSlotHeader(vaultPath: String): BiometricSlotHeaderJni?

    external fun nativeEnrollBiometricSlot(
        vaultPath: String,
        keyAlias: String,
        securityLevel: String,
        ivBytes: ByteArray,
        wrappedBioSecretBytes: ByteArray,
        plaintextBioSecretBytes: ByteArray,
        nowUnixS: Long,
    ): Int

    external fun nativeUnlockWithBiometricSecret(
        vaultPath: String,
        backoffPath: String,
        plaintextBioSecretBytes: ByteArray,
    ): Int

    override fun initAndroidRuntime(backoffManager: BackoffMacManager): Int {
        ensureLibraryLoaded()
        return nativeInitAndroidRuntime(backoffManager)
    }

    override fun readBiometricSlotHeader(vaultPath: String): BiometricSlotHeaderJni? {
        ensureLibraryLoaded()
        return nativeReadBiometricSlotHeader(vaultPath)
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
        ensureLibraryLoaded()
        return nativeEnrollBiometricSlot(
            vaultPath = vaultPath,
            keyAlias = keyAlias,
            securityLevel = securityLevel,
            ivBytes = ivBytes,
            wrappedBioSecretBytes = wrappedBioSecretBytes,
            plaintextBioSecretBytes = plaintextBioSecretBytes,
            nowUnixS = nowUnixS,
        )
    }

    override fun unlockWithBiometricSecret(
        vaultPath: String,
        backoffPath: String,
        plaintextBioSecretBytes: ByteArray,
    ): Int {
        ensureLibraryLoaded()
        return nativeUnlockWithBiometricSecret(
            vaultPath = vaultPath,
            backoffPath = backoffPath,
            plaintextBioSecretBytes = plaintextBioSecretBytes,
        )
    }
}
