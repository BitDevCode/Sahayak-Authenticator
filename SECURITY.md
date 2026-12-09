# Security Policy & Threat Model

Sahayak (`io.github.bitdevcode.sahayak`) is an offline-first, zero-knowledge, 100% FOSS 2FA/TOTP/HOTP authenticator. This document defines our threat model, attack surface mitigations, honest FFI memory boundary, explicit out-of-scope boundaries, and responsible vulnerability disclosure process. While Sahayak relies exclusively on standard cryptographic primitives and automated test/CI verification, the codebase has not yet undergone an independent third-party human cryptographic audit.

## 1. Security Objectives

1. **Zero Network Exposure:** The application declares zero network permissions (`INTERNET` and `ACCESS_NETWORK_STATE` are explicitly stripped via `tools:node="remove"` and verified in CI with `aapt2`). Vault secrets cannot be exfiltrated over the network by the app or any transitive dependency.
2. **Confidentiality & Integrity at Rest:** All OTP seeds and account metadata are encrypted inside a `.sahayak` `SHYK` v1 envelope using `XChaCha20-Poly1305` with an `Argon2id` (`64 MiB`, `t=3`, `p=1`) key hierarchy and verbatim `AAD_payload` authentication over the unencrypted header.
3. **Minimal Secret Residency:** Long-lived keys (DEK, KEK, Base32 seeds) reside exclusively in Rust `Zeroizing<T>` buffers inside `sahayak-core` (`#![forbid(unsafe_code)]`) and are wiped deterministically on immediate manual lock, app backgrounding (`AppLifecycleState.hidden` / `paused`, with `Immediate` default and optional `30s` / `1m` / `5m` monotonic `SystemClock.elapsedRealtime()` auto-lock grace/inactivity timeouts, plus a bounded 2-minute monotonic guard for app-initiated SAF/Photo Picker flows), or lockout escalation.
4. **Reproducible, Auditable Supply Chain:** Zero proprietary SDKs (no Google Play Services, Firebase, ML Kit, or telemetry), verified on every release build via automated `aapt2`, `dexdump`, and NDK `llvm-nm` symbol gates.

## 2. Attack Surface & Mitigation Matrix

| Threat Vector | Mitigation Implemented | Verification |
| --- | --- | --- |
| **Offline Brute-Force of Extracted `.sahayak` File** | `Argon2id` v0x13 (`64 MiB`, `t=3`, `p=1`, unique 16B salt) + `HKDF-SHA256` + 256-bit `DEK` + `XChaCha20-Poly1305`. | `rust/core/tests/vault_tamper_tests.rs`, `header_reseal_tests.rs` |
| **Single-Byte Ciphertext, Nonce, Tag, or Header Tampering** | Verbatim `AAD_payload` binds `magic \|\| format_version \|\| header_len \|\| raw_header_bytes`; slot AAD binds KDF/Keystore metadata; mandatory fresh 24B `payload_nonce` & full re-seal on every header mutation. | `rust/core/tests/vault_tamper_tests.rs`, `header_reseal_tests.rs` |
| **Online Password Guessing & Clock-Rollback / Reboot / File-Deletion Bypass** | 5-attempt exponential backoff (`30s` -> `2m` -> `15m`) enforced on unlock, password change, and backup export; `backoff_state.json` signed with Keystore `HmacSHA256`; hybrid `elapsedRealtime()` + `BOOT_COUNT` clock; Keystore vault sentinel escalates deleted/tampered state to 15m lockout; atomic file writes. | `rust/core/tests/backoff_and_merge_tests.rs` |
| **Unauthorized Biometric Addition on Device** | Android Keystore `AES-256-GCM` keys require `BIOMETRIC_STRONG` (Class 3) and `setInvalidatedByBiometricEnrollment(true)`. New biometric enrollment triggers `KeyPermanentlyInvalidatedException`, automatic alias deletion, and mandatory master password unlock. | `KeystoreBiometricManagerTest.kt`, `vault_controllers_test.dart` |
| **Screenshot, Screen Recording & Recent Apps Leakage** | `WindowManager.LayoutParams.FLAG_SECURE` enabled unconditionally in `MainActivity.onCreate`, with no runtime method-channel hook or user-facing UI toggle to disable it. | `MainActivity.kt` |
| **Clipboard Sniffing & Persistent OTP Exposure** | Android 13+ `ClipDescription.EXTRA_IS_SENSITIVE = true`; 30-second auto-clear guarded by SHA-256 hash + `OnPrimaryClipChangedListener` ownership tracking (never retains plaintext OTP, never clobbers unrelated user clipboard items, and defers clearing until next window focus on Android 10+ if the timer elapses while backgrounded); immediate owned-clipboard wipe on manual lock, foreground inactivity lock, and lockout escalation while preserving the 30-second paste window across background auto-locks. | `SensitiveClipboardManagerTest.kt`, `vault_controllers_test.dart` |
| **IME Keyboard Learning & Suggestion Leakage** | Every master password, backup password, and manual Base32 secret input sets `enableIMEPersonalizedLearning: false`, `autocorrect: false`, and `enableSuggestions: false`. | `vault_flows_widget_test.dart` |
| **Shoulder Surfing When Unlocked** | Optional `Hide Codes` mode (`••• •••` / `••••••`) with per-card tap-to-reveal, 5-second auto-rehide, masked accessibility `Semantics` blocking screen-reader OTP leakage, and automatic purge of revealed card IDs on lock/background. | `vault_flows_widget_test.dart` |
| **Android Cloud Auto Backup / Device Transfer Exfiltration** | `android:allowBackup="false"`, `backup_rules.xml` & `data_extraction_rules.xml` exclude all app domains from cloud backup and device-to-device transfer. Backups occur solely via user-initiated, master-password-confirmed encrypted `.sahayak` SAF exports. | `android-fdroid-audit.yml` (`aapt2 dump xmltree`) |
| **Malicious QR / `otpauth://` URI / Oversized File DoS** | Hard `2048 B` URI cap, duplicate parameter rejection, control-character sanitization, strict RFC 4648 Base32 validation, and hard `16 MiB` streaming read cap (`SafDocumentManager.readStreamWithCap`) with zero temp files. | `base32_and_uri_fuzz.rs`, `SensitiveClipboardManagerTest.kt` |
| **Unsafe External Intent / URL Injection** | `MainActivity.kt` enforces strict `https://`-only scheme validation (`ExternalUrlValidator` in `PlatformIntentHelper.kt`) before dispatching `Intent.ACTION_VIEW` intents. | `ExternalUrlValidatorTest.kt` |
| **Telemetry & Diagnostic Data Leakage** | Zero analytics or crash-reporting SDKs; opt-in `Copy Diagnostic Info` exports only non-sensitive runtime metadata (app version, Android SDK level, primary ABI, and UI preferences) with zero vault or account data. | `vault_controllers_test.dart`, `vault_flows_widget_test.dart` |
| **Transitive Dependency Permission / Proprietary SDK Injection** | Explicit `tools:node="remove"` for `INTERNET`, `ACCESS_NETWORK_STATE`, `RECORD_AUDIO`, `READ_EXTERNAL_STORAGE`, `WRITE_EXTERNAL_STORAGE`, and `READ_MEDIA_IMAGES`; CI `aapt2` allowlist, `dexdump` proprietary-package scan, and NDK `llvm-nm` native symbol verification (`frb_get_rust_content_hash` + `RustBioJni`) on every split release APK. | `.github/workflows/android-fdroid-audit.yml` |
| **Silent Automated Auth Retries Triggering Lockout** | Riverpod 3 global and provider-level `retry: (_, _) => null` prevents automatic retry loops on failed authentication errors. | `lib/main.dart`, `vault_session_controller.dart` |

## 3. Honest FFI & Memory Boundary

We document our memory boundary accurately without overstated claims:

1. **Outbound (`Rust -> Dart`) — Strictly Zero-Secret:**
   - Long-lived account Base32 seeds, master passwords, KEKs, DEKs, `bio_slot_secret`, and biometric slot header metadata (`key_alias`, `iv`, `wrapped_bio_secret`) **never** cross from Rust into Dart memory.
   - Dart receives only secret-free display metadata (`AccountSummaryDto`), live computed OTP strings (`LiveOtpDto`), vault status (`VaultStatusDto`), URI/restore previews, and structured `BridgeErrorDto`s.
   - Biometric secrets and slot metadata travel exclusively between Android Keystore (Kotlin) and `sahayak-bridge` (Rust) over direct JNI (`RustBioJni` <-> `jni_bio_bridge.rs`), with Kotlin byte arrays wiped via `Arrays.fill(buf, 0)` in `finally` blocks and stale Keystore alias cleanup staged/committed natively in Kotlin so `key_alias` never enters Dart memory.
2. **Inbound (`Dart -> Rust`) — Transient One-Way Handoff:**
   - During transient user input flows (entering a master password at setup/unlock/password-change/export, typing a manual Base32 secret, or scanning a QR `otpauth://` payload via `flutter_zxing`), the transient Dart `String` necessarily exists briefly in the Dart VM while being passed one-way into Rust.
   - Flutter clears `TextEditingController` buffers immediately upon submission, scrubs Photo Picker QR image byte buffers (`Uint8List.fillRange(0, length, 0)`) in `finally` blocks after decoding, and Rust immediately moves inbound secrets into `Zeroizing<T>` buffers inside `sahayak-core`. Because Dart's garbage collector manages immutable `String` objects, exact deterministic wiping in Dart heap memory cannot be guaranteed—which is why long-lived storage, caching, and crypto operations never reside in Dart.

## 4. Explicit Out-of-Scope Boundaries

Sahayak cannot defend against:
- **Rooted devices or compromised Android OS kernels/frameworks** capable of reading arbitrary process memory, hooking `BiometricPrompt`, or capturing display frames below `FLAG_SECURE`.
- **Invasive physical or silicon attacks** extracting keys from StrongBox HSMs or ARM TrustZone TEEs.
- **Physical device access during a non-immediate auto-lock window:** If a user selects a non-immediate `autoLockTimeout` (`30s`, `1m`, or `5m`), an adversary with physical access while the vault remains unlocked within that grace window can view or copy OTP codes until the timeout expires.
- **Compromised keyboard IMEs** recording the user's master password or manual Base32 input (users should rely on trusted, offline-capable FOSS keyboards).
- **Upstream service compromises** where the issuer's server leaks the shared TOTP/HOTP seed.
- **Forgotten master passwords:** Sahayak is strictly zero-knowledge and offline-only. There is no password reset, recovery key escrow, or support backdoor.

## 5. Responsible Vulnerability Disclosure

Please do **not** report security vulnerabilities through public GitHub issues, pull requests, or public discussions.

1. **Reporting Channel:** Submit a private report via [GitHub Security Advisories](https://github.com/BitDevCode/Sahayak-Authenticator/security/advisories/new).
2. **What to Include:** Affected version/commit SHA, clear reproduction steps or proof-of-concept, affected component (`sahayak-core`, `sahayak-bridge`, Android Kotlin bridge, or Flutter UI), and estimated impact.
3. **Response Targets:**
   - Initial acknowledgment: within **72 hours**.
   - Triage and severity assessment: within **7 days**.
   - Coordinated patch and advisory publication: target within **30 days** for Critical/High findings (or sooner for actively exploitable defects).
4. **Supported Versions:** Security fixes are provided for the latest `v1.x` release line.

## 6. Release Signing & Binary Verification

GitHub Actions (`.github/workflows/android-fdroid-audit.yml`) builds **unsigned** split release APKs strictly for reproducibility, supply-chain inspection, and automated F-Droid purity auditing. Production release signing keys are stored strictly offline and are never uploaded to GitHub Actions secrets or cloud CI environments.

Before installing a signed release APK distributed outside F-Droid, verify its APK signature and certificate digest locally with Android Build Tools:

```bash
apksigner verify --verbose --print-certs sahayak-v1.0.0-arm64-v8a.apk
```

The same release certificate signs all three split ABIs (`arm64-v8a`, `armeabi-v7a`, `x86_64`):

- **Official Release Signing Certificate (SHA-256):** `ee5a95d5ac6d0e2500f7b38e5e728827751934650130681a6a897cbafc1f806d`
