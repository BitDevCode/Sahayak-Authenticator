use core::fmt;
use std::collections::HashSet;

use url::Url;
use zeroize::{Zeroize, ZeroizeOnDrop, Zeroizing};

use crate::error::VaultError;
use crate::otp::base32::decode_base32_secret;
use crate::otp::{
    DEFAULT_OTP_DIGITS, DEFAULT_TOTP_PERIOD_SECONDS, HashAlgorithm, MAX_OTP_DIGITS,
    MAX_TOTP_PERIOD_SECONDS, MIN_OTP_DIGITS, MIN_TOTP_PERIOD_SECONDS, OtpType,
};

/// Maximum accepted raw `otpauth://` URI byte length (`DoS` protection).
pub const MAX_OTPAUTH_URI_LEN: usize = 2048;

/// Maximum sanitized character length for issuer and account labels.
pub const MAX_LABEL_CHARS: usize = 128;

/// Parsed and strictly validated `otpauth://` URI payload.
///
/// The normalized Base32 secret is scrubbed on drop and redacted in `Debug`.
#[derive(Zeroize, ZeroizeOnDrop)]
pub struct ParsedOtpAuthUri {
    #[zeroize(skip)]
    pub otp_type: OtpType,
    #[zeroize(skip)]
    pub issuer: String,
    #[zeroize(skip)]
    pub account_name: String,
    secret_base32: String,
    #[zeroize(skip)]
    pub algorithm: HashAlgorithm,
    #[zeroize(skip)]
    pub digits: u8,
    #[zeroize(skip)]
    pub period: u32,
    #[zeroize(skip)]
    pub counter: u64,
}

impl ParsedOtpAuthUri {
    /// Returns the canonical Base32 secret wrapped in `Zeroizing`.
    pub fn secret_base32_zeroizing(&self) -> Zeroizing<String> {
        Zeroizing::new(self.secret_base32.clone())
    }

    /// Returns a secret-free preview suitable for UI display before saving.
    pub fn preview(&self) -> OtpAuthPreview {
        OtpAuthPreview {
            otp_type: self.otp_type,
            issuer: self.issuer.clone(),
            account_name: self.account_name.clone(),
            algorithm: self.algorithm,
            digits: self.digits,
            period: self.period,
            counter: self.counter,
        }
    }
}

impl fmt::Debug for ParsedOtpAuthUri {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("ParsedOtpAuthUri")
            .field("otp_type", &self.otp_type)
            .field("issuer", &self.issuer)
            .field("account_name", &self.account_name)
            .field("secret_base32", &"[REDACTED]")
            .field("algorithm", &self.algorithm)
            .field("digits", &self.digits)
            .field("period", &self.period)
            .field("counter", &self.counter)
            .finish()
    }
}

/// Secret-free metadata preview parsed from an `otpauth://` URI.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OtpAuthPreview {
    pub otp_type: OtpType,
    pub issuer: String,
    pub account_name: String,
    pub algorithm: HashAlgorithm,
    pub digits: u8,
    pub period: u32,
    pub counter: u64,
}

/// Parses and validates an untrusted `otpauth://` URI string.
pub fn parse_otpauth_uri(raw_uri: &str) -> Result<ParsedOtpAuthUri, VaultError> {
    let trimmed = raw_uri.trim();
    if trimmed.is_empty() {
        return Err(VaultError::InvalidOtpUri {
            reason: "URI must not be empty".to_owned(),
        });
    }
    if trimmed.len() > MAX_OTPAUTH_URI_LEN {
        return Err(VaultError::InvalidOtpUri {
            reason: format!("URI exceeds maximum allowed length of {MAX_OTPAUTH_URI_LEN} bytes"),
        });
    }
    if trimmed.chars().any(char::is_control) {
        return Err(VaultError::InvalidOtpUri {
            reason: "URI contains disallowed control characters".to_owned(),
        });
    }

    if trimmed.contains('#') {
        return Err(VaultError::InvalidOtpUri {
            reason: "URI must not contain a fragment".to_owned(),
        });
    }

    // Split before `Url::parse` so `?secret=...` is never copied into `url::Url`'s
    // unzeroized internal `String`.
    let (uri_prefix, raw_query) = trimmed.split_once('?').unwrap_or((trimmed, ""));

    let parsed = Url::parse(uri_prefix).map_err(|_| VaultError::InvalidOtpUri {
        reason: "malformed URI syntax".to_owned(),
    })?;

    if parsed.scheme() != "otpauth" {
        return Err(VaultError::InvalidOtpUri {
            reason: "URI scheme must be otpauth".to_owned(),
        });
    }
    if !parsed.username().is_empty() || parsed.password().is_some() {
        return Err(VaultError::InvalidOtpUri {
            reason: "URI must not contain userinfo credentials".to_owned(),
        });
    }
    if parsed.port().is_some() {
        return Err(VaultError::InvalidOtpUri {
            reason: "URI must not contain a port".to_owned(),
        });
    }
    if parsed.fragment().is_some() {
        return Err(VaultError::InvalidOtpUri {
            reason: "URI must not contain a fragment".to_owned(),
        });
    }

    let otp_type = match parsed.host_str() {
        Some("totp") => OtpType::Totp,
        Some("hotp") => OtpType::Hotp,
        _ => {
            return Err(VaultError::InvalidOtpUri {
                reason: "URI type must be 'totp' or 'hotp'".to_owned(),
            });
        }
    };

    let raw_label = parsed.path().trim_start_matches('/');
    if raw_label.is_empty() {
        return Err(VaultError::InvalidOtpUri {
            reason: "URI label path must not be empty".to_owned(),
        });
    }
    let decoded_label = percent_decode_utf8(raw_label)?;
    let (path_issuer, account_name_raw) = match decoded_label.split_once(':') {
        Some((iss, acc)) => (sanitize_label(iss), sanitize_label(acc)),
        None => (String::new(), sanitize_label(&decoded_label)),
    };

    let mut seen_keys = HashSet::new();
    let mut secret_raw: Option<Zeroizing<String>> = None;
    let mut query_issuer: Option<String> = None;
    let mut algorithm = HashAlgorithm::Sha1;
    let mut digits = DEFAULT_OTP_DIGITS;
    let mut period = DEFAULT_TOTP_PERIOD_SECONDS;
    let mut counter: Option<u64> = None;

    for pair in raw_query.split('&') {
        if pair.is_empty() {
            continue;
        }
        let (raw_key, raw_val) = pair.split_once('=').unwrap_or((pair, ""));
        let decoded_key = decode_query_component(raw_key)?;
        let lower_key = decoded_key.to_ascii_lowercase();
        if matches!(
            lower_key.as_str(),
            "secret" | "issuer" | "algorithm" | "digits" | "period" | "counter"
        ) && !seen_keys.insert(lower_key.clone())
        {
            return Err(VaultError::InvalidOtpUri {
                reason: format!("duplicate query parameter '{lower_key}'"),
            });
        }

        match lower_key.as_str() {
            "secret" => {
                secret_raw = Some(decode_query_component(raw_val)?);
            }
            "issuer" => {
                let value = decode_query_component(raw_val)?;
                let sanitized = sanitize_label(&value);
                if !sanitized.is_empty() {
                    query_issuer = Some(sanitized);
                }
            }
            "algorithm" => {
                let value = decode_query_component(raw_val)?;
                algorithm = HashAlgorithm::parse_otpauth(&value).ok_or_else(|| {
                    VaultError::InvalidOtpUri {
                        reason: format!("unsupported algorithm '{}'", sanitize_label(&value)),
                    }
                })?;
            }
            "digits" => {
                let value = decode_query_component(raw_val)?;
                let parsed_digits =
                    value
                        .trim()
                        .parse::<u8>()
                        .map_err(|_| VaultError::InvalidOtpUri {
                            reason: "digits parameter must be an integer".to_owned(),
                        })?;
                if !(MIN_OTP_DIGITS..=MAX_OTP_DIGITS).contains(&parsed_digits) {
                    return Err(VaultError::InvalidOtpUri {
                        reason: format!(
                            "digits must be between {MIN_OTP_DIGITS} and {MAX_OTP_DIGITS}"
                        ),
                    });
                }
                digits = parsed_digits;
            }
            "period" => {
                let value = decode_query_component(raw_val)?;
                let parsed_period =
                    value
                        .trim()
                        .parse::<u32>()
                        .map_err(|_| VaultError::InvalidOtpUri {
                            reason: "period parameter must be a positive integer".to_owned(),
                        })?;
                if !(MIN_TOTP_PERIOD_SECONDS..=MAX_TOTP_PERIOD_SECONDS).contains(&parsed_period) {
                    return Err(VaultError::InvalidOtpUri {
                        reason: format!(
                            "period must be between {MIN_TOTP_PERIOD_SECONDS} and {MAX_TOTP_PERIOD_SECONDS}s"
                        ),
                    });
                }
                period = parsed_period;
            }
            "counter" => {
                let value = decode_query_component(raw_val)?;
                let parsed_counter =
                    value
                        .trim()
                        .parse::<u64>()
                        .map_err(|_| VaultError::InvalidOtpUri {
                            reason: "counter parameter must be a non-negative 64-bit integer"
                                .to_owned(),
                        })?;
                counter = Some(parsed_counter);
            }
            _ => {
                // Ignore unknown non-security extension query parameters safely.
            }
        }
    }

    let secret_str = secret_raw.ok_or_else(|| VaultError::InvalidOtpUri {
        reason: "missing required 'secret' parameter".to_owned(),
    })?;
    let normalized_secret = decode_base32_secret(&secret_str)?;

    let final_counter = match otp_type {
        OtpType::Hotp => counter.ok_or_else(|| VaultError::InvalidOtpUri {
            reason: "HOTP URI requires a 'counter' parameter".to_owned(),
        })?,
        OtpType::Totp => counter.unwrap_or(0),
    };

    let issuer = query_issuer.unwrap_or(path_issuer);
    let account_name = account_name_raw;

    if issuer.is_empty() && account_name.is_empty() {
        return Err(VaultError::InvalidOtpUri {
            reason: "URI must specify an issuer or account name".to_owned(),
        });
    }

    Ok(ParsedOtpAuthUri {
        otp_type,
        issuer,
        account_name,
        secret_base32: normalized_secret.canonical_base32().to_owned(),
        algorithm,
        digits,
        period,
        counter: final_counter,
    })
}

/// Strips Unicode control characters, trims whitespace, and caps character length.
pub fn sanitize_label(input: &str) -> String {
    input
        .chars()
        .filter(|c| !c.is_control())
        .collect::<String>()
        .trim()
        .chars()
        .take(MAX_LABEL_CHARS)
        .collect()
}

fn decode_query_component(input: &str) -> Result<Zeroizing<String>, VaultError> {
    let bytes = input.as_bytes();
    let mut out = Zeroizing::new(Vec::with_capacity(bytes.len()));
    let mut i = 0;

    while i < bytes.len() {
        match bytes[i] {
            b'+' => {
                out.push(b' ');
                i += 1;
            }
            b'%' => {
                let hi = bytes
                    .get(i + 1)
                    .copied()
                    .and_then(hex_nibble)
                    .ok_or_else(|| VaultError::InvalidOtpUri {
                        reason: "invalid percent-encoding in URI query parameter".to_owned(),
                    })?;
                let lo = bytes
                    .get(i + 2)
                    .copied()
                    .and_then(hex_nibble)
                    .ok_or_else(|| VaultError::InvalidOtpUri {
                        reason: "invalid percent-encoding in URI query parameter".to_owned(),
                    })?;
                out.push((hi << 4) | lo);
                i += 3;
            }
            byte => {
                out.push(byte);
                i += 1;
            }
        }
    }

    match String::from_utf8(core::mem::take(&mut *out)) {
        Ok(decoded) => Ok(Zeroizing::new(decoded)),
        Err(err) => {
            let _scrubbed = Zeroizing::new(err.into_bytes());
            Err(VaultError::InvalidOtpUri {
                reason: "URI query parameter is not valid UTF-8".to_owned(),
            })
        }
    }
}

fn percent_decode_utf8(input: &str) -> Result<String, VaultError> {
    let bytes = input.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;

    while i < bytes.len() {
        if bytes[i] == b'%' {
            let hi = bytes
                .get(i + 1)
                .copied()
                .and_then(hex_nibble)
                .ok_or_else(|| VaultError::InvalidOtpUri {
                    reason: "invalid percent-encoding in URI label".to_owned(),
                })?;
            let lo = bytes
                .get(i + 2)
                .copied()
                .and_then(hex_nibble)
                .ok_or_else(|| VaultError::InvalidOtpUri {
                    reason: "invalid percent-encoding in URI label".to_owned(),
                })?;
            out.push((hi << 4) | lo);
            i += 3;
        } else {
            out.push(bytes[i]);
            i += 1;
        }
    }

    String::from_utf8(out).map_err(|_| VaultError::InvalidOtpUri {
        reason: "URI label is not valid UTF-8".to_owned(),
    })
}

const fn hex_nibble(byte: u8) -> Option<u8> {
    match byte {
        b'0'..=b'9' => Some(byte - b'0'),
        b'a'..=b'f' => Some(byte - b'a' + 10),
        b'A'..=b'F' => Some(byte - b'A' + 10),
        _ => None,
    }
}
