package io.github.bitdevcode.sahayak

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayInputStream

/**
 * Pure JVM unit tests for `SensitiveClipboardManager` and `SafDocumentManager` bounded I/O:
 * 1. Sensitive flag propagation (`markSensitive = true`).
 * 2. 30-second auto-clear removes the clipboard when content still matches the SHA-256 hash.
 * 3. 30-second auto-clear preserves the clipboard when the user copied something else meanwhile.
 * 4. Rapid subsequent copies cancel the previous pending timer so the newer OTP is not wiped early.
 * 5. `SafDocumentManager.readStreamWithCap` enforces the hard `16 MiB` limit without OOM.
 */
class SensitiveClipboardManagerTest {
    private class FakeClipboardAdapter : ClipboardAdapter {
        var currentText: String? = null
        var lastLabel: String? = null
        var lastMarkedSensitive: Boolean = false
        var clearCallCount: Int = 0

        override fun setPrimaryClip(label: String, text: String, markSensitive: Boolean) {
            lastLabel = label
            currentText = text
            lastMarkedSensitive = markSensitive
        }

        override fun readPrimaryClipText(): String? = currentText

        override fun clearPrimaryClip() {
            clearCallCount += 1
            currentText = null
        }
    }

    private class ManualScheduler : DelayedScheduler {
        data class Entry(
            val delayMs: Long,
            val task: Runnable,
            var cancelled: Boolean = false,
            var executed: Boolean = false,
        )

        val entries = mutableListOf<Entry>()

        override fun schedule(delayMs: Long, task: Runnable): CancellableTask {
            val entry = Entry(delayMs = delayMs, task = task)
            entries.add(entry)
            return CancellableTask { entry.cancelled = true }
        }

        fun runAllPending() {
            for (entry in entries.toList()) {
                if (!entry.cancelled && !entry.executed) {
                    entry.executed = true
                    entry.task.run()
                }
            }
        }
    }

    @Test
    fun copyMarksSensitiveAndAutoClearsAfter30SecondsWhenUnchanged() {
        val clipboard = FakeClipboardAdapter()
        val scheduler = ManualScheduler()
        val manager = SensitiveClipboardManager(clipboard, scheduler)

        manager.copySensitiveOtp("482910")

        assertTrue(clipboard.lastMarkedSensitive)
        assertEquals("482910", clipboard.currentText)
        assertEquals(1, scheduler.entries.size)
        assertEquals(30_000L, scheduler.entries[0].delayMs)

        scheduler.runAllPending()

        assertNull(clipboard.currentText)
        assertEquals(1, clipboard.clearCallCount)
    }

    @Test
    fun autoClearPreservesClipboardIfUserCopiedUnrelatedContent() {
        val clipboard = FakeClipboardAdapter()
        val scheduler = ManualScheduler()
        val manager = SensitiveClipboardManager(clipboard, scheduler)

        manager.copySensitiveOtp("482910")
        // User copies a different text before 30 seconds elapse.
        clipboard.currentText = "https://example.org/docs"

        scheduler.runAllPending()

        assertEquals("https://example.org/docs", clipboard.currentText)
        assertEquals(0, clipboard.clearCallCount)
    }

    @Test
    fun rapidSecondCopyCancelsFirstTimerAndClearsSecondCodeAtFullWindow() {
        val clipboard = FakeClipboardAdapter()
        val scheduler = ManualScheduler()
        val manager = SensitiveClipboardManager(clipboard, scheduler)

        manager.copySensitiveOtp("111111")
        manager.copySensitiveOtp("222222")

        assertEquals(2, scheduler.entries.size)
        assertTrue("First timer must be cancelled on subsequent copy", scheduler.entries[0].cancelled)
        assertEquals("222222", clipboard.currentText)

        scheduler.runAllPending()

        assertNull(clipboard.currentText)
        assertEquals(1, clipboard.clearCallCount)
    }

    @Test
    fun clearNowIfOwnedImmediatelyWipesMatchingOtpOnVaultLock() {
        val clipboard = FakeClipboardAdapter()
        val scheduler = ManualScheduler()
        val manager = SensitiveClipboardManager(clipboard, scheduler)

        manager.copySensitiveOtp("904128")
        manager.clearNowIfOwned()

        assertNull(clipboard.currentText)
        assertEquals(1, clipboard.clearCallCount)
        assertTrue(scheduler.entries[0].cancelled)
    }

    @Test
    fun safStreamReaderAcceptsExactLimitAndRejectsOversizedPayload() {
        val exactLimit = ByteArray(1024) { 0x42 }
        val okResult = SafDocumentManager.readStreamWithCap(
            input = ByteArrayInputStream(exactLimit),
            maxBytes = 1024,
        )
        assertTrue(okResult is SafOperationResult.Success)
        assertArrayEquals(exactLimit, (okResult as SafOperationResult.Success).value)

        val overLimit = ByteArray(1025) { 0x42 }
        val errResult = SafDocumentManager.readStreamWithCap(
            input = ByteArrayInputStream(overLimit),
            maxBytes = 1024,
        )
        assertTrue(errResult is SafOperationResult.Error)
        assertEquals(
            SafDocumentManager.CODE_FILE_TOO_LARGE,
            (errResult as SafOperationResult.Error).code,
        )
    }
}
