<div align="center">

# Sahayak Authenticator

**Offline-first, zero-knowledge 2FA authenticator for Android with a memory-safe Rust cryptographic core and strict F-Droid binary purity.**

<p>
  <a href="#why-sahayak">Security</a> ·
  <a href="#security--cryptographic-architecture">Architecture</a> ·
  <a href="#build-from-source--local-verification">Build from Source</a> ·
  <a href="#f-droid-binary-purity--automated-ci-verification">F-Droid Purity</a> ·
  <a href="#roadmap-contributing-security-policy--license">Contributing</a>
</p>

<p>
  <a href="https://github.com/BitDevCode/Sahayak-Authenticator/actions/workflows/rust-ci.yml">
    <img src="https://img.shields.io/github/actions/workflow/status/BitDevCode/Sahayak-Authenticator/rust-ci.yml?branch=main&label=Rust%20CI&logo=rust" alt="Rust CI" />
  </a>
  <a href="https://github.com/BitDevCode/Sahayak-Authenticator/actions/workflows/flutter-ci.yml">
    <img src="https://img.shields.io/github/actions/workflow/status/BitDevCode/Sahayak-Authenticator/flutter-ci.yml?branch=main&label=Flutter%20%26%20Kotlin%20CI&logo=flutter" alt="Flutter & Android Kotlin CI" />
  </a>
  <a href="https://github.com/BitDevCode/Sahayak-Authenticator/actions/workflows/android-fdroid-audit.yml">
    <img src="https://img.shields.io/github/actions/workflow/status/BitDevCode/Sahayak-Authenticator/android-fdroid-audit.yml?branch=main&label=Release%20APK%20%26%20F-Droid%20Audit&logo=android" alt="Android Release APK & F-Droid Purity Audit" />
  </a>
</p>

<p>
  <a href="LICENSE">
    <img src="https://img.shields.io/badge/License-GPL--3.0--only-blue.svg" alt="License: GPL-3.0-only" />
  </a>
  <img src="https://img.shields.io/badge/Platform-Android%208.0%2B%20%2F%20API%2026%2B-3DDC84?logo=android&logoColor=white" alt="Platform: Android 8.0+ / API 26+" />
  <img src="https://img.shields.io/badge/Network%20Posture-Zero%20INTERNET%20Permission-0F766E" alt="Network Posture: Zero INTERNET Permission" />
</p>

</div>

---

## Why Sahayak?

Sahayak (`io.github.bitdevcode.sahayak`) is engineered for users who want an auditable, zero-telemetry TOTP/HOTP authenticator where cryptographic isolation and binary purity are enforced automatically in CI rather than promised in marketing copy.

- **Mathematically Offline:** Declares zero `INTERNET` and zero `ACCESS_NETWORK_STATE` permissions (explicitly stripped via `tools:node="remove"` in `AndroidManifest.xml`). Every release APK is audited automatically with `aapt2` to reject any network or broad-storage permission.
- **Zero-Knowledge Rust Core:** All vault encryption, Argon2id key derivation, `otpauth://` parsing, and RFC 4226/6238 OTP generation execute in pure Rust (`rust/core`, `#![forbid(unsafe_code)]`). Long-lived Base32 seeds, master passwords, KEKs, DEKs, and biometric slot secrets never cross the outbound FFI boundary into Dart.
- **Hardware-Backed Biometrics:** Optional biometric unlock binds a dedicated DEK wrapping slot to Android Keystore `AES-256-GCM` keys (StrongBox HSM with automatic TEE fallback, `BIOMETRIC_STRONG`, invalidated upon new biometric enrollment) over a direct Kotlin ⇄ Rust JNI bridge (`RustBioJni`).
- **Fast, Frictionless UX:** Instant pure-XML native Android splash screen (API 26–36), full-screen CameraX QR scanner by default (with Torch control, zero-permission Android System Photo Picker QR import, and manual Base32 entry fallback), and jank-free pure-Dart countdown rings isolated inside `RepaintBoundary` subtrees so Rust FFI only runs on TOTP period rollovers.
- **Encrypted Portable Backups:** Export and restore/merge encrypted `.sahayak` vaults via Android Storage Access Framework (SAF) with mandatory master-password confirmation and biometric-slot stripping—compatible with user-managed sync tools such as Syncthing or Nextcloud without granting Sahayak network access.

---

## Security & Cryptographic Architecture

```mermaid
flowchart TB
    subgraph UI["Presentation Layer — Flutter / Material 3 (Dart)"]
        Screens["Vault Home · Full-Screen CameraX Scanner · Lock Screen · SAF Backup"]
        State["Riverpod 3 Controllers · Pure-Dart Isolated Countdown Ticker"]
    end

    subgraph Bridge["Audited FFI & Platform Boundary"]
        FRB["rust/bridge — flutter_rust_bridge (Zero-Secret Outbound DTOs)"]
        JNI["Android Kotlin Security Bridge — RustBioJni · KeystoreBiometricManager · BackoffMacManager"]
    end

    subgraph Core["Cryptographic Core — rust/core (#![forbid(unsafe_code)])"]
        Vault["VaultService · SHYK v1 XChaCha20-Poly1305 · Argon2id + HKDF-SHA256"]
        OTP["RFC 6238 TOTP & RFC 4226 HOTP · Zeroizing Session Memory"]
    end

    subgraph OS["Android Hardware & Local Storage (Strictly Offline)"]
        Keystore["Android Keystore (StrongBox / TEE) — AES-256-GCM & HmacSHA256"]
        Storage["Encrypted Local Vault (.sahayak) & Signed backoff_state.json"]
    end

    Screens <--> State
    State <-->|"Secret-Free Metadata & Live OTP Codes Only"| FRB
    Screens <-->|"FLAG_SECURE · BiometricPrompt · SAF · Photo Picker"| JNI
    FRB <--> Core
    JNI <-->|"Direct JNI (Biometric Secret & Backoff Integrity MAC)"| FRB
    JNI <--> Keystore
    Core <--> Storage
```

### Security Specification

| Control | Implementation |
| --- | --- |
| **Vault Encryption** | `XChaCha20-Poly1305` AEAD (`chacha20poly1305 ^0.10.1`) over a random 256-bit DEK, 192-bit CSPRNG nonces, and 128-bit Poly1305 tags. Unencrypted `SHYK` v1 headers are bound verbatim as `AAD_payload`; every header mutation generates a fresh 24-byte `payload_nonce` and re-seals the full vault payload. |
| **Key Derivation** | `Argon2id` v0x13 (`argon2 ^0.5.3`) locked to `m = 65536 KiB` (64 MiB), `t = 3` iterations, `p = 1` lane with a unique 16-byte CSPRNG salt per vault/password change, chained through `HKDF-SHA256` for domain-separated key wrapping. Anti-downgrade & DoS bounds (`64–256 MiB`, `t = 3–16`, `p = 1–4`) are enforced on open. |
| **OTP Engine** | Strict RFC 6238 (TOTP, 64-bit Unix timestamps past Year 2038) and RFC 4226 (HOTP) supporting `SHA-1`, `SHA-256`, and `SHA-512`, 6–8 digits, custom periods, and hardened `otpauth://` URI parsing (`2048 B` cap, duplicate-parameter rejection). |
| **Biometric Key Wrapping** | Android Keystore `AES-256-GCM` keys gated by `BIOMETRIC_STRONG` (Class 3), StrongBox with automatic TEE fallback, and `setInvalidatedByBiometricEnrollment(true)`. Biometric slot metadata (`key_alias`, `iv`, `wrapped_bio_secret`) never enters Dart; Kotlin and Rust exchange it exclusively via `RustBioJni` with `Arrays.fill(buf, 0)` cleanup. |
| **Brute-Force Hardening** | 5-attempt exponential backoff (`30s` → `2m` → `15m`) enforced on unlock, password change, and backup export. `backoff_state.json` is written atomically and authenticated with Android Keystore `HmacSHA256` plus hybrid `elapsedRealtime()` / `BOOT_COUNT` monotonic checks. |
| **Memory & Runtime Hygiene** | Sensitive Rust buffers use `Zeroizing<T>` (`zeroize ^1.8.1`) wiped deterministically on lock/drop and constant-time checks (`subtle ^2.6.1`). Android enforces `FLAG_SECURE`, `android:allowBackup="false"`, Android 13+ `EXTRA_IS_SENSITIVE` clipboard with 30-second SHA-256 hash-guarded auto-clear, and auto-lock on `AppLifecycleState.paused`/`hidden` (ignoring transient `inactive` dialogs). |
| **Release Signing Trust Model** | **Production release signing keys stay strictly offline**—never committed to Git or uploaded to cloud CI. When `SAHAYAK_KEYSTORE_*` environment variables and `android/key.properties` are absent, Gradle produces clean unsigned release APKs for reproducible source/F-Droid builds, with Google Play `dependenciesInfo` blocks disabled (`includeInApk = false`). |

> **Honest FFI Memory Note:** Outbound (`Rust -> Dart`) calls are strictly zero-secret. During transient user input flows (entering a master password, manual Base32 entry, or QR decoding via `flutter_zxing`), the input string exists briefly in Dart memory before passing one-way into Rust `Zeroizing<T>` buffers and being cleared from `TextEditingController`s immediately on submit. See [`CRYPTOGRAPHY.md`](CRYPTOGRAPHY.md) and [`SECURITY.md`](SECURITY.md) for the complete cryptographic specification and threat model.

---

## F-Droid Binary Purity & Automated CI Verification

Every push and pull request affecting `rust/`, `lib/`, `android/`, or `pubspec.*` runs [`.github/workflows/android-fdroid-audit.yml`](.github/workflows/android-fdroid-audit.yml), enforcing a strict automated release gate:

- **Reproducible 3-ABI Split Release APKs:** Compiles `libsahayak_bridge.so` for `arm64-v8a`, `armeabi-v7a`, and `x86_64` via `cargo-ndk` and builds R8-minified, resource-shrunk split APKs (`flutter build apk --release --split-per-abi`).
- **Strict `aapt2` Manifest Allowlist & Security Flags:** Fails the build if any permission outside `CAMERA`, `USE_BIOMETRIC`, `USE_FINGERPRINT`, and AndroidX's internal `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` appears, explicitly denies `INTERNET`, `ACCESS_NETWORK_STATE`, `RECORD_AUDIO`, and broad storage permissions, and asserts `minSdkVersion == 26` and `android:allowBackup == false`.
- **Automated `dexdump` Zero-Proprietary-SDK Scan:** Extracts every `classes*.dex` from every split APK and fails if any class descriptor matches proprietary SDKs or trackers (`Lcom/google/android/gms/`, `Lcom/google/firebase/`, `Lcom/google/mlkit/`, `Lcom/facebook/`, `Lio/sentry/`, `Lcom/mixpanel/`).
- **`llvm-nm` Native Symbol Export Gate:** Verifies via `llvm-nm -D --defined-only` (both post-`cargo-ndk` and extracted from the packaged APKs) that all three ABIs export `frb_get_rust_content_hash` and all four `Java_io_github_bitdevcode_sahayak_RustBioJni_*` JNI entrypoints.
- **Verifiable Artifacts:** Emits `SHA256SUMS.txt` and `fdroid-purity-audit-report.txt` alongside the split APKs.

F-Droid build recipe: [`fdroid/io.github.bitdevcode.sahayak.yml`](fdroid/io.github.bitdevcode.sahayak.yml) · Threat model & disclosure policy: [`SECURITY.md`](SECURITY.md).

<!--
## Screenshots

<table>
  <tr>
    <td align="center"><img src="fastlane/metadata/android/en-US/images/phoneScreenshots/1_vault.png" width="240" alt="Sahayak Vault Home" /><br /><sub><b>Vault Home</b></sub></td>
    <td align="center"><img src="fastlane/metadata/android/en-US/images/phoneScreenshots/2_scanner.png" width="240" alt="Full-Screen QR Scanner" /><br /><sub><b>Full-Screen QR Scanner</b></sub></td>
    <td align="center"><img src="fastlane/metadata/android/en-US/images/phoneScreenshots/3_settings.png" width="240" alt="Settings & Encrypted Backup" /><br /><sub><b>Settings &amp; Backup</b></sub></td>
  </tr>
</table>
-->

---

## Build from Source & Local Verification

### Toolchain Prerequisites

| Tool | Required / CI-Verified Version | Notes |
| --- | --- | --- |
| **Flutter SDK** | `stable` (`>= 3.41.0`; F-Droid recipe pins `3.50.2`) | Dart SDK `>= 3.9.0 < 4.0.0` |
| **Rust Toolchain** | `stable` (`MSRV >= 1.85`, Edition `2024`) | Targets: `aarch64-linux-android`, `armv7-linux-androideabi`, `x86_64-linux-android` |
| **`flutter_rust_bridge_codegen`** | `2.13.0` (exact pin) | `cargo install --locked flutter_rust_bridge_codegen --version 2.13.0` |
| **`cargo-ndk`** | Latest (`v4+`) | `cargo install --locked cargo-ndk` |
| **JDK** | **Java 21** (Temurin) | Required by AGP 9.3.1 at build time (bytecode targets JVM 17) |
| **Gradle** | `9.5.0` | Configured via wrapper in `android/` |
| **Android NDK & SDK** | NDK `28.2.13676358`, `compileSdk 36`, `minSdk 26` | Export `ANDROID_NDK_HOME`, `ANDROID_NDK_ROOT`, and `ANDROID_NDK` to the NDK directory |

### Reproducible Release APK Build Steps

Execute in this exact order so `flutter_rust_bridge_codegen` generates `rust/bridge/src/frb_generated.rs` before `cargo-ndk` compiles the shared libraries:

```bash
# 1. Fetch Dart/Flutter dependencies
flutter pub get

# 2. Generate Flutter-Rust Bridge Dart & Rust bindings
flutter_rust_bridge_codegen generate

# 3. Generate ARB localizations
flutter gen-l10n

# 4. Cross-compile libsahayak_bridge.so for all 3 Android ABIs
cd rust
cargo ndk \
  --platform 26 \
  -t arm64-v8a \
  -t armeabi-v7a \
  -t x86_64 \
  -o ../android/app/src/main/jniLibs \
  build --release --package sahayak-bridge --features frb-generated
cd ..

# 5. Build R8-minified split release APKs
flutter build apk --release --split-per-abi
```

Output APKs are written to `build/app/outputs/flutter-apk/app-<abi>-release.apk`.

### Running Test Suites & Static Analysis

```bash
# Rust workspace lints, RFC 4226/6238 & tamper tests, audit, and formatting
cd rust
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace --all-targets -- --nocapture
cargo audit
cargo fmt --all -- --check
cd ..

# Flutter static analysis (0 warnings/infos) and unit + widget tests
flutter analyze --fatal-infos
flutter test --reporter expanded

# Android Kotlin security bridge JVM unit tests
cd android
./gradlew :app:testDebugUnitTest
cd ..
```

### Offline Release Signing & APK Verification

To sign locally without modifying tracked files, supply your offline keystore via environment variables (`SAHAYAK_KEYSTORE_PATH`, `SAHAYAK_KEYSTORE_PASSWORD`, `SAHAYAK_KEY_ALIAS`, `SAHAYAK_KEY_PASSWORD`) or an untracked `android/key.properties` file before running `flutter build apk --release --split-per-abi`. Verify the resulting signature and certificate digest with Android build-tools `apksigner`:

```bash
apksigner verify --verbose --print-certs \
  build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
```

---

## Repository Layout

```text
.
├── rust/
│   ├── Cargo.toml                   # Workspace config (Rust 1.85+, Edition 2024, strict Clippy lints)
│   ├── core/                        # sahayak-core: pure Rust crypto, OTP, otpauth://, SHYK v1 & tests (#![forbid(unsafe_code)])
│   └── bridge/                      # sahayak-bridge: flutter_rust_bridge API & Android JNI adapter (frb-generated feature)
├── lib/
│   ├── main.dart                    # App entrypoint & Riverpod 3 root ProviderScope (retry disabled)
│   ├── app/                         # GoRouter routes, Material 3 themes, spacing tokens, adaptive shell
│   ├── core/                        # FFI models/client, lifecycle auto-lock observer, platform channels, errors
│   ├── features/                    # Feature-first Clean Architecture:
│   │   ├── vault_setup/             # First-launch master password onboarding & strength meter
│   │   ├── auth_lock/               # Lock screen, biometric unlock, exponential backoff UI
│   │   ├── vault_home/              # Account list/grid, isolated pure-Dart countdown rings, search & tags
│   │   ├── account_editor/          # Full-screen CameraX QR scanner, Photo Picker decode, manual Base32 sheet
│   │   └── settings_backup/         # Security preferences, biometric toggle, encrypted SAF export/merge/replace
│   └── l10n/                        # ARB localization sources (app_en.arb)
├── android/
│   └── app/
│       ├── build.gradle.kts         # Conditional offline signing, R8 minification, dependenciesInfo disabled
│       ├── proguard-rules.pro       # R8 keep rules for RustBioJni & flutter_rust_bridge
│       └── src/main/
│           ├── AndroidManifest.xml  # Strict least-privilege permissions & allowBackup="false"
│           ├── kotlin/io/github/bitdevcode/sahayak/
│           │   ├── MainActivity.kt              # FLAG_SECURE, MethodChannel, runtime CAMERA permission
│           │   ├── KeystoreBiometricManager.kt  # StrongBox/TEE AES-256-GCM + BiometricPrompt
│           │   ├── BackoffMacManager.kt         # Keystore HmacSHA256 + monotonic clock/boot counter
│           │   ├── SensitiveClipboardManager.kt # EXTRA_IS_SENSITIVE + 30s SHA-256 hash-guarded clear
│           │   ├── SafDocumentManager.kt        # SAF backup I/O & Photo Picker (16 MiB streaming cap)
│           │   └── RustBioJni.kt                # Direct Kotlin <-> Rust JNI entrypoint bridge
│           └── res/                 # Adaptive icons & pure-XML API 26–36 light/dark splash resources
├── test/                            # Flutter unit & widget regression tests + deterministic fakes
├── fdroid/                          # F-Droid reproducible build metadata (io.github.bitdevcode.sahayak.yml)
├── fastlane/metadata/android/en-US/ # F-Droid Fastlane store listings & changelogs
├── .github/workflows/               # rust-ci.yml, flutter-ci.yml, android-fdroid-audit.yml, auto-format.yml
├── docs/                            # PRD, Architecture, Design System, ADRs (memory.md), Roadmap (task.md)
├── CRYPTOGRAPHY.md                  # Formal SHYK v1 binary envelope & key hierarchy specification
├── SECURITY.md                      # Threat model, honest FFI boundary & vulnerability disclosure policy
└── LICENSE                          # GNU General Public License v3.0 (GPL-3.0-only)
```

---

## Roadmap, Contributing, Security Policy & License

### Upcoming (Planned)

The following UX and settings refinements are planned for upcoming releases (not yet shipped):

- [ ] Categorized Settings layout for faster security, backup, and appearance navigation
- [ ] Enhanced **Hide Codes** privacy mode controls
- [ ] Expanded AMOLED True-Black theme & appearance customization controls
- [ ] Built-in offline **How-to** guide covering vault recovery, backups, and 2FA hygiene

### Contributing & Reporting Issues

- **Bugs & Feature Requests:** Open an issue on [GitHub Issues](https://github.com/BitDevCode/Sahayak-Authenticator/issues).
- **Pull Requests:** All PRs must maintain 100% F-Droid purity (zero proprietary SDKs, zero network permissions) and pass `rust-ci.yml`, `flutter-ci.yml`, and `android-fdroid-audit.yml` with zero analyzer or Clippy warnings.
- **Security Vulnerabilities:** Do **not** open public issues for security bugs. Follow the private disclosure instructions in [`SECURITY.md`](SECURITY.md).

### License

Sahayak Authenticator is free and open-source software licensed under the **GNU General Public License v3.0 (`GPL-3.0-only`)**. See [`LICENSE`](LICENSE) for the full license text.
