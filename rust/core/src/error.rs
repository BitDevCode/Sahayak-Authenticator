use thiserror::Error;

/// Exhaustive, secret-safe error type for all `sahayak-core` operations.
///
/// Error messages never contain plaintext secrets, master passwords, DEKs, or KEKs.
#[derive(Debug, Clone, PartialEq, Eq, Error)]
pub enum VaultError {
    #[error("a vault already exists at the target path")]
    VaultAlreadyExists,

    #[error("vault file was not found")]
    VaultNotFound,

    #[error("vault is currently locked")]
    VaultLocked,

    #[error(
        "authentication failed (attempt {failed_attempts}, lockout {lockout_remaining_seconds}s)"
    )]
    AuthenticationFailed {
        failed_attempts: u32,
        lockout_remaining_seconds: u64,
    },

    #[error("vault unlock is temporarily locked out for {remaining_seconds}s")]
    LockedOut { remaining_seconds: u64 },

    #[error("vault integrity check failed: envelope or ciphertext may be tampered")]
    IntegrityCheckFailed,

    #[error("unsupported vault format version: {found}")]
    UnsupportedVaultVersion { found: u16 },

    #[error("unsupported vault cipher: {found}")]
    UnsupportedCipher { found: String },

    #[error("malformed vault envelope: {reason}")]
    MalformedEnvelope { reason: String },

    #[error("biometric key slot is not configured on this vault")]
    BiometricSlotUnavailable,

    #[error("invalid otpauth URI: {reason}")]
    InvalidOtpUri { reason: String },

    #[error("invalid Base32 secret: {reason}")]
    InvalidBase32Secret { reason: String },

    #[error("invalid account parameters: {reason}")]
    InvalidAccountParameters { reason: String },

    #[error("account was not found in the vault")]
    AccountNotFound,

    #[error("master password is too short (minimum {min_length} characters)")]
    WeakPassword { min_length: u8 },

    #[error("explicit confirmation is required before replacing an existing vault")]
    ReplaceConfirmationRequired,

    #[error("cryptographic operation failed: {message}")]
    CryptoError { message: String },

    #[error("backoff integrity provider error: {message}")]
    BackoffIntegrityError { message: String },

    #[error("vault I/O error: {message}")]
    IoError { message: String },
}
