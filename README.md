<div align="center">

# Sahayak

**Offline-first, zero-knowledge, F-Droid-pure 2FA/TOTP/HOTP authenticator built on a pure Rust cryptographic core and Material Design 3 Flutter UI.**

[![Rust CI](https://img.shields.io/github/actions/workflow/status/bitdevcode/Sahayak-Authenticator/rust-ci.yml?label=Rust%20CI)](https://github.com/bitdevcode/Sahayak-Authenticator/actions/workflows/rust-ci.yml)
[![Flutter & Android CI](https://img.shields.io/github/actions/workflow/status/bitdevcode/Sahayak-Authenticator/flutter-ci.yml?label=Flutter%20%26%20Android%20CI)](https://github.com/bitdevcode/Sahayak-Authenticator/actions/workflows/flutter-ci.yml)
[![Android F-Droid Audit](https://img.shields.io/github/actions/workflow/status/bitdevcode/Sahayak-Authenticator/android-fdroid-audit.yml?label=F-Droid%20APK%20Audit)](https://github.com/bitdevcode/Sahayak-Authenticator/actions/workflows/android-fdroid-audit.yml)
[![License: GPL-3.0](https://img.shields.io/badge/License-GPL--3.0--only-blue)](LICENSE)
![Platform: Android 8.0+ (API 26+)](https://img.shields.io/badge/Platform-Android%208.0%2B%20(API%2026%2B)-0F766E)
![Network: Offline-Only](https://img.shields.io/badge/Network-Offline--Only%20%7C%20Zero%20INTERNET-115E59)

*Package ID: `io.github.bitdevcode.sahayak` | Status: `v1.0.0` Release Candidate (Slices 1–3 CI-verified; Slice 4 F-Droid APK purity audit & docs complete, pending Gate 4 CI)*

</div>

---

## Why Sahayak?

- **100% FOSS & F-Droid-Pure (`GPL-3.0-only`):** Zero Google Play Services, zero Firebase, zero Google ML Kit, zero telemetry/analytics, and zero proprietary UI toolkits. Every Rust, Dart, and AndroidX dependency is auditable and verified by automated `aapt2` and `dexdump` binary purity gates.
- **Memory-Safe Pure Rust Cryptographic Core:** All vault encryption, key derivation, OTP computation, URI parsing, backup merge logic, and brute-force backoff enforcement live in `sahayak-core` under `#![forbid(unsafe_code)]` with zero FFI or JNI dependencies.
- **Offline-First Zero-Knowledge Vault (`.sahayak`):** Vaults stay encrypted on-device in a versioned binary envelope with authenticated headers and zero network permissions in the merged Android manifest.
- **Adaptive Material 3 Architecture:** Designed Android-first (`minSdk = 26`, `compileSdk = 36`) with an adaptive navigation shell (`NavigationBar` on phones, `NavigationRail` on tablets) structured for planned Windows and Linux desktop builds.

---

## Features (v1.0 MVP)

- **Standards-Compliant OTP Engine:**
  - Strictly implements RFC 6238 (TOTP) and RFC 4226 (HOTP) validated against official appendix test vectors.
  - Supports `SHA-1`, `SHA-256`, and `SHA-512`, `6`–`8` digits, and custom intervals.
  - Uses 64-bit unsigned timestamps (`u64`) for clean operation past Year 2038.
  - Enforces strict RFC 4648 Base32 normalization/validation and a hardened `otpauth://` URI parser with bounded length and parameter checks.
- **Vault UX & Privacy Controls:**
  - Grouped monospace OTP codes (`482 910` / `4829 1034`) rendered with tabular figures (`FontFeature.tabularFigures()`).
  - `CustomPainter` TOTP countdown ring that transitions cleanly to `colorScheme.error` during the final `< 5s`.
  - Optional tap-to-reveal privacy mask (`••• •••`) preventing shoulder-surfing when unlocked.
  - Tap-to-copy sets `ClipDescription.EXTRA_IS_SENSITIVE` on Android 13+ and schedules a 30-second SHA-256 hash-guarded clipboard auto-clear so unrelated clipboard entries are never overwritten.
  - Enforces `WindowManager.LayoutParams.FLAG_SECURE` to block screenshots, screen recording, and Recent Apps preview leakage.
  - Immediately locks and zeroizes Rust vault memory, clears owned clipboard OTPs, and invalidates unlocked Riverpod providers when backgrounded (`AppLifecycleState.paused`) or after configurable inactivity timeout.
- **Flexible Account Onboarding:**
  - Live offline camera QR scanning via `flutter_zxing` (`^4.0.0`, backed by FOSS `zxing-cpp`), mounted strictly on demand.
  - Zero-permission QR image import via Android System Photo Picker (`ActivityResultContracts.PickVisualMedia`), bounded to a 16 MiB streaming cap in memory with no unencrypted temporary files.
  - Manual RFC 4648 Base32 entry with live Rust validation and full TOTP/HOTP parameter configuration.
- **Portable Encrypted Backups (Android SAF):**
  - Export via Android Storage Access Framework (`ACTION_CREATE_DOCUMENT`) defaulting to `sahayak-backup-YYYYMMDD-HHMM.sahayak`.
  - Exports require master password confirmation (subject to unified backoff protection), strip device-bound biometric slots, and re-seal the payload with a fresh 24-byte random nonce.
  - Restore supports **Merge** (UUID + timestamp conflict preview with explicit per-conflict Keep Local / Use Incoming resolution) and explicitly confirmed **Replace** (including automatic cleanup of stale Keystore biometric aliases).
- **Material Design 3 & Accessibility:**
  - Supports System Light, System Dark, AMOLED True-Black, and Android 12+ Material You Dynamic Color.
  - Adheres to a strict 4px spacing grid, 48x48dp minimum interactive touch targets, verified layout integrity up to 200% font scale, and ARB localization (`lib/l10n/app_en.arb` via `AppLocalizations`).

---

## Security & Cryptography Overview

| Layer | Specification & Implementation |
| --- | --- |
| **Vault AEAD** | `XChaCha20-Poly1305` (256-bit random DEK, 192-bit / 24-byte CSPRNG nonce via `getrandom`, 128-bit Poly1305 tag). |
| **Password KDF** | `Argon2id` v0x13 (`m = 65536 KiB`, `t = 3`, `p = 1`, unique 16-byte CSPRNG salt; parameters persisted in authenticated header with strict anti-downgrade & DoS bounds). |
| **Key Hierarchy & Subkeys** | `Argon2id` -> Master KEK -> `HKDF-SHA256` with domain-separated `info` labels (`sahayak-v1-pw-slot-wrap`, `sahayak-v1-bio-slot-wrap`, `sahayak-v1-vault-payload`) -> Envelope Key Wrapping over a random 256-bit DEK. |
| **Vault Envelope Format** | `SHYK` v1 deterministic binary framing binding the exact unencrypted versioned header bytes verbatim as `AAD_payload`. Every header mutation forces a fresh 24-byte `payload_nonce` and full payload re-seal. |
| **Biometric Hardware Binding** | Android Keystore `AES-256-GCM` (`BIOMETRIC_STRONG` Class 3 only) using StrongBox with automatic TEE fallback across **both** `KeyGenerator.generateKey()` and `Cipher.init()`, plus mandatory `setInvalidatedByBiometricEnrollment(true)`. Direct Kotlin-to-Rust JNI handoff (`RustBioJni` <-> `jni_bio_bridge.rs`); biometric secrets and slot header metadata never enter Dart memory. |
| **Brute-Force Protection** | Persistent 5-attempt exponential backoff (`30s` -> `2m` -> `15m`) enforced across unlock, password change, and backup export. Backoff state (`backoff_state.json`) is authenticated with a hardware-backed Keystore `HmacSHA256` key, anchored to Android's hybrid monotonic clock (`elapsedRealtime()` + `BOOT_COUNT`), protected against deletion via Keystore vault sentinels, and written atomically. |
| **Constant-Time Checks** | Digest and secret verification use constant-time equality (`subtle::ConstantTimeEq` in Rust; `MessageDigest.isEqual` in Kotlin). |
| **Memory Hygiene & FFI Boundary** | **Strict Zero-Secret Outbound Invariant (`Rust -> Dart`):** Long-lived Base32 secrets, KEK, DEK, and biometric keys remain exclusively inside Rust `Zeroizing<T>` buffers and never cross into Dart; Dart receives only display metadata and computed live OTP codes. **Honest Inbound Boundary (`Dart -> Rust`):** Transient user inputs (master password during unlock/setup, manual Base32 seed or scanned `otpauth://` URI during onboarding) pass one-way into Rust over FFI and are cleared from Flutter `TextEditingController` instances immediately upon submission. |

**Explicit Out-of-Scope Threat Boundaries:** Sahayak cannot defend against a rooted or compromised OS kernel/runtime with live memory inspection privileges, invasive hardware/silicon attacks against StrongBox or TEE, compromised IME keyboards, or compromises of upstream identity providers. See [CRYPTOGRAPHY.md](CRYPTOGRAPHY.md) and [SECURITY.md](SECURITY.md) for the complete cryptographic specification, threat model, and responsible disclosure policy.

---

## Android Permissions & F-Droid Purity

| Category | Permissions / Configuration | Rationale |
| --- | --- | --- |
| **Granted (App Manifest)** | `android.permission.CAMERA`, `android.permission.USE_BIOMETRIC` (plus `USE_FINGERPRINT` merged by `androidx.biometric:1.1.0` for API 26–27 and AndroidX `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`) | On-demand offline QR scanning and Class 3 hardware-backed `BiometricPrompt` unlock. Camera and fingerprint hardware features are marked `android:required="false"`. |
| **Explicitly Stripped (`tools:node="remove"`)** | `INTERNET`, `ACCESS_NETWORK_STATE`, `RECORD_AUDIO`, `READ_EXTERNAL_STORAGE`, `WRITE_EXTERNAL_STORAGE`, `READ_MEDIA_IMAGES` | Guarantees zero network egress and strips transitive permissions injected by CameraX/plugin manifests from the final merged APK manifest. Enforced automatically by `aapt2` in CI. |
| **Explicitly Excluded** | `com.google.android.gms.*`, `com.google.firebase.*`, `com.google.mlkit.*`, `com.facebook.*`, `io.sentry.*`, `com.mixpanel.*` | Maintains strict F-Droid inclusion and 100% FOSS supply-chain purity. Enforced automatically by `dexdump` in CI. |
| **Backup & Reproducibility Hardening** | `android:allowBackup="false"`, `android:fullBackupContent="@xml/backup_rules"`, `android:dataExtractionRules="@xml/data_extraction_rules"`, `android:usesCleartextTraffic="false"`, `dependenciesInfo { includeInApk = false; includeInBundle = false }` | Excludes all app domains from Android Auto Backup and OS device-to-device transfer, leaves release builds unsigned when no keystore env vars/properties are present, and strips Google Play dependency metadata for reproducible F-Droid builds. |

---

## Architecture & Workspace Layout

```text
+-----------------------------------------------------------------------------+
|                        Flutter UI Shell (lib/)                              |
|  Material 3 (Light/Dark/AMOLED/Dynamic) | Riverpod 3 | GoRouter | l10n ARB  |
|  5 MVP Screens: Setup, Lock, Vault Home, Account Editor, Settings & Backup  |
+-------------------+-----------------------------------+---------------------+
                    |                                   |
  Zero-Secret Outbound FFI DTOs                 MethodChannel (non-secret
  (flutter_rust_bridge v2.13)                   control & SAF/Photo Picker)
                    |                                   |
                    v                                   v
+---------------------------------------+  +----------------------------------+
|  Thin Rust Adapter (rust/bridge/)     |  | Android Kotlin Security Bridge   |
|  crate: sahayak-bridge                |  | (android/app/src/main/kotlin/)   |
|  - api/{types.rs, vault_api.rs}       |  | - MainActivity (FLAG_SECURE)     |
|  - runtime.rs (session mutex)         |  | - KeystoreBiometricManager       |
|  - jni_bio_bridge.rs (Android JNI) <--+--+-> RustBioJni (direct JNI bio     |
+-------------------+-------------------+  |   secret & BackoffMac handoff)   |
                    |                      | - BackoffMacManager              |
                    v                      | - SensitiveClipboardManager      |
+---------------------------------------+  | - SafDocumentManager             |
|  Pure Rust Core (rust/core/)          |  +----------------------------------+
|  crate: sahayak-core                  |
|  #![forbid(unsafe_code)]              |
|  Zero FFI / Zero JNI Dependencies     |
|  - crypto/ (Argon2id, HKDF, XChaCha20,|
|             SHYK v1 envelope)         |
|  - otp/ (RFC 4226/6238, Base32)       |
|  - otpauth.rs (hardened URI parser)   |
|  - vault/ (session, backoff, merge)   |
+---------------------------------------+
```

```text
Sahayak-Authenticator/
├── rust/
│   ├── Cargo.toml                  # Rust Edition 2024 workspace (core + bridge), GPL-3.0-only
│   ├── core/                       # Pure Rust crate (`sahayak-core`, #![forbid(unsafe_code)])
│   └── bridge/                     # Thin adapter (`sahayak-bridge`, cdylib/staticlib/rlib)
├── lib/
│   ├── main.dart                   # Bridge init, FLAG_SECURE bootstrap, Riverpod no-retry scope
│   ├── app/                        # Material 3 theme, 4px spacing tokens, AdaptiveShell, GoRouter
│   ├── core/                       # Sealed AppFailure, FFI client wrapper, MethodChannel, lifecycle
│   ├── l10n/                       # ARB localization sources (`app_en.arb`) & generated output
│   └── features/                   # vault_setup, auth_lock, vault_home, account_editor, settings_backup
├── android/
│   ├── settings.gradle.kts         # AGP 9.3.1, Kotlin 2.4.20, Flutter plugin loader
│   ├── gradle/wrapper/             # Gradle 9.5.0 wrapper configuration
│   └── app/                        # compileSdk 36, minSdk 26, NDK 28.2.13676358, conditional signing
├── test/                           # In-memory fakes, Riverpod unit tests & widget tests (2.0x scale)
├── docs/                           # 7-Document Standard (PRD, Design-System, Architecture, Agents, rules, task, memory)
├── fastlane/metadata/android/      # F-Droid store metadata and changelogs
├── fdroid/                         # Reproducible F-Droid `fdroiddata` build recipe
├── .github/workflows/              # `rust-ci.yml`, `flutter-ci.yml`, `android-fdroid-audit.yml`, `auto-format.yml`
├── CRYPTOGRAPHY.md                 # Formal cryptographic & wire-format specification
├── SECURITY.md                     # Threat model, FFI boundary & vulnerability disclosure policy
└── LICENSE                         # GNU General Public License v3.0
```

---

## Building & Verifying from Source

### Toolchain Prerequisites

- **Rust:** `>= 1.85` (Edition 2024) with `rustfmt`, `clippy`, Android targets (`aarch64-linux-android`, `armv7-linux-androideabi`, `x86_64-linux-android`), `cargo-ndk`, and `cargo-audit`
- **Flutter & Dart:** Flutter `>= 3.41` (CI-verified on `3.50.2`, Dart SDK `>= 3.9.0 < 4.0.0`)
- **Codegen:** `flutter_rust_bridge_codegen` pinned to `2.13.0`
- **Android Build Stack:** JDK 21 (Temurin), Gradle `9.5.0`, AGP `9.3.1`, Kotlin `2.4.20`, Android SDK Platform `36` (`minSdk 26`), Android NDK `28.2.13676358`

### 1. Verify Rust Core & Bridge

```bash
cd rust
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace --all-targets -- --nocapture
cargo audit
cargo fmt --all -- --check
```

### 2. Generate Bindings, Localizations & Run Flutter Verification

```bash
flutter pub get
flutter_rust_bridge_codegen generate
flutter gen-l10n
flutter analyze --fatal-infos
flutter test --reporter expanded
```

### 3. Run Android Kotlin Security Bridge Unit Tests

Ensure `android/local.properties` defines `flutter.sdk=<path-to-flutter-sdk>`, then run:

```bash
cd android
./gradlew :app:testDebugUnitTest
```

### 4. Build Reproducible Split Release APKs (Unsigned for F-Droid)

Generate `rust/bridge/src/frb_generated.rs` and Dart bindings **before** running `cargo ndk` so `libsahayak_bridge.so` exports `frb_get_rust_content_hash` and all FRB C-ABI symbols:

```bash
flutter pub get
flutter_rust_bridge_codegen generate
# Permit generated FFI boilerplate under sahayak-bridge's crate-level #![deny(unsafe_code)]
sed -i -E 's/^([[:space:]]*(pub[[:space:]]+)?mod[[:space:]]+frb_generated;)/#[allow(unsafe_code, missing_debug_implementations)]\n\1/' rust/bridge/src/lib.rs
flutter gen-l10n
cd rust
cargo ndk --platform 26 -t arm64-v8a -t armeabi-v7a -t x86_64 \
  -o ../android/app/src/main/jniLibs build --release --package sahayak-bridge
cd ..
flutter build apk --release --split-per-abi
```

To sign release builds locally, provide `SAHAYAK_KEYSTORE_PATH`, `SAHAYAK_KEYSTORE_PASSWORD`, `SAHAYAK_KEY_ALIAS`, and `SAHAYAK_KEY_PASSWORD` environment variables (or an untracked `android/key.properties` file).

---

## Roadmap & Project Status

| Phase | Scope | Status |
| --- | --- | --- |
| **Slice 1** | Pure Rust Crypto & OTP Core (`sahayak-core`, RFC 4226/6238 vectors, Year 2038+, single-byte tamper & backoff/merge suites) | Completed & CI-Verified |
| **Slice 2** | `flutter_rust_bridge` FFI (`sahayak-bridge`), Android Keystore/StrongBox JNI bridge, `FLAG_SECURE`, sensitive clipboard & SAF | Completed & CI-Verified |
| **Slice 3** | 5-Screen Material 3 Flutter UI (`lib/`), Riverpod 3, `flutter_zxing` v4, ARB l10n, Riverpod/widget tests & Flutter CI | Completed & CI-Verified |
| **Slice 4** | Conditional release signing, automated `aapt2`/`dexdump` F-Droid purity audit workflow, full documentation suite, Fastlane metadata & F-Droid build recipe | Implemented (Pending Gate 4 CI) |
| **v1.5 / v2.0** | Windows & Linux desktop packaging and optional BYOS encrypted sync (built on existing v1 UUIDs and soft-delete tombstones) | Planned |

---

## Documentation, Contributing & License

### Repository Documentation

- [CRYPTOGRAPHY.md](CRYPTOGRAPHY.md) — Formal specification of `SHYK` v1 binary framing, Argon2id/HKDF key hierarchy, XChaCha20-Poly1305 AEAD, Keystore wrapping, dual-clock HMAC backoff, and RFC 4226/6238 OTPs.
- [SECURITY.md](SECURITY.md) — Threat model, attack surface matrix, honest FFI memory boundary, explicit out-of-scope boundaries, and vulnerability disclosure process.
- [docs/PRD.md](docs/PRD.md) — Product requirements, MVP user journeys, and compliance targets.
- [docs/Design-System.md](docs/Design-System.md) — Material 3 60-30-10 color governance, 4px grid, typography, and adaptive breakpoints.
- [docs/Architecture.md](docs/Architecture.md) — Four-layer system topology, crate/module contracts, and data flow invariants.
- [docs/Agents.md](docs/Agents.md) — Engineering quality benchmarks, codegen workflow, and CI verification gates.
- [docs/rules.md](docs/rules.md) — Enforceable cryptographic, FFI, Android manifest, and Flutter/Riverpod review rules.
- [docs/task.md](docs/task.md) — Sequential 4-slice v1.0 MVP build checklist and verification gates.
- [docs/memory.md](docs/memory.md) — Architecture Decision Records (ADRs 001–011).
- [fdroid/io.github.bitdevcode.sahayak.yml](fdroid/io.github.bitdevcode.sahayak.yml) — Reproducible F-Droid `fdroiddata` source-build recipe.

### Contributing

Pull requests are welcome and must satisfy all automated quality and security invariants:

- Pass `rust-ci.yml`, `flutter-ci.yml`, and `android-fdroid-audit.yml` with zero Clippy warnings, zero `flutter analyze --fatal-infos` findings, clean formatting, and a passing F-Droid binary purity audit.
- Preserve strict F-Droid purity (zero proprietary SDKs, zero network permissions, zero broad storage permissions).
- Maintain `#![forbid(unsafe_code)]` inside `sahayak-core` and keep all user-facing Flutter strings inside ARB localization files (`lib/l10n/app_en.arb`).

### Security Disclosure

Please do **not** open public GitHub issues for suspected cryptographic vulnerabilities or security bugs. Report vulnerabilities privately via [GitHub Security Advisories](https://github.com/bitdevcode/Sahayak-Authenticator/security/advisories/new) as outlined in [SECURITY.md](SECURITY.md).

### License

Sahayak is licensed under the **GNU General Public License v3.0 (`GPL-3.0-only`)**. See [LICENSE](LICENSE) for the full license text.
