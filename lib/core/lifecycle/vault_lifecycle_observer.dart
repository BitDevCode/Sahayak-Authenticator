import 'dart:async';

// ignore: deprecated_member_use // Defer Flutter 3.50 material_ui migration to post-1.0.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sahayak/core/lifecycle/user_activity_provider.dart';
import 'package:sahayak/core/providers/core_providers.dart';
import 'package:sahayak/features/account_editor/presentation/account_editor_controller.dart';
import 'package:sahayak/features/auth_lock/presentation/vault_session_controller.dart';
import 'package:sahayak/features/settings_backup/domain/app_preferences.dart';
import 'package:sahayak/features/settings_backup/presentation/app_preferences_controller.dart';
import 'package:sahayak/features/vault_home/presentation/vault_home_controller.dart';

/// Reference-counted state tracking app-initiated Android system picker flows
/// (SAF document picker and Photo Picker) so immediate auto-lock is deferred
/// within a strict monotonic timeout while awaiting the picker result.
@immutable
final class ExternalPickerGuardState {
  const ExternalPickerGuardState({
    this.activeCount = 0,
    this.startedAtElapsedMs,
  });

  final int activeCount;
  final int? startedAtElapsedMs;

  bool get isInFlight => activeCount > 0;
}

final externalPickerInFlightProvider =
    NotifierProvider<ExternalPickerGuardNotifier, ExternalPickerGuardState>(
      ExternalPickerGuardNotifier.new,
    );

final class ExternalPickerGuardNotifier
    extends Notifier<ExternalPickerGuardState> {
  static const Duration maxExternalPickerDuration = Duration(minutes: 2);

  @override
  ExternalPickerGuardState build() => const ExternalPickerGuardState();

  /// Marks an app-initiated picker in flight synchronously before invoking
  /// [action], captures the monotonic start timestamp, and always decrements
  /// the reference count in `finally`.
  Future<T> runGuarded<T>(Future<T> Function() action) async {
    final nextCount = state.activeCount + 1;
    state = ExternalPickerGuardState(
      activeCount: nextCount,
      startedAtElapsedMs: state.startedAtElapsedMs,
    );

    try {
      if (nextCount == 1) {
        final startedAt = await ref
            .read(androidSecurityChannelProvider)
            .getElapsedRealtimeMs();
        if (ref.mounted &&
            state.activeCount > 0 &&
            state.startedAtElapsedMs == null) {
          state = ExternalPickerGuardState(
            activeCount: state.activeCount,
            startedAtElapsedMs: startedAt,
          );
        }
      }
      return await action();
    } finally {
      if (ref.mounted) {
        final remaining = state.activeCount > 0 ? state.activeCount - 1 : 0;
        state = ExternalPickerGuardState(
          activeCount: remaining,
          startedAtElapsedMs: remaining > 0 ? state.startedAtElapsedMs : null,
        );
      }
    }
  }
}

/// Strict teardown helper that:
/// 1. Stops all OTP countdown timers and in-flight refresh callbacks FIRST.
/// 2. Purges transient UI filters, revealed IDs, and editor state.
/// 3. Marks the session locked (routing to `/lock` immediately) and zeroizes
///    Rust vault memory (plus sensitive clipboard when [clearClipboard] is true).
Future<void> lockAndPurgeUnlockedProviders(
  ProviderContainer container, {
  bool clearClipboard = true,
}) async {
  container.read(totpClockProvider.notifier).stopNow();
  container.read(vaultHomeControllerProvider.notifier).stopAndClearForLock();
  container.invalidate(searchQueryProvider);
  container.invalidate(selectedTagProvider);
  container.invalidate(revealedAccountIdsProvider);
  container.invalidate(accountEditorControllerProvider);
  await container
      .read(vaultSessionProvider.notifier)
      .lockNow(clearClipboard: clearClipboard);
}

/// Widget-scoped helper mirroring [lockAndPurgeUnlockedProviders] for manual
/// lock buttons and lifecycle auto-lock.
Future<void> lockAndPurgeWithRef(
  WidgetRef ref, {
  bool clearClipboard = true,
}) async {
  ref.read(totpClockProvider.notifier).stopNow();
  ref.read(vaultHomeControllerProvider.notifier).stopAndClearForLock();
  ref.invalidate(searchQueryProvider);
  ref.invalidate(selectedTagProvider);
  ref.invalidate(revealedAccountIdsProvider);
  ref.invalidate(accountEditorControllerProvider);
  await ref
      .read(vaultSessionProvider.notifier)
      .lockNow(clearClipboard: clearClipboard);
}

/// Observes `AppLifecycleState.hidden` / `AppLifecycleState.paused` and
/// configurable auto-lock timeouts (`immediate`, `30s`, `1m`, `5m`):
/// - When set to `immediate`, locks and zeroizes Rust vault memory immediately
///   upon backgrounding unless an app-initiated SAF or Photo Picker flow is
///   actively in flight (bounded by a strict 2-minute monotonic cap).
/// - When set to `30s` / `1m` / `5m`, records the monotonic background
///   timestamp (`SystemClock.elapsedRealtime()`) and locks on timer expiry or
///   on `resumed` if monotonic elapsed time >= timeout (surviving Doze and wall
///   clock rollbacks).
/// - Background auto-locks pass `clearClipboard: false` so an OTP copied just
///   before switching apps stays pasteable until the native 30-second clipboard
///   timer expires; manual lock and foreground inactivity timeout pass
///   `clearClipboard: true`.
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
  Future<int>? _backgroundedAtElapsedMsFuture;
  bool _backgroundedWithPickerInFlight = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final option = ref.read(appPreferencesProvider).autoLockOption;
    final isUnlocked =
        ref.read(vaultSessionProvider).value?.isUnlocked ?? false;
    _resetInactivityTimer(option, isUnlocked);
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

    final pickerGuard = ref.read(externalPickerInFlightProvider);
    final option = ref.read(appPreferencesProvider).autoLockOption;

    if (pickerGuard.isInFlight) {
      // Preserve earliest monotonic background timestamp across hidden -> paused.
      if (_backgroundedAtElapsedMsFuture == null) {
        _backgroundedAtElapsedMsFuture = ref
            .read(androidSecurityChannelProvider)
            .getElapsedRealtimeMs();
        _backgroundedWithPickerInFlight = true;
        _backgroundLockTimer?.cancel();
        _backgroundLockTimer = Timer(
          ExternalPickerGuardNotifier.maxExternalPickerDuration,
          () {
            if (mounted) {
              _clearBackgroundTracking();
              unawaited(_lockAndPurge(clearClipboard: false));
            }
          },
        );
      }
      return;
    }

    if (option == AutoLockOption.immediate) {
      _clearBackgroundTracking();
      unawaited(_lockAndPurge(clearClipboard: false));
      return;
    }

    // Preserve earliest monotonic background timestamp across hidden -> paused.
    if (_backgroundedAtElapsedMsFuture == null) {
      _backgroundedAtElapsedMsFuture = ref
          .read(androidSecurityChannelProvider)
          .getElapsedRealtimeMs();
      _backgroundedWithPickerInFlight = false;
      _backgroundLockTimer?.cancel();
      _backgroundLockTimer = Timer(option.inactivityDuration, () {
        if (mounted) {
          _clearBackgroundTracking();
          unawaited(_lockAndPurge(clearClipboard: false));
        }
      });
    }
  }

  void _handleResumed() {
    final bgAtFuture = _backgroundedAtElapsedMsFuture;
    final wasPickerBackground = _backgroundedWithPickerInFlight;
    _clearBackgroundTracking();

    final isUnlocked = ref.read(vaultSessionProvider).value?.isUnlocked == true;
    if (!isUnlocked) return;

    unawaited(
      _completeResume(
        bgAtFuture: bgAtFuture,
        wasPickerBackground: wasPickerBackground,
      ),
    );
  }

  Future<void> _completeResume({
    required Future<int>? bgAtFuture,
    required bool wasPickerBackground,
  }) async {
    final security = ref.read(androidSecurityChannelProvider);
    final option = ref.read(appPreferencesProvider).autoLockOption;

    if (bgAtFuture != null) {
      final bgAtMs = await bgAtFuture;
      final nowMs = await security.getElapsedRealtimeMs();
      if (!mounted) return;
      final isUnlocked =
          ref.read(vaultSessionProvider).value?.isUnlocked == true;
      if (!isUnlocked) return;

      final elapsedMs = nowMs - bgAtMs;
      if (wasPickerBackground) {
        final maxMs = ExternalPickerGuardNotifier
            .maxExternalPickerDuration
            .inMilliseconds;
        if (elapsedMs < 0 || elapsedMs >= maxMs) {
          await _lockAndPurge(clearClipboard: false);
          return;
        }
      } else {
        if (option == AutoLockOption.immediate ||
            elapsedMs < 0 ||
            elapsedMs >= option.inactivityDuration.inMilliseconds) {
          await _lockAndPurge(clearClipboard: false);
          return;
        }
      }
    }

    if (!mounted) return;
    final stillUnlocked =
        ref.read(vaultSessionProvider).value?.isUnlocked == true;
    if (!stillUnlocked) return;

    ref.read(totpClockProvider.notifier).syncNow();
    _resetInactivityTimer(option, true);
  }

  void _clearBackgroundTracking() {
    _backgroundLockTimer?.cancel();
    _backgroundLockTimer = null;
    _backgroundedAtElapsedMsFuture = null;
    _backgroundedWithPickerInFlight = false;
  }

  void _resetInactivityTimer(AutoLockOption option, bool isUnlocked) {
    _inactivityTimer?.cancel();
    if (!isUnlocked || option.inactivityDuration == Duration.zero) {
      return;
    }
    _inactivityTimer = Timer(option.inactivityDuration, () {
      if (mounted) {
        unawaited(_lockAndPurge(clearClipboard: true));
      }
    });
  }

  Future<void> _lockAndPurge({required bool clearClipboard}) async {
    _clearBackgroundTracking();
    final session = ref.read(vaultSessionProvider).value;
    if (session == null || !session.isUnlocked) return;
    await lockAndPurgeWithRef(ref, clearClipboard: clearClipboard);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AutoLockOption>(
      appPreferencesProvider.select((p) => p.autoLockOption),
      (previous, next) {
        if (previous != next) {
          final isUnlocked =
              ref.read(vaultSessionProvider).value?.isUnlocked ?? false;
          _resetInactivityTimer(next, isUnlocked);
        }
      },
    );
    ref.listen<bool>(
      vaultSessionProvider.select((s) => s.value?.isUnlocked ?? false),
      (previous, next) {
        if (!next) {
          _clearBackgroundTracking();
        }
        if (previous != next) {
          final option = ref.read(appPreferencesProvider).autoLockOption;
          _resetInactivityTimer(option, next);
        }
      },
    );

    ref.listen<int>(userActivitySignalProvider, (_, _) {
      final isUnlocked =
          ref.read(vaultSessionProvider).value?.isUnlocked ?? false;
      final option = ref.read(appPreferencesProvider).autoLockOption;
      _resetInactivityTimer(option, isUnlocked);
    });

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) {
        final isUnlocked =
            ref.read(vaultSessionProvider).value?.isUnlocked ?? false;
        final option = ref.read(appPreferencesProvider).autoLockOption;
        _resetInactivityTimer(option, isUnlocked);
      },
      child: widget.child,
    );
  }
}
