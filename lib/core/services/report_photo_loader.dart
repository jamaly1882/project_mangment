import 'dart:convert';
import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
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

class ReportPhotoLoadException implements Exception {
  const ReportPhotoLoadException(this.message);

  final String message;

  @override
  String toString() => message;
}

class _CachedSignedUrl {
  const _CachedSignedUrl(this.url, this.expiresAt);

  final String url;
  final DateTime expiresAt;
}

final Map<String, _CachedSignedUrl> _signedUrlCache =
    <String, _CachedSignedUrl>{};

String _signedUrlCacheKey({
  required String userId,
  required String projectId,
  required String bucket,
  required String path,
}) =>
    jsonEncode(<String>[userId, projectId, bucket, path]);

String _reportPhotoFunctionErrorCode(String body) {
  try {
    final decoded = jsonDecode(body);
    if (decoded is Map) {
      final error = decoded['error'];
      if (error is String &&
          RegExp(r'^[a-zA-Z0-9_-]{1,80}$').hasMatch(error)) {
        return error;
      }
    }
  } catch (_) {
    // Treat a non-JSON response as an unknown function error.
  }
  return 'invalid_response';
}

Future<Uint8List> loadReportPhoto(String url, {String? projectId}) async {
  final resolvedUrl = reportPhotoObjectUrl(url);
  final object = reportStorageObject(resolvedUrl);
  if (object != null) {
    final project = (projectId ?? '').trim();

    // The report-photo bucket is private. Never fall back to its public URL:
    // that only produces a misleading 400 and bypasses the signed-URL flow.
    if (object.bucket == SupabaseConfig.mediaBucket) {
      if (project.isEmpty) {
        throw const ReportPhotoLoadException(
          'معرّف المشروع مفقود، ولا يمكن طلب رابط آمن للصورة.',
        );
      }

      final Uri signedUrl;
      try {
        signedUrl = await _signedReportPhotoUrl(
          url: resolvedUrl,
          object: object,
          projectId: project,
        );
      } on ReportPhotoLoadException {
        rethrow;
      } catch (_) {
        throw const ReportPhotoLoadException(
          'تعذّر الاتصال بخدمة إنشاء الرابط الآمن للصورة.',
        );
      }
      try {
        return await _downloadImage(signedUrl);
      } catch (error) {
        final user = FirebaseAuth.instance.currentUser;
        if (user != null) {
          _signedUrlCache.remove(_signedUrlCacheKey(
            userId: user.uid,
            projectId: project,
            bucket: object.bucket,
            path: object.path,
          ));
        }
        final detail = error is ReportPhotoLoadException
            ? ' (${error.message})'
            : '';
        throw ReportPhotoLoadException(
          'تعذّر تنزيل الصورة من الرابط الموقّت.$detail',
        );
      }
    }

    // Preserve the legacy behavior for non-report buckets that may be public
    // or have their own authenticated Storage read policy.
    if (project.isNotEmpty) {
      try {
        final signedUrl = await _signedReportPhotoUrl(
          url: resolvedUrl,
          object: object,
          projectId: project,
        );
        return await _downloadImage(signedUrl);
      } catch (_) {
        // Continue through the legacy read paths for other buckets only.
      }
    }

    try {
      final bytes = await SupabaseStorageService.instance
          .download(object.path, bucket: object.bucket)
          .timeout(const Duration(seconds: 30));
      if (bytes.isNotEmpty) return bytes;
    } catch (_) {
      // Continue to the original URL for public or legacy objects.
    }
  }

  final uri = Uri.tryParse(resolvedUrl);
  if (uri == null || !['https', 'http'].contains(uri.scheme)) {
    throw const ReportPhotoLoadException('رابط الصورة غير صالح.');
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
    throw const ReportPhotoLoadException(
      'يجب تسجيل الدخول لتحميل صور التقرير.',
    );
  }
  final cacheKey = _signedUrlCacheKey(
    userId: user.uid,
    projectId: projectId,
    bucket: object.bucket,
    path: object.path,
  );
  final now = DateTime.now();
  final cached = _signedUrlCache[cacheKey];
  if (cached != null && cached.expiresAt.isAfter(now)) {
    return Uri.parse(cached.url);
  }
  _signedUrlCache.removeWhere((_, value) => !value.expiresAt.isAfter(now));

  final token = await user.getIdToken();
  if (token == null || token.isEmpty) {
    throw const ReportPhotoLoadException(
      'تعذّر التحقق من حساب المستخدم لتحميل الصورة.',
    );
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
    throw const ReportPhotoLoadException(
      'تغيّر الحساب أثناء تحميل صورة التقرير.',
    );
  }
  if (response.statusCode != 200) {
    final errorCode = _reportPhotoFunctionErrorCode(response.body);
    throw ReportPhotoLoadException(
      'طلب الرابط الموقّت فشل: HTTP ${response.statusCode} ($errorCode).',
    );
  }
  dynamic decodedResponse;
  try {
    decodedResponse = jsonDecode(response.body);
  } catch (_) {
    throw const ReportPhotoLoadException(
      'استجابة دالة رابط الصورة غير صالحة.',
    );
  }
  if (decodedResponse is! Map) {
    throw const ReportPhotoLoadException(
      'استجابة دالة رابط الصورة غير صالحة.',
    );
  }
  final signed = (decodedResponse['signedUrl'] ?? '').toString().trim();
  if (signed.isEmpty) {
    throw const ReportPhotoLoadException(
      'لم تُرجع الدالة رابط الصورة المؤقت.',
    );
  }
  final parsed = Uri.tryParse(signed);
  if (parsed == null) {
    throw const ReportPhotoLoadException('رابط الصورة المؤقت غير صالح.');
  }
  final resolved = parsed.hasScheme
      ? parsed
      : Uri.parse(SupabaseConfig.projectUrl).resolveUri(parsed);
  final origin = Uri.parse(SupabaseConfig.projectUrl);
  if (resolved.scheme != 'https' ||
      resolved.host != origin.host ||
      resolved.port != origin.port ||
      resolved.userInfo.isNotEmpty) {
    throw const ReportPhotoLoadException(
      'مصدر رابط الصورة المؤقت غير موثوق.',
    );
  }
  final signedObject = reportStorageObject(resolved.toString());
  if (signedObject?.bucket != object.bucket ||
      signedObject?.path != object.path) {
    throw const ReportPhotoLoadException(
      'رابط الصورة المؤقت لا يطابق الملف المطلوب.',
    );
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

/// تنزيل بايتات الصورة عبر `package:http`.
///
/// كان التنزيل يعتمد على `NetworkAssetBundle` المبني على `HttpClient` من
/// `dart:io`، وهو غير مدعوم على Web فيتعطل بخطأ
/// `Unsupported operation: Platform._version`، فلا تظهر أي صورة تقرير في نسخة
/// الويب. أما `package:http` فيستعمل `BrowserClient` على الويب و`IOClient` على
/// الجوال، فتعمل المسارات كلها بالسلوك نفسه.
Future<Uint8List> _downloadImage(Uri uri) async {
  final response =
      await http.get(uri).timeout(const Duration(seconds: 30));
  if (response.statusCode < 200 || response.statusCode >= 300) {
    throw ReportPhotoLoadException(
      'تعذّر تنزيل الصورة (HTTP ${response.statusCode}).',
    );
  }
  final bytes = response.bodyBytes;
  if (bytes.isEmpty) {
    throw const ReportPhotoLoadException('ملف الصورة فارغ.');
  }
  return bytes;
}
