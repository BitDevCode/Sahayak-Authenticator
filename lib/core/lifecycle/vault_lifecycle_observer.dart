import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sahayak/features/account_editor/presentation/account_editor_controller.dart';
import 'package:sahayak/features/auth_lock/presentation/vault_session_controller.dart';
import 'package:sahayak/features/settings_backup/domain/app_preferences.dart';
import 'package:sahayak/features/settings_backup/presentation/app_preferences_controller.dart';
import 'package:sahayak/features/vault_home/presentation/vault_home_controller.dart';

/// Deterministic helper that locks Rust vault memory and invalidates every
/// unlocked Riverpod provider holding display metadata or transient filters.
Future<void> lockAndPurgeUnlockedProviders(ProviderContainer container) async {
  container.invalidate(vaultHomeControllerProvider);
  container.invalidate(searchQueryProvider);
  container.invalidate(selectedTagProvider);
  container.invalidate(revealedAccountIdsProvider);
  container.invalidate(accountEditorControllerProvider);
  await container.read(vaultSessionProvider.notifier).lockNow();
}

/// Observes `AppLifecycleState.paused` and configurable inactivity timeouts to
/// immediately zeroize Rust vault memory, purge unlocked Riverpod providers,
/// and redirect to the Lock Screen via `GoRouter`.
class VaultLifecycleObserver extends ConsumerStatefulWidget {
  const VaultLifecycleObserver({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<VaultLifecycleObserver> createState() =>
      _VaultLifecycleObserverState();
}

class _VaultLifecycleObserverState extends ConsumerState<VaultLifecycleObserver>
    with WidgetsBindingObserver {
  Timer? _inactivityTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    _inactivityTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _inactivityTimer?.cancel();
      unawaited(_lockAndPurge());
    }
  }

  void _resetInactivityTimer(AutoLockOption option, bool isUnlocked) {
    _inactivityTimer?.cancel();
    if (!isUnlocked || option.inactivityDuration == Duration.zero) {
      return;
    }
    _inactivityTimer = Timer(option.inactivityDuration, () {
      if (mounted) {
        unawaited(_lockAndPurge());
      }
    });
  }

  Future<void> _lockAndPurge() async {
    final session = ref.read(vaultSessionProvider).value;
    if (session == null || !session.isUnlocked) return;
    ref.invalidate(vaultHomeControllerProvider);
    ref.invalidate(searchQueryProvider);
    ref.invalidate(selectedTagProvider);
    ref.invalidate(revealedAccountIdsProvider);
    ref.invalidate(accountEditorControllerProvider);
    await ref.read(vaultSessionProvider.notifier).lockNow();
  }

  @override
  Widget build(BuildContext context) {
    final autoLockOption = ref.watch(
      appPreferencesProvider.select((p) => p.autoLockOption),
    );
    final isUnlocked = ref.watch(
      vaultSessionProvider.select((s) => s.value?.isUnlocked ?? false),
    );

    _resetInactivityTimer(autoLockOption, isUnlocked);

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _resetInactivityTimer(autoLockOption, isUnlocked),
      child: widget.child,
    );
  }
}
