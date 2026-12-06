import 'package:sahayak/l10n/generated/app_localizations.dart';

/// Exhaustive, secret-free failure hierarchy mapped from Rust `VaultError`
/// (`BridgeErrorDto`) and Android platform security channels.
sealed class AppFailure implements Exception {
  const AppFailure();

  /// Resolves a user-facing localized error description without leaking secrets.
  String localizedMessage(AppLocalizations l10n) => switch (this) {
    VaultAlreadyExistsFailure() => l10n.errorVaultAlreadyExists,
    VaultNotFoundFailure() => l10n.errorVaultNotFound,
    VaultLockedFailure() => l10n.errorVaultLocked,
    AuthenticationFailedFailure() => l10n.errorAuthenticationFailed,
    LockedOutFailure(:final remainingSeconds) => l10n.errorLockedOut(
      remainingSeconds,
    ),
    IntegrityCheckFailure() => l10n.errorIntegrityCheckFailed,
    UnsupportedVaultVersionFailure(:final foundVersion) =>
      l10n.errorUnsupportedVaultVersion(foundVersion),
    UnsupportedCipherFailure() => l10n.errorUnsupportedCipher,
    MalformedEnvelopeFailure() => l10n.errorMalformedEnvelope,
    BiometricSlotUnavailableFailure() => l10n.errorBiometricUnavailable,
    InvalidOtpUriFailure() => l10n.errorInvalidOtpUri,
    InvalidBase32SecretFailure() => l10n.errorInvalidBase32Secret,
    InvalidAccountParametersFailure() => l10n.errorInvalidAccountParameters,
    AccountNotFoundFailure() => l10n.errorAccountNotFound,
    WeakPasswordFailure(:final minLength) => l10n.errorWeakPassword(minLength),
    ReplaceConfirmationRequiredFailure() =>
      l10n.errorReplaceConfirmationRequired,
    FileTooLargeFailure() => l10n.errorFileTooLarge,
    PlatformSecurityFailure(:final detail) => l10n.errorPlatformSecurity(
      detail,
    ),
    UnexpectedVaultFailure() => l10n.errorUnexpected,
  };
}

final class VaultAlreadyExistsFailure extends AppFailure {
  const VaultAlreadyExistsFailure();
}

final class VaultNotFoundFailure extends AppFailure {
  const VaultNotFoundFailure();
}

final class VaultLockedFailure extends AppFailure {
  const VaultLockedFailure();
}

final class AuthenticationFailedFailure extends AppFailure {
  const AuthenticationFailedFailure({
    required this.failedAttempts,
    required this.lockoutRemainingSeconds,
  });

  final int failedAttempts;
  final int lockoutRemainingSeconds;
}

final class LockedOutFailure extends AppFailure {
  const LockedOutFailure({required this.remainingSeconds});

  final int remainingSeconds;
}

final class IntegrityCheckFailure extends AppFailure {
  const IntegrityCheckFailure();
}

final class UnsupportedVaultVersionFailure extends AppFailure {
  const UnsupportedVaultVersionFailure({required this.foundVersion});

  final int foundVersion;
}

final class UnsupportedCipherFailure extends AppFailure {
  const UnsupportedCipherFailure();
}

final class MalformedEnvelopeFailure extends AppFailure {
  const MalformedEnvelopeFailure();
}

final class BiometricSlotUnavailableFailure extends AppFailure {
  const BiometricSlotUnavailableFailure();
}

final class InvalidOtpUriFailure extends AppFailure {
  const InvalidOtpUriFailure();
}

final class InvalidBase32SecretFailure extends AppFailure {
  const InvalidBase32SecretFailure();
}

final class InvalidAccountParametersFailure extends AppFailure {
  const InvalidAccountParametersFailure();
}

final class AccountNotFoundFailure extends AppFailure {
  const AccountNotFoundFailure();
}

final class WeakPasswordFailure extends AppFailure {
  const WeakPasswordFailure({required this.minLength});

  final int minLength;
}

final class ReplaceConfirmationRequiredFailure extends AppFailure {
  const ReplaceConfirmationRequiredFailure();
}

final class FileTooLargeFailure extends AppFailure {
  const FileTooLargeFailure();
}

final class PlatformSecurityFailure extends AppFailure {
  const PlatformSecurityFailure({required this.code, required this.detail});

  final String code;
  final String detail;
}

final class UnexpectedVaultFailure extends AppFailure {
  const UnexpectedVaultFailure();
}
