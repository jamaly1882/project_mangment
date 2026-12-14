import 'dart:convert';
import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../config/supabase_config.dart';
import 'supabase_storage_service.dart';

/// Convert a Storage dashboard preview link to the corresponding object URL.
/// The dashboard is not an image endpoint and cannot be fetched by the app.
/// Accept only the configured project, bucket, and media root.
String reportPhotoObjectUrl(String value) {
  final uri = Uri.tryParse(value.trim());
  final project = Uri.parse(SupabaseConfig.projectUrl).host.split('.').first;
  final parts = uri?.pathSegments ?? const <String>[];
  if (uri == null || uri.scheme != 'https' || uri.host != 'supabase.com' ||
      uri.port != 443 || uri.userInfo.isNotEmpty ||
      parts.length != 7 || parts[0] != 'dashboard' ||
      parts[1] != 'project' || parts[2] != project ||
      parts[3] != 'storage' || parts[4] != 'files' ||
      parts[5] != 'buckets' || parts[6] != SupabaseConfig.mediaBucket) {
    return value.trim();
  }
  final folder = uri.queryParameters['path'] ?? '';
  final file = uri.queryParameters['preview'] ?? '';
  final segments = <String>[...folder.split('/'), file];
  final root = SupabaseConfig.mediaRootFolder.split('/');
  if (segments.length <= root.length ||
      !List.generate(root.length, (i) => segments[i] == root[i]).every((v) => v) ||
      segments.any((part) => part.isEmpty || part == '.' || part == '..' ||
          part.contains('/') || part.contains('\\'))) {
    return value.trim();
  }
  final origin = Uri.parse(SupabaseConfig.projectUrl);
  return origin.replace(pathSegments: <String>[
    'storage', 'v1', 'object', 'public', SupabaseConfig.mediaBucket, ...segments,
  ]).toString();
}

/// Extract only objects belonging to our configured Supabase origin. Never
/// forward the user's authentication token to arbitrary saved image URLs.
({String bucket, String path})? reportStorageObject(String url) {
  final uri = Uri.tryParse(url.trim());
  final origin = Uri.parse(SupabaseConfig.projectUrl);
  if (uri == null ||
      uri.scheme != origin.scheme ||
      uri.host != origin.host ||
      uri.port != origin.port ||
      uri.userInfo.isNotEmpty) {
    return null;
  }
  final parts = uri.pathSegments;
  if (parts.length < 6 ||
      parts[0] != 'storage' ||
      parts[1] != 'v1' ||
      parts[2] != 'object' ||
      !['public', 'sign', 'authenticated'].contains(parts[3])) {
    return null;
  }
  final path = parts.sublist(5);
  if (parts[4].isEmpty ||
      path.any((part) => part.isEmpty || part == '.' || part == '..')) {
    return null;
  }
  return (bucket: parts[4], path: path.join('/'));
}

class _CachedSignedUrl {
  const _CachedSignedUrl(this.url, this.expiresAt);

  final String url;
  final DateTime expiresAt;
}

final Map<String, _CachedSignedUrl> _signedUrlCache =
    <String, _CachedSignedUrl>{};

Future<Uint8List> loadReportPhoto(String url, {String? projectId}) async {
  final resolvedUrl = reportPhotoObjectUrl(url);
  final object = reportStorageObject(resolvedUrl);
  if (object != null) {
    final project = (projectId ?? '').trim();
    if (project.isNotEmpty) {
      try {
        final signedUrl = await _signedReportPhotoUrl(
          url: resolvedUrl,
          object: object,
          projectId: project,
        );
        return await _downloadImage(signedUrl);
      } catch (_) {
        // Keep compatibility with users that already have direct Storage read
        // access and with older deployments where the signing function is not
        // yet available.
      }
    }

    try {
      // Authenticated Storage read is retained as a backwards-compatible path.
      final bytes = await SupabaseStorageService.instance
          .download(object.path, bucket: object.bucket)
          .timeout(const Duration(seconds: 30));
      if (bytes.isNotEmpty) return bytes;
    } catch (_) {
      // Private buckets without a matching SELECT policy use the short-lived
      // signed URL path above. Public and legacy URLs are tried below.
    }
  }

  final uri = Uri.tryParse(resolvedUrl);
  if (uri == null || !['https', 'http'].contains(uri.scheme)) {
    throw const FormatException('رابط الصورة غير صالح');
  }
  return _downloadImage(uri);
}

Future<Uri> _signedReportPhotoUrl({
  required String url,
  required ({String bucket, String path}) object,
  required String projectId,
}) async {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) {
    throw StateError('يجب تسجيل الدخول لتحميل صور التقرير.');
  }
  final cacheKey = '${user.uid}\u0000$projectId\u0000${object.bucket}\u0000${object.path}';
  final now = DateTime.now();
  final cached = _signedUrlCache[cacheKey];
  if (cached != null && cached.expiresAt.isAfter(now)) {
    return Uri.parse(cached.url);
  }
  _signedUrlCache.removeWhere((_, value) => !value.expiresAt.isAfter(now));

  final token = await user.getIdToken();
  if (token == null || token.isEmpty) {
    throw StateError('تعذر التحقق من حساب المستخدم لتحميل الصورة.');
  }

  final endpoint = Uri.parse(SupabaseConfig.projectUrl)
      .resolve('/functions/v1/report-photo-url');
  final response = await http
      .post(
        endpoint,
        headers: <String, String>{
          'Authorization': 'Bearer $token',
          'apikey': SupabaseConfig.publishableKey,
          'Content-Type': 'application/json',
        },
        body: jsonEncode(<String, String>{
          'photoUrl': url,
          'projectId': projectId,
        }),
      )
      .timeout(const Duration(seconds: 30));

  if (FirebaseAuth.instance.currentUser?.uid != user.uid) {
    throw StateError('تغير الحساب أثناء تحميل صورة التقرير.');
  }
  if (response.statusCode != 200) {
    throw StateError('تعذر التحقق من صلاحية قراءة صورة التقرير.');
  }
  final responseBody = jsonDecode(response.body);
  if (responseBody is! Map) {
    throw const FormatException('استجابة رابط الصورة غير صالحة');
  }
  final signed = (responseBody['signedUrl'] ?? '').toString().trim();
  if (signed.isEmpty) {
    throw const FormatException('لم يُرجع التخزين رابط الصورة');
  }
  final parsed = Uri.tryParse(signed);
  if (parsed == null) {
    throw const FormatException('رابط الصورة المؤقت غير صالح');
  }
  final resolved = parsed.hasScheme
      ? parsed
      : Uri.parse(SupabaseConfig.projectUrl).resolveUri(parsed);
  final origin = Uri.parse(SupabaseConfig.projectUrl);
  if (resolved.scheme != 'https' ||
      resolved.host != origin.host ||
      resolved.port != origin.port ||
      resolved.userInfo.isNotEmpty) {
    throw const FormatException('مصدر رابط الصورة المؤقت غير موثوق');
  }
  final signedObject = reportStorageObject(resolved.toString());
  if (signedObject?.bucket != object.bucket ||
      signedObject?.path != object.path) {
    throw const FormatException('رابط الصورة المؤقت لا يطابق الملف المطلوب');
  }

  if (_signedUrlCache.length >= 200) {
    _signedUrlCache.remove(_signedUrlCache.keys.first);
  }
  _signedUrlCache[cacheKey] = _CachedSignedUrl(
    resolved.toString(),
    now.add(const Duration(minutes: 10)),
  );
  return resolved;
}

Future<Uint8List> _downloadImage(Uri uri) async {
  final data = await NetworkAssetBundle(uri)
      .load(uri.toString())
      .timeout(const Duration(seconds: 30));
  if (data.lengthInBytes == 0) throw StateError('ملف الصورة فارغ');
  return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
}
