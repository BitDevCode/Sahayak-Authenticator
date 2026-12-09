// ignore: deprecated_member_use // Defer Flutter 3.50 material_ui migration to post-1.0.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sahayak/app/theme/app_spacing.dart';
import 'package:sahayak/core/errors/app_failure.dart';
import 'package:sahayak/features/auth_lock/domain/vault_session_state.dart';
import 'package:sahayak/features/auth_lock/presentation/vault_session_controller.dart';
import 'package:sahayak/l10n/generated/app_localizations.dart';

/// Screen 2 — Biometric & Master Password Lock Screen with persistent backoff countdown.
class LockScreen extends ConsumerStatefulWidget {
  const LockScreen({super.key});

  @override
  ConsumerState<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<LockScreen> {
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;

  @override
  void dispose() {
    _passwordController.clear();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submitPassword() async {
    final password = _passwordController.text;
    if (password.isEmpty) return;
    _passwordController.clear();
    await ref.read(vaultSessionProvider.notifier).unlockWithPassword(password);
  }

  Future<void> _triggerBiometricUnlock() async {
    final l10n = AppLocalizations.of(context);
    await ref
        .read(vaultSessionProvider.notifier)
        .unlockWithBiometrics(
          promptTitle: l10n.lockBiometricPromptTitle,
          promptSubtitle: l10n.lockBiometricPromptSubtitle,
          negativeButtonText: l10n.actionUsePassword,
        );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final sessionAsync = ref.watch(vaultSessionProvider);

    return Scaffold(
      body: SafeArea(
        child: sessionAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) {
            final msg = error is AppFailure
                ? error.localizedMessage(l10n)
                : l10n.errorUnexpected;
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.s24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.error_outline,
                      size: AppSpacing.s48,
                      color: colorScheme.error,
                    ),
                    const SizedBox(height: AppSpacing.s16),
                    Text(msg, textAlign: TextAlign.center),
                    const SizedBox(height: AppSpacing.s16),
                    FilledButton(
                      onPressed: () => ref.invalidate(vaultSessionProvider),
                      child: Text(l10n.actionRetry),
                    ),
                  ],
                ),
              ),
            );
          },
          data: (session) => _buildContent(
            context: context,
            l10n: l10n,
            theme: theme,
            colorScheme: colorScheme,
            session: session,
          ),
        ),
      ),
    );
  }

  Widget _buildContent({
    required BuildContext context,
    required AppLocalizations l10n,
    required ThemeData theme,
    required ColorScheme colorScheme,
    required VaultSessionState session,
  }) {
    final isLockedOut = session.isLockedOut;
    final isBusy = session.isBusy;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.s24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  width: AppSpacing.s64,
                  height: AppSpacing.s64,
                  decoration: BoxDecoration(
                    color: isLockedOut
                        ? colorScheme.errorContainer
                        : colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
                  ),
                  child: Icon(
                    isLockedOut ? Icons.timer_off_outlined : Icons.lock_outline,
                    size: AppSpacing.s32,
                    color: isLockedOut
                        ? colorScheme.onErrorContainer
                        : colorScheme.onPrimaryContainer,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.s24),
              Text(l10n.lockTitle, style: theme.textTheme.headlineMedium),
              const SizedBox(height: AppSpacing.s8),
              Text(
                l10n.lockSubtitle,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.s24),
              if (session.biometricKeyInvalidated) ...[
                Card(
                  key: const Key('lock_key_invalidated_banner'),
                  color: colorScheme.tertiaryContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.s16),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.fingerprint,
                          color: colorScheme.onTertiaryContainer,
                        ),
                        const SizedBox(width: AppSpacing.s12),
                        Expanded(
                          child: Text(
                            l10n.lockKeyInvalidatedBanner,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onTertiaryContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.s16),
              ],
              if (isLockedOut) ...[
                Card(
                  key: const Key('lock_lockout_banner'),
                  color: colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.s16),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.gpp_maybe_outlined,
                          color: colorScheme.onErrorContainer,
                        ),
                        const SizedBox(width: AppSpacing.s12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                l10n.lockoutBannerTitle,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  color: colorScheme.onErrorContainer,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.s4),
                              Text(
                                l10n.lockoutBannerMessage(
                                  formatBackoffDuration(
                                    session.lockoutRemainingSeconds,
                                  ),
                                ),
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: colorScheme.onErrorContainer,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.s16),
              ] else if (session.lastFailure != null) ...[
                Card(
                  key: const Key('lock_error_banner'),
                  color: colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.s12),
                    child: Row(
                      children: [
                        Icon(
                          Icons.error_outline,
                          color: colorScheme.onErrorContainer,
                        ),
                        const SizedBox(width: AppSpacing.s12),
                        Expanded(
                          child: Text(
                            session.lastFailure
                                        is AuthenticationFailedFailure &&
                                    session.failedAttempts > 0
                                ? l10n.lockFailedAttemptsHint(
                                    session.failedAttempts,
                                  )
                                : session.lastFailure!.localizedMessage(l10n),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onErrorContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.s16),
              ],
              TextField(
                key: const Key('lock_password_field'),
                controller: _passwordController,
                obscureText: _obscurePassword,
                enabled: !isBusy && !isLockedOut,
                autocorrect: false,
                enableSuggestions: false,
                enableIMEPersonalizedLearning: false,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submitPassword(),
                decoration: InputDecoration(
                  labelText: l10n.lockPasswordLabel,
                  prefixIcon: const Icon(Icons.key_outlined),
                  suffixIcon: IconButton(
                    tooltip: l10n.setupShowPasswordTooltip,
                    onPressed: () =>
                        setState(() => _obscurePassword = !_obscurePassword),
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.s16),
              FilledButton.icon(
                key: const Key('lock_unlock_button'),
                onPressed: (isBusy || isLockedOut) ? null : _submitPassword,
                icon: isBusy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.lock_open_outlined),
                label: Text(
                  isBusy ? l10n.lockUnlockingButton : l10n.lockUnlockButton,
                ),
              ),
              if (isBusy) ...[
                const SizedBox(height: AppSpacing.s12),
                const LinearProgressIndicator(
                  key: Key('lock_busy_progress_indicator'),
                ),
              ],
              if (session.canUseBiometrics) ...[
                const SizedBox(height: AppSpacing.s12),
                OutlinedButton.icon(
                  key: const Key('lock_biometric_button'),
                  onPressed: isBusy ? null : _triggerBiometricUnlock,
                  icon: const Icon(Icons.fingerprint),
                  label: Text(l10n.lockBiometricButton),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
