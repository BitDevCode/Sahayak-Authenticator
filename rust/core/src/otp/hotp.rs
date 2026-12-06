use hmac::{Hmac, Mac};
use sha1::Sha1;
use sha2::{Sha256, Sha512};
use zeroize::Zeroizing;

use crate::error::VaultError;
use crate::otp::{HashAlgorithm, MAX_OTP_DIGITS, MIN_OTP_DIGITS};

/// Generates an RFC 4226 HOTP code for `counter` using `algorithm` and `digits` (`6..=8`).
pub fn generate_hotp(
    secret: &[u8],
    counter: u64,
    algorithm: HashAlgorithm,
    digits: u8,
) -> Result<String, VaultError> {
    if secret.is_empty() {
        return Err(VaultError::InvalidAccountParameters {
            reason: "OTP secret must not be empty".to_owned(),
        });
    }

    if !(MIN_OTP_DIGITS..=MAX_OTP_DIGITS).contains(&digits) {
        return Err(VaultError::InvalidAccountParameters {
            reason: format!(
                "OTP digits must be between {MIN_OTP_DIGITS} and {MAX_OTP_DIGITS}, got {digits}"
            ),
        });
    }

    let counter_bytes = counter.to_be_bytes();
    let digest = compute_hmac(secret, &counter_bytes, algorithm)?;
    dynamic_truncate(&digest, digits)
}

fn compute_hmac(
    secret: &[u8],
    message: &[u8],
    algorithm: HashAlgorithm,
) -> Result<Zeroizing<Vec<u8>>, VaultError> {
    let bytes = match algorithm {
        HashAlgorithm::Sha1 => {
            let mut mac = Hmac::<Sha1>::new_from_slice(secret).map_err(|_| {
                VaultError::CryptoError {
                    message: "failed to initialize HMAC-SHA1".to_owned(),
                }
            })?;
            mac.update(message);
            mac.finalize().into_bytes().to_vec()
        }
        HashAlgorithm::Sha256 => {
            let mut mac = Hmac::<Sha256>::new_from_slice(secret).map_err(|_| {
                VaultError::CryptoError {
                    message: "failed to initialize HMAC-SHA256".to_owned(),
                }
            })?;
            mac.update(message);
            mac.finalize().into_bytes().to_vec()
        }
        HashAlgorithm::Sha512 => {
            let mut mac = Hmac::<Sha512>::new_from_slice(secret).map_err(|_| {
                VaultError::CryptoError {
                    message: "failed to initialize HMAC-SHA512".to_owned(),
                }
            })?;
            mac.update(message);
            mac.finalize().into_bytes().to_vec()
        }
    };
    Ok(Zeroizing::new(bytes))
}

fn dynamic_truncate(digest: &[u8], digits: u8) -> Result<String, VaultError> {
    let last_byte = *digest.last().ok_or_else(|| VaultError::CryptoError {
        message: "empty HMAC digest".to_owned(),
    })?;
    let offset = usize::from(last_byte & 0x0f);

    let slice = digest
        .get(offset..offset + 4)
        .ok_or_else(|| VaultError::CryptoError {
            message: "HMAC digest too short for dynamic truncation".to_owned(),
        })?;

    let binary_code: u32 = ((u32::from(slice[0]) & 0x7f) << 24)
        | (u32::from(slice[1]) << 16)
        | (u32::from(slice[2]) << 8)
        | u32::from(slice[3]);

    let modulo = 10_u32.pow(u32::from(digits));
    let otp = binary_code % modulo;
    let width = usize::from(digits);
    Ok(format!("{otp:0width$}"))
}
