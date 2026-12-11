import 'dart:convert';

import 'package:azal/core/utils/report_photo_decoder.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('converts non-PNG/JPEG report photos to PDF-compatible PNG', () async {
    // A minimal 1x1 GIF exercises decoding and re-encoding for formats the PDF
    // package cannot consume directly.
    final gif = base64Decode('R0lGODlhAQABAAD/ACwAAAAAAQABAAACADs=');
    final png = await normalizeReportPhotoForPdf(gif);

    expect(png, isNotNull);
    expect(
      png!.take(8).toList(),
      <int>[0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a],
    );
  });
}
