mod common;

use std::fs;

use common::MockBackoffIntegrityProvider;
use sahayak_core::VaultError;
use sahayak_core::crypto::envelope::{
    ENVELOPE_PREFIX_LEN, open_envelope_with_dek, parse_envelope, unwrap_dek_with_password,
};
use sahayak_core::vault::VaultService;
use tempfile::tempdir;

type TestResult = Result<(), Box<dyn std::error::Error>>;

#[test]
fn wrong_master_password_is_rejected() -> TestResult {
    let dir = tempdir()?;
    let vault_path = dir.path().join("test.sahayak");
    let backoff_path = dir.path().join("backoff_state.json");
    let integrity = MockBackoffIntegrityProvider::new(1_765_000_000);

    let mut svc = VaultService::new();
    svc.create_vault(
        &vault_path,
        &backoff_path,
        "correct-horse-battery-staple",
        1_765_000_000,
        &integrity,
    )?;
    svc.lock_vault();

    let err = svc.unlock_vault_with_password(
        &vault_path,
        &backoff_path,
        "wrong-horse-battery-staple",
        &integrity,
    );
    assert!(matches!(
        err,
        Err(VaultError::AuthenticationFailed {
            failed_attempts: 1,
            lockout_remaining_seconds: 0
        })
    ));
    assert!(!svc.is_unlocked());
    Ok(())
}

#[test]
fn single_byte_tamper_across_every_envelope_region_is_detected() -> TestResult {
    let dir = tempdir()?;
    let vault_path = dir.path().join("tamper.sahayak");
    let backoff_path = dir.path().join("backoff_state.json");
    let integrity = MockBackoffIntegrityProvider::new(1_765_000_000);
    let password = "tamper-test-strong-password";

    let mut svc = VaultService::new();
    svc.create_vault(
        &vault_path,
        &backoff_path,
        password,
        1_765_000_000,
        &integrity,
    )?;
    svc.add_account_from_uri(
        &vault_path,
        "otpauth://totp/GitHub:alice@example.org?secret=JBSWY3DPEHPK3PXP",
        1_765_000_010,
    )?;
    svc.lock_vault();

    let original = fs::read(&vault_path)?;
    let parsed_ok = parse_envelope(&original)?;
    let header_len = parsed_ok.aad_bytes.len() - ENVELOPE_PREFIX_LEN;
    let nonce_start = parsed_ok.aad_bytes.len();
    let ct_start = nonce_start + 24;
    let tag_start = original.len() - 16;

    // 1. Magic byte flip -> MalformedEnvelope
    let mut flip_magic = original.clone();
    flip_magic[0] ^= 0x01;
    assert!(matches!(
        parse_envelope(&flip_magic),
        Err(VaultError::MalformedEnvelope { .. })
    ));

    // 2. Format version byte flip -> UnsupportedVaultVersion (downgrade / version tamper)
    let mut flip_ver = original.clone();
    flip_ver[5] ^= 0x01;
    assert!(matches!(
        parse_envelope(&flip_ver),
        Err(VaultError::UnsupportedVaultVersion { .. })
    ));

    // 3. Header length byte flip -> MalformedEnvelope
    let mut flip_len = original.clone();
    flip_len[9] ^= 0x10;
    assert!(matches!(
        parse_envelope(&flip_len),
        Err(VaultError::MalformedEnvelope { .. })
    ));

    // 4. Valid-JSON header metadata tamper (change updated_at digit while keeping same byte length)
    // Proves AAD_payload binds raw_header_bytes verbatim!
    let mut flip_header = original.clone();
    let header_str = std::str::from_utf8(&flip_header[ENVELOPE_PREFIX_LEN..nonce_start])?;
    let needle = "\"updated_at\":1765000010";
    let pos = header_str
        .find(needle)
        .ok_or("expected updated_at field in header JSON")?;
    let target_idx = ENVELOPE_PREFIX_LEN + pos + needle.len() - 1;
    flip_header[target_idx] = b'1'; // 1765000010 -> 1765000011 (same byte length, valid JSON)

    let parsed_tampered_hdr = parse_envelope(&flip_header)?;
    let pw_slot = parsed_tampered_hdr
        .header
        .password_slot()
        .ok_or("missing password slot")?;
    let dek = unwrap_dek_with_password(
        &parsed_tampered_hdr.header.vault_id,
        pw_slot,
        password.as_bytes(),
    )?;
    assert_eq!(
        open_envelope_with_dek(&parsed_tampered_hdr, &dek),
        Err(VaultError::IntegrityCheckFailed)
    );

    // 5. Payload nonce byte flip -> IntegrityCheckFailed
    let mut flip_nonce = original.clone();
    flip_nonce[nonce_start + 7] ^= 0x80;
    let parsed_nonce = parse_envelope(&flip_nonce)?;
    assert_eq!(
        open_envelope_with_dek(&parsed_nonce, &dek),
        Err(VaultError::IntegrityCheckFailed)
    );

    // 6. Ciphertext byte flip -> IntegrityCheckFailed
    let mut flip_ct = original.clone();
    flip_ct[ct_start + 3] ^= 0x04;
    let parsed_ct = parse_envelope(&flip_ct)?;
    assert_eq!(
        open_envelope_with_dek(&parsed_ct, &dek),
        Err(VaultError::IntegrityCheckFailed)
    );

    // 7. Poly1305 tag byte flip -> IntegrityCheckFailed
    let mut flip_tag = original.clone();
    flip_tag[tag_start + 15] ^= 0x01;
    let parsed_tag = parse_envelope(&flip_tag)?;
    assert_eq!(
        open_envelope_with_dek(&parsed_tag, &dek),
        Err(VaultError::IntegrityCheckFailed)
    );

    // 8. Cipher downgrade attack -> UnsupportedCipher
    let mut downgrade_hdr = parsed_ok.header.clone();
    downgrade_hdr.cipher_id = "aes-128-cbc".to_owned();
    let bad_hdr_bytes = serde_json::to_vec(&downgrade_hdr)?;
    let mut downgrade_file = Vec::new();
    downgrade_file.extend_from_slice(b"SHYK");
    downgrade_file.extend_from_slice(&1_u16.to_be_bytes());
    downgrade_file.extend_from_slice(&u32::try_from(bad_hdr_bytes.len())?.to_be_bytes());
    downgrade_file.extend_from_slice(&bad_hdr_bytes);
    downgrade_file.extend_from_slice(&original[nonce_start..]);
    assert!(matches!(
        parse_envelope(&downgrade_file),
        Err(VaultError::UnsupportedCipher { .. })
    ));

    // 9. Argon2id KDF parameter downgrade -> MalformedEnvelope
    let mut weak_kdf_hdr = parsed_ok.header.clone();
    if let Some(sahayak_core::crypto::envelope::KeySlot::Password(slot)) =
        weak_kdf_hdr.key_slots.first_mut()
    {
        slot.kdf.memory_kib = 8_192; // downgraded below 65536 KiB floor
    }
    let weak_hdr_bytes = serde_json::to_vec(&weak_kdf_hdr)?;
    let mut weak_kdf_file = Vec::new();
    weak_kdf_file.extend_from_slice(b"SHYK");
    weak_kdf_file.extend_from_slice(&1_u16.to_be_bytes());
    weak_kdf_file.extend_from_slice(&u32::try_from(weak_hdr_bytes.len())?.to_be_bytes());
    weak_kdf_file.extend_from_slice(&weak_hdr_bytes);
    weak_kdf_file.extend_from_slice(&original[nonce_start..]);
    assert!(matches!(
        parse_envelope(&weak_kdf_file),
        Err(VaultError::MalformedEnvelope { .. })
    ));

    assert!(header_len > 0);
    Ok(())
}

#[test]
fn biometric_slot_metadata_tamper_fails_slot_aad() -> TestResult {
    let dir = tempdir()?;
    let vault_path = dir.path().join("bio_tamper.sahayak");
    let backoff_path = dir.path().join("backoff_state.json");
    let integrity = MockBackoffIntegrityProvider::new(1_765_000_000);

    let mut svc = VaultService::new();
    svc.create_vault(
        &vault_path,
        &backoff_path,
        "bio-tamper-password",
        1_765_000_000,
        &integrity,
    )?;

    let bio_secret = [0x44u8; 32];
    svc.enroll_biometric_slot(
        &vault_path,
        "sahayak_bio_v1_orig".to_owned(),
        "strongbox".to_owned(),
        &[0x12u8; 12],
        &[0x34u8; 48],
        &bio_secret,
        1_765_000_010,
    )?;

    let vault_bytes = fs::read(&vault_path)?;
    let parsed = parse_envelope(&vault_bytes)?;
    let mut tampered_slot = parsed
        .header
        .biometric_slot()
        .ok_or("expected biometric slot")?
        .clone();
    tampered_slot.keystore.key_alias = "sahayak_bio_v1_evil".to_owned();

    assert_eq!(
        sahayak_core::crypto::envelope::unwrap_dek_with_biometric_secret(
            &parsed.header.vault_id,
            &tampered_slot,
            &bio_secret,
        ),
        Err(VaultError::IntegrityCheckFailed)
    );
    Ok(())
}
