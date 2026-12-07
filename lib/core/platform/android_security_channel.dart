import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:sahayak/core/errors/app_failure.dart';

enum DeviceBiometricCapability { available, noneEnrolled, unavailable }

enum CameraPermissionStatus { granted, denied, unavailable }

enum BiometricOutcomeStatus {
  success,
  keyInvalidated,
  userCancelled,
  unavailable,
  lockedOut,
  failed,
}

@immutable
final class BiometricOutcome {
  const BiometricOutcome({
    required this.status,
    this.securityLevel,
    this.message,
  });

  final BiometricOutcomeStatus status;
  final String? securityLevel;
  final String? message;
}

/// Typed platform channel contract mirroring Android `MainActivity`'s
/// `io.github.bitdevcode.sahayak/platform_security` MethodChannel.
abstract interface class AndroidSecurityChannel {
  Future<void> setFlagSecure({required bool enabled});

  Future<void> copySensitiveOtp({
    required String code,
    required String label,
    int clearAfterMs = 30000,
  });

  Future<void> clearSensitiveClipboard();

  Future<DeviceBiometricCapability> getBiometricCapability();

  Future<BiometricOutcome> enableBiometricUnlock({
    required String vaultPath,
    required int nowUnixS,
    required String promptTitle,
    required String promptSubtitle,
    required String negativeButtonText,
  });

  Future<BiometricOutcome> unlockWithBiometrics({
    required String vaultPath,
    required String backoffPath,
    required String promptTitle,
    required String promptSubtitle,
    required String negativeButtonText,
  });

  Future<bool> deleteBiometricKey({required String vaultPath});

  Future<String?> readActiveBiometricAlias({required String vaultPath});

  Future<void> cleanupStaleBiometricAlias({required String keyAlias});

  Future<bool> exportBackupViaSaf({
    required Uint8List bytes,
    String? suggestedFileName,
  });

  Future<Uint8List?> importBackupViaSaf();

  Future<Uint8List?> pickQrImageViaPhotoPicker();

  Future<CameraPermissionStatus> requestCameraPermission();
}

/// Production `MethodChannel` implementation talking to Kotlin security services.
final class MethodChannelAndroidSecurity implements AndroidSecurityChannel {
  const MethodChannelAndroidSecurity([MethodChannel? channel])
    : _channel =
          channel ??
          const MethodChannel('io.github.bitdevcode.sahayak/platform_security');

  final MethodChannel _channel;

  @override
  Future<void> setFlagSecure({required bool enabled}) async {
    try {
      await _channel.invokeMethod<bool>('setFlagSecure', {'enabled': enabled});
    } on MissingPluginException {
      // Non-Android host platforms (Linux/Windows/tests) gracefully no-op.
    }
  }

  @override
  Future<void> copySensitiveOtp({
    required String code,
    required String label,
    int clearAfterMs = 30000,
  }) async {
    try {
      await _channel.invokeMethod<bool>('copySensitiveOtp', {
        'code': code,
        'label': label,
        'clearAfterMs': clearAfterMs,
      });
    } on MissingPluginException {
      await Clipboard.setData(ClipboardData(text: code));
    } on PlatformException catch (ex) {
      throw PlatformSecurityFailure(
        code: ex.code,
        detail: ex.message ?? ex.code,
      );
    }
  }

  @override
  Future<void> clearSensitiveClipboard() async {
    try {
      await _channel.invokeMethod<void>('clearSensitiveClipboard');
    } on MissingPluginException {
      // Non-Android host platforms gracefully no-op.
    }
  }

  @override
  Future<DeviceBiometricCapability> getBiometricCapability() async {
    try {
      final raw = await _channel.invokeMethod<String>('getBiometricCapability');
      return switch (raw) {
        'available' => DeviceBiometricCapability.available,
        'none_enrolled' => DeviceBiometricCapability.noneEnrolled,
        _ => DeviceBiometricCapability.unavailable,
      };
    } on MissingPluginException {
      return DeviceBiometricCapability.unavailable;
    } on PlatformException {
      return DeviceBiometricCapability.unavailable;
    }
  }

  @override
  Future<BiometricOutcome> enableBiometricUnlock({
    required String vaultPath,
    required int nowUnixS,
    required String promptTitle,
    required String promptSubtitle,
    required String negativeButtonText,
  }) async {
    try {
      final response = await _channel
          .invokeMapMethod<String, Object?>('enableBiometricUnlock', {
            'vaultPath': vaultPath,
            'nowUnixS': nowUnixS,
            'promptTitle': promptTitle,
            'promptSubtitle': promptSubtitle,
            'negativeButtonText': negativeButtonText,
          });
      return BiometricOutcome(
        status: BiometricOutcomeStatus.success,
        securityLevel: response?['securityLevel'] as String?,
      );
    } on PlatformException catch (ex) {
      return _mapBiometricPlatformException(ex);
    } on MissingPluginException {
      return const BiometricOutcome(status: BiometricOutcomeStatus.unavailable);
    }
  }

  @override
  Future<BiometricOutcome> unlockWithBiometrics({
    required String vaultPath,
    required String backoffPath,
    required String promptTitle,
    required String promptSubtitle,
    required String negativeButtonText,
  }) async {
    try {
      await _channel.invokeMethod<bool>('unlockWithBiometrics', {
        'vaultPath': vaultPath,
        'backoffPath': backoffPath,
        'promptTitle': promptTitle,
        'promptSubtitle': promptSubtitle,
        'negativeButtonText': negativeButtonText,
      });
      return const BiometricOutcome(status: BiometricOutcomeStatus.success);
    } on PlatformException catch (ex) {
      return _mapBiometricPlatformException(ex);
    } on MissingPluginException {
      return const BiometricOutcome(status: BiometricOutcomeStatus.unavailable);
    }
  }

  @override
  Future<bool> deleteBiometricKey({required String vaultPath}) async {
    try {
      final deleted = await _channel.invokeMethod<bool>('deleteBiometricKey', {
        'vaultPath': vaultPath,
      });
      return deleted ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (ex) {
      throw PlatformSecurityFailure(
        code: ex.code,
        detail: ex.message ?? ex.code,
      );
    }
  }

  @override
  Future<String?> readActiveBiometricAlias({required String vaultPath}) async {
    try {
      return await _channel.invokeMethod<String>('readActiveBiometricAlias', {
        'vaultPath': vaultPath,
      });
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<void> cleanupStaleBiometricAlias({required String keyAlias}) async {
    try {
      await _channel.invokeMethod<bool>('cleanupStaleBiometricAlias', {
        'keyAlias': keyAlias,
      });
    } on MissingPluginException {
      // Graceful no-op outside Android.
    }
  }

  @override
  Future<bool> exportBackupViaSaf({
    required Uint8List bytes,
    String? suggestedFileName,
  }) async {
    try {
      final saved = await _channel.invokeMethod<bool>('exportBackupViaSaf', {
        'bytes': bytes,
        'suggestedFileName': suggestedFileName,
      });
      return saved ?? false;
    } on PlatformException catch (ex) {
      throw _mapSafPlatformException(ex);
    } on MissingPluginException {
      throw const PlatformSecurityFailure(
        code: 'unsupported',
        detail: 'SAF unavailable',
      );
    }
  }

  @override
  Future<Uint8List?> importBackupViaSaf() async {
    try {
      return await _channel.invokeMethod<Uint8List>('importBackupViaSaf');
    } on PlatformException catch (ex) {
      throw _mapSafPlatformException(ex);
    } on MissingPluginException {
      throw const PlatformSecurityFailure(
        code: 'unsupported',
        detail: 'SAF unavailable',
      );
    }
  }

  @override
  Future<Uint8List?> pickQrImageViaPhotoPicker() async {
    try {
      return await _channel.invokeMethod<Uint8List>(
        'pickQrImageViaPhotoPicker',
      );
    } on PlatformException catch (ex) {
      throw _mapSafPlatformException(ex);
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<CameraPermissionStatus> requestCameraPermission() async {
    try {
      final raw = await _channel.invokeMethod<String>(
        'requestCameraPermission',
      );
      return switch (raw) {
        'granted' => CameraPermissionStatus.granted,
        'denied' => CameraPermissionStatus.denied,
        _ => CameraPermissionStatus.unavailable,
      };
    } on MissingPluginException {
      return CameraPermissionStatus.unavailable;
    } on PlatformException {
      return CameraPermissionStatus.unavailable;
    }
  }

  BiometricOutcome _mapBiometricPlatformException(PlatformException ex) =>
      switch (ex.code) {
        'key_invalidated' => BiometricOutcome(
          status: BiometricOutcomeStatus.keyInvalidated,
          message: ex.message,
        ),
        'user_cancelled' => BiometricOutcome(
          status: BiometricOutcomeStatus.userCancelled,
          message: ex.message,
        ),
        'biometric_unavailable' => BiometricOutcome(
          status: BiometricOutcomeStatus.unavailable,
          message: ex.message,
        ),
        'locked_out' => BiometricOutcome(
          status: BiometricOutcomeStatus.lockedOut,
          message: ex.message,
        ),
        _ => BiometricOutcome(
          status: BiometricOutcomeStatus.failed,
          message: ex.message ?? ex.code,
        ),
      };

  AppFailure _mapSafPlatformException(PlatformException ex) {
    if (ex.code == 'file_too_large') {
      return const FileTooLargeFailure();
    }
    return PlatformSecurityFailure(
      code: ex.code,
      detail: ex.message ?? ex.code,
    );
  }
}
