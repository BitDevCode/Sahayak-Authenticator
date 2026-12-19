// ignore: deprecated_member_use // Defer Flutter 3.50 material_ui migration to post-1.0.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sahayak/app/sahayak_app.dart';
import 'package:sahayak/core/ffi/vault_bridge_client.dart';
import 'package:sahayak/core/platform/android_security_channel.dart';
import 'package:sahayak/core/providers/core_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Global Riverpod 3 no-retry policy so failed master password unlocks never
/// silently trigger repeated attempts or escalate backoff counters.
Duration? _disableGlobalProviderRetry(int retryCount, Object error) => null;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  await initializeRustBridge();
  const securityChannel = MethodChannelAndroidSecurity();

  final prefs = await SharedPreferences.getInstance();
  final vaultPaths = await VaultPaths.resolveDefault();

  runApp(
    ProviderScope(
      retry: _disableGlobalProviderRetry,
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        vaultPathsProvider.overrideWithValue(vaultPaths),
        androidSecurityChannelProvider.overrideWithValue(securityChannel),
      ],
      child: const SahayakApp(),
    ),
  );
}
