package io.github.bitdevcode.sahayak

import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.fragment.app.FragmentActivity
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.text.SimpleDateFormat
import java.util.Arrays
import java.util.Date
import java.util.Locale
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * Outcome returned from SAF backup export/import and zero-permission Photo Picker operations.
 */
sealed class SafOperationResult<out T> {
    data class Success<T>(val value: T) : SafOperationResult<T>()

    data object Cancelled : SafOperationResult<Nothing>()

    data class Error(
        val code: String,
        val message: String,
    ) : SafOperationResult<Nothing>()
}

/**
 * Zero-storage-permission document & media bridge built exclusively on Android Storage Access
 * Framework (SAF) and the Android System Photo Picker (`PickVisualMedia`).
 *
 * Security & privacy invariants:
 * - Zero `READ_EXTERNAL_STORAGE`, `WRITE_EXTERNAL_STORAGE`, or `READ_MEDIA_IMAGES` permissions.
 * - Enforces a hard `16 MiB` streaming read cap (`MAX_IMPORT_BYTES`) on both `.sahayak` backup
 *   imports and QR image selections to prevent OOM DoS attacks.
 * - Never writes QR images or imported backup payloads to unencrypted temporary cache files.
 */
class SafDocumentManager internal constructor(
    private val openOutputStream: (Uri) -> OutputStream?,
    private val openInputStream: (Uri) -> InputStream?,
    private val ioExecutor: ExecutorService,
    private val postToMain: (Runnable) -> Unit,
    registerCreateDocument: ((Uri?) -> Unit) -> (String) -> Unit,
    registerOpenDocument: ((Uri?) -> Unit) -> (Array<String>) -> Unit,
    registerPhotoPicker: ((Uri?) -> Unit) -> (PickVisualMediaRequest) -> Unit,
) {
    constructor(
        activity: FragmentActivity,
        ioExecutor: ExecutorService = Executors.newSingleThreadExecutor(),
    ) : this(
        openOutputStream = { uri -> activity.contentResolver.openOutputStream(uri, "wt") },
        openInputStream = { uri -> activity.contentResolver.openInputStream(uri) },
        ioExecutor = ioExecutor,
        postToMain = createMainThreadPoster(),
        registerCreateDocument = { onResult ->
            val launcher = activity.registerForActivityResult(
                ActivityResultContracts.CreateDocument(BACKUP_MIME_TYPE),
            ) { uri: Uri? ->
                onResult(uri)
            }
            val launch: (String) -> Unit = { fileName -> launcher.launch(fileName) }
            launch
        },
        registerOpenDocument = { onResult ->
            val launcher = activity.registerForActivityResult(
                ActivityResultContracts.OpenDocument(),
            ) { uri: Uri? ->
                onResult(uri)
            }
            val launch: (Array<String>) -> Unit = { mimeTypes -> launcher.launch(mimeTypes) }
            launch
        },
        registerPhotoPicker = { onResult ->
            val launcher = activity.registerForActivityResult(
                ActivityResultContracts.PickVisualMedia(),
            ) { uri: Uri? ->
                onResult(uri)
            }
            val launch: (PickVisualMediaRequest) -> Unit = { request -> launcher.launch(request) }
            launch
        },
    )

    private var pendingExportBytes: ByteArray? = null
    private var pendingExportCallback: ((SafOperationResult<Boolean>) -> Unit)? = null
    private var pendingImportCallback: ((SafOperationResult<ByteArray>) -> Unit)? = null
    private var pendingQrImageCallback: ((SafOperationResult<ByteArray>) -> Unit)? = null

    private val launchCreateDocument: (String) -> Unit =
        registerCreateDocument(::handleCreateDocumentResult)

    private val launchOpenDocument: (Array<String>) -> Unit =
        registerOpenDocument(::handleOpenDocumentResult)

    private val launchPhotoPicker: (PickVisualMediaRequest) -> Unit =
        registerPhotoPicker(::handlePhotoPickerResult)

    /**
     * Launches SAF `ACTION_CREATE_DOCUMENT` defaulting to `sahayak-backup-YYYYMMDD-HHMM.sahayak`
     * and streams `backupBytes` directly to the user-selected URI.
     */
    fun exportBackup(
        backupBytes: ByteArray,
        suggestedFileName: String? = null,
        onComplete: (SafOperationResult<Boolean>) -> Unit,
    ) {
        if (pendingExportCallback != null) {
            onComplete(
                SafOperationResult.Error(
                    code = CODE_OPERATION_IN_PROGRESS,
                    message = "A backup export operation is already in progress",
                ),
            )
            return
        }
        if (backupBytes.isEmpty()) {
            onComplete(
                SafOperationResult.Error(
                    code = CODE_INVALID_INPUT,
                    message = "Backup payload is empty",
                ),
            )
            return
        }
        if (backupBytes.size > MAX_IMPORT_BYTES) {
            onComplete(
                SafOperationResult.Error(
                    code = CODE_FILE_TOO_LARGE,
                    message = "Backup payload exceeds maximum 16 MiB size limit",
                ),
            )
            return
        }

        pendingExportBytes = backupBytes.copyOf()
        pendingExportCallback = onComplete
        val fileName = sanitizeBackupFileName(suggestedFileName)
        try {
            launchCreateDocument(fileName)
        } catch (_: Exception) {
            pendingExportBytes?.let { Arrays.fill(it, 0.toByte()) }
            pendingExportBytes = null
            pendingExportCallback = null
            onComplete(
                SafOperationResult.Error(
                    code = CODE_IO_ERROR,
                    message = MSG_PICKER_UNAVAILABLE,
                ),
            )
        }
    }

    /**
     * Launches SAF `ACTION_OPEN_DOCUMENT` (all MIME types) and reads up to `16 MiB` into memory.
     */
    fun importBackup(onComplete: (SafOperationResult<ByteArray>) -> Unit) {
        if (pendingImportCallback != null) {
            onComplete(
                SafOperationResult.Error(
                    code = CODE_OPERATION_IN_PROGRESS,
                    message = "A backup import operation is already in progress",
                ),
            )
            return
        }
        pendingImportCallback = onComplete
        try {
            launchOpenDocument(arrayOf("*/*"))
        } catch (_: Exception) {
            pendingImportCallback = null
            onComplete(
                SafOperationResult.Error(
                    code = CODE_IO_ERROR,
                    message = MSG_PICKER_UNAVAILABLE,
                ),
            )
        }
    }

    /**
     * Launches Android's zero-permission System Photo Picker (`ImageOnly`) and returns bounded
     * image bytes in memory for offline QR decoding via `flutter_zxing`.
     */
    fun pickQrImage(onComplete: (SafOperationResult<ByteArray>) -> Unit) {
        if (pendingQrImageCallback != null) {
            onComplete(
                SafOperationResult.Error(
                    code = CODE_OPERATION_IN_PROGRESS,
                    message = "A QR image selection is already in progress",
                ),
            )
            return
        }
        pendingQrImageCallback = onComplete
        try {
            launchPhotoPicker(
                PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly),
            )
        } catch (_: Exception) {
            pendingQrImageCallback = null
            onComplete(
                SafOperationResult.Error(
                    code = CODE_IO_ERROR,
                    message = MSG_PICKER_UNAVAILABLE,
                ),
            )
        }
    }

    fun shutdown() {
        pendingExportBytes?.let { Arrays.fill(it, 0.toByte()) }
        pendingExportBytes = null
        pendingExportCallback = null
        pendingImportCallback = null
        pendingQrImageCallback = null
        ioExecutor.shutdown()
    }

    private fun handleCreateDocumentResult(uri: Uri?) {
        val bytes = pendingExportBytes
        val callback = pendingExportCallback
        pendingExportBytes = null
        pendingExportCallback = null

        if (callback == null) {
            bytes?.let { Arrays.fill(it, 0.toByte()) }
            return
        }
        if (uri == null || bytes == null) {
            bytes?.let { Arrays.fill(it, 0.toByte()) }
            callback(SafOperationResult.Cancelled)
            return
        }

        ioExecutor.execute {
            val result = try {
                val stream = openOutputStream(uri)
                if (stream == null) {
                    SafOperationResult.Error(
                        code = CODE_IO_ERROR,
                        message = "Unable to open selected backup destination",
                    )
                } else {
                    stream.use { output ->
                        output.write(bytes)
                        output.flush()
                    }
                    SafOperationResult.Success(true)
                }
            } catch (ex: IOException) {
                SafOperationResult.Error(
                    code = CODE_IO_ERROR,
                    message = "Failed to write encrypted backup: ${ex.javaClass.simpleName}",
                )
            } catch (ex: SecurityException) {
                SafOperationResult.Error(
                    code = CODE_PERMISSION_ERROR,
                    message = "Destination write permission denied: ${ex.javaClass.simpleName}",
                )
            } finally {
                Arrays.fill(bytes, 0.toByte())
            }
            postToMain(Runnable { callback(result) })
        }
    }

    private fun handleOpenDocumentResult(uri: Uri?) {
        val callback = pendingImportCallback
        pendingImportCallback = null
        if (callback == null) return
        if (uri == null) {
            callback(SafOperationResult.Cancelled)
            return
        }
        readBoundedUriBytes(uri, MAX_IMPORT_BYTES, callback)
    }

    private fun handlePhotoPickerResult(uri: Uri?) {
        val callback = pendingQrImageCallback
        pendingQrImageCallback = null
        if (callback == null) return
        if (uri == null) {
            callback(SafOperationResult.Cancelled)
            return
        }
        readBoundedUriBytes(uri, MAX_IMPORT_BYTES, callback)
    }

    private fun readBoundedUriBytes(
        uri: Uri,
        maxBytes: Int,
        callback: (SafOperationResult<ByteArray>) -> Unit,
    ) {
        ioExecutor.execute {
            val result = try {
                val stream = openInputStream(uri)
                if (stream == null) {
                    SafOperationResult.Error(
                        code = CODE_IO_ERROR,
                        message = "Unable to open selected file",
                    )
                } else {
                    stream.use { input ->
                        readStreamWithCap(input, maxBytes)
                    }
                }
            } catch (ex: IOException) {
                SafOperationResult.Error(
                    code = CODE_IO_ERROR,
                    message = "Failed to read selected file: ${ex.javaClass.simpleName}",
                )
            } catch (ex: SecurityException) {
                SafOperationResult.Error(
                    code = CODE_PERMISSION_ERROR,
                    message = "File read permission denied: ${ex.javaClass.simpleName}",
                )
            }
            postToMain(Runnable { callback(result) })
        }
    }

    companion object {
        const val BACKUP_MIME_TYPE = "application/octet-stream"
        const val MAX_IMPORT_BYTES = 16 * 1024 * 1024 // 16 MiB hard streaming cap

        const val CODE_FILE_TOO_LARGE = "file_too_large"
        const val CODE_IO_ERROR = "io_error"
        const val CODE_PERMISSION_ERROR = "permission_error"
        const val CODE_INVALID_INPUT = "invalid_input"
        const val CODE_OPERATION_IN_PROGRESS = "operation_in_progress"

        private const val MSG_PICKER_UNAVAILABLE = "Required system picker is unavailable."
        private const val READ_BUFFER_BYTES = 16 * 1024

        private fun createMainThreadPoster(): (Runnable) -> Unit {
            val mainHandler = Handler(Looper.getMainLooper())
            return { runnable -> mainHandler.post(runnable) }
        }

        internal fun defaultBackupFileName(now: Date = Date()): String {
            val formatter = SimpleDateFormat("yyyyMMdd-HHmm", Locale.US)
            return "sahayak-backup-${formatter.format(now)}.sahayak"
        }

        internal fun sanitizeBackupFileName(suggested: String?): String {
            val trimmed = suggested?.trim().orEmpty()
            if (trimmed.isEmpty()) {
                return defaultBackupFileName()
            }
            val cleaned = trimmed.replace(Regex("[^A-Za-z0-9._-]"), "_")
            return if (cleaned.endsWith(".sahayak", ignoreCase = true)) {
                cleaned
            } else {
                "$cleaned.sahayak"
            }
        }

        /**
         * Reads at most `maxBytes` from `input` without trusting untrusted metadata sizes.
         * Returns `SafOperationResult.Error(CODE_FILE_TOO_LARGE, ...)` as soon as byte `maxBytes + 1`
         * is encountered, preventing memory exhaustion on malicious or accidental oversized files.
         */
        internal fun readStreamWithCap(
            input: InputStream,
            maxBytes: Int = MAX_IMPORT_BYTES,
        ): SafOperationResult<ByteArray> {
            val output = ByteArrayOutputStream()
            val buffer = ByteArray(READ_BUFFER_BYTES)
            var totalRead = 0
            while (true) {
                val read = input.read(buffer)
                if (read == -1) break
                totalRead += read
                if (totalRead > maxBytes) {
                    return SafOperationResult.Error(
                        code = CODE_FILE_TOO_LARGE,
                        message = "Selected file exceeds maximum allowed size of ${maxBytes / (1024 * 1024)} MiB",
                    )
                }
                output.write(buffer, 0, read)
            }
            return SafOperationResult.Success(output.toByteArray())
        }
    }
}
