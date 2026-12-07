import '../utils/costs.dart';

// ============================================================
// حالة أسعار التكاليف كما تظهر لبقية الصفحات
// ============================================================
//
// مدير التكلفة والإنتاج هو الجهة الوحيدة التي تعدّل الأسعار، وكل حفظ
// أو نشر يختم وثيقة البند بالحقول:
//   • priceUpdatedBy       — من حدّث الأسعار.
//   • priceUpdatedAt       — وقت التحديث (Timestamp).
//   • priceUpdatedCount    — عدد الأسطر التي تغيّر سعرها.
//   • priceUpdatedItemName — اسم البند وقت التحديث.
//
// صفحة المشرف تقرأ هذه الحقول للقراءة فقط، فتظهر له حالة الأسعار
// (محدّثة / لا) وتاريخ آخر تحديث، ويعرف أن تكلفته محسوبة على
// الأسعار المعتمدة، وأن أي تحديث جديد يصل تلقائيًا إلى بنده.
//
// الكائن هنا نقي (بلا Firestore) ليُختبر بسهولة.

/// حالة أسعار بند واحد.
class PriceUpdateInfo {
  const PriceUpdateInfo({
    this.updatedBy = '',
    this.updatedAt,
    this.changedCount = 0,
    this.itemName = '',
  });

  /// معرّف من حدّث الأسعار (مدير التكلفة والإنتاج).
  final String updatedBy;

  /// وقت آخر تحديث للأسعار.
  final DateTime? updatedAt;

  /// عدد الأسطر التي تغيّر سعرها في آخر تحديث.
  final int changedCount;

  /// اسم البند وقت التحديث.
  final String itemName;

  /// هل حدّث مدير التكلفة والإنتاج أسعار هذا البند؟
  bool get hasUpdate => updatedAt != null;

  /// هل الأسعار المطبّقة أحدث من [date]؟
  bool isNewerThan(DateTime? date) {
    if (date == null) return hasUpdate;
    if (updatedAt == null) return false;
    return updatedAt!.isAfter(date);
  }

  /// يقرأ الحالة من وثيقة بند أو تفاصيل بند.
  ///
  /// يقبل [DateTime] و[Timestamp] (يُستخرج وقتها عبر `toDate`).
  factory PriceUpdateInfo.fromData(Map<String, dynamic>? data) {
    if (data == null) return const PriceUpdateInfo();

    return PriceUpdateInfo(
      updatedBy: (data['priceUpdatedBy'] ?? '').toString().trim(),
      updatedAt: parseTimestamp(data['priceUpdatedAt']),
      changedCount: _intOf(data['priceUpdatedCount']),
      itemName: (data['priceUpdatedItemName'] ?? '').toString().trim(),
    );
  }

  /// نص جاهز للعرض، مثل: «آخر تحديث للأسعار: 07/12/2026».
  String get label {
    if (updatedAt == null) return 'أسعار التكاليف لم تُعتمد بعد';

    final date = updatedAt!;
    final text = 'آخر تحديث للأسعار: '
        '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/${date.year}';

    return changedCount > 0 ? '$text ($changedCount سعرًا)' : text;
  }

  /// نص مختصر لحالة السعر في جدول الأسطر.
  String get tableNote => tableNoteFor(this);

  /// ملاحظة تُعرض أسفل جدول الأسطر في صفحات المشرف (سعر للقراءة فقط).
  static String tableNoteFor(PriceUpdateInfo? info) {
    if (info == null || !info.hasUpdate) {
      return 'السعر من مدير التكلفة والإنتاج — للقراءة فقط. '
          'لم يُسجَّل تحديث للأسعار بعد.';
    }

    return 'السعر من مدير التكلفة والإنتاج — للقراءة فقط. ${info.label}.';
  }

  static int _intOf(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) {
      final parsed = int.tryParse(value.trim());
      if (parsed != null) return parsed;
    }
    return 0;
  }
}

/// يحوّل قيمة تاريخية من Firestore إلى [DateTime] دون استيراد
/// حزمة Firestore (Timestamp يكفي استدعاء `toDate` عليه).
DateTime? parseTimestamp(dynamic value) {
  if (value == null) return null;
  if (value is DateTime) return value;

  try {
    final dynamic converted = value.toDate();
    if (converted is DateTime) return converted;
  } catch (_) {
    // ليست Timestamp.
  }

  if (value is String) return DateTime.tryParse(value);
  if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);

  return null;
}

/// إجمالي ما تغيّر من أسعار في مشروع كامل (لعرضه في لوحة مدير
/// التكلفة والإنتاج وللمشرف).
class PriceUpdateSummary {
  const PriceUpdateSummary({
    required this.itemsWithPrices,
    required this.itemsCount,
    this.lastUpdatedAt,
    this.changedLines = 0,
    this.staleItems = 0,
  });

  /// عدد البنود التي لها أسعار معتمدة.
  final int itemsWithPrices;

  /// عدد بنود المشروع كلها.
  final int itemsCount;

  /// آخر تحديث لأسعار المشروع.
  final DateTime? lastUpdatedAt;

  /// مجموع الأسطر التي تغيّر سعرها في آخر تحديثات البنود.
  final int changedLines;

  /// بنود مرّ عليها أكثر من [staleDays] بلا تحديث أسعار.
  final int staleItems;

  static const int staleDays = 30;

  /// هل الأسعار محدّثة الآن؟
  bool get isFresh {
    if (lastUpdatedAt == null) return false;
    return DateTime.now().difference(lastUpdatedAt!).inDays < staleDays;
  }

  /// نص الحالة: «2 بند بأسعار معتمدة من 3».
  String get itemsLabel => '$itemsWithPrices بند بأسعار معتمدة من $itemsCount';

  /// يبني الملخص من وثائق بنود المشروع.
  factory PriceUpdateSummary.fromItems(
    Iterable<Map<String, dynamic>> items,
  ) {
    var withPrices = 0;
    var count = 0;
    var changed = 0;
    var stale = 0;
    DateTime? last;

    for (final item in items) {
      count++;

      final info = PriceUpdateInfo.fromData(item);
      final hasCost = ProjectCosts.totalOf(item) > 0;

      if (info.hasUpdate || hasCost) withPrices++;

      changed += info.changedCount;

      if (info.updatedAt != null) {
        if (last == null || info.updatedAt!.isAfter(last)) {
          last = info.updatedAt;
        }

        final age = DateTime.now().difference(info.updatedAt!).inDays;
        if (age > staleDays) stale++;
      } else if (hasCost) {
        // أسعار قديمة سبقت إضافة الحقول: تُعدّ بلا تاريخ ومرشحة للمراجعة.
        stale++;
      }
    }

    return PriceUpdateSummary(
      itemsWithPrices: withPrices,
      itemsCount: count,
      lastUpdatedAt: last,
      changedLines: changed,
      staleItems: stale,
    );
  }
}
