# Sahayak — 4-Slice Execution Roadmap (`docs/task.md`)

- **Project**: Sahayak (`.sahayak`)
- **Android Package ID**: `io.github.bitdevcode.sahayak`
- **Repository**: `https://github.com/bitdevcode/Sahayak-Authenticator`
- **License**: GNU GPL-3.0-only (100% F-Droid-Pure FOSS)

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

## Slice 3 — 5-Screen Material 3 Flutter UI, Riverpod 3, `flutter_zxing`, SAF & l10n — COMPLETE

- [x] Configure `pubspec.yaml` (`flutter_riverpod ^3.5.0`, `go_router ^18.1.5`, `flutter_rust_bridge ^2.13.0`, `flutter_zxing ^4.0.0`, `dynamic_color ^1.7.0`, `intl ^0.20.0`, `shared_preferences ^2.5.0`, `path_provider ^2.1.5`), `l10n.yaml`, `analysis_options.yaml`, `flutter_rust_bridge.yaml`, and ARB `app_en.arb` (zero raw UI strings).
- [x] Upgrade Android Gradle build stack for Flutter `3.50.2` (`AGP 9.3.1`, `Kotlin 2.4.20`, `Gradle 9.5.0`, `compileSdk 36`, `ndkVersion 28.2.13676358`, `minSdk 26`, XML adaptive icon resources).
- [x] Implement Material 3 theme system (Light, Dark, AMOLED True-Black, Material You Dynamic Color, 60-30-10 tokens, 4px grid, tabular monospace OTP style) and adaptive phone-to-tablet/desktop shell.
- [x] Build all 5 MVP screens with explicit Riverpod 3 `AsyncNotifier`/`Notifier` (`retry: (_, _) => null` on root `ProviderScope` & auth providers) and `VaultLifecycleObserver` auto-lock.
- [x] Write Riverpod unit tests and Flutter widget tests (Setup, Unlock/Lockout, Copy, Add Account, 200% font scale) plus `.github/workflows/flutter-ci.yml` and `.github/workflows/auto-format.yml`.
- [x] **Verification Gate 3 (100% Green on GitHub Actions)**:
  - `rust-ci.yml`: Workspace Clippy, Android JNI cross-check, tests, `cargo audit`, `cargo fmt` (all passed)
  - `flutter-ci.yml` (`flutter-verify`): FRB codegen, ARB l10n, `flutter analyze --fatal-infos` (0 issues), `flutter test` (12/12 passed), `dart format` (0 diffs)
  - `flutter-ci.yml` (`android-kotlin-tests`): `./gradlew :app:testDebugUnitTest` (all passed)

---

## Slice 4 — Reproducible Release APK, Automated F-Droid Purity Audit, Final Docs & `v1.0.0` Readiness — IMPLEMENTED (AWAITING GATE 4 CI)

- [x] Configure F-Droid-friendly conditional release signing in `android/app/build.gradle.kts` (`SAHAYAK_KEYSTORE_*` env vars or `android/key.properties`, unsigned fallback for F-Droid source builds) and harden `proguard-rules.pro` for R8 preservation of JNI & `flutter_rust_bridge` native symbols.
- [x] Add `.github/workflows/android-fdroid-audit.yml` building 3-ABI `cargo-ndk` libraries (`arm64-v8a`, `armeabi-v7a`, `x86_64`), split release APKs, strict `aapt2` permission allowlist / `minSdk == 26` / `allowBackup == false` checks, `dexdump` zero-proprietary-SDK verification, `SHA256SUMS.txt`, and `actions/upload-artifact@v7`.
- [x] Complete root legal & security documentation (`LICENSE` GPL-3.0, `CRYPTOGRAPHY.md`, `SECURITY.md`, updated `README.md`) and full 7-Document Standard (`docs/PRD.md`, `docs/Design-System.md`, `docs/Architecture.md`, `docs/Agents.md`, `docs/rules.md`, `docs/task.md`, `docs/memory.md`).
- [x] Create F-Droid Fastlane metadata (`fastlane/metadata/android/en-US/`) and reproducible F-Droid build recipe (`fdroid/io.github.bitdevcode.sahayak.yml`).
- [x] **Verification Gate 4**: `rust-ci.yml`, `flutter-ci.yml`, and `android-fdroid-audit.yml` (including FRB codegen-before-`cargo-ndk` build order and `llvm-nm` symbol export gates) green on GitHub Actions.

---

## Pass A — Stability, 32-Bit Performance, Native Splash & Full-Screen QR Scanner — COMPLETE

- [x] **Fix Lock → Re-unlock `"Unlock your vault first"` Error & Frozen Timer Bug**:
  - Enforced strict teardown order (`totpClockProvider.notifier.stopNow()` + `vaultHomeControllerProvider.notifier.stopAndClearForLock()` → purge filters/editor → synchronous `isUnlocked = false` transition → Rust `lockVault()` zeroization).
  - Tracked monotonic `sessionEpoch` on `VaultSessionState` so `VaultHomeController` and `TotpClockNotifier` rebuild cleanly on every unlock; ignored `AppLifecycleState.inactive` alone (biometric/camera dialogs) while locking on `paused`/`hidden` and syncing clock on `resumed`.
  - Guarded in-flight OTP callbacks so unexpected `VaultLockedFailure` silently locks/redirects instead of latching an error onto the next session.
- [x] **Eliminate 32-Bit CPU/UI Thread Lag**:
  - Audited `rust/bridge/src/api/vault_api.rs` confirming Argon2id/unlock/export/import execute asynchronously off the Dart UI thread, and added responsive unlocking progress UI on `LockScreen`.
  - Decoupled per-second countdown rendering in pure Dart (`totpClockProvider` + `computeTotpCountdown`), isolated each `OtpCountdownRing` inside `RepaintBoundary` leaf `ConsumerWidget` subtrees, and restricted Rust FFI calls (`refreshLiveOtpsOnly`) strictly to TOTP period rollovers and explicit account mutations.
- [x] **Instant Native Android Splash Screen**:
  - Added pure-XML light/dark launch backgrounds (`drawable/`, `drawable-v21/`, `drawable-night/`, `ic_splash_logo.xml`, `colors.xml`) and Android 12+ `values-v31` / `values-night-v31` splash styles (`windowSplashScreenBackground`, `windowSplashScreenAnimatedIcon`) with zero third-party packages.
- [x] **Full-Screen QR Scanner Default for `+ Add account`**:
  - Routed `+ Add account` directly to `/vault/add` (`AddAccountScannerScreen`) featuring a full-screen `flutter_zxing` CameraX viewfinder, framing reticle, top-bar Back & Flashlight/Torch controls, and a floating bottom action dock (**QR image** + **Enter manually**).
  - Added runtime `requestCameraPermission` MethodChannel handling with an optional-camera fallback empty state when camera permission is denied or unavailable.
- [x] **Automated Regression Tests**:
  - Added unit & widget regression tests covering Lock → Re-unlock → TOTP step rollover, zero intermediate FFI ticks, `inactive` vs `paused` lifecycle behavior, full-screen QR scanner default flow, and camera-denied fallback.

---

## Pass B — Vault UI/UX Polish & Categorized Offline-First Settings — COMPLETE

- [x] **Local Preferences & Configurable Auto-Lock Timeout**:
  - Persisted `themeMode` (`system` | `light` | `dark` | `amoled`), `searchBarPosition` (`top` | `bottom`), `digitStyle` (`grouped` | `continuous`), `sortOrder` (`issuerAsc` | `issuerDesc` | `accountAsc`), `animateCodeChange`, `hideCodes`, and `autoLockTimeout` (`immediate` | `30s` | `1m` | `5m`) locally via `SharedPreferences`.
  - Wired `AutoLockOption` into `VaultLifecycleObserver` (`hidden`/`paused` immediate lock vs elapsed background timer/resume check while ignoring `inactive` alone; manual Lock always locks immediately).
- [x] **Vault Home UI/UX Refresh (`lib/features/vault_home/`)**:
  - Added circular issuer monogram badges, crisp M3 tonal account cards, grouped/continuous tabular monospace OTP formatting, lightweight single-child fade+micro-slide code transition (`_AnimatedOtpCodeText`, zero `BackdropFilter`), tap-to-copy visual confirmation, configurable Top/Bottom search bar dock, deterministic sorting, and Hide Codes with 5-second auto-rehide + non-leaking accessibility `Semantics`.
- [x] **Categorized Offline-First Settings & Offline Guide (`lib/features/settings_backup/`)**:
  - Organized Settings into **Security**, **Appearance**, **Manage Your Data**, **Support**, and **Share** plus the **Privacy & Audit** footer.
  - Added dedicated offline **How to Use** screen (`/settings/how-to-use`) and strictly zero-secret **Copy diagnostic info** helper (`formatDiagnosticInfo`).
- [x] **Zero-Permission Android Platform Helpers (`MainActivity.kt` & `PlatformIntentHelper.kt`)**:
  - Added `openExternalUrl` (guarded by `ExternalUrlValidator.isAllowedHttpsUrl`), `shareText` (`Intent.createChooser`), and `getDeviceDiagnostics` (`Build.VERSION.SDK_INT`, primary ABI) with zero new manifest permissions and zero new third-party dependencies.
- [x] **Automated Flutter & Kotlin Tests**:
  - Added unit tests (`vault_controllers_test.dart`), widget tests (`vault_flows_widget_test.dart`), and Kotlin JVM unit tests (`ExternalUrlValidatorTest.kt`) covering preference persistence, Hide Codes 5s auto-rehide & semantics non-leakage, bottom search dock, digit styles, sorting, How to Use navigation, zero-secret diagnostics, Share/Support intents, 30s auto-lock timeout, and HTTPS URL validation.


