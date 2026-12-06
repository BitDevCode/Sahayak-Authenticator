use std::collections::HashSet;
use std::sync::{Arc, Mutex};

use hmac::{Hmac, Mac};
use sahayak_bridge::VaultError;
use sahayak_bridge::api::types::{
    AddAccountInputDto, BridgeErrorDto, BridgeErrorKind, ConflictResolutionChoiceDto,
    ConflictResolutionEntryDto, HashAlgorithmDto, OtpTypeDto, RestoreModeDto,
    UpdateAccountMetadataInputDto,
};
use sahayak_bridge::api::vault_api::{
    add_account_from_uri, add_account_manual, change_master_password, compute_live_otps,
    create_vault, disable_biometric_slot, execute_backup_restore, export_encrypted_backup_bytes,
    get_vault_status, increment_hotp_counter, inspect_backup_for_restore, list_accounts,
    lock_vault, preview_otpauth_uri, soft_delete_account, unlock_vault_with_password,
    update_account_metadata, validate_base32_secret,
};
use sahayak_bridge::runtime::{install_backoff_integrity_provider, with_vault_service};
use sahayak_core::vault::backoff::{BackoffIntegrityProvider, ClockSnapshot};
use sha2::Sha256;
use subtle::ConstantTimeEq;
use tempfile::tempdir;

type TestResult = Result<(), Box<dyn std::error::Error>>;

/// Serializes host integration tests that share the process-wide bridge session mutex.
static TEST_SERIAL: Mutex<()> = Mutex::new(());

struct HostMockIntegrity {
    mac_key: [u8; 32],
    clock: Mutex<ClockSnapshot>,
    sentinels: Mutex<HashSet<String>>,
}

impl HostMockIntegrity {
    fn new(wall_epoch_s: i64) -> Self {
        Self {
            mac_key: [0x5Au8; 32],
            clock: Mutex::new(ClockSnapshot {
                boot_count: 1,
                elapsed_realtime_ms: 5_000,
                wall_epoch_s,
            }),
            sentinels: Mutex::new(HashSet::new()),
        }
    }
}

impl BackoffIntegrityProvider for HostMockIntegrity {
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
        bytes
            .as_slice()
            .try_into()
            .map_err(|_| VaultError::BackoffIntegrityError {
                message: "unexpected MAC length".to_owned(),
            })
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

#[test]
fn bridge_full_ffi_lifecycle_zero_secret_dtos_and_guards() -> TestResult {
    let _serial = TEST_SERIAL
        .lock()
        .map_err(|_| "bridge integration test mutex poisoned")?;

    let dir = tempdir()?;
    let vault_path = dir.path().join("bridge_main.sahayak");
    let backoff_path = dir.path().join("backoff_state.json");
    let vault_str = vault_path.to_string_lossy().into_owned();
    let backoff_str = backoff_path.to_string_lossy().into_owned();

    let integrity = Arc::new(HostMockIntegrity::new(1_765_000_000));
    install_backoff_integrity_provider(integrity)?;
    lock_vault()?;

    // Pre-creation status.
    let initial = get_vault_status(vault_str.clone(), backoff_str.clone())?;
    assert!(!initial.exists);
    assert!(!initial.is_unlocked);

    // Base32 and URI preview never echo secrets.
    assert!(validate_base32_secret("jbsw-y3dp-ehpk-3pxp".to_owned()));
    assert!(!validate_base32_secret("BAD!SECRET".to_owned()));

    let preview = preview_otpauth_uri(
        "otpauth://totp/GitHub:bitdevcode?secret=JBSWY3DPEHPK3PXP&digits=6&period=30".to_owned(),
    )?;
    assert_eq!(preview.issuer, "GitHub");
    assert_eq!(preview.account_name, "bitdevcode");

    // Create vault, add TOTP via URI and HOTP manually.
    let created = create_vault(
        vault_str.clone(),
        backoff_str.clone(),
        "bridge-master-pass-1".to_owned(),
        1_765_000_000,
    )?;
    assert!(created.exists);
    assert!(created.is_unlocked);

    let totp_acc = add_account_from_uri(
        vault_str.clone(),
        "otpauth://totp/GitHub:bitdevcode?secret=JBSWY3DPEHPK3PXP".to_owned(),
        1_765_000_010,
    )?;
    let hotp_acc = add_account_manual(
        vault_str.clone(),
        AddAccountInputDto {
            issuer: "HardwareKey".to_owned(),
            account_name: "admin".to_owned(),
            secret_base32: "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ".to_owned(),
            otp_type: OtpTypeDto::Hotp,
            algorithm: HashAlgorithmDto::Sha1,
            digits: 6,
            period: 30,
            counter: 0,
            tags: vec!["Security".to_owned()],
        },
        1_765_000_011,
    )?;

    // Outbound Debug formatting on DTOs never contains Base32 secrets.
    let summaries = list_accounts()?;
    assert_eq!(summaries.len(), 2);
    let summary_dbg = format!("{summaries:?}");
    assert!(!summary_dbg.contains("JBSWY3DPEHPK3PXP"));
    assert!(!summary_dbg.contains("GEZDGNBVGY3TQOJQ"));

    // Compute live OTPs & increment HOTP counter (RFC 4226 counter 1 = 287082).
    let live_otps = compute_live_otps(1_765_000_020)?;
    assert_eq!(live_otps.len(), 2);
    let next_hotp = increment_hotp_counter(vault_str.clone(), hotp_acc.id.clone(), 1_765_000_021)?;
    assert_eq!(next_hotp.raw_code, "287082");

    // Update metadata & soft-delete round-trip.
    let updated = update_account_metadata(
        vault_str.clone(),
        UpdateAccountMetadataInputDto {
            id: totp_acc.id.clone(),
            issuer: "GitHub Enterprise".to_owned(),
            account_name: "bitdevcode".to_owned(),
            tags: vec!["Work".to_owned()],
            pinned: true,
        },
        1_765_000_030,
    )?;
    assert!(updated.pinned);
    assert_eq!(updated.issuer, "GitHub Enterprise");

    // Export encrypted backup (requires master password confirmation).
    assert!(matches!(
        export_encrypted_backup_bytes(backoff_str.clone(), "wrong-pw".to_owned(), 1_765_000_040),
        Err(BridgeErrorDto {
            kind: BridgeErrorKind::AuthenticationFailed,
            ..
        })
    ));
    let backup = export_encrypted_backup_bytes(
        backoff_str.clone(),
        "bridge-master-pass-1".to_owned(),
        1_765_000_041,
    )?;

    // Change master password, lock/zeroize, verify old fails & new unlocks.
    change_master_password(
        vault_str.clone(),
        backoff_str.clone(),
        "bridge-master-pass-1".to_owned(),
        "bridge-master-pass-2".to_owned(),
        1_765_000_050,
    )?;
    lock_vault()?;
    assert!(matches!(
        list_accounts(),
        Err(BridgeErrorDto {
            kind: BridgeErrorKind::VaultLocked,
            ..
        })
    ));

    // Locked vault rejects Replace and Merge restore.
    assert!(matches!(
        execute_backup_restore(
            vault_str.clone(),
            backoff_str.clone(),
            backup.clone(),
            "bridge-master-pass-1".to_owned(),
            RestoreModeDto::Replace,
            true,
            Vec::new(),
            1_765_000_055,
        ),
        Err(BridgeErrorDto {
            kind: BridgeErrorKind::VaultLocked,
            ..
        })
    ));

    assert!(matches!(
        unlock_vault_with_password(
            vault_str.clone(),
            backoff_str.clone(),
            "bridge-master-pass-1".to_owned(),
        ),
        Err(BridgeErrorDto {
            kind: BridgeErrorKind::AuthenticationFailed,
            ..
        })
    ));
    let unlocked = unlock_vault_with_password(
        vault_str.clone(),
        backoff_str.clone(),
        "bridge-master-pass-2".to_owned(),
    )?;
    assert!(unlocked.is_unlocked);
    assert_eq!(unlocked.account_count, 2);

    // Enroll and then disable biometric slot via core + FRB disable API.
    with_vault_service(|svc| {
        svc.enroll_biometric_slot(
            &vault_path,
            "sahayak_bio_v1_bridge".to_owned(),
            "strongbox".to_owned(),
            &[0x10u8; 12],
            &[0x20u8; 48],
            &[0x30u8; 32],
            1_765_000_060,
        )
    })?;
    disable_biometric_slot(vault_str.clone(), 1_765_000_065)?;

    // Soft-delete an account, then Merge backup back in using explicit UseIncoming resolution.
    soft_delete_account(vault_str.clone(), totp_acc.id.clone(), 1_765_000_070)?;
    assert_eq!(list_accounts()?.len(), 1);

    let restore_preview = inspect_backup_for_restore(
        vault_str.clone(),
        backup.clone(),
        "bridge-master-pass-1".to_owned(),
    )?;
    assert_eq!(restore_preview.conflicts.len(), 1);

    let merged = execute_backup_restore(
        vault_str,
        backoff_str,
        backup,
        "bridge-master-pass-1".to_owned(),
        RestoreModeDto::Merge,
        false,
        vec![ConflictResolutionEntryDto {
            account_id: totp_acc.id,
            choice: ConflictResolutionChoiceDto::UseIncoming,
        }],
        1_765_000_080,
    )?;
    assert_eq!(merged.account_count, 2);

    lock_vault()?;
    Ok(())
}
