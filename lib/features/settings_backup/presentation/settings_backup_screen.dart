import 'dart:async';

// ignore: deprecated_member_use // Defer Flutter 3.50 material_ui migration to post-1.0.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sahayak/app/theme/app_spacing.dart';
import 'package:sahayak/core/lifecycle/user_activity_provider.dart';
import 'package:sahayak/core/platform/android_security_channel.dart';
import 'package:sahayak/core/providers/core_providers.dart';
import 'package:sahayak/features/auth_lock/presentation/vault_session_controller.dart';
import 'package:sahayak/features/settings_backup/domain/app_preferences.dart';
import 'package:sahayak/features/settings_backup/domain/diagnostic_info.dart';
import 'package:sahayak/features/settings_backup/presentation/app_preferences_controller.dart';
import 'package:sahayak/features/settings_backup/presentation/settings_backup_controller.dart';
import 'package:sahayak/features/settings_backup/presentation/widgets/restore_backup_wizard.dart';
import 'package:sahayak/features/vault_home/presentation/vault_home_controller.dart';
import 'package:sahayak/features/vault_setup/domain/password_strength.dart';
import 'package:sahayak/l10n/generated/app_localizations.dart';

/// Screen 5 — Categorized Offline-First Settings: Security, Appearance,
/// Manage Your Data, Support, Share, and Privacy & Audit summary.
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
        key: const Key('settings_list_view'),
        padding: const EdgeInsets.all(AppSpacing.s16),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _SectionHeader(title: l10n.settingsSectionSecurity),
                  _SettingsGroupCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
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
                        const _SettingsDivider(),
                        ListTile(
                          leading: const Icon(Icons.timer_outlined),
                          title: Text(l10n.settingsAutoLockTitle),
                          subtitle: Text(l10n.settingsAutoLockSubtitle),
                          trailing: DropdownButton<AutoLockOption>(
                            key: const Key('settings_auto_lock_dropdown'),
                            value: prefs.autoLockOption,
                            underline: const SizedBox.shrink(),
                            items: [
                              DropdownMenuItem(
                                value: AutoLockOption.immediate,
                                child: Text(l10n.settingsAutoLockImmediate),
                              ),
                              DropdownMenuItem(
                                value: AutoLockOption.thirtySeconds,
                                child: Text(l10n.settingsAutoLock30Sec),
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
                                unawaited(
                                  ref
                                      .read(appPreferencesProvider.notifier)
                                      .setAutoLockOption(option),
                                );
                              }
                            },
                          ),
                        ),
                        const _SettingsDivider(),
                        ListTile(
                          key: const Key('settings_change_password_tile'),
                          leading: const Icon(Icons.password_outlined),
                          title: Text(l10n.settingsChangePasswordTitle),
                          subtitle: Text(l10n.settingsChangePasswordSubtitle),
                          trailing: const Icon(Icons.chevron_right),
                          enabled: isUnlocked && !backupState.isBusy,
                          onTap: () => _showChangePasswordDialog(context, ref),
                        ),
                        const _SettingsDivider(),
                        SwitchListTile(
                          key: const Key('settings_hide_codes_switch'),
                          secondary: const Icon(Icons.visibility_off_outlined),
                          title: Text(l10n.settingsHideCodesTitle),
                          subtitle: Text(l10n.settingsHideCodesSubtitle),
                          value: prefs.hideCodes,
                          onChanged: (enabled) {
                            ref
                                .read(revealedAccountIdsProvider.notifier)
                                .hideAll();
                            unawaited(
                              ref
                                  .read(appPreferencesProvider.notifier)
                                  .setHideCodes(enabled: enabled),
                            );
                          },
                        ),
                        const _SettingsDivider(),
                        ListTile(
                          key: const Key('settings_local_sync_backup_tile'),
                          leading: const Icon(Icons.sync_lock_outlined),
                          title: Text(l10n.settingsLocalBackupsSyncTitle),
                          subtitle: Text(l10n.settingsLocalBackupsSyncSubtitle),
                          trailing: const Icon(Icons.chevron_right),
                          enabled: isUnlocked && !backupState.isBusy,
                          onTap: () => _showExportDialog(context, ref),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.s24),
                  _SectionHeader(title: l10n.settingsSectionAppearance),
                  _SettingsGroupCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(AppSpacing.s16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                l10n.settingsThemeTitle,
                                style: theme.textTheme.titleSmall,
                              ),
                              const SizedBox(height: AppSpacing.s12),
                              Row(
                                children: [
                                  Expanded(
                                    child: _ThemeOptionButton(
                                      key: const Key('settings_theme_system'),
                                      icon: Icons.brightness_auto_outlined,
                                      label: l10n.settingsThemeSystem,
                                      selected:
                                          prefs.themePreference ==
                                          AppThemePreference.system,
                                      onTap: () {
                                        unawaited(
                                          HapticFeedback.selectionClick(),
                                        );
                                        unawaited(
                                          ref
                                              .read(
                                                appPreferencesProvider.notifier,
                                              )
                                              .setThemePreference(
                                                AppThemePreference.system,
                                              ),
                                        );
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.s8),
                                  Expanded(
                                    child: _ThemeOptionButton(
                                      key: const Key('settings_theme_light'),
                                      icon: Icons.light_mode_outlined,
                                      label: l10n.settingsThemeLight,
                                      selected:
                                          prefs.themePreference ==
                                          AppThemePreference.light,
                                      onTap: () {
                                        unawaited(
                                          HapticFeedback.selectionClick(),
                                        );
                                        unawaited(
                                          ref
                                              .read(
                                                appPreferencesProvider.notifier,
                                              )
                                              .setThemePreference(
                                                AppThemePreference.light,
                                              ),
                                        );
                                      },
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: AppSpacing.s8),
                              Row(
                                children: [
                                  Expanded(
                                    child: _ThemeOptionButton(
                                      key: const Key('settings_theme_dark'),
                                      icon: Icons.dark_mode_outlined,
                                      label: l10n.settingsThemeDark,
                                      selected:
                                          prefs.themePreference ==
                                          AppThemePreference.dark,
                                      onTap: () {
                                        unawaited(
                                          HapticFeedback.selectionClick(),
                                        );
                                        unawaited(
                                          ref
                                              .read(
                                                appPreferencesProvider.notifier,
                                              )
                                              .setThemePreference(
                                                AppThemePreference.dark,
                                              ),
                                        );
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.s8),
                                  Expanded(
                                    child: _ThemeOptionButton(
                                      key: const Key('settings_theme_amoled'),
                                      icon: Icons.contrast_outlined,
                                      label: l10n.settingsThemeAmoled,
                                      selected:
                                          prefs.themePreference ==
                                          AppThemePreference.amoled,
                                      onTap: () {
                                        unawaited(
                                          HapticFeedback.selectionClick(),
                                        );
                                        unawaited(
                                          ref
                                              .read(
                                                appPreferencesProvider.notifier,
                                              )
                                              .setThemePreference(
                                                AppThemePreference.amoled,
                                              ),
                                        );
                                      },
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const _SettingsDivider(),
                        SwitchListTile(
                          key: const Key('settings_dynamic_color_switch'),
                          secondary: const Icon(Icons.palette_outlined),
                          title: Text(l10n.settingsDynamicColorTitle),
                          subtitle: Text(l10n.settingsDynamicColorSubtitle),
                          value: prefs.dynamicColorEnabled,
                          onChanged: (enabled) => unawaited(
                            ref
                                .read(appPreferencesProvider.notifier)
                                .setDynamicColorEnabled(enabled: enabled),
                          ),
                        ),
                        const _SettingsDivider(),
                        Padding(
                          padding: const EdgeInsets.all(AppSpacing.s16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                l10n.settingsSearchPositionTitle,
                                style: theme.textTheme.titleSmall,
                              ),
                              const SizedBox(height: AppSpacing.s12),
                              SizedBox(
                                width: double.infinity,
                                child: SegmentedButton<SearchBarPosition>(
                                  key: const Key(
                                    'settings_search_position_selector',
                                  ),
                                  segments: [
                                    ButtonSegment(
                                      value: SearchBarPosition.top,
                                      label: Text(
                                        l10n.settingsSearchPositionTop,
                                        maxLines: 1,
                                      ),
                                      icon: const Icon(
                                        Icons.vertical_align_top,
                                      ),
                                    ),
                                    ButtonSegment(
                                      value: SearchBarPosition.bottom,
                                      label: Text(
                                        l10n.settingsSearchPositionBottom,
                                        maxLines: 1,
                                      ),
                                      icon: const Icon(
                                        Icons.vertical_align_bottom,
                                      ),
                                    ),
                                  ],
                                  selected: {prefs.searchBarPosition},
                                  onSelectionChanged: (selection) {
                                    unawaited(HapticFeedback.selectionClick());
                                    unawaited(
                                      ref
                                          .read(appPreferencesProvider.notifier)
                                          .setSearchBarPosition(
                                            selection.first,
                                          ),
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                        const _SettingsDivider(),
                        Padding(
                          padding: const EdgeInsets.all(AppSpacing.s16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                l10n.settingsDigitStyleTitle,
                                style: theme.textTheme.titleSmall,
                              ),
                              const SizedBox(height: AppSpacing.s12),
                              SizedBox(
                                width: double.infinity,
                                child: SegmentedButton<OtpDigitStyle>(
                                  showSelectedIcon: false,
                                  segments: [
                                    ButtonSegment(
                                      value: OtpDigitStyle.grouped,
                                      label: KeyedSubtree(
                                        key: const Key(
                                          'settings_digit_style_grouped',
                                        ),
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(
                                            l10n.settingsDigitStyleGrouped,
                                            maxLines: 1,
                                          ),
                                        ),
                                      ),
                                    ),
                                    ButtonSegment(
                                      value: OtpDigitStyle.continuous,
                                      label: KeyedSubtree(
                                        key: const Key(
                                          'settings_digit_style_continuous',
                                        ),
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(
                                            l10n.settingsDigitStyleContinuous,
                                            maxLines: 1,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                  selected: {prefs.digitStyle},
                                  onSelectionChanged: (selection) {
                                    unawaited(HapticFeedback.selectionClick());
                                    unawaited(
                                      ref
                                          .read(appPreferencesProvider.notifier)
                                          .setDigitStyle(selection.first),
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                        const _SettingsDivider(),
                        ListTile(
                          leading: const Icon(Icons.sort_by_alpha_outlined),
                          title: Text(l10n.settingsSortOrderTitle),
                          subtitle: Text(l10n.settingsSortOrderSubtitle),
                          trailing: DropdownButton<AccountSortOrder>(
                            key: const Key('settings_sort_order_dropdown'),
                            value: prefs.sortOrder,
                            underline: const SizedBox.shrink(),
                            items: [
                              DropdownMenuItem(
                                value: AccountSortOrder.issuerAsc,
                                child: Text(l10n.settingsSortIssuerAsc),
                              ),
                              DropdownMenuItem(
                                value: AccountSortOrder.issuerDesc,
                                child: Text(l10n.settingsSortIssuerDesc),
                              ),
                              DropdownMenuItem(
                                value: AccountSortOrder.accountAsc,
                                child: Text(l10n.settingsSortAccountAsc),
                              ),
                            ],
                            onChanged: (order) {
                              if (order != null) {
                                unawaited(
                                  ref
                                      .read(appPreferencesProvider.notifier)
                                      .setSortOrder(order),
                                );
                              }
                            },
                          ),
                        ),
                        const _SettingsDivider(),
                        Padding(
                          padding: const EdgeInsets.all(AppSpacing.s16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                l10n.settingsDensityTitle,
                                style: theme.textTheme.titleSmall,
                              ),
                              const SizedBox(height: AppSpacing.s12),
                              SizedBox(
                                width: double.infinity,
                                child: SegmentedButton<CardDensity>(
                                  showSelectedIcon: false,
                                  segments: [
                                    ButtonSegment(
                                      value: CardDensity.comfortable,
                                      label: KeyedSubtree(
                                        key: const Key(
                                          'settings_density_comfortable',
                                        ),
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(
                                            l10n.settingsDensityComfortable,
                                            maxLines: 1,
                                          ),
                                        ),
                                      ),
                                    ),
                                    ButtonSegment(
                                      value: CardDensity.compact,
                                      label: KeyedSubtree(
                                        key: const Key(
                                          'settings_density_compact',
                                        ),
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(
                                            l10n.settingsDensityCompact,
                                            maxLines: 1,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                  selected: {prefs.cardDensity},
                                  onSelectionChanged: (selection) {
                                    unawaited(HapticFeedback.selectionClick());
                                    unawaited(
                                      ref
                                          .read(appPreferencesProvider.notifier)
                                          .setCardDensity(selection.first),
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                        const _SettingsDivider(),
                        SwitchListTile(
                          key: const Key('settings_animate_code_switch'),
                          secondary: const Icon(Icons.animation_outlined),
                          title: Text(l10n.settingsAnimateCodeTitle),
                          subtitle: Text(l10n.settingsAnimateCodeSubtitle),
                          value: prefs.animateCodeChange,
                          onChanged: (enabled) => unawaited(
                            ref
                                .read(appPreferencesProvider.notifier)
                                .setAnimateCodeChange(enabled: enabled),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.s24),
                  _SectionHeader(title: l10n.settingsSectionManageData),
                  _SettingsGroupCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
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
                        const _SettingsDivider(),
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
                  _SectionHeader(title: l10n.settingsSectionSupport),
                  _SettingsGroupCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ListTile(
                          key: const Key('settings_how_to_use_tile'),
                          leading: const Icon(Icons.help_outline),
                          title: Text(l10n.settingsHowToUseTitle),
                          subtitle: Text(l10n.settingsHowToUseSubtitle),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () =>
                              unawaited(context.push('/settings/how-to-use')),
                        ),
                        const _SettingsDivider(),
                        ListTile(
                          key: const Key('settings_feedback_tile'),
                          leading: const Icon(Icons.bug_report_outlined),
                          title: Text(l10n.settingsFeedbackTitle),
                          subtitle: Text(l10n.settingsFeedbackSubtitle),
                          trailing: const Icon(Icons.open_in_new),
                          onTap: () => _openExternalLink(
                            context: context,
                            ref: ref,
                            url: sahayakIssuesUrl,
                          ),
                        ),
                        const _SettingsDivider(),
                        ListTile(
                          key: const Key('settings_copy_diagnostics_tile'),
                          leading: const Icon(Icons.info_outline),
                          title: Text(l10n.settingsCopyDiagnosticsTitle),
                          subtitle: Text(l10n.settingsCopyDiagnosticsSubtitle),
                          trailing: const Icon(Icons.content_copy_outlined),
                          onTap: () => _copyDiagnostics(
                            context: context,
                            ref: ref,
                            prefs: prefs,
                            biometricEnabled: bioEnabled,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.s24),
                  _SectionHeader(title: l10n.settingsSectionShare),
                  _SettingsGroupCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ListTile(
                          key: const Key('settings_invite_friend_tile'),
                          leading: const Icon(Icons.share_outlined),
                          title: Text(l10n.settingsInviteFriendTitle),
                          subtitle: Text(l10n.settingsInviteFriendSubtitle),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => _inviteFriend(context, ref),
                        ),
                        const _SettingsDivider(),
                        ListTile(
                          key: const Key('settings_rate_star_tile'),
                          leading: const Icon(Icons.star_outline),
                          title: Text(l10n.settingsRateStarTitle),
                          subtitle: Text(l10n.settingsRateStarSubtitle),
                          trailing: const Icon(Icons.open_in_new),
                          onTap: () => _openExternalLink(
                            context: context,
                            ref: ref,
                            url: sahayakRepositoryUrl,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.s24),
                  _SectionHeader(title: l10n.settingsSectionAbout),
                  _SettingsGroupCard(
                    child: ListTile(
                      key: const Key('settings_privacy_audit_tile'),
                      leading: const Icon(Icons.verified_user_outlined),
                      title: Text(l10n.settingsAboutTitle(kSahayakAppVersion)),
                      subtitle: Text(l10n.settingsAboutSubtitle),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _showAuditSheet(context),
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

  Future<void> _openExternalLink({
    required BuildContext context,
    required WidgetRef ref,
    required String url,
  }) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final opened = await ref
        .read(androidSecurityChannelProvider)
        .openExternalUrl(url: url);
    if (!context.mounted || opened) return;
    messenger.showSnackBar(
      SnackBar(content: Text(l10n.settingsBrowserUnavailableSnackbar)),
    );
  }

  Future<void> _inviteFriend(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final shared = await ref
        .read(androidSecurityChannelProvider)
        .shareText(
          text: l10n.settingsInviteFriendMessage,
          subject: l10n.settingsInviteFriendSubject,
        );
    if (!context.mounted || shared) return;
    messenger.showSnackBar(
      SnackBar(content: Text(l10n.settingsShareUnavailableSnackbar)),
    );
  }

  Future<void> _copyDiagnostics({
    required BuildContext context,
    required WidgetRef ref,
    required AppPreferences prefs,
    required bool biometricEnabled,
  }) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final security = ref.read(androidSecurityChannelProvider);
    final diagnostics = await security.getDeviceDiagnostics();
    final report = formatDiagnosticInfo(
      diagnostics: diagnostics,
      prefs: prefs,
      biometricEnabled: biometricEnabled,
    );
    await security.copyPlainText(text: report);
    if (!context.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(l10n.settingsDiagnosticsCopiedSnackbar)),
      );
  }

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

    final password = await showDialog<String>(
      context: context,
      builder: (dialogContext) => const _ExportConfirmPasswordDialog(),
    );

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

    final result = await showDialog<(String, String)>(
      context: context,
      builder: (dialogContext) => const _ChangeMasterPasswordDialog(),
    );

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

  Future<void> _showAuditSheet(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => const _PrivacyAuditSheet(),
    );
  }
}

class _ExportConfirmPasswordDialog extends ConsumerStatefulWidget {
  const _ExportConfirmPasswordDialog();

  @override
  ConsumerState<_ExportConfirmPasswordDialog> createState() =>
      _ExportConfirmPasswordDialogState();
}

class _ExportConfirmPasswordDialogState
    extends ConsumerState<_ExportConfirmPasswordDialog> {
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
      title: Text(l10n.settingsExportConfirmTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(l10n.settingsExportConfirmBody),
          const SizedBox(height: AppSpacing.s16),
          TextField(
            controller: _controller,
            obscureText: _obscurePassword,
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            enableIMEPersonalizedLearning: false,
            textInputAction: TextInputAction.done,
            onChanged: (_) => ref
                .read(userActivitySignalProvider.notifier)
                .recordUserActivity(),
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: l10n.lockPasswordLabel,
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
        ],
      ),
      actions: [
        TextButton(onPressed: _cancel, child: Text(l10n.actionCancel)),
        FilledButton(onPressed: _submit, child: Text(l10n.actionConfirm)),
      ],
    );
  }
}

class _ChangeMasterPasswordDialog extends ConsumerStatefulWidget {
  const _ChangeMasterPasswordDialog();

  @override
  ConsumerState<_ChangeMasterPasswordDialog> createState() =>
      _ChangeMasterPasswordDialogState();
}

class _ChangeMasterPasswordDialogState
    extends ConsumerState<_ChangeMasterPasswordDialog> {
  final _formKey = GlobalKey<FormState>();
  final _currentCtrl = TextEditingController();
  final _newCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();

  @override
  void dispose() {
    _clearAll();
    _currentCtrl.dispose();
    _newCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  void _clearAll() {
    _currentCtrl.clear();
    _newCtrl.clear();
    _confirmCtrl.clear();
  }

  void _cancel() {
    _clearAll();
    Navigator.of(context).pop();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final pair = (_currentCtrl.text, _newCtrl.text);
    _clearAll();
    Navigator.of(context).pop(pair);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.settingsChangePasswordTitle),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                key: const Key('change_pw_current_field'),
                controller: _currentCtrl,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                enableIMEPersonalizedLearning: false,
                textInputAction: TextInputAction.next,
                onChanged: (_) => ref
                    .read(userActivitySignalProvider.notifier)
                    .recordUserActivity(),
                decoration: InputDecoration(
                  labelText: l10n.settingsCurrentPasswordLabel,
                ),
                validator: (v) => (v == null || v.isEmpty)
                    ? l10n.editorRequiredFieldError
                    : null,
              ),
              const SizedBox(height: AppSpacing.s12),
              TextFormField(
                key: const Key('change_pw_new_field'),
                controller: _newCtrl,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                enableIMEPersonalizedLearning: false,
                textInputAction: TextInputAction.next,
                onChanged: (_) => ref
                    .read(userActivitySignalProvider.notifier)
                    .recordUserActivity(),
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
                key: const Key('change_pw_confirm_field'),
                controller: _confirmCtrl,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                enableIMEPersonalizedLearning: false,
                textInputAction: TextInputAction.done,
                onChanged: (_) => ref
                    .read(userActivitySignalProvider.notifier)
                    .recordUserActivity(),
                onFieldSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  labelText: l10n.settingsConfirmNewPasswordLabel,
                ),
                validator: (v) =>
                    v != _newCtrl.text ? l10n.setupPasswordMismatch : null,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _cancel, child: Text(l10n.actionCancel)),
        FilledButton(onPressed: _submit, child: Text(l10n.actionSave)),
      ],
    );
  }
}

class _SettingsGroupCard extends StatelessWidget {
  const _SettingsGroupCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isAmoled = colorScheme.surface == Colors.black;

    return Card(
      color: colorScheme.surfaceContainerLow,
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
        side: isAmoled
            ? BorderSide(
                color: colorScheme.outlineVariant.withValues(alpha: 0.35),
              )
            : BorderSide.none,
      ),
      child: child,
    );
  }
}

class _SettingsDivider extends StatelessWidget {
  const _SettingsDivider();

  @override
  Widget build(BuildContext context) => Divider(
    height: 1,
    thickness: 1,
    color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.25),
  );
}

class _ThemeOptionButton extends StatelessWidget {
  const _ThemeOptionButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isAmoled = colorScheme.surface == Colors.black;

    final backgroundColor = selected
        ? colorScheme.secondaryContainer
        : colorScheme.surfaceContainer;
    final foregroundColor = selected
        ? colorScheme.onSecondaryContainer
        : colorScheme.onSurfaceVariant;
    final BorderSide borderSide;
    if (selected) {
      borderSide = BorderSide(
        color: colorScheme.primary.withValues(alpha: 0.45),
      );
    } else if (isAmoled) {
      borderSide = BorderSide(
        color: colorScheme.outlineVariant.withValues(alpha: 0.35),
      );
    } else {
      borderSide = BorderSide.none;
    }

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: backgroundColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusInput),
          side: borderSide,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppSpacing.minTouchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.s12,
                vertical: AppSpacing.s8,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 18, color: foregroundColor),
                  const SizedBox(width: AppSpacing.s8),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        label,
                        maxLines: 1,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: foregroundColor,
                        ),
                      ),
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

class _PrivacyAuditSheet extends StatelessWidget {
  const _PrivacyAuditSheet();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final items = <({IconData icon, String title, String body})>[
      (
        icon: Icons.password_outlined,
        title: l10n.settingsAuditKdfTitle,
        body: l10n.settingsAuditKdfBody,
      ),
      (
        icon: Icons.enhanced_encryption_outlined,
        title: l10n.settingsAuditAeadTitle,
        body: l10n.settingsAuditAeadBody,
      ),
      (
        icon: Icons.fingerprint,
        title: l10n.settingsAuditKeystoreTitle,
        body: l10n.settingsAuditKeystoreBody,
      ),
      (
        icon: Icons.wifi_off_outlined,
        title: l10n.settingsAuditOfflineTitle,
        body: l10n.settingsAuditOfflineBody,
      ),
      (
        icon: Icons.verified_user_outlined,
        title: l10n.settingsAuditLicenseTitle,
        body: l10n.settingsAuditLicenseBody,
      ),
    ];

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.s24,
          0,
          AppSpacing.s24,
          AppSpacing.s24,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  l10n.settingsAuditSheetTitle,
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: AppSpacing.s4),
                Text(
                  l10n.settingsAuditSheetSubtitle,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpacing.s16),
                for (final item in items) ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Icon(item.icon, color: colorScheme.primary),
                      ),
                      const SizedBox(width: AppSpacing.s12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(item.title, style: theme.textTheme.titleSmall),
                            const SizedBox(height: AppSpacing.s4),
                            Text(
                              item.body,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.s16),
                ],
                FilledButton.tonal(
                  key: const Key('settings_audit_close_button'),
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l10n.actionClose),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
