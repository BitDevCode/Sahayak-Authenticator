package io.github.bitdevcode.sahayak

import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PersistableBundle
import android.os.SystemClock
import java.nio.charset.StandardCharsets
import java.security.MessageDigest

/**
 * Abstraction over Android's `ClipboardManager` so auto-clear, focus-restricted background reads,
 * external clip change tracking, and API-level behavior can be verified deterministically in JVM tests.
 */
interface ClipboardAdapter {
    fun setPrimaryClip(label: String, text: String, markSensitive: Boolean)

    fun readPrimaryClipText(): String?

    fun clearPrimaryClip()

    fun setOnPrimaryClipChangedListener(listener: (() -> Unit)?)
}

/**
 * Abstraction over delayed main-thread scheduling for deterministic 30-second auto-clear tests.
 */
interface DelayedScheduler {
    fun schedule(delayMs: Long, task: Runnable): CancellableTask
}

fun interface CancellableTask {
    fun cancel()
}

/**
 * Monotonic elapsed-realtime clock abstraction for deep-sleep-safe clipboard expiry tracking.
 */
fun interface MonotonicClock {
    fun elapsedRealtimeMs(): Long
}

/**
 * Production Android `ClipboardManager` adapter supporting:
 * - API 33+ `ClipDescription.EXTRA_IS_SENSITIVE = true`
 * - API 28+ `clearPrimaryClip()` with empty-clip fallback on API 26–27
 * - `OnPrimaryClipChangedListener` lifecycle registration and safe cleanup
 */
class AndroidClipboardAdapter(
    context: Context,
    private val sdkInt: Int = Build.VERSION.SDK_INT,
) : ClipboardAdapter {
    private val clipboardManager =
        context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
    private var registeredListener: ClipboardManager.OnPrimaryClipChangedListener? = null

    override fun setPrimaryClip(label: String, text: String, markSensitive: Boolean) {
        val clip = ClipData.newPlainText(label, text)
        if (markSensitive && sdkInt >= Build.VERSION_CODES.TIRAMISU) {
            val extras = PersistableBundle().apply {
                putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true)
            }
            clip.description.extras = extras
        }
        clipboardManager.setPrimaryClip(clip)
    }

    override fun readPrimaryClipText(): String? =
        try {
            val clip = clipboardManager.primaryClip
            if (clip == null || clip.itemCount <= 0) {
                null
            } else {
                clip.getItemAt(0)?.text?.toString()
            }
        } catch (_: SecurityException) {
            null
        }

    override fun clearPrimaryClip() {
        if (sdkInt >= Build.VERSION_CODES.P) {
            clipboardManager.clearPrimaryClip()
        } else {
            clipboardManager.setPrimaryClip(ClipData.newPlainText("", ""))
        }
    }

    override fun setOnPrimaryClipChangedListener(listener: (() -> Unit)?) {
        registeredListener?.let { existing ->
            runCatching { clipboardManager.removePrimaryClipChangedListener(existing) }
            registeredListener = null
        }
        if (listener != null) {
            val nativeListener = ClipboardManager.OnPrimaryClipChangedListener { listener() }
            clipboardManager.addPrimaryClipChangedListener(nativeListener)
            registeredListener = nativeListener
        }
    }
}

/**
 * Production main-looper delayed scheduler.
 */
class HandlerDelayedScheduler(
    private val handler: Handler = Handler(Looper.getMainLooper()),
) : DelayedScheduler {
    override fun schedule(delayMs: Long, task: Runnable): CancellableTask {
        handler.postDelayed(task, delayMs)
        return CancellableTask { handler.removeCallbacks(task) }
    }
}

/**
 * Copies OTP codes with Android 13+ sensitive clipboard marking, a 30-second SHA-256-guarded
 * auto-clear timer, and Android 10+ background-focus-safe deferred clearing.
 *
 * Security properties:
 * - Never retains the plaintext OTP in memory after copying; stores only its SHA-256 digest.
 * - Clears the clipboard after `clearAfterMs` (default 30s) ONLY if the current clipboard content
 *   still hashes to the copied OTP digest, avoiding clobbering unrelated user clipboard items.
 * - When backgrounded on Android 10+ (where `primaryClip` reads return `null`), attempts a
 *   best-effort clear if Sahayak still owns the clip AND retains the SHA-256 digest for
 *   hash-verified clearing as soon as the host window regains input focus.
 */
class SensitiveClipboardManager(
    private val clipboardAdapter: ClipboardAdapter,
    private val scheduler: DelayedScheduler = HandlerDelayedScheduler(),
    private val clock: MonotonicClock = MonotonicClock { SystemClock.elapsedRealtime() },
) {
    private val lock = Any()
    private var pendingClearTask: CancellableTask? = null
    private var lastCopiedHash: ByteArray? = null
    private var stillOwnedBySahayak: Boolean = false
    private var clearDueAtElapsedMs: Long = 0L
    private var pendingDeferredClear: Boolean = false
    private var isApplyingOwnClipChange: Boolean = false

    init {
        clipboardAdapter.setOnPrimaryClipChangedListener(::handlePrimaryClipChanged)
    }

    fun copySensitiveOtp(
        code: String,
        label: String = DEFAULT_CLIP_LABEL,
        clearAfterMs: Long = DEFAULT_CLEAR_AFTER_MS,
    ) {
        val normalizedDelayMs = clearAfterMs.coerceIn(MIN_CLEAR_AFTER_MS, MAX_CLEAR_AFTER_MS)
        val digest = sha256(code)

        synchronized(lock) {
            pendingClearTask?.cancel()
            pendingClearTask = null

            isApplyingOwnClipChange = true
            try {
                clipboardAdapter.setPrimaryClip(
                    label = label,
                    text = code,
                    markSensitive = true,
                )
            } finally {
                isApplyingOwnClipChange = false
            }

            lastCopiedHash = digest
            stillOwnedBySahayak = true
            pendingDeferredClear = false
            clearDueAtElapsedMs = clock.elapsedRealtimeMs() + normalizedDelayMs
            pendingClearTask = scheduler.schedule(normalizedDelayMs) {
                clearIfUnchanged(digest)
            }
        }
    }

    /**
     * Immediately clears the clipboard if it still contains our last copied OTP (e.g., on vault lock).
     * If the host window is backgrounded and cannot read the clipboard, defers hash-verified clearing
     * until focus returns while attempting a best-effort background clear if still owned by Sahayak.
     */
    fun clearNowIfOwned() {
        val expectedHash = synchronized(lock) {
            pendingClearTask?.cancel()
            pendingClearTask = null
            lastCopiedHash
        } ?: return
        clearIfUnchanged(expectedHash)
    }

    /**
     * Invoked when the host Activity regains window focus so any deferred or overdue OTP clipboard
     * clear executes with full SHA-256 hash verification.
     */
    fun onHostWindowFocusGained() {
        val expectedHash = synchronized(lock) {
            val hash = lastCopiedHash ?: return
            val isOverdue = clock.elapsedRealtimeMs() >= clearDueAtElapsedMs
            if (!pendingDeferredClear && !isOverdue) {
                return
            }
            hash
        }
        clearIfUnchanged(expectedHash)
    }

    /**
     * Releases the `OnPrimaryClipChangedListener` and cancels pending timers to avoid Activity leaks.
     */
    fun dispose() {
        synchronized(lock) {
            resetTrackingStateLocked()
        }
        clipboardAdapter.setOnPrimaryClipChangedListener(null)
    }

    private fun handlePrimaryClipChanged() {
        synchronized(lock) {
            if (isApplyingOwnClipChange) {
                return
            }
            val expectedHash = lastCopiedHash ?: return
            val currentText = clipboardAdapter.readPrimaryClipText()
            if (currentText != null) {
                if (MessageDigest.isEqual(sha256(currentText), expectedHash)) {
                    stillOwnedBySahayak = true
                } else {
                    resetTrackingStateLocked()
                }
            } else {
                // Clipboard changed while app lacks window focus: another app now owns the clip.
                stillOwnedBySahayak = false
                pendingDeferredClear = false
            }
        }
    }

    private fun clearIfUnchanged(expectedDigest: ByteArray) {
        synchronized(lock) {
            val trackedHash = lastCopiedHash
            if (trackedHash == null || !MessageDigest.isEqual(trackedHash, expectedDigest)) {
                return
            }

            val currentText = clipboardAdapter.readPrimaryClipText()
            if (currentText != null) {
                if (MessageDigest.isEqual(sha256(currentText), expectedDigest)) {
                    invokeClearPrimaryClipSafely()
                }
                resetTrackingStateLocked()
                return
            }

            // Android 10+ background focus restriction: do not discard `lastCopiedHash` or
            // `pendingDeferredClear`. Attempt a best-effort clear only if Sahayak still owns
            // the clipboard, and defer hash-verified clearing until window focus returns.
            if (stillOwnedBySahayak) {
                invokeClearPrimaryClipSafely()
                pendingDeferredClear = true
            }
        }
    }

    private fun invokeClearPrimaryClipSafely() {
        isApplyingOwnClipChange = true
        try {
            clipboardAdapter.clearPrimaryClip()
        } catch (_: Exception) {
            // OS may reject background clipboard mutations; deferred focus-regain clear will retry.
        } finally {
            isApplyingOwnClipChange = false
        }
    }

    private fun resetTrackingStateLocked() {
        pendingClearTask?.cancel()
        pendingClearTask = null
        lastCopiedHash = null
        stillOwnedBySahayak = false
        pendingDeferredClear = false
        clearDueAtElapsedMs = 0L
    }

    companion object {
        const val DEFAULT_CLIP_LABEL = "Sahayak Verification Code"
        const val DEFAULT_CLEAR_AFTER_MS = 30_000L
        private const val MIN_CLEAR_AFTER_MS = 1_000L
        private const val MAX_CLEAR_AFTER_MS = 120_000L

        internal fun sha256(value: String): ByteArray =
            MessageDigest.getInstance("SHA-256")
                .digest(value.toByteArray(StandardCharsets.UTF_8))
    }
}
