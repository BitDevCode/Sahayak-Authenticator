import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use // Defer Flutter 3.50 material_ui migration to post-1.0.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sahayak/app/adaptive_shell.dart';
import 'package:sahayak/features/account_editor/presentation/add_account_scanner_screen.dart';
import 'package:sahayak/features/auth_lock/domain/vault_session_state.dart';
import 'package:sahayak/features/auth_lock/presentation/lock_screen.dart';
import 'package:sahayak/features/auth_lock/presentation/vault_session_controller.dart';
import 'package:sahayak/features/settings_backup/presentation/how_to_use_screen.dart';
import 'package:sahayak/features/settings_backup/presentation/settings_backup_screen.dart';
import 'package:sahayak/features/vault_home/presentation/vault_home_screen.dart';
import 'package:sahayak/features/vault_setup/presentation/vault_setup_screen.dart';

final _routerRefreshProvider = Provider<_RouterRefreshNotifier>((ref) {
  final notifier = _RouterRefreshNotifier();
  ref.listen<AsyncValue<VaultSessionState>>(
    vaultSessionProvider,
    (_, _) => notifier.notify(),
  );
  ref.onDispose(notifier.dispose);
  return notifier;
});

final appRouterProvider = Provider<GoRouter>((ref) {
  final refreshListenable = ref.watch(_routerRefreshProvider);

  final router = GoRouter(
    initialLocation: '/lock',
    refreshListenable: refreshListenable,
    redirect: (context, state) {
      final sessionAsync = ref.read(vaultSessionProvider);
      final session = sessionAsync.value;
      final location = state.matchedLocation;

      if (session == null) {
        return location == '/lock' ? null : '/lock';
      }

      if (!session.exists) {
        return location == '/setup' ? null : '/setup';
      }

      if (!session.isUnlocked) {
        return location == '/lock' ? null : '/lock';
      }

      if (location == '/setup' || location == '/lock') {
        return '/vault';
      }

      return null;
    },
    routes: [
      GoRoute(
        path: '/setup',
        builder: (context, state) => const VaultSetupScreen(),
      ),
      GoRoute(path: '/lock', builder: (context, state) => const LockScreen()),
      GoRoute(
        path: '/vault/add',
        builder: (context, state) => const AddAccountScannerScreen(),
      ),
      GoRoute(
        path: '/settings/how-to-use',
        builder: (context, state) => const HowToUseScreen(),
      ),
      ShellRoute(
        builder: (context, state, child) =>
            AdaptiveShell(currentLocation: state.matchedLocation, child: child),
        routes: [
          GoRoute(
            path: '/vault',
            builder: (context, state) => const VaultHomeScreen(),
          ),
          GoRoute(
            path: '/settings',
            builder: (context, state) => const SettingsBackupScreen(),
          ),
        ],
      ),
    ],
  );

  ref.onDispose(router.dispose);
  return router;
});

final class _RouterRefreshNotifier extends ChangeNotifier {
  void notify() => notifyListeners();
}
