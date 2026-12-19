import 'dart:async';

// ignore: deprecated_member_use // Defer Flutter 3.50 material_ui migration to post-1.0.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sahayak/app/theme/app_spacing.dart';
import 'package:sahayak/core/ffi/vault_models.dart';
import 'package:sahayak/core/platform/android_security_channel.dart';
import 'package:sahayak/core/providers/core_providers.dart';
import 'package:sahayak/features/account_editor/presentation/account_editor_controller.dart';
import 'package:sahayak/features/account_editor/presentation/account_editor_sheet.dart';
import 'package:sahayak/features/account_editor/presentation/widgets/qr_camera_scanner_view.dart';
import 'package:sahayak/l10n/generated/app_localizations.dart';

/// Full-screen QR scanner entry screen (`/vault/add`) launched by default when
/// the user taps `+ Add account`.
///
/// Displays a live edge-to-edge CameraX QR viewfinder with a subtle framing
/// reticle, top-bar Back and Flashlight/Torch controls, and a floating bottom
/// action dock for zero-permission **QR image** import (Android Photo Picker)
/// and **Enter manually** (Base32 modal bottom sheet).
///
/// If camera permission is denied or no camera hardware is available, renders a
/// clean full-screen empty state explaining camera access is optional while
/// keeping both **QR image** and **Enter manually** immediately accessible.
class AddAccountScannerScreen extends ConsumerStatefulWidget {
  const AddAccountScannerScreen({super.key});

  @override
  ConsumerState<AddAccountScannerScreen> createState() =>
      _AddAccountScannerScreenState();
}

class _AddAccountScannerScreenState
    extends ConsumerState<AddAccountScannerScreen> {
  CameraPermissionStatus? _cameraPermission;
  String? _pendingUriToConfirm;
  bool _manualSheetOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(accountEditorControllerProvider.notifier).reset();
      }
    });
    unawaited(_requestCameraPermission());
  }

  @override
  void dispose() {
    _pendingUriToConfirm = null;
    super.dispose();
  }

  Future<void> _requestCameraPermission() async {
    final status = await ref
        .read(androidSecurityChannelProvider)
        .requestCameraPermission();
    if (!mounted) return;
    setState(() => _cameraPermission = status);
  }

  Future<void> _handleUriDetected(String rawUri) async {
    final preview = await ref
        .read(accountEditorControllerProvider.notifier)
        .previewScannedUri(rawUri);
    if (!mounted) return;
    if (preview != null) {
      unawaited(HapticFeedback.mediumImpact());
      setState(() => _pendingUriToConfirm = rawUri);
    }
  }

  Future<void> _handlePickQrImage() async {
    final decodedUri = await ref
        .read(accountEditorControllerProvider.notifier)
        .pickAndDecodeQrImage();
    if (!mounted) return;
    if (decodedUri != null) {
      unawaited(HapticFeedback.mediumImpact());
      setState(() => _pendingUriToConfirm = decodedUri);
    }
  }

  Future<void> _openManualEntrySheet() async {
    setState(() => _manualSheetOpen = true);
    final added = await AccountEditorSheet.show(context);
    if (!mounted) return;
    setState(() => _manualSheetOpen = false);
    if (added == true) {
      Navigator.of(context).pop(true);
    }
  }

  Future<void> _confirmSaveScannedUri() async {
    final uri = _pendingUriToConfirm;
    if (uri == null) return;
    setState(() => _pendingUriToConfirm = null);
    final saved = await ref
        .read(accountEditorControllerProvider.notifier)
        .saveFromUri(uri);
    if (!mounted) return;
    if (saved != null) {
      Navigator.of(context).pop(true);
    }
  }

  void _cancelScannedPreview() {
    setState(() => _pendingUriToConfirm = null);
    ref.read(accountEditorControllerProvider.notifier).reset();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final editorState = ref.watch(accountEditorControllerProvider);
    final permission = _cameraPermission;

    final isPaused =
        _pendingUriToConfirm != null ||
        _manualSheetOpen ||
        editorState.isSubmitting ||
        editorState.failure != null;

    if (permission == CameraPermissionStatus.granted) {
      final scannerBuilder = ref.watch(qrScannerViewBuilderProvider);
      return Scaffold(
        backgroundColor: colorScheme.scrim,
        body: scannerBuilder(
          onUriDetected: _handleUriDetected,
          paused: isPaused,
          chromeBuilder: (overlayContext, torchButton) =>
              _buildCameraOverlayChrome(
                context: overlayContext,
                l10n: l10n,
                editorState: editorState,
                torchButton: torchButton,
              ),
        ),
      );
    }

    return Scaffold(
      key: const Key('scanner_permission_empty_state'),
      appBar: AppBar(
        leading: IconButton(
          key: const Key('scanner_back_button'),
          tooltip: l10n.actionBack,
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back),
        ),
        title: Text(l10n.scannerTitle),
      ),
      body: Column(
        children: [
          if (editorState.failure != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.s16,
                AppSpacing.s8,
                AppSpacing.s16,
                0,
              ),
              child: _buildErrorBanner(
                context: context,
                l10n: l10n,
                editorState: editorState,
              ),
            ),
          Expanded(
            child: permission == null
                ? const Center(child: CircularProgressIndicator())
                : (editorState.scannedPreview != null &&
                      _pendingUriToConfirm != null)
                ? Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(AppSpacing.s24),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 480),
                        child: _buildScannedPreviewCard(
                          context: context,
                          l10n: l10n,
                          preview: editorState.scannedPreview!,
                          isSubmitting: editorState.isSubmitting,
                        ),
                      ),
                    ),
                  )
                : _buildPermissionEmptyContent(
                    context: context,
                    l10n: l10n,
                    permission: permission,
                  ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.s16),
              child: _buildBottomActionDock(
                context: context,
                l10n: l10n,
                isSubmitting: editorState.isSubmitting,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCameraOverlayChrome({
    required BuildContext context,
    required AppLocalizations l10n,
    required AccountEditorState editorState,
    required Widget torchButton,
  }) {
    final theme = Theme.of(context);
    final overlayBorder = BorderSide(
      color: Colors.white.withValues(alpha: 0.14),
    );
    final scrimColor = Colors.black.withValues(alpha: 0.68);

    return Column(
      children: [
        SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.s12,
              vertical: AppSpacing.s8,
            ),
            child: Row(
              children: [
                IconButton(
                  key: const Key('scanner_back_button'),
                  tooltip: l10n.actionBack,
                  style: IconButton.styleFrom(
                    backgroundColor: scrimColor,
                    foregroundColor: Colors.white,
                    side: overlayBorder,
                  ),
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.arrow_back),
                ),
                const SizedBox(width: AppSpacing.s12),
                Expanded(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: scrimColor,
                      borderRadius: BorderRadius.circular(
                        AppSpacing.radiusPill,
                      ),
                      border: Border.fromBorderSide(overlayBorder),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.s16,
                        vertical: AppSpacing.s8,
                      ),
                      child: Text(
                        l10n.scannerTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.s12),
                Semantics(
                  label: l10n.scannerTorchTooltip,
                  button: true,
                  child: torchButton,
                ),
              ],
            ),
          ),
        ),
        if (editorState.failure != null)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.s16,
              vertical: AppSpacing.s8,
            ),
            child: _buildErrorBanner(
              context: context,
              l10n: l10n,
              editorState: editorState,
            ),
          ),
        const Spacer(),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.s16,
              AppSpacing.s8,
              AppSpacing.s16,
              AppSpacing.s16,
            ),
            child:
                (editorState.scannedPreview != null &&
                    _pendingUriToConfirm != null)
                ? ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: _buildScannedPreviewCard(
                      context: context,
                      l10n: l10n,
                      preview: editorState.scannedPreview!,
                      isSubmitting: editorState.isSubmitting,
                    ),
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: scrimColor,
                          borderRadius: BorderRadius.circular(
                            AppSpacing.radiusCard,
                          ),
                          border: Border.fromBorderSide(overlayBorder),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.s16,
                            vertical: AppSpacing.s8,
                          ),
                          child: Text(
                            l10n.editorCameraHint,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: Colors.white.withValues(alpha: 0.88),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.s16),
                      _buildBottomActionDock(
                        context: context,
                        l10n: l10n,
                        isSubmitting: editorState.isSubmitting,
                        darkOverlay: true,
                      ),
                    ],
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildPermissionEmptyContent({
    required BuildContext context,
    required AppLocalizations l10n,
    required CameraPermissionStatus permission,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isUnavailable = permission == CameraPermissionStatus.unavailable;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.s32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.no_photography_outlined,
                size: AppSpacing.s64,
                color: colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: AppSpacing.s16),
              Text(
                isUnavailable
                    ? l10n.scannerCameraUnavailableTitle
                    : l10n.scannerCameraDeniedTitle,
                style: theme.textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.s8),
              Text(
                l10n.scannerCameraOptionalMessage,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              if (!isUnavailable) ...[
                const SizedBox(height: AppSpacing.s24),
                OutlinedButton.icon(
                  key: const Key('scanner_retry_camera_button'),
                  onPressed: _requestCameraPermission,
                  icon: const Icon(Icons.videocam_outlined),
                  label: Text(l10n.scannerGrantCameraButton),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBottomActionDock({
    required BuildContext context,
    required AppLocalizations l10n,
    required bool isSubmitting,
    bool darkOverlay = false,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final isAmoled = colorScheme.surface == Colors.black;

    final BorderSide dockBorder;
    if (darkOverlay) {
      dockBorder = BorderSide(color: Colors.white.withValues(alpha: 0.14));
    } else if (isAmoled) {
      dockBorder = BorderSide(
        color: colorScheme.outlineVariant.withValues(alpha: 0.35),
      );
    } else {
      dockBorder = BorderSide.none;
    }

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 520),
      child: Material(
        color: darkOverlay
            ? Colors.black.withValues(alpha: 0.68)
            : colorScheme.surfaceContainerLow,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusSheet),
          side: dockBorder,
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.s12),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  key: const Key('scanner_qr_image_button'),
                  style: darkOverlay
                      ? FilledButton.styleFrom(
                          backgroundColor: Colors.white.withValues(alpha: 0.14),
                          foregroundColor: Colors.white,
                          disabledBackgroundColor: Colors.white.withValues(
                            alpha: 0.08,
                          ),
                          disabledForegroundColor: Colors.white.withValues(
                            alpha: 0.45,
                          ),
                        )
                      : null,
                  onPressed: isSubmitting ? null : _handlePickQrImage,
                  icon: const Icon(Icons.photo_library_outlined),
                  label: Text(
                    l10n.scannerActionQrImage,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.s12),
              Expanded(
                child: FilledButton.icon(
                  key: const Key('scanner_enter_manual_button'),
                  onPressed: isSubmitting ? null : _openManualEntrySheet,
                  icon: const Icon(Icons.keyboard_outlined),
                  label: Text(
                    l10n.scannerActionEnterManually,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildErrorBanner({
    required BuildContext context,
    required AppLocalizations l10n,
    required AccountEditorState editorState,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      color: colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.s16,
          AppSpacing.s8,
          AppSpacing.s8,
          AppSpacing.s8,
        ),
        child: Row(
          children: [
            Icon(Icons.error_outline, color: colorScheme.onErrorContainer),
            const SizedBox(width: AppSpacing.s12),
            Expanded(
              child: Text(
                editorState.failure!.localizedMessage(l10n),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onErrorContainer,
                ),
              ),
            ),
            IconButton(
              tooltip: l10n.actionCancel,
              onPressed: _cancelScannedPreview,
              icon: Icon(Icons.close, color: colorScheme.onErrorContainer),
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
          mainAxisSize: MainAxisSize.min,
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
                    onPressed: isSubmitting ? null : _cancelScannedPreview,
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
}
