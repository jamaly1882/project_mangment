import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import '../../firebase_options.dart';

// =====================================================
// خدمة تخزين الملفات والصور عبر Supabase Storage
// =====================================================
//
// بديل Firebase Storage — يدعم:
//   • رفع صور (JPEG/PNG/WEBP)
//   • رفع ملفات (PDF/ZIP/DOC... إلخ)
//   • جلب روابط عامة أو مؤقتة للعرض
//   • حذف الملفات
//   • تغيير الحجم المصغّر (transformations) للصور
//
// الاستخدام:
//   final url = await SupabaseStorageService.uploadImage(
//     bytes: imageBytes,
//     fileName: 'report.jpg',
//     folder: 'projects/p1',
//   );
//   // url = رابط العام جاهز للعرض أو الحفظ في Firestore

class SupabaseStorageService {
  SupabaseStorageService._();

  static SupabaseStorageService get instance => _instance;
  static final SupabaseStorageService _instance = SupabaseStorageService._();

  SupabaseClient get _client => Supabase.instance.client;

  // =====================================================
  // تهيئة
  // =====================================================

  /// تهيئة Supabase — تُستدعى مرة واحدة من main().
  static Future<void> initialize() async {
    if (!SupabaseConfig.isConfigured) {
      debugPrint(
        '⚠️ SUPABASE: projectUrl غير مُهيّأ بعد — '
        'عدّل lib/core/config/supabase_config.dart',
      );
      return;
    }

    await Supabase.initialize(
      url: SupabaseConfig.projectUrl,
      anonKey: SupabaseConfig.publishableKey,
      // Supabase Storage يتحقق من Firebase ID token وفق إعداد Firebase
      // كموفر مصادقة طرف ثالث في لوحة Supabase.
      accessToken: _firebaseAccessToken,
    );

    debugPrint('✅ SUPABASE: تم الاتصال بـ ${SupabaseConfig.projectUrl}');
  }

  /// يمرر رمز Firebase الحالي إلى Supabase ليطبّق سياسات Storage على UID.
  static Future<String> _firebaseAccessToken() async {
    await ensureFirebaseInitialized();
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw StateError('يجب تسجيل الدخول عبر Firebase قبل استخدام Supabase Storage.');
    }

    final token = await user.getIdToken();
    if (token == null || token.isEmpty) {
      throw StateError('تعذر الحصول على Firebase ID token للمستخدم الحالي.');
    }
    return token;
  }

  /// هل الخدمة جاهزة للاستخدام؟
  bool get isReady => SupabaseConfig.isConfigured;

  // =====================================================
  // رفع الصور
  // =====================================================

  /// رفع صورة من بايتات ويعيد الرابط العام.
  ///
  /// [bytes]      — بايتات الصورة من `XFile.readAsBytes()` أو `Image`.
  /// [fileName]   — اسم الملف الأصلي (يُطابَق تلقائيًا).
  /// [folder]     — المجلد داخل الحاوية، مثل `projects/p1`.
  /// [bucket]     — الحاوية، الافتراضية [SupabaseConfig.mediaBucket].
  /// [upsert]     — استبدال ملف بنفس الاسم إن وُجد.
  Future<String> uploadImage({
    required Uint8List bytes,
    required String fileName,
    String folder = '',
    String bucket = SupabaseConfig.mediaBucket,
    bool upsert = false,
  }) =>
      _upload(
        bytes: bytes,
        fileName: fileName,
        folder: folder,
        bucket: bucket,
        upsert: upsert,
        allowedExts: const ['jpg', 'jpeg', 'png', 'webp', 'gif', 'heic', 'svg'],
      );

  /// رفع صورة ويعيد [UploadResult] يحوي الرابط وحجم الملف.
  Future<UploadResult> uploadImageDetailed({
    required Uint8List bytes,
    required String fileName,
    String folder = '',
    String bucket = SupabaseConfig.mediaBucket,
    bool upsert = false,
  }) async {
    final url = await uploadImage(
      bytes: bytes,
      fileName: fileName,
      folder: folder,
      bucket: bucket,
      upsert: upsert,
    );
    return UploadResult(url: url, sizeBytes: bytes.length);
  }

  // =====================================================
  // رفع الملفات العامة
  // =====================================================

  /// رفع أي ملف (PDF، ZIP، DOCX...) ويعيد الرابط.
  Future<String> uploadFile({
    required Uint8List bytes,
    required String fileName,
    String folder = '',
    String bucket = SupabaseConfig.mediaBucket,
    bool upsert = false,
  }) =>
      _upload(
        bytes: bytes,
        fileName: fileName,
        folder: folder,
        bucket: bucket,
        upsert: upsert,
      );

  // =====================================================
  // جلب الروابط
  // =====================================================

  /// رابط عام لملف داخل الحاوية.
  ///
  /// يتطلب أن تكون الحاوية Public:
  /// Supabase → Storage → (bucket) → تفعيل Public.
  String publicUrl(
    String path, {
    String bucket = SupabaseConfig.mediaBucket,
  }) =>
      _client.storage.from(bucket).getPublicUrl(path);

  /// رابط مؤقت (signed) صالح لـ [duration] — للحاويات Private.
  Future<String> signedUrl(
    String path, {
    String bucket = SupabaseConfig.mediaBucket,
    Duration duration = const Duration(hours: 1),
  }) =>
      _client.storage.from(bucket).createSignedUrl(path, duration.inSeconds);

  // =====================================================
  // قائمة الملفات
  // =====================================================

  /// عرض محتويات مجلد (الملفات فقط).
  ///
  /// [limit] أقصى عدد عناصر يُعاد (الافتراضي 100، وهو حد الخدمة لكل طلب).
  /// الترتيب: الأحدث أولاً (`created_at` تنازليًا).
  ///
  /// ملاحظة: `storage_client` يعيد — بالإضافة إلى الملفات — مجلدات فرعية
  /// عناصرها بلا `id` ولا `metadata`؛ تُستبعد تلقائيًا لأنها ليست ملفات.
  Future<List<FileObject>> listFiles({
    String folder = '',
    String bucket = SupabaseConfig.mediaBucket,
    int limit = 100,
  }) async {
    final entries = await _client.storage.from(bucket).list(
          path: _normalizeFolder(folder),
          searchOptions: SearchOptions(
            limit: limit,
            sortBy: const SortBy(column: 'created_at', order: 'desc'),
          ),
        );

    // عناصر المجلدات الفرعية تأتي بدون id — نُبقي الملفات فقط.
    return entries.where((e) => e.id != null).toList();
  }

  /// توحيد مسار المجلد: بلا `/` في البداية أو النهاية، والجذر هو `null`.
  static String? _normalizeFolder(String folder) {
    var path = folder.trim();
    while (path.startsWith('/')) {
      path = path.substring(1);
    }
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    return path.isEmpty ? null : path;
  }

  // =====================================================
  // حذف
  // =====================================================

  /// حذف ملف واحد أو عدة ملفات.
  Future<void> delete({
    required List<String> paths,
    String bucket = SupabaseConfig.mediaBucket,
  }) async {
    if (paths.isEmpty) return;
    await _client.storage.from(bucket).remove(paths);
  }

  /// حذف مجلد كامل (كل الملفات بداخله).
  ///
  /// [folder]      — مسار المجلد داخل الحاوية (بدون `/` في النهاية).
  /// [extensions]  — إن حُدّدت، يُحذف فقط ما يطابق هذه الامتدادات.
  Future<void> deleteFolder({
    required String folder,
    String bucket = SupabaseConfig.mediaBucket,
    List<String> extensions = const [],
  }) async {
    final prefix = _normalizeFolder(folder);
    if (prefix == null) {
      throw ArgumentError('لا يمكن حذف جذر الحاوية — حدّد مجلدًا فرعيًا.');
    }

    final wanted = extensions
        .map((e) => e.toLowerCase().replaceFirst('.', ''))
        .where((e) => e.isNotEmpty)
        .toList();

    final paths = <String>[];
    const pageSize = 100;
    var offset = 0;

    // الخدمة تعيد 100 عنصر كحد أقصى لكل طلب — نُكرّر حتى نستهلك المجلد.
    while (true) {
      final page = await _client.storage.from(bucket).list(
            path: prefix,
            searchOptions: SearchOptions(
              limit: pageSize,
              offset: offset,
              sortBy: const SortBy(column: 'name', order: 'asc'),
            ),
          );
      final files = page.where((e) => e.id != null).toList();

      for (final f in files) {
        if (wanted.isEmpty ||
            wanted.any((e) => f.name.toLowerCase().endsWith('.$e'))) {
          paths.add('$prefix/${f.name}');
        }
      }

      if (page.length < pageSize) break;
      offset += pageSize;
    }

    if (paths.isNotEmpty) await delete(paths: paths, bucket: bucket);
  }

  // =====================================================
  // مُحوّل روابط الصور المصغّرة (Supabase Image Transform)
  // =====================================================

  /// رابط صورة مصغّرة بعرض [width] بكسل — يوفّر استهلاك البيانات.
  String thumbnailUrl(
    String path, {
    int width = 400,
    String bucket = SupabaseConfig.mediaBucket,
  }) {
    final base = publicUrl(path, bucket: bucket);
    return '$base?width=$width&quality=75&resize=contain';
  }

  // =====================================================
  // داخلي
  // =====================================================

  Future<String> _upload({
    required Uint8List bytes,
    required String fileName,
    required String folder,
    required String bucket,
    required bool upsert,
    List<String>? allowedExts,
  }) async {
    if (!isReady) {
      throw StateError(
        'Supabase غير مُهيّأ — املأ projectUrl في '
        'lib/core/config/supabase_config.dart ثم أعد التشغيل.',
      );
    }

    if (bytes.isEmpty) {
      throw ArgumentError('الملف فارغ — لا يمكن رفع بايتات صفرية.');
    }

    if (bytes.length > SupabaseConfig.maxUploadBytes) {
      throw ArgumentError(
        'حجم الملف ${(bytes.length / (1024 * 1024)).toStringAsFixed(1)} '
        'م.ب يتجاوز الحد الأقصى '
        '${SupabaseConfig.maxUploadBytes ~/ (1024 * 1024)} م.ب.',
      );
    }

    final ext = _extensionOf(fileName);
    if (allowedExts != null && ext != null && !allowedExts.contains(ext)) {
      throw ArgumentError('نوع الملف .$ext غير مسموح — المسموح: '
          '${allowedExts.join('، ')}');
    }

    final safeName = _sanitizeName(fileName, ext);
    final requestedFolder = folder
        .split('/')
        .where((segment) =>
            segment.isNotEmpty && segment != '.' && segment != '..')
        .toList();
    if (requestedFolder.length >= 2 &&
        requestedFolder[0] == 'admin' &&
        requestedFolder[1] == 'assets') {
      requestedFolder.removeRange(0, 2);
    }
    final path = <String>[
      ...SupabaseConfig.mediaRootFolder.split('/'),
      ...requestedFolder,
      safeName,
    ].join('/');

    try {
      await _client.storage.from(bucket).uploadBinary(
            path,
            bytes,
            fileOptions: FileOptions(
              upsert: upsert,
              contentType: _mimeOf(ext),
            ),
          );
    } on StorageException catch (e) {
      debugPrint('❌ SUPABASE رفع فاشل ($path): ${e.message}');
      rethrow;
    }

    final url = publicUrl(path, bucket: bucket);
    debugPrint('⬆️ SUPABASE: رُفع $path (${bytes.length} بايت)');
    return url;
  }

  static String? _extensionOf(String name) {
    final i = name.lastIndexOf('.');
    if (i < 0 || i == name.length - 1) return null;
    return name.substring(i + 1).toLowerCase();
  }

  /// اسم ملف نظيف: أحرف لاتينية/أرقام وشرطات فقط + طابع زمني لتفادي التصادم.
  static String _sanitizeName(String name, String? ext) {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final base = name
        .replaceAll(RegExp(r'\.[^.]+$'), '')
        .replaceAll(RegExp(r'[^\w؀-ۿ-]+'), '-')
        .replaceAll(RegExp(r'-+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');
    final safeBase = base.isEmpty ? 'file' : base;
    return ext == null ? '${safeBase}_$stamp' : '${safeBase}_$stamp.$ext';
  }

  static String _mimeOf(String? ext) {
    switch (ext) {
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      case 'gif':
        return 'image/gif';
      case 'svg':
        return 'image/svg+xml';
      case 'pdf':
        return 'application/pdf';
      case 'zip':
        return 'application/zip';
      case 'doc':
        return 'application/msword';
      case 'docx':
        return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
      case 'xls':
        return 'application/vnd.ms-excel';
      case 'xlsx':
        return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
      default:
        return 'application/octet-stream';
    }
  }
}

/// نتيجة رفع مُفصّلة.
class UploadResult {
  const UploadResult({required this.url, required this.sizeBytes});

  final String url;
  final int sizeBytes;

  double get sizeMb => sizeBytes / (1024 * 1024);

  @override
  String toString() => 'UploadResult(${url.hashCode}, $sizeBytes bytes)';
}
