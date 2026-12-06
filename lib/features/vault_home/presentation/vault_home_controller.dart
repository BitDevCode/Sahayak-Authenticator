import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sahayak/core/errors/app_failure.dart';
import 'package:sahayak/core/ffi/vault_models.dart';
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

final class RevealedAccountIdsNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() => <String>{};

  void toggle(String accountId) {
    final next = Set<String>.of(state);
    if (!next.add(accountId)) {
      next.remove(accountId);
    }
    state = next;
  }

  void hideAll() => state = <String>{};
}

final vaultHomeControllerProvider =
    AsyncNotifierProvider<VaultHomeController, VaultHomeState>(
      VaultHomeController.new,
    );

/// Drives the live 1-second OTP refresh loop and unlocked account actions.
///
/// Disposed/invalidated immediately when the vault locks or backgrounds.
final class VaultHomeController extends AsyncNotifier<VaultHomeState> {
  Timer? _tickTimer;

  VaultHomeRepository get _repo => ref.read(vaultHomeRepositoryProvider);

  @override
  Future<VaultHomeState> build() async {
    ref.onDispose(_cancelTimer);
    final snapshot = await _repo.loadAccountsAndLiveOtps();
    if (!ref.mounted) return snapshot;
    _startTickTimer();
    return snapshot;
  }

  Future<void> refreshAccounts() async {
    try {
      final snapshot = await _repo.loadAccountsAndLiveOtps();
      if (!ref.mounted) return;
      state = AsyncData(snapshot);
    } on VaultLockedFailure {
      _cancelTimer();
    } on AppFailure catch (failure, stack) {
      if (!ref.mounted) return;
      state = AsyncError(failure, stack);
    }
  }

  Future<void> copyCode({required String rawCode, required String label}) =>
      _repo.copySensitiveOtp(rawCode: rawCode, label: label);

  Future<void> togglePin(AccountSummary account) async {
    await _repo.togglePin(account);
    if (!ref.mounted) return;
    await refreshAccounts();
  }

  Future<void> incrementHotp(String accountId) async {
    await _repo.incrementHotp(accountId);
    if (!ref.mounted) return;
    await refreshAccounts();
  }

  Future<void> softDelete(String accountId) async {
    await _repo.softDelete(accountId);
    if (!ref.mounted) return;
    await refreshAccounts();
  }

  void _startTickTimer() {
    _cancelTimer();
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      unawaited(_tickRefresh());
    });
  }

  Future<void> _tickRefresh() async {
    if (!ref.mounted) {
      _cancelTimer();
      return;
    }
    try {
      final snapshot = await _repo.loadAccountsAndLiveOtps();
      if (!ref.mounted) return;
      state = AsyncData(snapshot);
    } on AppFailure {
      // Stop ticking cleanly if the vault was locked in the background.
      _cancelTimer();
    }
  }

  void _cancelTimer() {
    _tickTimer?.cancel();
    _tickTimer = null;
  }
}
