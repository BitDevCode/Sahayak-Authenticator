import 'package:dynamic_color/dynamic_color.dart';
// ignore: deprecated_member_use // Defer Flutter 3.50 material_ui migration to post-1.0.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sahayak/app/router.dart';
import 'package:sahayak/app/theme/app_theme.dart';
import 'package:sahayak/core/lifecycle/vault_lifecycle_observer.dart';
import 'package:sahayak/features/settings_backup/domain/app_preferences.dart';
import 'package:sahayak/features/settings_backup/presentation/app_preferences_controller.dart';
import 'package:sahayak/l10n/generated/app_localizations.dart';

/// Root Material 3 application shell wired with Dynamic Color, AMOLED True-Black,
/// ARB localization, GoRouter lock guards, and lifecycle auto-lock observer.
class SahayakApp extends ConsumerWidget {
  const SahayakApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(appPreferencesProvider);
    final router = ref.watch(appRouterProvider);

    final themeMode = switch (prefs.themePreference) {
      AppThemePreference.system => ThemeMode.system,
      AppThemePreference.light => ThemeMode.light,
      AppThemePreference.dark || AppThemePreference.amoled => ThemeMode.dark,
    };
    final amoled = prefs.themePreference == AppThemePreference.amoled;

    return DynamicColorBuilder(
      builder: (lightDynamic, darkDynamic) {
        final lightTheme = AppTheme.light(
          dynamicScheme: prefs.dynamicColorEnabled ? lightDynamic : null,
        );
        final darkTheme = AppTheme.dark(
          dynamicScheme: prefs.dynamicColorEnabled ? darkDynamic : null,
          amoledBlack: amoled,
        );

        return VaultLifecycleObserver(
          child: MaterialApp.router(
            onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
            debugShowCheckedModeBanner: false,
            theme: lightTheme,
            darkTheme: darkTheme,
            themeMode: themeMode,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
            builder: (context, child) {
              final overlayStyle = AppTheme.systemUiOverlayStyleFor(
                Theme.of(context).brightness,
              );
              return AnnotatedRegion<SystemUiOverlayStyle>(
                value: overlayStyle,
                child: child ?? const SizedBox.shrink(),
              );
            },
          ),
        );
      },
    );
  }
}
