package io.github.bitdevcode.sahayak

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Pure JVM unit tests for [ExternalUrlValidator], verifying strict `https://`
 * allowlisting before launching any external Android `ACTION_VIEW` intent.
 */
class ExternalUrlValidatorTest {
    @Test
    fun acceptsValidHttpsRepositoryAndIssueUrls() {
        assertTrue(
            ExternalUrlValidator.isAllowedHttpsUrl(
                "https://github.com/BitDevCode/Sahayak-Authenticator",
            ),
        )
        assertTrue(
            ExternalUrlValidator.isAllowedHttpsUrl(
                "https://github.com/BitDevCode/Sahayak-Authenticator/issues?q=is%3Aopen",
            ),
        )
        assertTrue(
            ExternalUrlValidator.isAllowedHttpsUrl(
                "HTTPS://github.com/BitDevCode/Sahayak-Authenticator",
            ),
        )
    }

    @Test
    fun rejectsNonHttpsSchemes() {
        assertFalse(ExternalUrlValidator.isAllowedHttpsUrl("http://github.com/BitDevCode/Sahayak-Authenticator"))
        assertFalse(ExternalUrlValidator.isAllowedHttpsUrl("javascript:alert(1)"))
        assertFalse(ExternalUrlValidator.isAllowedHttpsUrl("file:///etc/passwd"))
        assertFalse(ExternalUrlValidator.isAllowedHttpsUrl("content://com.android.providers/vault"))
        assertFalse(ExternalUrlValidator.isAllowedHttpsUrl("intent://scan/#Intent;end"))
        assertFalse(ExternalUrlValidator.isAllowedHttpsUrl("mailto:security@example.org"))
        assertFalse(ExternalUrlValidator.isAllowedHttpsUrl("tel:+123456789"))
    }

    @Test
    fun rejectsNullBlankMalformedAndPhishingUserInfoUrls() {
        assertFalse(ExternalUrlValidator.isAllowedHttpsUrl(null))
        assertFalse(ExternalUrlValidator.isAllowedHttpsUrl(""))
        assertFalse(ExternalUrlValidator.isAllowedHttpsUrl("   "))
        assertFalse(ExternalUrlValidator.isAllowedHttpsUrl("https://"))
        assertFalse(ExternalUrlValidator.isAllowedHttpsUrl("https:///path-without-host"))
        assertFalse(ExternalUrlValidator.isAllowedHttpsUrl("https://user:pass@github.com/repo"))
        assertFalse(ExternalUrlValidator.isAllowedHttpsUrl("https://github.com/repo\nnewline"))
        assertFalse(ExternalUrlValidator.isAllowedHttpsUrl("https://github.com/repo with spaces"))
        assertFalse(ExternalUrlValidator.isAllowedHttpsUrl("https://github.com/" + "a".repeat(2050)))
    }
}
