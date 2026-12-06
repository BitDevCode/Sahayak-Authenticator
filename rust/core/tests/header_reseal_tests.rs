mod common;

use std::fs;

use common::MockBackoffIntegrityProvider;
use sahayak_core::VaultError;
use sahayak_core::crypto::envelope::parse_envelope;
use sahayak_core::vault::VaultService;
use sahayak_core::vault::merge::RestoreMode;
use tempfile::tempdir;

type TestResult = Result<(), Box<dyn std::error::Error>>;

/// Verifies ADR-007: every header mutation (`change_master_password`, `enroll_biometric_slot`,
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

/// Verifies Guardrail 3 Refinement A: hitting the 5-attempt lockout threshold during
/// `change_master_password` or `export_encrypted_backup_bytes` while unlocked immediately
/// locks and zeroizes the active `UnlockedVault` session.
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
