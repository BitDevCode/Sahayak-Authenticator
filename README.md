# Sahayak Authenticator

Sahayak (`io.github.bitdevcode.sahayak`) is an offline Android TOTP/HOTP authenticator built with a Flutter Material 3 UI over a `#![forbid(unsafe_code)]` Rust cryptographic core. It targets Android 8.0+ (API 26+) and F-Droid reproducible builds with zero network permissions and zero proprietary SDKs.

[![Rust CI](https://img.shields.io/github/actions/workflow/status/BitDevCode/Sahayak-Authenticator/rust-ci.yml?branch=main&label=Rust%20CI)](https://github.com/BitDevCode/Sahayak-Authenticator/actions/workflows/rust-ci.yml)
[![Flutter & Android Kotlin CI](https://img.shields.io/github/actions/workflow/status/BitDevCode/Sahayak-Authenticator/flutter-ci.yml?branch=main&label=Flutter%20%26%20Kotlin%20CI)](https://github.com/BitDevCode/Sahayak-Authenticator/actions/workflows/flutter-ci.yml)
[![Android Release APK & F-Droid Purity Audit](https://img.shields.io/github/actions/workflow/status/BitDevCode/Sahayak-Authenticator/android-fdroid-audit.yml?branch=main&label=Release%20APK%20%26%20F-Droid%20Audit)](https://github.com/BitDevCode/Sahayak-Authenticator/actions/workflows/android-fdroid-audit.yml)
[![License: GPL-3.0-only](https://img.shields.io/badge/License-GPL--3.0--only-blue.svg)](LICENSE)

## Design Constraints & Non-Goals

- **No `INTERNET` permission:** `INTERNET`, `ACCESS_NETWORK_STATE`, `RECORD_AUDIO`, and broad storage permissions are explicitly stripped via `tools:node="remove"` in `android/app/src/main/AndroidManifest.xml` and verified against a strict allowlist on every CI build with `aapt2`. Built-in cloud sync is out of scope; export encrypted `.sahayak` vaults via Android Storage Access Framework (SAF) and sync them with Syncthing, Nextcloud, or offline media.
- **No raw secrets in Dart:** Master passwords, KEKs, DEKs, Base32 seeds, and biometric slot metadata stay inside `rust/core` (`Zeroizing<T>` buffers) and direct Kotlin-to-Rust JNI calls. Dart only receives display metadata and generated OTP codes over `flutter_rust_bridge`, and OTP countdowns run on a pure-Dart timer so FFI is only crossed when a TOTP period actually rolls over instead of polling every second.
- **No telemetry or crash SDKs:** No analytics, crash reporting, Google Play Services, Firebase, or ML Kit libraries are linked. Bug reports rely on an opt-in, clipboard-only `Copy Diagnostic Info` action that exports app version, Android API level, primary ABI, and UI preferences with zero vault or account data.
- **Offline release signing:** CI compiles unsigned release split APKs (`dependenciesInfo` disabled) for reproducibility and binary auditing. Production release keystores stay offline and are never stored in GitHub Actions secrets.

## Architecture & Cryptography

```text
+-----------------------------------------------------------------------+
| Flutter UI (Dart)                                                     |
| Material 3 views, Riverpod state, local UI preferences, pure-Dart     |
| OTP countdowns, SAF document & CameraX / System Photo Picker handoff  |
+-----------------------------------+-----------------------------------+
                                    | Outbound: AccountSummary, LiveOtp
                                    | (zero seeds, keys, or bio slots)
                                    v
+-----------------------------------------------------------------------+
| FFI & JNI Bridge (rust/bridge + Kotlin)                               |
| flutter_rust_bridge bindings | RustBioJni (direct Keystore <-> Rust)  |
| MethodChannel security bridge | https://-only external URL validator  |
+-------------------+-----------------------------------+---------------+
                    |                                   |
                    v                                   v
+---------------------------------------+  +----------------------------+
| Vault Core (rust/core)                |  | Android Platform           |
| #![forbid(unsafe_code)]               |  | StrongBox / TEE Keystore   |
| Argon2id KDF, HKDF-SHA256,            |  | (AES-256-GCM & HmacSHA256) |
| XChaCha20-Poly1305, RFC 4226/6238 OTP,|  | Local .sahayak vault file  |
| zeroize buffers, subtle ct_eq         |  | & MAC'd backoff_state.json |
+---------------------------------------+  +----------------------------+
```

Detailed wire format and AAD proofs are documented in [CRYPTOGRAPHY.md](CRYPTOGRAPHY.md) and threat boundaries in [SECURITY.md](SECURITY.md).

| Component | Implementation / Parameters |
| --- | --- |
| Vault envelope | `SHYK` v1 binary framing (`64 KiB` header cap, `16 MiB` file cap); verbatim `magic \|\| version \|\| header_len \|\| raw_header_bytes` bound as `AAD_payload`; fresh 24-byte nonce and full payload re-seal on any header mutation |
| Vault AEAD | `XChaCha20-Poly1305` (`256-bit` DEK, `192-bit` / 24-byte `getrandom(2)` nonce, `128-bit` Poly1305 tag) |
| Password KDF | `Argon2id` v0x13 (`m = 65536 KiB` / 64 MiB, `t = 3`, `p = 1`, 16-byte CSPRNG salt, 32-byte KEK; anti-downgrade bounds `64–256 MiB`, `t = 3..=16`, `p = 1..=4`) |
| Key hierarchy | `HKDF-SHA256` (salted with 16-byte `vault_id`, domain-separated info strings) wrapping a random 256-bit DEK per slot (`pw-primary`, optional `bio-android-1`) |
| OTP engine | RFC 4226 (HOTP) and RFC 6238 (TOTP); `HMAC-SHA1`, `HMAC-SHA256`, `HMAC-SHA512`; 6–8 digits; 64-bit unsigned time steps (year-2038 safe) |
| Biometric wrapping | Android Keystore `AES/GCM/NoPadding` (`256-bit` key, 12-byte IV, StrongBox with automatic TEE fallback, `BIOMETRIC_STRONG`, `setInvalidatedByBiometricEnrollment(true)`) over direct `RustBioJni` |
| Brute-force backoff | 5 failed attempts trigger `30s` -> `2m` -> `15m` lockouts; `backoff_state.json` authenticated with Keystore `HmacSHA256`, `elapsedRealtime()` + `BOOT_COUNT` clock, and Keystore vault sentinel |
| Platform hardening | `FLAG_SECURE` screenshot/recents blocking, `android:allowBackup="false"`, `backup_rules.xml` / `data_extraction_rules.xml`, Android 13+ `EXTRA_IS_SENSITIVE` clipboard with 30s SHA-256-verified auto-clear |
| Auto-lock behavior | Configurable `Immediate`, `30s`, `1m`, or `5m` background/inactivity timeout; locks on `hidden`/`paused` (never on transient `inactive` overlays such as biometric prompts or camera sheets) and zeroizes Rust session memory |

## Capabilities

- **Vault & Capture:** Full-screen CameraX QR scanner (`flutter_zxing` / `zxing-cpp`) with torch toggle, zero-permission Android System Photo Picker QR image decoding, manual RFC 4648 Base32 entry with live validation, grouped (`123 456`) or continuous (`123456`) digit formatting, sorting (`Issuer A–Z`, `Issuer Z–A`, `Account A–Z`), and tap-to-copy.
- **Privacy & Locking:** Master password and hardware-backed biometric unlock with automatic key-invalidation detection, configurable auto-lock timeouts (`Immediate`, `30s`, `1m`, `5m`), tap-to-reveal `Hide Codes` mode with 5-second auto-rehide and masked accessibility semantics, and `FLAG_SECURE` screen protection.
- **Interface & Offline Ergonomics:** System, Light, Dark, and AMOLED Black (`#000000`) themes with Material You dynamic color support, top or bottom search bar placement, optional code-change transition animation, pure Android Vector Drawable adaptive and Material You monochrome launcher/splash icons, and an offline `How to Use` reference screen.
- **Backups:** Master-password-confirmed encrypted `.sahayak` export (biometric slots stripped for portability) and `Merge` or `Replace` restore through Android SAF.

<!--
## Screenshots

<p>
  <img src="docs/screenshots/vault.png" width="260" alt="Vault home screen with TOTP countdowns" />
  <img src="docs/screenshots/scanner.png" width="260" alt="Full-screen CameraX QR scanner" />
  <img src="docs/screenshots/settings.png" width="260" alt="Offline security and appearance settings" />
</p>
-->

## F-Droid Purity & CI Gates

Every push touching Rust, Dart, or Android code runs `.github/workflows/android-fdroid-audit.yml` to enforce binary purity before release:

- Builds 3-ABI split release APKs (`arm64-v8a`, `armeabi-v7a`, `x86_64`) with R8 minification and resource shrinking enabled.
- Runs `aapt2` against every APK to enforce `minSdkVersion 26`, `android:allowBackup="false"`, and a strict permission allowlist (`CAMERA`, `USE_BIOMETRIC`, `USE_FINGERPRINT`, and AndroidX's non-exported receiver permission)—explicitly failing if `INTERNET`, `ACCESS_NETWORK_STATE`, `RECORD_AUDIO`, storage permissions, or `AD_ID` appear.
- Scans all `classes*.dex` files via `dexdump` to verify zero Google Play Services (`com.google.android.gms`), Firebase, ML Kit, Facebook, Sentry, or Mixpanel class descriptors.
- Audits every packaged `libsahayak_bridge.so` with NDK `llvm-nm` to confirm `frb_get_rust_content_hash` and all four `Java_io_github_bitdevcode_sahayak_RustBioJni_*` JNI symbols are exported across all three ABIs.

The F-Droid build recipe lives at [fdroid/io.github.bitdevcode.sahayak.yml](fdroid/io.github.bitdevcode.sahayak.yml).

## Building from Source

### Prerequisites

| Tool | Version (CI / F-Droid) | Notes |
| --- | --- | --- |
| Flutter SDK | `>= 3.41.0` (`3.50.2` in F-Droid recipe) | Dart `>= 3.9.0 < 4.0.0` |
| Rust toolchain | `>= 1.85.0` (Edition 2024) | Targets: `aarch64-linux-android`, `armv7-linux-androideabi`, `x86_64-linux-android` |
| `cargo-ndk` | Latest (`cargo install --locked cargo-ndk`) | Cross-compiles `sahayak-bridge` for API 26+ |
| `flutter_rust_bridge_codegen` | `2.13.0` (pinned) | Generates `frb_generated.rs` and Dart FFI bindings |
| JDK | Java 21 (Temurin) | Compiles Kotlin/Java bytecode targeting JVM 17; Gradle `9.5.0` |
| Android NDK | `28.2.13676358` | `compileSdk 36`, `targetSdk 35`, `minSdk 26` |

### Build Steps

```bash
# 1. Fetch Dart/Flutter dependencies
flutter pub get

# 2. Generate Rust & Dart flutter_rust_bridge bindings
flutter_rust_bridge_codegen generate

# 3. Generate ARB localizations
flutter gen-l10n

# 4. Cross-compile native Rust library for all three Android ABIs
(
  cd rust
  cargo ndk --platform 26 \
    -t arm64-v8a -t armeabi-v7a -t x86_64 \
    -o ../android/app/src/main/jniLibs \
    build --release --package sahayak-bridge --features frb-generated
)

# 5. Build split release APKs
flutter build apk --release --split-per-abi
```

### Verification & Local Signing

```bash
# Rust workspace tests, clippy, audit, and format check
(cd rust && cargo clippy --workspace --all-targets -- -D warnings && cargo test --workspace --all-targets && cargo audit && cargo fmt --all -- --check)

# Flutter static analysis and unit/widget tests
flutter analyze --fatal-infos
flutter test --reporter expanded

# Android Kotlin security bridge JVM unit tests
(cd android && ./gradlew :app:testDebugUnitTest)

# Verify locally signed release APKs (configure android/key.properties or SAHAYAK_KEYSTORE_* env vars)
apksigner verify --verbose --print-certs build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
```

## Repository Layout

```text
.
├── rust/core/          # Pure Rust crypto, SHYK v1 envelope, OTP engine, URI parser, backoff (#![forbid(unsafe_code)])
├── rust/bridge/        # Thin flutter_rust_bridge API layer and Android JNI biometric bridge
├── lib/                # Flutter Material 3 UI, Riverpod controllers, lifecycle lock observer, ARB l10n
├── android/            # Gradle config, least-privilege manifest, Keystore/SAF/clipboard Kotlin bridges, vector icons
├── test/               # Dart unit tests, Riverpod controller tests, and widget flow tests
├── fdroid/             # F-Droid reproducible build metadata (io.github.bitdevcode.sahayak.yml)
├── .github/workflows/  # Rust CI, Flutter & Kotlin CI, and Release APK / F-Droid purity audit workflows
└── docs/               # Architecture decision records, PRD, design system, and engineering notes
```

## Security, Contributing & License

- **Security disclosures:** Report vulnerabilities privately via GitHub Security Advisories as described in [SECURITY.md](SECURITY.md). Do not open public issues for security defects.
- **Bug reports & contributions:** Open an issue on [GitHub Issues](https://github.com/BitDevCode/Sahayak-Authenticator/issues). For device-specific bugs, use Settings -> Support -> `Copy Diagnostic Info` to include sanitized environment metadata without exposing vault contents.
- **License:** Licensed under the [GNU General Public License v3.0 only (GPL-3.0-only)](LICENSE).
