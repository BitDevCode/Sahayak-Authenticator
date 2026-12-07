package io.github.bitdevcode.sahayak

import java.net.URI
import java.net.URISyntaxException

/**
 * Pure JVM validator enforcing strict `https://` scheme hygiene before handing
 * external links off to Android's system browser via `Intent.ACTION_VIEW`.
 */
object ExternalUrlValidator {
    private const val MAX_URL_LENGTH = 2048

    fun isAllowedHttpsUrl(rawUrl: String?): Boolean {
        if (rawUrl.isNullOrBlank()) return false
        val trimmed = rawUrl.trim()
        if (trimmed != rawUrl || trimmed.length > MAX_URL_LENGTH) return false
        if (trimmed.any { it.isISOControl() || it.isWhitespace() }) return false

        return try {
            val uri = URI(trimmed)
            val scheme = uri.scheme ?: return false
            val host = uri.host ?: return false
            scheme.equals("https", ignoreCase = true) &&
                host.isNotBlank() &&
                uri.userInfo == null
        } catch (_: URISyntaxException) {
            false
        }
    }
}
