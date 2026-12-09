#![allow(clippy::needless_pass_by_value)]

use std::path::Path;

use flutter_rust_bridge::frb;
use sahayak_core::VaultError;
use sahayak_core::otp::base32::is_valid_base32_secret;
use sahayak_core::otpauth::parse_otpauth_uri;
use sahayak_core::vault::merge::ConflictResolutionChoice;
use sahayak_core::vault::model::{ManualAccountInput, UpdateAccountMetadataInput};
use uuid::Uuid;
use zeroize::Zeroizing;

use crate::api::types::{
    AccountSummaryDto, AddAccountInputDto, BridgeErrorDto, ConflictResolutionEntryDto, LiveOtpDto,
    ParsedOtpUriPreviewDto, RestoreModeDto, RestorePreviewDto, UpdateAccountMetadataInputDto,
    VaultStatusDto,
};
use crate::runtime::{get_backoff_integrity_provider, with_vault_service};

/// Returns secret-free status metadata for the vault at `vault_path`.
#[frb]
pub fn get_vault_status(
    vault_path: String,
    backoff_path: String,
) -> Result<VaultStatusDto, BridgeErrorDto> {
    let integrity = get_backoff_integrity_provider()?;
    let status = with_vault_service(|svc| {
        svc.get_vault_status(
            Path::new(&vault_path),
            Path::new(&backoff_path),
            integrity.as_ref(),
        )
    })?;
    Ok(status.into())
}

/// Creates a brand-new encrypted `.sahayak` vault protected by `master_password`.
#[frb]
pub fn create_vault(
    vault_path: String,
    backoff_path: String,
    master_password: String,
    now_unix_s: i64,
) -> Result<VaultStatusDto, BridgeErrorDto> {
    let password = Zeroizing::new(master_password);
    let integrity = get_backoff_integrity_provider()?;
    let status = with_vault_service(|svc| {
        svc.create_vault(
            Path::new(&vault_path),
            Path::new(&backoff_path),
            &password,
            now_unix_s,
            integrity.as_ref(),
        )
    })?;
    Ok(status.into())
}

/// Unlocks an existing `.sahayak` vault with `master_password`, enforcing persistent backoff.
#[frb]
pub fn unlock_vault_with_password(
    vault_path: String,
    backoff_path: String,
    master_password: String,
) -> Result<VaultStatusDto, BridgeErrorDto> {
    let password = Zeroizing::new(master_password);
    let integrity = get_backoff_integrity_provider()?;
    let status = with_vault_service(|svc| {
        svc.unlock_vault_with_password(
            Path::new(&vault_path),
            Path::new(&backoff_path),
            &password,
            integrity.as_ref(),
        )
    })?;
    Ok(status.into())
}

/// Immediately locks the vault and deterministically zeroizes all in-memory key material.
#[frb]
pub fn lock_vault() -> Result<(), BridgeErrorDto> {
    with_vault_service(|svc| {
        svc.lock_vault();
        Ok(())
    })?;
    Ok(())
}

/// Rotates the master password after confirming `current_password`, re-sealing the vault
/// with a fresh 16-byte Argon2id salt, fresh 24-byte wrap nonce, and fresh 24-byte payload nonce.
#[frb]
pub fn change_master_password(
    vault_path: String,
    backoff_path: String,
    current_password: String,
    new_password: String,
    now_unix_s: i64,
) -> Result<(), BridgeErrorDto> {
    let current = Zeroizing::new(current_password);
    let next = Zeroizing::new(new_password);
    let integrity = get_backoff_integrity_provider()?;
    with_vault_service(|svc| {
        svc.change_master_password(
            Path::new(&vault_path),
            Path::new(&backoff_path),
            &current,
            &next,
            now_unix_s,
            integrity.as_ref(),
        )
    })?;
    Ok(())
}

/// Lists all active accounts as secret-free summaries.
#[frb]
pub fn list_accounts() -> Result<Vec<AccountSummaryDto>, BridgeErrorDto> {
    let summaries = with_vault_service(|svc| svc.list_accounts())?;
    Ok(summaries.into_iter().map(Into::into).collect())
}

/// Computes live OTP codes for every active account at `now_unix_s` (OS wall clock).
#[frb]
pub fn compute_live_otps(now_unix_s: i64) -> Result<Vec<LiveOtpDto>, BridgeErrorDto> {
    let otps = with_vault_service(|svc| svc.compute_live_otps(now_unix_s))?;
    Ok(otps.into_iter().map(Into::into).collect())
}

/// Advances an HOTP account counter by 1, persists atomically, and returns the next code.
#[frb]
pub fn increment_hotp_counter(
    vault_path: String,
    account_id: String,
    now_unix_s: i64,
) -> Result<LiveOtpDto, BridgeErrorDto> {
    let uuid = parse_account_uuid(&account_id)?;
    let otp = with_vault_service(|svc| {
        svc.increment_hotp_counter(Path::new(&vault_path), uuid, now_unix_s)
    })?;
    Ok(otp.into())
}

/// Live-validates a Base32 secret string inside Rust without persisting it.
#[frb(sync)]
pub fn validate_base32_secret(raw_secret: String) -> bool {
    let secret = Zeroizing::new(raw_secret);
    is_valid_base32_secret(&secret)
}

/// Validates an `otpauth://` URI and returns a secret-free preview for confirmation.
#[frb]
pub fn preview_otpauth_uri(uri: String) -> Result<ParsedOtpUriPreviewDto, BridgeErrorDto> {
    let raw_uri = Zeroizing::new(uri);
    let parsed = parse_otpauth_uri(&raw_uri)?;
    Ok(parsed.preview().into())
}

/// Parses an `otpauth://` URI, adds the account to the unlocked vault, and persists atomically.
#[frb]
pub fn add_account_from_uri(
    vault_path: String,
    uri: String,
    now_unix_s: i64,
) -> Result<AccountSummaryDto, BridgeErrorDto> {
    let raw_uri = Zeroizing::new(uri);
    let summary = with_vault_service(|svc| {
        svc.add_account_from_uri(Path::new(&vault_path), &raw_uri, now_unix_s)
    })?;
    Ok(summary.into())
}

/// Adds a manually entered account to the unlocked vault and persists atomically.
#[frb]
pub fn add_account_manual(
    vault_path: String,
    input: AddAccountInputDto,
    now_unix_s: i64,
) -> Result<AccountSummaryDto, BridgeErrorDto> {
    let secret_base32 = Zeroizing::new(input.secret_base32);
    let core_input = ManualAccountInput {
        issuer: input.issuer,
        account_name: input.account_name,
        secret_base32,
        otp_type: input.otp_type.into(),
        algorithm: input.algorithm.into(),
        digits: input.digits,
        period: input.period,
        counter: input.counter,
        tags: input.tags,
    };
    let summary = with_vault_service(|svc| {
        svc.add_account_manual(Path::new(&vault_path), &core_input, now_unix_s)
    })?;
    Ok(summary.into())
}

/// Updates non-secret display metadata for an existing account.
#[frb]
pub fn update_account_metadata(
    vault_path: String,
    input: UpdateAccountMetadataInputDto,
    now_unix_s: i64,
) -> Result<AccountSummaryDto, BridgeErrorDto> {
    let core_input = UpdateAccountMetadataInput::try_from(input)?;
    let summary = with_vault_service(|svc| {
        svc.update_account_metadata(Path::new(&vault_path), &core_input, now_unix_s)
    })?;
    Ok(summary.into())
}

/// Soft-deletes an account by writing a `deleted_at` tombstone.
#[frb]
pub fn soft_delete_account(
    vault_path: String,
    account_id: String,
    now_unix_s: i64,
) -> Result<(), BridgeErrorDto> {
    let uuid = parse_account_uuid(&account_id)?;
    with_vault_service(|svc| svc.soft_delete_account(Path::new(&vault_path), uuid, now_unix_s))?;
    Ok(())
}

/// Confirms `confirm_master_password`, strips device-local biometric slots, and returns
/// portable encrypted `.sahayak` backup bytes sealed with a fresh 24-byte `payload_nonce`.
#[frb]
pub fn export_encrypted_backup_bytes(
    backoff_path: String,
    confirm_master_password: String,
    now_unix_s: i64,
) -> Result<Vec<u8>, BridgeErrorDto> {
    let password = Zeroizing::new(confirm_master_password);
    let integrity = get_backoff_integrity_provider()?;
    let bytes = with_vault_service(|svc| {
        svc.export_encrypted_backup_bytes(
            Path::new(&backoff_path),
            &password,
            now_unix_s,
            integrity.as_ref(),
        )
    })?;
    Ok(bytes)
}

/// Inspects an encrypted `.sahayak` backup and previews conflicts without modifying the local vault.
#[frb]
pub fn inspect_backup_for_restore(
    vault_path: String,
    backup_bytes: Vec<u8>,
    backup_password: String,
) -> Result<RestorePreviewDto, BridgeErrorDto> {
    let password = Zeroizing::new(backup_password);
    let preview = with_vault_service(|svc| {
        svc.inspect_backup_for_restore(Path::new(&vault_path), &backup_bytes, &password)
    })?;
    Ok(preview.into())
}

/// Restores an encrypted `.sahayak` backup in first-launch, `Merge`, or `Replace` mode.
#[frb]
#[allow(clippy::too_many_arguments)]
pub fn execute_backup_restore(
    vault_path: String,
    backoff_path: String,
    backup_bytes: Vec<u8>,
    backup_password: String,
    mode: RestoreModeDto,
    confirm_replace: bool,
    conflict_resolutions: Vec<ConflictResolutionEntryDto>,
    now_unix_s: i64,
) -> Result<VaultStatusDto, BridgeErrorDto> {
    let password = Zeroizing::new(backup_password);
    let integrity = get_backoff_integrity_provider()?;

    let mut parsed_resolutions: Vec<(Uuid, ConflictResolutionChoice)> =
        Vec::with_capacity(conflict_resolutions.len());
    for entry in conflict_resolutions {
        let uuid = parse_account_uuid(&entry.account_id)?;
        parsed_resolutions.push((uuid, entry.choice.into()));
    }

    let status = with_vault_service(|svc| {
        svc.execute_backup_restore(
            Path::new(&vault_path),
            Path::new(&backoff_path),
            &backup_bytes,
            &password,
            mode.into(),
            confirm_replace,
            &parsed_resolutions,
            now_unix_s,
            integrity.as_ref(),
        )
    })?;
    Ok(status.into())
}

/// Removes the biometric slot from the vault header and performs a full payload re-seal
/// with a fresh 24-byte `payload_nonce` (called by Dart after Kotlin removes the Keystore alias).
#[frb]
pub fn disable_biometric_slot(vault_path: String, now_unix_s: i64) -> Result<(), BridgeErrorDto> {
    with_vault_service(|svc| svc.disable_biometric_slot(Path::new(&vault_path), now_unix_s))?;
    Ok(())
}

fn parse_account_uuid(raw: &str) -> Result<Uuid, VaultError> {
    Uuid::parse_str(raw).map_err(|_| VaultError::InvalidAccountParameters {
        reason: "invalid account UUID".to_owned(),
    })
}
