# Sahayak — Engineering & Agent Operating Guide (`docs/Agents.md`)

This document defines the engineering standards, verification gates, and operational boundaries for human contributors and AI coding agents working on Sahayak.

---

## 1. Non-Negotiable Engineering Benchmarks

1. **Zero Warning Policy:**
   - Rust: `cargo clippy --workspace --all-targets -- -D warnings`, `cargo test --workspace --all-targets`, `cargo audit`, `cargo fmt --all -- --check`, and `aarch64-linux-android` Clippy cross-check on `sahayak-bridge`.
   - Flutter: `flutter analyze --fatal-infos`, `flutter test --reporter expanded`, and `dart format --output=none --set-exit-if-changed` across all hand-written Dart sources and tests.
   - Android Kotlin: `./gradlew :app:testDebugUnitTest` passing with zero errors.
   - Release APK Purity: `.github/workflows/android-fdroid-audit.yml` passing `aapt2` permission allowlist, `minSdkVersion == 26`, `android:allowBackup == false`, `libsahayak_bridge.so` packaging, and `dexdump` zero-proprietary-SDK verification.
2. **Production Code Only:** Never emit `TODO` stubs, placeholder cryptography, hardcoded test secrets, or dead-end UI affordances.
3. **Architecture Before Code:** Document any schema, cryptographic, FFI, or permission change in `docs/memory.md` (as a new ADR) and `CRYPTOGRAPHY.md` / `SECURITY.md` before modifying implementation code.

---

## 2. Locked Technology & Supply-Chain Boundaries

- **License:** `GPL-3.0-only` (100% OSI-approved FOSS).
- **F-Droid Purity:** Never introduce Google Play Services (`com.google.android.gms.*`), Firebase, Google ML Kit, Sentry/Crashlytics/Mixpanel telemetry, or commercial UI libraries.
- **No `build_runner` Drift:** Do not add `riverpod_generator`, `freezed`, or `build_runner`. Keep Riverpod 3 providers explicit (`Notifier` / `AsyncNotifier`) and FRB errors plain (`BridgeErrorDto` + fieldless `BridgeErrorKind`).
- **Rust Unsafe Boundary:** `sahayak-core` must strictly retain `#![forbid(unsafe_code)]`. `unsafe` is permitted only inside `rust/bridge/src/jni_bio_bridge.rs` for JNI entrypoints with explicit `// SAFETY:` justifications.

---

## 3. Code Generation & Formatting Workflow

Whenever `rust/bridge/src/api/` or `lib/l10n/app_en.arb` changes:
1. Run `flutter pub get` (ensures `.dart_tool/package_config.json` exists for consistent Dart language version and formatter rules).
2. Run `flutter_rust_bridge_codegen generate` (defined by `flutter_rust_bridge.yaml`).
3. Run `flutter gen-l10n` (defined by `l10n.yaml`).
4. Run `cargo fmt --all` in `rust/` and `dart format` across non-generated `lib/` paths and `test/` (or trigger the manual `Auto-Format Rust & Dart` GitHub Action).
5. Never hand-edit generated files under `lib/core/ffi/frb_generated*`, `lib/core/ffi/api/`, `lib/l10n/generated/`, or `rust/bridge/src/frb_generated.rs`.

---

## 4. Verification Gates Summary

| Gate | Workflow File | Scope |
| --- | --- | --- |
| **Gate 1 & 2 (Rust)** | `.github/workflows/rust-ci.yml` | Workspace Clippy (`-D warnings`), Android NDK `aarch64-linux-android` JNI cross-check, RFC/tamper/backoff/bridge tests, `cargo audit`, `cargo fmt`. |
| **Gate 3 (Flutter & Kotlin)** | `.github/workflows/flutter-ci.yml` | FRB codegen, ARB l10n, `flutter analyze --fatal-infos`, unit & widget tests (including 2.0x text scale), `dart format`, and `:app:testDebugUnitTest`. |
| **Gate 4 (Release & F-Droid)** | `.github/workflows/android-fdroid-audit.yml` | 3-ABI `cargo-ndk` release build, `flutter build apk --release --split-per-abi`, `aapt2` permission/minSdk/backup audit, `dexdump` proprietary-SDK audit, `SHA256SUMS.txt`. |
