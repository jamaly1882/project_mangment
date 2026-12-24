import 'dart:io';
import 'dart:typed_data';

/// قراءة بايتات ملف محلي على الجوال أو سطح المكتب.
Future<Uint8List?> readLocalFileBytes(String path) async {
  final String trimmed = path.trim();
  if (trimmed.isEmpty) return null;
  final File file = File(trimmed);
  if (!await file.exists()) return null;
  return file.readAsBytes();
}
