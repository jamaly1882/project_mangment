import 'dart:typed_data';
import 'dart:ui' as ui;

/// Returns image bytes in a format supported by `package:pdf` (PNG or JPEG).
///
/// Site photos may be uploaded as WebP or HEIC. Those formats are commonly
/// displayed by Flutter but are not accepted directly by `pw.MemoryImage`, so
/// decode them with Flutter's image codec and re-encode them as PNG first.
Future<Uint8List?> normalizeReportPhotoForPdf(Uint8List bytes) async {
  if (_isPng(bytes) || _isJpeg(bytes)) return bytes;

  ui.Codec? codec;
  ui.Image? image;
  try {
    codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    image = frame.image;
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    if (png == null || png.lengthInBytes == 0) return null;
    return png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes);
  } catch (_) {
    return null;
  } finally {
    image?.dispose();
    codec?.dispose();
  }
}

bool _isPng(Uint8List bytes) =>
    bytes.length >= 8 &&
    bytes[0] == 0x89 &&
    bytes[1] == 0x50 &&
    bytes[2] == 0x4e &&
    bytes[3] == 0x47 &&
    bytes[4] == 0x0d &&
    bytes[5] == 0x0a &&
    bytes[6] == 0x1a &&
    bytes[7] == 0x0a;

bool _isJpeg(Uint8List bytes) =>
    bytes.length >= 3 &&
    bytes[0] == 0xff &&
    bytes[1] == 0xd8 &&
    bytes[2] == 0xff;
