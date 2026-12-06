#![allow(clippy::needless_pass_by_value)]

use core::fmt;
use std::path::Path;
use std::sync::Arc;

use jni::objects::{GlobalRef, JByteArray, JClass, JLongArray, JObject, JString, JValue};
use jni::sys::{jint, jlong, jobject};
use jni::{JNIEnv, JavaVM};
use sahayak_core::VaultError;
use sahayak_core::crypto::KEY_LEN;
use sahayak_core::vault::VaultService;
use sahayak_core::vault::backoff::{BackoffIntegrityProvider, ClockSnapshot};
use zeroize::Zeroizing;

use crate::runtime::{
    get_backoff_integrity_provider, install_backoff_integrity_provider, with_vault_service,
};

/// JNI status codes mirrored identically in `io.github.bitdevcode.sahayak.RustBioJni`.
pub const JNI_STATUS_OK: jint = 0;
pub const JNI_STATUS_VAULT_LOCKED: jint = 1;
pub const JNI_STATUS_LOCKED_OUT: jint = 2;
pub const JNI_STATUS_AUTH_FAILED: jint = 3;
pub const JNI_STATUS_BIOMETRIC_UNAVAILABLE: jint = 4;
pub const JNI_STATUS_INVALID_INPUT: jint = 5;
pub const JNI_STATUS_NOT_INITIALIZED: jint = 6;
pub const JNI_STATUS_INTERNAL_ERROR: jint = 7;

const BIO_HEADER_CLASS: &str = "io/github/bitdevcode/sahayak/BiometricSlotHeaderJni";
const BIO_HEADER_CTOR_SIG: &str = "(Ljava/lang/String;Ljava/lang/String;[B[B)V";

/// Android implementation of `BackoffIntegrityProvider` backed by a cached `JavaVM`
/// and a JNI `GlobalRef` to `io.github.bitdevcode.sahayak.BackoffMacManager`.
struct AndroidBackoffIntegrityProvider {
    vm: JavaVM,
    backoff_manager: GlobalRef,
}

impl fmt::Debug for AndroidBackoffIntegrityProvider {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("AndroidBackoffIntegrityProvider")
            .field("backoff_manager", &"[JNI GlobalRef]")
            .finish_non_exhaustive()
    }
}

impl BackoffIntegrityProvider for AndroidBackoffIntegrityProvider {
    fn clock_snapshot(&self) -> Result<ClockSnapshot, VaultError> {
        let mut env = self
            .vm
            .attach_current_thread()
            .map_err(|err| jni_backoff_err("attach_current_thread", &err))?;

        let raw = env
            .call_method(
                self.backoff_manager.as_obj(),
                "getClockSnapshot",
                "()[J",
                &[],
            )
            .map_err(|err| jni_backoff_err("getClockSnapshot", &err))?
            .l()
            .map_err(|err| jni_backoff_err("getClockSnapshot.l", &err))?;

        let long_arr = JLongArray::from(raw);
        let mut buf = [0_i64; 3];
        env.get_long_array_region(&long_arr, 0, &mut buf)
            .map_err(|err| jni_backoff_err("get_long_array_region", &err))?;

        let boot_count = u64::try_from(buf[0]).map_err(|_| VaultError::BackoffIntegrityError {
            message: "Android boot_count returned negative value".to_owned(),
        })?;
        let elapsed_realtime_ms =
            u64::try_from(buf[1]).map_err(|_| VaultError::BackoffIntegrityError {
                message: "Android elapsed_realtime_ms returned negative value".to_owned(),
            })?;
        let wall_epoch_s = buf[2];

        Ok(ClockSnapshot {
            boot_count,
            elapsed_realtime_ms,
            wall_epoch_s,
        })
    }

    fn compute_mac(&self, payload: &[u8]) -> Result<[u8; 32], VaultError> {
        let mut env = self
            .vm
            .attach_current_thread()
            .map_err(|err| jni_backoff_err("attach_current_thread", &err))?;

        let j_payload = env
            .byte_array_from_slice(payload)
            .map_err(|err| jni_backoff_err("byte_array_from_slice", &err))?;

        let raw = env
            .call_method(
                self.backoff_manager.as_obj(),
                "computeMac",
                "([B)[B",
                &[JValue::Object(&j_payload)],
            )
            .map_err(|err| jni_backoff_err("computeMac", &err))?
            .l()
            .map_err(|err| jni_backoff_err("computeMac.l", &err))?;

        let j_mac = JByteArray::from(raw);
        let mac_vec = env
            .convert_byte_array(&j_mac)
            .map_err(|err| jni_backoff_err("convert_byte_array", &err))?;

        mac_vec
            .try_into()
            .map_err(|_| VaultError::BackoffIntegrityError {
                message: "Android Keystore HmacSHA256 returned unexpected MAC length".to_owned(),
            })
    }

    fn verify_mac(&self, payload: &[u8], expected_mac: &[u8; 32]) -> Result<bool, VaultError> {
        let mut env = self
            .vm
            .attach_current_thread()
            .map_err(|err| jni_backoff_err("attach_current_thread", &err))?;

        let j_payload = env
            .byte_array_from_slice(payload)
            .map_err(|err| jni_backoff_err("byte_array_from_slice(payload)", &err))?;
        let j_expected = env
            .byte_array_from_slice(expected_mac)
            .map_err(|err| jni_backoff_err("byte_array_from_slice(mac)", &err))?;

        env.call_method(
            self.backoff_manager.as_obj(),
            "verifyMac",
            "([B[B)Z",
            &[JValue::Object(&j_payload), JValue::Object(&j_expected)],
        )
        .map_err(|err| jni_backoff_err("verifyMac", &err))?
        .z()
        .map_err(|err| jni_backoff_err("verifyMac.z", &err))
    }

    fn has_vault_sentinel(&self, vault_id: &str) -> Result<bool, VaultError> {
        let mut env = self
            .vm
            .attach_current_thread()
            .map_err(|err| jni_backoff_err("attach_current_thread", &err))?;

        let j_vault_id = env
            .new_string(vault_id)
            .map_err(|err| jni_backoff_err("new_string", &err))?;

        env.call_method(
            self.backoff_manager.as_obj(),
            "hasVaultSentinel",
            "(Ljava/lang/String;)Z",
            &[JValue::Object(&j_vault_id)],
        )
        .map_err(|err| jni_backoff_err("hasVaultSentinel", &err))?
        .z()
        .map_err(|err| jni_backoff_err("hasVaultSentinel.z", &err))
    }

    fn register_vault_sentinel(&self, vault_id: &str) -> Result<(), VaultError> {
        let mut env = self
            .vm
            .attach_current_thread()
            .map_err(|err| jni_backoff_err("attach_current_thread", &err))?;

        let j_vault_id = env
            .new_string(vault_id)
            .map_err(|err| jni_backoff_err("new_string", &err))?;

        env.call_method(
            self.backoff_manager.as_obj(),
            "registerVaultSentinel",
            "(Ljava/lang/String;)V",
            &[JValue::Object(&j_vault_id)],
        )
        .map_err(|err| jni_backoff_err("registerVaultSentinel", &err))?
        .v()
        .map_err(|err| jni_backoff_err("registerVaultSentinel.v", &err))
    }
}

/// Caches the Android `JavaVM` and a `GlobalRef` to `BackoffMacManager` at app startup
/// so Rust FRB worker threads can invoke Android Keystore `HmacSHA256` and monotonic clocks.
#[allow(unsafe_code, non_snake_case)]
// SAFETY: Exported symbol matches `io.github.bitdevcode.sahayak.RustBioJni.nativeInitAndroidRuntime`
// using standard JNI ABI and safe `jni` crate wrappers without raw pointer dereferencing.
#[unsafe(no_mangle)]
pub extern "system" fn Java_io_github_bitdevcode_sahayak_RustBioJni_nativeInitAndroidRuntime<
    'local,
>(
    env: JNIEnv<'local>,
    _class: JClass<'local>,
    backoff_manager: JObject<'local>,
) -> jint {
    if backoff_manager.is_null() {
        return JNI_STATUS_INVALID_INPUT;
    }

    let Ok(vm) = env.get_java_vm() else {
        return JNI_STATUS_INTERNAL_ERROR;
    };
    let Ok(global_ref) = env.new_global_ref(backoff_manager) else {
        return JNI_STATUS_INTERNAL_ERROR;
    };

    let provider = Arc::new(AndroidBackoffIntegrityProvider {
        vm,
        backoff_manager: global_ref,
    });
    match install_backoff_integrity_provider(provider) {
        Ok(()) => JNI_STATUS_OK,
        Err(_) => JNI_STATUS_INTERNAL_ERROR,
    }
}

/// Reads biometric slot header metadata directly from the `.sahayak` envelope into Kotlin
/// (`BiometricSlotHeaderJni`), keeping biometric metadata completely out of Dart memory.
#[allow(unsafe_code, non_snake_case)]
// SAFETY: Exported symbol matches `io.github.bitdevcode.sahayak.RustBioJni.nativeReadBiometricSlotHeader`
// using standard JNI ABI; returns a valid local `jobject` or null `JObject::null().into_raw()`.
#[unsafe(no_mangle)]
pub extern "system" fn Java_io_github_bitdevcode_sahayak_RustBioJni_nativeReadBiometricSlotHeader<
    'local,
>(
    mut env: JNIEnv<'local>,
    _class: JClass<'local>,
    vault_path: JString<'local>,
) -> jobject {
    let Ok(path_java_str) = env.get_string(&vault_path) else {
        return JObject::null().into_raw();
    };
    let path_str = String::from(path_java_str);

    let Ok(Some(header)) = VaultService::read_biometric_slot_header(Path::new(&path_str)) else {
        return JObject::null().into_raw();
    };

    let Ok(cls) = env.find_class(BIO_HEADER_CLASS) else {
        return JObject::null().into_raw();
    };
    let Ok(j_alias) = env.new_string(&header.key_alias) else {
        return JObject::null().into_raw();
    };
    let Ok(j_sec_level) = env.new_string(&header.security_level) else {
        return JObject::null().into_raw();
    };
    let Ok(j_iv) = env.byte_array_from_slice(&header.iv_bytes) else {
        return JObject::null().into_raw();
    };
    let Ok(j_wrapped) = env.byte_array_from_slice(&header.wrapped_bio_secret_bytes) else {
        return JObject::null().into_raw();
    };

    let Ok(obj) = env.new_object(
        cls,
        BIO_HEADER_CTOR_SIG,
        &[
            JValue::Object(&j_alias),
            JValue::Object(&j_sec_level),
            JValue::Object(&j_iv),
            JValue::Object(&j_wrapped),
        ],
    ) else {
        return JObject::null().into_raw();
    };

    obj.into_raw()
}

/// Enrolls or replaces the biometric slot on an unlocked vault, immediately re-sealing the
/// vault payload with a fresh 24-byte `payload_nonce` under the updated `AAD_payload`, and
/// zeroizes all native secret buffers before returning.
#[allow(unsafe_code, non_snake_case, clippy::too_many_arguments)]
// SAFETY: Exported symbol matches `io.github.bitdevcode.sahayak.RustBioJni.nativeEnrollBiometricSlot`
// using standard JNI ABI and safe `jni` crate wrappers; sensitive bytes are moved into `Zeroizing`.
#[unsafe(no_mangle)]
pub extern "system" fn Java_io_github_bitdevcode_sahayak_RustBioJni_nativeEnrollBiometricSlot<
    'local,
>(
    mut env: JNIEnv<'local>,
    _class: JClass<'local>,
    vault_path: JString<'local>,
    key_alias: JString<'local>,
    security_level: JString<'local>,
    iv_bytes: JByteArray<'local>,
    wrapped_bio_secret_bytes: JByteArray<'local>,
    plaintext_bio_secret_bytes: JByteArray<'local>,
    now_unix_s: jlong,
) -> jint {
    let Ok(path_str) = env.get_string(&vault_path).map(String::from) else {
        return JNI_STATUS_INVALID_INPUT;
    };
    let Ok(alias_str) = env.get_string(&key_alias).map(String::from) else {
        return JNI_STATUS_INVALID_INPUT;
    };
    let Ok(sec_level_str) = env.get_string(&security_level).map(String::from) else {
        return JNI_STATUS_INVALID_INPUT;
    };
    let Ok(iv_vec) = env.convert_byte_array(&iv_bytes) else {
        return JNI_STATUS_INVALID_INPUT;
    };
    let Ok(wrapped_vec) = env.convert_byte_array(&wrapped_bio_secret_bytes) else {
        return JNI_STATUS_INVALID_INPUT;
    };
    let Ok(secret_vec) = env
        .convert_byte_array(&plaintext_bio_secret_bytes)
        .map(Zeroizing::new)
    else {
        return JNI_STATUS_INVALID_INPUT;
    };

    let Ok(secret_arr): Result<[u8; KEY_LEN], _> = secret_vec.as_slice().try_into() else {
        return JNI_STATUS_INVALID_INPUT;
    };
    let bio_secret = Zeroizing::new(secret_arr);

    let result = with_vault_service(|svc| {
        svc.enroll_biometric_slot(
            Path::new(&path_str),
            alias_str,
            sec_level_str,
            &iv_vec,
            &wrapped_vec,
            &bio_secret,
            now_unix_s,
        )
    });

    map_vault_result_to_jni_status(result)
}

/// Unlocks an existing `.sahayak` vault using a Keystore-unwrapped 32-byte `bio_slot_secret`
/// handed directly from Kotlin to Rust without ever entering Dart memory.
#[allow(unsafe_code, non_snake_case)]
// SAFETY: Exported symbol matches `io.github.bitdevcode.sahayak.RustBioJni.nativeUnlockWithBiometricSecret`
// using standard JNI ABI and safe `jni` crate wrappers; secret bytes are zeroized on drop.
#[unsafe(no_mangle)]
pub extern "system" fn Java_io_github_bitdevcode_sahayak_RustBioJni_nativeUnlockWithBiometricSecret<
    'local,
>(
    mut env: JNIEnv<'local>,
    _class: JClass<'local>,
    vault_path: JString<'local>,
    backoff_path: JString<'local>,
    plaintext_bio_secret_bytes: JByteArray<'local>,
) -> jint {
    let Ok(path_str) = env.get_string(&vault_path).map(String::from) else {
        return JNI_STATUS_INVALID_INPUT;
    };
    let Ok(backoff_str) = env.get_string(&backoff_path).map(String::from) else {
        return JNI_STATUS_INVALID_INPUT;
    };
    let Ok(secret_vec) = env
        .convert_byte_array(&plaintext_bio_secret_bytes)
        .map(Zeroizing::new)
    else {
        return JNI_STATUS_INVALID_INPUT;
    };

    let Ok(secret_arr): Result<[u8; KEY_LEN], _> = secret_vec.as_slice().try_into() else {
        return JNI_STATUS_INVALID_INPUT;
    };
    let bio_secret = Zeroizing::new(secret_arr);

    let Ok(integrity) = get_backoff_integrity_provider() else {
        return JNI_STATUS_NOT_INITIALIZED;
    };

    let result = with_vault_service(|svc| {
        svc.unlock_vault_with_biometric_secret(
            Path::new(&path_str),
            Path::new(&backoff_str),
            &bio_secret,
            integrity.as_ref(),
        )
    });

    map_vault_result_to_jni_status(result.map(|_| ()))
}

fn map_vault_result_to_jni_status(result: Result<(), VaultError>) -> jint {
    match result {
        Ok(()) => JNI_STATUS_OK,
        Err(VaultError::VaultLocked) => JNI_STATUS_VAULT_LOCKED,
        Err(VaultError::LockedOut { .. }) => JNI_STATUS_LOCKED_OUT,
        Err(VaultError::AuthenticationFailed { .. } | VaultError::IntegrityCheckFailed) => {
            JNI_STATUS_AUTH_FAILED
        }
        Err(VaultError::BiometricSlotUnavailable) => JNI_STATUS_BIOMETRIC_UNAVAILABLE,
        Err(VaultError::InvalidAccountParameters { .. }) => JNI_STATUS_INVALID_INPUT,
        Err(_) => JNI_STATUS_INTERNAL_ERROR,
    }
}

fn jni_backoff_err(context: &str, err: &jni::errors::Error) -> VaultError {
    VaultError::BackoffIntegrityError {
        message: format!("JNI {context} failed: {err}"),
    }
}
