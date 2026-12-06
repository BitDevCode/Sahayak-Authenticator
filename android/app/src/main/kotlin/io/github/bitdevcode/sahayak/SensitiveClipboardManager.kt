package io.github.bitdevcode.sahayak

import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PersistableBundle
import java.nio.charset.StandardCharsets
import java.security.MessageDigest

/**
 * Abstraction over Android's `ClipboardManager` so auto-clear and API-level behavior can be
 * verified deterministically in JVM unit tests.
 */
interface ClipboardAdapter {
    fun setPrimaryClip(label: String, text: String, markSensitive: Boolean)

    fun readPrimaryClipText(): String?

    fun clearPrimaryClip()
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
 * Production Android `ClipboardManager` adapter supporting:
 * - API 33+ `ClipDescription.EXTRA_IS_SENSITIVE = true`
 * - API 28+ `clearPrimaryClip()` with empty-clip fallback on API 26–27
 */
class AndroidClipboardAdapter(
    context: Context,
    private val sdkInt: Int = Build.VERSION.SDK_INT,
) : ClipboardAdapter {
    private val clipboardManager =
        context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager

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

    override fun readPrimaryClipText(): String? {
        val clip = clipboardManager.primaryClip ?: return null
        if (clip.itemCount <= 0) return null
        return clip.getItemAt(0)?.text?.toString()
    }

    override fun clearPrimaryClip() {
        if (sdkInt >= Build.VERSION_CODES.P) {
            clipboardManager.clearPrimaryClip()
        } else {
            clipboardManager.setPrimaryClip(ClipData.newPlainText("", ""))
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
 * Copies OTP codes with Android 13+ sensitive clipboard marking and a 30-second SHA-256-guarded
 * auto-clear timer.
 *
 * Security properties:
 * - Never retains the plaintext OTP in memory after copying; stores only its SHA-256 digest.
 * - Clears the clipboard after `clearAfterMs` (default 30s) ONLY if the current clipboard content
 *   still hashes to the copied OTP digest, avoiding clobbering unrelated user clipboard items.
 */
class SensitiveClipboardManager(
    private val clipboardAdapter: ClipboardAdapter,
    private val scheduler: DelayedScheduler = HandlerDelayedScheduler(),
) {
    private val lock = Any()
    private var pendingClearTask: CancellableTask? = null
    private var lastCopiedHash: ByteArray? = null

    fun copySensitiveOtp(
        code: String,
        label: String = DEFAULT_CLIP_LABEL,
        clearAfterMs: Long = DEFAULT_CLEAR_AFTER_MS,
    ) {
        val normalizedDelayMs = clearAfterMs.coerceIn(MIN_CLEAR_AFTER_MS, MAX_CLEAR_AFTER_MS)
        val digest = sha256(code)

        synchronized(lock) {
            pendingClearTask?.cancel()
            clipboardAdapter.setPrimaryClip(
                label = label,
                text = code,
                markSensitive = true,
            )
            lastCopiedHash = digest
            pendingClearTask = scheduler.schedule(normalizedDelayMs) {
                clearIfUnchanged(digest)
            }
        }
    }

    /**
     * Immediately clears the clipboard if it still contains our last copied OTP (e.g., on vault lock).
     */
    fun clearNowIfOwned() {
        val expectedHash = synchronized(lock) {
            pendingClearTask?.cancel()
            pendingClearTask = null
            lastCopiedHash
        } ?: return
        clearIfUnchanged(expectedHash)
    }

    private fun clearIfUnchanged(expectedDigest: ByteArray) {
        synchronized(lock) {
            val currentText = clipboardAdapter.readPrimaryClipText()
            if (currentText != null && MessageDigest.isEqual(sha256(currentText), expectedDigest)) {
                clipboardAdapter.clearPrimaryClip()
            }
            if (lastCopiedHash != null && MessageDigest.isEqual(lastCopiedHash, expectedDigest)) {
                lastCopiedHash = null
                pendingClearTask = null
            }
        }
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
