import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sahayak/core/errors/app_failure.dart';
import 'package:sahayak/core/ffi/vault_models.dart';
import 'package:sahayak/core/lifecycle/vault_lifecycle_observer.dart';
import 'package:sahayak/core/platform/android_security_channel.dart';
import 'package:sahayak/core/providers/core_providers.dart';
import 'package:sahayak/features/auth_lock/presentation/vault_session_controller.dart';
import 'package:sahayak/features/vault_home/presentation/vault_home_controller.dart';

@immutable
final class SettingsBackupState {
  const SettingsBackupState({this.isBusy = false, this.lastFailure});

  final bool isBusy;
  final AppFailure? lastFailure;

  SettingsBackupState copyWith({
    bool? isBusy,
    AppFailure? lastFailure,
    bool clearFailure = false,
  }) => SettingsBackupState(
    isBusy: isBusy ?? this.isBusy,
    lastFailure: clearFailure ? null : (lastFailure ?? this.lastFailure),
  );
}

final settingsBackupControllerProvider =
    NotifierProvider<SettingsBackupController, SettingsBackupState>(
      SettingsBackupController.new,
    );

/// Formats default SAF backup filename: `sahayak-backup-YYYYMMDD-HHMM.sahayak`.
String buildDefaultBackupFileName(DateTime timestamp) {
  final y = timestamp.year.toString().padLeft(4, '0');
  final m = timestamp.month.toString().padLeft(2, '0');
  final d = timestamp.day.toString().padLeft(2, '0');
  final hh = timestamp.hour.toString().padLeft(2, '0');
  final mm = timestamp.minute.toString().padLeft(2, '0');
  return 'sahayak-backup-$y$m$d-$hh$mm.sahayak';
}

/// Coordinates biometric enrollment/disable, password rotation, SAF export,
/// and Merge/Replace backup restore workflows.
final class SettingsBackupController extends Notifier<SettingsBackupState> {
  @override
  SettingsBackupState build() => const SettingsBackupState();

  Future<AppFailure?> setBiometricsEnabled({
    required bool enabled,
    required String promptTitle,
    required String promptSubtitle,
    required String negativeButtonText,
  }) async {
    state = state.copyWith(isBusy: true, clearFailure: true);
    final paths = ref.read(vaultPathsProvider);
    final security = ref.read(androidSecurityChannelProvider);
    final bridge = ref.read(vaultBridgeClientProvider);
    final clock = ref.read(unixClockProvider);

    try {
      if (enabled) {
        final outcome = await security.enableBiometricUnlock(
          vaultPath: paths.vaultFilePath,
          nowUnixS: clock(),
          promptTitle: promptTitle,
          promptSubtitle: promptSubtitle,
          negativeButtonText: negativeButtonText,
        );
        if (!ref.mounted) return null;
        if (outcome.status == BiometricOutcomeStatus.userCancelled) {
          state = state.copyWith(isBusy: false);
          return null;
        }
        if (outcome.status != BiometricOutcomeStatus.success) {
          final failure = outcome.status == BiometricOutcomeStatus.unavailable
              ? const BiometricSlotUnavailableFailure()
              : PlatformSecurityFailure(
                  code: outcome.status.name,
                  detail: outcome.message ?? outcome.status.name,
                );
          state = state.copyWith(isBusy: false, lastFailure: failure);
          return failure;
        }
      } else {
        final captured = await security.captureActiveBiometricAliasForCleanup(
          vaultPath: paths.vaultFilePath,
        );
        if (!ref.mounted) {
          if (captured) {
            await security.commitStaleBiometricCleanup(deleteCaptured: false);
          }
          return null;
        }
        try {
          await bridge.disableBiometricSlot(
            vaultPath: paths.vaultFilePath,
            nowUnixS: clock(),
          );
        } catch (_) {
          if (captured) {
            await security.commitStaleBiometricCleanup(deleteCaptured: false);
          }
          rethrow;
        }
        if (captured) {
          await security.commitStaleBiometricCleanup(deleteCaptured: true);
        }
        if (!ref.mounted) return null;
      }

      await ref.read(vaultSessionProvider.notifier).refreshStatus();
      if (!ref.mounted) return null;
      state = state.copyWith(isBusy: false, clearFailure: true);
      return null;
    } on AppFailure catch (failure) {
      if (!ref.mounted) return failure;
      state = state.copyWith(isBusy: false, lastFailure: failure);
      return failure;
    } catch (_) {
      const failure = UnexpectedVaultFailure();
      if (!ref.mounted) return failure;
      state = state.copyWith(isBusy: false, lastFailure: failure);
      return failure;
    }
  }

  Future<AppFailure?> changeMasterPassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    state = state.copyWith(isBusy: true, clearFailure: true);
    final paths = ref.read(vaultPathsProvider);
    final bridge = ref.read(vaultBridgeClientProvider);
    final security = ref.read(androidSecurityChannelProvider);
    final clock = ref.read(unixClockProvider);

    try {
      await bridge.changeMasterPassword(
        vaultPath: paths.vaultFilePath,
        backoffPath: paths.backoffStatePath,
        currentPassword: currentPassword,
        newPassword: newPassword,
        nowUnixS: clock(),
      );
      if (!ref.mounted) return null;
      await ref.read(vaultSessionProvider.notifier).refreshStatus();
      if (!ref.mounted) return null;
      state = state.copyWith(isBusy: false, clearFailure: true);
      return null;
    } on AppFailure catch (failure) {
      if (!ref.mounted) return failure;
      if (failure is LockedOutFailure ||
          (failure is AuthenticationFailedFailure &&
              failure.lockoutRemainingSeconds > 0)) {
        ref.invalidate(vaultHomeControllerProvider);
        await security.clearSensitiveClipboard();
        await ref.read(vaultSessionProvider.notifier).refreshStatus();
      }
      if (!ref.mounted) return failure;
      state = state.copyWith(isBusy: false, lastFailure: failure);
      return failure;
    } catch (_) {
      const failure = UnexpectedVaultFailure();
      if (!ref.mounted) return failure;
      state = state.copyWith(isBusy: false, lastFailure: failure);
      return failure;
    }
  }

  Future<(bool saved, AppFailure? failure)> exportEncryptedBackup({
    required String confirmMasterPassword,
  }) async {
    state = state.copyWith(isBusy: true, clearFailure: true);
    final paths = ref.read(vaultPathsProvider);
    final bridge = ref.read(vaultBridgeClientProvider);
    final security = ref.read(androidSecurityChannelProvider);
    final clock = ref.read(unixClockProvider);

    try {
      final nowS = clock();
      final bytes = await bridge.exportEncryptedBackupBytes(
        backoffPath: paths.backoffStatePath,
        confirmMasterPassword: confirmMasterPassword,
        nowUnixS: nowS,
      );
      if (!ref.mounted) return (false, null);

      final fileName = buildDefaultBackupFileName(
        DateTime.fromMillisecondsSinceEpoch(nowS * 1000),
      );
      final saved = await ref
          .read(externalPickerInFlightProvider.notifier)
          .runGuarded(
            () => security.exportBackupViaSaf(
              bytes: bytes,
              suggestedFileName: fileName,
            ),
          );
      if (!ref.mounted) return (saved, null);
      state = state.copyWith(isBusy: false, clearFailure: true);
      return (saved, null);
    } on AppFailure catch (failure) {
      if (!ref.mounted) return (false, failure);
      if (failure is LockedOutFailure ||
          (failure is AuthenticationFailedFailure &&
              failure.lockoutRemainingSeconds > 0)) {
        ref.invalidate(vaultHomeControllerProvider);
        await security.clearSensitiveClipboard();
        await ref.read(vaultSessionProvider.notifier).refreshStatus();
      }
      if (!ref.mounted) return (false, failure);
      state = state.copyWith(isBusy: false, lastFailure: failure);
      return (false, failure);
    } catch (_) {
      const failure = UnexpectedVaultFailure();
      if (!ref.mounted) return (false, failure);
      state = state.copyWith(isBusy: false, lastFailure: failure);
      return (false, failure);
    }
  }

  Future<Uint8List?> pickBackupBytesViaSaf() => ref
      .read(externalPickerInFlightProvider.notifier)
      .runGuarded(
        () => ref.read(androidSecurityChannelProvider).importBackupViaSaf(),
      );

  Future<(RestorePreview? preview, AppFailure? failure)> inspectBackup({
    required Uint8List backupBytes,
    required String backupPassword,
  }) async {
    state = state.copyWith(isBusy: true, clearFailure: true);
    final paths = ref.read(vaultPathsProvider);
    final bridge = ref.read(vaultBridgeClientProvider);
    try {
      final preview = await bridge.inspectBackupForRestore(
        vaultPath: paths.vaultFilePath,
        backupBytes: backupBytes,
        backupPassword: backupPassword,
      );
      if (!ref.mounted) return (preview, null);
      state = state.copyWith(isBusy: false, clearFailure: true);
      return (preview, null);
    } on AppFailure catch (failure) {
      if (!ref.mounted) return (null, failure);
      state = state.copyWith(isBusy: false, lastFailure: failure);
      return (null, failure);
    } catch (_) {
      const failure = UnexpectedVaultFailure();
      if (!ref.mounted) return (null, failure);
      state = state.copyWith(isBusy: false, lastFailure: failure);
      return (null, failure);
    }
  }

  Future<(VaultStatus? status, AppFailure? failure)> executeRestore({
    required Uint8List backupBytes,
    required String backupPassword,
    required VaultRestoreMode mode,
    required bool confirmReplace,
    required List<ConflictResolutionEntry> conflictResolutions,
  }) async {
    state = state.copyWith(isBusy: true, clearFailure: true);
    final paths = ref.read(vaultPathsProvider);
    final bridge = ref.read(vaultBridgeClientProvider);
    final security = ref.read(androidSecurityChannelProvider);
    final clock = ref.read(unixClockProvider);

    try {
      var capturedStaleAlias = false;
      if (mode == VaultRestoreMode.replace) {
        capturedStaleAlias = await security
            .captureActiveBiometricAliasForCleanup(
              vaultPath: paths.vaultFilePath,
            );
        if (!ref.mounted) {
          if (capturedStaleAlias) {
            await security.commitStaleBiometricCleanup(deleteCaptured: false);
          }
          return (null, null);
        }
      }

      final VaultStatus status;
      try {
        status = await bridge.executeBackupRestore(
          vaultPath: paths.vaultFilePath,
          backoffPath: paths.backoffStatePath,
          backupBytes: backupBytes,
          backupPassword: backupPassword,
          mode: mode,
          confirmReplace: confirmReplace,
          conflictResolutions: conflictResolutions,
          nowUnixS: clock(),
        );
      } catch (_) {
        if (capturedStaleAlias) {
          await security.commitStaleBiometricCleanup(deleteCaptured: false);
        }
        rethrow;
      }

      if (capturedStaleAlias) {
        await security.commitStaleBiometricCleanup(deleteCaptured: true);
      }
      if (!ref.mounted) return (status, null);

      ref.read(vaultSessionProvider.notifier).applyUpdatedStatus(status);
      await ref.read(vaultHomeControllerProvider.notifier).refreshAccounts();
      if (!ref.mounted) return (status, null);
      state = state.copyWith(isBusy: false, clearFailure: true);
      return (status, null);
    } on AppFailure catch (failure) {
      if (!ref.mounted) return (null, failure);
      state = state.copyWith(isBusy: false, lastFailure: failure);
      return (null, failure);
    } catch (_) {
      const failure = UnexpectedVaultFailure();
      if (!ref.mounted) return (null, failure);
      state = state.copyWith(isBusy: false, lastFailure: failure);
      return (null, failure);
    }
  }
}
