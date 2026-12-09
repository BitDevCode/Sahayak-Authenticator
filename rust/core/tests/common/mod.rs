#![allow(dead_code)]

use std::collections::HashSet;
use std::sync::Mutex;

use hmac::{Hmac, Mac};
use sha2::Sha256;
use subtle::ConstantTimeEq;

use sahayak_core::VaultError;
use sahayak_core::vault::backoff::{BackoffIntegrityProvider, ClockSnapshot};

/// Deterministic in-memory `BackoffIntegrityProvider` for core verification tests.
pub struct MockBackoffIntegrityProvider {
    mac_key: [u8; 32],
    clock: Mutex<ClockSnapshot>,
    sentinels: Mutex<HashSet<String>>,
}

impl MockBackoffIntegrityProvider {
    pub fn new(initial_wall_epoch_s: i64) -> Self {
        Self {
            mac_key: [0xA5; 32],
            clock: Mutex::new(ClockSnapshot {
                boot_count: 1,
                elapsed_realtime_ms: 10_000,
                wall_epoch_s: initial_wall_epoch_s,
            }),
            sentinels: Mutex::new(HashSet::new()),
        }
    }

    pub fn advance_time_seconds(&self, seconds: u64) -> Result<(), VaultError> {
        let mut guard = self
            .clock
            .lock()
            .map_err(|_| VaultError::BackoffIntegrityError {
                message: "clock mutex poisoned".to_owned(),
            })?;
        guard.elapsed_realtime_ms = guard
            .elapsed_realtime_ms
            .saturating_add(seconds.saturating_mul(1000));
        guard.wall_epoch_s = guard
            .wall_epoch_s
            .saturating_add(i64::try_from(seconds).unwrap_or(i64::MAX));
        Ok(())
    }

    pub fn set_wall_clock(&self, new_wall_epoch_s: i64) -> Result<(), VaultError> {
        let mut guard = self
            .clock
            .lock()
            .map_err(|_| VaultError::BackoffIntegrityError {
                message: "clock mutex poisoned".to_owned(),
            })?;
        guard.wall_epoch_s = new_wall_epoch_s;
        Ok(())
    }

    pub fn simulate_reboot(
        &self,
        post_boot_elapsed_ms: u64,
        new_wall_epoch_s: i64,
    ) -> Result<(), VaultError> {
        let mut guard = self
            .clock
            .lock()
            .map_err(|_| VaultError::BackoffIntegrityError {
                message: "clock mutex poisoned".to_owned(),
            })?;
        guard.boot_count = guard.boot_count.saturating_add(1);
        guard.elapsed_realtime_ms = post_boot_elapsed_ms;
        guard.wall_epoch_s = new_wall_epoch_s;
        Ok(())
    }

    pub fn set_clock_snapshot(
        &self,
        boot_count: u64,
        elapsed_realtime_ms: u64,
        wall_epoch_s: i64,
    ) -> Result<(), VaultError> {
        let mut guard = self
            .clock
            .lock()
            .map_err(|_| VaultError::BackoffIntegrityError {
                message: "clock mutex poisoned".to_owned(),
            })?;
        guard.boot_count = boot_count;
        guard.elapsed_realtime_ms = elapsed_realtime_ms;
        guard.wall_epoch_s = wall_epoch_s;
        Ok(())
    }

    pub fn sentinel_count(&self) -> Result<usize, VaultError> {
        let guard = self
            .sentinels
            .lock()
            .map_err(|_| VaultError::BackoffIntegrityError {
                message: "sentinel mutex poisoned".to_owned(),
            })?;
        Ok(guard.len())
    }
}

impl BackoffIntegrityProvider for MockBackoffIntegrityProvider {
    fn clock_snapshot(&self) -> Result<ClockSnapshot, VaultError> {
        let guard = self
            .clock
            .lock()
            .map_err(|_| VaultError::BackoffIntegrityError {
                message: "clock mutex poisoned".to_owned(),
            })?;
        Ok(*guard)
    }

    fn compute_mac(&self, payload: &[u8]) -> Result<[u8; 32], VaultError> {
        let mut mac = Hmac::<Sha256>::new_from_slice(&self.mac_key).map_err(|_| {
            VaultError::BackoffIntegrityError {
                message: "failed to init mock HMAC".to_owned(),
            }
        })?;
        mac.update(payload);
        let bytes = mac.finalize().into_bytes();
        let arr: [u8; 32] =
            bytes
                .as_slice()
                .try_into()
                .map_err(|_| VaultError::BackoffIntegrityError {
                    message: "unexpected MAC length".to_owned(),
                })?;
        Ok(arr)
    }

    fn verify_mac(&self, payload: &[u8], expected_mac: &[u8; 32]) -> Result<bool, VaultError> {
        let computed = self.compute_mac(payload)?;
        Ok(bool::from(computed.ct_eq(expected_mac)))
    }

    fn has_vault_sentinel(&self, vault_id: &str) -> Result<bool, VaultError> {
        let guard = self
            .sentinels
            .lock()
            .map_err(|_| VaultError::BackoffIntegrityError {
                message: "sentinel mutex poisoned".to_owned(),
            })?;
        Ok(guard.contains(vault_id))
    }

    fn register_vault_sentinel(&self, vault_id: &str) -> Result<(), VaultError> {
        let mut guard = self
            .sentinels
            .lock()
            .map_err(|_| VaultError::BackoffIntegrityError {
                message: "sentinel mutex poisoned".to_owned(),
            })?;
        guard.insert(vault_id.to_owned());
        Ok(())
    }
}
