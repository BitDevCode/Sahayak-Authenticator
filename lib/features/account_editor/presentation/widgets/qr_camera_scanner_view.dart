// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_zxing/scanner.dart';
import 'package:sahayak/app/theme/app_spacing.dart';
import 'package:sahayak/l10n/generated/app_localizations.dart';

/// Embedded offline camera QR scanner using `flutter_zxing` v4 (`scanner.dart`).
///
/// Mounted strictly on-demand when the user navigates to the Scan QR tab so
/// Android `CAMERA` permission is never requested prematurely.
class QrCameraScannerView extends StatefulWidget {
  const QrCameraScannerView({required this.onUriDetected, super.key});

  final ValueChanged<String> onUriDetected;

  @override
  State<QrCameraScannerView> createState() => _QrCameraScannerViewState();
}

class _QrCameraScannerViewState extends State<QrCameraScannerView> {
  bool _handledDetection = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
          child: SizedBox(
            height: 260,
            child: BarcodeScanner(
              template: const ScannerTemplate.minimal(),
              onDetect: (capture) {
                if (_handledDetection) return;
                final rawText = capture.barcode.text;
                if (rawText.trim().isEmpty) return;
                _handledDetection = true;
                widget.onUriDetected(rawText.trim());
              },
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.s12),
        Text(
          l10n.editorCameraHint,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
