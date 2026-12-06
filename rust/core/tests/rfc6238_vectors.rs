use sahayak_core::VaultError;
use sahayak_core::otp::totp::generate_totp;
use sahayak_core::otp::{HashAlgorithm, format_otp_code};

type TestResult = Result<(), Box<dyn std::error::Error>>;

/// Official RFC 6238 Appendix B test vectors across SHA-1, SHA-256, and SHA-512 (8 digits, T=30s).
#[test]
fn rfc6238_appendix_b_official_vectors() -> TestResult {
    let sha1_secret = b"12345678901234567890";
    let sha256_secret = b"12345678901234567890123456789012";
    let sha512_secret = b"1234567890123456789012345678901234567890123456789012345678901234";

    let vectors: [(i64, &str, &str, &str); 6] = [
        (59, "94287082", "46119246", "90693936"),
        (1_111_111_109, "07081804", "68084774", "25091201"),
        (1_111_111_111, "14050471", "67062674", "99943326"),
        (1_234_567_890, "89005924", "91819424", "93441116"),
        (2_000_000_000, "69279037", "90698825", "38618901"),
        (20_000_000_000, "65353130", "77737706", "47863826"),
    ];

    for (ts, want_sha1, want_sha256, want_sha512) in vectors {
        let got_sha1 = generate_totp(sha1_secret, ts, 30, HashAlgorithm::Sha1, 8)?;
        assert_eq!(got_sha1.raw_code, want_sha1, "SHA1 mismatch at ts={ts}");

        let got_sha256 = generate_totp(sha256_secret, ts, 30, HashAlgorithm::Sha256, 8)?;
        assert_eq!(
            got_sha256.raw_code, want_sha256,
            "SHA256 mismatch at ts={ts}"
        );

        let got_sha512 = generate_totp(sha512_secret, ts, 30, HashAlgorithm::Sha512, 8)?;
        assert_eq!(
            got_sha512.raw_code, want_sha512,
            "SHA512 mismatch at ts={ts}"
        );
    }
    Ok(())
}

/// Verifies clean 64-bit Unix timestamp progression directly across the Year 2038 boundary.
#[test]
fn totp_handles_year_2038_and_far_future_timestamps() -> TestResult {
    let secret = b"12345678901234567890";
    let pre_2038 = generate_totp(secret, i64::from(i32::MAX), 30, HashAlgorithm::Sha1, 6)?;
    let post_2038 = generate_totp(secret, i64::from(i32::MAX) + 1, 30, HashAlgorithm::Sha1, 6)?;
    assert_eq!(pre_2038.time_step, 71_582_788);
    assert_eq!(post_2038.time_step, 71_582_788);
    assert_eq!(pre_2038.raw_code, post_2038.raw_code);

    let next_step = generate_totp(secret, i64::from(i32::MAX) + 30, 30, HashAlgorithm::Sha1, 6)?;
    assert_eq!(next_step.time_step, 71_582_789);
    assert_eq!(next_step.raw_code.len(), 6);

    let year_2603 = generate_totp(secret, 20_000_000_000, 30, HashAlgorithm::Sha1, 8)?;
    assert_eq!(year_2603.raw_code, "65353130");
    assert_eq!(year_2603.formatted_code, "6535 3130");
    Ok(())
}

#[test]
fn totp_countdown_metadata_formatting_and_bounds() -> TestResult {
    let secret = b"12345678901234567890";

    let start = generate_totp(secret, 1_700_000_010, 30, HashAlgorithm::Sha1, 6)?;
    assert_eq!(start.remaining_seconds, 30);
    assert!(!start.is_expiring_soon);
    assert!((start.progress - 1.0).abs() < f64::EPSILON);

    let warning = generate_totp(secret, 1_700_000_036, 30, HashAlgorithm::Sha1, 6)?;
    assert_eq!(warning.remaining_seconds, 4);
    assert!(warning.is_expiring_soon);

    let custom_period = generate_totp(secret, 1_700_000_000, 60, HashAlgorithm::Sha256, 7)?;
    assert_eq!(custom_period.period_seconds, 60);
    assert_eq!(custom_period.raw_code.len(), 7);
    assert_eq!(custom_period.formatted_code.len(), 8);

    assert_eq!(format_otp_code("482910"), "482 910");
    assert_eq!(format_otp_code("4829103"), "482 9103");
    assert_eq!(format_otp_code("48291034"), "4829 1034");

    assert!(matches!(
        generate_totp(secret, -1, 30, HashAlgorithm::Sha1, 6),
        Err(VaultError::InvalidAccountParameters { .. })
    ));
    assert!(matches!(
        generate_totp(secret, 100, 0, HashAlgorithm::Sha1, 6),
        Err(VaultError::InvalidAccountParameters { .. })
    ));
    assert!(matches!(
        generate_totp(secret, 100, 86_401, HashAlgorithm::Sha1, 6),
        Err(VaultError::InvalidAccountParameters { .. })
    ));
    Ok(())
}
