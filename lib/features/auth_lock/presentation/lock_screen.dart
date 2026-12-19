import 'dart:async';

// ignore: deprecated_member_use // Defer Flutter 3.50 material_ui migration to post-1.0.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
    final failure = await ref
        .read(vaultSessionProvider.notifier)
        .unlockWithPassword(password);
    if (!mounted) return;
    if (failure != null) {
      unawaited(HapticFeedback.heavyImpact());
    }
  }

  Future<void> _triggerBiometricUnlock() async {
    final l10n = AppLocalizations.of(context);
    final failure = await ref
        .read(vaultSessionProvider.notifier)
        .unlockWithBiometrics(
          promptTitle: l10n.lockBiometricPromptTitle,
          promptSubtitle: l10n.lockBiometricPromptSubtitle,
          negativeButtonText: l10n.actionUsePassword,
        );
    if (!mounted) return;
    final unlocked = ref.read(vaultSessionProvider).value?.isUnlocked ?? false;
    if (failure == null && unlocked) {
      unawaited(HapticFeedback.mediumImpact());
    }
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

    final unlockButtonIcon = isBusy
        ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : const Icon(Icons.lock_open_outlined);
    final unlockButtonLabel = Text(
      isBusy ? l10n.lockUnlockingButton : l10n.lockUnlockButton,
    );
    final lastFailure = session.lastFailure;
    final failureBannerText = lastFailure == null
        ? null
        : (lastFailure is AuthenticationFailedFailure &&
                  session.failedAttempts > 0
              ? l10n.lockFailedAttemptsHint(session.failedAttempts)
              : lastFailure.localizedMessage(l10n));

    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.s24),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: (constraints.maxHeight - AppSpacing.s48).clamp(
              0.0,
              double.infinity,
            ),
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox.shrink(),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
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
                            borderRadius: BorderRadius.circular(
                              AppSpacing.radiusCard,
                            ),
                          ),
                          child: Center(
                            child: isLockedOut
                                ? Icon(
                                    Icons.timer_off_outlined,
                                    size: AppSpacing.s32,
                                    color: colorScheme.onErrorContainer,
                                  )
                                : SizedBox.square(
                                    dimension: AppSpacing.s32,
                                    child: Stack(
                                      alignment: Alignment.center,
                                      children: [
                                        Icon(
                                          Icons.shield_outlined,
                                          size: AppSpacing.s32,
                                          color: colorScheme.onPrimaryContainer,
                                        ),
                                        Icon(
                                          Icons.lock,
                                          size: 13,
                                          color: colorScheme.onPrimaryContainer,
                                        ),
                                      ],
                                    ),
                                  ),
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.s16),
                      Text(
                        l10n.lockTitle,
                        style: theme.textTheme.headlineMedium,
                      ),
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
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        l10n.lockoutBannerTitle,
                                        style: theme.textTheme.titleSmall
                                            ?.copyWith(
                                              color:
                                                  colorScheme.onErrorContainer,
                                            ),
                                      ),
                                      const SizedBox(height: AppSpacing.s4),
                                      Text(
                                        l10n.lockoutBannerMessage(
                                          formatBackoffDuration(
                                            session.lockoutRemainingSeconds,
                                          ),
                                        ),
                                        style: theme.textTheme.bodyMedium
                                            ?.copyWith(
                                              color:
                                                  colorScheme.onErrorContainer,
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
                      ] else if (failureBannerText != null) ...[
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
                                    failureBannerText,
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
                      if (session.canUseBiometrics) ...[
                        FilledButton.icon(
                          key: const Key('lock_biometric_button'),
                          onPressed: isBusy ? null : _triggerBiometricUnlock,
                          icon: const Icon(Icons.fingerprint),
                          label: Text(l10n.lockBiometricButton),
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
                            onPressed: () => setState(
                              () => _obscurePassword = !_obscurePassword,
                            ),
                            icon: Icon(
                              _obscurePassword
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.s16),
                      if (session.canUseBiometrics)
                        FilledButton.tonalIcon(
                          key: const Key('lock_unlock_button'),
                          onPressed: (isBusy || isLockedOut)
                              ? null
                              : _submitPassword,
                          icon: unlockButtonIcon,
                          label: unlockButtonLabel,
                        )
                      else
                        FilledButton.icon(
                          key: const Key('lock_unlock_button'),
                          onPressed: (isBusy || isLockedOut)
                              ? null
                              : _submitPassword,
                          icon: unlockButtonIcon,
                          label: unlockButtonLabel,
                        ),
                      if (isBusy) ...[
                        const SizedBox(height: AppSpacing.s12),
                        const LinearProgressIndicator(
                          key: Key('lock_busy_progress_indicator'),
                        ),
                      ],
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.s24),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.verified_user_outlined,
                          size: 16,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: AppSpacing.s8),
                        Flexible(
                          child: Text(
                            l10n.lockOfflineTrustFooter,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ],
                    ),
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
