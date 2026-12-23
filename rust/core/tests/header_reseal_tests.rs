mod common;

use std::fs;

use common::MockBackoffIntegrityProvider;
use sahayak_core::VaultError;
use sahayak_core::crypto::envelope::parse_envelope;
use sahayak_core::otp::{HashAlgorithm, OtpType};
use sahayak_core::vault::VaultService;
use sahayak_core::vault::merge::RestoreMode;
use sahayak_core::vault::model::{ManualAccountInput, UpdateAccountMetadataInput};
use tempfile::tempdir;
use zeroize::Zeroizing;

type TestResult = Result<(), Box<dyn std::error::Error>>;

/// Verifies that every header mutation (`change_master_password`, `enroll_biometric_slot`,
/// `disable_biometric_slot`, `export_encrypted_backup_bytes`) produces a fresh 24-byte
/// `payload_nonce` and re-seals the payload under the updated `AAD_payload`.
#[test]
fn header_mutations_force_fresh_payload_nonce_and_valid_aad_reseal() -> TestResult {
    let dir = tempdir()?;
    let vault_path = dir.path().join("reseal.sahayak");
    let backoff_path = dir.path().join("backoff_state.json");
    let integrity = MockBackoffIntegrityProvider::new(1_765_000_000);

    let mut svc = VaultService::new();
    svc.create_vault(
        &vault_path,
        &backoff_path,
        "initial-master-password",
        1_765_000_000,
        &integrity,
    )?;
    svc.add_account_from_uri(
        &vault_path,
        "otpauth://totp/GitLab:dev@example.org?secret=JBSWY3DPEHPK3PXP",
        1_765_000_010,
    )?;
    let otps_before = svc.compute_live_otps(1_765_000_020)?;

    let bytes_initial = fs::read(&vault_path)?;
    let env_initial = parse_envelope(&bytes_initial)?;
    let nonce_initial = env_initial.payload_nonce;
    let salt_initial = env_initial
        .header
        .password_slot()
        .ok_or("missing pw slot")?
        .kdf
        .salt_b64
        .clone();

    // 1. Enroll biometric slot -> must generate fresh payload_nonce and store JNI-readable header.
    let bio_iv = [0x11u8; 12];
    let wrapped_bio_secret = [0x22u8; 48];
    let bio_secret = [0x33u8; 32];
    svc.enroll_biometric_slot(
        &vault_path,
        "sahayak_bio_v1_test".to_owned(),
        "strongbox".to_owned(),
        &bio_iv,
        &wrapped_bio_secret,
        &bio_secret,
        1_765_000_030,
    )?;

    let bytes_after_bio = fs::read(&vault_path)?;
    let env_after_bio = parse_envelope(&bytes_after_bio)?;
    assert_ne!(env_after_bio.payload_nonce, nonce_initial);
    assert!(env_after_bio.header.biometric_slot().is_some());

    let jni_hdr = VaultService::read_biometric_slot_header(&vault_path)?
        .ok_or("expected biometric slot header for JNI")?;
    assert_eq!(jni_hdr.key_alias, "sahayak_bio_v1_test");
    assert_eq!(jni_hdr.security_level, "strongbox");
    assert_eq!(jni_hdr.iv_bytes, bio_iv);
    assert_eq!(jni_hdr.wrapped_bio_secret_bytes, wrapped_bio_secret);

    // Biometric unlock works with exact secret and fails with wrong secret.
    svc.lock_vault();
    assert!(matches!(
        svc.unlock_vault_with_biometric_secret(
            &vault_path,
            &backoff_path,
            &[0x99u8; 32],
            &integrity
        ),
        Err(VaultError::AuthenticationFailed { .. })
    ));
    let bio_status = svc.unlock_vault_with_biometric_secret(
        &vault_path,
        &backoff_path,
        &bio_secret,
        &integrity,
    )?;
    assert!(bio_status.is_unlocked);
    assert_eq!(svc.compute_live_otps(1_765_000_020)?, otps_before);

    // 2. Change master password -> fresh Argon2id salt + fresh payload_nonce; old pw fails, new succeeds.
    svc.change_master_password(
        &vault_path,
        &backoff_path,
        "initial-master-password",
        "rotated-master-password-2",
        1_765_000_040,
        &integrity,
    )?;

    let bytes_after_pw = fs::read(&vault_path)?;
    let env_after_pw = parse_envelope(&bytes_after_pw)?;
    assert_ne!(env_after_pw.payload_nonce, env_after_bio.payload_nonce);
    let salt_after_pw = env_after_pw
        .header
        .password_slot()
        .ok_or("missing pw slot")?
        .kdf
        .salt_b64
        .clone();
    assert_ne!(salt_after_pw, salt_initial);

    svc.lock_vault();
    assert!(matches!(
        svc.unlock_vault_with_password(
            &vault_path,
            &backoff_path,
            "initial-master-password",
            &integrity
        ),
        Err(VaultError::AuthenticationFailed { .. })
    ));
    svc.unlock_vault_with_password(
        &vault_path,
        &backoff_path,
        "rotated-master-password-2",
        &integrity,
    )?;
    assert_eq!(svc.compute_live_otps(1_765_000_020)?, otps_before);

    // 3. Export encrypted backup -> requires master password confirmation, strips biometric slot, fresh nonce.
    assert!(matches!(
        svc.export_encrypted_backup_bytes(
            &backoff_path,
            "wrong-confirm-pw",
            1_765_000_050,
            &integrity
        ),
        Err(VaultError::AuthenticationFailed { .. })
    ));
    let backup_bytes = svc.export_encrypted_backup_bytes(
        &backoff_path,
        "rotated-master-password-2",
        1_765_000_050,
        &integrity,
    )?;
    let env_backup = parse_envelope(&backup_bytes)?;
    assert_ne!(env_backup.payload_nonce, env_after_pw.payload_nonce);
    assert!(env_backup.header.biometric_slot().is_none());

    // 4. Disable biometric slot -> fresh payload_nonce + biometric unlock rejected afterwards.
    svc.disable_biometric_slot(&vault_path, 1_765_000_060)?;
    let bytes_after_disable = fs::read(&vault_path)?;
    let env_after_disable = parse_envelope(&bytes_after_disable)?;
    assert_ne!(env_after_disable.payload_nonce, env_after_pw.payload_nonce);
    assert!(env_after_disable.header.biometric_slot().is_none());

    svc.lock_vault();
    assert_eq!(
        svc.unlock_vault_with_biometric_secret(&vault_path, &backoff_path, &bio_secret, &integrity),
        Err(VaultError::BiometricSlotUnavailable)
    );
    Ok(())
}

/// Verifies that hitting the 5-attempt lockout threshold during `change_master_password` or
/// `export_encrypted_backup_bytes` while unlocked immediately locks and zeroizes the active
/// `UnlockedVault` session.
#[test]
fn password_confirm_lockout_while_unlocked_immediately_locks_and_zeroizes() -> TestResult {
    let dir = tempdir()?;
    let vault_path = dir.path().join("autolock.sahayak");
    let backoff_path = dir.path().join("backoff_state.json");
    let integrity = MockBackoffIntegrityProvider::new(1_765_000_000);

    let mut svc = VaultService::new();
    svc.create_vault(
        &vault_path,
        &backoff_path,
        "valid-password-123",
        1_765_000_000,
        &integrity,
    )?;

    // 4 wrong attempts on export -> still unlocked, no lockout yet.
    for attempt in 1..=4 {
        let err = svc.export_encrypted_backup_bytes(
            &backoff_path,
            "bad-password",
            1_765_000_010,
            &integrity,
        );
        assert!(matches!(
            err,
            Err(VaultError::AuthenticationFailed {
                failed_attempts,
                lockout_remaining_seconds: 0
            }) if failed_attempts == attempt
        ));
        assert!(svc.is_unlocked());
    }

    // 5th wrong attempt on change_master_password -> triggers 30s lockout AND locks session immediately!
    let fifth = svc.change_master_password(
        &vault_path,
        &backoff_path,
        "bad-password",
        "brand-new-password",
        1_765_000_020,
        &integrity,
    );
    assert!(matches!(
        fifth,
        Err(VaultError::AuthenticationFailed {
            failed_attempts: 5,
            lockout_remaining_seconds: 30
        })
    ));
    assert!(!svc.is_unlocked());
    assert_eq!(svc.list_accounts(), Err(VaultError::VaultLocked));
    Ok(())
}

/// Verifies that silent Replace/Merge restore is forbidden on an existing locked vault and
/// Replace requires explicit confirmation even when unlocked.
#[test]
fn restore_guards_block_locked_vault_replace_and_unconfirmed_replace() -> TestResult {
    let dir = tempdir()?;
    let vault_path = dir.path().join("local.sahayak");
    let backoff_path = dir.path().join("backoff_state.json");
    let integrity = MockBackoffIntegrityProvider::new(1_765_000_000);

    let mut svc = VaultService::new();
    svc.create_vault(
        &vault_path,
        &backoff_path,
        "local-master-pass",
        1_765_000_000,
        &integrity,
    )?;
    let backup = svc.export_encrypted_backup_bytes(
        &backoff_path,
        "local-master-pass",
        1_765_000_005,
        &integrity,
    )?;

    // Unconfirmed Replace while unlocked -> ReplaceConfirmationRequired.
    assert_eq!(
        svc.execute_backup_restore(
            &vault_path,
            &backoff_path,
            &backup,
            "local-master-pass",
            RestoreMode::Replace,
            false,
            &[],
            1_765_000_010,
            &integrity,
        ),
        Err(VaultError::ReplaceConfirmationRequired)
    );

    // Locked existing vault -> both Replace and Merge rejected with VaultLocked.
    svc.lock_vault();
    assert_eq!(
        svc.execute_backup_restore(
            &vault_path,
            &backoff_path,
            &backup,
            "local-master-pass",
            RestoreMode::Replace,
            true,
            &[],
            1_765_000_020,
            &integrity,
        ),
        Err(VaultError::VaultLocked)
    );
    assert_eq!(
        svc.execute_backup_restore(
            &vault_path,
            &backoff_path,
            &backup,
            "local-master-pass",
            RestoreMode::Merge,
            false,
            &[],
            1_765_000_020,
            &integrity,
        ),
        Err(VaultError::VaultLocked)
    );
    Ok(())
}

/// Verifies that all account-mutating operations stage changes before `atomic_write_file` and
/// leave in-memory `list_accounts()` and HOTP counters untouched when persistence fails.
#[test]
fn failed_atomic_write_leaves_in_memory_account_state_unchanged() -> TestResult {
    let dir = tempdir()?;
    let vault_path = dir.path().join("staged.sahayak");
    let backoff_path = dir.path().join("backoff_state.json");
    let integrity = MockBackoffIntegrityProvider::new(1_765_000_000);

    let mut svc = VaultService::new();
    svc.create_vault(
        &vault_path,
        &backoff_path,
        "staged-master-password",
        1_765_000_000,
        &integrity,
    )?;

    let totp_acc = svc.add_account_from_uri(
        &vault_path,
        "otpauth://totp/GitLab:dev@example.org?secret=JBSWY3DPEHPK3PXP",
        1_765_000_010,
    )?;
    let hotp_acc = svc.add_account_from_uri(
        &vault_path,
        "otpauth://hotp/HardwareKey:admin?secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ&counter=5",
        1_765_000_011,
    )?;

    // Build a valid incoming backup for Merge restore testing.
    let incoming_vault_path = dir.path().join("incoming.sahayak");
    let incoming_backoff_path = dir.path().join("incoming_backoff.json");
    let incoming_integrity = MockBackoffIntegrityProvider::new(1_765_000_020);
    let mut incoming_svc = VaultService::new();
    incoming_svc.create_vault(
        &incoming_vault_path,
        &incoming_backoff_path,
        "incoming-backup-pw",
        1_765_000_020,
        &incoming_integrity,
    )?;
    incoming_svc.add_account_from_uri(
        &incoming_vault_path,
        "otpauth://totp/MergedApp:alice@example.org?secret=MFRGGZDFMZTWQ2LKNNWG23Q",
        1_765_000_021,
    )?;
    let incoming_backup = incoming_svc.export_encrypted_backup_bytes(
        &incoming_backoff_path,
        "incoming-backup-pw",
        1_765_000_022,
        &incoming_integrity,
    )?;

    let accounts_before = svc.list_accounts()?;
    let otps_before = svc.compute_live_otps(1_765_000_050)?;

    // Existing directory as target path causes `fs::rename(tmp_file, dir)` to fail reliably
    // with `IoError` even under elevated privileges, while `exists() == true` ensures Merge mode.
    let unwritable_target = dir.path().join("blocked_target_dir");
    fs::create_dir_all(&unwritable_target)?;

    // 1. increment_hotp_counter
    assert!(matches!(
        svc.increment_hotp_counter(&unwritable_target, hotp_acc.id, 1_765_000_100),
        Err(VaultError::IoError { .. })
    ));
    assert_eq!(svc.list_accounts()?, accounts_before);
    assert_eq!(svc.compute_live_otps(1_765_000_050)?, otps_before);

    // 2. add_account_manual
    let manual_input = ManualAccountInput {
        issuer: "UnwrittenService".to_owned(),
        account_name: "user@example.org".to_owned(),
        secret_base32: Zeroizing::new("JBSWY3DPEHPK3PXP".to_owned()),
        otp_type: OtpType::Totp,
        algorithm: HashAlgorithm::Sha1,
        digits: 6,
        period: 30,
        counter: 0,
        tags: vec!["Work".to_owned()],
    };
    assert!(matches!(
        svc.add_account_manual(&unwritable_target, &manual_input, 1_765_000_101),
        Err(VaultError::IoError { .. })
    ));
    assert_eq!(svc.list_accounts()?, accounts_before);

    // 3. update_account_metadata
    let update_input = UpdateAccountMetadataInput {
        id: totp_acc.id,
        issuer: "MutatedIssuer".to_owned(),
        account_name: "mutated@example.org".to_owned(),
        tags: vec!["Changed".to_owned()],
        pinned: true,
    };
    assert!(matches!(
        svc.update_account_metadata(&unwritable_target, &update_input, 1_765_000_102),
        Err(VaultError::IoError { .. })
    ));
    assert_eq!(svc.list_accounts()?, accounts_before);

    // 4. soft_delete_account
    assert!(matches!(
        svc.soft_delete_account(&unwritable_target, totp_acc.id, 1_765_000_103),
        Err(VaultError::IoError { .. })
    ));
    assert_eq!(svc.list_accounts()?, accounts_before);

    // 5. execute_backup_restore (Merge)
    assert!(matches!(
        svc.execute_backup_restore(
            &unwritable_target,
            &backoff_path,
            &incoming_backup,
            "incoming-backup-pw",
            RestoreMode::Merge,
            false,
            &[],
            1_765_000_104,
            &integrity,
        ),
        Err(VaultError::IoError { .. })
    ));
    assert_eq!(svc.list_accounts()?, accounts_before);
    let hotp_after = svc
        .list_accounts()?
        .into_iter()
        .find(|a| a.id == hotp_acc.id)
        .ok_or("HOTP account missing after failed writes")?;
    assert_eq!(hotp_after.counter, 5);
    assert_eq!(svc.compute_live_otps(1_765_000_050)?, otps_before);

    // Subsequent HOTP advance on the valid vault path must advance to counter 6
    // (neither skipping to 7 nor reusing counter 5).
    let next_hotp = svc.increment_hotp_counter(&vault_path, hotp_acc.id, 1_765_000_105)?;
    let expected_code_6 = sahayak_core::otp::hotp::generate_hotp(
        b"12345678901234567890",
        6,
        HashAlgorithm::Sha1,
        6,
    )?;
    assert_eq!(next_hotp.raw_code, expected_code_6);
    let hotp_after_recovery = svc
        .list_accounts()?
        .into_iter()
        .find(|a| a.id == hotp_acc.id)
        .ok_or("HOTP account missing after recovery advance")?;
    assert_eq!(hotp_after_recovery.counter, 6);
    Ok(())
}
