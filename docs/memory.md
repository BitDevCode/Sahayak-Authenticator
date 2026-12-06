# Sahayak — Architectural Decision Records (`docs/memory.md`)

This document is the canonical decision log for **Sahayak** (`.sahayak`), capturing every locked architectural, cryptographic, platform, and dependency decision so all build slices remain consistent and auditable.

---

## Locked Architectural Decisions (Phase 1 & Pre-Slice 1 Revisions)

### ADR-001: Project Identity, Vault Extension & F-Droid Purity
- **Status**: Locked
- **Decision**: Project name is **Sahayak**, encrypted vault file extension is **`.sahayak`**, license is **GNU GPL-3.0**, and Android package ID is parameterized as `io.github.<your-github-username>.sahayak` (to be substituted prior to Slice 4 release).
- **Invariants**: 100% OSI-approved FOSS only. Zero Google Play Services, zero Firebase, zero Google ML Kit, zero Syncfusion/proprietary libraries, zero `INTERNET` permission, zero `READ_EXTERNAL_STORAGE` permission, `android:allowBackup="false"`, and `FLAG_SECURE` enforced on the app window.

### ADR-002: Two-Crate Rust Workspace Architecture (`sahayak-core` + `sahayak-bridge`)
- **Status**: Locked
- **Decision**: Split `rust/` into a two-crate Cargo workspace (MSRV `Rust >= 1.85`, Edition `2024`):
  1. `rust/core/` (`sahayak-core`, pure `rlib`): Contains 100% pure cryptographic primitives, RFC 4226/6238 OTP generation, `otpauth://` URI parsing, `SHYK` v1 envelope framing & re-sealing, inner vault state, Merge/Replace engine, and the `BackoffIntegrityProvider` trait. **Zero** `flutter_rust_bridge` and **zero** `jni` dependencies.
  2. `rust/bridge/` (`sahayak-bridge`, `cdylib` / `staticlib`, added in Slice 2): Thin adapter depending on `sahayak-core`, `flutter_rust_bridge ^2.13.0`, and `#[cfg(target_os = "android")] jni`.
- **Slice 1 Guardrail**: Keep `members = ["core"]` in `rust/Cargo.toml` during Slice 1 so `cargo test` and `cargo clippy -- -D warnings` pass cleanly out of the box before Slice 2 adds `"bridge"`.

### ADR-003: Coherent RustCrypto Dependency Generation & Modern Flutter Versions
- **Status**: Locked
- **Decision**:
  - Pin one coherent stable RustCrypto generation in `rust/core/Cargo.toml` under Rust >= 1.85:
    - `chacha20poly1305 ^0.10.1`, `argon2 ^0.5.3`, `hkdf ^0.12.4`, `hmac ^0.12.1`, `sha1 ^0.10.6`, `sha2 ^0.10.9`, `getrandom ^0.2.15`, `zeroize ^1.8.1`, `subtle ^2.6.1`.
  - Target current F-Droid-pure Flutter packages for Slice 2/3:
    - `flutter_rust_bridge ^2.13.0`, `flutter_zxing ^4.0.0`, `flutter_riverpod ^3.5.0`, `go_router ^18.1.5`.
  - **Riverpod 3 Auth Safety**: Explicitly disable Riverpod 3's automatic provider retry (`retry: (_, __) => null`) on all auth, unlock, and password-verification providers so failed password attempts never auto-retry or silently trigger backoff lockouts.

### ADR-004: Technically Accurate FFI Zero-Secret Boundary
- **Status**: Locked
- **Decision**:
  - **Rust -> Dart (Outbound)**: Strictly zero-secret. Long-lived Base32 seeds, master passwords, KEKs, DEKs, `bio_slot_secret`, and biometric slot header metadata (`key_alias`, `iv`, `wrapped_bio_secret`) **never** cross from Rust into Dart memory. Dart receives only display metadata (`AccountSummaryDto`), live OTP outputs (`LiveOtpDto`), vault status, and typed errors.
  - **Dart -> Rust (Inbound)**: Transient user inputs from onboarding, unlock, manual entry, or `flutter_zxing` QR scanning pass strictly one-way into Rust, are cleared immediately from Dart `TextEditingController`s on submit, and move immediately into `Zeroizing<T>` buffers inside `sahayak-core`.

### ADR-005: Biometric Slot Isolation, Key Invalidation & Android API 26+ Compatibility
- **Status**: Locked
- **Decision**:
  - Set `minSdk = 26` (Android 8.0+).
  - Enforce `setInvalidatedByBiometricEnrollment(true)` on Android Keystore biometric keys. Enrolling or removing a device biometric permanently invalidates the key (`KeyPermanentlyInvalidatedException`), clearing the stale slot and requiring master password re-unlock.
  - Gate `setUserAuthenticationParameters(0, AUTH_BIOMETRIC_STRONG)` behind `Build.VERSION.SDK_INT >= Build.VERSION_CODES.R` (API 30+), falling back to `setUserAuthenticationValidityDurationSeconds(-1)` on API 26–29.
  - Wrap **both** StrongBox key generation (`KeyGenerator.generateKey()`) **and** `Cipher.init()` in automatic TEE fallback handling (`StrongBoxUnavailableException` / `ProviderException`).
  - Keep all biometric slot header metadata out of Dart via direct Kotlin <-> Rust JNI (`nativeReadBiometricSlotHeader` and `nativeEnrollBiometricSlot` accepting `(vaultPath, keyAlias, securityLevel, ivBytes, wrappedBioSecretBytes, plaintextBioSecretBytes)`).

### ADR-006: Platform-Agnostic `BackoffIntegrityProvider` & Unified Unlock Enforcement
- **Status**: Locked
- **Decision**:
  - Define `BackoffIntegrityProvider` trait in `rust/core/src/vault/backoff.rs` so Android uses Keystore `HmacSHA256` + monotonic `elapsedRealtime()` + `BOOT_COUNT`, while Windows/Linux can plug in native integrity providers in v1.5/v2.0 and tests inject deterministic mocks.
  - Enforce 5-attempt exponential backoff (`5 -> 30s`, `6 -> 2m`, `7+ -> 15m`) directly inside `unlock_vault_with_password` (as well as password-verified `change_master_password` and `export_encrypted_backup_bytes`).
  - Persist `backoff_state.json` atomically (`write .tmp` -> `sync_all()` -> `rename()`).
  - **Active-Session Lockout Hardening**: If `change_master_password` or `export_encrypted_backup_bytes` hits the 5-attempt lockout threshold while the vault is unlocked, immediately lock and zeroize the in-memory `UnlockedVault` session.
  - **Restore Sentinel Initialization**: When `execute_backup_restore` runs a first-launch or `Replace` restore, register the restored `vault_id` sentinel via `BackoffIntegrityProvider` and atomically initialize a clean `backoff_state.json`.

### ADR-007: Mandatory Full Payload Re-Sealing on Header Mutations & Export/Restore Guards
- **Status**: Locked
- **Decision**:
  - Because `AAD_payload = magic || format_version || header_len || raw_header_bytes`, any operation modifying `header_bytes` (`change_master_password`, `enroll_biometric_slot`, `disable_biometric_slot`, `export_encrypted_backup_bytes`) **must** generate a fresh 24-byte CSPRNG `payload_nonce` (plus a fresh 16-byte Argon2id salt and 24-byte `wrap_nonce` on password change) and re-encrypt the inner vault payload under the updated `AAD_payload`.
  - `export_encrypted_backup_bytes` requires master password confirmation before stripping device-local biometric slots and sealing the portable backup.
  - `execute_backup_restore` supports both **Merge** (UUID + timestamp-aware with explicit conflict resolution) and **Replace** (requires explicit confirmation) on unlocked vaults, initial restore on non-existent vaults, and **hard-rejects** silent `Replace` or `Merge` when an existing local vault is locked (`VaultError::VaultLocked`).

### ADR-008: Locked Cryptographic & Runtime Open Decisions (v1.0)
- **Status**: Locked
- **Decision**:
  1. **Clock Skew**: Strictly rely on OS wall clock for v1.0 (zero `INTERNET` permission, no NTP sync).
  2. **Argon2id Budget**: Locked at `m=65536 KiB (64 MiB), t=3, p=1`, unique 16-byte CSPRNG salt for all v1 vaults.
  3. **SAF Export Filename**: Default to timestamped `sahayak-backup-YYYYMMDD-HHMM.sahayak` to prevent accidental overwrites while permitting explicit SAF overwrite selection.

### ADR-009: Slice 2 Integration Prep Notes (`sahayak-bridge` & Android Kotlin)
- **Status**: Planned for Slice 2
- **Notes**:
  - **JNI `JavaVM` & `BackoffMacManager` Caching**: At Android startup (`JNI_OnLoad` / native init hook), `sahayak-bridge` will cache a process-wide `JavaVM` handle and a JNI `GlobalRef` to `BackoffMacManager`. This allows Rust `flutter_rust_bridge` worker threads to attach (`vm.attach_current_thread()`) and invoke Android's `BackoffIntegrityProvider` cleanly without requiring an Activity context on every FFI call.
  - **Biometric Slot Removal Coordination (`deleteBiometricKey`)**: When the user disables biometric unlock in Settings, Kotlin's `deleteBiometricKey` removes the Android Keystore key alias first, and Dart then invokes FRB `disable_biometric_slot(vaultPath)` so Rust removes the biometric slot from the header and performs a full payload re-seal with a fresh 24-byte `payload_nonce`.
