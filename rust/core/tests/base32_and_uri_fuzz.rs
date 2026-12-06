use sahayak_core::VaultError;
use sahayak_core::otp::base32::{decode_base32_secret, is_valid_base32_secret};
use sahayak_core::otp::{HashAlgorithm, OtpType};
use sahayak_core::otpauth::parse_otpauth_uri;

type TestResult = Result<(), Box<dyn std::error::Error>>;

#[test]
fn base32_normalizes_whitespace_hyphens_case_and_canonical_padding() -> TestResult {
    // 10 bytes = "Hello!Dead" -> Base32 "JBSWY3DP" is only 5 bytes (too short);
    // "JBSWY3DPEHPK3PXP" decodes to 10 bytes (80 bits, minimum valid length).
    let normalized = decode_base32_secret("  jbsw-y3dp ehpk-3pxp \n")?;
    assert_eq!(normalized.canonical_base32(), "JBSWY3DPEHPK3PXP");
    assert_eq!(normalized.raw_bytes().len(), 10);

    // 11 bytes = 18 Base32 chars + 6 '=' padding (24 total, multiple of 8).
    let padded = decode_base32_secret("GEZDGNBVGY3TQOJQGE======")?;
    assert_eq!(padded.canonical_base32(), "GEZDGNBVGY3TQOJQGE");
    assert_eq!(padded.raw_bytes().len(), 11);

    // Debug output must never leak the plaintext secret.
    let dbg = format!("{normalized:?}");
    assert!(!dbg.contains("JBSWY3DPEHPK3PXP"));
    assert!(dbg.contains("[REDACTED]"));
    Ok(())
}

#[test]
fn base32_rejects_edge_cases_and_malformed_inputs() {
    let invalid_cases = [
        "",
        "        ",
        "========",
        "JBSWY3DP",                          // 5 bytes (< 80-bit minimum)
        "JBSW=Y3DPEHPK3PXP",                 // interior padding
        "GEZDGNBVGY3TQOJQGE===",             // wrong padding length / not multiple of 8
        "JBSWY3DPEHPK3PX0",                  // invalid char '0'
        "JBSWY3DPEHPK3PX1",                  // invalid char '1'
        "JBSWY3DPEHPK3PX8",                  // invalid char '8'
        "JBSWY3DPEHPK3PX9",                  // invalid char '9'
        "JBSWY3DPEHPK3PXP\x00",              // NUL control char
        "GEZDGNBVGY3TQOJQGF",                // non-canonical trailing pad bits in 18th char
        &"A".repeat(220),                    // > 1024-bit max (> 128 bytes)
    ];

    for case in invalid_cases {
        assert!(
            !is_valid_base32_secret(case),
            "expected Base32 rejection for input: {case:?}"
        );
    }
}

#[test]
fn otpauth_parses_valid_totp_and_hotp_uris_with_sanitization() -> TestResult {
    let uri = "otpauth://totp/Example%20Corp:alice%40example.org?secret=jbsw-y3dp-ehpk-3pxp&issuer=GitHub&algorithm=SHA256&digits=8&period=60";
    let parsed = parse_otpauth_uri(uri)?;
    assert_eq!(parsed.otp_type, OtpType::Totp);
    assert_eq!(parsed.issuer, "GitHub");
    assert_eq!(parsed.account_name, "alice@example.org");
    assert_eq!(parsed.algorithm, HashAlgorithm::Sha256);
    assert_eq!(parsed.digits, 8);
    assert_eq!(parsed.period, 60);
    assert_eq!(parsed.counter, 0);
    assert_eq!(parsed.secret_base32_zeroizing().as_str(), "JBSWY3DPEHPK3PXP");

    // Debug output must redact secret.
    let dbg = format!("{parsed:?}");
    assert!(!dbg.contains("JBSWY3DPEHPK3PXP"));
    assert!(dbg.contains("[REDACTED]"));

    let hotp_uri =
        "otpauth://hotp/HardwareKey:admin?secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ&counter=42&algorithm=SHA512&digits=7";
    let parsed_hotp = parse_otpauth_uri(hotp_uri)?;
    assert_eq!(parsed_hotp.otp_type, OtpType::Hotp);
    assert_eq!(parsed_hotp.issuer, "HardwareKey");
    assert_eq!(parsed_hotp.account_name, "admin");
    assert_eq!(parsed_hotp.algorithm, HashAlgorithm::Sha512);
    assert_eq!(parsed_hotp.digits, 7);
    assert_eq!(parsed_hotp.counter, 42);

    // Percent-encoded control characters inside label are stripped cleanly.
    let ctrl_label_uri =
        "otpauth://totp/Safe%07Issuer:user%0Aname?secret=JBSWY3DPEHPK3PXP";
    let parsed_ctrl = parse_otpauth_uri(ctrl_label_uri)?;
    assert_eq!(parsed_ctrl.issuer, "SafeIssuer");
    assert_eq!(parsed_ctrl.account_name, "username");
    Ok(())
}

#[test]
fn otpauth_rejects_hostile_and_malformed_payloads() {
    let oversized = format!(
        "otpauth://totp/Issuer:{}?secret=JBSWY3DPEHPK3PXP",
        "a".repeat(2100)
    );

    let bad_uris = [
        "",
        "https://example.com/totp/a:b?secret=JBSWY3DPEHPK3PXP",
        "otpauth-migration://offline?data=abc",
        "otpauth://unknown/a:b?secret=JBSWY3DPEHPK3PXP",
        "otpauth://user:pass@totp/a:b?secret=JBSWY3DPEHPK3PXP",
        "otpauth://totp:8080/a:b?secret=JBSWY3DPEHPK3PXP",
        "otpauth://totp/a:b?secret=JBSWY3DPEHPK3PXP#frag",
        "otpauth://totp/?secret=JBSWY3DPEHPK3PXP",
        "otpauth://totp/a:b",                                              // missing secret
        "otpauth://totp/a:b?secret=JBSWY3DPEHPK3PXP&secret=JBSWY3DPEHPK3PXP", // duplicate secret
        "otpauth://totp/a:b?secret=JBSWY3DPEHPK3PXP&digits=5",
        "otpauth://totp/a:b?secret=JBSWY3DPEHPK3PXP&digits=9",
        "otpauth://totp/a:b?secret=JBSWY3DPEHPK3PXP&period=0",
        "otpauth://totp/a:b?secret=JBSWY3DPEHPK3PXP&period=999999",
        "otpauth://totp/a:b?secret=JBSWY3DPEHPK3PXP&algorithm=MD5",
        "otpauth://hotp/a:b?secret=JBSWY3DPEHPK3PXP",                      // missing counter
        "otpauth://hotp/a:b?secret=JBSWY3DPEHPK3PXP&counter=-1",
        "otpauth://totp/a:b?secret=JBSWY3DPEHPK3PXP\x00",
        "otpauth://totp/Bad%ZZLabel?secret=JBSWY3DPEHPK3PXP",
        oversized.as_str(),
    ];

    for bad in bad_uris {
        let res = parse_otpauth_uri(bad);
        assert!(
            matches!(
                res,
                Err(VaultError::InvalidOtpUri { .. } | VaultError::InvalidBase32Secret { .. })
            ),
            "expected rejection for URI: {bad:?}, got {res:?}"
        );
    }
}
