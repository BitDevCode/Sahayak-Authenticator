pub mod aead;
pub mod envelope;
pub mod kdf;

use subtle::ConstantTimeEq;
use zeroize::Zeroizing;

use crate::error::VaultError;

pub const KEY_LEN: usize = 32;
pub const SALT_LEN: usize = 16;
pub const XCHACHA_NONCE_LEN: usize = 24;
pub const POLY1305_TAG_LEN: usize = 16;
pub const KEYSTORE_GCM_IV_LEN: usize = 12;

/// HKDF-SHA256 domain separation info for wrapping/unwrapping the DEK in a password slot.
pub const HKDF_INFO_PW_SLOT_WRAP: &[u8] = b"sahayak-v1-pw-slot-wrap";

/// HKDF-SHA256 domain separation info for wrapping/unwrapping the DEK in a biometric slot.
pub const HKDF_INFO_BIO_SLOT_WRAP: &[u8] = b"sahayak-v1-bio-slot-wrap";

/// HKDF-SHA256 domain separation info for deriving the inner vault payload AEAD key from the DEK.
pub const HKDF_INFO_VAULT_PAYLOAD: &[u8] = b"sahayak-v1-vault-payload";

/// Fills `dest` using the operating system's cryptographically secure RNG (`getrandom(2)`).
pub fn fill_random_bytes(dest: &mut [u8]) -> Result<(), VaultError> {
    getrandom::getrandom(dest).map_err(|err| VaultError::CryptoError {
        message: format!("OS CSPRNG failure: {err}"),
    })
}

/// Generates a random fixed-size byte array (for non-secret salts and nonces).
pub fn random_array<const N: usize>() -> Result<[u8; N], VaultError> {
    let mut buf = [0u8; N];
    fill_random_bytes(&mut buf)?;
    Ok(buf)
}

/// Generates a random fixed-size secret byte array wrapped in `Zeroizing`.
pub fn random_secret_array<const N: usize>() -> Result<Zeroizing<[u8; N]>, VaultError> {
    let mut buf = Zeroizing::new([0u8; N]);
    fill_random_bytes(buf.as_mut())?;
    Ok(buf)
}

/// Constant-time equality comparison for digests, tags, and sensitive byte slices.
pub fn ct_eq_bytes(a: &[u8], b: &[u8]) -> bool {
    if a.len() != b.len() {
        return false;
    }
    bool::from(a.ct_eq(b))
}
