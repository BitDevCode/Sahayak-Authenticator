use core::fmt;

use uuid::Uuid;
use zeroize::Zeroizing;

use crate::crypto::KEY_LEN;
use crate::crypto::envelope::VaultHeader;
use crate::vault::model::InnerVaultV1;

/// In-memory unlocked vault session.
///
/// Dropping this struct deterministically zeroizes both the 256-bit DEK and every
/// `VaultAccount.secret_base32` inside `inner`.
pub struct UnlockedVault {
    pub vault_id: Uuid,
    pub header: VaultHeader,
    pub dek: Zeroizing<[u8; KEY_LEN]>,
    pub inner: InnerVaultV1,
}

impl fmt::Debug for UnlockedVault {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("UnlockedVault")
            .field("vault_id", &self.vault_id)
            .field("key_slot_count", &self.header.key_slots.len())
            .field("dek", &"[REDACTED]")
            .field("inner", &self.inner)
            .finish_non_exhaustive()
    }
}
