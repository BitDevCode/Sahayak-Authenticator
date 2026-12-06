use std::sync::{Arc, Mutex, OnceLock, RwLock};

use sahayak_core::VaultError;
use sahayak_core::vault::VaultService;
use sahayak_core::vault::backoff::BackoffIntegrityProvider;

static VAULT_SERVICE: OnceLock<Mutex<VaultService>> = OnceLock::new();
static BACKOFF_PROVIDER: OnceLock<RwLock<Option<Arc<dyn BackoffIntegrityProvider>>>> =
    OnceLock::new();

fn vault_service_mutex() -> &'static Mutex<VaultService> {
    VAULT_SERVICE.get_or_init(|| Mutex::new(VaultService::new()))
}

fn backoff_provider_lock() -> &'static RwLock<Option<Arc<dyn BackoffIntegrityProvider>>> {
    BACKOFF_PROVIDER.get_or_init(|| RwLock::new(None))
}

/// Installs the platform `BackoffIntegrityProvider` (Android Keystore JNI in production,
/// or a deterministic mock in host integration tests).
pub fn install_backoff_integrity_provider(
    provider: Arc<dyn BackoffIntegrityProvider>,
) -> Result<(), VaultError> {
    let mut guard =
        backoff_provider_lock()
            .write()
            .map_err(|_| VaultError::BackoffIntegrityError {
                message: "backoff integrity provider lock poisoned".to_owned(),
            })?;
    *guard = Some(provider);
    Ok(())
}

/// Clears any registered `BackoffIntegrityProvider` (used in tests and teardown).
pub fn clear_backoff_integrity_provider() -> Result<(), VaultError> {
    let mut guard =
        backoff_provider_lock()
            .write()
            .map_err(|_| VaultError::BackoffIntegrityError {
                message: "backoff integrity provider lock poisoned".to_owned(),
            })?;
    *guard = None;
    Ok(())
}

/// Returns the registered `BackoffIntegrityProvider` or an initialization error.
pub fn get_backoff_integrity_provider() -> Result<Arc<dyn BackoffIntegrityProvider>, VaultError> {
    let guard = backoff_provider_lock()
        .read()
        .map_err(|_| VaultError::BackoffIntegrityError {
            message: "backoff integrity provider lock poisoned".to_owned(),
        })?;
    guard
        .as_ref()
        .cloned()
        .ok_or_else(|| VaultError::BackoffIntegrityError {
            message: "platform BackoffIntegrityProvider has not been initialized".to_owned(),
        })
}

/// Executes `op` against the process-wide `VaultService` mutex.
pub fn with_vault_service<T, F>(op: F) -> Result<T, VaultError>
where
    F: FnOnce(&mut VaultService) -> Result<T, VaultError>,
{
    let mut guard = vault_service_mutex()
        .lock()
        .map_err(|_| VaultError::CryptoError {
            message: "vault service mutex poisoned".to_owned(),
        })?;
    op(&mut guard)
}
