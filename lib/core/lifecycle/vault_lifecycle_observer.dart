import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sahayak/core/providers/core_providers.dart';
import 'package:sahayak/features/account_editor/presentation/account_editor_controller.dart';
import 'package:sahayak/features/auth_lock/presentation/vault_session_controller.dart';
import 'package:sahayak/features/settings_backup/domain/app_preferences.dart';
import 'package:sahayak/features/settings_backup/presentation/app_preferences_controller.dart';
import 'package:sahayak/features/vault_home/presentation/vault_home_controller.dart';

/// Strict teardown helper that:
/// 1. Stops all OTP countdown timers and in-flight refresh callbacks FIRST.
/// 2. Purges transient UI filters, revealed IDs, and editor state.
/// 3. Marks the session locked (routing to `/lock` immediately) and zeroizes
///    Rust vault memory + sensitive clipboard.
Future<void> lockAndPurgeUnlockedProviders(ProviderContainer container) async {
  container.read(totpClockProvider.notifier).stopNow();
  container.read(vaultHomeControllerProvider.notifier).stopAndClearForLock();
  container.invalidate(searchQueryProvider);
  container.invalidate(selectedTagProvider);
  container.invalidate(revealedAccountIdsProvider);
  container.invalidate(accountEditorControllerProvider);
  await container.read(vaultSessionProvider.notifier).lockNow();
}

/// Widget-scoped helper mirroring [lockAndPurgeUnlockedProviders] for manual
/// lock buttons and lifecycle auto-lock.
Future<void> lockAndPurgeWithRef(WidgetRef ref) async {
  ref.read(totpClockProvider.notifier).stopNow();
  ref.read(vaultHomeControllerProvider.notifier).stopAndClearForLock();
  ref.invalidate(searchQueryProvider);
  ref.invalidate(selectedTagProvider);
  ref.invalidate(revealedAccountIdsProvider);
  ref.invalidate(accountEditorControllerProvider);
  await ref.read(vaultSessionProvider.notifier).lockNow();
}

/// Observes `AppLifecycleState.hidden` / `AppLifecycleState.paused` and
/// configurable auto-lock timeouts (`immediate`, `30s`, `1m`, `5m`):
/// - When set to `immediate`, locks and zeroizes Rust vault memory immediately
///   upon backgrounding.
/// - When set to `30s` / `1m` / `5m`, records the background timestamp and
///   locks on timer expiry or on `resumed` if elapsed time >= timeout.
/// - Explicitly ignores `AppLifecycleState.inactive` alone so Android system
///   overlays (biometric prompts, camera permission dialogs, notification shade)
///   never trigger false lockouts while `FLAG_SECURE` remains active.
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
  Timer? _backgroundLockTimer;
  int? _backgroundedAtUnixS;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    _inactivityTimer?.cancel();
    _backgroundLockTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _handleBackgrounded();
    } else if (state == AppLifecycleState.resumed) {
      _handleResumed();
    }
  }

  void _handleBackgrounded() {
    _inactivityTimer?.cancel();
    final session = ref.read(vaultSessionProvider).value;
    if (session == null || !session.isUnlocked) {
      _clearBackgroundTracking();
      return;
    }

    final option = ref.read(appPreferencesProvider).autoLockOption;
    if (option == AutoLockOption.immediate) {
      _clearBackgroundTracking();
      unawaited(_lockAndPurge());
      return;
    }

    // Preserve the earliest background timestamp across hidden -> paused.
    if (_backgroundedAtUnixS == null) {
      _backgroundedAtUnixS = ref.read(unixClockProvider)();
      _backgroundLockTimer?.cancel();
      _backgroundLockTimer = Timer(option.inactivityDuration, () {
        if (mounted) {
          _clearBackgroundTracking();
          unawaited(_lockAndPurge());
        }
      });
    }
  }

  void _handleResumed() {
    final bgAt = _backgroundedAtUnixS;
    _clearBackgroundTracking();

    final isUnlocked = ref.read(vaultSessionProvider).value?.isUnlocked == true;
    if (!isUnlocked) return;

    final option = ref.read(appPreferencesProvider).autoLockOption;
    if (bgAt != null) {
      final elapsedS = ref.read(unixClockProvider)() - bgAt;
      if (option == AutoLockOption.immediate ||
          elapsedS < 0 ||
          elapsedS >= option.inactivityDuration.inSeconds) {
        unawaited(_lockAndPurge());
        return;
      }
    }

    ref.read(totpClockProvider.notifier).syncNow();
    _resetInactivityTimer(option, true);
  }

  void _clearBackgroundTracking() {
    _backgroundLockTimer?.cancel();
    _backgroundLockTimer = null;
    _backgroundedAtUnixS = null;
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
    _clearBackgroundTracking();
    final session = ref.read(vaultSessionProvider).value;
    if (session == null || !session.isUnlocked) return;
    await lockAndPurgeWithRef(ref);
  }

  @override
  Widget build(BuildContext context) {
    final autoLockOption = ref.watch(
      appPreferencesProvider.select((p) => p.autoLockOption),
    );
    final isUnlocked = ref.watch(
      vaultSessionProvider.select((s) => s.value?.isUnlocked ?? false),
    );

    if (!isUnlocked) {
      _clearBackgroundTracking();
    }
    _resetInactivityTimer(autoLockOption, isUnlocked);

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _resetInactivityTimer(autoLockOption, isUnlocked),
      child: widget.child,
    );
  }
}
