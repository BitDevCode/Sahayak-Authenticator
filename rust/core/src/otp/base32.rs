use core::fmt;

use data_encoding::BASE32_NOPAD;
use zeroize::{Zeroize, ZeroizeOnDrop, Zeroizing};

use crate::error::VaultError;

/// Minimum decoded OTP secret length in bytes (80 bits).
pub const MIN_SECRET_BYTES: usize = 10;

/// Maximum decoded OTP secret length in bytes (1024 bits).
pub const MAX_SECRET_BYTES: usize = 128;

/// Validated, normalized RFC 4648 Base32 secret and its decoded key bytes.
///
/// Both buffers are automatically zeroized on drop and redacted in `Debug`.
#[derive(Zeroize, ZeroizeOnDrop)]
pub struct NormalizedBase32Secret {
    canonical_base32: String,
    raw_bytes: Vec<u8>,
}

impl NormalizedBase32Secret {
    /// Canonical uppercase unpadded Base32 string for vault storage.
    pub fn canonical_base32(&self) -> &str {
        &self.canonical_base32
    }

    /// Decoded raw HMAC key bytes.
    pub fn raw_bytes(&self) -> &[u8] {
        &self.raw_bytes
    }

    /// Consumes self and returns the canonical Base32 string wrapped in `Zeroizing`.
    pub fn into_canonical_zeroizing(self) -> Zeroizing<String> {
        Zeroizing::new(self.canonical_base32.clone())
    }
}

impl fmt::Debug for NormalizedBase32Secret {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("NormalizedBase32Secret")
            .field("byte_len", &self.raw_bytes.len())
            .field("canonical_base32", &"[REDACTED]")
            .finish_non_exhaustive()
    }
}

/// Strictly validates and decodes an RFC 4648 Base32 OTP secret.
///
/// Accepts ASCII whitespace and hyphens as human-entry separators and accepts
/// valid canonical RFC 4648 trailing `'='` padding. Rejects interior padding,
/// invalid characters, non-zero trailing pad bits, control characters, and keys
/// outside `[MIN_SECRET_BYTES, MAX_SECRET_BYTES]` (`10..=128` bytes).
pub fn decode_base32_secret(input: &str) -> Result<NormalizedBase32Secret, VaultError> {
    if input.len() > 1024 {
        return Err(VaultError::InvalidBase32Secret {
            reason: "secret input exceeds maximum allowed length".to_owned(),
        });
    }

    let mut cleaned = Zeroizing::new(String::with_capacity(input.len()));
    for ch in input.chars() {
        match ch {
            ' ' | '\t' | '\r' | '\n' | '-' => {}
            c if c.is_control() => {
                return Err(VaultError::InvalidBase32Secret {
                    reason: "secret contains disallowed control characters".to_owned(),
                });
            }
            c if c.is_ascii() => cleaned.push(c.to_ascii_uppercase()),
            _ => {
                return Err(VaultError::InvalidBase32Secret {
                    reason: "secret contains non-ASCII characters".to_owned(),
                });
            }
        }
    }

    if cleaned.is_empty() {
        return Err(VaultError::InvalidBase32Secret {
            reason: "secret must not be empty".to_owned(),
        });
    }

    let unpadded = if let Some(first_pad) = cleaned.find('=') {
        let pad_slice = &cleaned[first_pad..];
        if !pad_slice.bytes().all(|b| b == b'=') {
            return Err(VaultError::InvalidBase32Secret {
                reason: "padding characters may only appear at the end".to_owned(),
            });
        }
        if cleaned.len() % 8 != 0 {
            return Err(VaultError::InvalidBase32Secret {
                reason: "padded Base32 secret length must be a multiple of 8".to_owned(),
            });
        }
        let pad_len = pad_slice.len();
        if !matches!(pad_len, 1 | 3 | 4 | 6) {
            return Err(VaultError::InvalidBase32Secret {
                reason: "invalid RFC 4648 Base32 padding length".to_owned(),
            });
        }
        &cleaned[..first_pad]
    } else {
        if matches!(cleaned.len() % 8, 1 | 3 | 6) {
            return Err(VaultError::InvalidBase32Secret {
                reason: "invalid unpadded Base32 length".to_owned(),
            });
        }
        cleaned.as_str()
    };

    if unpadded.is_empty() {
        return Err(VaultError::InvalidBase32Secret {
            reason: "secret contains only padding".to_owned(),
        });
    }

    let mut decoded = BASE32_NOPAD
        .decode(unpadded.as_bytes())
        .map(Zeroizing::new)
        .map_err(|_| VaultError::InvalidBase32Secret {
            reason: "invalid RFC 4648 Base32 encoding or non-canonical trailing bits".to_owned(),
        })?;

    if decoded.len() < MIN_SECRET_BYTES {
        return Err(VaultError::InvalidBase32Secret {
            reason: format!("decoded secret must be at least {MIN_SECRET_BYTES} bytes (80 bits)"),
        });
    }

    if decoded.len() > MAX_SECRET_BYTES {
        return Err(VaultError::InvalidBase32Secret {
            reason: format!("decoded secret must not exceed {MAX_SECRET_BYTES} bytes (1024 bits)"),
        });
    }

    Ok(NormalizedBase32Secret {
        canonical_base32: unpadded.to_owned(),
        raw_bytes: core::mem::take(&mut *decoded),
    })
}

/// Validates whether `input` is a strictly valid Base32 OTP secret.
pub fn is_valid_base32_secret(input: &str) -> bool {
    decode_base32_secret(input).is_ok()
}
