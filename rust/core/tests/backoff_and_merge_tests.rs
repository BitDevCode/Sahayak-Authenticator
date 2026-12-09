mod common;

use std::fs;

use common::MockBackoffIntegrityProvider;
use sahayak_core::VaultError;
use sahayak_core::crypto::envelope::parse_envelope;
use sahayak_core::vault::VaultService;
use sahayak_core::vault::backoff::{
    BackoffIntegrityProvider, LOCKOUT_TIER_1_SECONDS, LOCKOUT_TIER_2_SECONDS,
    LOCKOUT_TIER_3_SECONDS, evaluate_backoff_state,
};
use sahayak_core::vault::merge::{ConflictResolutionChoice, RestoreMode};
use sahayak_core::vault::model::UpdateAccountMetadataInput;
use tempfile::tempdir;

type TestResult = Result<(), Box<dyn std::error::Error>>;

/// Verifies 5-attempt escalation (30s -> 2m -> 15m), wall-clock rollback immunity,
/// reboot bypass defense, and tamper/deletion sentinel enforcement.
#[test]
fn backoff_escalation_clock_rollback_reboot_and_tamper_detection() -> TestResult {
    let dir = tempdir()?;
    let vault_path = dir.path().join("backoff.sahayak");
    let backoff_path = dir.path().join("backoff_state.json");
    let integrity = MockBackoffIntegrityProvider::new(1_765_000_000);

    let mut svc = VaultService::new();
    svc.create_vault(
        &vault_path,
        &backoff_path,
        "super-secret-master-pw",
        1_765_000_000,
        &integrity,
    )?;
    svc.lock_vault();

    // Attempts 1..=4 -> no lockout yet.
    for attempt in 1..=4 {
        let res =
            svc.unlock_vault_with_password(&vault_path, &backoff_path, "wrong-pw", &integrity);
        assert!(matches!(
            res,
            Err(VaultError::AuthenticationFailed {
                failed_attempts,
                lockout_remaining_seconds: 0
            }) if failed_attempts == attempt
        ));
    }

    // Attempt 5 -> 30s lockout.
    assert!(matches!(
        svc.unlock_vault_with_password(&vault_path, &backoff_path, "wrong-pw", &integrity),
        Err(VaultError::AuthenticationFailed {
            failed_attempts: 5,
            lockout_remaining_seconds: LOCKOUT_TIER_1_SECONDS
        })
    ));

    // Rolling wall clock forward by +10 hours on same boot does NOT bypass monotonic elapsed lockout!
    integrity.set_wall_clock(1_765_036_000)?;
    assert!(matches!(
        svc.unlock_vault_with_password(
            &vault_path,
            &backoff_path,
            "super-secret-master-pw",
            &integrity
        ),
        Err(VaultError::LockedOut { remaining_seconds }) if remaining_seconds == LOCKOUT_TIER_1_SECONDS
    ));

    // Advancing real monotonic time by 31s lifts tier-1 lockout; next wrong attempt triggers 2m (120s).
    integrity.advance_time_seconds(31)?;
    assert!(matches!(
        svc.unlock_vault_with_password(&vault_path, &backoff_path, "wrong-pw", &integrity),
        Err(VaultError::AuthenticationFailed {
            failed_attempts: 6,
            lockout_remaining_seconds: LOCKOUT_TIER_2_SECONDS
        })
    ));

    // Rebooting immediately with wall clock jumped forward still enforces full post-boot tier cooldown!
    integrity.simulate_reboot(5_000, 1_765_999_999)?;
    assert!(matches!(
        svc.unlock_vault_with_password(
            &vault_path,
            &backoff_path,
            "super-secret-master-pw",
            &integrity
        ),
        Err(VaultError::LockedOut { remaining_seconds }) if remaining_seconds == LOCKOUT_TIER_2_SECONDS - 5
    ));

    // Wait out the 120s tier; 7th wrong attempt triggers 15m (900s).
    integrity.advance_time_seconds(120)?;
    assert!(matches!(
        svc.unlock_vault_with_password(&vault_path, &backoff_path, "wrong-pw", &integrity),
        Err(VaultError::AuthenticationFailed {
            failed_attempts: 7,
            lockout_remaining_seconds: LOCKOUT_TIER_3_SECONDS
        })
    ));

    // Wait out 900s -> valid password unlocks and resets failed_attempts to 0.
    integrity.advance_time_seconds(901)?;
    let status = svc.unlock_vault_with_password(
        &vault_path,
        &backoff_path,
        "super-secret-master-pw",
        &integrity,
    )?;
    assert!(status.is_unlocked);
    assert_eq!(status.failed_attempts, 0);
    assert_eq!(status.lockout_remaining_seconds, 0);
    svc.lock_vault();

    // Tamper test 1: deleting backoff_state.json when vault sentinel exists triggers 900s lockout!
    fs::remove_file(&backoff_path)?;
    assert!(matches!(
        svc.unlock_vault_with_password(
            &vault_path,
            &backoff_path,
            "super-secret-master-pw",
            &integrity
        ),
        Err(VaultError::LockedOut {
            remaining_seconds: LOCKOUT_TIER_3_SECONDS
        })
    ));
    assert!(backoff_path.exists());

    // Tamper test 2: modifying backoff_state.json bytes fails HMAC and triggers 900s lockout!
    integrity.advance_time_seconds(901)?;
    fs::write(&backoff_path, b"{\"version\":1,\"failed_attempts\":0}")?;
    let vault_bytes = fs::read(&vault_path)?;
    let vault_id = parse_envelope(&vault_bytes)?.header.vault_id.to_string();
    let eval = evaluate_backoff_state(&backoff_path, &vault_id, &integrity)?;
    assert!(eval.was_tampered);
    assert_eq!(eval.lockout_remaining_seconds, LOCKOUT_TIER_3_SECONDS);
    Ok(())
}

/// Verifies Merge restore conflict detection/resolution (`KeepLocal`, `UseIncoming`,
/// `KeepBothAsNewCopy`) as well as sentinel registration and clean backoff initialization on
/// first-launch and `Replace` restores.
#[test]
fn backup_merge_conflict_resolution_and_replace_sentinel_initialization() -> TestResult {
    let dir = tempdir()?;
    let vault_a_path = dir.path().join("vault_a.sahayak");
    let backoff_a_path = dir.path().join("backoff_a.json");
    let integrity_a = MockBackoffIntegrityProvider::new(1_765_000_000);

    // Create Vault A with 3 accounts and export backup snapshot #1.
    let mut svc_a = VaultService::new();
    svc_a.create_vault(
        &vault_a_path,
        &backoff_a_path,
        "shared-vault-password",
        1_765_000_000,
        &integrity_a,
    )?;
    let acc_keep_local = svc_a.add_account_from_uri(
        &vault_a_path,
        "otpauth://totp/Alpha:user1@example.org?secret=JBSWY3DPEHPK3PXP",
        1_765_000_010,
    )?;
    let acc_use_incoming = svc_a.add_account_from_uri(
        &vault_a_path,
        "otpauth://totp/Beta:user2@example.org?secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ",
        1_765_000_011,
    )?;
    let acc_keep_both = svc_a.add_account_from_uri(
        &vault_a_path,
        "otpauth://totp/Gamma:user3@example.org?secret=MFRGGZDFMZTWQ2LKNNWG23Q",
        1_765_000_012,
    )?;
    let backup_v1 = svc_a.export_encrypted_backup_bytes(
        &backoff_a_path,
        "shared-vault-password",
        1_765_000_020,
        &integrity_a,
    )?;

    // First-launch restore onto fresh Device B -> registers sentinel + initializes clean backoff!
    let vault_b_path = dir.path().join("vault_b.sahayak");
    let backoff_b_path = dir.path().join("backoff_b.json");
    let integrity_b = MockBackoffIntegrityProvider::new(1_765_000_100);
    let mut svc_b = VaultService::new();

    let preview_initial =
        svc_b.inspect_backup_for_restore(&vault_b_path, &backup_v1, "shared-vault-password")?;
    assert_eq!(preview_initial.incoming_total, 3);
    assert_eq!(preview_initial.new_accounts, 3);
    assert_eq!(preview_initial.conflicts, Vec::new());

    let restored_b = svc_b.execute_backup_restore(
        &vault_b_path,
        &backoff_b_path,
        &backup_v1,
        "shared-vault-password",
        RestoreMode::Replace,
        false,
        &[],
        1_765_000_100,
        &integrity_b,
    )?;
    assert!(restored_b.is_unlocked);
    assert_eq!(restored_b.account_count, 3);
    assert!(backoff_b_path.exists());
    let restored_b_id = parse_envelope(&fs::read(&vault_b_path)?)?
        .header
        .vault_id
        .to_string();
    assert!(integrity_b.has_vault_sentinel(&restored_b_id)?);

    // Mutate all 3 accounts on Device B + add a 4th account to create conflicts against Vault A.
    svc_b.update_account_metadata(
        &vault_b_path,
        &UpdateAccountMetadataInput {
            id: acc_keep_local.id,
            issuer: "Alpha-From-Backup".to_owned(),
            account_name: "user1@example.org".to_owned(),
            tags: vec!["Backup".to_owned()],
            pinned: true,
        },
        1_765_000_200,
    )?;
    svc_b.update_account_metadata(
        &vault_b_path,
        &UpdateAccountMetadataInput {
            id: acc_use_incoming.id,
            issuer: "Beta-From-Backup".to_owned(),
            account_name: "user2@example.org".to_owned(),
            tags: Vec::new(),
            pinned: false,
        },
        1_765_000_201,
    )?;
    svc_b.update_account_metadata(
        &vault_b_path,
        &UpdateAccountMetadataInput {
            id: acc_keep_both.id,
            issuer: "Gamma-From-Backup".to_owned(),
            account_name: "user3@example.org".to_owned(),
            tags: Vec::new(),
            pinned: false,
        },
        1_765_000_202,
    )?;
    svc_b.add_account_from_uri(
        &vault_b_path,
        "otpauth://totp/Delta:new@example.org?secret=ONXW2ZJAMRQXIYJAO5UXI2BAAAQGC3TE",
        1_765_000_203,
    )?;
    let backup_v2 = svc_b.export_encrypted_backup_bytes(
        &backoff_b_path,
        "shared-vault-password",
        1_765_000_210,
        &integrity_b,
    )?;

    // Merge backup_v2 into Vault A with all 3 resolution strategies!
    let preview_merge =
        svc_a.inspect_backup_for_restore(&vault_a_path, &backup_v2, "shared-vault-password")?;
    assert_eq!(preview_merge.incoming_total, 4);
    assert_eq!(preview_merge.new_accounts, 1);
    assert_eq!(preview_merge.conflicts.len(), 3);

    let merged_status = svc_a.execute_backup_restore(
        &vault_a_path,
        &backoff_a_path,
        &backup_v2,
        "shared-vault-password",
        RestoreMode::Merge,
        false,
        &[
            (acc_keep_local.id, ConflictResolutionChoice::KeepLocal),
            (acc_use_incoming.id, ConflictResolutionChoice::UseIncoming),
            (
                acc_keep_both.id,
                ConflictResolutionChoice::KeepBothAsNewCopy,
            ),
        ],
        1_765_000_300,
        &integrity_a,
    )?;
    // 3 original + 1 new (Delta) + 1 duplicated copy (Gamma-From-Backup) = 5 active accounts.
    assert_eq!(merged_status.account_count, 5);

    let accounts = svc_a.list_accounts()?;
    assert!(
        accounts
            .iter()
            .any(|a| a.id == acc_keep_local.id && a.issuer == "Alpha")
    );
    assert!(
        accounts
            .iter()
            .any(|a| a.id == acc_use_incoming.id && a.issuer == "Beta-From-Backup")
    );
    assert!(
        accounts
            .iter()
            .any(|a| a.id == acc_keep_both.id && a.issuer == "Gamma")
    );
    assert!(
        accounts
            .iter()
            .any(|a| a.id != acc_keep_both.id && a.issuer == "Gamma-From-Backup")
    );
    assert!(accounts.iter().any(|a| a.issuer == "Delta"));

    // Now test confirmed Replace with a completely different Vault C -> must register Vault C's
    // sentinel and reset backoff_state.json cleanly!
    let vault_c_path = dir.path().join("vault_c.sahayak");
    let backoff_c_path = dir.path().join("backoff_c.json");
    let integrity_c = MockBackoffIntegrityProvider::new(1_765_000_400);
    let mut svc_c = VaultService::new();
    svc_c.create_vault(
        &vault_c_path,
        &backoff_c_path,
        "vault-c-password",
        1_765_000_400,
        &integrity_c,
    )?;
    svc_c.add_account_from_uri(
        &vault_c_path,
        "otpauth://totp/Omega:sole@example.org?secret=JBSWY3DPEHPK3PXP",
        1_765_000_405,
    )?;
    let backup_c = svc_c.export_encrypted_backup_bytes(
        &backoff_c_path,
        "vault-c-password",
        1_765_000_410,
        &integrity_c,
    )?;
    let vault_c_id = parse_envelope(&backup_c)?.header.vault_id.to_string();

    let replaced = svc_a.execute_backup_restore(
        &vault_a_path,
        &backoff_a_path,
        &backup_c,
        "vault-c-password",
        RestoreMode::Replace,
        true,
        &[],
        1_765_000_500,
        &integrity_a,
    )?;
    assert_eq!(replaced.account_count, 1);
    assert!(integrity_a.has_vault_sentinel(&vault_c_id)?);
    let eval_c = evaluate_backoff_state(&backoff_a_path, &vault_c_id, &integrity_a)?;
    assert!(!eval_c.was_tampered);
    assert_eq!(eval_c.failed_attempts, 0);
    assert_eq!(eval_c.lockout_remaining_seconds, 0);
    Ok(())
}

/// Verifies that when `BOOT_COUNT` is unavailable (constant `0`) and monotonic uptime resets across
/// a reboot (e.g., `50_000_000ms` -> `5_000ms`), remaining lockout is bounded to the active tier
/// cooldown rather than overflowing into multi-hour lockouts.
#[test]
fn monotonic_reset_with_zero_boot_count_caps_lockout_to_tier_cooldown() -> TestResult {
    let dir = tempdir()?;
    let vault_path = dir.path().join("zero_boot_count.sahayak");
    let backoff_path = dir.path().join("backoff_state.json");
    let integrity = MockBackoffIntegrityProvider::new(1_765_000_000);
    integrity.set_clock_snapshot(0, 50_000_000, 1_765_000_000)?;

    let mut svc = VaultService::new();
    svc.create_vault(
        &vault_path,
        &backoff_path,
        "valid-vault-password",
        1_765_000_000,
        &integrity,
    )?;
    svc.lock_vault();

    for _ in 1..=4 {
        assert!(matches!(
            svc.unlock_vault_with_password(&vault_path, &backoff_path, "wrong-pw", &integrity),
            Err(VaultError::AuthenticationFailed {
                lockout_remaining_seconds: 0,
                ..
            })
        ));
    }

    // 5th failed attempt triggers Tier 1 (30s) lockout at elapsed_realtime_ms = 50_000_000.
    assert!(matches!(
        svc.unlock_vault_with_password(&vault_path, &backoff_path, "wrong-pw", &integrity),
        Err(VaultError::AuthenticationFailed {
            failed_attempts: 5,
            lockout_remaining_seconds: LOCKOUT_TIER_1_SECONDS
        })
    ));

    // Reboot with BOOT_COUNT unavailable (still 0): elapsed_realtime_ms drops to 5_000ms.
    integrity.set_clock_snapshot(0, 5_000, 1_765_000_005)?;
    let vault_id = parse_envelope(&fs::read(&vault_path)?)?
        .header
        .vault_id
        .to_string();
    let eval = evaluate_backoff_state(&backoff_path, &vault_id, &integrity)?;
    assert!(!eval.was_tampered);
    assert!(eval.lockout_remaining_seconds > 0);
    assert!(eval.lockout_remaining_seconds <= LOCKOUT_TIER_1_SECONDS);
    assert_eq!(eval.lockout_remaining_seconds, LOCKOUT_TIER_1_SECONDS - 5);

    assert!(matches!(
        svc.unlock_vault_with_password(
            &vault_path,
            &backoff_path,
            "valid-vault-password",
            &integrity
        ),
        Err(VaultError::LockedOut { remaining_seconds })
            if remaining_seconds > 0 && remaining_seconds <= LOCKOUT_TIER_1_SECONDS
    ));

    // Once Tier 1 cooldown elapses post-reboot, unlocking succeeds cleanly.
    integrity.advance_time_seconds(LOCKOUT_TIER_1_SECONDS)?;
    let status = svc.unlock_vault_with_password(
        &vault_path,
        &backoff_path,
        "valid-vault-password",
        &integrity,
    )?;
    assert!(status.is_unlocked);
    assert_eq!(status.lockout_remaining_seconds, 0);
    Ok(())
}
