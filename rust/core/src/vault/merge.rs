use std::collections::HashMap;

use uuid::Uuid;

use crate::crypto::ct_eq_bytes;
use crate::vault::model::{InnerVaultV1, VaultAccount};

/// Restore strategy when importing an encrypted `.sahayak` backup into an existing vault.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RestoreMode {
    Merge,
    Replace,
}

/// Explicit per-account user resolution when a Merge restore encounters a conflicting UUID.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ConflictResolutionChoice {
    KeepLocal,
    UseIncoming,
    KeepBothAsNewCopy,
}

/// Secret-free description of a single UUID conflict between local and incoming backups.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RestoreConflict {
    pub account_id: Uuid,
    pub local_issuer: String,
    pub local_account_name: String,
    pub local_updated_at: i64,
    pub incoming_issuer: String,
    pub incoming_account_name: String,
    pub incoming_updated_at: i64,
}

/// Secret-free preview of what importing a backup would do.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RestorePreview {
    pub incoming_total: u32,
    pub new_accounts: u32,
    pub conflicts: Vec<RestoreConflict>,
}

/// Inspects an incoming vault against a local vault without mutating either.
pub fn preview_merge(local: &InnerVaultV1, incoming: &InnerVaultV1) -> RestorePreview {
    let local_by_id: HashMap<Uuid, &VaultAccount> =
        local.accounts.iter().map(|acc| (acc.id, acc)).collect();

    let mut incoming_total: u32 = 0;
    let mut new_accounts: u32 = 0;
    let mut conflicts = Vec::new();

    for inc in &incoming.accounts {
        if inc.is_active() {
            incoming_total = incoming_total.saturating_add(1);
        }

        match local_by_id.get(&inc.id) {
            None => {
                if inc.is_active() {
                    new_accounts = new_accounts.saturating_add(1);
                }
            }
            Some(loc) => {
                if !accounts_materially_equal(loc, inc) {
                    conflicts.push(RestoreConflict {
                        account_id: inc.id,
                        local_issuer: loc.issuer.clone(),
                        local_account_name: loc.account_name.clone(),
                        local_updated_at: loc.updated_at,
                        incoming_issuer: inc.issuer.clone(),
                        incoming_account_name: inc.account_name.clone(),
                        incoming_updated_at: inc.updated_at,
                    });
                }
            }
        }
    }

    RestorePreview {
        incoming_total,
        new_accounts,
        conflicts,
    }
}

/// Produces a preview for a first-launch restore (no local vault exists yet).
pub fn preview_initial_restore(incoming: &InnerVaultV1) -> RestorePreview {
    let active = u32::try_from(incoming.active_account_count()).unwrap_or(u32::MAX);
    RestorePreview {
        incoming_total: active,
        new_accounts: active,
        conflicts: Vec::new(),
    }
}

/// Merges `incoming` into `local` applying explicit `resolutions` for conflicting UUIDs.
///
/// Unspecified conflicts default conservatively to `ConflictResolutionChoice::KeepLocal`.
pub fn apply_merge(
    local: &mut InnerVaultV1,
    incoming: &InnerVaultV1,
    resolutions: &[(Uuid, ConflictResolutionChoice)],
    now_unix_s: i64,
) {
    let resolution_map: HashMap<Uuid, ConflictResolutionChoice> =
        resolutions.iter().copied().collect();
    let mut index_by_id: HashMap<Uuid, usize> = local
        .accounts
        .iter()
        .enumerate()
        .map(|(idx, acc)| (acc.id, idx))
        .collect();

    for inc in &incoming.accounts {
        if let Some(&local_idx) = index_by_id.get(&inc.id) {
            let loc = &local.accounts[local_idx];
            if accounts_materially_equal(loc, inc) {
                if inc.updated_at > loc.updated_at {
                    local.accounts[local_idx].updated_at = inc.updated_at;
                }
                continue;
            }

            let choice = resolution_map
                .get(&inc.id)
                .copied()
                .unwrap_or(ConflictResolutionChoice::KeepLocal);

            match choice {
                ConflictResolutionChoice::KeepLocal => {}
                ConflictResolutionChoice::UseIncoming => {
                    local.accounts[local_idx] = inc.clone();
                }
                ConflictResolutionChoice::KeepBothAsNewCopy => {
                    if inc.is_active() {
                        let mut copied = inc.clone();
                        copied.id = Uuid::new_v4();
                        copied.created_at = now_unix_s;
                        copied.updated_at = now_unix_s;
                        let new_idx = local.accounts.len();
                        index_by_id.insert(copied.id, new_idx);
                        local.accounts.push(copied);
                    }
                }
            }
        } else {
            let new_idx = local.accounts.len();
            index_by_id.insert(inc.id, new_idx);
            local.accounts.push(inc.clone());
        }
    }

    local.revision = local.revision.saturating_add(1);
}

fn accounts_materially_equal(a: &VaultAccount, b: &VaultAccount) -> bool {
    a.issuer == b.issuer
        && a.account_name == b.account_name
        && ct_eq_bytes(a.secret_base32.as_bytes(), b.secret_base32.as_bytes())
        && a.otp_type == b.otp_type
        && a.algorithm == b.algorithm
        && a.digits == b.digits
        && a.period == b.period
        && a.counter == b.counter
        && a.tags == b.tags
        && a.pinned == b.pinned
        && a.deleted_at == b.deleted_at
}
