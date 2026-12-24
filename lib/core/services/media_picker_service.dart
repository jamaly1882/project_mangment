import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';

import '../config/supabase_config.dart';
import '../utils/file_read.dart';
import 'supabase_storage_service.dart';

// =====================================================
// مُساعد اختيار ورفع الصور والملفات — جاهز للاستخدام
// =====================================================
//
// مثال في أي صفحة:
//
//   final url = await MediaPickerService.instance.pickAndUploadImage(
//     folder: 'projects/${project.id}',
//   );
//   if (url != null) {
//     // احفظ الرابط في Firestore أو اعرضه
//   }
//
// رفع ملف (PDF مثلاً):
//
//   final url = await MediaPickerService.instance.pickAndUploadFile(
//     folder: 'invoices',
//     allowedExtensions: ['pdf'],
//   );

class MediaPickerService {
  MediaPickerService._();

  static MediaPickerService get instance => _instance;
  static final MediaPickerService _instance = MediaPickerService._();

  final ImagePicker _picker = ImagePicker();

  // =====================================================
  // الصور
  // =====================================================

  /// اختيار صورة من الكاميرا أو المعرض ثم رفعها فورًا.
  ///
  /// يعيد رابط الصورة، أو `null` إذا ألغى المستخدم الاختيار.
  Future<String?> pickAndUploadImage({
    ImageSource source = ImageSource.gallery,
    required String folder,
    String bucket = SupabaseConfig.mediaBucket,
    bool upsert = false,
  }) async {
    final UploadResult? result = await pickAndUploadImageDetailed(
      source: source,
      folder: folder,
      bucket: bucket,
      upsert: upsert,
    );
    return result?.url;
  }

  /// اختيار صورة + إرجاع [UploadResult] (الرابط والحجم).
  Future<UploadResult?> pickAndUploadImageDetailed({
    ImageSource source = ImageSource.gallery,
    required String folder,
    String bucket = SupabaseConfig.mediaBucket,
    bool upsert = false,
  }) async {
    final XFile? picked = await _picker.pickImage(
      source: source,
      maxWidth: 2048,
      maxHeight: 2048,
      imageQuality: 85,
    );
    if (picked == null) return null;

    final bytes = await picked.readAsBytes();
    return SupabaseStorageService.instance.uploadImageDetailed(
      bytes: bytes,
      fileName: picked.name,
      folder: folder,
      bucket: bucket,
      upsert: upsert,
    );
  }

  // =====================================================
  // الملفات
  // =====================================================

  /// اختيار ملف من الجهاز ثم رفعه.
  ///
  /// يعيد رابط الملف، أو `null` إذا ألغى المستخدم.
  /// [allowedExtensions] مثل: `['pdf', 'xlsx']` لتصفية النوع.
  Future<String?> pickAndUploadFile({
    required String folder,
    String bucket = SupabaseConfig.mediaBucket,
    List<String>? allowedExtensions,
  }) async {
    final PickedFileBytes? picked =
        await pickFileBytes(allowedExtensions: allowedExtensions);
    if (picked == null) return null;

    return SupabaseStorageService.instance.uploadFile(
      bytes: picked.data,
      fileName: picked.name,
      folder: folder,
      bucket: bucket,
    );
  }

  /// اختيار ملف دون رفع — يعيد البايتات والاسم.
  Future<PickedFileBytes?> pickFileBytes({
    List<String>? allowedExtensions,
  }) async {
    final FilePickerResult? result = await FilePicker.platform.pickFiles(
      allowMultiple: false,
      withData: true,
      type: allowedExtensions == null || allowedExtensions.isEmpty
          ? FileType.any
          : FileType.custom,
      allowedExtensions: allowedExtensions,
    );
    if (result == null || result.files.isEmpty) return null;

    final file = result.files.single;
    Uint8List? bytes = file.bytes;
    if (bytes == null && file.path != null && file.path!.trim().isNotEmpty) {
      bytes = await readLocalFileBytes(file.path!);
    }
    if (bytes == null) return null;

    return PickedFileBytes(name: file.name, data: bytes);
  }
}

/// ناتج اختيار ملف (بايتات + اسم).
class PickedFileBytes {
  const PickedFileBytes({required this.name, required this.data});

  final String name;
  final Uint8List data;
}
