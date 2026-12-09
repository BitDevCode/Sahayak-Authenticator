import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sahayak/core/ffi/vault_bridge_client.dart';
import 'package:sahayak/core/ffi/vault_models.dart';
import 'package:sahayak/core/platform/android_security_channel.dart';
import 'package:sahayak/core/providers/core_providers.dart';

final vaultSessionRepositoryProvider = Provider<VaultSessionRepository>(
  (ref) => VaultSessionRepository(
    bridge: ref.watch(vaultBridgeClientProvider),
    security: ref.watch(androidSecurityChannelProvider),
    paths: ref.watch(vaultPathsProvider),
    clock: ref.watch(unixClockProvider),
  ),
);

/// Coordinates vault lifecycle and authentication operations across Rust FFI
/// and Android platform security channels.
final class VaultSessionRepository {
  const VaultSessionRepository({
    required this.bridge,
    required this.security,
    required this.paths,
    required this.clock,
  });

  final VaultBridgeClient bridge;
  final AndroidSecurityChannel security;
  final VaultPaths paths;
  final UnixClock clock;

  Future<(VaultStatus, DeviceBiometricCapability)> loadInitialStatus() async {
    final status = await bridge.getVaultStatus(
      vaultPath: paths.vaultFilePath,
      backoffPath: paths.backoffStatePath,
    );
    final capability = await security.getBiometricCapability();
    return (status, capability);
  }

  Future<VaultStatus> createVault(String masterPassword) => bridge.createVault(
    vaultPath: paths.vaultFilePath,
    backoffPath: paths.backoffStatePath,
    masterPassword: masterPassword,
    nowUnixS: clock(),
  );

  Future<VaultStatus> unlockWithPassword(String masterPassword) =>
      bridge.unlockVaultWithPassword(
        vaultPath: paths.vaultFilePath,
        backoffPath: paths.backoffStatePath,
        masterPassword: masterPassword,
      );

  Future<BiometricOutcome> unlockWithBiometrics({
    required String promptTitle,
    required String promptSubtitle,
    required String negativeButtonText,
  }) => security.unlockWithBiometrics(
    vaultPath: paths.vaultFilePath,
    backoffPath: paths.backoffStatePath,
    promptTitle: promptTitle,
    promptSubtitle: promptSubtitle,
    negativeButtonText: negativeButtonText,
  );

  Future<void> lockVault({bool clearClipboard = true}) async {
    await bridge.lockVault();
    if (clearClipboard) {
      await security.clearSensitiveClipboard();
    }
  }

  Future<Uint8List?> pickBackupFile() => security.importBackupViaSaf();

  Future<VaultStatus> restoreFirstLaunchBackup({
    required Uint8List backupBytes,
    required String backupPassword,
  }) => bridge.executeBackupRestore(
    vaultPath: paths.vaultFilePath,
    backoffPath: paths.backoffStatePath,
    backupBytes: backupBytes,
    backupPassword: backupPassword,
    mode: VaultRestoreMode.replace,
    confirmReplace: true,
    conflictResolutions: const [],
    nowUnixS: clock(),
  );
}
