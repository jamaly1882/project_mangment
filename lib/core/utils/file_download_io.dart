// حفظ ملف على الجوال وسطح المكتب.
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// يحفظ [bytes] في مجلد المستندات أو الملفات المؤقتة ويعيد المسار.
Future<String> saveOrDownloadBytes(Uint8List bytes, String fileName) async {
  Directory dir;
  try {
    dir = await getApplicationDocumentsDirectory();
  } catch (_) {
    dir = await getTemporaryDirectory();
  }
  final file = File(p.join(dir.path, fileName));
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}
