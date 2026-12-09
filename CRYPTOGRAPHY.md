# Sahayak Cryptographic Specification

**Format Version:** `SHYK` v1 (`FORMAT_VERSION_V1 = 1`)  
**Implementation Crate:** `sahayak-core` (`rust/core/`, `#![forbid(unsafe_code)]`) & `sahayak-bridge` (`rust/bridge/`)  
**Android Keystore Bridge:** `io.github.bitdevcode.sahayak` (`android/app/src/main/kotlin/`)

This document specifies the exact cryptographic primitives, key hierarchy, binary framing, AAD bindings, hardware biometric wrapping, brute-force backoff authentication, and OTP algorithms implemented in Sahayak v1.0.

## 1. Audited Cryptographic Primitives

Sahayak uses standard, audited RustCrypto primitives exclusively (never custom cryptography):

| Purpose | Algorithm / Standard | Rust Crate | Parameters / Lengths |
| --- | --- | --- | --- |
| **AEAD Encryption** | `XChaCha20-Poly1305` (draft-irtf-cfrg-xchacha) | `chacha20poly1305 ^0.10.1` | 256-bit key (`32 B`), 192-bit nonce (`24 B`), 128-bit tag (`16 B`) |
| **Password KDF** | `Argon2id` v0x13 (RFC 9106) | `argon2 ^0.5.3` | `m = 65536 KiB` (64 MiB), `t = 3`, `p = 1`, `16 B` salt, `32 B` output |
| **Key Derivation** | `HKDF-SHA256` (RFC 5869) | `hkdf ^0.12.4`, `sha2 ^0.10.9` | Salt = `vault_id` (16 raw UUID bytes), 32-byte OKM |
| **CSPRNG** | OS Entropy (`getrandom(2)` / `SecureRandom`) | `getrandom ^0.2.15` (Rust), `java.security.SecureRandom` (Android) | `getrandom` for DEK, salts, and nonces; Android `SecureRandom` for 32-byte `bio_slot_secret` |
| **Memory Zeroization** | Deterministic wipe on drop | `zeroize ^1.8.1` | `Zeroizing<T>` and `#[derive(Zeroize, ZeroizeOnDrop)]` |
| **Constant-Time Compare** | Side-channel-resistant eq | `subtle ^2.6.1` | `ConstantTimeEq` for magic, tags, secrets |
| **OTP MACs** | `HMAC-SHA1`, `HMAC-SHA256`, `HMAC-SHA512` | `hmac ^0.12.1`, `sha1 ^0.10.6`, `sha2 ^0.10.9` | RFC 4226 (HOTP) & RFC 6238 (TOTP) |
| **Android Biometric Wrap** | Android Keystore `AES/GCM/NoPadding` | Android Framework (`AndroidKeyStore`) | 256-bit hardware key, 96-bit (`12 B`) IV, 128-bit (`16 B`) tag |
| **Android Backoff MAC** | Android Keystore `HmacSHA256` | Android Framework (`AndroidKeyStore`) | 256-bit non-exportable hardware key, `MessageDigest.isEqual` |

## 2. `.sahayak` Binary Envelope (`SHYK` v1)

Every `.sahayak` vault file (both active on-device vaults and exported backups) uses deterministic big-endian binary framing implemented in `rust/core/src/crypto/envelope.rs`.

### 2.1 Byte Layout

| Offset | Length (Bytes) | Field | Encoding / Notes |
| --- | --- | --- | --- |
| `0` | `4` | `magic` | ASCII literal `SHYK` (`0x53 0x48 0x59 0x4B`), verified in constant time |
| `4` | `2` | `format_version` | `u16` big-endian; must equal `1` (`FORMAT_VERSION_V1`) |
| `6` | `4` | `header_len` | `u32` big-endian (`H`); strictly `1 <= H <= 65536` (`MAX_HEADER_LEN`) |
| `10` | `H` | `raw_header_bytes` | UTF-8 JSON-serialized `VaultHeader` |
| `10 + H` | `24` | `payload_nonce` | Fresh 192-bit CSPRNG nonce (`XCHACHA_NONCE_LEN`) |
| `34 + H` | `N + 16` | `ciphertext_and_tag` | `XChaCha20-Poly1305` ciphertext (`N` bytes) followed by 16-byte Poly1305 tag |

**Global Size Caps:**
- Maximum header size: `65,536` bytes (`64 KiB`).
- Maximum total vault file size: `16,777,216` bytes (`16 MiB`, enforced in both Rust `parse_envelope`/`seal_envelope` and Kotlin `SafDocumentManager.readStreamWithCap`).
- Minimum valid file size: `10 + 1 + 24 + 16 = 51` bytes.

### 2.2 Verbatim `AAD_payload` Binding & Mandatory Full Payload Re-Seal

```text
AAD_payload = file_bytes[0 .. 10 + header_len]
            = magic (4 B) || format_version (2 B) || header_len (4 B) || raw_header_bytes (H B)
```

During decryption (`parse_envelope` + `open_envelope_with_dek`), the **exact raw bytes** from offset `0` through `10 + header_len` are passed verbatim as `AAD_payload`—never re-serialized JSON—preventing canonicalization or whitespace-mutation forgery.

**Mandatory Full Payload Re-Seal Invariant ([ADR-007](docs/memory.md#adr-007-mandatory-full-payload-re-sealing-on-header-mutations--exportrestore-guards)):**
Any operation that mutates `VaultHeader` (`change_master_password`, `enroll_biometric_slot`, `disable_biometric_slot`, `export_encrypted_backup_bytes`) **must** generate a brand-new 24-byte CSPRNG `payload_nonce` and re-encrypt the full inner vault JSON under the new `AAD_payload`. Modifying a header without re-sealing would invalidate the Poly1305 tag; reusing a nonce under the same `payload_key` is structurally prevented because `seal_envelope` always draws fresh randomness from `getrandom`.

## 3. Key Hierarchy & Envelope Key Wrapping

Sahayak separates user authentication credentials from the vault's Data Encryption Key (`DEK`) via two-level envelope wrapping:

```text
                       Random 256-bit DEK (generated once per vault_id)
                                             |
              +------------------------------+------------------------------+
              |                              |                              |
   Password Slot Wrap              Biometric Slot Wrap             Inner Vault Payload
   ------------------              -------------------             -------------------
   master_password                 Android Keystore AES-256-GCM    HKDF-SHA256(
         |                          unwraps 32B bio_slot_secret      ikm  = DEK,
   Argon2id v0x13                        |                           salt = vault_id (16 B),
   (64 MiB, t=3, p=1, 16B salt)    HKDF-SHA256(                      info = "sahayak-v1-vault-payload"
         |                           ikm  = bio_slot_secret,       ) -> payload_key (32 B)
   KEK (32 B, Zeroizing)             salt = vault_id (16 B),                |
         |                           info = "sahayak-v1-bio-slot-wrap"  XChaCha20-Poly1305(
   HKDF-SHA256(                    ) -> bio_wrap_key (32 B)               key   = payload_key,
     ikm  = KEK,                         |                                nonce = payload_nonce (24 B),
     salt = vault_id (16 B),       XChaCha20-Poly1305(                    aad   = AAD_payload,
     info = "sahayak-v1-pw-slot-wrap" key = bio_wrap_key,                 msg   = InnerVaultV1 JSON
   ) -> pw_wrap_key (32 B)           nonce = wrap_nonce (24 B),         ) -> ciphertext || tag
         |                           aad   = AAD_bio_slot,
   XChaCha20-Poly1305(               msg   = DEK (32 B)
     key   = pw_wrap_key,          ) -> wrapped_dek (48 B)
     nonce = wrap_nonce (24 B),
     aad   = AAD_pw_slot,
     msg   = DEK (32 B)
   ) -> wrapped_dek (48 B)
```

### 3.1 HKDF-SHA256 Domain Separation Labels (`rust/core/src/crypto/mod.rs`)

All HKDF-SHA256 derivations use the 16 raw bytes of `header.vault_id` (UUIDv4) as the HKDF `salt`, and one of three fixed ASCII `info` labels:

1. `b"sahayak-v1-pw-slot-wrap"` (`HKDF_INFO_PW_SLOT_WRAP`) — wraps/unwraps `DEK` under the Argon2id master KEK.
2. `b"sahayak-v1-bio-slot-wrap"` (`HKDF_INFO_BIO_SLOT_WRAP`) — wraps/unwraps `DEK` under the 32-byte `bio_slot_secret`.
3. `b"sahayak-v1-vault-payload"` (`HKDF_INFO_VAULT_PAYLOAD`) — derives the payload AEAD key from `DEK`.

### 3.2 Argon2id Anti-Downgrade & DoS Bounds (`rust/core/src/crypto/kdf.rs`)

New v1 vaults lock `Argon2id` v0x13 (`version = 19`) to:
- `memory_kib = 65_536` (64 MiB)
- `iterations = 3`
- `parallelism = 1`
- `salt = 16 bytes` (CSPRNG, Base64-encoded in header)

When parsing an existing vault or imported backup, `Argon2Params::validate_and_decode_salt()` rejects parameters outside these strict bounds to prevent downgrade attacks and memory/CPU DoS:
- `algorithm == "argon2id"`, `version == 19`
- `65_536 <= memory_kib <= 262_144` (64 MiB – 256 MiB)
- `3 <= iterations <= 16`
- `1 <= parallelism <= 4`
- `salt` decodes to exactly `16` bytes

### 3.3 Key Slot AAD Construction (`rust/core/src/crypto/envelope.rs`)

- **Password Slot AAD (`AAD_pw_slot`):**
  ```text
  b"sahayak-v1-slot:" || vault_id_bytes (16 B) || b":" || slot_id || b":password:"
    || "{algorithm}:v{version}:m={memory_kib}:t={iterations}:p={parallelism}:{salt_b64}"
  ```
- **Biometric Slot AAD (`AAD_bio_slot`):**
  ```text
  b"sahayak-v1-slot:" || vault_id_bytes (16 B) || b":" || slot_id
    || b":biometric_android_keystore:keystore:aes256gcm:"
    || key_alias || b":" || security_level || b":" || iv_b64 || b":" || wrapped_bio_secret_b64
  ```

Allowlisted `cipher_id` is strictly `"xchacha20-poly1305"`. On password change (`change_master_password`), a fresh 16-byte salt and fresh 24-byte `wrap_nonce` are generated to re-wrap the existing `DEK`, followed by a full payload re-seal with a fresh 24-byte `payload_nonce`.

## 4. Android Keystore Biometric Wrapping & Direct JNI Handoff

Biometric unlock is implemented across `KeystoreBiometricManager.kt`, `RustBioJni.kt`, and `rust/bridge/src/jni_bio_bridge.rs`.

1. **Key Properties:**
   - Alias format: `sahayak_bio_v1_<UUIDv4>`.
   - Algorithm: `AES/GCM/NoPadding`, 256-bit key (`PURPOSE_ENCRYPT | PURPOSE_DECRYPT`).
   - `setUserAuthenticationRequired(true)` and `setInvalidatedByBiometricEnrollment(true)`.
   - API 30+: `setUserAuthenticationParameters(0, AUTH_BIOMETRIC_STRONG)`.
   - API 26–29: `setUserAuthenticationValidityDurationSeconds(-1)`.
   - `BiometricPrompt` requires `BiometricManager.Authenticators.BIOMETRIC_STRONG` (Class 3 only; weak face unlock and device PIN fallback are disallowed).
2. **StrongBox-to-TEE Fallback:**
   - `KeystoreBiometricManager.prepareEncryptCipherWithFallback()` wraps **both** `KeyGenerator.generateKey()` **and** `Cipher.init(ENCRYPT_MODE, key)` in `StrongBoxUnavailableException` / `ProviderException` catch blocks, deleting any broken StrongBox alias before falling back cleanly to TEE.
3. **Zero-Dart-Exposure Secret Handoff:**
   - **Enrollment:** After `BiometricPrompt` authorizes the encrypt `Cipher`, Kotlin generates a 32-byte CSPRNG `bio_slot_secret`, encrypts it with the hardware cipher (`wrapped_bio_secret` = 48 B, `iv` = 12 B), passes `(iv, wrapped_bio_secret, plaintext_bio_secret)` directly into Rust via `RustBioJni.nativeEnrollBiometricSlot`, and immediately executes `Arrays.fill(bioSecret, 0)` in `finally`. Rust moves the byte slice into `Zeroizing<[u8; 32]>`, wraps `DEK`, and re-seals the vault.
   - **Unlock:** Kotlin reads slot metadata (`key_alias`, `security_level`, `iv`, `wrapped_bio_secret`) directly from Rust via `RustBioJni.nativeReadBiometricSlotHeader`, unwraps `bio_slot_secret` using the `BiometricPrompt`-authorized decrypt `Cipher`, passes it directly to Rust via `RustBioJni.nativeUnlockWithBiometricSecret`, and wipes the Kotlin array in `finally`.
   - **Invalidation Recovery:** Enrolling or removing a device biometric causes `KeyPermanentlyInvalidatedException`; Kotlin deletes the invalidated alias and returns `key_invalidated`, prompting master password unlock.
   - **Portable Backup Stripping:** `VaultHeader::clone_for_portable_export` removes all `BiometricAndroidKeystore` slots before re-sealing exported `.sahayak` backups.

## 5. Persistent Brute-Force Backoff & Dual-Clock HMAC Integrity

Implemented in `rust/core/src/vault/backoff.rs` and `BackoffMacManager.kt`.

### 5.1 Lockout Tiers & Enforcement Points

| Consecutive Failed Attempts | Enforced Cooldown |
| --- | --- |
| `1` – `4` | `0s` |
| `5` | `30s` (`LOCKOUT_TIER_1_SECONDS`) |
| `6` | `120s` / `2m` (`LOCKOUT_TIER_2_SECONDS`) |
| `7+` or Tamper/Deletion Detected | `900s` / `15m` (`LOCKOUT_TIER_3_SECONDS`) |

Unified enforcement applies to `unlock_vault_with_password`, `unlock_vault_with_biometric_secret`, `change_master_password`, and `export_encrypted_backup_bytes`. If an active unlocked session reaches the 5-attempt lockout threshold during `change_master_password` or `export_encrypted_backup_bytes`, the in-memory `UnlockedVault` is immediately locked and zeroized.

### 5.2 Hardware-Authenticated State & Anti-Bypass Mechanics

- **Canonical MAC Input:**
  ```text
  sahayak-v1-backoff:{version}:{vault_id}:{failed_attempts}:{boot_count}:{locked_until_elapsed_ms}:{locked_until_wall_epoch_s}
  ```
- **MAC Key:** Non-exportable 256-bit `HmacSHA256` key (`sahayak_backoff_mac_v1`) stored in `AndroidKeyStore` (`userAuthenticationRequired = false` so verification works while locked), verified in constant time via `MessageDigest.isEqual`.
- **Anti-Deletion Sentinel:** Creating or restoring a vault registers a non-exportable Keystore sentinel key (`sahayak_vault_sentinel_<sha256(vault_id)>`). If `backoff_state.json` is deleted or fails MAC verification while the sentinel exists, `evaluate_backoff_state` escalates to `failed_attempts = 7` and a 15-minute lockout, re-sealing the state atomically (`write .tmp` -> `sync_all()` -> `rename()`).
- **Hybrid Monotonic + Reboot Clock:** Within the same `boot_count`, remaining cooldown is computed strictly from `SystemClock.elapsedRealtime()` (immune to wall-clock rollback). Across a reboot (`boot_count` changed), remaining cooldown is `max(wall_remaining.min(tier_cooldown), tier_cooldown.saturating_sub(elapsed_since_boot_s))`, defeating clock-forward + reboot bypasses while surviving RTC resets.

## 6. OTP Engine & `otpauth://` Hardening

- **HOTP (RFC 4226, `rust/core/src/otp/hotp.rs`):** Big-endian 64-bit counter `C`, `HMAC-{SHA1,SHA256,SHA512}(K, C)`, RFC 4226 Section 5.4 dynamic truncation (`offset = hash[len - 1] & 0x0f`, 31-bit big-endian integer masked with `0x7fff_ffff`), modulo `10^digits` (`digits in 6..=8`). Validated against all 10 official RFC 4226 Appendix D test vectors.
- **TOTP (RFC 6238, `rust/core/src/otp/totp.rs`):** `T = floor(unix_timestamp_u64 / period_u64)` using unsigned 64-bit arithmetic (Year 2038+ and Year 2100+ safe). Validated against all official RFC 6238 Appendix B SHA-1, SHA-256, and SHA-512 test vectors up to timestamp `20000000000` (year 2603).
- **Base32 (`rust/core/src/otp/base32.rs`):** Strict RFC 4648 alphabet (`A–Z`, `2–7`) after stripping whitespace/hyphens and uppercasing; rejects invalid characters, non-canonical trailing bits, and empty secrets; `Debug` implementation redacts the secret (`"[REDACTED]"`).
- **`otpauth://` Parser (`rust/core/src/otpauth.rs`):** Rejects URIs `> 2048` bytes, rejects non-`otpauth` schemes, rejects duplicate query parameters, enforces `digits in 6..=8` and bounded `period` (`1..=86400`), strips ASCII/Unicode control characters from labels/issuers, and moves decoded secrets directly into `Zeroizing`.

For the application threat model, honest FFI memory boundary, and offline release signing verification, see [SECURITY.md](SECURITY.md).
