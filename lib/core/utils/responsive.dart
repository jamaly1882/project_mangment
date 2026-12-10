import 'package:flutter/material.dart';

// ============================================================
// أدوات الاستجابة (Responsive)
// ============================================================
//
// تُوحّد قرار «كم عمود؟ كم حشوة؟ كم عرض نافذة؟» بين كل
// صفحات الإدخال وصفحات العرض حتى تعمل الواجهة نفسها بشكل
// ملائم على الكمبيوتر (الشاشات العريضة) وعلى الأندرويد
// (الشاشات الضيقة) دون تعديل كل صفحة على حدة.
// ============================================================

class Responsive {
  Responsive._();

  /// أقل من هذا العرض = هاتف.
  static const double mobile = 600;

  /// من هذا العرض فأعلى = شاشة عريضة (كمبيوتر / لوح).
  static const double wide = 900;

  /// أقصى عرض لمحتوى الصفحة على الشاشات العريضة،
  /// حتى لا تمتد الحقول والبطاقات إلى أطراف الشاشة الكبيرة.
  static const double maxContentWidth = 1200;

  // --------------------------------------------------------
  // قراءة الحجم
  // --------------------------------------------------------

  static double widthOf(BuildContext context) =>
      MediaQuery.sizeOf(context).width;

  static double heightOf(BuildContext context) =>
      MediaQuery.sizeOf(context).height;

  // --------------------------------------------------------
  // الحالات
  // --------------------------------------------------------

  /// true على الهواتف (أندرويد).
  static bool isMobile(BuildContext context) =>
      widthOf(context) < mobile;

  /// true على الشاشات العريضة (كمبيوتر).
  static bool isWide(BuildContext context) =>
      widthOf(context) >= wide;

  /// مرادف [isWide] للتسمية المعتادة.
  static bool isDesktop(BuildContext context) =>
      isWide(context);

  // --------------------------------------------------------
  // الحشوات
  // --------------------------------------------------------

  /// حشوة الصفحات: أضيق على الهاتف لزيادة مساحة المحتوى.
  static EdgeInsetsGeometry pagePadding(
    BuildContext context,
  ) =>
      isMobile(context)
          ? const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 14,
            )
          : const EdgeInsets.all(20);

  // --------------------------------------------------------
  // نوافذ الحوار
  // --------------------------------------------------------

  /// عرض محتوى نافذة حوار: القيمة المفضلة [preferred]
  /// مع عدم تجاوز عرض الشاشة ناقص هامش آمن، حتى لا
  /// تُضغط الحقول داخل الحوار على الهاتف.
  static double dialogWidth(
    BuildContext context, {
    double preferred = 600,
  }) {
    final double available = widthOf(context) - 32;
    if (available <= 0) return preferred;
    return preferred > available ? available : preferred;
  }

  // --------------------------------------------------------
  // الأعمدة
  // --------------------------------------------------------

  /// عدد الأعمدة المناسب لعرض عناصر عرضها الأدنى
  /// [minItemWidth] داخل عرض متاح [availableWidth].
  static int columnsFor(
    double availableWidth, {
    double minItemWidth = 250,
    double spacing = 16,
    int maxColumns = 4,
  }) {
    if (!availableWidth.isFinite || availableWidth <= 0) {
      return 1;
    }
    int columns =
        ((availableWidth + spacing) /
                (minItemWidth + spacing))
            .floor();
    if (columns < 1) columns = 1;
    if (columns > maxColumns) columns = maxColumns;
    return columns;
  }
}
