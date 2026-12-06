use crate::error::VaultError;
use crate::otp::hotp::generate_hotp;
use crate::otp::{
    HashAlgorithm, MAX_TOTP_PERIOD_SECONDS, MIN_TOTP_PERIOD_SECONDS, format_otp_code,
};

/// Threshold in seconds below which the UI countdown turns error-red.
pub const EXPIRING_SOON_THRESHOLD_SECONDS: u32 = 5;

/// Computed RFC 6238 TOTP code and countdown metadata for a given Unix timestamp.
#[derive(Debug, Clone, PartialEq)]
pub struct TotpSnapshot {
    pub raw_code: String,
    pub formatted_code: String,
    pub time_step: u64,
    pub period_seconds: u32,
    pub remaining_seconds: u32,
    pub progress: f64,
    pub is_expiring_soon: bool,
}

/// Generates an RFC 6238 TOTP code using full 64-bit unsigned time-step math.
///
/// Safe past Year 2038 (`2^31 - 1`) up to `i64::MAX`.
pub fn generate_totp(
    secret: &[u8],
    unix_timestamp_s: i64,
    period_seconds: u32,
    algorithm: HashAlgorithm,
    digits: u8,
) -> Result<TotpSnapshot, VaultError> {
    if !(MIN_TOTP_PERIOD_SECONDS..=MAX_TOTP_PERIOD_SECONDS).contains(&period_seconds) {
        return Err(VaultError::InvalidAccountParameters {
            reason: format!(
                "TOTP period must be between {MIN_TOTP_PERIOD_SECONDS} and {MAX_TOTP_PERIOD_SECONDS}s, got {period_seconds}"
            ),
        });
    }

    let ts_u64 = u64::try_from(unix_timestamp_s).map_err(|_| {
        VaultError::InvalidAccountParameters {
            reason: "Unix timestamp must be non-negative".to_owned(),
        }
    })?;

    let period_u64 = u64::from(period_seconds);
    let time_step = ts_u64 / period_u64;
    let elapsed_u64 = ts_u64 % period_u64;
    let elapsed_u32 = u32::try_from(elapsed_u64).map_err(|_| {
        VaultError::InvalidAccountParameters {
            reason: "TOTP elapsed seconds overflow".to_owned(),
        }
    })?;

    let remaining_seconds = period_seconds.saturating_sub(elapsed_u32);
    let progress = f64::from(remaining_seconds) / f64::from(period_seconds);
    let raw_code = generate_hotp(secret, time_step, algorithm, digits)?;
    let formatted_code = format_otp_code(&raw_code);

    Ok(TotpSnapshot {
        raw_code,
        formatted_code,
        time_step,
        period_seconds,
        remaining_seconds,
        progress,
        is_expiring_soon: remaining_seconds < EXPIRING_SOON_THRESHOLD_SECONDS,
    })
}
