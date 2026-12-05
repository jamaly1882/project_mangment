/// إعدادات مشروع Supabase — تخزين الملفات والصور.
///
/// الجذر: Supabase Dashboard ← Project Settings ← API
///
/// لتفعيل التخزين:
/// 1. أنشئ Storage Bucket باسم `media` (Public أو Private حسب حاجتك).
/// 2. الصق رابط مشروعك أدناه (Project URL).
library;

class SupabaseConfig {
  const SupabaseConfig._();

  // =====================================================
  // بيانات المشروع — عدّلها مرة واحدة هنا
  // =====================================================

  /// رابط مشروع Supabase، مثل: `https://abcdefgh.supabase.co`
  ///
  /// تجده في: Supabase Dashboard ← Project Settings ← API ← Project URL
  static const String projectUrl = 'https://YOUR-PROJECT.supabase.co';

  /// المفتاح العام (anon publishable) — آمن للتضمين في التطبيق.
  static const String publishableKey =
      'sb_publishable_Zxpk7boXZxjzLsiExlI9AA_a47QbRNS';

  // =====================================================
  // أسماء الـ Buckets (حدّدها في Supabase → Storage)
  // =====================================================

  /// الحاوية الافتراضية للصور والملفات العامة.
  static const String mediaBucket = 'media';

  /// حاوية الصور الشخصية (الصور الشخصية للمستخدمين... إلخ).
  static const String avatarsBucket = 'avatars';

  // =====================================================
  // حدود الرفع
  // =====================================================

  /// أقصى حجم للملف المرفوع (20 ميجابايت).
  static const int maxUploadBytes = 20 * 1024 * 1024;

  /// هل تم لصق رابط المشروع فعلاً؟
  static bool get isConfigured => !projectUrl.contains('YOUR-PROJECT');
}
