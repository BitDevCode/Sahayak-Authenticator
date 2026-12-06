import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sahayak/core/ffi/vault_bridge_client.dart';
import 'package:sahayak/core/platform/android_security_channel.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Canonical on-device paths for the encrypted `.sahayak` vault and its MAC'd
/// backoff metadata file.
@immutable
final class VaultPaths {
  const VaultPaths({
    required this.vaultFilePath,
    required this.backoffStatePath,
  });

  final String vaultFilePath;
  final String backoffStatePath;

  static Future<VaultPaths> resolveDefault() async {
    final dir = await getApplicationSupportDirectory();
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return VaultPaths(
      vaultFilePath: '${dir.path}${Platform.pathSeparator}sahayak_main.sahayak',
      backoffStatePath:
          '${dir.path}${Platform.pathSeparator}backoff_state.json',
    );
  }
}

/// Returns current Unix epoch seconds; overridable in unit and widget tests.
typedef UnixClock = int Function();

final vaultBridgeClientProvider = Provider<VaultBridgeClient>(
  (ref) => const FrbVaultBridgeClient(),
);

final androidSecurityChannelProvider = Provider<AndroidSecurityChannel>(
  (ref) => const MethodChannelAndroidSecurity(),
);

final sharedPreferencesProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError(
    'sharedPreferencesProvider must be overridden at app startup',
  ),
);

final vaultPathsProvider = Provider<VaultPaths>(
  (ref) => throw UnimplementedError(
    'vaultPathsProvider must be overridden at app startup',
  ),
);

final unixClockProvider = Provider<UnixClock>(
  (ref) =>
      () => DateTime.now().millisecondsSinceEpoch ~/ 1000,
);
