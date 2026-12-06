// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sahayak/app/theme/app_spacing.dart';
import 'package:sahayak/core/platform/android_security_channel.dart';
import 'package:sahayak/features/auth_lock/presentation/vault_session_controller.dart';
import 'package:sahayak/features/settings_backup/domain/app_preferences.dart';
import 'package:sahayak/features/settings_backup/presentation/app_preferences_controller.dart';
import 'package:sahayak/features/settings_backup/presentation/settings_backup_controller.dart';
import 'package:sahayak/features/settings_backup/presentation/widgets/restore_backup_wizard.dart';
import 'package:sahayak/features/vault_setup/domain/password_strength.dart';
import 'package:sahayak/l10n/generated/app_localizations.dart';

/// Screen 5 — Settings, Security Controls, and Encrypted `.sahayak` Backup Management.
class SettingsBackupScreen extends ConsumerWidget {
  const SettingsBackupScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final prefs = ref.watch(appPreferencesProvider);
    final session = ref.watch(vaultSessionProvider).value;
    final backupState = ref.watch(settingsBackupControllerProvider);

    final bioAvailable =
        session?.biometricCapability == DeviceBiometricCapability.available;
    final bioEnabled = session?.biometricSlotPresent ?? false;
    final isUnlocked = session?.isUnlocked ?? false;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsTitle)),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.s16),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _SectionHeader(title: l10n.settingsSectionSecurity),
                  Card(
                    child: Column(
                      children: [
                        SwitchListTile(
                          key: const Key('settings_biometric_switch'),
                          secondary: const Icon(Icons.fingerprint),
                          title: Text(l10n.settingsBiometricTitle),
                          subtitle: Text(
                            bioAvailable
                                ? l10n.settingsBiometricSubtitle
                                : l10n.settingsBiometricUnavailable,
                          ),
                          value: bioEnabled,
                          onChanged:
                              (!bioAvailable ||
                                  !isUnlocked ||
                                  backupState.isBusy)
                              ? null
                              : (enabled) => _toggleBiometrics(
                                  context: context,
                                  ref: ref,
                                  enabled: enabled,
                                ),
                        ),
                        const Divider(height: 1),
                        ListTile(
                          leading: const Icon(Icons.timer_outlined),
                          title: Text(l10n.settingsAutoLockTitle),
                          subtitle: Text(
                            _autoLockLabel(l10n, prefs.autoLockOption),
                          ),
                          trailing: DropdownButton<AutoLockOption>(
                            value: prefs.autoLockOption,
                            underline: const SizedBox.shrink(),
                            items: [
                              DropdownMenuItem(
                                value: AutoLockOption.immediate,
                                child: Text(l10n.settingsAutoLockImmediate),
                              ),
                              DropdownMenuItem(
                                value: AutoLockOption.oneMinute,
                                child: Text(l10n.settingsAutoLock1Min),
                              ),
                              DropdownMenuItem(
                                value: AutoLockOption.fiveMinutes,
                                child: Text(l10n.settingsAutoLock5Min),
                              ),
                            ],
                            onChanged: (option) {
                              if (option != null) {
                                ref
                                    .read(appPreferencesProvider.notifier)
                                    .setAutoLockOption(option);
                              }
                            },
                          ),
                        ),
                        const Divider(height: 1),
                        ListTile(
                          key: const Key('settings_change_password_tile'),
                          leading: const Icon(Icons.password_outlined),
                          title: Text(l10n.settingsChangePasswordTitle),
                          subtitle: Text(l10n.settingsChangePasswordSubtitle),
                          trailing: const Icon(Icons.chevron_right),
                          enabled: isUnlocked && !backupState.isBusy,
                          onTap: () => _showChangePasswordDialog(context, ref),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.s24),
                  _SectionHeader(title: l10n.settingsSectionBackup),
                  Card(
                    child: Column(
                      children: [
                        ListTile(
                          key: const Key('settings_export_backup_tile'),
                          leading: const Icon(Icons.file_upload_outlined),
                          title: Text(l10n.settingsExportBackupTitle),
                          subtitle: Text(l10n.settingsExportBackupSubtitle),
                          trailing: const Icon(Icons.chevron_right),
                          enabled: isUnlocked && !backupState.isBusy,
                          onTap: () => _showExportDialog(context, ref),
                        ),
                        const Divider(height: 1),
                        ListTile(
                          key: const Key('settings_import_backup_tile'),
                          leading: const Icon(Icons.file_download_outlined),
                          title: Text(l10n.settingsImportBackupTitle),
                          subtitle: Text(l10n.settingsImportBackupSubtitle),
                          trailing: const Icon(Icons.chevron_right),
                          enabled: isUnlocked && !backupState.isBusy,
                          onTap: () => RestoreBackupWizard.run(
                            context: context,
                            ref: ref,
                            isVaultUnlocked: isUnlocked,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.s24),
                  _SectionHeader(title: l10n.settingsSectionAppearance),
                  Card(
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(AppSpacing.s16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                l10n.settingsThemeTitle,
                                style: theme.textTheme.titleSmall,
                              ),
                              const SizedBox(height: AppSpacing.s12),
                              SegmentedButton<AppThemePreference>(
                                segments: [
                                  ButtonSegment(
                                    value: AppThemePreference.system,
                                    label: Text(l10n.settingsThemeSystem),
                                  ),
                                  ButtonSegment(
                                    value: AppThemePreference.light,
                                    label: Text(l10n.settingsThemeLight),
                                  ),
                                  ButtonSegment(
                                    value: AppThemePreference.dark,
                                    label: Text(l10n.settingsThemeDark),
                                  ),
                                  ButtonSegment(
                                    value: AppThemePreference.amoled,
                                    label: Text(l10n.settingsThemeAmoled),
                                  ),
                                ],
                                selected: {prefs.themePreference},
                                onSelectionChanged: (selection) => ref
                                    .read(appPreferencesProvider.notifier)
                                    .setThemePreference(selection.first),
                              ),
                            ],
                          ),
                        ),
                        const Divider(height: 1),
                        SwitchListTile(
                          secondary: const Icon(Icons.palette_outlined),
                          title: Text(l10n.settingsDynamicColorTitle),
                          subtitle: Text(l10n.settingsDynamicColorSubtitle),
                          value: prefs.dynamicColorEnabled,
                          onChanged: (enabled) => ref
                              .read(appPreferencesProvider.notifier)
                              .setDynamicColorEnabled(enabled: enabled),
                        ),
                        const Divider(height: 1),
                        Padding(
                          padding: const EdgeInsets.all(AppSpacing.s16),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  l10n.settingsDensityTitle,
                                  style: theme.textTheme.titleSmall,
                                ),
                              ),
                              SegmentedButton<CardDensity>(
                                segments: [
                                  ButtonSegment(
                                    value: CardDensity.comfortable,
                                    label: Text(
                                      l10n.settingsDensityComfortable,
                                    ),
                                  ),
                                  ButtonSegment(
                                    value: CardDensity.compact,
                                    label: Text(l10n.settingsDensityCompact),
                                  ),
                                ],
                                selected: {prefs.cardDensity},
                                onSelectionChanged: (selection) => ref
                                    .read(appPreferencesProvider.notifier)
                                    .setCardDensity(selection.first),
                              ),
                            ],
                          ),
                        ),
                        const Divider(height: 1),
                        SwitchListTile(
                          secondary: const Icon(Icons.visibility_off_outlined),
                          title: Text(l10n.settingsPrivacyToggleTitle),
                          subtitle: Text(l10n.settingsPrivacyToggleSubtitle),
                          value: prefs.privacyMaskByDefault,
                          onChanged: (enabled) => ref
                              .read(appPreferencesProvider.notifier)
                              .setPrivacyMaskByDefault(enabled: enabled),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.s24),
                  _SectionHeader(title: l10n.settingsSectionAbout),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.verified_user_outlined),
                      title: Text(l10n.settingsAboutTitle),
                      subtitle: Text(l10n.settingsAboutSubtitle),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.s24),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _autoLockLabel(AppLocalizations l10n, AutoLockOption option) =>
      switch (option) {
        AutoLockOption.immediate => l10n.settingsAutoLockImmediate,
        AutoLockOption.oneMinute => l10n.settingsAutoLock1Min,
        AutoLockOption.fiveMinutes => l10n.settingsAutoLock5Min,
      };

  Future<void> _toggleBiometrics({
    required BuildContext context,
    required WidgetRef ref,
    required bool enabled,
  }) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final failure = await ref
        .read(settingsBackupControllerProvider.notifier)
        .setBiometricsEnabled(
          enabled: enabled,
          promptTitle: l10n.settingsBiometricPromptEnableTitle,
          promptSubtitle: l10n.settingsBiometricPromptEnableSubtitle,
          negativeButtonText: l10n.actionCancel,
        );
    if (!context.mounted) return;
    if (failure != null) {
      messenger.showSnackBar(
        SnackBar(content: Text(failure.localizedMessage(l10n))),
      );
      return;
    }
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          enabled
              ? l10n.settingsBiometricEnabledSnackbar
              : l10n.settingsBiometricDisabledSnackbar,
        ),
      ),
    );
  }

  Future<void> _showExportDialog(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final controller = TextEditingController();

    final password = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.settingsExportConfirmTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l10n.settingsExportConfirmBody),
            const SizedBox(height: AppSpacing.s16),
            TextField(
              controller: controller,
              obscureText: true,
              autofocus: true,
              decoration: InputDecoration(
                labelText: l10n.lockPasswordLabel,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.actionCancel),
          ),
          FilledButton(
            onPressed: () {
              final value = controller.text;
              controller.clear();
              Navigator.of(dialogContext).pop(value);
            },
            child: Text(l10n.actionConfirm),
          ),
        ],
      ),
    );
    controller.clear();
    controller.dispose();

    if (!context.mounted || password == null || password.isEmpty) return;

    final (saved, failure) = await ref
        .read(settingsBackupControllerProvider.notifier)
        .exportEncryptedBackup(confirmMasterPassword: password);
    if (!context.mounted) return;
    if (failure != null) {
      messenger.showSnackBar(
        SnackBar(content: Text(failure.localizedMessage(l10n))),
      );
    } else if (saved) {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.settingsExportSuccessSnackbar)),
      );
    }
  }

  Future<void> _showChangePasswordDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final formKey = GlobalKey<FormState>();
    final currentCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();

    final result = await showDialog<(String, String)>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.settingsChangePasswordTitle),
        content: Form(
          key: formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: currentCtrl,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: l10n.settingsCurrentPasswordLabel,
                  ),
                  validator: (v) => (v == null || v.isEmpty)
                      ? l10n.editorRequiredFieldError
                      : null,
                ),
                const SizedBox(height: AppSpacing.s12),
                TextFormField(
                  controller: newCtrl,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: l10n.settingsNewPasswordLabel,
                  ),
                  validator: (v) {
                    final text = v ?? '';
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
                TextFormField(
                  controller: confirmCtrl,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: l10n.settingsConfirmNewPasswordLabel,
                  ),
                  validator: (v) =>
                      v != newCtrl.text ? l10n.setupPasswordMismatch : null,
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.actionCancel),
          ),
          FilledButton(
            onPressed: () {
              if (!(formKey.currentState?.validate() ?? false)) return;
              final pair = (currentCtrl.text, newCtrl.text);
              currentCtrl.clear();
              newCtrl.clear();
              confirmCtrl.clear();
              Navigator.of(dialogContext).pop(pair);
            },
            child: Text(l10n.actionSave),
          ),
        ],
      ),
    );
    currentCtrl.clear();
    newCtrl.clear();
    confirmCtrl.clear();
    currentCtrl.dispose();
    newCtrl.dispose();
    confirmCtrl.dispose();

    if (!context.mounted || result == null) return;

    final failure = await ref
        .read(settingsBackupControllerProvider.notifier)
        .changeMasterPassword(
          currentPassword: result.$1,
          newPassword: result.$2,
        );
    if (!context.mounted) return;
    if (failure != null) {
      messenger.showSnackBar(
        SnackBar(content: Text(failure.localizedMessage(l10n))),
      );
      return;
    }
    messenger.showSnackBar(
      SnackBar(content: Text(l10n.settingsPasswordChangedSnackbar)),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(
        left: AppSpacing.s4,
        bottom: AppSpacing.s8,
      ),
      child: Text(
        title,
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.primary,
        ),
      ),
    );
  }
}
