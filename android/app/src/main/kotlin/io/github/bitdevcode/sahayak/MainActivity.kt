package io.github.bitdevcode.sahayak

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.view.WindowManager
import androidx.activity.result.ActivityResultLauncher
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Main Flutter Android host activity enforcing Sahayak's Android platform security invariants:
 * - Extends `FlutterFragmentActivity` for `BiometricPrompt` and `ActivityResultContracts`.
 * - Enforces `FLAG_SECURE` unconditionally in `onCreate` to block screenshots, screen recording,
 *   and Recent Apps thumbnail leakage.
 * - Initializes the Rust Android runtime (`JavaVM` + `BackoffMacManager` global ref) before any
 *   vault FFI calls occur.
 * - Exposes a hardened `MethodChannel` (`io.github.bitdevcode.sahayak/platform_security`) with
 *   strict zero-secret boundary semantics.
 */
class MainActivity : FlutterFragmentActivity() {
    private lateinit var backoffMacManager: BackoffMacManager
    private lateinit var keystoreBiometricManager: KeystoreBiometricManager
    private lateinit var sensitiveClipboardManager: SensitiveClipboardManager
    private lateinit var safDocumentManager: SafDocumentManager
    private lateinit var cameraPermissionLauncher: ActivityResultLauncher<String>
    private var pendingCameraPermissionResult: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        // Block screenshots, screen recordings, and Recent Apps preview snapshots by default.
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)

        backoffMacManager = BackoffMacManager(applicationContext)
        keystoreBiometricManager = KeystoreBiometricManager(
            keystoreBackend = AndroidKeystoreCipherBackend(applicationContext),
            promptGateway = AndroidBiometricPromptGateway(this),
            rustBioBridge = RustBioJni,
        )
        sensitiveClipboardManager = SensitiveClipboardManager(
            clipboardAdapter = AndroidClipboardAdapter(applicationContext),
        )
        safDocumentManager = SafDocumentManager(activity = this)
        cameraPermissionLauncher = registerForActivityResult(
            ActivityResultContracts.RequestPermission(),
        ) { granted ->
            val pending = pendingCameraPermissionResult
            pendingCameraPermissionResult = null
            pending?.success(if (granted) "granted" else "denied")
        }

        val initStatus = RustBioJni.initAndroidRuntime(backoffMacManager)
        check(initStatus == RustBioJni.STATUS_OK) {
            "Failed to initialize Sahayak native Android runtime (status=$initStatus)"
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            PLATFORM_SECURITY_CHANNEL,
        ).setMethodCallHandler(::handleMethodCall)
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus && ::sensitiveClipboardManager.isInitialized) {
            sensitiveClipboardManager.onHostWindowFocusGained()
        }
    }

    override fun onDestroy() {
        if (::sensitiveClipboardManager.isInitialized) {
            sensitiveClipboardManager.dispose()
        }
        if (::safDocumentManager.isInitialized) {
            safDocumentManager.shutdown()
        }
        pendingCameraPermissionResult = null
        super.onDestroy()
    }

    private fun handleMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "setFlagSecure" -> handleSetFlagSecure(result)
            "copySensitiveOtp" -> handleCopySensitiveOtp(call, result)
            "clearSensitiveClipboard" -> {
                sensitiveClipboardManager.clearNowIfOwned()
                result.success(null)
            }
            "getBiometricCapability" -> {
                result.success(keystoreBiometricManager.getBiometricCapability().wireValue)
            }
            "enableBiometricUnlock" -> handleEnableBiometricUnlock(call, result)
            "unlockWithBiometrics" -> handleUnlockWithBiometrics(call, result)
            "deleteBiometricKey" -> handleDeleteBiometricKey(call, result)
            "captureActiveBiometricAliasForCleanup" ->
                handleCaptureActiveBiometricAliasForCleanup(call, result)
            "commitStaleBiometricCleanup" -> handleCommitStaleBiometricCleanup(call, result)
            "readActiveBiometricAlias" -> handleReadActiveBiometricAlias(call, result)
            "cleanupStaleBiometricAlias" -> handleCleanupStaleBiometricAlias(call, result)
            "exportBackupViaSaf" -> handleExportBackupViaSaf(call, result)
            "importBackupViaSaf" -> handleImportBackupViaSaf(result)
            "pickQrImageViaPhotoPicker" -> handlePickQrImageViaPhotoPicker(result)
            "requestCameraPermission" -> handleRequestCameraPermission(result)
            "openExternalUrl" -> handleOpenExternalUrl(call, result)
            "shareText" -> handleShareText(call, result)
            "getDeviceDiagnostics" -> handleGetDeviceDiagnostics(result)
            "getElapsedRealtimeMs" -> result.success(SystemClock.elapsedRealtime())
            else -> result.notImplemented()
        }
    }

    private fun handleRequestCameraPermission(result: MethodChannel.Result) {
        if (!packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA_ANY)) {
            result.success("unavailable")
            return
        }
        val granted = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.CAMERA,
        ) == PackageManager.PERMISSION_GRANTED
        if (granted) {
            result.success("granted")
            return
        }
        if (pendingCameraPermissionResult != null) {
            result.success("denied")
            return
        }
        pendingCameraPermissionResult = result
        try {
            cameraPermissionLauncher.launch(Manifest.permission.CAMERA)
        } catch (_: Exception) {
            pendingCameraPermissionResult = null
            result.success("denied")
        }
    }

    private fun handleOpenExternalUrl(call: MethodCall, result: MethodChannel.Result) {
        val url = call.argument<String>("url")
        if (!ExternalUrlValidator.isAllowedHttpsUrl(url)) {
            result.success(false)
            return
        }
        val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        try {
            startActivity(intent)
            result.success(true)
        } catch (_: ActivityNotFoundException) {
            result.success(false)
        } catch (_: SecurityException) {
            result.success(false)
        }
    }

    private fun handleShareText(call: MethodCall, result: MethodChannel.Result) {
        val text = call.argument<String>("text")
        val subject = call.argument<String>("subject") ?: ""
        if (text.isNullOrBlank()) {
            result.success(false)
            return
        }
        val sendIntent = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_TEXT, text)
            if (subject.isNotBlank()) {
                putExtra(Intent.EXTRA_SUBJECT, subject)
            }
        }
        val chooser = Intent.createChooser(sendIntent, subject.ifBlank { null }).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        try {
            startActivity(chooser)
            result.success(true)
        } catch (_: ActivityNotFoundException) {
            result.success(false)
        }
    }

    private fun handleGetDeviceDiagnostics(result: MethodChannel.Result) {
        val primaryAbi = Build.SUPPORTED_ABIS.firstOrNull() ?: "unknown"
        result.success(
            mapOf(
                "androidSdkInt" to Build.VERSION.SDK_INT,
                "primaryAbi" to primaryAbi,
            ),
        )
    }

    private fun handleSetFlagSecure(result: MethodChannel.Result) {
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        result.success(true)
    }

    private fun handleCopySensitiveOtp(call: MethodCall, result: MethodChannel.Result) {
        val code = call.argument<String>("code")
        if (code.isNullOrEmpty()) {
            result.error("invalid_input", "Verification code must not be empty", null)
            return
        }
        val label = call.argument<String>("label") ?: SensitiveClipboardManager.DEFAULT_CLIP_LABEL
        val clearAfterMs = call.argument<Number>("clearAfterMs")?.toLong()
            ?: SensitiveClipboardManager.DEFAULT_CLEAR_AFTER_MS
        sensitiveClipboardManager.copySensitiveOtp(
            code = code,
            label = label,
            clearAfterMs = clearAfterMs,
        )
        result.success(true)
    }

    private fun handleEnableBiometricUnlock(call: MethodCall, result: MethodChannel.Result) {
        val vaultPath = call.argument<String>("vaultPath")
        val nowUnixS = call.argument<Number>("nowUnixS")?.toLong()
        val promptTitle = call.argument<String>("promptTitle") ?: "Enable Biometric Unlock"
        val promptSubtitle = call.argument<String>("promptSubtitle")
            ?: "Authenticate to bind your vault to device biometrics"
        val negativeButtonText = call.argument<String>("negativeButtonText") ?: "Cancel"

        if (vaultPath.isNullOrBlank() || nowUnixS == null) {
            result.error("invalid_input", "vaultPath and nowUnixS are required", null)
            return
        }

        keystoreBiometricManager.enableBiometricUnlock(
            vaultPath = vaultPath,
            nowUnixS = nowUnixS,
            promptTitle = promptTitle,
            promptSubtitle = promptSubtitle,
            negativeButtonText = negativeButtonText,
        ) { outcome ->
            when (outcome) {
                is BiometricOperationResult.Success -> result.success(
                    mapOf(
                        "ok" to true,
                        "securityLevel" to outcome.securityLevel,
                    ),
                )
                is BiometricOperationResult.Failure -> result.error(
                    outcome.code,
                    outcome.message,
                    null,
                )
            }
        }
    }

    private fun handleUnlockWithBiometrics(call: MethodCall, result: MethodChannel.Result) {
        val vaultPath = call.argument<String>("vaultPath")
        val backoffPath = call.argument<String>("backoffPath")
        val promptTitle = call.argument<String>("promptTitle") ?: "Unlock Sahayak"
        val promptSubtitle = call.argument<String>("promptSubtitle")
            ?: "Authenticate to unlock your 2FA vault"
        val negativeButtonText = call.argument<String>("negativeButtonText") ?: "Use Master Password"

        if (vaultPath.isNullOrBlank() || backoffPath.isNullOrBlank()) {
            result.error("invalid_input", "vaultPath and backoffPath are required", null)
            return
        }

        keystoreBiometricManager.unlockWithBiometrics(
            vaultPath = vaultPath,
            backoffPath = backoffPath,
            promptTitle = promptTitle,
            promptSubtitle = promptSubtitle,
            negativeButtonText = negativeButtonText,
        ) { outcome ->
            when (outcome) {
                is BiometricOperationResult.Success -> result.success(true)
                is BiometricOperationResult.Failure -> result.error(
                    outcome.code,
                    outcome.message,
                    null,
                )
            }
        }
    }

    private fun handleDeleteBiometricKey(call: MethodCall, result: MethodChannel.Result) {
        val vaultPath = call.argument<String>("vaultPath")
        if (vaultPath.isNullOrBlank()) {
            result.error("invalid_input", "vaultPath is required", null)
            return
        }
        val deleted = keystoreBiometricManager.deleteBiometricKey(vaultPath)
        result.success(deleted)
    }

    private fun handleCaptureActiveBiometricAliasForCleanup(
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        val vaultPath = call.argument<String>("vaultPath")
        if (vaultPath.isNullOrBlank()) {
            result.error("invalid_input", "vaultPath is required", null)
            return
        }
        result.success(keystoreBiometricManager.captureActiveBiometricAliasForCleanup(vaultPath))
    }

    private fun handleCommitStaleBiometricCleanup(
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        val deleteCaptured = call.argument<Boolean>("deleteCaptured") ?: false
        result.success(keystoreBiometricManager.commitStaleBiometricCleanup(deleteCaptured))
    }

    private fun handleReadActiveBiometricAlias(call: MethodCall, result: MethodChannel.Result) {
        val vaultPath = call.argument<String>("vaultPath")
        if (vaultPath.isNullOrBlank()) {
            result.error("invalid_input", "vaultPath is required", null)
            return
        }
        result.success(keystoreBiometricManager.readActiveBiometricAlias(vaultPath))
    }

    private fun handleCleanupStaleBiometricAlias(call: MethodCall, result: MethodChannel.Result) {
        val keyAlias = call.argument<String>("keyAlias")
        if (keyAlias.isNullOrBlank()) {
            result.success(false)
            return
        }
        val deleted = keystoreBiometricManager.cleanupStaleAlias(keyAlias)
        result.success(deleted)
    }

    private fun handleExportBackupViaSaf(call: MethodCall, result: MethodChannel.Result) {
        val bytes = call.argument<ByteArray>("bytes")
        val suggestedFileName = call.argument<String>("suggestedFileName")
        if (bytes == null) {
            result.error("invalid_input", "Backup bytes are required", null)
            return
        }
        safDocumentManager.exportBackup(bytes, suggestedFileName) { outcome ->
            when (outcome) {
                is SafOperationResult.Success -> result.success(true)
                is SafOperationResult.Cancelled -> result.success(false)
                is SafOperationResult.Error -> result.error(outcome.code, outcome.message, null)
            }
        }
    }

    private fun handleImportBackupViaSaf(result: MethodChannel.Result) {
        safDocumentManager.importBackup { outcome ->
            when (outcome) {
                is SafOperationResult.Success -> result.success(outcome.value)
                is SafOperationResult.Cancelled -> result.success(null)
                is SafOperationResult.Error -> result.error(outcome.code, outcome.message, null)
            }
        }
    }

    private fun handlePickQrImageViaPhotoPicker(result: MethodChannel.Result) {
        safDocumentManager.pickQrImage { outcome ->
            when (outcome) {
                is SafOperationResult.Success -> result.success(outcome.value)
                is SafOperationResult.Cancelled -> result.success(null)
                is SafOperationResult.Error -> result.error(outcome.code, outcome.message, null)
            }
        }
    }

    companion object {
        const val PLATFORM_SECURITY_CHANNEL = "io.github.bitdevcode.sahayak/platform_security"
    }
}
