import 'dart:async';

import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use // Defer Flutter 3.50 material_ui migration to post-1.0.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sahayak/app/sahayak_app.dart';
import 'package:sahayak/app/startup_error_app.dart';
import 'package:sahayak/core/ffi/vault_bridge_client.dart';
import 'package:sahayak/core/platform/android_security_channel.dart';
import 'package:sahayak/core/providers/core_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Global Riverpod 3 no-retry policy so failed master password unlocks never
/// silently trigger repeated attempts or escalate backoff counters.
Duration? _disableGlobalProviderRetry(int retryCount, Object error) => null;

/// Installs offline-only, release-safe global error handlers that send nothing
/// off-device and suppress exception payloads/secrets in release builds.
void installGlobalErrorHandlers() {
  FlutterError.onError = (FlutterErrorDetails details) {
    if (!kReleaseMode) {
      FlutterError.presentError(details);
    }
  };
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) =>
      true;
}

Future<({SharedPreferences prefs, VaultPaths vaultPaths})>
_initializeVaultDependencies() async {
  await initializeRustBridge();
  final prefs = await SharedPreferences.getInstance();
  final vaultPaths = await VaultPaths.resolveDefault();
  return (prefs: prefs, vaultPaths: vaultPaths);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  installGlobalErrorHandlers();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  runApp(
    const SahayakBootstrap(
      initializeDependencies: _initializeVaultDependencies,
      securityChannel: MethodChannelAndroidSecurity(),
    ),
  );
}

/// Bootstraps required native/storage dependencies before mounting [SahayakApp],
/// displaying a localized [StartupErrorApp] with Retry if setup fails.
class SahayakBootstrap extends StatefulWidget {
  const SahayakBootstrap({
    required this.initializeDependencies,
    required this.securityChannel,
    this.appBuilder,
    super.key,
  });

  final Future<({SharedPreferences prefs, VaultPaths vaultPaths})> Function()
  initializeDependencies;
  final AndroidSecurityChannel securityChannel;
  final Widget Function(SharedPreferences prefs, VaultPaths vaultPaths)?
  appBuilder;

  @override
  State<SahayakBootstrap> createState() => _SahayakBootstrapState();
}

class _SahayakBootstrapState extends State<SahayakBootstrap> {
  ({SharedPreferences prefs, VaultPaths vaultPaths})? _ready;
  bool _failed = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final result = await widget.initializeDependencies();
      if (!mounted) return;
      setState(() {
        _ready = result;
        _loading = false;
        _failed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ready = _ready;
    if (ready != null) {
      if (widget.appBuilder != null) {
        return widget.appBuilder!(ready.prefs, ready.vaultPaths);
      }
      return ProviderScope(
        retry: _disableGlobalProviderRetry,
        overrides: [
          sharedPreferencesProvider.overrideWithValue(ready.prefs),
          vaultPathsProvider.overrideWithValue(ready.vaultPaths),
          androidSecurityChannelProvider.overrideWithValue(
            widget.securityChannel,
          ),
        ],
        child: const SahayakApp(),
      );
    }

    if (_failed) {
      return StartupErrorApp(
        isRetrying: _loading,
        onRetry: () => unawaited(_load()),
      );
    }

    return const SizedBox.shrink();
  }
}
