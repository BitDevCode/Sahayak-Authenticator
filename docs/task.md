# Sahayak — 4-Slice Execution Roadmap (`docs/task.md`)

- **Project**: Sahayak (`.sahayak`)
- **Android Package ID**: `io.github.bitdevcode.sahayak`
- **Repository**: `https://github.com/bitdevcode/Sahayak-Authenticator`
- **License**: GNU GPL-3.0 (100% F-Droid-Pure FOSS)

---

## Slice 1 — Pure Rust Cryptographic & OTP Core (`rust/core/`) — COMPLETE

- [x] Initialize pure Rust workspace (`rust/Cargo.toml`) and `sahayak-core` crate (`rust/core/Cargo.toml`, MSRV `1.85`, Edition `2024`, `#![forbid(unsafe_code)]`, zero FRB/JNI deps).
- [x] Implement RFC 4648 Base32 decoder (`otp/base32.rs`), RFC 4226 HOTP (`otp/hotp.rs`), and RFC 6238 64-bit TOTP (`otp/totp.rs`) with SHA-1/SHA-256/SHA-512, 6–8 digits, custom periods, and Year 2038+ support.
- [x] Implement hardened `otpauth://` URI parser (`otpauth.rs`) with 2048B length cap, duplicate-param rejection, and Unicode control-char sanitization.
- [x] Implement Argon2id (`m=65536 KiB, t=3, p=1`) + HKDF-SHA256 (`crypto/kdf.rs`), XChaCha20-Poly1305 AEAD (`crypto/aead.rs`), and `SHYK` v1 binary envelope with verbatim `AAD_payload` binding & mandatory fresh-nonce full payload re-sealing (`crypto/envelope.rs`).
- [x] Implement `VaultService`, zeroized `UnlockedVault` session, platform-agnostic `BackoffIntegrityProvider` trait + 5-attempt exponential backoff (`30s`/`2m`/`15m`) with atomic persistence, active-session lockout zeroization, and Merge/Replace restore with sentinel registration (`vault/`).
- [x] Write all 6 automated test suites (`rfc4226_vectors`, `rfc6238_vectors`, `base32_and_uri_fuzz`, `vault_tamper_tests`, `header_reseal_tests`, `backoff_and_merge_tests`).
- [x] **Verification Gate 1 (100% Green on GitHub Actions)**:
  - `cargo clippy --all-targets -- -D warnings` (0 warnings)
  - `cargo test --all-targets -- --nocapture` (all tests passed)
  - `cargo audit` (0 vulnerabilities)
  - `cargo fmt --all -- --check` (0 diffs)

---

## Slice 2 — `flutter_rust_bridge` FFI & Android Kotlin Security Bridge — COMPLETE

- [x] Expand workspace to `members = ["core", "bridge"]` in `rust/Cargo.toml` while preserving `#![forbid(unsafe_code)]` on `sahayak-core`.
- [x] Create `rust/bridge/` (`sahayak-bridge`, `cdylib`/`staticlib`/`rlib`) with `flutter_rust_bridge ^2.13.0` and Android-only `jni ^0.21.1`.
- [x] Implement `rust/bridge/src/api/{types.rs, vault_api.rs}` enforcing strict outbound zero-secret DTOs and unified `BackoffIntegrityProvider` execution.
- [x] Implement `rust/bridge/src/jni_bio_bridge.rs` (`#[cfg(target_os = "android")]`) caching `JavaVM` + global `BackoffMacManager` ref and exporting `nativeInitAndroidRuntime`, `nativeReadBiometricSlotHeader`, `nativeEnrollBiometricSlot`, and `nativeUnlockWithBiometricSecret` for `io.github.bitdevcode.sahayak.RustBioJni`.
- [x] Write host integration tests in `rust/bridge/tests/` covering the full FFI lifecycle with a mock `BackoffIntegrityProvider`.
- [x] Implement Android Kotlin Security Bridge (`minSdk = 26`, F-Droid-pure, zero Play Services):
  - `MainActivity.kt`, `KeystoreBiometricManager.kt`, `BackoffMacManager.kt`, `SensitiveClipboardManager.kt`, `SafDocumentManager.kt`, `RustBioJni.kt`
  - Hardened `android/app/src/main/AndroidManifest.xml`, `backup_rules.xml`, `data_extraction_rules.xml`, and `android/app/build.gradle.kts` (`cargo-ndk` ABIs: `arm64-v8a`, `armeabi-v7a`, `x86_64`)
- [x] Write Kotlin JVM unit tests for StrongBox-to-TEE fallback, `KeyPermanentlyInvalidatedException` recovery, and 30-second clipboard hash-guard logic.
- [x] Update `.github/workflows/rust-ci.yml` to run `--workspace` checks plus `aarch64-linux-android` Clippy cross-check on `sahayak-bridge`.
- [x] **Verification Gate 2 (100% Green on GitHub Actions)**:
  - `cargo clippy --workspace --all-targets -- -D warnings` (0 warnings)
  - `cargo clippy --package sahayak-bridge --target aarch64-linux-android --lib -- -D warnings` (0 warnings)
  - `cargo test --workspace --all-targets -- --nocapture` (all tests passed)
  - `cargo audit` (0 vulnerabilities)
  - `cargo fmt --all -- --check` (0 diffs)

---

## Slice 3 — 5-Screen Material 3 Flutter UI, Riverpod, `flutter_zxing`, SAF & l10n — IN PROGRESS

- [x] Configure `pubspec.yaml` (`flutter_riverpod ^3.5.0`, `go_router ^18.1.5`, `flutter_rust_bridge ^2.13.0`, `flutter_zxing ^4.0.0`, `dynamic_color`, `intl`), `l10n.yaml`, `analysis_options.yaml`, `flutter_rust_bridge.yaml`, and ARB `app_en.arb` (zero raw UI strings).
- [x] Implement Material 3 theme system (Light, Dark, AMOLED True-Black, Material You Dynamic Color, 60-30-10 tokens, 4px grid, tabular monospace OTP style) and adaptive phone-to-tablet/desktop shell.
- [x] Build all 5 MVP screens with Riverpod 3 `AsyncNotifier`/`Notifier` (`retry: (_, _) => null` on root `ProviderScope` & auth providers) and lifecycle auto-lock observer.
- [x] Write Riverpod unit tests and Flutter widget tests (Setup, Unlock/Lockout, Copy, Add Account, 200% font scale) plus `.github/workflows/flutter-ci.yml`.
- [ ] **Verification Gate 3**: `flutter analyze --fatal-infos`, `flutter test`, and Android Kotlin JVM unit tests green on GitHub Actions.

---

## Slice 4 — F-Droid Purity Audit, Android Hardening, CI & `v1.0.0` Release — PENDING

- [ ] Finalize remaining 7-Document Standard files (`PRD.md`, `Design-System.md`, `Architecture.md`, `Agents.md`, `rules.md`) plus root `CRYPTOGRAPHY.md`, `SECURITY.md`, and `LICENSE`.
- [ ] Add `flutter-ci.yml` and `android-fdroid-audit.yml` (`aapt2 dump permissions` zero-`INTERNET` / zero-storage check + DEX zero-GMS check).
- [ ] Prepare F-Droid metadata (`fastlane/metadata/android/en-US/`) and tag `v1.0.0`.
- [ ] **Verification Gate 4**: All CI gates and F-Droid purity checks green.
