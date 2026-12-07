import 'package:flutter/foundation.dart';
import 'package:sahayak/core/errors/app_failure.dart';
import 'package:sahayak/core/ffi/vault_models.dart';
import 'package:sahayak/core/platform/android_security_channel.dart';

/// Immutable authentication & lock session state for Sahayak.
@immutable
final class VaultSessionState {
  const VaultSessionState({
    required this.exists,
    required this.isUnlocked,
    required this.biometricSlotPresent,
    required this.biometricCapability,
    required this.accountCount,
    required this.lockoutRemainingSeconds,
    required this.failedAttempts,
    this.sessionEpoch = 0,
    this.biometricKeyInvalidated = false,
    this.isBusy = false,
    this.lastFailure,
  });

  factory VaultSessionState.fromStatus({
    required VaultStatus status,
    required DeviceBiometricCapability biometricCapability,
    int sessionEpoch = 0,
    bool biometricKeyInvalidated = false,
    AppFailure? lastFailure,
  }) => VaultSessionState(
    exists: status.exists,
    isUnlocked: status.isUnlocked,
    biometricSlotPresent: status.biometricSlotPresent,
    biometricCapability: biometricCapability,
    accountCount: status.accountCount,
    lockoutRemainingSeconds: status.lockoutRemainingSeconds,
    failedAttempts: status.failedAttempts,
    sessionEpoch: sessionEpoch,
    biometricKeyInvalidated: biometricKeyInvalidated,
    lastFailure: lastFailure,
  );

  final bool exists;
  final bool isUnlocked;
  final bool biometricSlotPresent;
  final DeviceBiometricCapability biometricCapability;
  final int accountCount;
  final int lockoutRemainingSeconds;
  final int failedAttempts;
  final int sessionEpoch;
  final bool biometricKeyInvalidated;
  final bool isBusy;
  final AppFailure? lastFailure;

  bool get isLockedOut => lockoutRemainingSeconds > 0;

  bool get canUseBiometrics =>
      biometricSlotPresent &&
      biometricCapability == DeviceBiometricCapability.available &&
      !biometricKeyInvalidated &&
      !isLockedOut;

  VaultSessionState copyWith({
    bool? exists,
    bool? isUnlocked,
    bool? biometricSlotPresent,
    DeviceBiometricCapability? biometricCapability,
    int? accountCount,
    int? lockoutRemainingSeconds,
    int? failedAttempts,
    int? sessionEpoch,
    bool? biometricKeyInvalidated,
    bool? isBusy,
    AppFailure? lastFailure,
    bool clearFailure = false,
  }) => VaultSessionState(
    exists: exists ?? this.exists,
    isUnlocked: isUnlocked ?? this.isUnlocked,
    biometricSlotPresent: biometricSlotPresent ?? this.biometricSlotPresent,
    biometricCapability: biometricCapability ?? this.biometricCapability,
    accountCount: accountCount ?? this.accountCount,
    lockoutRemainingSeconds:
        lockoutRemainingSeconds ?? this.lockoutRemainingSeconds,
    failedAttempts: failedAttempts ?? this.failedAttempts,
    sessionEpoch: sessionEpoch ?? this.sessionEpoch,
    biometricKeyInvalidated:
        biometricKeyInvalidated ?? this.biometricKeyInvalidated,
    isBusy: isBusy ?? this.isBusy,
    lastFailure: clearFailure ? null : (lastFailure ?? this.lastFailure),
  );
}

/// Formats lockout remaining seconds cleanly as `45s` or `14m 30s`.
String formatBackoffDuration(int totalSeconds) {
  final clamped = totalSeconds < 0 ? 0 : totalSeconds;
  final minutes = clamped ~/ 60;
  final seconds = clamped % 60;
  if (minutes <= 0) {
    return '${seconds}s';
  }
  final paddedSeconds = seconds.toString().padLeft(2, '0');
  return '${minutes}m ${paddedSeconds}s';
}
