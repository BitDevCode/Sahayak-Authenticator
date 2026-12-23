// ignore: deprecated_member_use // Defer Flutter 3.50 material_ui migration to post-1.0.
import 'package:flutter/material.dart';
import 'package:sahayak/app/theme/app_spacing.dart';
import 'package:sahayak/app/theme/app_theme.dart';
import 'package:sahayak/l10n/generated/app_localizations.dart';

/// Minimal localized fallback UI shown when pre-`SahayakApp` initialization
/// (Rust bridge, SharedPreferences, or vault path resolution) fails.
class StartupErrorApp extends StatelessWidget {
  const StartupErrorApp({
    required this.onRetry,
    this.isRetrying = false,
    super.key,
  });

  final VoidCallback onRetry;
  final bool isRetrying;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: _StartupErrorScaffold(isRetrying: isRetrying, onRetry: onRetry),
    );
  }
}

class _StartupErrorScaffold extends StatelessWidget {
  const _StartupErrorScaffold({
    required this.isRetrying,
    required this.onRetry,
  });

  final bool isRetrying;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.s24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.error_outline,
                    size: AppSpacing.s48,
                    color: colorScheme.error,
                  ),
                  const SizedBox(height: AppSpacing.s16),
                  Text(
                    l10n.startupErrorTitle,
                    style: theme.textTheme.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppSpacing.s8),
                  Text(
                    l10n.startupErrorMessage,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppSpacing.s24),
                  FilledButton(
                    key: const Key('startup_retry_button'),
                    onPressed: isRetrying ? null : onRetry,
                    child: isRetrying
                        ? const SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(l10n.actionRetry),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
