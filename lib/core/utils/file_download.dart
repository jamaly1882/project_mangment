import 'dart:typed_data';

import 'file_download_stub.dart'
    if (dart.library.html) 'file_download_web.dart'
    if (dart.library.io) 'file_download_io.dart' as impl;

/// تنزيل أو حفظ ملف في المتصفح (ويب) أو الجوال.
Future<String> saveOrDownloadFile(Uint8List bytes, String fileName) {
  return impl.saveOrDownloadBytes(bytes, fileName);
}
