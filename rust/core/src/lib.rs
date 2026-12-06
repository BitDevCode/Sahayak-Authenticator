#![forbid(unsafe_code)]

//! `sahayak-core`: Pure Rust cryptographic, OTP, URI parsing, vault envelope,
//! merge, and backoff engine for Sahayak.
//!
//! This crate intentionally has zero UI, FFI (`flutter_rust_bridge`), or Android
//! (`jni`) dependencies so it can be audited, tested, and cross-compiled cleanly
//! for Android, Windows, and Linux.

pub mod crypto;
pub mod error;
pub mod otp;
pub mod otpauth;
pub mod vault;

pub use error::VaultError;
