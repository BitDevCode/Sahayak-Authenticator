# Sahayak — System Architecture (`docs/Architecture.md`)

Sahayak enforces a strict four-layer separation isolating pure cryptography (`sahayak-core`), native FFI/JNI transport (`sahayak-bridge`), Android OS security primitives (`android/`), and reactive Material 3 UI (`lib/`).

---

## 1. Layered Component Topology

```text
+---------------------------------------------------------------------------+
| Layer 4: Flutter Presentation & Feature Modules (lib/)                    |
|   - Material 3 Theme, AdaptiveShell, GoRouter lock guards                 |
|   - Riverpod 3 explicit Notifier / AsyncNotifier (zero build_runner)      |
|   - VaultLifecycleObserver (auto-lock on paused & inactivity timeout)     |
|   - Feature-first Clean Architecture: domain/ -> data/ -> presentation/   |
+-------------------+-----------------------------------+-------------------+
                    |                                   |
  Zero-Secret Outbound FFI                       MethodChannel
  (flutter_rust_bridge ^2.13.0)                  (io.github.bitdevcode.sahayak/
  BridgeErrorDto -> sealed AppFailure             platform_security)
                    |                                   |
                    v                                   v
+--------------------------------------+  +---------------------------------+
| Layer 3: Thin Bridge (rust/bridge/)  |  | Layer 2B: Android Kotlin Bridge |
|   crate: sahayak-bridge              |  |   (android/app/src/main/kotlin) |
|   - api/{types.rs, vault_api.rs}     |  |   - MainActivity (FLAG_SECURE)  |
|   - runtime.rs (Mutex<VaultService>) |  |   - KeystoreBiometricManager    |
|   - jni_bio_bridge.rs (Android JNI) <+--+-> RustBioJni (direct JNI bio &  |
+-------------------+------------------+  |     BackoffMacManager handoff)  |
                    |                     |   - SensitiveClipboardManager   |
                    v                     |   - SafDocumentManager          |
+--------------------------------------+  +---------------------------------+
| Layer 1: Pure Rust Core (rust/core/) |
|   crate: sahayak-core                |
|   #![forbid(unsafe_code)]            |
|   Zero FFI / Zero JNI Dependencies   |
|   - crypto/ (Argon2id, HKDF, AEAD,   |
|              SHYK v1 envelope)       |
|   - otp/ (RFC 4226/6238, Base32)     |
|   - otpauth.rs (hardened parser)     |
|   - vault/ (session, backoff, merge) |
+--------------------------------------+
```

---

## 2. Crate & Module Responsibilities

### 2.1 `rust/core/` (`sahayak-core`, `rlib`)
- **Hard Invariant:** `#![forbid(unsafe_code)]`, `#![deny(clippy::all)]`, `unwrap_used = "deny"`, `expect_used = "deny"`, `panic = "deny"`.
- Zero dependency on Flutter, `flutter_rust_bridge`, or `jni`, ensuring standalone auditability and effortless reuse on Windows and Linux desktop targets.
- Owns `VaultService`, `UnlockedVault` (`ZeroizeOnDrop`), `BackoffIntegrityProvider` trait, `SHYK` v1 envelope parsing/sealing, RFC 4226/6238 OTP computation, and UUID/timestamp-aware `merge.rs`.

### 2.2 `rust/bridge/` (`sahayak-bridge`, `cdylib` / `staticlib` / `rlib`)
- Translates `sahayak_core::VaultError` into plain `BridgeErrorDto` + fieldless `BridgeErrorKind` so `flutter_rust_bridge_codegen` emits 100% pure Dart models without `freezed` or `build_runner`.
- Holds a process-wide synchronized `VaultService` and cached `Arc<dyn BackoffIntegrityProvider>` (`runtime.rs`).
- On Android (`#[cfg(target_os = "android")]`), `jni_bio_bridge.rs` caches `JavaVM` + a JNI `GlobalRef` to `BackoffMacManager` via `nativeInitAndroidRuntime` and executes biometric slot header reads, enrollment, and unlock directly with Kotlin so biometric keys/metadata never traverse Dart.

### 2.3 Android Kotlin Security Bridge (`android/app/src/main/kotlin/io/github/bitdevcode/sahayak/`)
- `MainActivity.kt`: Extends `FlutterFragmentActivity`, enforces `FLAG_SECURE` in `onCreate`, initializes `RustBioJni.initAndroidRuntime(backoffMacManager)`, and registers the `platform_security` `MethodChannel`.
- `KeystoreBiometricManager.kt`: Hardware-backed AES-256-GCM key generation with StrongBox-to-TEE fallback across both `KeyGenerator.generateKey()` and `Cipher.init()`, `BIOMETRIC_STRONG` Class 3 prompt gating, `KeyPermanentlyInvalidatedException` cleanup, and deterministic `Arrays.fill(0)` wiping.
- `BackoffMacManager.kt`: Non-exportable `HmacSHA256` key (`sahayak_backoff_mac_v1`), constant-time `MessageDigest.isEqual`, Keystore vault sentinels (`sahayak_vault_sentinel_<sha256>`), and hybrid monotonic clock snapshot (`BOOT_COUNT`, `elapsedRealtime`, wall epoch).
- `SensitiveClipboardManager.kt`: Sets Android 13+ `ClipDescription.EXTRA_IS_SENSITIVE = true`, retains only a SHA-256 digest of the copied OTP, and auto-clears after 30 seconds only if the clipboard hash still matches.
- `SafDocumentManager.kt`: Zero-storage-permission `CreateDocument`, `OpenDocument`, and `PickVisualMedia(ImageOnly)` with a strict `16 MiB` streaming read cap (`readStreamWithCap`).

### 2.4 Flutter Application Layer (`lib/`)
- **Feature-First Clean Architecture:** `vault_setup`, `auth_lock`, `vault_home`, `account_editor`, and `settings_backup`.
- **State Management:** Explicit Riverpod 3 `Notifier` and `AsyncNotifier` controllers (`flutter_riverpod ^3.5.0`) with `retry: (_, _) => null` at both the root `ProviderScope` and auth providers, plus `if (!ref.mounted) return;` after every async boundary.
- **Navigation & Lock Guard (`lib/app/router.dart`):** `GoRouter` (`^18.1.5`) redirects deterministically between `/setup`, `/lock`, `/vault`, and `/settings` based on `vaultSessionProvider` so locked states can never view unlocked routes.
- **Lifecycle Hardening (`lib/core/lifecycle/vault_lifecycle_observer.dart`):** `AppLifecycleState.paused` and inactivity timers call `lockAndPurgeUnlockedProviders`, locking Rust memory, clearing owned clipboard entries, and invalidating all unlocked Riverpod providers (`vaultHomeControllerProvider`, search query, selected tag, revealed account IDs, editor state).

---

## 3. Data Flow Invariants

1. **Outbound Zero-Secret FFI (`Rust -> Dart`):** Only `AccountSummaryDto`, `LiveOtpDto`, `VaultStatusDto`, `ParsedOtpUriPreviewDto`, `RestorePreviewDto`, and `BridgeErrorDto` cross into Dart.
2. **Inbound One-Way Secret Handoff (`Dart -> Rust`):** Master passwords, manual Base32 seeds, and scanned `otpauth://` URIs are cleared from Flutter controllers immediately on submit and moved into `Zeroizing<T>` inside Rust.
3. **Atomic Persistence:** Both `.sahayak` vaults and `backoff_state.json` write to a sibling `.tmp` file, call `sync_all()`, and atomically `rename()` into place so crashes never corrupt a vault.
