# Sahayak — Security, Style & Review Rules (`docs/rules.md`)

Every pull request and commit in Sahayak is audited against these enforceable rules.

---

## 1. Cryptographic & Memory Rules

- **Standard Primitives Only:** Use audited RustCrypto crates (`chacha20poly1305`, `argon2`, `hkdf`, `hmac`, `sha1`, `sha2`, `getrandom`, `zeroize`, `subtle`). Never invent ciphers, custom KDFs, or custom MAC constructions.
- **Mandatory Full Payload Re-Seal:** Any mutation to `VaultHeader` MUST generate a fresh 24-byte CSPRNG `payload_nonce` and re-encrypt the full inner vault JSON under the verbatim `AAD_payload`.
- **Zeroization:** Wrap all secret keys, passwords, DEKs, `bio_slot_secret`s, and decrypted JSON byte buffers in `Zeroizing<T>` / `ZeroizeOnDrop`. Wipe Kotlin secret `ByteArray`s via `Arrays.fill(buf, 0)` inside `finally`.
- **Constant-Time Equality:** Use `subtle::ConstantTimeEq` (Rust) and `MessageDigest.isEqual` (Kotlin) for all secret, magic, digest, and MAC comparisons.
- **Zero Secret Logging:** Never print, log, or embed plaintext Base32 seeds, master passwords, KEKs, DEKs, or `bio_slot_secret` in exceptions, `Debug` impls, or analytics. All secret structs in Rust must redact sensitive fields (`"[REDACTED]"`).

---

## 2. FFI & Android Platform Rules

- **Outbound Zero-Secret FFI (`Rust -> Dart`):** Never add secret fields (Base32 seeds, raw keys, biometric IVs/wrapped blobs) to `rust/bridge/src/api/types.rs`.
- **Inbound Controller Clearing:** Clear every Flutter `TextEditingController` holding a master password or manual Base32 secret immediately upon submission and dispose cleanly.
- **Least-Privilege Manifest:** Only `CAMERA` and `USE_BIOMETRIC` may be requested in `android/app/src/main/AndroidManifest.xml`. Explicitly maintain `tools:node="remove"` entries for `INTERNET`, `ACCESS_NETWORK_STATE`, `RECORD_AUDIO`, `READ_EXTERNAL_STORAGE`, `WRITE_EXTERNAL_STORAGE`, and `READ_MEDIA_IMAGES`.
- **Window & Backup Protection:** Keep `FLAG_SECURE` enabled by default in `MainActivity.onCreate`, `android:allowBackup="false"`, full domain exclusions in `backup_rules.xml` and `data_extraction_rules.xml`, and `dependenciesInfo { includeInApk = false; includeInBundle = false }`.
- **Conditional Release Signing:** Never commit keystores (`*.jks`, `*.keystore`), `android/key.properties`, or signing passwords. Leave `release` unsigned when signing environment variables/properties are absent so F-Droid can build cleanly from source.

---

## 3. Flutter, Dart & Riverpod Rules

- **Riverpod 3 Auth Safety:** Always keep `retry: (_, _) => null` on the root `ProviderScope` and auth/session providers; never allow automatic retries to increment failed password backoff counters.
- **Async Lifecycle Guards:** Check `if (!ref.mounted) return;` after every `await` in `Notifier`/`AsyncNotifier` methods, and `if (!mounted) return;` in `State` classes.
- **Zero Hardcoded UI Strings:** Every visible label, button, error message, tooltip, and semantic string MUST live in `lib/l10n/app_en.arb` and be read via `AppLocalizations.of(context)`.
- **Zero Hardcoded Widget Colors:** Never hardcode `Color(0xFF...)` inside feature widgets; bind strictly to `Theme.of(context).colorScheme` and `AppTheme`.
- **Strict 4px Spatial Grid & Accessibility:** Use `AppSpacing` constants exclusively, maintain `>= 48dp` interactive touch targets, and keep screens overflow-free at `200%` text scale.

---

## 4. Testing & Static Analysis Rules

- **Rust Core:** No `unwrap()`, `expect()`, or `panic!()` in non-test library code (`clippy::unwrap_used`, `clippy::expect_used`, `clippy::panic` are denied workspace-wide).
- **RFC & Security Regression Tests:** Every cryptographic change must pass official RFC 4226 Appendix D & RFC 6238 Appendix B test vectors, Year 2038+ tests, single-byte tamper tests, header re-seal tests, and backoff/merge suites.
- **Flutter & Kotlin Tests:** Keep unit and widget tests deterministic using in-memory fakes (`test/fakes/`) and pure JVM unit tests (`android/app/src/test/kotlin/`) with zero network or emulator dependencies.
