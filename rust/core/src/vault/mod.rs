pub mod backoff;
pub mod merge;
pub mod model;
pub mod session;

use std::fs::{self, OpenOptions};
use std::io::Write;
use std::path::{Path, PathBuf};

use uuid::Uuid;
use zeroize::Zeroizing;

use crate::crypto::envelope::{
    BiometricSlotHeader, CIPHER_ID_V1, FORMAT_VERSION_V1, KeySlot, VaultHeader,
    open_envelope_with_dek, parse_envelope, seal_envelope, unwrap_dek_with_biometric_secret,
    unwrap_dek_with_password, wrap_dek_with_biometric_secret, wrap_dek_with_password,
};
use crate::crypto::kdf::validate_new_master_password;
use crate::crypto::{KEY_LEN, ct_eq_bytes, random_secret_array};
use crate::error::VaultError;
use crate::otp::base32::decode_base32_secret;
use crate::otp::hotp::generate_hotp;
use crate::otp::totp::generate_totp;
use crate::otp::{
    MAX_OTP_DIGITS, MAX_TOTP_PERIOD_SECONDS, MIN_OTP_DIGITS, MIN_TOTP_PERIOD_SECONDS, OtpType,
    format_otp_code,
};
use crate::otpauth::{parse_otpauth_uri, sanitize_label};
use crate::vault::backoff::{
    BackoffIntegrityProvider, evaluate_backoff_state, record_failed_attempt, reset_backoff_state,
};
use crate::vault::merge::{
    ConflictResolutionChoice, RestoreMode, RestorePreview, apply_merge, preview_initial_restore,
    preview_merge,
};
use crate::vault::model::{
    AccountSummary, INNER_SCHEMA_VERSION_V1, InnerVaultV1, LiveOtp, ManualAccountInput,
    UpdateAccountMetadataInput, VaultAccount, VaultStatus,
};
use crate::vault::session::UnlockedVault;

/// Stateful, pure-Rust vault service managing one active `UnlockedVault` session.
///
/// All secret material resides inside `session` in `Zeroizing` buffers and is scrubbed
/// immediately upon `lock_vault()`, `Drop`, or lockout-triggered auto-lock.
#[derive(Debug, Default)]
pub struct VaultService {
    session: Option<UnlockedVault>,
}

impl VaultService {
    /// Creates a new locked `VaultService`.
    pub const fn new() -> Self {
        Self { session: None }
    }

    /// Returns whether the vault is currently unlocked in memory.
    pub const fn is_unlocked(&self) -> bool {
        self.session.is_some()
    }

    /// Locks the vault immediately and deterministically zeroizes all in-memory key material.
    pub fn lock_vault(&mut self) {
        self.session = None;
    }

    /// Returns secret-free status metadata for the vault at `vault_path`.
    pub fn get_vault_status(
        &self,
        vault_path: &Path,
        backoff_path: &Path,
        integrity: &dyn BackoffIntegrityProvider,
    ) -> Result<VaultStatus, VaultError> {
        if !vault_path.exists() {
            return Ok(VaultStatus {
                exists: false,
                is_unlocked: false,
                biometric_slot_present: false,
                account_count: 0,
                lockout_remaining_seconds: 0,
                failed_attempts: 0,
            });
        }

        let file_bytes = read_file_bytes(vault_path)?;
        let parsed = parse_envelope(&file_bytes)?;
        let vault_id_str = parsed.header.vault_id.to_string();
        let eval = evaluate_backoff_state(backoff_path, &vault_id_str, integrity)?;

        let (is_unlocked, account_count) = match &self.session {
            Some(sess) if sess.vault_id == parsed.header.vault_id => {
                let active = u32::try_from(sess.inner.active_account_count()).unwrap_or(u32::MAX);
                (true, active)
            }
            _ => (false, 0),
        };

        Ok(VaultStatus {
            exists: true,
            is_unlocked,
            biometric_slot_present: parsed.header.biometric_slot().is_some(),
            account_count,
            lockout_remaining_seconds: eval.lockout_remaining_seconds,
            failed_attempts: eval.failed_attempts,
        })
    }

    /// Creates a brand-new encrypted `.sahayak` vault protected by `master_password`.
    pub fn create_vault(
        &mut self,
        vault_path: &Path,
        backoff_path: &Path,
        master_password: &str,
        now_unix_s: i64,
        integrity: &dyn BackoffIntegrityProvider,
    ) -> Result<VaultStatus, VaultError> {
        if vault_path.exists() {
            return Err(VaultError::VaultAlreadyExists);
        }
        validate_new_master_password(master_password)?;

        let vault_id = Uuid::new_v4();
        let dek = random_secret_array::<KEY_LEN>()?;
        let pw_slot = wrap_dek_with_password(&vault_id, &dek, master_password.as_bytes())?;

        let header = VaultHeader {
            schema_version: FORMAT_VERSION_V1,
            vault_id,
            cipher_id: CIPHER_ID_V1.to_owned(),
            created_at: now_unix_s,
            updated_at: now_unix_s,
            key_slots: vec![KeySlot::Password(pw_slot)],
        };

        let inner = InnerVaultV1::new(vault_id);
        let sealed = seal_inner_vault(&header, &dek, &inner)?;
        atomic_write_file(vault_path, &sealed)?;

        let vault_id_str = vault_id.to_string();
        integrity.register_vault_sentinel(&vault_id_str)?;
        reset_backoff_state(backoff_path, &vault_id_str, integrity)?;

        self.session = Some(UnlockedVault {
            vault_id,
            header,
            dek,
            inner,
        });

        Ok(VaultStatus {
            exists: true,
            is_unlocked: true,
            biometric_slot_present: false,
            account_count: 0,
            lockout_remaining_seconds: 0,
            failed_attempts: 0,
        })
    }

    /// Unlocks an existing `.sahayak` vault with `master_password`, enforcing persistent backoff.
    pub fn unlock_vault_with_password(
        &mut self,
        vault_path: &Path,
        backoff_path: &Path,
        master_password: &str,
        integrity: &dyn BackoffIntegrityProvider,
    ) -> Result<VaultStatus, VaultError> {
        if !vault_path.exists() {
            return Err(VaultError::VaultNotFound);
        }

        let file_bytes = read_file_bytes(vault_path)?;
        let parsed = parse_envelope(&file_bytes)?;
        let vault_id = parsed.header.vault_id;
        let vault_id_str = vault_id.to_string();

        let eval = evaluate_backoff_state(backoff_path, &vault_id_str, integrity)?;
        if eval.lockout_remaining_seconds > 0 {
            return Err(VaultError::LockedOut {
                remaining_seconds: eval.lockout_remaining_seconds,
            });
        }

        let pw_slot =
            parsed
                .header
                .password_slot()
                .ok_or_else(|| VaultError::MalformedEnvelope {
                    reason: "missing primary password key slot".to_owned(),
                })?;

        let Ok(dek) = unwrap_dek_with_password(&vault_id, pw_slot, master_password.as_bytes())
        else {
            let (failed_attempts, lockout_remaining_seconds) =
                record_failed_attempt(backoff_path, &vault_id_str, integrity)?;
            return Err(VaultError::AuthenticationFailed {
                failed_attempts,
                lockout_remaining_seconds,
            });
        };

        let plaintext = open_envelope_with_dek(&parsed, &dek)?;
        let inner = parse_inner_vault(&plaintext, vault_id)?;
        let active = u32::try_from(inner.active_account_count()).unwrap_or(u32::MAX);
        let bio_present = parsed.header.biometric_slot().is_some();

        reset_backoff_state(backoff_path, &vault_id_str, integrity)?;

        self.session = Some(UnlockedVault {
            vault_id,
            header: parsed.header,
            dek,
            inner,
        });

        Ok(VaultStatus {
            exists: true,
            is_unlocked: true,
            biometric_slot_present: bio_present,
            account_count: active,
            lockout_remaining_seconds: 0,
            failed_attempts: 0,
        })
    }

    /// Reads the biometric slot header metadata strictly for native Android JNI handoff.
    pub fn read_biometric_slot_header(
        vault_path: &Path,
    ) -> Result<Option<BiometricSlotHeader>, VaultError> {
        if !vault_path.exists() {
            return Err(VaultError::VaultNotFound);
        }
        let file_bytes = read_file_bytes(vault_path)?;
        let parsed = parse_envelope(&file_bytes)?;
        match parsed.header.biometric_slot() {
            Some(slot) => Ok(Some(slot.decode_header_for_jni()?)),
            None => Ok(None),
        }
    }

    /// Enrolls or replaces the Android Keystore biometric slot and performs a mandatory
    /// full payload re-seal with a fresh 24-byte `payload_nonce` and updated `AAD_payload`.
    #[allow(clippy::too_many_arguments)]
    pub fn enroll_biometric_slot(
        &mut self,
        vault_path: &Path,
        key_alias: String,
        security_level: String,
        iv_bytes: &[u8],
        wrapped_bio_secret_bytes: &[u8],
        plaintext_bio_secret: &[u8; KEY_LEN],
        now_unix_s: i64,
    ) -> Result<(), VaultError> {
        let sess = self.session.as_mut().ok_or(VaultError::VaultLocked)?;
        let new_slot = wrap_dek_with_biometric_secret(
            &sess.vault_id,
            &sess.dek,
            key_alias,
            security_level,
            iv_bytes,
            wrapped_bio_secret_bytes,
            plaintext_bio_secret,
        )?;

        let mut next_header = sess.header.clone();
        next_header.set_biometric_slot(new_slot);
        next_header.updated_at = now_unix_s;

        // Mandatory full payload re-seal under fresh 24B payload_nonce + updated AAD_payload.
        let sealed = seal_inner_vault(&next_header, &sess.dek, &sess.inner)?;
        atomic_write_file(vault_path, &sealed)?;
        sess.header = next_header;
        Ok(())
    }

    /// Removes the biometric slot and performs a mandatory full payload re-seal with a
    /// fresh 24-byte `payload_nonce` and updated `AAD_payload`.
    pub fn disable_biometric_slot(
        &mut self,
        vault_path: &Path,
        now_unix_s: i64,
    ) -> Result<(), VaultError> {
        let sess = self.session.as_mut().ok_or(VaultError::VaultLocked)?;
        let mut next_header = sess.header.clone();
        if !next_header.remove_biometric_slots() {
            return Err(VaultError::BiometricSlotUnavailable);
        }
        next_header.updated_at = now_unix_s;

        let sealed = seal_inner_vault(&next_header, &sess.dek, &sess.inner)?;
        atomic_write_file(vault_path, &sealed)?;
        sess.header = next_header;
        Ok(())
    }

    /// Unlocks an existing `.sahayak` vault using a Keystore-unwrapped 32-byte `bio_slot_secret`.
    pub fn unlock_vault_with_biometric_secret(
        &mut self,
        vault_path: &Path,
        backoff_path: &Path,
        plaintext_bio_secret: &[u8; KEY_LEN],
        integrity: &dyn BackoffIntegrityProvider,
    ) -> Result<VaultStatus, VaultError> {
        if !vault_path.exists() {
            return Err(VaultError::VaultNotFound);
        }

        let file_bytes = read_file_bytes(vault_path)?;
        let parsed = parse_envelope(&file_bytes)?;
        let vault_id = parsed.header.vault_id;
        let vault_id_str = vault_id.to_string();

        let eval = evaluate_backoff_state(backoff_path, &vault_id_str, integrity)?;
        if eval.lockout_remaining_seconds > 0 {
            return Err(VaultError::LockedOut {
                remaining_seconds: eval.lockout_remaining_seconds,
            });
        }

        let bio_slot = parsed
            .header
            .biometric_slot()
            .ok_or(VaultError::BiometricSlotUnavailable)?;

        let Ok(dek) = unwrap_dek_with_biometric_secret(&vault_id, bio_slot, plaintext_bio_secret)
        else {
            let (failed_attempts, lockout_remaining_seconds) =
                record_failed_attempt(backoff_path, &vault_id_str, integrity)?;
            return Err(VaultError::AuthenticationFailed {
                failed_attempts,
                lockout_remaining_seconds,
            });
        };

        let plaintext = open_envelope_with_dek(&parsed, &dek)?;
        let inner = parse_inner_vault(&plaintext, vault_id)?;
        let active = u32::try_from(inner.active_account_count()).unwrap_or(u32::MAX);

        reset_backoff_state(backoff_path, &vault_id_str, integrity)?;

        self.session = Some(UnlockedVault {
            vault_id,
            header: parsed.header,
            dek,
            inner,
        });

        Ok(VaultStatus {
            exists: true,
            is_unlocked: true,
            biometric_slot_present: true,
            account_count: active,
            lockout_remaining_seconds: 0,
            failed_attempts: 0,
        })
    }

    /// Rotates the master password by verifying `current_password`, re-wrapping the DEK with a
    /// fresh 16-byte Argon2id salt + 24-byte `wrap_nonce`, and performing a mandatory full payload
    /// re-seal under a fresh 24-byte `payload_nonce` and updated `AAD_payload`.
    ///
    /// **Security Refinement**: If failed verification hits the 5-attempt lockout threshold,
    /// immediately locks and zeroizes the active `UnlockedVault` session.
    pub fn change_master_password(
        &mut self,
        vault_path: &Path,
        backoff_path: &Path,
        current_password: &str,
        new_password: &str,
        now_unix_s: i64,
        integrity: &dyn BackoffIntegrityProvider,
    ) -> Result<(), VaultError> {
        if self.session.is_none() {
            return Err(VaultError::VaultLocked);
        }
        validate_new_master_password(new_password)?;

        self.verify_active_session_master_password(backoff_path, current_password, integrity)?;

        let sess = self.session.as_mut().ok_or(VaultError::VaultLocked)?;
        let new_pw_slot =
            wrap_dek_with_password(&sess.vault_id, &sess.dek, new_password.as_bytes())?;
        let mut next_header = sess.header.clone();
        next_header.set_password_slot(new_pw_slot);
        next_header.updated_at = now_unix_s;

        // Mandatory full payload re-seal under fresh 24B payload_nonce + updated AAD_payload.
        let sealed = seal_inner_vault(&next_header, &sess.dek, &sess.inner)?;
        atomic_write_file(vault_path, &sealed)?;
        sess.header = next_header;
        Ok(())
    }

    /// Confirms `confirm_master_password`, strips device-local biometric slots, and seals
    /// portable `.sahayak` encrypted backup bytes with a fresh 24-byte `payload_nonce`.
    ///
    /// **Security Refinement**: If failed verification hits the 5-attempt lockout threshold,
    /// immediately locks and zeroizes the active `UnlockedVault` session.
    pub fn export_encrypted_backup_bytes(
        &mut self,
        backoff_path: &Path,
        confirm_master_password: &str,
        now_unix_s: i64,
        integrity: &dyn BackoffIntegrityProvider,
    ) -> Result<Vec<u8>, VaultError> {
        if self.session.is_none() {
            return Err(VaultError::VaultLocked);
        }

        self.verify_active_session_master_password(
            backoff_path,
            confirm_master_password,
            integrity,
        )?;

        let sess = self.session.as_ref().ok_or(VaultError::VaultLocked)?;
        let export_header = sess.header.clone_for_portable_export(now_unix_s);
        seal_inner_vault(&export_header, &sess.dek, &sess.inner)
    }

    /// Lists all active (non-deleted) accounts as secret-free summaries.
    pub fn list_accounts(&self) -> Result<Vec<AccountSummary>, VaultError> {
        let sess = self.session.as_ref().ok_or(VaultError::VaultLocked)?;
        Ok(sess
            .inner
            .accounts
            .iter()
            .filter(|a| a.is_active())
            .map(VaultAccount::to_summary)
            .collect())
    }

    /// Computes live OTP codes for every active account at `now_unix_s` (strictly OS wall clock).
    pub fn compute_live_otps(&self, now_unix_s: i64) -> Result<Vec<LiveOtp>, VaultError> {
        let sess = self.session.as_ref().ok_or(VaultError::VaultLocked)?;
        let mut out = Vec::with_capacity(sess.inner.accounts.len());

        for account in sess.inner.accounts.iter().filter(|a| a.is_active()) {
            let decoded = decode_base32_secret(&account.secret_base32)?;
            match account.otp_type {
                OtpType::Totp => {
                    let snap = generate_totp(
                        decoded.raw_bytes(),
                        now_unix_s,
                        account.period,
                        account.algorithm,
                        account.digits,
                    )?;
                    out.push(LiveOtp {
                        account_id: account.id,
                        formatted_code: snap.formatted_code,
                        raw_code: snap.raw_code,
                        period_seconds: snap.period_seconds,
                        remaining_seconds: snap.remaining_seconds,
                        progress: snap.progress,
                        is_expiring_soon: snap.is_expiring_soon,
                    });
                }
                OtpType::Hotp => {
                    let raw = generate_hotp(
                        decoded.raw_bytes(),
                        account.counter,
                        account.algorithm,
                        account.digits,
                    )?;
                    let formatted = format_otp_code(&raw);
                    out.push(LiveOtp {
                        account_id: account.id,
                        formatted_code: formatted,
                        raw_code: raw,
                        period_seconds: 0,
                        remaining_seconds: 0,
                        progress: 1.0,
                        is_expiring_soon: false,
                    });
                }
            }
        }

        Ok(out)
    }

    /// Advances an HOTP account's counter by 1, persists the vault atomically, and returns the new OTP.
    pub fn increment_hotp_counter(
        &mut self,
        vault_path: &Path,
        account_id: Uuid,
        now_unix_s: i64,
    ) -> Result<LiveOtp, VaultError> {
        let sess = self.session.as_mut().ok_or(VaultError::VaultLocked)?;
        let mut next_inner = sess.inner.clone();
        let account = next_inner
            .accounts
            .iter_mut()
            .find(|a| a.id == account_id && a.is_active())
            .ok_or(VaultError::AccountNotFound)?;

        if account.otp_type != OtpType::Hotp {
            return Err(VaultError::InvalidAccountParameters {
                reason: "only HOTP accounts support counter increment".to_owned(),
            });
        }

        let next_counter = account.counter.saturating_add(1);
        let decoded = decode_base32_secret(&account.secret_base32)?;
        let raw_code = generate_hotp(
            decoded.raw_bytes(),
            next_counter,
            account.algorithm,
            account.digits,
        )?;
        let formatted_code = format_otp_code(&raw_code);

        account.counter = next_counter;
        account.updated_at = now_unix_s;
        next_inner.revision = next_inner.revision.saturating_add(1);

        let mut next_header = sess.header.clone();
        next_header.updated_at = now_unix_s;

        let sealed = seal_inner_vault(&next_header, &sess.dek, &next_inner)?;
        atomic_write_file(vault_path, &sealed)?;

        sess.inner = next_inner;
        sess.header = next_header;

        Ok(LiveOtp {
            account_id,
            formatted_code,
            raw_code,
            period_seconds: 0,
            remaining_seconds: 0,
            progress: 1.0,
            is_expiring_soon: false,
        })
    }

    /// Parses an `otpauth://` URI, adds the account to the unlocked vault, and persists atomically.
    pub fn add_account_from_uri(
        &mut self,
        vault_path: &Path,
        uri: &str,
        now_unix_s: i64,
    ) -> Result<AccountSummary, VaultError> {
        let parsed = parse_otpauth_uri(uri)?;
        let input = ManualAccountInput {
            issuer: parsed.issuer.clone(),
            account_name: parsed.account_name.clone(),
            secret_base32: parsed.secret_base32_zeroizing(),
            otp_type: parsed.otp_type,
            algorithm: parsed.algorithm,
            digits: parsed.digits,
            period: parsed.period,
            counter: parsed.counter,
            tags: Vec::new(),
        };
        self.add_account_manual(vault_path, &input, now_unix_s)
    }

    /// Validates and adds a manual account entry to the unlocked vault and persists atomically.
    pub fn add_account_manual(
        &mut self,
        vault_path: &Path,
        input: &ManualAccountInput,
        now_unix_s: i64,
    ) -> Result<AccountSummary, VaultError> {
        let sess = self.session.as_mut().ok_or(VaultError::VaultLocked)?;

        if !(MIN_OTP_DIGITS..=MAX_OTP_DIGITS).contains(&input.digits) {
            return Err(VaultError::InvalidAccountParameters {
                reason: format!("digits must be in {MIN_OTP_DIGITS}..={MAX_OTP_DIGITS}"),
            });
        }
        if input.otp_type == OtpType::Totp
            && !(MIN_TOTP_PERIOD_SECONDS..=MAX_TOTP_PERIOD_SECONDS).contains(&input.period)
        {
            return Err(VaultError::InvalidAccountParameters {
                reason: format!(
                    "period must be in {MIN_TOTP_PERIOD_SECONDS}..={MAX_TOTP_PERIOD_SECONDS}s"
                ),
            });
        }

        let issuer = sanitize_label(&input.issuer);
        let account_name = sanitize_label(&input.account_name);
        if issuer.is_empty() && account_name.is_empty() {
            return Err(VaultError::InvalidAccountParameters {
                reason: "account requires a non-empty issuer or account name".to_owned(),
            });
        }

        let normalized = decode_base32_secret(&input.secret_base32)?;
        let tags: Vec<String> = input
            .tags
            .iter()
            .map(|t| sanitize_label(t))
            .filter(|t| !t.is_empty())
            .collect();

        let account = VaultAccount {
            id: Uuid::new_v4(),
            issuer,
            account_name,
            secret_base32: normalized.canonical_base32().to_owned(),
            otp_type: input.otp_type,
            algorithm: input.algorithm,
            digits: input.digits,
            period: input.period,
            counter: input.counter,
            tags,
            pinned: false,
            created_at: now_unix_s,
            updated_at: now_unix_s,
            deleted_at: None,
        };
        let summary = account.to_summary();

        let mut next_inner = sess.inner.clone();
        next_inner.accounts.push(account);
        next_inner.revision = next_inner.revision.saturating_add(1);

        let mut next_header = sess.header.clone();
        next_header.updated_at = now_unix_s;

        let sealed = seal_inner_vault(&next_header, &sess.dek, &next_inner)?;
        atomic_write_file(vault_path, &sealed)?;

        sess.inner = next_inner;
        sess.header = next_header;
        Ok(summary)
    }

    /// Updates non-secret display metadata (issuer, account name, tags, pinned) for an account.
    pub fn update_account_metadata(
        &mut self,
        vault_path: &Path,
        input: &UpdateAccountMetadataInput,
        now_unix_s: i64,
    ) -> Result<AccountSummary, VaultError> {
        let sess = self.session.as_mut().ok_or(VaultError::VaultLocked)?;

        let issuer = sanitize_label(&input.issuer);
        let account_name = sanitize_label(&input.account_name);
        if issuer.is_empty() && account_name.is_empty() {
            return Err(VaultError::InvalidAccountParameters {
                reason: "account requires a non-empty issuer or account name".to_owned(),
            });
        }

        let mut next_inner = sess.inner.clone();
        let account = next_inner
            .accounts
            .iter_mut()
            .find(|a| a.id == input.id && a.is_active())
            .ok_or(VaultError::AccountNotFound)?;

        account.issuer = issuer;
        account.account_name = account_name;
        account.tags = input
            .tags
            .iter()
            .map(|t| sanitize_label(t))
            .filter(|t| !t.is_empty())
            .collect();
        account.pinned = input.pinned;
        account.updated_at = now_unix_s;
        let summary = account.to_summary();

        next_inner.revision = next_inner.revision.saturating_add(1);

        let mut next_header = sess.header.clone();
        next_header.updated_at = now_unix_s;

        let sealed = seal_inner_vault(&next_header, &sess.dek, &next_inner)?;
        atomic_write_file(vault_path, &sealed)?;

        sess.inner = next_inner;
        sess.header = next_header;
        Ok(summary)
    }

    /// Soft-deletes an account by recording a `deleted_at` tombstone (sync-compatible).
    pub fn soft_delete_account(
        &mut self,
        vault_path: &Path,
        account_id: Uuid,
        now_unix_s: i64,
    ) -> Result<(), VaultError> {
        let sess = self.session.as_mut().ok_or(VaultError::VaultLocked)?;
        let mut next_inner = sess.inner.clone();
        let account = next_inner
            .accounts
            .iter_mut()
            .find(|a| a.id == account_id && a.is_active())
            .ok_or(VaultError::AccountNotFound)?;

        account.deleted_at = Some(now_unix_s);
        account.updated_at = now_unix_s;
        next_inner.revision = next_inner.revision.saturating_add(1);

        let mut next_header = sess.header.clone();
        next_header.updated_at = now_unix_s;

        let sealed = seal_inner_vault(&next_header, &sess.dek, &next_inner)?;
        atomic_write_file(vault_path, &sealed)?;

        sess.inner = next_inner;
        sess.header = next_header;
        Ok(())
    }

    /// Decrypts `backup_bytes` with `backup_password` and previews Merge conflicts without writing.
    pub fn inspect_backup_for_restore(
        &self,
        vault_path: &Path,
        backup_bytes: &[u8],
        backup_password: &str,
    ) -> Result<RestorePreview, VaultError> {
        let (_header, _dek, incoming_inner) =
            open_backup_bytes(backup_bytes, backup_password.as_bytes())?;

        if !vault_path.exists() {
            return Ok(preview_initial_restore(&incoming_inner));
        }

        let sess = self.session.as_ref().ok_or(VaultError::VaultLocked)?;
        Ok(preview_merge(&sess.inner, &incoming_inner))
    }

    /// Restores an encrypted `.sahayak` backup in either first-launch, `Merge`, or `Replace` mode.
    ///
    /// - Existing locked vault: hard-rejects both `Merge` and `Replace` with `VaultError::VaultLocked`.
    /// - First-launch or `Replace`: registers the restored `vault_id` sentinel via
    ///   `BackoffIntegrityProvider` and atomically initializes a clean `backoff_state.json`.
    #[allow(clippy::too_many_arguments)]
    pub fn execute_backup_restore(
        &mut self,
        vault_path: &Path,
        backoff_path: &Path,
        backup_bytes: &[u8],
        backup_password: &str,
        mode: RestoreMode,
        confirm_replace: bool,
        conflict_resolutions: &[(Uuid, ConflictResolutionChoice)],
        now_unix_s: i64,
        integrity: &dyn BackoffIntegrityProvider,
    ) -> Result<VaultStatus, VaultError> {
        let (incoming_header, incoming_dek, incoming_inner) =
            open_backup_bytes(backup_bytes, backup_password.as_bytes())?;

        if !vault_path.exists() {
            // First-launch restore: strip any device-local biometric slots and re-seal cleanly.
            let clean_header = incoming_header.clone_for_portable_export(now_unix_s);
            let sealed = seal_inner_vault(&clean_header, &incoming_dek, &incoming_inner)?;
            atomic_write_file(vault_path, &sealed)?;

            let restored_id = clean_header.vault_id;
            let restored_id_str = restored_id.to_string();
            integrity.register_vault_sentinel(&restored_id_str)?;
            reset_backoff_state(backoff_path, &restored_id_str, integrity)?;

            let active = u32::try_from(incoming_inner.active_account_count()).unwrap_or(u32::MAX);
            self.session = Some(UnlockedVault {
                vault_id: restored_id,
                header: clean_header,
                dek: incoming_dek,
                inner: incoming_inner,
            });

            return Ok(VaultStatus {
                exists: true,
                is_unlocked: true,
                biometric_slot_present: false,
                account_count: active,
                lockout_remaining_seconds: 0,
                failed_attempts: 0,
            });
        }

        // Existing local vault MUST be unlocked before Merge or Replace.
        if self.session.is_none() {
            return Err(VaultError::VaultLocked);
        }

        match mode {
            RestoreMode::Merge => {
                let sess = self.session.as_mut().ok_or(VaultError::VaultLocked)?;
                let mut next_inner = sess.inner.clone();
                apply_merge(
                    &mut next_inner,
                    &incoming_inner,
                    conflict_resolutions,
                    now_unix_s,
                );

                let mut next_header = sess.header.clone();
                next_header.updated_at = now_unix_s;

                let sealed = seal_inner_vault(&next_header, &sess.dek, &next_inner)?;
                atomic_write_file(vault_path, &sealed)?;

                sess.inner = next_inner;
                sess.header = next_header;

                let active = u32::try_from(sess.inner.active_account_count()).unwrap_or(u32::MAX);
                Ok(VaultStatus {
                    exists: true,
                    is_unlocked: true,
                    biometric_slot_present: sess.header.biometric_slot().is_some(),
                    account_count: active,
                    lockout_remaining_seconds: 0,
                    failed_attempts: 0,
                })
            }
            RestoreMode::Replace => {
                if !confirm_replace {
                    return Err(VaultError::ReplaceConfirmationRequired);
                }
                let clean_header = incoming_header.clone_for_portable_export(now_unix_s);
                let sealed = seal_inner_vault(&clean_header, &incoming_dek, &incoming_inner)?;
                atomic_write_file(vault_path, &sealed)?;

                let restored_id = clean_header.vault_id;
                let restored_id_str = restored_id.to_string();
                integrity.register_vault_sentinel(&restored_id_str)?;
                reset_backoff_state(backoff_path, &restored_id_str, integrity)?;

                let active =
                    u32::try_from(incoming_inner.active_account_count()).unwrap_or(u32::MAX);
                self.session = Some(UnlockedVault {
                    vault_id: restored_id,
                    header: clean_header,
                    dek: incoming_dek,
                    inner: incoming_inner,
                });

                Ok(VaultStatus {
                    exists: true,
                    is_unlocked: true,
                    biometric_slot_present: false,
                    account_count: active,
                    lockout_remaining_seconds: 0,
                    failed_attempts: 0,
                })
            }
        }
    }

    fn verify_active_session_master_password(
        &mut self,
        backoff_path: &Path,
        candidate_password: &str,
        integrity: &dyn BackoffIntegrityProvider,
    ) -> Result<(), VaultError> {
        let (vault_id, vault_id_str, pw_slot, expected_dek) = {
            let sess = self.session.as_ref().ok_or(VaultError::VaultLocked)?;
            let pw_slot = sess
                .header
                .password_slot()
                .ok_or_else(|| VaultError::MalformedEnvelope {
                    reason: "missing primary password slot in active session".to_owned(),
                })?
                .clone();
            (
                sess.vault_id,
                sess.vault_id.to_string(),
                pw_slot,
                sess.dek.clone(),
            )
        };

        let eval = evaluate_backoff_state(backoff_path, &vault_id_str, integrity)?;
        if eval.lockout_remaining_seconds > 0 {
            self.lock_vault();
            return Err(VaultError::LockedOut {
                remaining_seconds: eval.lockout_remaining_seconds,
            });
        }

        let verified =
            match unwrap_dek_with_password(&vault_id, &pw_slot, candidate_password.as_bytes()) {
                Ok(unwrapped_dek) => ct_eq_bytes(unwrapped_dek.as_ref(), expected_dek.as_ref()),
                Err(_) => false,
            };

        if !verified {
            let (failed_attempts, lockout_remaining_seconds) =
                record_failed_attempt(backoff_path, &vault_id_str, integrity)?;
            if lockout_remaining_seconds > 0 {
                // Security Refinement: hitting the 5-attempt lockout threshold while unlocked
                // immediately locks and zeroizes the in-memory UnlockedVault session.
                self.lock_vault();
            }
            return Err(VaultError::AuthenticationFailed {
                failed_attempts,
                lockout_remaining_seconds,
            });
        }

        reset_backoff_state(backoff_path, &vault_id_str, integrity)?;
        Ok(())
    }
}

fn open_backup_bytes(
    backup_bytes: &[u8],
    backup_password: &[u8],
) -> Result<(VaultHeader, Zeroizing<[u8; KEY_LEN]>, InnerVaultV1), VaultError> {
    let parsed = parse_envelope(backup_bytes)?;
    let vault_id = parsed.header.vault_id;
    let pw_slot = parsed
        .header
        .password_slot()
        .ok_or_else(|| VaultError::MalformedEnvelope {
            reason: "backup envelope missing primary password slot".to_owned(),
        })?;

    let dek = unwrap_dek_with_password(&vault_id, pw_slot, backup_password).map_err(|_| {
        VaultError::AuthenticationFailed {
            failed_attempts: 0,
            lockout_remaining_seconds: 0,
        }
    })?;
    let plaintext = open_envelope_with_dek(&parsed, &dek)?;
    let inner = parse_inner_vault(&plaintext, vault_id)?;
    Ok((parsed.header, dek, inner))
}

fn seal_inner_vault(
    header: &VaultHeader,
    dek: &[u8; KEY_LEN],
    inner: &InnerVaultV1,
) -> Result<Vec<u8>, VaultError> {
    let inner_json =
        Zeroizing::new(
            serde_json::to_vec(inner).map_err(|err| VaultError::CryptoError {
                message: format!("failed to serialize inner vault: {err}"),
            })?,
        );
    seal_envelope(header, dek, &inner_json)
}

fn parse_inner_vault(
    plaintext: &[u8],
    expected_vault_id: Uuid,
) -> Result<InnerVaultV1, VaultError> {
    let inner: InnerVaultV1 =
        serde_json::from_slice(plaintext).map_err(|_| VaultError::IntegrityCheckFailed)?;
    if inner.inner_schema_version != INNER_SCHEMA_VERSION_V1 || inner.vault_id != expected_vault_id
    {
        return Err(VaultError::IntegrityCheckFailed);
    }
    Ok(inner)
}

fn read_file_bytes(path: &Path) -> Result<Vec<u8>, VaultError> {
    fs::read(path).map_err(|err| VaultError::IoError {
        message: format!("failed to read file: {err}"),
    })
}

/// Atomically writes `bytes` to `path` via sibling `.tmp` + `sync_all()` (`fsync`) + `rename()`.
pub fn atomic_write_file(path: &Path, bytes: &[u8]) -> Result<(), VaultError> {
    if let Some(parent) = path.parent().filter(|p| !p.as_os_str().is_empty()) {
        fs::create_dir_all(parent).map_err(|err| VaultError::IoError {
            message: format!("failed to create parent directory: {err}"),
        })?;
    }

    let tmp_path = build_tmp_path(path);
    let write_result = (|| -> Result<(), std::io::Error> {
        let mut file = OpenOptions::new()
            .write(true)
            .create(true)
            .truncate(true)
            .open(&tmp_path)?;
        file.write_all(bytes)?;
        file.sync_all()?;
        drop(file);
        fs::rename(&tmp_path, path)?;
        Ok(())
    })();

    if let Err(err) = write_result {
        let _ = fs::remove_file(&tmp_path);
        return Err(VaultError::IoError {
            message: format!("atomic file write failed: {err}"),
        });
    }
    Ok(())
}

fn build_tmp_path(path: &Path) -> PathBuf {
    let file_name = path.file_name().and_then(|n| n.to_str()).unwrap_or("vault");
    let unique = Uuid::new_v4();
    let tmp_name = format!(".{file_name}.{unique}.tmp");
    match path.parent() {
        Some(parent) => parent.join(tmp_name),
        None => PathBuf::from(tmp_name),
    }
}
