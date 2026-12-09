import 'dart:async';

// ignore: deprecated_member_use // Defer Flutter 3.50 material_ui migration to post-1.0.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_zxing/flutter_zxing.dart';

/// Builds overlay chrome (top bar, hint, bottom action dock) above the live
/// camera viewfinder while receiving the live [torchButton] control.
typedef QrScannerChromeBuilder =
    Widget Function(BuildContext context, Widget torchButton);

/// Injectable builder for the full-screen camera scanner view so widget tests
/// can supply a deterministic viewfinder without native CameraX channels.
typedef QrScannerViewBuilder =
    Widget Function({
      required ValueChanged<String> onUriDetected,
      required bool paused,
      required QrScannerChromeBuilder chromeBuilder,
    });

Widget _buildDefaultQrCameraScannerView({
  required ValueChanged<String> onUriDetected,
  required bool paused,
  required QrScannerChromeBuilder chromeBuilder,
}) => QrCameraScannerView(
  onUriDetected: onUriDetected,
  paused: paused,
  chromeBuilder: chromeBuilder,
);

final qrScannerViewBuilderProvider = Provider<QrScannerViewBuilder>(
  (ref) => _buildDefaultQrCameraScannerView,
);

/// Full-screen offline camera QR scanner powered by `flutter_zxing` v4.
///
/// Mounted strictly on-demand inside `/vault/add` after runtime `CAMERA`
/// permission is granted.
class QrCameraScannerView extends StatefulWidget {
  const QrCameraScannerView({
    required this.onUriDetected,
    required this.paused,
    required this.chromeBuilder,
    super.key,
  });

  final ValueChanged<String> onUriDetected;
  final bool paused;
  final QrScannerChromeBuilder chromeBuilder;

  @override
  State<QrCameraScannerView> createState() => _QrCameraScannerViewState();
}

class _QrCameraScannerViewState extends State<QrCameraScannerView> {
  late final ScannerController _controller;
  bool _handledDetection = false;

  @override
  void initState() {
    super.initState();
    _controller = ScannerController(
      formats: const {BarcodeFormat.qrCode},
      scanWindow: const ScanWindow.centered(width: 0.72),
    );
  }

  @override
  void didUpdateWidget(covariant QrCameraScannerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.paused != widget.paused) {
      if (widget.paused) {
        unawaited(_controller.pause());
      } else {
        _handledDetection = false;
        unawaited(_controller.resume());
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => BarcodeScanner(
    controller: _controller,
    onDetect: (capture) {
      if (widget.paused || _handledDetection) return;
      final rawText = capture.barcode.text.trim();
      if (rawText.isEmpty) return;
      _handledDetection = true;
      unawaited(_controller.pause());
      widget.onUriDetected(rawText);
    },
    overlayBuilder: (context, layout) => Stack(
      fit: StackFit.expand,
      children: [
        ScannerOverlay(layout),
        widget.chromeBuilder(
          context,
          KeyedSubtree(
            key: const Key('scanner_torch_button'),
            child: TorchButton(_controller),
          ),
        ),
      ],
    ),
  );
}
