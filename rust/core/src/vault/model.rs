use core::fmt;

use serde::{Deserialize, Serialize};
use uuid::Uuid;
use zeroize::{Zeroize, ZeroizeOnDrop, Zeroizing};

use crate::otp::{HashAlgorithm, OtpType};

/// Current decrypted inner vault JSON schema version.
pub const INNER_SCHEMA_VERSION_V1: u16 = 1;

/// Single 2FA account record persisted inside the encrypted inner vault JSON.
///
/// Includes immutable `UUIDv4` `id`, 64-bit timestamps, and `deleted_at` soft-delete
/// tombstones so v1 Merge restores and v2 BYOS sync work without breaking v1 vaults.
#[derive(Clone, PartialEq, Eq, Serialize, Deserialize, Zeroize, ZeroizeOnDrop)]
pub struct VaultAccount {
    #[zeroize(skip)]
    pub id: Uuid,
    #[zeroize(skip)]
    pub issuer: String,
    #[zeroize(skip)]
    pub account_name: String,
    pub secret_base32: String,
    #[zeroize(skip)]
    pub otp_type: OtpType,
    #[zeroize(skip)]
    pub algorithm: HashAlgorithm,
    #[zeroize(skip)]
    pub digits: u8,
    #[zeroize(skip)]
    pub period: u32,
    #[zeroize(skip)]
    pub counter: u64,
    #[zeroize(skip)]
    pub tags: Vec<String>,
    #[zeroize(skip)]
    pub pinned: bool,
    #[zeroize(skip)]
    pub created_at: i64,
    #[zeroize(skip)]
    pub updated_at: i64,
    #[zeroize(skip)]
    pub deleted_at: Option<i64>,
}

impl VaultAccount {
    /// Returns true if the account has not been soft-deleted.
    pub const fn is_active(&self) -> bool {
        self.deleted_at.is_none()
    }

    /// Produces a secret-free summary safe to cross the outbound FFI boundary to Dart.
    pub fn to_summary(&self) -> AccountSummary {
        AccountSummary {
            id: self.id,
            issuer: self.issuer.clone(),
            account_name: self.account_name.clone(),
            otp_type: self.otp_type,
            algorithm: self.algorithm,
            digits: self.digits,
            period: self.period,
            counter: self.counter,
            tags: self.tags.clone(),
            pinned: self.pinned,
            updated_at: self.updated_at,
        }
    }
}

impl fmt::Debug for VaultAccount {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("VaultAccount")
            .field("id", &self.id)
            .field("issuer", &self.issuer)
            .field("account_name", &self.account_name)
            .field("secret_base32", &"[REDACTED]")
            .field("otp_type", &self.otp_type)
            .field("algorithm", &self.algorithm)
            .field("digits", &self.digits)
            .field("period", &self.period)
            .field("counter", &self.counter)
            .field("tags", &self.tags)
            .field("pinned", &self.pinned)
            .field("created_at", &self.created_at)
            .field("updated_at", &self.updated_at)
            .field("deleted_at", &self.deleted_at)
            .finish()
    }
}

/// Decrypted inner vault payload (v1). Dropping zeroizes every contained Base32 secret.
#[derive(Clone, PartialEq, Eq, Serialize, Deserialize, Zeroize, ZeroizeOnDrop)]
pub struct InnerVaultV1 {
    #[zeroize(skip)]
    pub inner_schema_version: u16,
    #[zeroize(skip)]
    pub vault_id: Uuid,
    #[zeroize(skip)]
    pub revision: u64,
    pub accounts: Vec<VaultAccount>,
}

impl InnerVaultV1 {
    /// Creates an empty v1 inner vault for a new `vault_id`.
    pub const fn new(vault_id: Uuid) -> Self {
        Self {
            inner_schema_version: INNER_SCHEMA_VERSION_V1,
            vault_id,
            revision: 1,
            accounts: Vec::new(),
        }
    }

    /// Counts non-deleted accounts.
    pub fn active_account_count(&self) -> usize {
        self.accounts.iter().filter(|a| a.is_active()).count()
    }
}

impl fmt::Debug for InnerVaultV1 {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("InnerVaultV1")
            .field("inner_schema_version", &self.inner_schema_version)
            .field("vault_id", &self.vault_id)
            .field("revision", &self.revision)
            .field("account_count", &self.accounts.len())
            .finish()
    }
}

/// Secret-free display metadata for an account (outbound FFI safe).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AccountSummary {
    pub id: Uuid,
    pub issuer: String,
    pub account_name: String,
    pub otp_type: OtpType,
    pub algorithm: HashAlgorithm,
    pub digits: u8,
    pub period: u32,
    pub counter: u64,
    pub tags: Vec<String>,
    pub pinned: bool,
    pub updated_at: i64,
}

/// Live computed OTP output for UI rendering and sensitive clipboard copy.
#[derive(Debug, Clone, PartialEq)]
pub struct LiveOtp {
    pub account_id: Uuid,
    pub formatted_code: String,
    pub raw_code: String,
    pub period_seconds: u32,
    pub remaining_seconds: u32,
    pub progress: f64,
    pub is_expiring_soon: bool,
}

/// Secret-free vault status snapshot.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct VaultStatus {
    pub exists: bool,
    pub is_unlocked: bool,
    pub biometric_slot_present: bool,
    pub account_count: u32,
    pub lockout_remaining_seconds: u64,
    pub failed_attempts: u32,
}

/// Transient manual account input moving into Rust `Zeroizing` memory.
pub struct ManualAccountInput {
    pub issuer: String,
    pub account_name: String,
    pub secret_base32: Zeroizing<String>,
    pub otp_type: OtpType,
    pub algorithm: HashAlgorithm,
    pub digits: u8,
    pub period: u32,
    pub counter: u64,
    pub tags: Vec<String>,
}

impl fmt::Debug for ManualAccountInput {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("ManualAccountInput")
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

/// Metadata update payload for an existing account (secrets are immutable on edit).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct UpdateAccountMetadataInput {
    pub id: Uuid,
    pub issuer: String,
    pub account_name: String,
    pub tags: Vec<String>,
    pub pinned: bool,
}
