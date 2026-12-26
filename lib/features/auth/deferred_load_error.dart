import 'dart:async';

/// رسالة موحّدة عند فشل تحميل جزء من التطبيق (نشر جديد أثناء فتح الصفحة).
const String deferredLoadMessage =
    'تعذر تحميل شاشة الحساب. أعد تحميل الصفحة (إعادة تحميل المتصفح) '
    'ثم سجّل الدخول من جديد.';

/// يعرف فشل تحميل مكتبة deferred حتى في نسخة release التي قد تغلّف الخطأ
/// داخل Exception بدل DeferredLoadException مباشرة.
bool isDeferredLoadFailure(Object error) {
  if (error is DeferredLoadException) {
    return true;
  }

  final String message = error.toString();
  return message.contains('DeferredLoadException') ||
      message.contains('dart2jsRetry') ||
      (message.contains('part ') && message.contains('not loaded'));
}
