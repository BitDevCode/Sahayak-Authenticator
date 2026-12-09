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

@immutable
final class DeviceDiagnostics {
  const DeviceDiagnostics({
    required this.androidSdkInt,
    required this.primaryAbi,
  });

  final int androidSdkInt;
  final String primaryAbi;
}

/// Typed platform channel contract mirroring Android `MainActivity`'s
/// `io.github.bitdevcode.sahayak/platform_security` MethodChannel.
abstract interface class AndroidSecurityChannel {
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

  Future<bool> captureActiveBiometricAliasForCleanup({
    required String vaultPath,
  });

  Future<bool> commitStaleBiometricCleanup({required bool deleteCaptured});

  Future<bool> exportBackupViaSaf({
    required Uint8List bytes,
    String? suggestedFileName,
  });

  Future<Uint8List?> importBackupViaSaf();

  Future<Uint8List?> pickQrImageViaPhotoPicker();

  Future<CameraPermissionStatus> requestCameraPermission();

  Future<bool> openExternalUrl({required String url});

  Future<bool> shareText({required String text, required String subject});

  Future<DeviceDiagnostics> getDeviceDiagnostics();

  Future<int> getElapsedRealtimeMs();

  Future<void> copyPlainText({required String text});
}

/// Production `MethodChannel` implementation talking to Kotlin security services.
final class MethodChannelAndroidSecurity implements AndroidSecurityChannel {
  const MethodChannelAndroidSecurity([MethodChannel? channel])
    : _channel =
          channel ??
          const MethodChannel('io.github.bitdevcode.sahayak/platform_security');

  final MethodChannel _channel;
  static final Stopwatch _fallbackMonotonicWatch = Stopwatch()..start();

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
  Future<bool> captureActiveBiometricAliasForCleanup({
    required String vaultPath,
  }) async {
    try {
      final captured = await _channel.invokeMethod<bool>(
        'captureActiveBiometricAliasForCleanup',
        {'vaultPath': vaultPath},
      );
      return captured ?? false;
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
  Future<bool> commitStaleBiometricCleanup({
    required bool deleteCaptured,
  }) async {
    try {
      final deleted = await _channel.invokeMethod<bool>(
        'commitStaleBiometricCleanup',
        {'deleteCaptured': deleteCaptured},
      );
      return deleted ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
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

  @override
  Future<bool> openExternalUrl({required String url}) async {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        uri.scheme.toLowerCase() != 'https' ||
        uri.host.isEmpty) {
      return false;
    }
    try {
      final opened = await _channel.invokeMethod<bool>('openExternalUrl', {
        'url': url,
      });
      return opened ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<bool> shareText({
    required String text,
    required String subject,
  }) async {
    if (text.trim().isEmpty) return false;
    try {
      final shared = await _channel.invokeMethod<bool>('shareText', {
        'text': text,
        'subject': subject,
      });
      return shared ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<DeviceDiagnostics> getDeviceDiagnostics() async {
    try {
      final map = await _channel.invokeMapMethod<String, Object?>(
        'getDeviceDiagnostics',
      );
      final sdk = map?['androidSdkInt'];
      final abi = map?['primaryAbi'];
      return DeviceDiagnostics(
        androidSdkInt: sdk is int ? sdk : 0,
        primaryAbi: abi is String && abi.isNotEmpty ? abi : 'unknown',
      );
    } on MissingPluginException {
      return const DeviceDiagnostics(androidSdkInt: 0, primaryAbi: 'unknown');
    } on PlatformException {
      return const DeviceDiagnostics(androidSdkInt: 0, primaryAbi: 'unknown');
    }
  }

  @override
  Future<int> getElapsedRealtimeMs() async {
    try {
      final elapsed = await _channel.invokeMethod<int>('getElapsedRealtimeMs');
      if (elapsed != null && elapsed >= 0) {
        return elapsed;
      }
    } on MissingPluginException {
      // Fall through to process-monotonic Stopwatch outside Android.
    } on PlatformException {
      // Fall through to process-monotonic Stopwatch on channel error.
    }
    return _fallbackMonotonicWatch.elapsedMilliseconds;
  }

  @override
  Future<void> copyPlainText({required String text}) =>
      Clipboard.setData(ClipboardData(text: text));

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
