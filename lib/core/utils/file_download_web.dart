// تنزيل ملف على الويب (متصفح).
// ignore_for_file: deprecated_member_use, avoid_web_libraries_in_flutter
import 'dart:html' as html;
import 'dart:typed_data';

/// ينزّل [bytes] كملف باسم [fileName] في المتصفح.
Future<String> saveOrDownloadBytes(Uint8List bytes, String fileName) async {
  final blob = html.Blob(
    <dynamic>[bytes],
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  );
  final url = html.Url.createObjectUrlFromBlob(blob);
  try {
    final anchor = html.AnchorElement(href: url)
      ..setAttribute('download', fileName)
      ..style.display = 'none';
    html.document.body?.children.add(anchor);
    anchor.click();
    anchor.remove();
  } finally {
    html.Url.revokeObjectUrl(url);
  }
  return fileName;
}
