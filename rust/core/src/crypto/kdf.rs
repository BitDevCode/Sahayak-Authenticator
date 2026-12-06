use argon2::{Algorithm, Argon2, Params, Version};
use data_encoding::BASE64;
use hkdf::Hkdf;
use serde::{Deserialize, Serialize};
use sha2::Sha256;
use zeroize::Zeroizing;

use crate::crypto::{KEY_LEN, SALT_LEN, random_array};
use crate::error::VaultError;

/// Locked Argon2id v1 parameters (ADR-008): 64 MiB memory, 3 iterations, 1 lane.
pub const ARGON2_ALGORITHM_ID: &str = "argon2id";
pub const ARGON2_VERSION_19: u32 = 19;
pub const ARGON2_MEMORY_KIB_V1: u32 = 65_536;
pub const ARGON2_ITERATIONS_V1: u32 = 3;
pub const ARGON2_PARALLELISM_V1: u32 = 1;

/// Safety bounds enforced when opening a v1 vault header to reject KDF downgrade or memory `DoS`.
const MIN_ALLOWED_MEMORY_KIB: u32 = 65_536;
const MAX_ALLOWED_MEMORY_KIB: u32 = 262_144;
const MIN_ALLOWED_ITERATIONS: u32 = 3;
const MAX_ALLOWED_ITERATIONS: u32 = 16;
const MIN_ALLOWED_PARALLELISM: u32 = 1;
const MAX_ALLOWED_PARALLELISM: u32 = 4;

/// Minimum character length for a newly created master password.
pub const MIN_MASTER_PASSWORD_CHARS: u8 = 8;

/// Serializable Argon2id parameters stored inside each password key slot.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Argon2Params {
    pub algorithm: String,
    pub version: u32,
    pub memory_kib: u32,
    pub iterations: u32,
    pub parallelism: u32,
    pub salt_b64: String,
}

impl Argon2Params {
    /// Creates fresh locked v1 Argon2id parameters with a new 16-byte CSPRNG salt.
    pub fn generate_v1() -> Result<Self, VaultError> {
        let salt = random_array::<SALT_LEN>()?;
        Ok(Self {
            algorithm: ARGON2_ALGORITHM_ID.to_owned(),
            version: ARGON2_VERSION_19,
            memory_kib: ARGON2_MEMORY_KIB_V1,
            iterations: ARGON2_ITERATIONS_V1,
            parallelism: ARGON2_PARALLELISM_V1,
            salt_b64: BASE64.encode(&salt),
        })
    }

    /// Validates that KDF parameters strictly satisfy v1 anti-downgrade & `DoS` bounds
    /// and returns the decoded 16-byte salt.
    pub fn validate_and_decode_salt(&self) -> Result<[u8; SALT_LEN], VaultError> {
        if self.algorithm != ARGON2_ALGORITHM_ID {
            return Err(VaultError::MalformedEnvelope {
                reason: format!("unsupported KDF algorithm '{}'", self.algorithm),
            });
        }
        if self.version != ARGON2_VERSION_19 {
            return Err(VaultError::MalformedEnvelope {
                reason: format!("unsupported Argon2 version {}", self.version),
            });
        }
        if !(MIN_ALLOWED_MEMORY_KIB..=MAX_ALLOWED_MEMORY_KIB).contains(&self.memory_kib) {
            return Err(VaultError::MalformedEnvelope {
                reason: format!(
                    "Argon2id memory_kib {} out of allowed bounds",
                    self.memory_kib
                ),
            });
        }
        if !(MIN_ALLOWED_ITERATIONS..=MAX_ALLOWED_ITERATIONS).contains(&self.iterations) {
            return Err(VaultError::MalformedEnvelope {
                reason: format!(
                    "Argon2id iterations {} out of allowed bounds",
                    self.iterations
                ),
            });
        }
        if !(MIN_ALLOWED_PARALLELISM..=MAX_ALLOWED_PARALLELISM).contains(&self.parallelism) {
            return Err(VaultError::MalformedEnvelope {
                reason: format!(
                    "Argon2id parallelism {} out of allowed bounds",
                    self.parallelism
                ),
            });
        }

        let salt_vec =
            BASE64
                .decode(self.salt_b64.as_bytes())
                .map_err(|_| VaultError::MalformedEnvelope {
                    reason: "invalid Base64 salt in password key slot".to_owned(),
                })?;
        let salt: [u8; SALT_LEN] =
            salt_vec
                .try_into()
                .map_err(|_| VaultError::MalformedEnvelope {
                    reason: format!("password slot salt must be exactly {SALT_LEN} bytes"),
                })?;

        Ok(salt)
    }

    /// Canonical ASCII descriptor bound into the password slot AAD.
    pub fn canonical_aad_descriptor(&self) -> String {
        format!(
            "{}:v{}:m={}:t={}:p={}:{}",
            self.algorithm,
            self.version,
            self.memory_kib,
            self.iterations,
            self.parallelism,
            self.salt_b64
        )
    }
}

/// Validates minimum master password length policy.
pub fn validate_new_master_password(password: &str) -> Result<(), VaultError> {
    if password.chars().count() < usize::from(MIN_MASTER_PASSWORD_CHARS) {
        return Err(VaultError::WeakPassword {
            min_length: MIN_MASTER_PASSWORD_CHARS,
        });
    }
    Ok(())
}

/// Derives a 256-bit Key Encryption Key (KEK) from `password` using Argon2id.
pub fn derive_kek_argon2id(
    password: &[u8],
    kdf_params: &Argon2Params,
) -> Result<Zeroizing<[u8; KEY_LEN]>, VaultError> {
    let salt = kdf_params.validate_and_decode_salt()?;
    let params = Params::new(
        kdf_params.memory_kib,
        kdf_params.iterations,
        kdf_params.parallelism,
        Some(KEY_LEN),
    )
    .map_err(|err| VaultError::CryptoError {
        message: format!("invalid Argon2id parameters: {err}"),
    })?;

    let argon2 = Argon2::new(Algorithm::Argon2id, Version::V0x13, params);
    let mut kek = Zeroizing::new([0u8; KEY_LEN]);
    argon2
        .hash_password_into(password, &salt, kek.as_mut())
        .map_err(|err| VaultError::CryptoError {
            message: format!("Argon2id derivation failed: {err}"),
        })?;
    Ok(kek)
}

/// Derives a 256-bit domain-separated subkey via RFC 5869 HKDF-SHA256.
pub fn derive_subkey_hkdf(
    ikm: &[u8; KEY_LEN],
    vault_id_bytes: &[u8; 16],
    info: &[u8],
) -> Result<Zeroizing<[u8; KEY_LEN]>, VaultError> {
    let hk = Hkdf::<Sha256>::new(Some(vault_id_bytes), ikm);
    let mut okm = Zeroizing::new([0u8; KEY_LEN]);
    hk.expand(info, okm.as_mut())
        .map_err(|_| VaultError::CryptoError {
            message: "HKDF-SHA256 expansion failed".to_owned(),
        })?;
    Ok(okm)
}
