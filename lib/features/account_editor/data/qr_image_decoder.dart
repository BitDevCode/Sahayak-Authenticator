import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_zxing/flutter_zxing.dart';

/// Offline QR image decoder abstraction for Photo Picker image bytes.
abstract interface class QrImageDecoder {
  Future<String?> decodeQrFromImageBytes(Uint8List imageBytes);
}

/// Production FOSS `zxing-cpp` (`flutter_zxing` v4) off-UI-thread QR decoder.
final class ZxingQrImageDecoder implements QrImageDecoder {
  const ZxingQrImageDecoder();

  static const _reader = BarcodeReader(formats: {BarcodeFormat.qrCode});

  @override
  Future<String?> decodeQrFromImageBytes(Uint8List imageBytes) async {
    try {
      final barcode = await _reader.read(imageBytes);
      final text = barcode?.text;
      if (text == null || text.isEmpty) {
        return null;
      }
      return text;
    } catch (_) {
      return null;
    }
  }
}

final qrImageDecoderProvider = Provider<QrImageDecoder>(
  (ref) => const ZxingQrImageDecoder(),
);
