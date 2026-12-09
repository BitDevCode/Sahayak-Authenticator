use core::fmt;

use sahayak_core::otp::{HashAlgorithm, OtpType};
use sahayak_core::otpauth::OtpAuthPreview;
use sahayak_core::vault::merge::{
    ConflictResolutionChoice, RestoreConflict, RestoreMode, RestorePreview,
};
use sahayak_core::vault::model::{
    AccountSummary, LiveOtp, ManualAccountInput, UpdateAccountMetadataInput, VaultStatus,
};
use uuid::Uuid;
use zeroize::{Zeroize, ZeroizeOnDrop, Zeroizing};

/// Supported OTP protocol types across the FFI boundary.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum OtpTypeDto {
    Totp,
    Hotp,
}

impl From<OtpType> for OtpTypeDto {
    fn from(value: OtpType) -> Self {
        match value {
            OtpType::Totp => Self::Totp,
            OtpType::Hotp => Self::Hotp,
        }
    }
}

impl From<OtpTypeDto> for OtpType {
    fn from(value: OtpTypeDto) -> Self {
        match value {
            OtpTypeDto::Totp => Self::Totp,
            OtpTypeDto::Hotp => Self::Hotp,
        }
    }
}

/// Supported HMAC hash algorithms across the FFI boundary.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum HashAlgorithmDto {
    Sha1,
    Sha256,
    Sha512,
}

impl From<HashAlgorithm> for HashAlgorithmDto {
    fn from(value: HashAlgorithm) -> Self {
        match value {
            HashAlgorithm::Sha1 => Self::Sha1,
            HashAlgorithm::Sha256 => Self::Sha256,
            HashAlgorithm::Sha512 => Self::Sha512,
        }
    }
}

impl From<HashAlgorithmDto> for HashAlgorithm {
    fn from(value: HashAlgorithmDto) -> Self {
        match value {
            HashAlgorithmDto::Sha1 => Self::Sha1,
            HashAlgorithmDto::Sha256 => Self::Sha256,
            HashAlgorithmDto::Sha512 => Self::Sha512,
        }
    }
}

/// Secret-free account metadata returned outbound to Dart.
///
/// Plaintext Base32 secrets are intentionally omitted and never leave Rust.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AccountSummaryDto {
    pub id: String,
    pub issuer: String,
    pub account_name: String,
    pub otp_type: OtpTypeDto,
    pub algorithm: HashAlgorithmDto,
    pub digits: u8,
    pub period: u32,
    pub counter: u64,
    pub tags: Vec<String>,
    pub pinned: bool,
    pub updated_at: i64,
}

impl From<AccountSummary> for AccountSummaryDto {
    fn from(value: AccountSummary) -> Self {
        Self {
            id: value.id.to_string(),
            issuer: value.issuer,
            account_name: value.account_name,
            otp_type: value.otp_type.into(),
            algorithm: value.algorithm.into(),
            digits: value.digits,
            period: value.period,
            counter: value.counter,
            tags: value.tags,
            pinned: value.pinned,
            updated_at: value.updated_at,
        }
    }
}

/// Live computed OTP code and countdown metadata returned outbound to Dart.
#[derive(Debug, Clone, PartialEq)]
pub struct LiveOtpDto {
    pub account_id: String,
    pub formatted_code: String,
    pub raw_code: String,
    pub period_seconds: u32,
    pub remaining_seconds: u32,
    pub progress: f64,
    pub is_expiring_soon: bool,
}

impl From<LiveOtp> for LiveOtpDto {
    fn from(value: LiveOtp) -> Self {
        Self {
            account_id: value.account_id.to_string(),
            formatted_code: value.formatted_code,
            raw_code: value.raw_code,
            period_seconds: value.period_seconds,
            remaining_seconds: value.remaining_seconds,
            progress: value.progress,
            is_expiring_soon: value.is_expiring_soon,
        }
    }
}

/// Secret-free vault status returned outbound to Dart.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct VaultStatusDto {
    pub exists: bool,
    pub is_unlocked: bool,
    pub biometric_slot_present: bool,
    pub account_count: u32,
    pub lockout_remaining_seconds: u64,
    pub failed_attempts: u32,
}

impl From<VaultStatus> for VaultStatusDto {
    fn from(value: VaultStatus) -> Self {
        Self {
            exists: value.exists,
            is_unlocked: value.is_unlocked,
            biometric_slot_present: value.biometric_slot_present,
            account_count: value.account_count,
            lockout_remaining_seconds: value.lockout_remaining_seconds,
            failed_attempts: value.failed_attempts,
        }
    }
}

/// Transient one-way inbound input for manually adding an account.
///
/// Dart clears its input controller immediately after submission; Rust moves
/// `secret_base32` straight into a `Zeroizing<String>` buffer.
#[derive(Clone, PartialEq, Eq, Zeroize, ZeroizeOnDrop)]
pub struct AddAccountInputDto {
    #[zeroize(skip)]
    pub issuer: String,
    #[zeroize(skip)]
    pub account_name: String,
    pub secret_base32: String,
    #[zeroize(skip)]
    pub otp_type: OtpTypeDto,
    #[zeroize(skip)]
    pub algorithm: HashAlgorithmDto,
    #[zeroize(skip)]
    pub digits: u8,
    #[zeroize(skip)]
    pub period: u32,
    #[zeroize(skip)]
    pub counter: u64,
    #[zeroize(skip)]
    pub tags: Vec<String>,
}

impl fmt::Debug for AddAccountInputDto {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("AddAccountInputDto")
            .field("issuer", &self.issuer)
            .field("account_name", &self.account_name)
            .field("secret_base32", &"[REDACTED]")
            .field("otp_type", &self.otp_type)
            .field("algorithm", &self.algorithm)
            .field("digits", &self.digits)
            .field("period", &self.period)
            .field("counter", &self.counter)
            .field("tags", &self.tags)
            .finish()
    }
}

impl From<AddAccountInputDto> for ManualAccountInput {
    fn from(mut value: AddAccountInputDto) -> Self {
        Self {
            issuer: core::mem::take(&mut value.issuer),
            account_name: core::mem::take(&mut value.account_name),
            secret_base32: Zeroizing::new(core::mem::take(&mut value.secret_base32)),
            otp_type: value.otp_type.into(),
            algorithm: value.algorithm.into(),
            digits: value.digits,
            period: value.period,
            counter: value.counter,
            tags: core::mem::take(&mut value.tags),
        }
    }
}

/// Inbound metadata update payload for an existing account.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct UpdateAccountMetadataInputDto {
    pub id: String,
    pub issuer: String,
    pub account_name: String,
    pub tags: Vec<String>,
    pub pinned: bool,
}

impl TryFrom<UpdateAccountMetadataInputDto> for UpdateAccountMetadataInput {
    type Error = sahayak_core::VaultError;

    fn try_from(value: UpdateAccountMetadataInputDto) -> Result<Self, Self::Error> {
        let id = Uuid::parse_str(&value.id).map_err(|_| {
            sahayak_core::VaultError::InvalidAccountParameters {
                reason: "invalid account UUID".to_owned(),
            }
        })?;
        Ok(Self {
            id,
            issuer: value.issuer,
            account_name: value.account_name,
            tags: value.tags,
            pinned: value.pinned,
        })
    }
}

/// Secret-free `otpauth://` URI preview returned outbound to Dart before saving.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ParsedOtpUriPreviewDto {
    pub issuer: String,
    pub account_name: String,
    pub otp_type: OtpTypeDto,
    pub algorithm: HashAlgorithmDto,
    pub digits: u8,
    pub period: u32,
    pub counter: u64,
}

impl From<OtpAuthPreview> for ParsedOtpUriPreviewDto {
    fn from(value: OtpAuthPreview) -> Self {
        Self {
            issuer: value.issuer,
            account_name: value.account_name,
            otp_type: value.otp_type.into(),
            algorithm: value.algorithm.into(),
            digits: value.digits,
            period: value.period,
            counter: value.counter,
        }
    }
}

/// Restore strategy across the FFI boundary.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RestoreModeDto {
    Merge,
    Replace,
}

impl From<RestoreModeDto> for RestoreMode {
    fn from(value: RestoreModeDto) -> Self {
        match value {
            RestoreModeDto::Merge => Self::Merge,
            RestoreModeDto::Replace => Self::Replace,
        }
    }
}

/// Secret-free conflict record returned outbound during Merge backup inspection.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RestoreConflictDto {
    pub account_id: String,
    pub local_issuer: String,
    pub local_account_name: String,
    pub local_updated_at: i64,
    pub incoming_issuer: String,
    pub incoming_account_name: String,
    pub incoming_updated_at: i64,
}

impl From<RestoreConflict> for RestoreConflictDto {
    fn from(value: RestoreConflict) -> Self {
        Self {
            account_id: value.account_id.to_string(),
            local_issuer: value.local_issuer,
            local_account_name: value.local_account_name,
            local_updated_at: value.local_updated_at,
            incoming_issuer: value.incoming_issuer,
            incoming_account_name: value.incoming_account_name,
            incoming_updated_at: value.incoming_updated_at,
        }
    }
}

/// Secret-free summary returned outbound before executing a backup restore.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RestorePreviewDto {
    pub incoming_total: u32,
    pub new_accounts: u32,
    pub conflicts: Vec<RestoreConflictDto>,
}

impl From<RestorePreview> for RestorePreviewDto {
    fn from(value: RestorePreview) -> Self {
        Self {
            incoming_total: value.incoming_total,
            new_accounts: value.new_accounts,
            conflicts: value.conflicts.into_iter().map(Into::into).collect(),
        }
    }
}

/// Per-conflict user resolution choice passed inbound to Merge restore.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ConflictResolutionChoiceDto {
    KeepLocal,
    UseIncoming,
    KeepBothAsNewCopy,
}

impl From<ConflictResolutionChoiceDto> for ConflictResolutionChoice {
    fn from(value: ConflictResolutionChoiceDto) -> Self {
        match value {
            ConflictResolutionChoiceDto::KeepLocal => Self::KeepLocal,
            ConflictResolutionChoiceDto::UseIncoming => Self::UseIncoming,
            ConflictResolutionChoiceDto::KeepBothAsNewCopy => Self::KeepBothAsNewCopy,
        }
    }
}

/// FRB-friendly conflict resolution pair for Merge backup restore.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ConflictResolutionEntryDto {
    pub account_id: String,
    pub choice: ConflictResolutionChoiceDto,
}

/// Exhaustive error kind mapped across FFI without requiring Dart `freezed` / `build_runner`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BridgeErrorKind {
    VaultAlreadyExists,
    VaultNotFound,
    VaultLocked,
    AuthenticationFailed,
    LockedOut,
    IntegrityCheckFailed,
    UnsupportedVaultVersion,
    UnsupportedCipher,
    MalformedEnvelope,
    BiometricSlotUnavailable,
    InvalidOtpUri,
    InvalidBase32Secret,
    InvalidAccountParameters,
    AccountNotFound,
    WeakPassword,
    ReplaceConfirmationRequired,
    CryptoError,
    BackoffIntegrityError,
    IoError,
}

/// Secret-free structured FFI error payload returned by all `vault_api` functions.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct BridgeErrorDto {
    pub kind: BridgeErrorKind,
    pub message: String,
    pub failed_attempts: u32,
    pub lockout_remaining_seconds: u64,
    pub min_length: u8,
    pub unsupported_version: u16,
}

impl fmt::Display for BridgeErrorDto {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&self.message)
    }
}

impl std::error::Error for BridgeErrorDto {}

impl From<sahayak_core::VaultError> for BridgeErrorDto {
    fn from(err: sahayak_core::VaultError) -> Self {
        let message = err.to_string();
        match err {
            sahayak_core::VaultError::VaultAlreadyExists => Self {
                kind: BridgeErrorKind::VaultAlreadyExists,
                message,
                failed_attempts: 0,
                lockout_remaining_seconds: 0,
                min_length: 0,
                unsupported_version: 0,
            },
            sahayak_core::VaultError::VaultNotFound => Self {
                kind: BridgeErrorKind::VaultNotFound,
                message,
                failed_attempts: 0,
                lockout_remaining_seconds: 0,
                min_length: 0,
                unsupported_version: 0,
            },
            sahayak_core::VaultError::VaultLocked => Self {
                kind: BridgeErrorKind::VaultLocked,
                message,
                failed_attempts: 0,
                lockout_remaining_seconds: 0,
                min_length: 0,
                unsupported_version: 0,
            },
            sahayak_core::VaultError::AuthenticationFailed {
                failed_attempts,
                lockout_remaining_seconds,
            } => Self {
                kind: BridgeErrorKind::AuthenticationFailed,
                message,
                failed_attempts,
                lockout_remaining_seconds,
                min_length: 0,
                unsupported_version: 0,
            },
            sahayak_core::VaultError::LockedOut { remaining_seconds } => Self {
                kind: BridgeErrorKind::LockedOut,
                message,
                failed_attempts: 0,
                lockout_remaining_seconds: remaining_seconds,
                min_length: 0,
                unsupported_version: 0,
            },
            sahayak_core::VaultError::IntegrityCheckFailed => Self {
                kind: BridgeErrorKind::IntegrityCheckFailed,
                message,
                failed_attempts: 0,
                lockout_remaining_seconds: 0,
                min_length: 0,
                unsupported_version: 0,
            },
            sahayak_core::VaultError::UnsupportedVaultVersion { found } => Self {
                kind: BridgeErrorKind::UnsupportedVaultVersion,
                message,
                failed_attempts: 0,
                lockout_remaining_seconds: 0,
                min_length: 0,
                unsupported_version: found,
            },
            sahayak_core::VaultError::UnsupportedCipher { .. } => Self {
                kind: BridgeErrorKind::UnsupportedCipher,
                message,
                failed_attempts: 0,
                lockout_remaining_seconds: 0,
                min_length: 0,
                unsupported_version: 0,
            },
            sahayak_core::VaultError::MalformedEnvelope { .. } => Self {
                kind: BridgeErrorKind::MalformedEnvelope,
                message,
                failed_attempts: 0,
                lockout_remaining_seconds: 0,
                min_length: 0,
                unsupported_version: 0,
            },
            sahayak_core::VaultError::BiometricSlotUnavailable => Self {
                kind: BridgeErrorKind::BiometricSlotUnavailable,
                message,
                failed_attempts: 0,
                lockout_remaining_seconds: 0,
                min_length: 0,
                unsupported_version: 0,
            },
            sahayak_core::VaultError::InvalidOtpUri { .. } => Self {
                kind: BridgeErrorKind::InvalidOtpUri,
                message,
                failed_attempts: 0,
                lockout_remaining_seconds: 0,
                min_length: 0,
                unsupported_version: 0,
            },
            sahayak_core::VaultError::InvalidBase32Secret { .. } => Self {
                kind: BridgeErrorKind::InvalidBase32Secret,
                message,
                failed_attempts: 0,
                lockout_remaining_seconds: 0,
                min_length: 0,
                unsupported_version: 0,
            },
            sahayak_core::VaultError::InvalidAccountParameters { .. } => Self {
                kind: BridgeErrorKind::InvalidAccountParameters,
                message,
                failed_attempts: 0,
                lockout_remaining_seconds: 0,
                min_length: 0,
                unsupported_version: 0,
            },
            sahayak_core::VaultError::AccountNotFound => Self {
                kind: BridgeErrorKind::AccountNotFound,
                message,
                failed_attempts: 0,
                lockout_remaining_seconds: 0,
                min_length: 0,
                unsupported_version: 0,
            },
            sahayak_core::VaultError::WeakPassword { min_length } => Self {
                kind: BridgeErrorKind::WeakPassword,
                message,
                failed_attempts: 0,
                lockout_remaining_seconds: 0,
                min_length,
                unsupported_version: 0,
            },
            sahayak_core::VaultError::ReplaceConfirmationRequired => Self {
                kind: BridgeErrorKind::ReplaceConfirmationRequired,
                message,
                failed_attempts: 0,
                lockout_remaining_seconds: 0,
                min_length: 0,
                unsupported_version: 0,
            },
            sahayak_core::VaultError::CryptoError { .. } => Self {
                kind: BridgeErrorKind::CryptoError,
                message,
                failed_attempts: 0,
                lockout_remaining_seconds: 0,
                min_length: 0,
                unsupported_version: 0,
            },
            sahayak_core::VaultError::BackoffIntegrityError { .. } => Self {
                kind: BridgeErrorKind::BackoffIntegrityError,
                message,
                failed_attempts: 0,
                lockout_remaining_seconds: 0,
                min_length: 0,
                unsupported_version: 0,
            },
            sahayak_core::VaultError::IoError { .. } => Self {
                kind: BridgeErrorKind::IoError,
                message,
                failed_attempts: 0,
                lockout_remaining_seconds: 0,
                min_length: 0,
                unsupported_version: 0,
            },
        }
    }
}
