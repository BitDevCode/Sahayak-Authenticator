import 'dart:typed_data';

import 'package:sahayak/core/errors/app_failure.dart';
import 'package:sahayak/core/ffi/api/types.dart' as frb_types;
import 'package:sahayak/core/ffi/api/vault_api.dart' as frb_api;
import 'package:sahayak/core/ffi/frb_generated.dart';
import 'package:sahayak/core/ffi/vault_models.dart';

/// Abstract FFI contract between Flutter and `sahayak-bridge`.
///
/// Outbound results are strictly zero-secret DTOs; transient inbound passwords
/// and Base32 seeds are moved directly into Rust `Zeroizing<T>` buffers.
abstract interface class VaultBridgeClient {
  Future<VaultStatus> getVaultStatus({
    required String vaultPath,
    required String backoffPath,
  });

  Future<VaultStatus> createVault({
    required String vaultPath,
    required String backoffPath,
    required String masterPassword,
    required int nowUnixS,
  });

  Future<VaultStatus> unlockVaultWithPassword({
    required String vaultPath,
    required String backoffPath,
    required String masterPassword,
  });

  Future<void> lockVault();

  Future<void> changeMasterPassword({
    required String vaultPath,
    required String backoffPath,
    required String currentPassword,
    required String newPassword,
    required int nowUnixS,
  });

  Future<List<AccountSummary>> listAccounts();

  Future<List<LiveOtp>> computeLiveOtps({required int nowUnixS});

  Future<LiveOtp> incrementHotpCounter({
    required String vaultPath,
    required String accountId,
    required int nowUnixS,
  });

  bool validateBase32Secret({required String rawSecret});

  Future<ParsedOtpUriPreview> previewOtpauthUri({required String uri});

  Future<AccountSummary> addAccountFromUri({
    required String vaultPath,
    required String uri,
    required int nowUnixS,
  });

  Future<AccountSummary> addAccountManual({
    required String vaultPath,
    required ManualAccountRequest input,
    required int nowUnixS,
  });

  Future<AccountSummary> updateAccountMetadata({
    required String vaultPath,
    required AccountMetadataUpdate input,
    required int nowUnixS,
  });

  Future<void> softDeleteAccount({
    required String vaultPath,
    required String accountId,
    required int nowUnixS,
  });

  Future<Uint8List> exportEncryptedBackupBytes({
    required String backoffPath,
    required String confirmMasterPassword,
    required int nowUnixS,
  });

  Future<RestorePreview> inspectBackupForRestore({
    required String vaultPath,
    required Uint8List backupBytes,
    required String backupPassword,
  });

  Future<VaultStatus> executeBackupRestore({
    required String vaultPath,
    required String backoffPath,
    required Uint8List backupBytes,
    required String backupPassword,
    required VaultRestoreMode mode,
    required bool confirmReplace,
    required List<ConflictResolutionEntry> conflictResolutions,
    required int nowUnixS,
  });

  Future<void> disableBiometricSlot({
    required String vaultPath,
    required int nowUnixS,
  });
}

/// Initializes the generated `flutter_rust_bridge` native library once at startup.
Future<void> initializeRustBridge() => RustLib.init();

/// Concrete production `VaultBridgeClient` calling `flutter_rust_bridge` bindings.
final class FrbVaultBridgeClient implements VaultBridgeClient {
  const FrbVaultBridgeClient();

  @override
  Future<VaultStatus> getVaultStatus({
    required String vaultPath,
    required String backoffPath,
  }) => _guard(() async {
    final dto = await frb_api.getVaultStatus(
      vaultPath: vaultPath,
      backoffPath: backoffPath,
    );
    return _mapStatus(dto);
  });

  @override
  Future<VaultStatus> createVault({
    required String vaultPath,
    required String backoffPath,
    required String masterPassword,
    required int nowUnixS,
  }) => _guard(() async {
    final dto = await frb_api.createVault(
      vaultPath: vaultPath,
      backoffPath: backoffPath,
      masterPassword: masterPassword,
      nowUnixS: nowUnixS,
    );
    return _mapStatus(dto);
  });

  @override
  Future<VaultStatus> unlockVaultWithPassword({
    required String vaultPath,
    required String backoffPath,
    required String masterPassword,
  }) => _guard(() async {
    final dto = await frb_api.unlockVaultWithPassword(
      vaultPath: vaultPath,
      backoffPath: backoffPath,
      masterPassword: masterPassword,
    );
    return _mapStatus(dto);
  });

  @override
  Future<void> lockVault() => _guard(frb_api.lockVault);

  @override
  Future<void> changeMasterPassword({
    required String vaultPath,
    required String backoffPath,
    required String currentPassword,
    required String newPassword,
    required int nowUnixS,
  }) => _guard(
    () => frb_api.changeMasterPassword(
      vaultPath: vaultPath,
      backoffPath: backoffPath,
      currentPassword: currentPassword,
      newPassword: newPassword,
      nowUnixS: nowUnixS,
    ),
  );

  @override
  Future<List<AccountSummary>> listAccounts() => _guard(() async {
    final list = await frb_api.listAccounts();
    return list.map(_mapSummary).toList(growable: false);
  });

  @override
  Future<List<LiveOtp>> computeLiveOtps({required int nowUnixS}) =>
      _guard(() async {
        final list = await frb_api.computeLiveOtps(nowUnixS: nowUnixS);
        return list.map(_mapLiveOtp).toList(growable: false);
      });

  @override
  Future<LiveOtp> incrementHotpCounter({
    required String vaultPath,
    required String accountId,
    required int nowUnixS,
  }) => _guard(() async {
    final dto = await frb_api.incrementHotpCounter(
      vaultPath: vaultPath,
      accountId: accountId,
      nowUnixS: nowUnixS,
    );
    return _mapLiveOtp(dto);
  });

  @override
  bool validateBase32Secret({required String rawSecret}) =>
      frb_api.validateBase32Secret(rawSecret: rawSecret);

  @override
  Future<ParsedOtpUriPreview> previewOtpauthUri({required String uri}) =>
      _guard(() async {
        final dto = await frb_api.previewOtpauthUri(uri: uri);
        return ParsedOtpUriPreview(
          issuer: dto.issuer,
          accountName: dto.accountName,
          otpType: _mapOtpTypeFromFrb(dto.otpType),
          algorithm: _mapAlgorithmFromFrb(dto.algorithm),
          digits: dto.digits,
          period: dto.period,
          counter: dto.counter.toInt(),
        );
      });

  @override
  Future<AccountSummary> addAccountFromUri({
    required String vaultPath,
    required String uri,
    required int nowUnixS,
  }) => _guard(() async {
    final dto = await frb_api.addAccountFromUri(
      vaultPath: vaultPath,
      uri: uri,
      nowUnixS: nowUnixS,
    );
    return _mapSummary(dto);
  });

  @override
  Future<AccountSummary> addAccountManual({
    required String vaultPath,
    required ManualAccountRequest input,
    required int nowUnixS,
  }) => _guard(() async {
    final dto = await frb_api.addAccountManual(
      vaultPath: vaultPath,
      input: frb_types.AddAccountInputDto(
        issuer: input.issuer,
        accountName: input.accountName,
        secretBase32: input.secretBase32,
        otpType: _mapOtpTypeToFrb(input.otpType),
        algorithm: _mapAlgorithmToFrb(input.algorithm),
        digits: input.digits,
        period: input.period,
        counter: BigInt.from(input.counter),
        tags: input.tags,
      ),
      nowUnixS: nowUnixS,
    );
    return _mapSummary(dto);
  });

  @override
  Future<AccountSummary> updateAccountMetadata({
    required String vaultPath,
    required AccountMetadataUpdate input,
    required int nowUnixS,
  }) => _guard(() async {
    final dto = await frb_api.updateAccountMetadata(
      vaultPath: vaultPath,
      input: frb_types.UpdateAccountMetadataInputDto(
        id: input.id,
        issuer: input.issuer,
        accountName: input.accountName,
        tags: input.tags,
        pinned: input.pinned,
      ),
      nowUnixS: nowUnixS,
    );
    return _mapSummary(dto);
  });

  @override
  Future<void> softDeleteAccount({
    required String vaultPath,
    required String accountId,
    required int nowUnixS,
  }) => _guard(
    () => frb_api.softDeleteAccount(
      vaultPath: vaultPath,
      accountId: accountId,
      nowUnixS: nowUnixS,
    ),
  );

  @override
  Future<Uint8List> exportEncryptedBackupBytes({
    required String backoffPath,
    required String confirmMasterPassword,
    required int nowUnixS,
  }) => _guard(
    () => frb_api.exportEncryptedBackupBytes(
      backoffPath: backoffPath,
      confirmMasterPassword: confirmMasterPassword,
      nowUnixS: nowUnixS,
    ),
  );

  @override
  Future<RestorePreview> inspectBackupForRestore({
    required String vaultPath,
    required Uint8List backupBytes,
    required String backupPassword,
  }) => _guard(() async {
    final dto = await frb_api.inspectBackupForRestore(
      vaultPath: vaultPath,
      backupBytes: backupBytes,
      backupPassword: backupPassword,
    );
    return RestorePreview(
      incomingTotal: dto.incomingTotal,
      newAccounts: dto.newAccounts,
      conflicts: dto.conflicts
          .map(
            (c) => RestoreConflict(
              accountId: c.accountId,
              localIssuer: c.localIssuer,
              localAccountName: c.localAccountName,
              localUpdatedAt: c.localUpdatedAt,
              incomingIssuer: c.incomingIssuer,
              incomingAccountName: c.incomingAccountName,
              incomingUpdatedAt: c.incomingUpdatedAt,
            ),
          )
          .toList(growable: false),
    );
  });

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
  }) => _guard(() async {
    final dto = await frb_api.executeBackupRestore(
      vaultPath: vaultPath,
      backoffPath: backoffPath,
      backupBytes: backupBytes,
      backupPassword: backupPassword,
      mode: switch (mode) {
        VaultRestoreMode.merge => frb_types.RestoreModeDto.merge,
        VaultRestoreMode.replace => frb_types.RestoreModeDto.replace,
      },
      confirmReplace: confirmReplace,
      conflictResolutions: conflictResolutions
          .map(
            (entry) => frb_types.ConflictResolutionEntryDto(
              accountId: entry.accountId,
              choice: switch (entry.choice) {
                VaultConflictChoice.keepLocal =>
                  frb_types.ConflictResolutionChoiceDto.keepLocal,
                VaultConflictChoice.useIncoming =>
                  frb_types.ConflictResolutionChoiceDto.useIncoming,
                VaultConflictChoice.keepBothAsNewCopy =>
                  frb_types.ConflictResolutionChoiceDto.keepBothAsNewCopy,
              },
            ),
          )
          .toList(growable: false),
      nowUnixS: nowUnixS,
    );
    return _mapStatus(dto);
  });

  @override
  Future<void> disableBiometricSlot({
    required String vaultPath,
    required int nowUnixS,
  }) => _guard(
    () =>
        frb_api.disableBiometricSlot(vaultPath: vaultPath, nowUnixS: nowUnixS),
  );

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on frb_types.BridgeErrorDto catch (err) {
      throw _mapBridgeError(err);
    } on AppFailure {
      rethrow;
    } catch (_) {
      throw const UnexpectedVaultFailure();
    }
  }

  AppFailure _mapBridgeError(frb_types.BridgeErrorDto err) =>
      switch (err.kind) {
        frb_types.BridgeErrorKind.vaultAlreadyExists =>
          const VaultAlreadyExistsFailure(),
        frb_types.BridgeErrorKind.vaultNotFound => const VaultNotFoundFailure(),
        frb_types.BridgeErrorKind.vaultLocked => const VaultLockedFailure(),
        frb_types.BridgeErrorKind.authenticationFailed =>
          AuthenticationFailedFailure(
            failedAttempts: err.failedAttempts,
            lockoutRemainingSeconds: err.lockoutRemainingSeconds.toInt(),
          ),
        frb_types.BridgeErrorKind.lockedOut => LockedOutFailure(
          remainingSeconds: err.lockoutRemainingSeconds.toInt(),
        ),
        frb_types.BridgeErrorKind.integrityCheckFailed =>
          const IntegrityCheckFailure(),
        frb_types.BridgeErrorKind.unsupportedVaultVersion =>
          UnsupportedVaultVersionFailure(foundVersion: err.unsupportedVersion),
        frb_types.BridgeErrorKind.unsupportedCipher =>
          const UnsupportedCipherFailure(),
        frb_types.BridgeErrorKind.malformedEnvelope =>
          const MalformedEnvelopeFailure(),
        frb_types.BridgeErrorKind.biometricSlotUnavailable =>
          const BiometricSlotUnavailableFailure(),
        frb_types.BridgeErrorKind.invalidOtpUri => const InvalidOtpUriFailure(),
        frb_types.BridgeErrorKind.invalidBase32Secret =>
          const InvalidBase32SecretFailure(),
        frb_types.BridgeErrorKind.invalidAccountParameters =>
          const InvalidAccountParametersFailure(),
        frb_types.BridgeErrorKind.accountNotFound =>
          const AccountNotFoundFailure(),
        frb_types.BridgeErrorKind.weakPassword => WeakPasswordFailure(
          minLength: err.minLength,
        ),
        frb_types.BridgeErrorKind.replaceConfirmationRequired =>
          const ReplaceConfirmationRequiredFailure(),
        frb_types.BridgeErrorKind.cryptoError ||
        frb_types.BridgeErrorKind.backoffIntegrityError ||
        frb_types.BridgeErrorKind.ioError => const UnexpectedVaultFailure(),
      };

  VaultStatus _mapStatus(frb_types.VaultStatusDto dto) => VaultStatus(
    exists: dto.exists,
    isUnlocked: dto.isUnlocked,
    biometricSlotPresent: dto.biometricSlotPresent,
    accountCount: dto.accountCount,
    lockoutRemainingSeconds: dto.lockoutRemainingSeconds.toInt(),
    failedAttempts: dto.failedAttempts,
  );

  AccountSummary _mapSummary(frb_types.AccountSummaryDto dto) => AccountSummary(
    id: dto.id,
    issuer: dto.issuer,
    accountName: dto.accountName,
    otpType: _mapOtpTypeFromFrb(dto.otpType),
    algorithm: _mapAlgorithmFromFrb(dto.algorithm),
    digits: dto.digits,
    period: dto.period,
    counter: dto.counter.toInt(),
    tags: dto.tags,
    pinned: dto.pinned,
    updatedAt: dto.updatedAt,
  );

  LiveOtp _mapLiveOtp(frb_types.LiveOtpDto dto) => LiveOtp(
    accountId: dto.accountId,
    formattedCode: dto.formattedCode,
    rawCode: dto.rawCode,
    periodSeconds: dto.periodSeconds,
    remainingSeconds: dto.remainingSeconds,
    progress: dto.progress,
    isExpiringSoon: dto.isExpiringSoon,
  );

  VaultOtpType _mapOtpTypeFromFrb(frb_types.OtpTypeDto dto) => switch (dto) {
    frb_types.OtpTypeDto.totp => VaultOtpType.totp,
    frb_types.OtpTypeDto.hotp => VaultOtpType.hotp,
  };

  frb_types.OtpTypeDto _mapOtpTypeToFrb(VaultOtpType value) => switch (value) {
    VaultOtpType.totp => frb_types.OtpTypeDto.totp,
    VaultOtpType.hotp => frb_types.OtpTypeDto.hotp,
  };

  VaultHashAlgorithm _mapAlgorithmFromFrb(frb_types.HashAlgorithmDto dto) =>
      switch (dto) {
        frb_types.HashAlgorithmDto.sha1 => VaultHashAlgorithm.sha1,
        frb_types.HashAlgorithmDto.sha256 => VaultHashAlgorithm.sha256,
        frb_types.HashAlgorithmDto.sha512 => VaultHashAlgorithm.sha512,
      };

  frb_types.HashAlgorithmDto _mapAlgorithmToFrb(VaultHashAlgorithm value) =>
      switch (value) {
        VaultHashAlgorithm.sha1 => frb_types.HashAlgorithmDto.sha1,
        VaultHashAlgorithm.sha256 => frb_types.HashAlgorithmDto.sha256,
        VaultHashAlgorithm.sha512 => frb_types.HashAlgorithmDto.sha512,
      };
}
