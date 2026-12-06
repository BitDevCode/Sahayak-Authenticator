use chacha20poly1305::{
    XChaCha20Poly1305, XNonce,
    aead::{Aead, KeyInit, Payload},
};
use zeroize::Zeroizing;

use crate::crypto::{KEY_LEN, POLY1305_TAG_LEN, XCHACHA_NONCE_LEN};
use crate::error::VaultError;

/// Encrypts `plaintext` with XChaCha20-Poly1305 binding `aad`.
///
/// Returns `ciphertext || poly1305_tag (16 bytes)`.
pub fn encrypt_xchacha20_poly1305(
    key: &[u8; KEY_LEN],
    nonce: &[u8; XCHACHA_NONCE_LEN],
    aad: &[u8],
    plaintext: &[u8],
) -> Result<Vec<u8>, VaultError> {
    let cipher = XChaCha20Poly1305::new_from_slice(key).map_err(|_| VaultError::CryptoError {
        message: "invalid XChaCha20-Poly1305 key length".to_owned(),
    })?;
    let xnonce = XNonce::from_slice(nonce);
    cipher
        .encrypt(
            xnonce,
            Payload {
                msg: plaintext,
                aad,
            },
        )
        .map_err(|_| VaultError::CryptoError {
            message: "XChaCha20-Poly1305 encryption failed".to_owned(),
        })
}

/// Decrypts and authenticates `ciphertext_and_tag` with XChaCha20-Poly1305 binding `aad`.
///
/// Returns decrypted plaintext wrapped in `Zeroizing<Vec<u8>>`, or
/// `VaultError::IntegrityCheckFailed` if authentication fails.
pub fn decrypt_xchacha20_poly1305(
    key: &[u8; KEY_LEN],
    nonce: &[u8; XCHACHA_NONCE_LEN],
    aad: &[u8],
    ciphertext_and_tag: &[u8],
) -> Result<Zeroizing<Vec<u8>>, VaultError> {
    if ciphertext_and_tag.len() < POLY1305_TAG_LEN {
        return Err(VaultError::IntegrityCheckFailed);
    }
    let cipher = XChaCha20Poly1305::new_from_slice(key).map_err(|_| VaultError::CryptoError {
        message: "invalid XChaCha20-Poly1305 key length".to_owned(),
    })?;
    let xnonce = XNonce::from_slice(nonce);
    let plaintext = cipher
        .decrypt(
            xnonce,
            Payload {
                msg: ciphertext_and_tag,
                aad,
            },
        )
        .map_err(|_| VaultError::IntegrityCheckFailed)?;
    Ok(Zeroizing::new(plaintext))
}
