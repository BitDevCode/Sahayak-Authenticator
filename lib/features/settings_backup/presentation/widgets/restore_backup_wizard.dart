import 'dart:typed_data';

// ignore: deprecated_member_use // Defer Flutter 3.50 material_ui migration to post-1.0.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sahayak/app/theme/app_spacing.dart';
import 'package:sahayak/core/errors/app_failure.dart';
import 'package:sahayak/core/ffi/vault_models.dart';
import 'package:sahayak/core/lifecycle/user_activity_provider.dart';
import 'package:sahayak/features/settings_backup/presentation/settings_backup_controller.dart';
import 'package:sahayak/l10n/generated/app_localizations.dart';

/// Multi-step Merge / Replace backup import wizard launched from Settings.
abstract final class RestoreBackupWizard {
  static Future<void> run({
    required BuildContext context,
    required WidgetRef ref,
    required bool isVaultUnlocked,
  }) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final controller = ref.read(settingsBackupControllerProvider.notifier);

    Uint8List? backupBytes;
    try {
      backupBytes = await controller.pickBackupBytesViaSaf();
    } on AppFailure catch (failure) {
      if (!context.mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(failure.localizedMessage(l10n))),
      );
      return;
    } catch (_) {
      if (!context.mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(const UnexpectedVaultFailure().localizedMessage(l10n)),
        ),
      );
      return;
    }
    if (!context.mounted || backupBytes == null) return;

    final backupPassword = await _promptPasswordDialog(
      context: context,
      title: l10n.settingsImportPasswordTitle,
      label: l10n.settingsImportPasswordLabel,
    );
    if (!context.mounted || backupPassword == null || backupPassword.isEmpty) {
      return;
    }

    final (preview, inspectFailure) = await controller.inspectBackup(
      backupBytes: backupBytes,
      backupPassword: backupPassword,
    );
    if (!context.mounted) return;
    if (inspectFailure != null || preview == null) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            (inspectFailure ?? const UnexpectedVaultFailure()).localizedMessage(
              l10n,
            ),
          ),
        ),
      );
      return;
    }

    final selection = await showDialog<_RestoreDecision>(
      context: context,
      builder: (dialogContext) => _RestoreStrategyDialog(
        preview: preview,
        isVaultUnlocked: isVaultUnlocked,
      ),
    );
    if (!context.mounted || selection == null) return;

    final (status, restoreFailure) = await controller.executeRestore(
      backupBytes: backupBytes,
      backupPassword: backupPassword,
      mode: selection.mode,
      confirmReplace: selection.confirmReplace,
      conflictResolutions: selection.conflictResolutions,
    );
    if (!context.mounted) return;
    if (restoreFailure != null || status == null) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            (restoreFailure ?? const UnexpectedVaultFailure()).localizedMessage(
              l10n,
            ),
          ),
        ),
      );
      return;
    }

    messenger.showSnackBar(
      SnackBar(
        content: Text(l10n.settingsRestoreSuccessSnackbar(status.accountCount)),
      ),
    );
  }

  static Future<String?> _promptPasswordDialog({
    required BuildContext context,
    required String title,
    required String label,
  }) => showDialog<String>(
    context: context,
    builder: (dialogContext) =>
        _RestorePasswordDialog(title: title, label: label),
  );
}

class _RestorePasswordDialog extends ConsumerStatefulWidget {
  const _RestorePasswordDialog({required this.title, required this.label});

  final String title;
  final String label;

  @override
  ConsumerState<_RestorePasswordDialog> createState() =>
      _RestorePasswordDialogState();
}

class _RestorePasswordDialogState
    extends ConsumerState<_RestorePasswordDialog> {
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
      title: Text(widget.title),
      content: TextField(
        key: const Key('restore_backup_password_field'),
        controller: _controller,
        obscureText: _obscurePassword,
        autofocus: true,
        autocorrect: false,
        enableSuggestions: false,
        enableIMEPersonalizedLearning: false,
        textInputAction: TextInputAction.done,
        onChanged: (_) =>
            ref.read(userActivitySignalProvider.notifier).recordUserActivity(),
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(
          labelText: widget.label,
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

final class _RestoreDecision {
  const _RestoreDecision({
    required this.mode,
    required this.confirmReplace,
    required this.conflictResolutions,
  });

  final VaultRestoreMode mode;
  final bool confirmReplace;
  final List<ConflictResolutionEntry> conflictResolutions;
}

class _RestoreStrategyDialog extends StatefulWidget {
  const _RestoreStrategyDialog({
    required this.preview,
    required this.isVaultUnlocked,
  });

  final RestorePreview preview;
  final bool isVaultUnlocked;

  @override
  State<_RestoreStrategyDialog> createState() => _RestoreStrategyDialogState();
}

class _RestoreStrategyDialogState extends State<_RestoreStrategyDialog> {
  VaultRestoreMode _mode = VaultRestoreMode.merge;
  bool _confirmReplace = false;
  late final Map<String, VaultConflictChoice> _choices = {
    for (final c in widget.preview.conflicts)
      c.accountId: VaultConflictChoice.keepLocal,
  };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final canConfirm =
        widget.isVaultUnlocked &&
        (_mode == VaultRestoreMode.merge || _confirmReplace);

    return AlertDialog(
      title: Text(l10n.settingsRestoreModeTitle),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.settingsRestoreSummary(
                  widget.preview.incomingTotal,
                  widget.preview.newAccounts,
                  widget.preview.conflicts.length,
                ),
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: AppSpacing.s16),
              RadioGroup<VaultRestoreMode>(
                groupValue: _mode,
                onChanged: (value) {
                  if (value != null) setState(() => _mode = value);
                },
                child: Column(
                  children: [
                    RadioListTile<VaultRestoreMode>(
                      value: VaultRestoreMode.merge,
                      title: Text(l10n.settingsRestoreModeMerge),
                      subtitle: Text(l10n.settingsRestoreModeMergeDesc),
                    ),
                    RadioListTile<VaultRestoreMode>(
                      value: VaultRestoreMode.replace,
                      title: Text(l10n.settingsRestoreModeReplace),
                      subtitle: Text(l10n.settingsRestoreModeReplaceDesc),
                    ),
                  ],
                ),
              ),
              if (_mode == VaultRestoreMode.replace) ...[
                const SizedBox(height: AppSpacing.s12),
                Card(
                  color: colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.s12),
                    child: Text(
                      l10n.settingsRestoreReplaceWarning,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onErrorContainer,
                      ),
                    ),
                  ),
                ),
                CheckboxListTile(
                  value: _confirmReplace,
                  onChanged: (value) =>
                      setState(() => _confirmReplace = value ?? false),
                  title: Text(l10n.settingsRestoreReplaceConfirmCheck),
                  controlAffinity: ListTileControlAffinity.leading,
                ),
              ],
              if (_mode == VaultRestoreMode.merge &&
                  widget.preview.conflicts.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.s16),
                Text(
                  l10n.settingsConflictTitle,
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: AppSpacing.s8),
                for (final conflict in widget.preview.conflicts)
                  Card(
                    margin: const EdgeInsets.only(bottom: AppSpacing.s8),
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.s12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${conflict.localIssuer} · ${conflict.localAccountName}',
                            style: theme.textTheme.titleSmall,
                          ),
                          const SizedBox(height: AppSpacing.s8),
                          SegmentedButton<VaultConflictChoice>(
                            segments: [
                              ButtonSegment(
                                value: VaultConflictChoice.keepLocal,
                                label: Text(l10n.settingsConflictKeepLocal),
                              ),
                              ButtonSegment(
                                value: VaultConflictChoice.useIncoming,
                                label: Text(l10n.settingsConflictUseIncoming),
                              ),
                              ButtonSegment(
                                value: VaultConflictChoice.keepBothAsNewCopy,
                                label: Text(l10n.settingsConflictKeepBoth),
                              ),
                            ],
                            selected: {
                              _choices[conflict.accountId] ??
                                  VaultConflictChoice.keepLocal,
                            },
                            onSelectionChanged: (sel) {
                              setState(
                                () => _choices[conflict.accountId] = sel.first,
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.actionCancel),
        ),
        FilledButton(
          onPressed: canConfirm
              ? () {
                  final resolutions = _choices.entries
                      .map(
                        (e) => ConflictResolutionEntry(
                          accountId: e.key,
                          choice: e.value,
                        ),
                      )
                      .toList(growable: false);
                  Navigator.of(context).pop(
                    _RestoreDecision(
                      mode: _mode,
                      confirmReplace: _confirmReplace,
                      conflictResolutions: resolutions,
                    ),
                  );
                }
              : null,
          child: Text(l10n.actionConfirm),
        ),
      ],
    );
  }
}
