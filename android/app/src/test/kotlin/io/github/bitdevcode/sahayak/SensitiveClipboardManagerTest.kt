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
 * 6. Android 10+ background focus restrictions defer hash-verified clearing until window focus returns.
 * 7. External clipboard changes while backgrounded preserve user text on timer expiry and focus regain.
 * 8. `dispose()` unregisters listeners and cancels pending timers cleanly.
 */
class SensitiveClipboardManagerTest {
    private class FakeClipboardAdapter : ClipboardAdapter {
        var currentText: String? = null
        var lastLabel: String? = null
        var lastMarkedSensitive: Boolean = false
        var clearCallCount: Int = 0
        var hasFocus: Boolean = true
        var rejectBackgroundClear: Boolean = false
        var registeredListener: (() -> Unit)? = null
        var listenerRegistrationCount: Int = 0
        var listenerUnregistrationCount: Int = 0

        override fun setPrimaryClip(label: String, text: String, markSensitive: Boolean) {
            lastLabel = label
            currentText = text
            lastMarkedSensitive = markSensitive
            registeredListener?.invoke()
        }

        override fun readPrimaryClipText(): String? = if (hasFocus) currentText else null

        override fun clearPrimaryClip() {
            clearCallCount += 1
            if (!hasFocus && rejectBackgroundClear) {
                throw SecurityException("Background clipboard clear rejected")
            }
            currentText = null
            registeredListener?.invoke()
        }

        override fun setOnPrimaryClipChangedListener(listener: (() -> Unit)?) {
            if (listener == null) {
                if (registeredListener != null) {
                    listenerUnregistrationCount += 1
                }
                registeredListener = null
            } else {
                listenerRegistrationCount += 1
                registeredListener = listener
            }
        }

        fun simulateExternalCopy(text: String) {
            currentText = text
            registeredListener?.invoke()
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
        var nowElapsedMs = 1_000L
        val manager = SensitiveClipboardManager(
            clipboardAdapter = clipboard,
            scheduler = scheduler,
            clock = MonotonicClock { nowElapsedMs },
        )

        manager.copySensitiveOtp("482910")

        assertTrue(clipboard.lastMarkedSensitive)
        assertEquals("482910", clipboard.currentText)
        assertEquals(1, scheduler.entries.size)
        assertEquals(30_000L, scheduler.entries[0].delayMs)

        nowElapsedMs += 30_000L
        scheduler.runAllPending()

        assertNull(clipboard.currentText)
        assertEquals(1, clipboard.clearCallCount)
    }

    @Test
    fun autoClearPreservesClipboardIfUserCopiedUnrelatedContent() {
        val clipboard = FakeClipboardAdapter()
        val scheduler = ManualScheduler()
        val manager = SensitiveClipboardManager(
            clipboardAdapter = clipboard,
            scheduler = scheduler,
            clock = MonotonicClock { 1_000L },
        )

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
        val manager = SensitiveClipboardManager(
            clipboardAdapter = clipboard,
            scheduler = scheduler,
            clock = MonotonicClock { 1_000L },
        )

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
        val manager = SensitiveClipboardManager(
            clipboardAdapter = clipboard,
            scheduler = scheduler,
            clock = MonotonicClock { 1_000L },
        )

        manager.copySensitiveOtp("904128")
        manager.clearNowIfOwned()

        assertNull(clipboard.currentText)
        assertEquals(1, clipboard.clearCallCount)
        assertTrue(scheduler.entries[0].cancelled)
    }

    @Test
    fun backgroundTimerExpiryDefersHashVerifiedClearUntilHostRegainsFocus() {
        val clipboard = FakeClipboardAdapter()
        val scheduler = ManualScheduler()
        var nowElapsedMs = 1_000L
        val manager = SensitiveClipboardManager(
            clipboardAdapter = clipboard,
            scheduler = scheduler,
            clock = MonotonicClock { nowElapsedMs },
        )

        manager.copySensitiveOtp("482910")

        // Simulate Android 10+ background restriction where clipboard reads return null and
        // background clears are blocked by the OS.
        clipboard.hasFocus = false
        clipboard.rejectBackgroundClear = true
        nowElapsedMs += 30_000L

        scheduler.runAllPending()

        // Best-effort clear was attempted, did not throw, and OTP remains tracked for focus regain.
        assertEquals(1, clipboard.clearCallCount)
        assertEquals("482910", clipboard.currentText)

        // When host window regains focus, hash-verified clearing removes the matching OTP.
        clipboard.hasFocus = true
        manager.onHostWindowFocusGained()

        assertNull(clipboard.currentText)
        assertEquals(2, clipboard.clearCallCount)

        // Subsequent focus events are no-ops once tracking state is reset.
        manager.onHostWindowFocusGained()
        assertEquals(2, clipboard.clearCallCount)
    }

    @Test
    fun clearNowIfOwnedWhileBackgroundedDefersClearUntilHostRegainsFocus() {
        val clipboard = FakeClipboardAdapter()
        val scheduler = ManualScheduler()
        var nowElapsedMs = 5_000L
        val manager = SensitiveClipboardManager(
            clipboardAdapter = clipboard,
            scheduler = scheduler,
            clock = MonotonicClock { nowElapsedMs },
        )

        manager.copySensitiveOtp("731904")
        clipboard.hasFocus = false
        clipboard.rejectBackgroundClear = true
        nowElapsedMs += 2_000L

        // Vault locks while backgrounded well before the 30s deadline.
        manager.clearNowIfOwned()

        assertEquals(1, clipboard.clearCallCount)
        assertEquals("731904", clipboard.currentText)
        assertTrue(scheduler.entries[0].cancelled)

        // User switches back 1 second later; deferred clear runs immediately on focus regain.
        nowElapsedMs += 1_000L
        clipboard.hasFocus = true
        manager.onHostWindowFocusGained()

        assertNull(clipboard.currentText)
        assertEquals(2, clipboard.clearCallCount)
    }

    @Test
    fun overdueDeadlineAfterDozeClearsWhenHostRegainsFocus() {
        val clipboard = FakeClipboardAdapter()
        val scheduler = ManualScheduler()
        var nowElapsedMs = 10_000L
        val manager = SensitiveClipboardManager(
            clipboardAdapter = clipboard,
            scheduler = scheduler,
            clock = MonotonicClock { nowElapsedMs },
        )

        manager.copySensitiveOtp("615243")
        clipboard.hasFocus = false

        // Simulate Android Doze delaying the Handler callback past the 30s monotonic deadline.
        nowElapsedMs += 35_000L
        clipboard.hasFocus = true
        manager.onHostWindowFocusGained()

        assertNull(clipboard.currentText)
        assertEquals(1, clipboard.clearCallCount)
        assertTrue(scheduler.entries[0].cancelled)
    }

    @Test
    fun externalCopyWhileBackgroundedPreservesUserTextOnExpiryAndFocusRegain() {
        val clipboard = FakeClipboardAdapter()
        val scheduler = ManualScheduler()
        var nowElapsedMs = 1_000L
        val manager = SensitiveClipboardManager(
            clipboardAdapter = clipboard,
            scheduler = scheduler,
            clock = MonotonicClock { nowElapsedMs },
        )

        manager.copySensitiveOtp("482910")
        clipboard.hasFocus = false
        clipboard.simulateExternalCopy("sensitive-user-note")

        // Timer expires while backgrounded: Sahayak no longer owns the clip, so no clear attempt.
        nowElapsedMs += 30_000L
        scheduler.runAllPending()
        assertEquals(0, clipboard.clearCallCount)
        assertEquals("sensitive-user-note", clipboard.currentText)

        // Focus returns: SHA-256 hash mismatch also preserves the user's text.
        clipboard.hasFocus = true
        manager.onHostWindowFocusGained()
        assertEquals(0, clipboard.clearCallCount)
        assertEquals("sensitive-user-note", clipboard.currentText)
    }

    @Test
    fun disposeUnregistersListenerAndCancelsPendingTimers() {
        val clipboard = FakeClipboardAdapter()
        val scheduler = ManualScheduler()
        var nowElapsedMs = 1_000L
        val manager = SensitiveClipboardManager(
            clipboardAdapter = clipboard,
            scheduler = scheduler,
            clock = MonotonicClock { nowElapsedMs },
        )

        assertEquals(1, clipboard.listenerRegistrationCount)
        manager.copySensitiveOtp("555111")
        manager.dispose()

        assertNull(clipboard.registeredListener)
        assertEquals(1, clipboard.listenerUnregistrationCount)
        assertTrue(scheduler.entries[0].cancelled)

        nowElapsedMs += 60_000L
        scheduler.runAllPending()
        manager.onHostWindowFocusGained()
        assertEquals(0, clipboard.clearCallCount)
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
