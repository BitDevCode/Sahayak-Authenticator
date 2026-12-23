import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sahayak/core/providers/core_providers.dart';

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
