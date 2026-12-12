import 'dart:typed_data';

import 'package:flutter/services.dart';

import '../config/supabase_config.dart';
import 'supabase_storage_service.dart';

/// Extract only objects belonging to our configured Supabase origin. Never
/// forward the user's authentication token to arbitrary saved image URLs.
({String bucket, String path})? reportStorageObject(String url) {
  final uri = Uri.tryParse(url.trim());
  final origin = Uri.parse(SupabaseConfig.projectUrl);
  if (uri == null || uri.scheme != origin.scheme || uri.host != origin.host ||
      uri.port != origin.port || uri.userInfo.isNotEmpty) return null;
  final parts = uri.pathSegments;
  if (parts.length < 6 || parts[0] != 'storage' || parts[1] != 'v1' ||
      parts[2] != 'object' || !['public', 'sign', 'authenticated'].contains(parts[3])) return null;
  final path = parts.sublist(5);
  if (parts[4].isEmpty || path.any((part) => part.isEmpty || part == '.' || part == '..')) return null;
  return (bucket: parts[4], path: path.join('/'));
}

Future<Uint8List> loadReportPhoto(String url) async {
  final object = reportStorageObject(url);
  if (object != null) {
    try {
      // Uses the SDK's current Firebase access token, so private buckets and
      // expired signed URLs work without making the bucket public.
      return await SupabaseStorageService.instance.download(
        object.path, bucket: object.bucket,
      ).timeout(const Duration(seconds: 30));
    } catch (_) {
      // Public buckets can allow anonymous object reads but not authenticated
      // reads. Retain compatibility with these and existing public URLs.
    }
  }
  final uri = Uri.tryParse(url.trim());
  if (uri == null || !['https', 'http'].contains(uri.scheme)) {
    throw const FormatException('رابط الصورة غير صالح');
  }
  final data = await NetworkAssetBundle(uri).load(uri.toString())
      .timeout(const Duration(seconds: 30));
  if (data.lengthInBytes == 0) throw StateError('ملف الصورة فارغ');
  return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
}
