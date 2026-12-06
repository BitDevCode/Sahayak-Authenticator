// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sahayak/app/theme/app_spacing.dart';
import 'package:sahayak/core/ffi/vault_models.dart';
import 'package:sahayak/features/account_editor/presentation/account_editor_controller.dart';
import 'package:sahayak/features/account_editor/presentation/widgets/qr_camera_scanner_view.dart';
import 'package:sahayak/l10n/generated/app_localizations.dart';

enum _AddMethodTab { manual, scanQr, importImage }

/// Screen 4 — Modal bottom sheet for adding (QR Scan / QR Image / Manual Base32)
/// or editing non-secret account metadata.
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

  _AddMethodTab _selectedTab = _AddMethodTab.manual;
  VaultOtpType _otpType = VaultOtpType.totp;
  VaultHashAlgorithm _algorithm = VaultHashAlgorithm.sha1;
  int _digits = 6;
  bool _showAdvanced = false;
  bool _pinned = false;
  String? _pendingUriToConfirm;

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
    _pendingUriToConfirm = null;
    _issuerController.dispose();
    _accountNameController.dispose();
    _secretController.dispose();
    _tagsController.dispose();
    _periodController.dispose();
    _counterController.dispose();
    super.dispose();
  }

  List<String> _parseTags(String raw) => raw
      .split(',')
      .map((t) => t.trim())
      .where((t) => t.isNotEmpty)
      .toSet()
      .toList(growable: false);

  Future<void> _handleUriDetected(String rawUri) async {
    final preview = await ref
        .read(accountEditorControllerProvider.notifier)
        .previewScannedUri(rawUri);
    if (!mounted) return;
    if (preview != null) {
      setState(() => _pendingUriToConfirm = rawUri);
    }
  }

  Future<void> _handlePickQrImage() async {
    final decodedUri = await ref
        .read(accountEditorControllerProvider.notifier)
        .pickAndDecodeQrImage();
    if (!mounted) return;
    if (decodedUri != null) {
      setState(() => _pendingUriToConfirm = decodedUri);
    }
  }

  Future<void> _confirmSaveScannedUri() async {
    final uri = _pendingUriToConfirm;
    if (uri == null) return;
    _pendingUriToConfirm = null;
    final saved = await ref
        .read(accountEditorControllerProvider.notifier)
        .saveFromUri(uri);
    if (!mounted) return;
    if (saved != null) {
      Navigator.of(context).pop(true);
    }
  }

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
    }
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
            if (!_isEditing) ...[
              SegmentedButton<_AddMethodTab>(
                key: const Key('editor_method_tabs'),
                segments: [
                  ButtonSegment(
                    value: _AddMethodTab.manual,
                    label: Text(l10n.editorTabManual),
                    icon: const Icon(Icons.keyboard_outlined),
                  ),
                  ButtonSegment(
                    value: _AddMethodTab.scanQr,
                    label: Text(l10n.editorTabScanQr),
                    icon: const Icon(Icons.qr_code_scanner_outlined),
                  ),
                  ButtonSegment(
                    value: _AddMethodTab.importImage,
                    label: Text(l10n.editorTabImportImage),
                    icon: const Icon(Icons.photo_library_outlined),
                  ),
                ],
                selected: {_selectedTab},
                onSelectionChanged: (selection) {
                  setState(() {
                    _selectedTab = selection.first;
                    _pendingUriToConfirm = null;
                  });
                  ref.read(accountEditorControllerProvider.notifier).reset();
                },
              ),
              const SizedBox(height: AppSpacing.s16),
            ],
            if (editorState.failure != null) ...[
              Card(
                color: colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.s12),
                  child: Text(
                    editorState.failure!.localizedMessage(l10n),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onErrorContainer,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.s16),
            ],
            if (!_isEditing &&
                editorState.scannedPreview != null &&
                _pendingUriToConfirm != null)
              _buildScannedPreviewCard(
                context: context,
                l10n: l10n,
                preview: editorState.scannedPreview!,
                isSubmitting: editorState.isSubmitting,
              )
            else if (!_isEditing && _selectedTab == _AddMethodTab.scanQr)
              QrCameraScannerView(onUriDetected: _handleUriDetected)
            else if (!_isEditing && _selectedTab == _AddMethodTab.importImage)
              _buildImportQrImageView(
                context: context,
                l10n: l10n,
                isSubmitting: editorState.isSubmitting,
              )
            else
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

  Widget _buildScannedPreviewCard({
    required BuildContext context,
    required AppLocalizations l10n,
    required ParsedOtpUriPreview preview,
    required bool isSubmitting,
  }) {
    final theme = Theme.of(context);
    final otpLabel = preview.otpType == VaultOtpType.totp ? 'TOTP' : 'HOTP';
    final algoLabel = switch (preview.algorithm) {
      VaultHashAlgorithm.sha1 => 'SHA-1',
      VaultHashAlgorithm.sha256 => 'SHA-256',
      VaultHashAlgorithm.sha512 => 'SHA-512',
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.editorScannedPreviewTitle,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: AppSpacing.s12),
            Text(preview.issuer, style: theme.textTheme.titleLarge),
            const SizedBox(height: AppSpacing.s4),
            Text(preview.accountName, style: theme.textTheme.bodyMedium),
            const SizedBox(height: AppSpacing.s8),
            Text(
              l10n.editorScannedPreviewSubtitle(
                otpLabel,
                algoLabel,
                preview.digits,
              ),
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.s16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: isSubmitting
                        ? null
                        : () {
                            setState(() => _pendingUriToConfirm = null);
                            ref
                                .read(accountEditorControllerProvider.notifier)
                                .reset();
                          },
                    child: Text(l10n.actionCancel),
                  ),
                ),
                const SizedBox(width: AppSpacing.s12),
                Expanded(
                  child: FilledButton(
                    key: const Key('editor_confirm_scanned_button'),
                    onPressed: isSubmitting ? null : _confirmSaveScannedUri,
                    child: Text(l10n.editorSaveAccountButton),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildImportQrImageView({
    required BuildContext context,
    required AppLocalizations l10n,
    required bool isSubmitting,
  }) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.s24),
            child: Column(
              children: [
                Icon(
                  Icons.photo_library_outlined,
                  size: AppSpacing.s48,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(height: AppSpacing.s12),
                Text(
                  l10n.editorImportImageHint,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpacing.s16),
                FilledButton.icon(
                  key: const Key('editor_pick_qr_image_button'),
                  onPressed: isSubmitting ? null : _handlePickQrImage,
                  icon: const Icon(Icons.image_search_outlined),
                  label: Text(l10n.editorImportImageButton),
                ),
              ],
            ),
          ),
        ),
      ],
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
            decoration: InputDecoration(
              labelText: l10n.editorIssuerLabel,
              hintText: l10n.editorIssuerHint,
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
            decoration: InputDecoration(
              labelText: l10n.editorAccountNameLabel,
              hintText: l10n.editorAccountNameHint,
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
              enabled: !editorState.isSubmitting,
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.characters,
              onChanged: (value) {
                ref
                    .read(accountEditorControllerProvider.notifier)
                    .validateBase32Live(value);
              },
              decoration: InputDecoration(
                labelText: l10n.editorSecretLabel,
                hintText: l10n.editorSecretHint,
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
                suffixIcon: secretValid == null
                    ? null
                    : Icon(
                        secretValid ? Icons.check_circle : Icons.error_outline,
                        color: secretValid
                            ? colorScheme.primary
                            : colorScheme.error,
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
            decoration: InputDecoration(
              labelText: l10n.editorTagsLabel,
              hintText: l10n.editorTagsHint,
            ),
          ),
          if (!_isEditing) ...[
            const SizedBox(height: AppSpacing.s8),
            TextButton.icon(
              key: const Key('editor_advanced_toggle'),
              onPressed: () => setState(() => _showAdvanced = !_showAdvanced),
              icon: Icon(
                _showAdvanced ? Icons.expand_less : Icons.expand_more,
              ),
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
