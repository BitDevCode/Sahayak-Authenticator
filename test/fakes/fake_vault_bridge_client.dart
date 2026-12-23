import 'dart:async';
import 'dart:typed_data';

import 'package:sahayak/core/errors/app_failure.dart';
import 'package:sahayak/core/ffi/vault_bridge_client.dart';
import 'package:sahayak/core/ffi/vault_models.dart';
import 'package:sahayak/core/platform/android_security_channel.dart';
import 'package:sahayak/features/account_editor/data/qr_image_decoder.dart';
import 'package:sahayak/features/vault_home/domain/vault_home_state.dart';

/// Deterministic in-memory `VaultBridgeClient` for Riverpod unit & widget tests.
final class FakeVaultBridgeClient implements VaultBridgeClient {
  FakeVaultBridgeClient({
    this.exists = false,
    this.isUnlocked = false,
    this.biometricSlotPresent = false,
    this.masterPassword = 'correct-horse-battery',
    this.lockoutRemainingSeconds = 0,
    this.failedAttempts = 0,
    this.dynamicTotpCodes = false,
    List<AccountSummary>? initialAccounts,
    Map<String, LiveOtp>? initialLiveOtps,
  }) : accounts = List<AccountSummary>.of(initialAccounts ?? const []),
       liveOtpsById = Map<String, LiveOtp>.of(initialLiveOtps ?? const {});

  bool exists;
  bool isUnlocked;
  bool biometricSlotPresent;
  String masterPassword;
  int lockoutRemainingSeconds;
  int failedAttempts;
  bool dynamicTotpCodes;
  final List<AccountSummary> accounts;
  final Map<String, LiveOtp> liveOtpsById;

  int lockCallCount = 0;
  int disableBiometricSlotCallCount = 0;
  int listAccountsCallCount = 0;
  int computeLiveOtpsCallCount = 0;
  final List<String> callLog = <String>[];
  List<String>? sharedOrderLog;
  AppFailure? nextDisableBiometricSlotFailure;
  Object? nextUpdateMetadataError;
  Object? nextIncrementHotpError;
  Object? nextSoftDeleteError;
  Object? nextAddManualError;
  Completer<void>? incrementHotpCompleter;
  RestorePreview nextRestorePreview = const RestorePreview(
    incomingTotal: 1,
    newAccounts: 1,
    conflicts: [],
  );

  VaultStatus _status() => VaultStatus(
    exists: exists,
    isUnlocked: isUnlocked,
    biometricSlotPresent: biometricSlotPresent,
    accountCount: accounts.length,
    lockoutRemainingSeconds: lockoutRemainingSeconds,
    failedAttempts: failedAttempts,
  );

  @override
  Future<VaultStatus> getVaultStatus({
    required String vaultPath,
    required String backoffPath,
  }) async => _status();

  @override
  Future<VaultStatus> createVault({
    required String vaultPath,
    required String backoffPath,
    required String masterPassword,
    required int nowUnixS,
  }) async {
    if (masterPassword.length < 12) {
      throw const WeakPasswordFailure(minLength: 12);
    }
    exists = true;
    isUnlocked = true;
    this.masterPassword = masterPassword;
    failedAttempts = 0;
    lockoutRemainingSeconds = 0;
    return _status();
  }

  @override
  Future<VaultStatus> unlockVaultWithPassword({
    required String vaultPath,
    required String backoffPath,
    required String masterPassword,
  }) async {
    if (lockoutRemainingSeconds > 0) {
      throw LockedOutFailure(remainingSeconds: lockoutRemainingSeconds);
    }
    if (masterPassword != this.masterPassword) {
      failedAttempts += 1;
      if (failedAttempts >= 5) {
        lockoutRemainingSeconds = failedAttempts == 5
            ? 30
            : (failedAttempts == 6 ? 120 : 900);
      }
      throw AuthenticationFailedFailure(
        failedAttempts: failedAttempts,
        lockoutRemainingSeconds: lockoutRemainingSeconds,
      );
    }
    isUnlocked = true;
    failedAttempts = 0;
    lockoutRemainingSeconds = 0;
    return _status();
  }

  @override
  Future<void> lockVault() async {
    lockCallCount += 1;
    callLog.add('lockVault');
    isUnlocked = false;
  }

  @override
  Future<void> changeMasterPassword({
    required String vaultPath,
    required String backoffPath,
    required String currentPassword,
    required String newPassword,
    required int nowUnixS,
  }) async {
    if (!isUnlocked) throw const VaultLockedFailure();
    if (currentPassword != masterPassword) {
      failedAttempts += 1;
      if (failedAttempts >= 5) {
        isUnlocked = false;
        lockoutRemainingSeconds = 30;
      }
      throw AuthenticationFailedFailure(
        failedAttempts: failedAttempts,
        lockoutRemainingSeconds: lockoutRemainingSeconds,
      );
    }
    if (newPassword.length < 12) {
      throw const WeakPasswordFailure(minLength: 12);
    }
    masterPassword = newPassword;
  }

  @override
  Future<List<AccountSummary>> listAccounts() async {
    listAccountsCallCount += 1;
    if (!isUnlocked) throw const VaultLockedFailure();
    return List<AccountSummary>.unmodifiable(accounts);
  }

  @override
  Future<List<LiveOtp>> computeLiveOtps({required int nowUnixS}) async {
    computeLiveOtpsCallCount += 1;
    if (!isUnlocked) throw const VaultLockedFailure();
    return accounts.map((acc) {
      final preset = liveOtpsById[acc.id];
      if (preset != null) return preset;
      if (dynamicTotpCodes &&
          acc.otpType == VaultOtpType.totp &&
          acc.period > 0) {
        final step = nowUnixS ~/ acc.period;
        final remaining = acc.period - (nowUnixS % acc.period);
        final mod = acc.digits == 8 ? 100000000 : 1000000;
        final raw = ((step * 7919 + 482910) % mod).toString().padLeft(
          acc.digits,
          '0',
        );
        return LiveOtp(
          accountId: acc.id,
          formattedCode: formatGroupedOtpCode(raw),
          rawCode: raw,
          periodSeconds: acc.period,
          remainingSeconds: remaining,
          progress: remaining / acc.period,
          isExpiringSoon: remaining < 5,
        );
      }
      final raw = acc.digits == 8 ? '48291034' : '482910';
      return LiveOtp(
        accountId: acc.id,
        formattedCode: formatGroupedOtpCode(raw),
        rawCode: raw,
        periodSeconds: acc.period,
        remainingSeconds: 20,
        progress: 20 / acc.period,
        isExpiringSoon: false,
      );
    }).toList();
  }

  @override
  Future<LiveOtp> incrementHotpCounter({
    required String vaultPath,
    required String accountId,
    required int nowUnixS,
  }) async {
    if (incrementHotpCompleter != null) {
      await incrementHotpCompleter!.future;
    }
    final err = nextIncrementHotpError;
    if (err != null) {
      nextIncrementHotpError = null;
      throw err;
    }
    if (!isUnlocked) throw const VaultLockedFailure();
    final idx = accounts.indexWhere((a) => a.id == accountId);
    if (idx < 0) throw const AccountNotFoundFailure();
    final acc = accounts[idx];
    final updated = AccountSummary(
      id: acc.id,
      issuer: acc.issuer,
      accountName: acc.accountName,
      otpType: acc.otpType,
      algorithm: acc.algorithm,
      digits: acc.digits,
      period: acc.period,
      counter: acc.counter + 1,
      tags: acc.tags,
      pinned: acc.pinned,
      updatedAt: nowUnixS,
    );
    accounts[idx] = updated;
    final nextOtp = LiveOtp(
      accountId: acc.id,
      formattedCode: '287 082',
      rawCode: '287082',
      periodSeconds: 0,
      remainingSeconds: 0,
      progress: 1,
      isExpiringSoon: false,
    );
    liveOtpsById[acc.id] = nextOtp;
    return nextOtp;
  }

  @override
  bool validateBase32Secret({required String rawSecret}) {
    final normalized = rawSecret
        .replaceAll(RegExp(r'[\s-]'), '')
        .toUpperCase()
        .replaceAll('=', '');
    if (normalized.length < 8) return false;
    return RegExp(r'^[A-Z2-7]+$').hasMatch(normalized);
  }

  @override
  Future<ParsedOtpUriPreview> previewOtpauthUri({required String uri}) async {
    if (!uri.startsWith('otpauth://')) {
      throw const InvalidOtpUriFailure();
    }
    return const ParsedOtpUriPreview(
      issuer: 'GitHub',
      accountName: 'bitdevcode',
      otpType: VaultOtpType.totp,
      algorithm: VaultHashAlgorithm.sha1,
      digits: 6,
      period: 30,
      counter: 0,
    );
  }

  @override
  Future<AccountSummary> addAccountFromUri({
    required String vaultPath,
    required String uri,
    required int nowUnixS,
  }) async {
    if (!isUnlocked) throw const VaultLockedFailure();
    final preview = await previewOtpauthUri(uri: uri);
    final summary = AccountSummary(
      id: 'acc-${accounts.length + 1}',
      issuer: preview.issuer,
      accountName: preview.accountName,
      otpType: preview.otpType,
      algorithm: preview.algorithm,
      digits: preview.digits,
      period: preview.period,
      counter: preview.counter,
      tags: const [],
      pinned: false,
      updatedAt: nowUnixS,
    );
    accounts.add(summary);
    return summary;
  }

  @override
  Future<AccountSummary> addAccountManual({
    required String vaultPath,
    required ManualAccountRequest input,
    required int nowUnixS,
  }) async {
    final err = nextAddManualError;
    if (err != null) {
      nextAddManualError = null;
      throw err;
    }
    if (!isUnlocked) throw const VaultLockedFailure();
    if (!validateBase32Secret(rawSecret: input.secretBase32)) {
      throw const InvalidBase32SecretFailure();
    }
    final summary = AccountSummary(
      id: 'acc-${accounts.length + 1}',
      issuer: input.issuer,
      accountName: input.accountName,
      otpType: input.otpType,
      algorithm: input.algorithm,
      digits: input.digits,
      period: input.period,
      counter: input.counter,
      tags: input.tags,
      pinned: false,
      updatedAt: nowUnixS,
    );
    accounts.add(summary);
    return summary;
  }

  @override
  Future<AccountSummary> updateAccountMetadata({
    required String vaultPath,
    required AccountMetadataUpdate input,
    required int nowUnixS,
  }) async {
    final err = nextUpdateMetadataError;
    if (err != null) {
      nextUpdateMetadataError = null;
      throw err;
    }
    if (!isUnlocked) throw const VaultLockedFailure();
    final idx = accounts.indexWhere((a) => a.id == input.id);
    if (idx < 0) throw const AccountNotFoundFailure();
    final prev = accounts[idx];
    final updated = AccountSummary(
      id: prev.id,
      issuer: input.issuer,
      accountName: input.accountName,
      otpType: prev.otpType,
      algorithm: prev.algorithm,
      digits: prev.digits,
      period: prev.period,
      counter: prev.counter,
      tags: input.tags,
      pinned: input.pinned,
      updatedAt: nowUnixS,
    );
    accounts[idx] = updated;
    return updated;
  }

  @override
  Future<void> softDeleteAccount({
    required String vaultPath,
    required String accountId,
    required int nowUnixS,
  }) async {
    final err = nextSoftDeleteError;
    if (err != null) {
      nextSoftDeleteError = null;
      throw err;
    }
    if (!isUnlocked) throw const VaultLockedFailure();
    accounts.removeWhere((a) => a.id == accountId);
  }

  @override
  Future<Uint8List> exportEncryptedBackupBytes({
    required String backoffPath,
    required String confirmMasterPassword,
    required int nowUnixS,
  }) async {
    if (!isUnlocked) throw const VaultLockedFailure();
    if (confirmMasterPassword != masterPassword) {
      failedAttempts += 1;
      throw AuthenticationFailedFailure(
        failedAttempts: failedAttempts,
        lockoutRemainingSeconds: 0,
      );
    }
    return Uint8List.fromList('SHYK_BACKUP'.codeUnits);
  }

  @override
  Future<RestorePreview> inspectBackupForRestore({
    required String vaultPath,
    required Uint8List backupBytes,
    required String backupPassword,
  }) async {
    if (backupPassword != masterPassword) {
      throw const AuthenticationFailedFailure(
        failedAttempts: 1,
        lockoutRemainingSeconds: 0,
      );
    }
    return nextRestorePreview;
  }

  @override
  Future<VaultStatus> executeBackupRestore({
    required String vaultPath,
    required String backoffPath,
    required Uint8List backupBytes,
    required String backupPassword,
    required VaultRestoreMode mode,
    required bool confirmReplace,
    required List<ConflictResolutionEntry> conflictResolutions,
    required int nowUnixS,
  }) async {
    if (exists && !isUnlocked) {
      throw const VaultLockedFailure();
    }
    if (mode == VaultRestoreMode.replace && !confirmReplace) {
      throw const ReplaceConfirmationRequiredFailure();
    }
    exists = true;
    isUnlocked = true;
    if (mode == VaultRestoreMode.replace) {
      biometricSlotPresent = false;
      accounts
        ..clear()
        ..add(
          AccountSummary(
            id: 'restored-1',
            issuer: 'Proton',
            accountName: 'restored@example.org',
            otpType: VaultOtpType.totp,
            algorithm: VaultHashAlgorithm.sha1,
            digits: 6,
            period: 30,
            counter: 0,
            tags: const ['Mail'],
            pinned: false,
            updatedAt: nowUnixS,
          ),
        );
    } else {
      accounts.add(
        AccountSummary(
          id: 'merged-${accounts.length + 1}',
          issuer: 'Fastmail',
          accountName: 'merged@example.org',
          otpType: VaultOtpType.totp,
          algorithm: VaultHashAlgorithm.sha1,
          digits: 6,
          period: 30,
          counter: 0,
          tags: const [],
          pinned: false,
          updatedAt: nowUnixS,
        ),
      );
    }
    return _status();
  }

  @override
  Future<void> disableBiometricSlot({
    required String vaultPath,
    required int nowUnixS,
  }) async {
    disableBiometricSlotCallCount += 1;
    callLog.add('disableBiometricSlot');
    sharedOrderLog?.add('disableBiometricSlot');
    final failure = nextDisableBiometricSlotFailure;
    if (failure != null) {
      nextDisableBiometricSlotFailure = null;
      throw failure;
    }
    biometricSlotPresent = false;
  }
}

/// Deterministic in-memory `AndroidSecurityChannel` for unit & widget tests.
final class FakeAndroidSecurityChannel implements AndroidSecurityChannel {
  FakeAndroidSecurityChannel({
    this.capability = DeviceBiometricCapability.available,
    this.nextBiometricUnlockOutcome = const BiometricOutcome(
      status: BiometricOutcomeStatus.success,
    ),
    this.nextBiometricEnableOutcome = const BiometricOutcome(
      status: BiometricOutcomeStatus.success,
      securityLevel: 'strongbox',
    ),
    this.activeAlias = 'sahayak_bio_v1_active',
    this.nextCameraPermissionStatus = CameraPermissionStatus.granted,
    this.deviceDiagnostics = const DeviceDiagnostics(
      androidSdkInt: 34,
      primaryAbi: 'arm64-v8a',
    ),
  });

  DeviceBiometricCapability capability;
  BiometricOutcome nextBiometricUnlockOutcome;
  BiometricOutcome nextBiometricEnableOutcome;
  String? activeAlias;
  CameraPermissionStatus nextCameraPermissionStatus;
  DeviceDiagnostics deviceDiagnostics;
  bool nextOpenExternalUrlResult = true;
  bool nextShareTextResult = true;
  Uint8List? nextSafImportBytes;
  Uint8List? nextQrImageBytes;
  Future<Uint8List?> Function()? onImportBackupViaSaf;
  Future<Uint8List?> Function()? onPickQrImage;
  int elapsedRealtimeMs = 1000;
  int Function()? elapsedRealtimeMsClock;

  String? lastCopiedCode;
  String? lastCopiedPlainText;
  String? lastExportedFileName;
  String? lastOpenedUrl;
  String? lastSharedText;
  String? lastSharedSubject;
  Object? nextCopySensitiveOtpError;
  int clearClipboardCallCount = 0;
  final List<String> callLog = <String>[];
  final List<String> cleanedAliases = <String>[];
  List<String>? sharedOrderLog;
  String? _capturedStaleAlias;

  @override
  Future<void> copySensitiveOtp({
    required String code,
    required String label,
    int clearAfterMs = 30000,
  }) async {
    final err = nextCopySensitiveOtpError;
    if (err != null) {
      nextCopySensitiveOtpError = null;
      throw err;
    }
    lastCopiedCode = code;
    callLog.add('copySensitiveOtp:$code');
  }

  @override
  Future<void> clearSensitiveClipboard() async {
    clearClipboardCallCount += 1;
    callLog.add('clearSensitiveClipboard');
  }

  @override
  Future<DeviceBiometricCapability> getBiometricCapability() async =>
      capability;

  @override
  Future<BiometricOutcome> enableBiometricUnlock({
    required String vaultPath,
    required int nowUnixS,
    required String promptTitle,
    required String promptSubtitle,
    required String negativeButtonText,
  }) async {
    callLog.add('enableBiometricUnlock');
    return nextBiometricEnableOutcome;
  }

  @override
  Future<BiometricOutcome> unlockWithBiometrics({
    required String vaultPath,
    required String backoffPath,
    required String promptTitle,
    required String promptSubtitle,
    required String negativeButtonText,
  }) async {
    callLog.add('unlockWithBiometrics');
    return nextBiometricUnlockOutcome;
  }

  @override
  Future<bool> deleteBiometricKey({required String vaultPath}) async {
    callLog.add('deleteBiometricKey');
    sharedOrderLog?.add('deleteBiometricKey');
    activeAlias = null;
    return true;
  }

  @override
  Future<bool> captureActiveBiometricAliasForCleanup({
    required String vaultPath,
  }) async {
    callLog.add('captureActiveBiometricAliasForCleanup');
    sharedOrderLog?.add('captureActiveBiometricAliasForCleanup');
    _capturedStaleAlias = activeAlias;
    return _capturedStaleAlias != null;
  }

  @override
  Future<bool> commitStaleBiometricCleanup({
    required bool deleteCaptured,
  }) async {
    callLog.add('commitStaleBiometricCleanup:$deleteCaptured');
    sharedOrderLog?.add('commitStaleBiometricCleanup:$deleteCaptured');
    final alias = _capturedStaleAlias;
    _capturedStaleAlias = null;
    if (deleteCaptured && alias != null) {
      cleanedAliases.add(alias);
      if (activeAlias == alias) {
        activeAlias = null;
      }
      return true;
    }
    return false;
  }

  @override
  Future<bool> exportBackupViaSaf({
    required Uint8List bytes,
    String? suggestedFileName,
  }) async {
    lastExportedFileName = suggestedFileName;
    callLog.add('exportBackupViaSaf');
    return true;
  }

  @override
  Future<Uint8List?> importBackupViaSaf() async {
    if (onImportBackupViaSaf != null) {
      return onImportBackupViaSaf!();
    }
    return nextSafImportBytes;
  }

  @override
  Future<Uint8List?> pickQrImageViaPhotoPicker() async {
    if (onPickQrImage != null) {
      return onPickQrImage!();
    }
    return nextQrImageBytes;
  }

  @override
  Future<CameraPermissionStatus> requestCameraPermission() async {
    callLog.add('requestCameraPermission');
    return nextCameraPermissionStatus;
  }

  @override
  Future<bool> openExternalUrl({required String url}) async {
    lastOpenedUrl = url;
    callLog.add('openExternalUrl:$url');
    return nextOpenExternalUrlResult;
  }

  @override
  Future<bool> shareText({
    required String text,
    required String subject,
  }) async {
    lastSharedText = text;
    lastSharedSubject = subject;
    callLog.add('shareText');
    return nextShareTextResult;
  }

  @override
  Future<DeviceDiagnostics> getDeviceDiagnostics() async {
    callLog.add('getDeviceDiagnostics');
    return deviceDiagnostics;
  }

  @override
  Future<int> getElapsedRealtimeMs() async =>
      elapsedRealtimeMsClock?.call() ?? elapsedRealtimeMs;

  @override
  Future<void> copyPlainText({required String text}) async {
    lastCopiedPlainText = text;
    callLog.add('copyPlainText');
  }
}

final class FakeQrImageDecoder implements QrImageDecoder {
  FakeQrImageDecoder({this.decodedText, this.errorToThrow});

  String? decodedText;
  Object? errorToThrow;

  @override
  Future<String?> decodeQrFromImageBytes(Uint8List imageBytes) async {
    final err = errorToThrow;
    if (err != null) {
      throw err;
    }
    return decodedText;
  }
}
