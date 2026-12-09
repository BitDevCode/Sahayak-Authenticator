// ignore: deprecated_member_use // Defer Flutter 3.50 material_ui migration to post-1.0.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sahayak/app/theme/app_spacing.dart';
import 'package:sahayak/core/errors/app_failure.dart';
import 'package:sahayak/core/lifecycle/vault_lifecycle_observer.dart';
import 'package:sahayak/core/providers/core_providers.dart';
import 'package:sahayak/features/auth_lock/presentation/vault_session_controller.dart';
import 'package:sahayak/features/vault_setup/domain/password_strength.dart';
import 'package:sahayak/l10n/generated/app_localizations.dart';

/// Screen 1 — First-launch Vault Setup (Create Master Password or Restore `.sahayak`).
class VaultSetupScreen extends ConsumerStatefulWidget {
  const VaultSetupScreen({super.key});

  @override
  ConsumerState<VaultSetupScreen> createState() => _VaultSetupScreenState();
}

class _VaultSetupScreenState extends ConsumerState<VaultSetupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();

  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  PasswordStrengthAssessment _strength = PasswordStrengthEvaluator.evaluate('');
  AppFailure? _inlineFailure;

  @override
  void dispose() {
    _passwordController.clear();
    _confirmController.clear();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _submitCreateVault() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final password = _passwordController.text;
    _passwordController.clear();
    _confirmController.clear();
    setState(() {
      _strength = PasswordStrengthEvaluator.evaluate('');
      _inlineFailure = null;
    });

    final failure = await ref
        .read(vaultSessionProvider.notifier)
        .createVault(password);
    if (!mounted) return;
    if (failure != null) {
      setState(() => _inlineFailure = failure);
    }
  }

  Future<void> _startFirstLaunchRestore() async {
    try {
      final bytes = await ref
          .read(externalPickerInFlightProvider.notifier)
          .runGuarded(
            () => ref.read(androidSecurityChannelProvider).importBackupViaSaf(),
          );
      if (!mounted || bytes == null) return;

      final password = await _promptBackupPassword(context);
      if (!mounted || password == null || password.isEmpty) return;

      final failure = await ref
          .read(vaultSessionProvider.notifier)
          .restoreFirstLaunchBackup(
            backupBytes: bytes,
            backupPassword: password,
          );
      if (!mounted) return;
      if (failure != null) {
        setState(() => _inlineFailure = failure);
      }
    } on AppFailure catch (failure) {
      if (!mounted) return;
      setState(() => _inlineFailure = failure);
    } catch (_) {
      if (!mounted) return;
      setState(() => _inlineFailure = const UnexpectedVaultFailure());
    }
  }

  Future<String?> _promptBackupPassword(BuildContext context) =>
      showDialog<String>(
        context: context,
        builder: (dialogContext) => const _SetupRestorePasswordDialog(),
      );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final sessionAsync = ref.watch(vaultSessionProvider);
    final isBusy = sessionAsync.value?.isBusy ?? false;

    final strengthText = switch (_strength.level) {
      PasswordStrengthLevel.weak => l10n.setupStrengthWeak,
      PasswordStrengthLevel.fair => l10n.setupStrengthFair,
      PasswordStrengthLevel.good => l10n.setupStrengthGood,
      PasswordStrengthLevel.strong => l10n.setupStrengthStrong,
    };
    final strengthColor = switch (_strength.level) {
      PasswordStrengthLevel.weak => colorScheme.error,
      PasswordStrengthLevel.fair => colorScheme.tertiary,
      PasswordStrengthLevel.good => colorScheme.secondary,
      PasswordStrengthLevel.strong => colorScheme.primary,
    };

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.s24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        width: AppSpacing.s64,
                        height: AppSpacing.s64,
                        decoration: BoxDecoration(
                          color: colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(
                            AppSpacing.radiusCard,
                          ),
                        ),
                        child: Icon(
                          Icons.shield_outlined,
                          size: AppSpacing.s32,
                          color: colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.s24),
                    Text(
                      l10n.setupTitle,
                      style: theme.textTheme.headlineMedium,
                    ),
                    const SizedBox(height: AppSpacing.s8),
                    Text(
                      l10n.setupSubtitle,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.s24),
                    if (_inlineFailure != null) ...[
                      Card(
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
                                  _inlineFailure!.localizedMessage(l10n),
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
                    TextFormField(
                      key: const Key('setup_master_password_field'),
                      controller: _passwordController,
                      obscureText: _obscurePassword,
                      enabled: !isBusy,
                      autocorrect: false,
                      enableSuggestions: false,
                      enableIMEPersonalizedLearning: false,
                      textInputAction: TextInputAction.next,
                      onChanged: (value) {
                        setState(() {
                          _strength = PasswordStrengthEvaluator.evaluate(value);
                        });
                      },
                      decoration: InputDecoration(
                        labelText: l10n.setupMasterPasswordLabel,
                        helperText: l10n.setupPasswordHelper,
                        helperMaxLines: 2,
                        prefixIcon: const Icon(Icons.lock_outline),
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
                      validator: (value) {
                        final text = value ?? '';
                        if (text.length <
                            PasswordStrengthEvaluator.minMasterPasswordLength) {
                          return l10n.setupPasswordTooShort(
                            PasswordStrengthEvaluator.minMasterPasswordLength,
                          );
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: AppSpacing.s12),
                    Semantics(
                      label: l10n.setupStrengthLabel(strengthText),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(
                              AppSpacing.radiusPill,
                            ),
                            child: LinearProgressIndicator(
                              value: _strength.score,
                              minHeight: AppSpacing.s8,
                              color: strengthColor,
                              backgroundColor:
                                  colorScheme.surfaceContainerHighest,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.s4),
                          Text(
                            l10n.setupStrengthLabel(strengthText),
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: strengthColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.s16),
                    TextFormField(
                      key: const Key('setup_confirm_password_field'),
                      controller: _confirmController,
                      obscureText: _obscureConfirm,
                      enabled: !isBusy,
                      autocorrect: false,
                      enableSuggestions: false,
                      enableIMEPersonalizedLearning: false,
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _submitCreateVault(),
                      decoration: InputDecoration(
                        labelText: l10n.setupConfirmPasswordLabel,
                        prefixIcon: const Icon(Icons.lock_reset_outlined),
                        suffixIcon: IconButton(
                          tooltip: l10n.setupShowPasswordTooltip,
                          onPressed: () => setState(
                            () => _obscureConfirm = !_obscureConfirm,
                          ),
                          icon: Icon(
                            _obscureConfirm
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ),
                      validator: (value) {
                        if (value != _passwordController.text) {
                          return l10n.setupPasswordMismatch;
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: AppSpacing.s24),
                    FilledButton.icon(
                      key: const Key('setup_create_vault_button'),
                      onPressed: isBusy ? null : _submitCreateVault,
                      icon: isBusy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.enhanced_encryption_outlined),
                      label: Text(l10n.setupCreateVaultButton),
                    ),
                    const SizedBox(height: AppSpacing.s12),
                    OutlinedButton.icon(
                      key: const Key('setup_restore_backup_button'),
                      onPressed: isBusy ? null : _startFirstLaunchRestore,
                      icon: const Icon(Icons.restore_outlined),
                      label: Text(l10n.setupRestoreBackupButton),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SetupRestorePasswordDialog extends StatefulWidget {
  const _SetupRestorePasswordDialog();

  @override
  State<_SetupRestorePasswordDialog> createState() =>
      _SetupRestorePasswordDialogState();
}

class _SetupRestorePasswordDialogState
    extends State<_SetupRestorePasswordDialog> {
  final _controller = TextEditingController();
  bool _obscurePassword = true;

  @override
  void dispose() {
    _controller.clear();
    _controller.dispose();
    super.dispose();
  }

  void _cancel() {
    _controller.clear();
    Navigator.of(context).pop();
  }

  void _submit() {
    final value = _controller.text;
    _controller.clear();
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.settingsImportPasswordTitle),
      content: TextField(
        key: const Key('setup_restore_password_field'),
        controller: _controller,
        obscureText: _obscurePassword,
        autofocus: true,
        autocorrect: false,
        enableSuggestions: false,
        enableIMEPersonalizedLearning: false,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(
          labelText: l10n.settingsImportPasswordLabel,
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
      actions: [
        TextButton(onPressed: _cancel, child: Text(l10n.actionCancel)),
        FilledButton(onPressed: _submit, child: Text(l10n.actionContinue)),
      ],
    );
  }
}
