# Sahayak — Architectural Decision Records (`docs/memory.md`)

This document is the canonical decision log for **Sahayak** (`.sahayak`), capturing every locked architectural, cryptographic, platform, and dependency decision so all build slices remain consistent and auditable.

---

## Milestone Status

- **Phase 1 Blueprint**: Complete & Approved.
- **Slice 1 (`rust/core/` — `sahayak-core`)**: **Complete** — Verification Gate 1 is 100% green on GitHub Actions (`cargo fmt`, `cargo clippy --all-targets -- -D warnings`, `cargo test`, `cargo audit`).
- **Slice 2 (`rust/bridge/` + Android Kotlin Security Bridge)**: **Complete** — Verification Gate 2 is 100% green on GitHub Actions (workspace Rust checks + `aarch64-linux-android` NDK JNI cross-check).
- **Slice 3 (5-Screen Material 3 Flutter UI, Riverpod 3, `flutter_zxing`, SAF & l10n)**: **Complete** — Verification Gate 3 is 100% green across `rust-ci.yml`, `flutter-ci.yml` (`flutter-verify` + `:app:testDebugUnitTest`).
- **Slice 4 (Reproducible Release APK, F-Droid Purity Audit, Final Docs & `v1.0.0` Readiness)**: **Complete** — Verification Gate 4 green on GitHub Actions including FRB codegen-before-`cargo-ndk` build order and `llvm-nm` exported symbol verification.
- **Pass A (Stability, 32-Bit Performance, Native Splash & Full-Screen QR Scanner)**: **Complete** — Lock/re-unlock lifecycle hardened, pure-Dart isolated countdown rings implemented, pure-XML API 26–36 native splash screen added, and `+ Add account` upgraded to a full-screen QR scanner with camera-denied fallback.
- **Pass B (Vault UI/UX Polish & Categorized Offline-First Settings)**: **Complete** — Persisted all offline UI & auto-lock preferences, upgraded Vault Home cards with monograms/digit styles/sorting/bottom search/5s Hide Codes auto-rehide, reorganized Settings into 5 categories with an offline How to Use guide and zero-secret diagnostics, and added zero-permission HTTPS/share/diagnostics Android helpers.

---

## Locked Architectural Decisions

### ADR-001: Project Identity, Vault Extension & F-Droid Purity
- **Status**: Locked
- **Decision**:
  - Project Name: **Sahayak**
  - Vault File Extension: **`.sahayak`**
  - License: **GNU GPL-3.0**
  - GitHub Username: **`bitdevcode`**
  - Permanent Android Package ID: **`io.github.bitdevcode.sahayak`**
  - Repository URL: **`https://github.com/bitdevcode/Sahayak-Authenticator`**
- **Invariants**: 100% OSI-approved FOSS only. Zero Google Play Services, zero Firebase, zero Google ML Kit, zero Syncfusion/proprietary libraries, zero `INTERNET` permission, zero `READ_EXTERNAL_STORAGE` permission, `android:allowBackup="false"`, and `FLAG_SECURE` enforced on the app window.

### ADR-002: Two-Crate Rust Workspace Architecture (`sahayak-core` + `sahayak-bridge`)
- **Status**: Locked & Implemented
- **Decision**: Split `rust/` into a two-crate Cargo workspace (MSRV `Rust >= 1.85`, Edition `2024`):
  1. `rust/core/` (`sahayak-core`, pure `rlib`): Contains 100% pure cryptographic primitives, RFC 4226/6238 OTP generation, `otpauth://` URI parsing, `SHYK` v1 envelope framing & re-sealing, inner vault state, Merge/Replace engine, and the `BackoffIntegrityProvider` trait. Enforces `#![forbid(unsafe_code)]` with **zero** `flutter_rust_bridge` and **zero** `jni` dependencies.
  2. `rust/bridge/` (`sahayak-bridge`, `cdylib` / `staticlib` / `rlib`): Thin FFI + Android JNI adapter depending on `sahayak-core`, `flutter_rust_bridge ^2.13.0`, and `#[cfg(target_os = "android")] jni ^0.21.1`. Workspace sets `unsafe_code = "deny"`, with `unsafe` allowed strictly inside `rust/bridge/src/jni_bio_bridge.rs` accompanied by explicit `// SAFETY:` comments.

### ADR-003: Coherent RustCrypto Dependency Generation & Modern Flutter Versions
- **Status**: Locked
- **Decision**:
  - Pin one coherent stable RustCrypto generation in `rust/core/Cargo.toml` under Rust >= 1.85:
    - `chacha20poly1305 ^0.10.1`, `argon2 ^0.5.3`, `hkdf ^0.12.4`, `hmac ^0.12.1`, `sha1 ^0.10.6`, `sha2 ^0.10.9`, `getrandom ^0.2.15`, `zeroize ^1.8.1`, `subtle ^2.6.1`.
  - Target current F-Droid-pure Flutter packages for Slice 2/3:
    - `flutter_rust_bridge ^2.13.0`, `flutter_zxing ^4.0.0`, `flutter_riverpod ^3.5.0`, `go_router ^18.1.5`.
  - **Riverpod 3 Auth Safety**: Explicitly disable Riverpod 3's automatic provider retry (`retry: (_, __) => null`) on all auth, unlock, and password-verification providers so failed password attempts never auto-retry or silently trigger backoff lockouts.

### ADR-004: Technically Accurate FFI Zero-Secret Boundary
- **Status**: Locked & Implemented
- **Decision**:
  - **Rust -> Dart (Outbound)**: Strictly zero-secret. Long-lived Base32 seeds, master passwords, KEKs, DEKs, `bio_slot_secret`, and biometric slot header metadata (`key_alias`, `iv`, `wrapped_bio_secret`) **never** cross from Rust into Dart memory. Dart receives only display metadata (`AccountSummaryDto`), live OTP outputs (`LiveOtpDto`), vault status (`VaultStatusDto`), `ParsedOtpUriPreviewDto`, `RestorePreviewDto`, and typed `VaultError`s.
  - **Dart -> Rust (Inbound)**: Transient user inputs from onboarding, unlock, manual entry, or `flutter_zxing` QR scanning pass strictly one-way into Rust, are cleared immediately from Dart `TextEditingController`s on submit, and move immediately into `Zeroizing<T>` buffers inside `sahayak-core`.

### ADR-005: Biometric Slot Isolation, Key Invalidation & Android API 26+ Compatibility
- **Status**: Locked & Implemented (Slice 2)
- **Decision**:
  - Set `minSdk = 26` (Android 8.0+).
  - Enforce `setInvalidatedByBiometricEnrollment(true)` on Android Keystore biometric keys. Enrolling or removing a device biometric permanently invalidates the key (`KeyPermanentlyInvalidatedException`), clearing the stale alias/slot and requiring master password re-unlock.
  - Gate `setUserAuthenticationParameters(0, AUTH_BIOMETRIC_STRONG)` behind `Build.VERSION.SDK_INT >= Build.VERSION_CODES.R` (API 30+), falling back to `setUserAuthenticationValidityDurationSeconds(-1)` on API 26–29.
  - Wrap **both** StrongBox key generation (`KeyGenerator.generateKey()`) **and** `Cipher.init()` in automatic TEE fallback handling (`StrongBoxUnavailableException` / `ProviderException`).
  - Keep all biometric slot header metadata out of Dart via direct Kotlin <-> Rust JNI (`nativeReadBiometricSlotHeader`, `nativeEnrollBiometricSlot`, and `nativeUnlockWithBiometricSecret` on `io.github.bitdevcode.sahayak.RustBioJni`).

### ADR-006: Platform-Agnostic `BackoffIntegrityProvider` & Unified Unlock Enforcement
- **Status**: Locked & Implemented
- **Decision**:
  - Define `BackoffIntegrityProvider` trait in `rust/core/src/vault/backoff.rs` so Android uses Keystore `HmacSHA256` + monotonic `elapsedRealtime()` + `BOOT_COUNT`, while Windows/Linux can plug in native integrity providers in v1.5/v2.0 and tests inject deterministic mocks.
  - Enforce 5-attempt exponential backoff (`5 -> 30s`, `6 -> 2m`, `7+ -> 15m`) directly inside `unlock_vault_with_password`, `unlock_vault_with_biometric_secret`, `change_master_password`, and `export_encrypted_backup_bytes`.
  - Persist `backoff_state.json` atomically (`write .tmp` -> `sync_all()` -> `rename()`).
  - **Active-Session Lockout Hardening**: If `change_master_password` or `export_encrypted_backup_bytes` hits the 5-attempt lockout threshold while the vault is unlocked, immediately lock and zeroize the in-memory `UnlockedVault` session.
  - **Restore Sentinel Initialization**: When `execute_backup_restore` runs a first-launch or `Replace` restore, register the restored `vault_id` sentinel via `BackoffIntegrityProvider` and atomically initialize a clean `backoff_state.json`.

### ADR-007: Mandatory Full Payload Re-Sealing on Header Mutations & Export/Restore Guards
- **Status**: Locked & Implemented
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

### ADR-009: Slice 2 JNI Runtime Caching & Biometric Disable Coordination
- **Status**: Verified Green (Verification Gate 2 Passed on GitHub Actions)
- **Decision**:
  - **JNI `JavaVM` & `BackoffMacManager` Caching**: At Android startup (`MainActivity.onCreate`), Kotlin calls `RustBioJni.nativeInitAndroidRuntime(backoffMacManager)`, which caches `JavaVM` and a JNI `GlobalRef` to `BackoffMacManager` inside `sahayak-bridge`. Rust FRB worker threads attach via `vm.attach_current_thread()` to execute Android Keystore `HmacSHA256` and monotonic clock checks cleanly.
  - **Biometric Slot Removal Coordination (`deleteBiometricKey`)**: When disabling biometrics in Settings or cleaning up stale keys on vault replace, Kotlin deletes the Android Keystore alias via `KeystoreBiometricManager.deleteBiometricKey(vaultPath)` first, and Dart then invokes FRB `disable_biometric_slot(vaultPath)` to remove the header slot and re-seal the vault payload under a fresh 24-byte `payload_nonce`.
  - **Verification Gate 2**: Passed 100% on GitHub Actions across `cargo clippy --workspace`, `aarch64-linux-android` JNI cross-check, `cargo test --workspace`, `cargo audit`, and `cargo fmt --all -- --check`.

### ADR-010: Slice 3 Zero-`build_runner` Flutter Architecture & Structured FRB Error DTO
- **Status**: Verified Green (Verification Gate 3 Passed on GitHub Actions)
- **Decision**:
  - **Zero `build_runner` / `freezed` Drift**: Use explicit Riverpod 3 `Notifier` / `AsyncNotifier` + `NotifierProvider` / `AsyncNotifierProvider` (`flutter_riverpod ^3.5.0`) with `retry: (retryCount, error) => null` at both the root `ProviderScope` and auth providers, and guard all post-`await` `ref` interactions with `if (!ref.mounted) return;`.
  - **Structured FFI Error Mapping (`BridgeErrorDto`)**: `sahayak-bridge` translates `sahayak_core::VaultError` into a plain `BridgeErrorDto` struct + fieldless `BridgeErrorKind` enum so `flutter_rust_bridge_codegen` generates 100% pure Dart classes with zero `freezed` or `build_runner` dependencies, mapped exhaustively into Dart's sealed `AppFailure` hierarchy.
  - **CameraX Manifest Hardening**: Explicitly strip `RECORD_AUDIO` and `WRITE_EXTERNAL_STORAGE` (in addition to `INTERNET`, `ACCESS_NETWORK_STATE`, `READ_EXTERNAL_STORAGE`, and `READ_MEDIA_IMAGES`) via `tools:node="remove"` in `android/app/src/main/AndroidManifest.xml` so `flutter_zxing` CameraX transitive permissions never leak into the merged APK manifest.
  - **Verification Gate 3**: Passed 100% on GitHub Actions across `rust-ci.yml`, `flutter-ci.yml` (`flutter-verify` with 0 analyzer infos, 12/12 tests, clean `dart format`), and `:app:testDebugUnitTest`.

### ADR-011: Slice 4 Conditional Release Signing & Automated F-Droid Binary Purity Gate
- **Status**: Locked & Implemented (Slice 4)
- **Decision**:
  - **Conditional Release Signing**: `android/app/build.gradle.kts` reads signing credentials exclusively from environment variables (`SAHAYAK_KEYSTORE_PATH`, `SAHAYAK_KEYSTORE_PASSWORD`, `SAHAYAK_KEY_ALIAS`, `SAHAYAK_KEY_PASSWORD`) or untracked `android/key.properties`. When absent, `release` remains unsigned so F-Droid build servers compile cleanly from source with zero proprietary signing stubs.
  - **Split-Per-ABI Guard**: `defaultConfig.ndk.abiFilters` is skipped when `-Psplit-per-abi` is passed by Flutter so AGP `splits.abi` builds all three ABIs (`arm64-v8a`, `armeabi-v7a`, `x86_64`) cleanly without configuration conflict.
  - **Automated Binary Purity Gate (`.github/workflows/android-fdroid-audit.yml`)**: Every release APK build verifies `aapt2` permission allowlist/denylist, `minSdkVersion == 26`, `android:allowBackup == false`, `libsahayak_bridge.so` presence per ABI, and `dexdump` zero-proprietary-SDK class descriptors (`gms`, `firebase`, `mlkit`, `facebook`, `sentry`, `mixpanel`), emitting `SHA256SUMS.txt`.

### ADR-012: Pass A — Strict Lock/Re-unlock Lifecycle, Pure-Dart Isolated TOTP Ticker, Native XML Splash & Full-Screen QR Scanner
- **Status**: Locked & Implemented (Pass A)
- **Decision**:
  - **Monotonic `sessionEpoch` & Lock Teardown Ordering**: `VaultSessionState` tracks an incrementing `sessionEpoch` on every unlock. Locking (`lockAndPurgeUnlockedProviders` / `lockAndPurgeWithRef`) synchronously cancels `totpClockProvider`, halts `VaultHomeController` in-flight callbacks, purges search/tag/reveal/editor state, flips `isUnlocked = false` synchronously (routing immediately to `/lock`), and only then zeroizes Rust session memory. `VaultLifecycleObserver` locks on `paused`/`hidden`, explicitly ignores `inactive` alone (biometric/camera dialogs), and resyncs the clock on `resumed`.
  - **Zero-Lag Pure-Dart Countdown & Rollover-Only FFI**: `totpClockProvider` emits 1-second wall-clock ticks purely in Dart while unlocked. Each `OtpCountdownRing` is wrapped in a `RepaintBoundary` inside an isolated leaf `ConsumerWidget` (`_LiveTotpCountdownBadge`), and `_OtpCodeDisplay` watches only `.select(...isExpiringSoon)`. Rust FFI (`refreshLiveOtpsOnly`) is invoked strictly when a TOTP period boundary rolls over (or on account mutation/HOTP increment), eliminating 32-bit `armeabi-v7a` jank.
  - **Zero-Dependency Native Android Splash**: Pure XML drawables (`ic_splash_logo.xml`, `launch_background.xml` light/dark/v21) and API 31+ `windowSplashScreen*` styles eliminate cold-launch black screens without adding third-party packages.
  - **Full-Screen QR Scanner Default (`/vault/add`)**: Tapping `+ Add account` navigates directly to `AddAccountScannerScreen` (outside `ShellRoute`), requesting runtime `CAMERA` permission on-demand via `MainActivity` (`ActivityResultContracts.RequestPermission`), providing Back + `TorchButton` + **QR image** (Android Photo Picker) + **Enter manually** (`AccountEditorSheet`), and rendering an accessible optional-camera fallback when permission is denied or hardware is unavailable.

### ADR-013: Pass B — Offline-First Preference Persistence, Non-Leaking Masked Semantics & Zero-Permission Android Intents
- **Status**: Locked & Implemented (Pass B)
- **Decision**:
  - **Local Preference & Auto-Lock Architecture**: Persist non-secret UI and lock settings (`themeMode`, `searchBarPosition`, `digitStyle`, `sortOrder`, `animateCodeChange`, `hideCodes`, `autoLockOption` including `30s`) in `SharedPreferences` with legacy migration for pre-Pass-B integer auto-lock keys. `VaultLifecycleObserver` enforces immediate background locking when `AutoLockOption.immediate` is selected and tracks background wall-clock timestamps + timers for `30s`/`1m`/`5m` timeouts while continuing to ignore `AppLifecycleState.inactive` alone.
  - **Privacy-Safe Vault Card Semantics & Lightweight Transitions**: When `Hide Codes` is active, raw OTP digits never enter the Flutter widget or `Semantics` tree (`formatMaskedOtpCode` + `excludeSemantics: true` with explicit hidden label). Tapped reveals auto-hide after 5 seconds via `RevealedAccountIdsNotifier` timers (cancelled immediately on hide, lock, or dispose). Code transitions use a single-child GPU-friendly `FadeTransition` + `SlideTransition` (`_AnimatedOtpCodeText`, zero `BackdropFilter`), keeping each countdown ring inside its own `RepaintBoundary`.
  - **Zero-Permission Android Platform Helpers & Zero-Secret Diagnostics**: `MainActivity` exposes `openExternalUrl` (validated strictly via pure-JVM `ExternalUrlValidator.isAllowedHttpsUrl`), `shareText` (`Intent.createChooser`), and `getDeviceDiagnostics` (`Build.VERSION.SDK_INT` and `Build.SUPPORTED_ABIS.firstOrNull()`) without adding any Android manifest permissions or third-party dependencies. `formatDiagnosticInfo` is typed strictly over `DeviceDiagnostics`, `AppPreferences`, and `biometricEnabled` so vault data, accounts, and secrets can never be included in diagnostic reports.



