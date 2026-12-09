package io.github.bitdevcode.sahayak

import android.content.ActivityNotFoundException
import android.net.Uri
import androidx.activity.result.PickVisualMediaRequest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.AbstractExecutorService
import java.util.concurrent.TimeUnit

/**
 * Pure JVM unit tests for `SafDocumentManager`:
 * 1. Backup filename sanitization and `.sahayak` suffix preservation.
 * 2. Concurrent operation rejection (`CODE_OPERATION_IN_PROGRESS`).
 * 3. Recovery after `ActivityNotFoundException` / `SecurityException` on picker launch so pending
 *    callbacks are cleared and subsequent calls succeed cleanly.
 */
class SafDocumentManagerTest {
    private class DirectExecutorService : AbstractExecutorService() {
        @Volatile
        private var isTerminated = false

        override fun shutdown() {
            isTerminated = true
        }

        override fun shutdownNow(): MutableList<Runnable> {
            isTerminated = true
            return mutableListOf()
        }

        override fun isShutdown(): Boolean = isTerminated

        override fun isTerminated(): Boolean = isTerminated

        override fun awaitTermination(timeout: Long, unit: TimeUnit): Boolean = true

        override fun execute(command: Runnable) {
            command.run()
        }
    }

    @Test
    fun sanitizeBackupFileNameNormalizesSpecialCharsAndEnforcesSuffix() {
        val defaultPattern = Regex("^sahayak-backup-\\d{8}-\\d{4}\\.sahayak$")
        assertTrue(defaultPattern.matches(SafDocumentManager.sanitizeBackupFileName(null)))
        assertTrue(defaultPattern.matches(SafDocumentManager.sanitizeBackupFileName("   ")))

        assertEquals(
            "my_backup_2026_test.sahayak",
            SafDocumentManager.sanitizeBackupFileName("my backup/2026:test"),
        )
        assertEquals(
            "vault-export.SAHAYAK",
            SafDocumentManager.sanitizeBackupFileName("vault-export.SAHAYAK"),
        )
        assertEquals(
            "custom_name.sahayak",
            SafDocumentManager.sanitizeBackupFileName("  custom_name  "),
        )
    }

    @Test
    fun concurrentOperationsAreRejectedWithOperationInProgress() {
        var exportResultCallback: ((Uri?) -> Unit)? = null
        var importResultCallback: ((Uri?) -> Unit)? = null
        var qrResultCallback: ((Uri?) -> Unit)? = null

        val manager = SafDocumentManager(
            openOutputStream = { null },
            openInputStream = { null },
            ioExecutor = DirectExecutorService(),
            postToMain = { it.run() },
            registerCreateDocument = { cb ->
                exportResultCallback = cb
                val launcher: (String) -> Unit = { _ -> }
                launcher
            },
            registerOpenDocument = { cb ->
                importResultCallback = cb
                val launcher: (Array<String>) -> Unit = { _ -> }
                launcher
            },
            registerPhotoPicker = { cb ->
                qrResultCallback = cb
                val launcher: (PickVisualMediaRequest) -> Unit = { _ -> }
                launcher
            },
        )

        var firstExport: SafOperationResult<Boolean>? = null
        var secondExport: SafOperationResult<Boolean>? = null
        manager.exportBackup(byteArrayOf(1, 2, 3), "test") { firstExport = it }
        manager.exportBackup(byteArrayOf(4, 5, 6), "test2") { secondExport = it }
        assertTrue(secondExport is SafOperationResult.Error)
        assertEquals(
            SafDocumentManager.CODE_OPERATION_IN_PROGRESS,
            (secondExport as SafOperationResult.Error).code,
        )
        exportResultCallback?.invoke(null)
        assertEquals(SafOperationResult.Cancelled, firstExport)

        var firstImport: SafOperationResult<ByteArray>? = null
        var secondImport: SafOperationResult<ByteArray>? = null
        manager.importBackup { firstImport = it }
        manager.importBackup { secondImport = it }
        assertTrue(secondImport is SafOperationResult.Error)
        assertEquals(
            SafDocumentManager.CODE_OPERATION_IN_PROGRESS,
            (secondImport as SafOperationResult.Error).code,
        )
        importResultCallback?.invoke(null)
        assertEquals(SafOperationResult.Cancelled, firstImport)

        var firstQr: SafOperationResult<ByteArray>? = null
        var secondQr: SafOperationResult<ByteArray>? = null
        manager.pickQrImage { firstQr = it }
        manager.pickQrImage { secondQr = it }
        assertTrue(secondQr is SafOperationResult.Error)
        assertEquals(
            SafDocumentManager.CODE_OPERATION_IN_PROGRESS,
            (secondQr as SafOperationResult.Error).code,
        )
        qrResultCallback?.invoke(null)
        assertEquals(SafOperationResult.Cancelled, firstQr)
    }

    @Test
    fun exportBackupRecoversCleanlyAfterActivityNotFoundOnLaunch() {
        var throwOnLaunch = true
        var createCallback: ((Uri?) -> Unit)? = null
        val launchedFileNames = mutableListOf<String>()

        val manager = SafDocumentManager(
            openOutputStream = { null },
            openInputStream = { null },
            ioExecutor = DirectExecutorService(),
            postToMain = { it.run() },
            registerCreateDocument = { cb ->
                createCallback = cb
                val launcher: (String) -> Unit = { fileName ->
                    launchedFileNames.add(fileName)
                    if (throwOnLaunch) {
                        throw ActivityNotFoundException("No document provider installed")
                    }
                }
                launcher
            },
            registerOpenDocument = { _ -> { _ -> } },
            registerPhotoPicker = { _ -> { _ -> } },
        )

        var firstResult: SafOperationResult<Boolean>? = null
        manager.exportBackup(byteArrayOf(0x11, 0x22), "vault-backup") { firstResult = it }
        assertTrue(firstResult is SafOperationResult.Error)
        assertEquals(
            SafDocumentManager.CODE_IO_ERROR,
            (firstResult as SafOperationResult.Error).code,
        )
        assertEquals(
            "Required system picker is unavailable.",
            (firstResult as SafOperationResult.Error).message,
        )

        // Pending callback must have been cleared so a subsequent call launches without error.
        throwOnLaunch = false
        var secondResult: SafOperationResult<Boolean>? = null
        manager.exportBackup(byteArrayOf(0x33, 0x44), "vault-backup-2") { secondResult = it }
        assertEquals(listOf("vault-backup.sahayak", "vault-backup-2.sahayak"), launchedFileNames)

        createCallback?.invoke(null)
        assertEquals(SafOperationResult.Cancelled, secondResult)
    }

    @Test
    fun importBackupAndPhotoPickerRecoverCleanlyAfterLaunchFailure() {
        var throwOnImport = true
        var throwOnQr = true
        var importCallback: ((Uri?) -> Unit)? = null
        var qrCallback: ((Uri?) -> Unit)? = null
        var importLaunches = 0
        var qrLaunches = 0

        val manager = SafDocumentManager(
            openOutputStream = { null },
            openInputStream = { null },
            ioExecutor = DirectExecutorService(),
            postToMain = { it.run() },
            registerCreateDocument = { _ -> { _ -> } },
            registerOpenDocument = { cb ->
                importCallback = cb
                val launcher: (Array<String>) -> Unit = { _ ->
                    importLaunches += 1
                    if (throwOnImport) {
                        throw ActivityNotFoundException("No SAF file picker")
                    }
                }
                launcher
            },
            registerPhotoPicker = { cb ->
                qrCallback = cb
                val launcher: (PickVisualMediaRequest) -> Unit = { _ ->
                    qrLaunches += 1
                    if (throwOnQr) {
                        throw SecurityException("Photo picker unavailable")
                    }
                }
                launcher
            },
        )

        var firstImport: SafOperationResult<ByteArray>? = null
        manager.importBackup { firstImport = it }
        assertTrue(firstImport is SafOperationResult.Error)
        assertEquals(SafDocumentManager.CODE_IO_ERROR, (firstImport as SafOperationResult.Error).code)

        throwOnImport = false
        var secondImport: SafOperationResult<ByteArray>? = null
        manager.importBackup { secondImport = it }
        assertEquals(2, importLaunches)
        importCallback?.invoke(null)
        assertEquals(SafOperationResult.Cancelled, secondImport)

        var firstQr: SafOperationResult<ByteArray>? = null
        manager.pickQrImage { firstQr = it }
        assertTrue(firstQr is SafOperationResult.Error)
        assertEquals(SafDocumentManager.CODE_IO_ERROR, (firstQr as SafOperationResult.Error).code)

        throwOnQr = false
        var secondQr: SafOperationResult<ByteArray>? = null
        manager.pickQrImage { secondQr = it }
        assertEquals(2, qrLaunches)
        qrCallback?.invoke(null)
        assertEquals(SafOperationResult.Cancelled, secondQr)
    }
}
