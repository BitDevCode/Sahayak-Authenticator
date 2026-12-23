// ignore: deprecated_member_use // Defer Flutter 3.50 material_ui migration to post-1.0.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sahayak/app/theme/app_spacing.dart';
import 'package:sahayak/core/ffi/vault_models.dart';
import 'package:sahayak/core/lifecycle/user_activity_provider.dart';
import 'package:sahayak/features/account_editor/presentation/account_editor_controller.dart';
import 'package:sahayak/l10n/generated/app_localizations.dart';

/// Screen 4 — Modal bottom sheet for manual Base32 account entry or editing
/// non-secret account metadata.
class AccountEditorSheet extends ConsumerStatefulWidget {
  const AccountEditorSheet({this.editingAccount, super.key});

  final AccountSummary? editingAccount;

  static Future<bool?> show(
    BuildContext context, {
    AccountSummary? editingAccount,
  }) => showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => AccountEditorSheet(editingAccount: editingAccount),
  );

  @override
  ConsumerState<AccountEditorSheet> createState() => _AccountEditorSheetState();
}

class _AccountEditorSheetState extends ConsumerState<AccountEditorSheet> {
  final _formKey = GlobalKey<FormState>();
  final _issuerController = TextEditingController();
  final _accountNameController = TextEditingController();
  final _secretController = TextEditingController();
  final _tagsController = TextEditingController();
  final _periodController = TextEditingController(text: '30');
  final _counterController = TextEditingController(text: '0');
  final _secretFocusNode = FocusNode();

  VaultOtpType _otpType = VaultOtpType.totp;
  VaultHashAlgorithm _algorithm = VaultHashAlgorithm.sha1;
  int _digits = 6;
  bool _showAdvanced = false;
  bool _pinned = false;
  bool _secretClearedAfterFailure = false;

  bool get _isEditing => widget.editingAccount != null;

  @override
  void initState() {
    super.initState();
    final editing = widget.editingAccount;
    if (editing != null) {
      _issuerController.text = editing.issuer;
      _accountNameController.text = editing.accountName;
      _tagsController.text = editing.tags.join(', ');
      _pinned = editing.pinned;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(accountEditorControllerProvider.notifier).reset();
      }
    });
  }

  @override
  void dispose() {
    _secretController.clear();
    _issuerController.dispose();
    _accountNameController.dispose();
    _secretController.dispose();
    _tagsController.dispose();
    _secretFocusNode.dispose();
    _periodController.dispose();
    _counterController.dispose();
    super.dispose();
  }

  void _recordUserActivity() {
    ref.read(userActivitySignalProvider.notifier).recordUserActivity();
  }

  Future<void> _pasteSecretFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final raw = data?.text;
    if (raw == null) return;
    final normalized = _normalizeBase32Input(raw);
    if (normalized.isEmpty) return;
    _secretController.value = TextEditingValue(
      text: normalized,
      selection: TextSelection.collapsed(offset: normalized.length),
    );
    if (_secretClearedAfterFailure) {
      setState(() => _secretClearedAfterFailure = false);
    }
    ref
        .read(accountEditorControllerProvider.notifier)
        .validateBase32Live(normalized);
  }

  List<String> _parseTags(String raw) => raw
      .split(',')
      .map((t) => t.trim())
      .where((t) => t.isNotEmpty)
      .toSet()
      .toList(growable: false);

  Future<void> _submitManualOrEdit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final tags = _parseTags(_tagsController.text);
    final controller = ref.read(accountEditorControllerProvider.notifier);

    if (_isEditing) {
      final editing = widget.editingAccount!;
      final updated = await controller.updateMetadata(
        AccountMetadataUpdate(
          id: editing.id,
          issuer: _issuerController.text.trim(),
          accountName: _accountNameController.text.trim(),
          tags: tags,
          pinned: _pinned,
        ),
      );
      if (!mounted) return;
      if (updated != null) {
        Navigator.of(context).pop(true);
      }
      return;
    }

    final secret = _secretController.text;
    final period = int.tryParse(_periodController.text.trim()) ?? 30;
    final counter = int.tryParse(_counterController.text.trim()) ?? 0;

    final request = ManualAccountRequest(
      issuer: _issuerController.text.trim(),
      accountName: _accountNameController.text.trim(),
      secretBase32: secret,
      otpType: _otpType,
      algorithm: _algorithm,
      digits: _digits,
      period: period,
      counter: counter,
      tags: tags,
    );

    _secretController.clear();
    final added = await controller.saveManual(request);
    if (!mounted) return;
    if (added != null) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() => _secretClearedAfterFailure = true);
    _secretFocusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final editorState = ref.watch(accountEditorControllerProvider);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.s24,
        AppSpacing.s8,
        AppSpacing.s24,
        bottomInset + AppSpacing.s24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _isEditing ? l10n.editorTitleEdit : l10n.editorTitleAdd,
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: AppSpacing.s16),
            if (editorState.failure != null) ...[
              Card(
                color: colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.s12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        editorState.failure!.localizedMessage(l10n),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onErrorContainer,
                        ),
                      ),
                      if (_secretClearedAfterFailure && !_isEditing) ...[
                        const SizedBox(height: AppSpacing.s4),
                        Text(
                          l10n.editorSecretClearedOnFailureNote,
                          key: const Key('editor_secret_cleared_notice'),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onErrorContainer,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.s16),
            ],
            _buildManualOrEditForm(
              context: context,
              l10n: l10n,
              editorState: editorState,
            ),
          ],
        ),
      ),
    );
  }

  InputDecoration _filledDecoration(
    ColorScheme colorScheme, {
    required String labelText,
    required IconData prefixIcon,
    String? hintText,
    String? helperText,
    TextStyle? helperStyle,
    Widget? suffixIcon,
  }) {
    final restBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide.none,
    );
    final focusedBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: colorScheme.primary, width: 1.5),
    );
    final errorBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: colorScheme.error, width: 1.5),
    );

    return InputDecoration(
      labelText: labelText,
      hintText: hintText,
      helperText: helperText,
      helperStyle: helperStyle,
      filled: true,
      fillColor: colorScheme.surfaceContainerHigh,
      border: restBorder,
      enabledBorder: restBorder,
      focusedBorder: focusedBorder,
      errorBorder: errorBorder,
      focusedErrorBorder: errorBorder,
      prefixIcon: Icon(prefixIcon),
      suffixIcon: suffixIcon,
    );
  }

  Widget _buildManualOrEditForm({
    required BuildContext context,
    required AppLocalizations l10n,
    required AccountEditorState editorState,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final secretValid = editorState.isSecretValid;

    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            key: const Key('editor_issuer_field'),
            controller: _issuerController,
            enabled: !editorState.isSubmitting,
            textInputAction: TextInputAction.next,
            onChanged: (_) => _recordUserActivity(),
            decoration: _filledDecoration(
              colorScheme,
              labelText: l10n.editorIssuerLabel,
              hintText: l10n.editorIssuerHint,
              prefixIcon: Icons.business_outlined,
            ),
            validator: (value) => (value == null || value.trim().isEmpty)
                ? l10n.editorRequiredFieldError
                : null,
          ),
          const SizedBox(height: AppSpacing.s12),
          TextFormField(
            key: const Key('editor_account_name_field'),
            controller: _accountNameController,
            enabled: !editorState.isSubmitting,
            textInputAction: TextInputAction.next,
            onChanged: (_) => _recordUserActivity(),
            decoration: _filledDecoration(
              colorScheme,
              labelText: l10n.editorAccountNameLabel,
              hintText: l10n.editorAccountNameHint,
              prefixIcon: Icons.alternate_email,
            ),
            validator: (value) => (value == null || value.trim().isEmpty)
                ? l10n.editorRequiredFieldError
                : null,
          ),
          if (!_isEditing) ...[
            const SizedBox(height: AppSpacing.s12),
            TextFormField(
              key: const Key('editor_secret_field'),
              controller: _secretController,
              focusNode: _secretFocusNode,
              enabled: !editorState.isSubmitting,
              autocorrect: false,
              enableSuggestions: false,
              enableIMEPersonalizedLearning: false,
              textCapitalization: TextCapitalization.characters,
              style: (theme.textTheme.bodyLarge ?? const TextStyle()).copyWith(
                fontFamily: 'monospace',
                fontFamilyFallback: const [
                  'Roboto Mono',
                  'JetBrains Mono',
                  'monospace',
                ],
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
              inputFormatters: [_Base32InputFormatter()],
              onChanged: (value) {
                _recordUserActivity();
                if (_secretClearedAfterFailure && value.isNotEmpty) {
                  setState(() => _secretClearedAfterFailure = false);
                }
                ref
                    .read(accountEditorControllerProvider.notifier)
                    .validateBase32Live(value);
              },
              decoration: _filledDecoration(
                colorScheme,
                labelText: l10n.editorSecretLabel,
                hintText: l10n.editorSecretHint,
                prefixIcon: Icons.key_outlined,
                helperText: secretValid == null
                    ? null
                    : (secretValid
                          ? l10n.editorSecretValidHelper
                          : l10n.editorSecretInvalidHelper),
                helperStyle: secretValid == null
                    ? null
                    : TextStyle(
                        color: secretValid
                            ? colorScheme.primary
                            : colorScheme.error,
                      ),
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (secretValid != null)
                      Icon(
                        secretValid ? Icons.check_circle : Icons.error_outline,
                        color: secretValid
                            ? colorScheme.primary
                            : colorScheme.error,
                      ),
                    IconButton(
                      key: const Key('editor_paste_secret_button'),
                      tooltip: l10n.editorPasteSecretTooltip,
                      onPressed: editorState.isSubmitting
                          ? null
                          : _pasteSecretFromClipboard,
                      icon: const Icon(Icons.content_paste_outlined),
                    ),
                  ],
                ),
              ),
              validator: (value) {
                final text = value?.trim() ?? '';
                if (text.isEmpty) return l10n.editorRequiredFieldError;
                final valid = ref
                    .read(accountEditorControllerProvider.notifier)
                    .validateBase32Live(text);
                if (!valid) return l10n.editorSecretInvalidHelper;
                return null;
              },
            ),
          ],
          const SizedBox(height: AppSpacing.s12),
          TextFormField(
            key: const Key('editor_tags_field'),
            controller: _tagsController,
            enabled: !editorState.isSubmitting,
            onChanged: (_) => _recordUserActivity(),
            decoration: _filledDecoration(
              colorScheme,
              labelText: l10n.editorTagsLabel,
              hintText: l10n.editorTagsHint,
              prefixIcon: Icons.label_outline,
            ),
          ),
          if (!_isEditing) ...[
            const SizedBox(height: AppSpacing.s8),
            TextButton.icon(
              key: const Key('editor_advanced_toggle'),
              onPressed: () => setState(() => _showAdvanced = !_showAdvanced),
              icon: Icon(_showAdvanced ? Icons.expand_less : Icons.expand_more),
              label: Text(l10n.editorAdvancedToggle),
            ),
            if (_showAdvanced) ...[
              const SizedBox(height: AppSpacing.s8),
              DropdownButtonFormField<VaultOtpType>(
                initialValue: _otpType,
                decoration: InputDecoration(labelText: l10n.editorOtpTypeLabel),
                items: [
                  DropdownMenuItem(
                    value: VaultOtpType.totp,
                    child: Text(l10n.editorOtpTypeTotp),
                  ),
                  DropdownMenuItem(
                    value: VaultOtpType.hotp,
                    child: Text(l10n.editorOtpTypeHotp),
                  ),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _otpType = value);
                },
              ),
              const SizedBox(height: AppSpacing.s12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<VaultHashAlgorithm>(
                      initialValue: _algorithm,
                      decoration: InputDecoration(
                        labelText: l10n.editorAlgorithmLabel,
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: VaultHashAlgorithm.sha1,
                          child: Text('SHA-1'),
                        ),
                        DropdownMenuItem(
                          value: VaultHashAlgorithm.sha256,
                          child: Text('SHA-256'),
                        ),
                        DropdownMenuItem(
                          value: VaultHashAlgorithm.sha512,
                          child: Text('SHA-512'),
                        ),
                      ],
                      onChanged: (value) {
                        if (value != null) setState(() => _algorithm = value);
                      },
                    ),
                  ),
                  const SizedBox(width: AppSpacing.s12),
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      initialValue: _digits,
                      decoration: InputDecoration(
                        labelText: l10n.editorDigitsLabel,
                      ),
                      items: const [
                        DropdownMenuItem(value: 6, child: Text('6')),
                        DropdownMenuItem(value: 7, child: Text('7')),
                        DropdownMenuItem(value: 8, child: Text('8')),
                      ],
                      onChanged: (value) {
                        if (value != null) setState(() => _digits = value);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.s12),
              if (_otpType == VaultOtpType.totp)
                TextFormField(
                  controller: _periodController,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => _recordUserActivity(),
                  decoration: InputDecoration(
                    labelText: l10n.editorPeriodLabel,
                  ),
                  validator: (value) {
                    final parsed = int.tryParse(value?.trim() ?? '');
                    if (parsed == null || parsed <= 0) {
                      return l10n.editorInvalidNumberError;
                    }
                    return null;
                  },
                )
              else
                TextFormField(
                  controller: _counterController,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => _recordUserActivity(),
                  decoration: InputDecoration(
                    labelText: l10n.editorCounterLabel,
                  ),
                  validator: (value) {
                    final parsed = int.tryParse(value?.trim() ?? '');
                    if (parsed == null || parsed < 0) {
                      return l10n.editorInvalidNumberError;
                    }
                    return null;
                  },
                ),
            ],
          ],
          const SizedBox(height: AppSpacing.s24),
          FilledButton(
            key: const Key('editor_save_button'),
            onPressed: editorState.isSubmitting ? null : _submitManualOrEdit,
            child: Text(
              _isEditing
                  ? l10n.editorUpdateAccountButton
                  : l10n.editorSaveAccountButton,
            ),
          ),
        ],
      ),
    );
  }
}

String _normalizeBase32Input(String raw) =>
    raw.replaceAll(RegExp(r'[\s-]+'), '').toUpperCase();

final class _Base32InputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final normalized = _normalizeBase32Input(newValue.text);
    final selectionEnd = newValue.selection.extentOffset.clamp(
      0,
      newValue.text.length,
    );
    final prefixNormalized = _normalizeBase32Input(
      newValue.text.substring(0, selectionEnd),
    );
    return TextEditingValue(
      text: normalized,
      selection: TextSelection.collapsed(offset: prefixNormalized.length),
    );
  }
}
