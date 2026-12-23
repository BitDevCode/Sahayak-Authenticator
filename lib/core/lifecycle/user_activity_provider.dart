import 'package:flutter_riverpod/flutter_riverpod.dart';

final userActivitySignalProvider =
    NotifierProvider<UserActivitySignalNotifier, int>(
      UserActivitySignalNotifier.new,
    );

/// Signals genuine user text-input activity in unlocked screens, sheets, and
/// dialogs so [VaultLifecycleObserver] resets the foreground inactivity timer
/// without triggering on programmatic `.clear()`/`.text =` edits or clock ticks.
final class UserActivitySignalNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void recordUserActivity() {
    state = state + 1;
  }
}
