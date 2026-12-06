# Sahayak — Product Requirements Document (`docs/PRD.md`)

- **Product:** Sahayak (`io.github.bitdevcode.sahayak`)
- **Vault Extension:** `.sahayak`
- **License:** GNU GPL-3.0-only (100% F-Droid-Pure FOSS)
- **Version:** `1.0.0` (Android `minSdk 26` / Android 8.0+)

---

## 1. Problem Statement & Vision

Privacy-conscious users need a two-factor authenticator that guarantees zero cloud dependency, zero proprietary Google Play Services / ML Kit / Firebase bloat, auditable modern cryptography, and a responsive Material Design 3 interface that does not sacrifice ergonomics for security. **Sahayak** delivers an offline-first, zero-knowledge TOTP/HOTP authenticator built on a pure Rust cryptographic engine (`sahayak-core`) and an adaptive Flutter Material 3 shell (`lib/`).

---

## 2. Target Platforms & Release Scope

| Milestone | Scope |
| --- | --- |
| **v1.0.0 MVP (Android First)** | Android 8.0+ (`minSdk 26`, `compileSdk 36`, `arm64-v8a` / `armeabi-v7a` / `x86_64`), offline vault setup, master password + Android Keystore biometric unlock, live TOTP/HOTP tokens, QR scan / Photo Picker QR decode / manual Base32 entry, encrypted `.sahayak` SAF export & Merge/Replace restore, AMOLED/Dynamic themes, F-Droid purity audit. |
| **v1.5 / v2.0 (Planned)** | Windows & Linux desktop packages reusing `sahayak-core` and `AdaptiveShell`, plus optional Bring-Your-Own-Storage (BYOS) encrypted sync powered by v1 UUIDv4 account IDs and `deleted_at` soft-delete tombstones. |

---

## 3. Core User Journeys (5 MVP Screens)

1. **Screen 1 — Vault Setup (`vault_setup_screen.dart`):**
   - First-launch flow allowing the user to create a new offline `.sahayak` vault with a master password (live strength meter, minimum length validation, confirmation field, explicit zero-knowledge no-recovery notice) or restore an existing encrypted `.sahayak` backup via Android SAF.
2. **Screen 2 — Lock Screen (`lock_screen.dart`):**
   - Master password unlock with persistent hardware-authenticated exponential backoff countdown (`30s` -> `2m` -> `15m`) after 5 consecutive failures.
   - Optional Class 3 `BiometricPrompt` unlock when enrolled, with clear recovery messaging (`key_invalidated` banner) if OS biometrics changed.
3. **Screen 3 — Vault Home (`vault_home_screen.dart`):**
   - Real-time grouped monospace OTP cards (`482 910` / `4829 1034`) with 30s (or custom period) `CustomPainter` countdown ring switching to `colorScheme.error` under `< 5s`.
   - Instant search by issuer/account name, tag filter chips, pinned account sorting, optional tap-to-reveal privacy mask (`••• •••`), tap-to-copy with Android 13+ `EXTRA_IS_SENSITIVE` and 30-second hash-guarded auto-clear, manual HOTP counter advance, and long-press edit/pin/soft-delete actions.
4. **Screen 4 — Add / Edit Account Modal (`account_editor_sheet.dart`):**
   - Three onboarding tabs: **Scan QR** (on-demand `flutter_zxing` camera), **Import QR Image** (zero-permission Android System Photo Picker), and **Manual Entry** (live Rust RFC 4648 Base32 validation, TOTP/HOTP, SHA-1/SHA-256/SHA-512, 6–8 digits, custom period/counter, tags).
   - Editing an existing account updates non-secret metadata only (issuer, account name, tags, pinned state); Base32 secrets never leave Rust.
5. **Screen 5 — Settings & Encrypted Backup (`settings_backup_screen.dart` & `restore_backup_wizard.dart`):**
   - Theme selector (System, Light, Dark, AMOLED True-Black), Material You Dynamic Color toggle, Privacy Mask toggle, compact density toggle, inactivity auto-lock timeout, and `FLAG_SECURE` screenshot protection toggle.
   - Biometric unlock enrollment/disable, master password rotation, master-password-confirmed SAF backup export (`sahayak-backup-YYYYMMDD-HHMM.sahayak`), and guided Merge/Replace restore wizard with per-conflict resolution.

---

## 4. Non-Functional & Compliance Requirements

- **F-Droid Purity:** Strictly zero `INTERNET`, `ACCESS_NETWORK_STATE`, `RECORD_AUDIO`, `READ_EXTERNAL_STORAGE`, `WRITE_EXTERNAL_STORAGE`, or `READ_MEDIA_IMAGES` permissions; zero GMS/Firebase/ML Kit classes in APK DEX bytecode.
- **Performance:** Unlock Argon2id (`64 MiB`, `t=3`, `p=1`) runs off the UI thread via async Rust FFI; OTP countdown updates remain smooth at 60fps without jank.
- **Accessibility:** Minimum `48x48dp` interactive targets, semantic screen-reader labels on cards/controls, verified zero-overflow layouts at `200%` system font scale, and 100% ARB string externalization (`lib/l10n/app_en.arb`).
