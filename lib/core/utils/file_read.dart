import 'dart:typed_data';

import 'file_read_stub.dart'
    if (dart.library.io) 'file_read_io.dart' as impl;

/// قراءة بايتات ملف من مساره على الجوال/سطح المكتب عند غياب bytes من المنتقي.
Future<Uint8List?> readLocalFileBytes(String path) {
  return impl.readLocalFileBytes(path);
}
