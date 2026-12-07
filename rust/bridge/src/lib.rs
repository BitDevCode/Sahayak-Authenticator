#![deny(unsafe_code)]

//! `sahayak-bridge`: Thin `flutter_rust_bridge` and Android JNI adapter crate
//! wrapping pure `sahayak-core`.
//!
//! Security invariants:
//! - Outbound (`Rust -> Dart`) DTOs never expose Base32 seeds, master passwords,
//!   KEKs, DEKs, `bio_slot_secret`, or biometric slot header metadata.
//! - `unsafe` is denied crate-wide and permitted strictly inside `jni_bio_bridge`
//!   for Android JNI boundary calls with explicit `// SAFETY:` documentation.

pub mod api;
#[cfg(target_os = "android")]
pub mod jni_bio_bridge;
pub mod runtime;

#[rustfmt::skip]
#[cfg(feature = "frb-generated")]
#[allow(unsafe_code, clippy::all, clippy::pedantic)]
mod frb_generated;

pub use sahayak_core::VaultError;
