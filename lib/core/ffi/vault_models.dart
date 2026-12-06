import 'package:flutter/foundation.dart';

enum VaultOtpType { totp, hotp }

enum VaultHashAlgorithm { sha1, sha256, sha512 }

enum VaultRestoreMode { merge, replace }

enum VaultConflictChoice { keepLocal, useIncoming, keepBothAsNewCopy }

/// Secret-free vault status returned from Rust.
@immutable
final class VaultStatus {
  const VaultStatus({
    required this.exists,
    required this.isUnlocked,
    required this.biometricSlotPresent,
    required this.accountCount,
    required this.lockoutRemainingSeconds,
    required this.failedAttempts,
  });

  final bool exists;
  final bool isUnlocked;
  final bool biometricSlotPresent;
  final int accountCount;
  final int lockoutRemainingSeconds;
  final int failedAttempts;

  VaultStatus copyWith({
    bool? exists,
    bool? isUnlocked,
    bool? biometricSlotPresent,
    int? accountCount,
    int? lockoutRemainingSeconds,
    int? failedAttempts,
  }) => VaultStatus(
    exists: exists ?? this.exists,
    isUnlocked: isUnlocked ?? this.isUnlocked,
    biometricSlotPresent: biometricSlotPresent ?? this.biometricSlotPresent,
    accountCount: accountCount ?? this.accountCount,
    lockoutRemainingSeconds:
        lockoutRemainingSeconds ?? this.lockoutRemainingSeconds,
    failedAttempts: failedAttempts ?? this.failedAttempts,
  );
}

/// Secret-free account metadata displayed in the UI.
@immutable
final class AccountSummary {
  const AccountSummary({
    required this.id,
    required this.issuer,
    required this.accountName,
    required this.otpType,
    required this.algorithm,
    required this.digits,
    required this.period,
    required this.counter,
    required this.tags,
    required this.pinned,
    required this.updatedAt,
  });

  final String id;
  final String issuer;
  final String accountName;
  final VaultOtpType otpType;
  final VaultHashAlgorithm algorithm;
  final int digits;
  final int period;
  final int counter;
  final List<String> tags;
  final bool pinned;
  final int updatedAt;
}

/// Live computed OTP code and countdown metadata returned from Rust.
@immutable
final class LiveOtp {
  const LiveOtp({
    required this.accountId,
    required this.formattedCode,
    required this.rawCode,
    required this.periodSeconds,
    required this.remainingSeconds,
    required this.progress,
    required this.isExpiringSoon,
  });

  final String accountId;
  final String formattedCode;
  final String rawCode;
  final int periodSeconds;
  final int remainingSeconds;
  final double progress;
  final bool isExpiringSoon;
}

/// Transient one-way inbound input for adding a manual account.
@immutable
final class ManualAccountRequest {
  const ManualAccountRequest({
    required this.issuer,
    required this.accountName,
    required this.secretBase32,
    required this.otpType,
    required this.algorithm,
    required this.digits,
    required this.period,
    required this.counter,
    required this.tags,
  });

  final String issuer;
  final String accountName;
  final String secretBase32;
  final VaultOtpType otpType;
  final VaultHashAlgorithm algorithm;
  final int digits;
  final int period;
  final int counter;
  final List<String> tags;

  @override
  String toString() =>
      'ManualAccountRequest(issuer: $issuer, accountName: $accountName, '
      'secretBase32: [REDACTED], otpType: $otpType, algorithm: $algorithm, '
      'digits: $digits, period: $period, counter: $counter, tags: $tags)';
}

/// Non-secret metadata edit request for an existing account.
@immutable
final class AccountMetadataUpdate {
  const AccountMetadataUpdate({
    required this.id,
    required this.issuer,
    required this.accountName,
    required this.tags,
    required this.pinned,
  });

  final String id;
  final String issuer;
  final String accountName;
  final List<String> tags;
  final bool pinned;
}

/// Secret-free preview of a scanned or pasted `otpauth://` URI.
@immutable
final class ParsedOtpUriPreview {
  const ParsedOtpUriPreview({
    required this.issuer,
    required this.accountName,
    required this.otpType,
    required this.algorithm,
    required this.digits,
    required this.period,
    required this.counter,
  });

  final String issuer;
  final String accountName;
  final VaultOtpType otpType;
  final VaultHashAlgorithm algorithm;
  final int digits;
  final int period;
  final int counter;
}

/// Secret-free conflict record shown during Merge backup restore.
@immutable
final class RestoreConflict {
  const RestoreConflict({
    required this.accountId,
    required this.localIssuer,
    required this.localAccountName,
    required this.localUpdatedAt,
    required this.incomingIssuer,
    required this.incomingAccountName,
    required this.incomingUpdatedAt,
  });

  final String accountId;
  final String localIssuer;
  final String localAccountName;
  final int localUpdatedAt;
  final String incomingIssuer;
  final String incomingAccountName;
  final int incomingUpdatedAt;
}

/// Secret-free summary shown before executing backup restore.
@immutable
final class RestorePreview {
  const RestorePreview({
    required this.incomingTotal,
    required this.newAccounts,
    required this.conflicts,
  });

  final int incomingTotal;
  final int newAccounts;
  final List<RestoreConflict> conflicts;
}

/// Per-conflict choice passed to Merge backup restore.
@immutable
final class ConflictResolutionEntry {
  const ConflictResolutionEntry({
    required this.accountId,
    required this.choice,
  });

  final String accountId;
  final VaultConflictChoice choice;
}
