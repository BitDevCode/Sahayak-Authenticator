pub mod base32;
pub mod hotp;
pub mod totp;

use serde::{Deserialize, Serialize};

pub const MIN_OTP_DIGITS: u8 = 6;
pub const MAX_OTP_DIGITS: u8 = 8;
pub const DEFAULT_OTP_DIGITS: u8 = 6;

pub const MIN_TOTP_PERIOD_SECONDS: u32 = 1;
pub const MAX_TOTP_PERIOD_SECONDS: u32 = 86_400;
pub const DEFAULT_TOTP_PERIOD_SECONDS: u32 = 30;

/// Supported One-Time Password protocols.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum OtpType {
    Totp,
    Hotp,
}

/// Supported HMAC hash algorithms for RFC 4226 / RFC 6238.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "UPPERCASE")]
pub enum HashAlgorithm {
    Sha1,
    Sha256,
    Sha512,
}

impl HashAlgorithm {
    /// Parses a case-insensitive algorithm identifier from an `otpauth://` URI.
    pub fn parse_otpauth(value: &str) -> Option<Self> {
        match value.trim().to_ascii_uppercase().as_str() {
            "SHA1" | "SHA-1" => Some(Self::Sha1),
            "SHA256" | "SHA-256" => Some(Self::Sha256),
            "SHA512" | "SHA-512" => Some(Self::Sha512),
            _ => None,
        }
    }
}

/// Groups numeric OTP digits for scannable monospace presentation.
///
/// - 6 digits: `"482 910"`
/// - 7 digits: `"482 9103"`
/// - 8 digits: `"4829 1034"`
pub fn format_otp_code(raw: &str) -> String {
    if !raw.is_ascii() {
        return raw.to_owned();
    }
    match raw.len() {
        6 | 7 => format!("{} {}", &raw[..3], &raw[3..]),
        8 => format!("{} {}", &raw[..4], &raw[4..]),
        _ => raw.to_owned(),
    }
}
