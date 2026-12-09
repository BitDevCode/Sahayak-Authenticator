use std::path::Path;

use data_encoding::BASE64;
use serde::{Deserialize, Serialize};

use crate::error::VaultError;
use crate::vault::atomic_write_file;

const BACKOFF_STATE_VERSION_V1: u16 = 1;
const LOCKOUT_THRESHOLD_ATTEMPTS: u32 = 5;
const TAMPER_FAILED_ATTEMPTS: u32 = 7;

/// Lockout duration tiers in seconds:
/// - Attempts 1..=4: 0s
/// - Attempt 5: 30s
/// - Attempt 6: 2m (120s)
/// - Attempt 7+: 15m (900s)
pub const LOCKOUT_TIER_1_SECONDS: u64 = 30;
pub const LOCKOUT_TIER_2_SECONDS: u64 = 120;
pub const LOCKOUT_TIER_3_SECONDS: u64 = 900;

/// Returns the enforced lockout duration in seconds for `failed_attempts`.
pub const fn cooldown_seconds_for_attempts(failed_attempts: u32) -> u64 {
    match failed_attempts {
        0..=4 => 0,
        5 => LOCKOUT_TIER_1_SECONDS,
        6 => LOCKOUT_TIER_2_SECONDS,
        _ => LOCKOUT_TIER_3_SECONDS,
    }
}

/// Platform clock snapshot used to defeat wall-clock rollback and reboot lockout bypasses.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ClockSnapshot {
    pub boot_count: u64,
    pub elapsed_realtime_ms: u64,
    pub wall_epoch_s: i64,
}

/// Platform-agnostic integrity & monotonic clock provider for persistent unlock backoff.
///
/// - Android: Android Keystore `HmacSHA256` + `SystemClock.elapsedRealtime()` + `BOOT_COUNT`.
/// - Windows/Linux: OS keychain/TPM HMAC + monotonic uptime.
/// - Tests: Deterministic in-memory mock implementation.
pub trait BackoffIntegrityProvider: Send + Sync {
    fn clock_snapshot(&self) -> Result<ClockSnapshot, VaultError>;
    fn compute_mac(&self, payload: &[u8]) -> Result<[u8; 32], VaultError>;
    fn verify_mac(&self, payload: &[u8], expected_mac: &[u8; 32]) -> Result<bool, VaultError>;
    fn has_vault_sentinel(&self, vault_id: &str) -> Result<bool, VaultError>;
    fn register_vault_sentinel(&self, vault_id: &str) -> Result<(), VaultError>;
}

/// Result of evaluating persisted backoff state.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct BackoffEvaluation {
    pub failed_attempts: u32,
    pub lockout_remaining_seconds: u64,
    pub was_tampered: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct PersistedBackoffState {
    version: u16,
    vault_id: String,
    failed_attempts: u32,
    boot_count: u64,
    locked_until_elapsed_ms: u64,
    locked_until_wall_epoch_s: i64,
    hmac_b64: String,
}

impl PersistedBackoffState {
    fn canonical_mac_input(&self) -> Vec<u8> {
        format!(
            "sahayak-v1-backoff:{}:{}:{}:{}:{}:{}",
            self.version,
            self.vault_id,
            self.failed_attempts,
            self.boot_count,
            self.locked_until_elapsed_ms,
            self.locked_until_wall_epoch_s,
        )
        .into_bytes()
    }
}

/// Evaluates the current backoff state for `vault_id`.
///
/// Detects missing or tampered `backoff_state.json` files when the vault sentinel is registered,
/// enforcing the maximum 15-minute cooldown and re-sealing an authenticated state file atomically.
pub fn evaluate_backoff_state(
    backoff_path: &Path,
    vault_id: &str,
    integrity: &dyn BackoffIntegrityProvider,
) -> Result<BackoffEvaluation, VaultError> {
    let clock = integrity.clock_snapshot()?;

    if !backoff_path.exists() {
        if integrity.has_vault_sentinel(vault_id)? {
            enforce_tamper_lockout(backoff_path, vault_id, clock, integrity)?;
            return Ok(BackoffEvaluation {
                failed_attempts: TAMPER_FAILED_ATTEMPTS,
                lockout_remaining_seconds: LOCKOUT_TIER_3_SECONDS,
                was_tampered: true,
            });
        }
        return Ok(BackoffEvaluation {
            failed_attempts: 0,
            lockout_remaining_seconds: 0,
            was_tampered: false,
        });
    }

    let raw_bytes = std::fs::read(backoff_path).map_err(|err| VaultError::IoError {
        message: format!("failed to read backoff state: {err}"),
    })?;

    let Some(state) = parse_and_verify_state(&raw_bytes, vault_id, integrity)? else {
        enforce_tamper_lockout(backoff_path, vault_id, clock, integrity)?;
        return Ok(BackoffEvaluation {
            failed_attempts: TAMPER_FAILED_ATTEMPTS,
            lockout_remaining_seconds: LOCKOUT_TIER_3_SECONDS,
            was_tampered: true,
        });
    };

    let remaining = compute_remaining_lockout_seconds(&state, clock);
    Ok(BackoffEvaluation {
        failed_attempts: state.failed_attempts,
        lockout_remaining_seconds: remaining,
        was_tampered: false,
    })
}

/// Records one failed authentication attempt, computes the next exponential backoff tier,
/// and atomically persists the newly signed `backoff_state.json`.
pub fn record_failed_attempt(
    backoff_path: &Path,
    vault_id: &str,
    integrity: &dyn BackoffIntegrityProvider,
) -> Result<(u32, u64), VaultError> {
    let eval = evaluate_backoff_state(backoff_path, vault_id, integrity)?;
    if eval.lockout_remaining_seconds > 0 {
        return Ok((eval.failed_attempts, eval.lockout_remaining_seconds));
    }

    let clock = integrity.clock_snapshot()?;
    let next_attempts = eval.failed_attempts.saturating_add(1);
    let cooldown = cooldown_seconds_for_attempts(next_attempts);

    let (locked_until_elapsed_ms, locked_until_wall_epoch_s) = if cooldown > 0 {
        let cooldown_ms = cooldown.saturating_mul(1000);
        let cooldown_i64 = i64::try_from(cooldown).unwrap_or(i64::MAX);
        (
            clock.elapsed_realtime_ms.saturating_add(cooldown_ms),
            clock.wall_epoch_s.saturating_add(cooldown_i64),
        )
    } else {
        (0, 0)
    };

    persist_signed_state(
        backoff_path,
        vault_id,
        next_attempts,
        clock.boot_count,
        locked_until_elapsed_ms,
        locked_until_wall_epoch_s,
        integrity,
    )?;

    Ok((next_attempts, cooldown))
}

/// Atomically initializes or resets `backoff_state.json` to `0` failed attempts.
pub fn reset_backoff_state(
    backoff_path: &Path,
    vault_id: &str,
    integrity: &dyn BackoffIntegrityProvider,
) -> Result<(), VaultError> {
    let clock = integrity.clock_snapshot()?;
    persist_signed_state(backoff_path, vault_id, 0, clock.boot_count, 0, 0, integrity)
}

fn enforce_tamper_lockout(
    backoff_path: &Path,
    vault_id: &str,
    clock: ClockSnapshot,
    integrity: &dyn BackoffIntegrityProvider,
) -> Result<(), VaultError> {
    let cooldown_ms = LOCKOUT_TIER_3_SECONDS.saturating_mul(1000);
    let cooldown_i64 = i64::try_from(LOCKOUT_TIER_3_SECONDS).unwrap_or(i64::MAX);
    persist_signed_state(
        backoff_path,
        vault_id,
        TAMPER_FAILED_ATTEMPTS,
        clock.boot_count,
        clock.elapsed_realtime_ms.saturating_add(cooldown_ms),
        clock.wall_epoch_s.saturating_add(cooldown_i64),
        integrity,
    )
}

fn parse_and_verify_state(
    raw_bytes: &[u8],
    expected_vault_id: &str,
    integrity: &dyn BackoffIntegrityProvider,
) -> Result<Option<PersistedBackoffState>, VaultError> {
    let Ok(state) = serde_json::from_slice::<PersistedBackoffState>(raw_bytes) else {
        return Ok(None);
    };
    if state.version != BACKOFF_STATE_VERSION_V1 || state.vault_id != expected_vault_id {
        return Ok(None);
    }
    let Ok(mac_vec) = BASE64.decode(state.hmac_b64.as_bytes()) else {
        return Ok(None);
    };
    let Ok(mac_arr) = <[u8; 32]>::try_from(mac_vec.as_slice()) else {
        return Ok(None);
    };

    let valid = integrity.verify_mac(&state.canonical_mac_input(), &mac_arr)?;
    if !valid {
        return Ok(None);
    }
    Ok(Some(state))
}

fn compute_remaining_lockout_seconds(state: &PersistedBackoffState, clock: ClockSnapshot) -> u64 {
    if state.failed_attempts < LOCKOUT_THRESHOLD_ATTEMPTS || state.locked_until_elapsed_ms == 0 {
        return 0;
    }

    let tier_cooldown = cooldown_seconds_for_attempts(state.failed_attempts);

    if clock.boot_count == state.boot_count {
        if clock.elapsed_realtime_ms >= state.locked_until_elapsed_ms {
            return 0;
        }
        let diff_ms = state
            .locked_until_elapsed_ms
            .saturating_sub(clock.elapsed_realtime_ms);
        if diff_ms <= tier_cooldown.saturating_mul(1000) {
            return diff_ms.div_ceil(1000);
        }
        // Monotonic uptime reset while boot_count stayed unchanged (e.g., BOOT_COUNT unavailable
        // and fixed at 0 across reboot). Fall through to the reboot branch to bound lockout.
    }

    // Device rebooted or monotonic uptime reset: enforce both wall-clock remaining (bounded to
    // the tier cooldown to survive RTC resets) and post-boot monotonic uptime so advancing the
    // clock + rebooting cannot bypass an active lockout.
    let wall_remaining = if state.locked_until_wall_epoch_s > clock.wall_epoch_s {
        let diff = state
            .locked_until_wall_epoch_s
            .saturating_sub(clock.wall_epoch_s);
        u64::try_from(diff)
            .unwrap_or(tier_cooldown)
            .min(tier_cooldown)
    } else {
        0
    };
    let elapsed_since_boot_s = clock.elapsed_realtime_ms / 1000;
    let boot_remaining = tier_cooldown.saturating_sub(elapsed_since_boot_s);
    wall_remaining.max(boot_remaining)
}

fn persist_signed_state(
    backoff_path: &Path,
    vault_id: &str,
    failed_attempts: u32,
    boot_count: u64,
    locked_until_elapsed_ms: u64,
    locked_until_wall_epoch_s: i64,
    integrity: &dyn BackoffIntegrityProvider,
) -> Result<(), VaultError> {
    let mut state = PersistedBackoffState {
        version: BACKOFF_STATE_VERSION_V1,
        vault_id: vault_id.to_owned(),
        failed_attempts,
        boot_count,
        locked_until_elapsed_ms,
        locked_until_wall_epoch_s,
        hmac_b64: String::new(),
    };
    let mac = integrity.compute_mac(&state.canonical_mac_input())?;
    state.hmac_b64 = BASE64.encode(&mac);

    let encoded = serde_json::to_vec(&state).map_err(|err| VaultError::IoError {
        message: format!("failed to serialize backoff state: {err}"),
    })?;
    atomic_write_file(backoff_path, &encoded)
}
