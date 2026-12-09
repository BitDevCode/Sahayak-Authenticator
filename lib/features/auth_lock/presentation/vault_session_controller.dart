import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sahayak/core/errors/app_failure.dart';
import 'package:sahayak/core/ffi/vault_models.dart';
import 'package:sahayak/core/platform/android_security_channel.dart';
import 'package:sahayak/features/auth_lock/data/vault_session_repository.dart';
import 'package:sahayak/features/auth_lock/domain/vault_session_state.dart';

/// Never silently retry authentication/session providers in Riverpod 3.
Duration? _noAuthRetry(int retryCount, Object error) => null;

final vaultSessionProvider =
    AsyncNotifierProvider<VaultSessionController, VaultSessionState>(
      VaultSessionController.new,
      retry: _noAuthRetry,
    );

/// Central authentication & lock controller enforcing backoff countdowns,
/// biometric invalidation fallback, and deterministic lock transitions.
final class VaultSessionController extends AsyncNotifier<VaultSessionState> {
  Timer? _lockoutTimer;

  VaultSessionRepository get _repo => ref.read(vaultSessionRepositoryProvider);

  @override
  Future<VaultSessionState> build() async {
    ref.onDispose(_cancelLockoutTimer);
    final (status, capability) = await _repo.loadInitialStatus();
    if (!ref.mounted) {
      return VaultSessionState.fromStatus(
        status: status,
        biometricCapability: capability,
      );
    }
    final next = VaultSessionState.fromStatus(
      status: status,
      biometricCapability: capability,
    );
    _syncLockoutTimer(next.lockoutRemainingSeconds);
    return next;
  }

  Future<void> refreshStatus() async {
    final previous = state.value;
    final (status, capability) = await _repo.loadInitialStatus();
    if (!ref.mounted) return;
    final nextEpoch = status.isUnlocked && !(previous?.isUnlocked ?? false)
        ? (previous?.sessionEpoch ?? 0) + 1
        : (previous?.sessionEpoch ?? 0);
    final next = VaultSessionState.fromStatus(
      status: status,
      biometricCapability: capability,
      sessionEpoch: nextEpoch,
      biometricKeyInvalidated: previous?.biometricKeyInvalidated ?? false,
    );
    _syncLockoutTimer(next.lockoutRemainingSeconds);
    state = AsyncData(next);
  }

  Future<AppFailure?> createVault(String masterPassword) async {
    final current = state.value;
    if (current != null) {
      state = AsyncData(current.copyWith(isBusy: true, clearFailure: true));
    }
    try {
      final status = await _repo.createVault(masterPassword);
      if (!ref.mounted) return null;
      final capability =
          current?.biometricCapability ?? DeviceBiometricCapability.unavailable;
      _cancelLockoutTimer();
      state = AsyncData(
        VaultSessionState.fromStatus(
          status: status,
          biometricCapability: capability,
          sessionEpoch: (current?.sessionEpoch ?? 0) + 1,
        ),
      );
      return null;
    } on AppFailure catch (failure) {
      if (!ref.mounted) return failure;
      if (current != null) {
        state = AsyncData(
          current.copyWith(isBusy: false, lastFailure: failure),
        );
      }
      return failure;
    }
  }

  Future<AppFailure?> unlockWithPassword(String masterPassword) async {
    final current = state.value;
    if (current == null || current.isLockedOut) {
      return current != null && current.isLockedOut
          ? LockedOutFailure(remainingSeconds: current.lockoutRemainingSeconds)
          : const UnexpectedVaultFailure();
    }

    state = AsyncData(current.copyWith(isBusy: true, clearFailure: true));
    try {
      final status = await _repo.unlockWithPassword(masterPassword);
      if (!ref.mounted) return null;
      _cancelLockoutTimer();
      state = AsyncData(
        VaultSessionState.fromStatus(
          status: status,
          biometricCapability: current.biometricCapability,
          sessionEpoch: current.sessionEpoch + 1,
        ),
      );
      return null;
    } on AuthenticationFailedFailure catch (failure) {
      if (!ref.mounted) return failure;
      final updated = current.copyWith(
        isBusy: false,
        failedAttempts: failure.failedAttempts,
        lockoutRemainingSeconds: failure.lockoutRemainingSeconds,
        lastFailure: failure,
      );
      _syncLockoutTimer(updated.lockoutRemainingSeconds);
      state = AsyncData(updated);
      return failure;
    } on LockedOutFailure catch (failure) {
      if (!ref.mounted) return failure;
      final updated = current.copyWith(
        isBusy: false,
        lockoutRemainingSeconds: failure.remainingSeconds,
        lastFailure: failure,
      );
      _syncLockoutTimer(updated.lockoutRemainingSeconds);
      state = AsyncData(updated);
      return failure;
    } on AppFailure catch (failure) {
      if (!ref.mounted) return failure;
      state = AsyncData(current.copyWith(isBusy: false, lastFailure: failure));
      return failure;
    }
  }

  Future<AppFailure?> unlockWithBiometrics({
    required String promptTitle,
    required String promptSubtitle,
    required String negativeButtonText,
  }) async {
    final current = state.value;
    if (current == null || !current.canUseBiometrics) {
      return const BiometricSlotUnavailableFailure();
    }

    state = AsyncData(current.copyWith(isBusy: true, clearFailure: true));
    final outcome = await _repo.unlockWithBiometrics(
      promptTitle: promptTitle,
      promptSubtitle: promptSubtitle,
      negativeButtonText: negativeButtonText,
    );
    if (!ref.mounted) return null;

    switch (outcome.status) {
      case BiometricOutcomeStatus.success:
        final (status, capability) = await _repo.loadInitialStatus();
        if (!ref.mounted) return null;
        _cancelLockoutTimer();
        state = AsyncData(
          VaultSessionState.fromStatus(
            status: status,
            biometricCapability: capability,
            sessionEpoch: current.sessionEpoch + 1,
          ),
        );
        return null;
      case BiometricOutcomeStatus.keyInvalidated:
        state = AsyncData(
          current.copyWith(
            isBusy: false,
            biometricKeyInvalidated: true,
            biometricSlotPresent: false,
            clearFailure: true,
          ),
        );
        return null;
      case BiometricOutcomeStatus.userCancelled:
        state = AsyncData(current.copyWith(isBusy: false, clearFailure: true));
        return null;
      case BiometricOutcomeStatus.lockedOut:
        await refreshStatus();
        return state.value?.lastFailure;
      case BiometricOutcomeStatus.unavailable:
        const failure = BiometricSlotUnavailableFailure();
        state = AsyncData(
          current.copyWith(isBusy: false, lastFailure: failure),
        );
        return failure;
      case BiometricOutcomeStatus.failed:
        final failure = PlatformSecurityFailure(
          code: 'biometric_failed',
          detail: outcome.message ?? 'biometric_failed',
        );
        state = AsyncData(
          current.copyWith(isBusy: false, lastFailure: failure),
        );
        return failure;
    }
  }

  Future<AppFailure?> restoreFirstLaunchBackup({
    required Uint8List backupBytes,
    required String backupPassword,
  }) async {
    final current = state.value;
    if (current != null) {
      state = AsyncData(current.copyWith(isBusy: true, clearFailure: true));
    }
    try {
      final status = await _repo.restoreFirstLaunchBackup(
        backupBytes: backupBytes,
        backupPassword: backupPassword,
      );
      if (!ref.mounted) return null;
      final capability =
          current?.biometricCapability ?? DeviceBiometricCapability.unavailable;
      _cancelLockoutTimer();
      state = AsyncData(
        VaultSessionState.fromStatus(
          status: status,
          biometricCapability: capability,
          sessionEpoch: (current?.sessionEpoch ?? 0) + 1,
        ),
      );
      return null;
    } on AppFailure catch (failure) {
      if (!ref.mounted) return failure;
      if (current != null) {
        state = AsyncData(
          current.copyWith(isBusy: false, lastFailure: failure),
        );
      }
      return failure;
    }
  }

  /// Immediately marks the session locked so UI timers stop and `GoRouter`
  /// redirects to `/lock` before zeroizing Rust vault memory (and optionally
  /// clearing owned sensitive clipboard contents on manual lock).
  Future<void> lockNow({bool clearClipboard = true}) async {
    final current = state.value;
    if (current != null &&
        (current.isUnlocked || current.lastFailure != null)) {
      state = AsyncData(
        current.copyWith(isUnlocked: false, isBusy: false, clearFailure: true),
      );
    }
    await _repo.lockVault(clearClipboard: clearClipboard);
  }

  void applyUpdatedStatus(VaultStatus status) {
    final current = state.value;
    if (current == null) return;
    _syncLockoutTimer(status.lockoutRemainingSeconds);
    final nextEpoch = status.isUnlocked && !current.isUnlocked
        ? current.sessionEpoch + 1
        : current.sessionEpoch;
    state = AsyncData(
      VaultSessionState.fromStatus(
        status: status,
        biometricCapability: current.biometricCapability,
        sessionEpoch: nextEpoch,
      ),
    );
  }

  void _syncLockoutTimer(int remainingSeconds) {
    _cancelLockoutTimer();
    if (remainingSeconds <= 0) return;
    _lockoutTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!ref.mounted) {
        _cancelLockoutTimer();
        return;
      }
      final current = state.value;
      if (current == null || current.lockoutRemainingSeconds <= 1) {
        _cancelLockoutTimer();
        if (current != null) {
          state = AsyncData(
            current.copyWith(lockoutRemainingSeconds: 0, clearFailure: true),
          );
        }
        return;
      }
      state = AsyncData(
        current.copyWith(
          lockoutRemainingSeconds: current.lockoutRemainingSeconds - 1,
        ),
      );
    });
  }

  void _cancelLockoutTimer() {
    _lockoutTimer?.cancel();
    _lockoutTimer = null;
  }
}
