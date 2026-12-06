use sahayak_core::VaultError;
use sahayak_core::otp::HashAlgorithm;
use sahayak_core::otp::hotp::generate_hotp;

type TestResult = Result<(), Box<dyn std::error::Error>>;

/// Official RFC 4226 Appendix D test vectors (HMAC-SHA1, 6 digits).
#[test]
fn rfc4226_appendix_d_official_vectors() -> TestResult {
    let secret = b"12345678901234567890";
    let expected: [(u64, &str); 10] = [
        (0, "755224"),
        (1, "287082"),
        (2, "359152"),
        (3, "969429"),
        (4, "338314"),
        (5, "254676"),
        (6, "287922"),
        (7, "162583"),
        (8, "399871"),
        (9, "520489"),
    ];

    for (counter, want) in expected {
        let got = generate_hotp(secret, counter, HashAlgorithm::Sha1, 6)?;
        assert_eq!(got, want, "RFC 4226 mismatch at counter={counter}");
    }
    Ok(())
}

#[test]
fn hotp_supports_seven_and_eight_digits_and_rejects_out_of_range() -> TestResult {
    let secret = b"12345678901234567890";

    let code_7 = generate_hotp(secret, 0, HashAlgorithm::Sha1, 7)?;
    assert_eq!(code_7.len(), 7);
    assert!(code_7.ends_with("755224"));

    let code_8 = generate_hotp(secret, 0, HashAlgorithm::Sha1, 8)?;
    assert_eq!(code_8.len(), 8);
    assert!(code_8.ends_with("755224"));

    assert!(matches!(
        generate_hotp(secret, 0, HashAlgorithm::Sha1, 5),
        Err(VaultError::InvalidAccountParameters { .. })
    ));
    assert!(matches!(
        generate_hotp(secret, 0, HashAlgorithm::Sha1, 9),
        Err(VaultError::InvalidAccountParameters { .. })
    ));
    assert!(matches!(
        generate_hotp(b"", 0, HashAlgorithm::Sha1, 6),
        Err(VaultError::InvalidAccountParameters { .. })
    ));
    Ok(())
}
