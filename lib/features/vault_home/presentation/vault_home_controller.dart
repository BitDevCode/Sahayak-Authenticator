import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sahayak/core/errors/app_failure.dart';
import 'package:sahayak/core/ffi/vault_models.dart';
import 'package:sahayak/core/providers/core_providers.dart';
import 'package:sahayak/features/auth_lock/presentation/vault_session_controller.dart';
import 'package:sahayak/features/vault_home/data/vault_home_repository.dart';
import 'package:sahayak/features/vault_home/domain/vault_home_state.dart';

final searchQueryProvider = NotifierProvider<SearchQueryNotifier, String>(
  SearchQueryNotifier.new,
);

final class SearchQueryNotifier extends Notifier<String> {
  @override
  String build() => '';

  void setQuery(String value) => state = value;

  void clear() => state = '';
}

final selectedTagProvider = NotifierProvider<SelectedTagNotifier, String?>(
  SelectedTagNotifier.new,
);

final class SelectedTagNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String? tag) => state = tag;
}

final revealedAccountIdsProvider =
    NotifierProvider<RevealedAccountIdsNotifier, Set<String>>(
      RevealedAccountIdsNotifier.new,
    );

/// Tracks temporarily revealed accounts when Hide Codes is enabled.
///
/// Every reveal starts a 5-second auto-rehide timer, and all timers are
/// immediately cancelled on hide, vault lock, or provider disposal.
final class RevealedAccountIdsNotifier extends Notifier<Set<String>> {
  static const Duration autoHideDuration = Duration(seconds: 5);

  final Map<String, Timer> _hideTimers = <String, Timer>{};

  @override
  Set<String> build() {
    ref.onDispose(_cancelAllTimers);
    return <String>{};
  }

  void revealTemporarily(
    String accountId, {
    Duration duration = autoHideDuration,
  }) {
    _hideTimers.remove(accountId)?.cancel();
    if (!state.contains(accountId)) {
      state = <String>{...state, accountId};
    }
    _hideTimers[accountId] = Timer(duration, () {
      _hideTimers.remove(accountId);
      if (!ref.mounted) return;
      hide(accountId);
    });
  }

  void toggle(String accountId) {
    if (state.contains(accountId)) {
      hide(accountId);
    } else {
      revealTemporarily(accountId);
    }
  }

  void hide(String accountId) {
    _hideTimers.remove(accountId)?.cancel();
    if (!state.contains(accountId)) return;
    final next = Set<String>.of(state)..remove(accountId);
    state = next;
  }

  void hideAll() {
    _cancelAllTimers();
    if (state.isNotEmpty) {
      state = <String>{};
    }
  }

  void _cancelAllTimers() {
    for (final timer in _hideTimers.values) {
      timer.cancel();
    }
    _hideTimers.clear();
  }
}

/// Pure-Dart 1-second wall-clock ticker active exclusively while the vault is
/// unlocked. Drives isolated `RepaintBoundary` countdown widgets without
/// invoking Rust FFI on every tick.
final totpClockProvider = NotifierProvider<TotpClockNotifier, int>(
  TotpClockNotifier.new,
);

final class TotpClockNotifier extends Notifier<int> {
  Timer? _timer;

  @override
  int build() {
    ref.onDispose(_cancelTimer);

    final (isUnlocked, _) = ref.watch(
      vaultSessionProvider.select(
        (s) => (s.value?.isUnlocked ?? false, s.value?.sessionEpoch ?? 0),
      ),
    );
    final clock = ref.watch(unixClockProvider);
    final initial = clock();

    _cancelTimer();
    if (isUnlocked) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!ref.mounted) {
          _cancelTimer();
          return;
        }
        final now = clock();
        if (now != state) {
          state = now;
        }
      });
    }
    return initial;
  }

  /// Re-reads the wall clock immediately (e.g. after returning from a system
  /// dialog or advancing a test clock).
  void syncNow() {
    if (!ref.mounted) return;
    final now = ref.read(unixClockProvider)();
    if (now != state) {
      state = now;
    }
  }

  /// Synchronously stops the periodic timer prior to locking the vault.
  void stopNow() {
    _cancelTimer();
  }

  void _cancelTimer() {
    _timer?.cancel();
    _timer = null;
  }
}

final vaultHomeControllerProvider =
    AsyncNotifierProvider<VaultHomeController, VaultHomeState>(
      VaultHomeController.new,
    );

/// Manages unlocked vault accounts and invokes Rust FFI strictly on initial
/// load, TOTP period rollover boundaries, or explicit account mutations.
final class VaultHomeController extends AsyncNotifier<VaultHomeState> {
  int _generation = 0;
  bool _isLocking = false;
  bool _rolloverRefreshInFlight = false;
  final Set<String> _hotpInFlightIds = <String>{};

  VaultHomeRepository get _repo => ref.read(vaultHomeRepositoryProvider);

  bool get _isSessionUnlocked =>
      ref.read(vaultSessionProvider).value?.isUnlocked ?? false;

  bool isHotpAdvancing(String accountId) =>
      _hotpInFlightIds.contains(accountId);

  @override
  Future<VaultHomeState> build() async {
    final (isUnlocked, _) = ref.watch(
      vaultSessionProvider.select(
        (s) => (s.value?.isUnlocked ?? false, s.value?.sessionEpoch ?? 0),
      ),
    );

    final activeGen = ++_generation;
    _rolloverRefreshInFlight = false;
    ref.onDispose(() {
      _generation++;
      _rolloverRefreshInFlight = false;
      _hotpInFlightIds.clear();
    });

    if (!isUnlocked) {
      _isLocking = true;
      return VaultHomeState.empty;
    }

    _isLocking = false;

    // Subscribe to the pure-Dart 1s clock and only hit Rust when a TOTP period
    // boundary rolls over (never on intermediate seconds).
    ref.listen<int>(totpClockProvider, (_, nextUnixS) {
      _handleClockTick(nextUnixS, activeGen);
    });

    try {
      final snapshot = await _repo.loadAccountsAndLiveOtps();
      if (!ref.mounted ||
          _generation != activeGen ||
          _isLocking ||
          !_isSessionUnlocked) {
        return VaultHomeState.empty;
      }
      return snapshot;
    } on VaultLockedFailure {
      if (ref.mounted && _generation == activeGen && !_isLocking) {
        unawaited(_handleUnexpectedVaultLocked());
      }
      return VaultHomeState.empty;
    }
  }

  /// Synchronously halts all in-flight OTP callbacks and clears cached state
  /// BEFORE Rust memory is zeroized during manual or background lock.
  void stopAndClearForLock() {
    _isLocking = true;
    _generation++;
    _rolloverRefreshInFlight = false;
    _hotpInFlightIds.clear();
    state = const AsyncData(VaultHomeState.empty);
  }

  Future<void> refreshAccounts() async {
    if (_isLocking || !_isSessionUnlocked) return;
    final activeGen = _generation;
    try {
      final snapshot = await _repo.loadAccountsAndLiveOtps();
      if (!ref.mounted ||
          _generation != activeGen ||
          _isLocking ||
          !_isSessionUnlocked) {
        return;
      }
      state = AsyncData(snapshot);
    } on VaultLockedFailure {
      if (ref.mounted && _generation == activeGen && !_isLocking) {
        await _handleUnexpectedVaultLocked();
      }
    } on AppFailure catch (failure, stack) {
      if (!ref.mounted ||
          _generation != activeGen ||
          _isLocking ||
          !_isSessionUnlocked) {
        return;
      }
      state = AsyncError(failure, stack);
    } catch (_, stack) {
      if (!ref.mounted ||
          _generation != activeGen ||
          _isLocking ||
          !_isSessionUnlocked) {
        return;
      }
      state = AsyncError(const UnexpectedVaultFailure(), stack);
    }
  }

  Future<AppFailure?> _runAction(Future<void> Function() action) async {
    if (_isLocking || !_isSessionUnlocked) {
      return const VaultLockedFailure();
    }
    final activeGen = _generation;
    try {
      await action();
      return null;
    } on VaultLockedFailure catch (failure) {
      if (ref.mounted && _generation == activeGen && !_isLocking) {
        await _handleUnexpectedVaultLocked();
      }
      return failure;
    } on AppFailure catch (failure) {
      return failure;
    } catch (_) {
      return const UnexpectedVaultFailure();
    }
  }

  Future<AppFailure?> copyCode({
    required String rawCode,
    required String label,
  }) =>
      _runAction(() => _repo.copySensitiveOtp(rawCode: rawCode, label: label));

  Future<AppFailure?> togglePin(AccountSummary account) => _runAction(() async {
    await _repo.togglePin(account);
    if (!ref.mounted || _isLocking || !_isSessionUnlocked) return;
    await _refreshAfterMutation();
  });

  Future<AppFailure?> incrementHotp(String accountId) async {
    if (_isLocking || !_isSessionUnlocked) {
      return const VaultLockedFailure();
    }
    if (_hotpInFlightIds.contains(accountId)) {
      return null;
    }
    _hotpInFlightIds.add(accountId);
    try {
      return await _runAction(() async {
        await _repo.incrementHotp(accountId);
        if (!ref.mounted || _isLocking || !_isSessionUnlocked) return;
        await _refreshAfterMutation();
      });
    } finally {
      _hotpInFlightIds.remove(accountId);
    }
  }

  Future<AppFailure?> softDelete(String accountId) => _runAction(() async {
    await _repo.softDelete(accountId);
    if (!ref.mounted || _isLocking || !_isSessionUnlocked) return;
    await _refreshAfterMutation();
  });

  Future<void> _refreshAfterMutation() async {
    final activeGen = _generation;
    final snapshot = await _repo.loadAccountsAndLiveOtps();
    if (!ref.mounted ||
        _generation != activeGen ||
        _isLocking ||
        !_isSessionUnlocked) {
      return;
    }
    state = AsyncData(snapshot);
  }

  void _handleClockTick(int nowUnixS, int activeGen) {
    if (!ref.mounted ||
        _generation != activeGen ||
        _isLocking ||
        !_isSessionUnlocked ||
        _rolloverRefreshInFlight) {
      return;
    }
    final current = state.value;
    if (current == null || !current.needsOtpRolloverRefresh(nowUnixS)) {
      return;
    }
    unawaited(_refreshOtpsForRollover(current, activeGen));
  }

  Future<void> _refreshOtpsForRollover(
    VaultHomeState current,
    int activeGen,
  ) async {
    _rolloverRefreshInFlight = true;
    try {
      final refreshed = await _repo.refreshLiveOtpsOnly(current);
      if (!ref.mounted ||
          _generation != activeGen ||
          _isLocking ||
          !_isSessionUnlocked) {
        return;
      }
      state = AsyncData(refreshed);
    } on VaultLockedFailure {
      if (ref.mounted && _generation == activeGen && !_isLocking) {
        await _handleUnexpectedVaultLocked();
      }
    } on AppFailure {
      // Transient error on a rollover tick will retry cleanly on the next tick.
    } finally {
      if (_generation == activeGen) {
        _rolloverRefreshInFlight = false;
      }
    }
  }

  Future<void> _handleUnexpectedVaultLocked() async {
    stopAndClearForLock();
    ref.read(totpClockProvider.notifier).stopNow();
    if (!ref.mounted) return;
    await ref.read(vaultSessionProvider.notifier).lockNow();
  }
}
