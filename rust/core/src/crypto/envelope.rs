use data_encoding::BASE64;
use serde::{Deserialize, Serialize};
use uuid::Uuid;
use zeroize::Zeroizing;

use crate::crypto::aead::{decrypt_xchacha20_poly1305, encrypt_xchacha20_poly1305};
use crate::crypto::kdf::{Argon2Params, derive_kek_argon2id, derive_subkey_hkdf};
use crate::crypto::{
    HKDF_INFO_BIO_SLOT_WRAP, HKDF_INFO_PW_SLOT_WRAP, HKDF_INFO_VAULT_PAYLOAD, KEY_LEN,
    KEYSTORE_GCM_IV_LEN, POLY1305_TAG_LEN, XCHACHA_NONCE_LEN, ct_eq_bytes, random_array,
};
use crate::error::VaultError;

/// Fixed 4-byte ASCII magic header for `.sahayak` vault files.
pub const VAULT_MAGIC: [u8; 4] = *b"SHYK";

/// Current versioned vault binary envelope format version.
pub const FORMAT_VERSION_V1: u16 = 1;

/// Exact fixed prefix size: magic (4) + `format_version` (2) + `header_len` (4).
pub const ENVELOPE_PREFIX_LEN: usize = 10;

/// Strict allowlisted AEAD cipher identifier for v1 vaults.
pub const CIPHER_ID_V1: &str = "xchacha20-poly1305";

/// Default slot IDs.
pub const PASSWORD_SLOT_ID: &str = "pw-primary";
pub const BIOMETRIC_SLOT_ID: &str = "bio-android-1";

/// Maximum unencrypted JSON header size (64 KiB).
pub const MAX_HEADER_LEN: usize = 65_536;

/// Maximum `.sahayak` vault file size (16 MiB).
pub const MAX_VAULT_FILE_BYTES: usize = 16 * 1024 * 1024;

/// Unencrypted versioned vault header authenticated verbatim as part of `AAD_payload`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct VaultHeader {
    pub schema_version: u16,
    pub vault_id: Uuid,
    pub cipher_id: String,
    pub created_at: i64,
    pub updated_at: i64,
    pub key_slots: Vec<KeySlot>,
}

impl VaultHeader {
    /// Finds the primary password key slot.
    pub fn password_slot(&self) -> Option<&PasswordKeySlot> {
        self.key_slots.iter().find_map(|slot| match slot {
            KeySlot::Password(pw) => Some(pw),
            KeySlot::BiometricAndroidKeystore(_) => None,
        })
    }

    /// Finds the Android Keystore biometric key slot, if enrolled.
    pub fn biometric_slot(&self) -> Option<&BiometricKeySlot> {
        self.key_slots.iter().find_map(|slot| match slot {
            KeySlot::BiometricAndroidKeystore(bio) => Some(bio),
            KeySlot::Password(_) => None,
        })
    }

    /// Replaces the primary password slot in place.
    pub fn set_password_slot(&mut self, new_slot: PasswordKeySlot) {
        self.key_slots
            .retain(|slot| !matches!(slot, KeySlot::Password(_)));
        self.key_slots.insert(0, KeySlot::Password(new_slot));
    }

    /// Inserts or replaces the biometric slot in place.
    pub fn set_biometric_slot(&mut self, new_slot: BiometricKeySlot) {
        self.key_slots
            .retain(|slot| !matches!(slot, KeySlot::BiometricAndroidKeystore(_)));
        self.key_slots
            .push(KeySlot::BiometricAndroidKeystore(new_slot));
    }

    /// Removes all biometric slots (used when disabling biometrics or exporting backups).
    /// Returns `true` if at least one biometric slot was removed.
    pub fn remove_biometric_slots(&mut self) -> bool {
        let before = self.key_slots.len();
        self.key_slots
            .retain(|slot| !matches!(slot, KeySlot::BiometricAndroidKeystore(_)));
        self.key_slots.len() != before
    }

    /// Produces a backup-safe header clone with all device-local biometric slots stripped.
    #[must_use]
    pub fn clone_for_portable_export(&self, exported_at: i64) -> Self {
        let mut cloned = self.clone();
        cloned.remove_biometric_slots();
        cloned.updated_at = exported_at;
        cloned
    }
}

/// Envelope key wrapping slots stored in `VaultHeader`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "slot_type", rename_all = "snake_case")]
pub enum KeySlot {
    Password(PasswordKeySlot),
    BiometricAndroidKeystore(BiometricKeySlot),
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct PasswordKeySlot {
    pub slot_id: String,
    pub kdf: Argon2Params,
    pub wrap_nonce_b64: String,
    pub wrapped_dek_b64: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct BiometricKeySlot {
    pub slot_id: String,
    pub keystore: AndroidKeystoreMetadata,
    pub wrap_nonce_b64: String,
    pub wrapped_dek_b64: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AndroidKeystoreMetadata {
    pub key_alias: String,
    pub security_level: String,
    pub iv_b64: String,
    pub wrapped_bio_secret_b64: String,
}

/// Decoded biometric slot header returned strictly to native Android JNI (never to Dart).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct BiometricSlotHeader {
    pub key_alias: String,
    pub security_level: String,
    pub iv_bytes: Vec<u8>,
    pub wrapped_bio_secret_bytes: Vec<u8>,
}

impl BiometricKeySlot {
    /// Decodes validated raw metadata bytes for direct Kotlin JNI handoff.
    pub fn decode_header_for_jni(&self) -> Result<BiometricSlotHeader, VaultError> {
        let iv_bytes = BASE64
            .decode(self.keystore.iv_b64.as_bytes())
            .map_err(|_| VaultError::MalformedEnvelope {
                reason: "invalid Base64 IV in biometric slot".to_owned(),
            })?;
        if iv_bytes.len() != KEYSTORE_GCM_IV_LEN {
            return Err(VaultError::MalformedEnvelope {
                reason: format!(
                    "biometric keystore IV must be {KEYSTORE_GCM_IV_LEN} bytes, got {}",
                    iv_bytes.len()
                ),
            });
        }

        let wrapped_bio_secret_bytes = BASE64
            .decode(self.keystore.wrapped_bio_secret_b64.as_bytes())
            .map_err(|_| VaultError::MalformedEnvelope {
                reason: "invalid Base64 wrapped biometric secret".to_owned(),
            })?;
        if wrapped_bio_secret_bytes.len() < KEY_LEN + POLY1305_TAG_LEN {
            return Err(VaultError::MalformedEnvelope {
                reason: "wrapped biometric secret is truncated".to_owned(),
            });
        }

        Ok(BiometricSlotHeader {
            key_alias: self.keystore.key_alias.clone(),
            security_level: self.keystore.security_level.clone(),
            iv_bytes,
            wrapped_bio_secret_bytes,
        })
    }
}

/// Zero-copy parsed `.sahayak` binary envelope retaining exact raw `AAD_payload` bytes.
#[derive(Debug)]
pub struct ParsedEnvelope<'a> {
    pub format_version: u16,
    pub aad_bytes: &'a [u8],
    pub header: VaultHeader,
    pub payload_nonce: [u8; XCHACHA_NONCE_LEN],
    pub ciphertext_and_tag: &'a [u8],
}

/// Builds the canonical `AAD_slot` for password DEK wrapping.
fn build_password_slot_aad(vault_id: &Uuid, slot_id: &str, kdf: &Argon2Params) -> Vec<u8> {
    let mut aad = Vec::with_capacity(128);
    aad.extend_from_slice(b"sahayak-v1-slot:");
    aad.extend_from_slice(vault_id.as_bytes());
    aad.push(b':');
    aad.extend_from_slice(slot_id.as_bytes());
    aad.extend_from_slice(b":password:");
    aad.extend_from_slice(kdf.canonical_aad_descriptor().as_bytes());
    aad
}

/// Builds the canonical `AAD_slot` for Android Keystore biometric DEK wrapping.
fn build_biometric_slot_aad(
    vault_id: &Uuid,
    slot_id: &str,
    keystore: &AndroidKeystoreMetadata,
) -> Vec<u8> {
    let mut aad = Vec::with_capacity(160);
    aad.extend_from_slice(b"sahayak-v1-slot:");
    aad.extend_from_slice(vault_id.as_bytes());
    aad.push(b':');
    aad.extend_from_slice(slot_id.as_bytes());
    aad.extend_from_slice(b":biometric_android_keystore:keystore:aes256gcm:");
    aad.extend_from_slice(keystore.key_alias.as_bytes());
    aad.push(b':');
    aad.extend_from_slice(keystore.security_level.as_bytes());
    aad.push(b':');
    aad.extend_from_slice(keystore.iv_b64.as_bytes());
    aad.push(b':');
    aad.extend_from_slice(keystore.wrapped_bio_secret_b64.as_bytes());
    aad
}

/// Wraps `dek` into a new `PasswordKeySlot` with a fresh 16-byte Argon2id salt and fresh 24-byte nonce.
pub fn wrap_dek_with_password(
    vault_id: &Uuid,
    dek: &[u8; KEY_LEN],
    master_password: &[u8],
) -> Result<PasswordKeySlot, VaultError> {
    let kdf = Argon2Params::generate_v1()?;
    let kek = derive_kek_argon2id(master_password, &kdf)?;
    let wrap_key = derive_subkey_hkdf(&kek, vault_id.as_bytes(), HKDF_INFO_PW_SLOT_WRAP)?;
    let wrap_nonce = random_array::<XCHACHA_NONCE_LEN>()?;
    let slot_aad = build_password_slot_aad(vault_id, PASSWORD_SLOT_ID, &kdf);
    let wrapped_dek = encrypt_xchacha20_poly1305(&wrap_key, &wrap_nonce, &slot_aad, dek)?;

    Ok(PasswordKeySlot {
        slot_id: PASSWORD_SLOT_ID.to_owned(),
        kdf,
        wrap_nonce_b64: BASE64.encode(&wrap_nonce),
        wrapped_dek_b64: BASE64.encode(&wrapped_dek),
    })
}

/// Unwraps the 256-bit DEK from a `PasswordKeySlot` using `master_password`.
///
/// Returns `VaultError::IntegrityCheckFailed` on wrong password or tampered slot.
pub fn unwrap_dek_with_password(
    vault_id: &Uuid,
    slot: &PasswordKeySlot,
    master_password: &[u8],
) -> Result<Zeroizing<[u8; KEY_LEN]>, VaultError> {
    let kek = derive_kek_argon2id(master_password, &slot.kdf)?;
    let wrap_key = derive_subkey_hkdf(&kek, vault_id.as_bytes(), HKDF_INFO_PW_SLOT_WRAP)?;
    let wrap_nonce = decode_fixed_b64::<XCHACHA_NONCE_LEN>(&slot.wrap_nonce_b64, "wrap_nonce")?;
    let wrapped_dek = BASE64
        .decode(slot.wrapped_dek_b64.as_bytes())
        .map_err(|_| VaultError::MalformedEnvelope {
            reason: "invalid Base64 wrapped_dek in password slot".to_owned(),
        })?;
    let slot_aad = build_password_slot_aad(vault_id, &slot.slot_id, &slot.kdf);
    let dek_vec = decrypt_xchacha20_poly1305(&wrap_key, &wrap_nonce, &slot_aad, &wrapped_dek)?;
    if dek_vec.len() != KEY_LEN {
        return Err(VaultError::IntegrityCheckFailed);
    }
    let mut dek = Zeroizing::new([0_u8; KEY_LEN]);
    dek.copy_from_slice(dek_vec.as_slice());
    Ok(dek)
}

/// Wraps `dek` into a `BiometricKeySlot` using an Android Keystore-protected 32-byte `bio_slot_secret`.
pub fn wrap_dek_with_biometric_secret(
    vault_id: &Uuid,
    dek: &[u8; KEY_LEN],
    key_alias: String,
    security_level: String,
    iv_bytes: &[u8],
    wrapped_bio_secret_bytes: &[u8],
    plaintext_bio_secret: &[u8; KEY_LEN],
) -> Result<BiometricKeySlot, VaultError> {
    if key_alias.trim().is_empty() {
        return Err(VaultError::InvalidAccountParameters {
            reason: "biometric key_alias must not be empty".to_owned(),
        });
    }
    if security_level != "strongbox" && security_level != "tee" {
        return Err(VaultError::InvalidAccountParameters {
            reason: "biometric security_level must be 'strongbox' or 'tee'".to_owned(),
        });
    }
    if iv_bytes.len() != KEYSTORE_GCM_IV_LEN {
        return Err(VaultError::InvalidAccountParameters {
            reason: format!("biometric IV must be exactly {KEYSTORE_GCM_IV_LEN} bytes"),
        });
    }
    if wrapped_bio_secret_bytes.len() < KEY_LEN + POLY1305_TAG_LEN {
        return Err(VaultError::InvalidAccountParameters {
            reason: "wrapped biometric secret is too short".to_owned(),
        });
    }

    let keystore = AndroidKeystoreMetadata {
        key_alias,
        security_level,
        iv_b64: BASE64.encode(iv_bytes),
        wrapped_bio_secret_b64: BASE64.encode(wrapped_bio_secret_bytes),
    };

    let wrap_key = derive_subkey_hkdf(
        plaintext_bio_secret,
        vault_id.as_bytes(),
        HKDF_INFO_BIO_SLOT_WRAP,
    )?;
    let wrap_nonce = random_array::<XCHACHA_NONCE_LEN>()?;
    let slot_aad = build_biometric_slot_aad(vault_id, BIOMETRIC_SLOT_ID, &keystore);
    let wrapped_dek = encrypt_xchacha20_poly1305(&wrap_key, &wrap_nonce, &slot_aad, dek)?;

    Ok(BiometricKeySlot {
        slot_id: BIOMETRIC_SLOT_ID.to_owned(),
        keystore,
        wrap_nonce_b64: BASE64.encode(&wrap_nonce),
        wrapped_dek_b64: BASE64.encode(&wrapped_dek),
    })
}

/// Unwraps the 256-bit DEK from a `BiometricKeySlot` using `plaintext_bio_secret`.
pub fn unwrap_dek_with_biometric_secret(
    vault_id: &Uuid,
    slot: &BiometricKeySlot,
    plaintext_bio_secret: &[u8; KEY_LEN],
) -> Result<Zeroizing<[u8; KEY_LEN]>, VaultError> {
    let _ = slot.decode_header_for_jni()?;
    let wrap_key = derive_subkey_hkdf(
        plaintext_bio_secret,
        vault_id.as_bytes(),
        HKDF_INFO_BIO_SLOT_WRAP,
    )?;
    let wrap_nonce = decode_fixed_b64::<XCHACHA_NONCE_LEN>(&slot.wrap_nonce_b64, "wrap_nonce")?;
    let wrapped_dek = BASE64
        .decode(slot.wrapped_dek_b64.as_bytes())
        .map_err(|_| VaultError::MalformedEnvelope {
            reason: "invalid Base64 wrapped_dek in biometric slot".to_owned(),
        })?;
    let slot_aad = build_biometric_slot_aad(vault_id, &slot.slot_id, &slot.keystore);
    let dek_vec = decrypt_xchacha20_poly1305(&wrap_key, &wrap_nonce, &slot_aad, &wrapped_dek)?;
    if dek_vec.len() != KEY_LEN {
        return Err(VaultError::IntegrityCheckFailed);
    }
    let mut dek = Zeroizing::new([0_u8; KEY_LEN]);
    dek.copy_from_slice(dek_vec.as_slice());
    Ok(dek)
}

/// Seals `header` and `plaintext_inner_json` into a `.sahayak` SHYK v1 binary envelope.
///
/// **Invariant**: Always generates a fresh 24-byte CSPRNG `payload_nonce` and binds
/// `magic || format_version || header_len || raw_header_bytes` as `AAD_payload`.
pub fn seal_envelope(
    header: &VaultHeader,
    dek: &[u8; KEY_LEN],
    plaintext_inner_json: &[u8],
) -> Result<Vec<u8>, VaultError> {
    validate_header_invariants(header)?;

    let header_bytes = serde_json::to_vec(header).map_err(|err| VaultError::CryptoError {
        message: format!("failed to serialize vault header: {err}"),
    })?;
    if header_bytes.is_empty() || header_bytes.len() > MAX_HEADER_LEN {
        return Err(VaultError::MalformedEnvelope {
            reason: format!(
                "serialized header length {} exceeds limit {MAX_HEADER_LEN}",
                header_bytes.len()
            ),
        });
    }

    let header_len_u32 =
        u32::try_from(header_bytes.len()).map_err(|_| VaultError::MalformedEnvelope {
            reason: "header length exceeds u32".to_owned(),
        })?;

    let mut out = Vec::with_capacity(
        ENVELOPE_PREFIX_LEN
            + header_bytes.len()
            + XCHACHA_NONCE_LEN
            + plaintext_inner_json.len()
            + POLY1305_TAG_LEN,
    );
    out.extend_from_slice(&VAULT_MAGIC);
    out.extend_from_slice(&FORMAT_VERSION_V1.to_be_bytes());
    out.extend_from_slice(&header_len_u32.to_be_bytes());
    out.extend_from_slice(&header_bytes);

    // Exact raw prefix + header bytes form AAD_payload.
    let payload_nonce = random_array::<XCHACHA_NONCE_LEN>()?;
    let payload_key = derive_subkey_hkdf(dek, header.vault_id.as_bytes(), HKDF_INFO_VAULT_PAYLOAD)?;
    let ciphertext_and_tag =
        encrypt_xchacha20_poly1305(&payload_key, &payload_nonce, &out, plaintext_inner_json)?;

    out.extend_from_slice(&payload_nonce);
    out.extend_from_slice(&ciphertext_and_tag);

    if out.len() > MAX_VAULT_FILE_BYTES {
        return Err(VaultError::MalformedEnvelope {
            reason: format!("sealed vault exceeds maximum size of {MAX_VAULT_FILE_BYTES} bytes"),
        });
    }

    Ok(out)
}

/// Parses and validates the framing and unencrypted header of a `.sahayak` file without decrypting.
pub fn parse_envelope(file_bytes: &[u8]) -> Result<ParsedEnvelope<'_>, VaultError> {
    if file_bytes.len() > MAX_VAULT_FILE_BYTES {
        return Err(VaultError::MalformedEnvelope {
            reason: format!("vault file exceeds maximum size of {MAX_VAULT_FILE_BYTES} bytes"),
        });
    }
    let min_size = ENVELOPE_PREFIX_LEN + 1 + XCHACHA_NONCE_LEN + POLY1305_TAG_LEN;
    if file_bytes.len() < min_size {
        return Err(VaultError::MalformedEnvelope {
            reason: "vault file is truncated".to_owned(),
        });
    }

    let magic = &file_bytes[0..4];
    if !ct_eq_bytes(magic, &VAULT_MAGIC) {
        return Err(VaultError::MalformedEnvelope {
            reason: "invalid vault file magic bytes (expected SHYK)".to_owned(),
        });
    }

    let format_version = u16::from_be_bytes([file_bytes[4], file_bytes[5]]);
    if format_version != FORMAT_VERSION_V1 {
        return Err(VaultError::UnsupportedVaultVersion {
            found: format_version,
        });
    }

    let header_len = usize::try_from(u32::from_be_bytes([
        file_bytes[6],
        file_bytes[7],
        file_bytes[8],
        file_bytes[9],
    ]))
    .map_err(|_| VaultError::MalformedEnvelope {
        reason: "invalid header length".to_owned(),
    })?;

    if header_len == 0 || header_len > MAX_HEADER_LEN {
        return Err(VaultError::MalformedEnvelope {
            reason: format!("header length {header_len} out of bounds"),
        });
    }

    let aad_end = ENVELOPE_PREFIX_LEN.checked_add(header_len).ok_or_else(|| {
        VaultError::MalformedEnvelope {
            reason: "header length overflow".to_owned(),
        }
    })?;
    let nonce_end =
        aad_end
            .checked_add(XCHACHA_NONCE_LEN)
            .ok_or_else(|| VaultError::MalformedEnvelope {
                reason: "nonce offset overflow".to_owned(),
            })?;

    if file_bytes.len() < nonce_end + POLY1305_TAG_LEN {
        return Err(VaultError::MalformedEnvelope {
            reason: "vault file truncated before ciphertext/tag".to_owned(),
        });
    }

    let aad_bytes = &file_bytes[..aad_end];
    let header_bytes = &file_bytes[ENVELOPE_PREFIX_LEN..aad_end];
    let header: VaultHeader =
        serde_json::from_slice(header_bytes).map_err(|_| VaultError::MalformedEnvelope {
            reason: "corrupted vault JSON header".to_owned(),
        })?;

    validate_header_invariants(&header)?;

    let payload_nonce: [u8; XCHACHA_NONCE_LEN] = file_bytes[aad_end..nonce_end]
        .try_into()
        .map_err(|_| VaultError::MalformedEnvelope {
            reason: "invalid payload nonce slice".to_owned(),
        })?;
    let ciphertext_and_tag = &file_bytes[nonce_end..];

    Ok(ParsedEnvelope {
        format_version,
        aad_bytes,
        header,
        payload_nonce,
        ciphertext_and_tag,
    })
}

/// Decrypts and authenticates the inner vault JSON using `dek` and the verbatim `AAD_payload`.
pub fn open_envelope_with_dek(
    parsed: &ParsedEnvelope<'_>,
    dek: &[u8; KEY_LEN],
) -> Result<Zeroizing<Vec<u8>>, VaultError> {
    let payload_key = derive_subkey_hkdf(
        dek,
        parsed.header.vault_id.as_bytes(),
        HKDF_INFO_VAULT_PAYLOAD,
    )?;
    decrypt_xchacha20_poly1305(
        &payload_key,
        &parsed.payload_nonce,
        parsed.aad_bytes,
        parsed.ciphertext_and_tag,
    )
}

fn validate_header_invariants(header: &VaultHeader) -> Result<(), VaultError> {
    if header.schema_version != FORMAT_VERSION_V1 {
        return Err(VaultError::UnsupportedVaultVersion {
            found: header.schema_version,
        });
    }
    if header.cipher_id != CIPHER_ID_V1 {
        return Err(VaultError::UnsupportedCipher {
            found: header.cipher_id.clone(),
        });
    }
    if header.password_slot().is_none() {
        return Err(VaultError::MalformedEnvelope {
            reason: "vault header must contain a primary password key slot".to_owned(),
        });
    }
    for slot in &header.key_slots {
        match slot {
            KeySlot::Password(pw) => {
                let _ = pw.kdf.validate_and_decode_salt()?;
                let _ = decode_fixed_b64::<XCHACHA_NONCE_LEN>(&pw.wrap_nonce_b64, "wrap_nonce")?;
            }
            KeySlot::BiometricAndroidKeystore(bio) => {
                let _ = bio.decode_header_for_jni()?;
                let _ = decode_fixed_b64::<XCHACHA_NONCE_LEN>(&bio.wrap_nonce_b64, "wrap_nonce")?;
            }
        }
    }
    Ok(())
}

fn decode_fixed_b64<const N: usize>(input: &str, field_name: &str) -> Result<[u8; N], VaultError> {
    let bytes = BASE64
        .decode(input.as_bytes())
        .map_err(|_| VaultError::MalformedEnvelope {
            reason: format!("invalid Base64 in field '{field_name}'"),
        })?;
    bytes.try_into().map_err(|_| VaultError::MalformedEnvelope {
        reason: format!("field '{field_name}' must decode to exactly {N} bytes"),
    })
}
