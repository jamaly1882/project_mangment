import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/utils/costs.dart';
import '../../core/utils/hijri_date.dart';
import '../../core/utils/supervisor_daily_report.dart';

/// بناء «نموذج التقرير اليومي» مباشرةً من بيانات المشروع لحظيًا — بلا حاجة
/// لحفظ تقرير في `daily_site_reports` أولاً.
///
/// الغرض: حين يختار مشرف المشروع مشروعه من شاشة «التقرير اليومي» يُعرض له
/// النموذج كاملًا (الغلاف، جدول الكميات ونسب الإنجاز، الأعمال التفصيلية،
/// العمالة والمعدات والمواد والمحروقات، الصور) قبل الحفظ، ثم يحفظه إن أراد.
///
/// يبني هذا الملف:
/// 1) غلاف التقرير (اليوم/التاريخ/الموافق/العدد + المشروع + الشعار + التوقيعات).
/// 2) البيانات المحسوبة من البنود وحركة التنفيذ (سابق/حالي/نسبة الإنجاز).
/// 3) بيانات الإدخال اليدوي التي يكتبها المشرف في النموذج.
class DailyReportDraft {
  DailyReportDraft({
    required this.projectId,
    required this.projectName,
    required this.district,
    required this.governorate,
    required this.contractValue,
    required this.contractDuration,
    required this.reportNumber,
    required this.date,
    required this.engineerName,
    required this.sectorOfficer,
    required this.notes,
    required this.workDescription,
    required this.boqRows,
    required this.workers,
    required this.equipment,
    required this.materials,
    required this.fuel,
    required this.photoUrls,
    this.supervisorCostSnapshot = const <String, dynamic>{},
  });

  final String projectId;
  final String projectName;
  final String district;
  final String governorate;
  final double contractValue;
  final double contractDuration;
  final int reportNumber;
  final DateTime date;
  final String engineerName;
  final String sectorOfficer;
  final String notes;
  final String workDescription;
  final List<DailyReportBoqRow> boqRows;
  final List<DailyReportWorker> workers;
  final List<DailyReportEquipment> equipment;
  final List<DailyReportMaterial> materials;
  final List<DailyReportFuel> fuel;
  final List<String> photoUrls;

  /// لقطة التكاليف الفعلية التي سجلها المشرف لهذا المشروع ويوم التقرير.
  final Map<String, dynamic> supervisorCostSnapshot;

  /// اليوم بالعربية (الجمعة…).
  String get weekday => HijriDate.weekdayName(date);

  /// التاريخ الميلادي بصيغة 2026/12/11.
  String get dateText => formatDate(date);

  /// الموافق الهجري (أم القرى).
  String get hijriText => HijriDate.formatDate(date);

  /// إجمالي قيمة الأعمال المنجزة في المشروع.
  double get totalValue =>
      boqRows.fold(0, (sum, row) => sum + row.totalValue);

  /// إجمالي قيمة المنفذ حاليًا (حركة يوم التقرير).
  double get todayValue =>
      boqRows.fold(0, (sum, row) => sum + row.currentValue);

  /// إجمالي الكميات التراكمية المنفذة.
  double get totalQuantity =>
      boqRows.fold(0, (sum, row) => sum + row.totalQuantity);

  /// إجمالي الكميات التعاقدية.
  double get contractQuantity =>
      boqRows.fold(0, (sum, row) => sum + row.contractQuantity);

  /// نسبة الإنجاز التراكمية بالقيمة.
  double get achievementByValue =>
      contractValue > 0 ? totalValue / contractValue : 0;

  /// نسبة الإنجاز اليومية بالقيمة.
  double get todayAchievementByValue =>
      contractValue > 0 ? todayValue / contractValue : 0;

  /// نسبة الإنجاز بالكميات.
  double get achievementByQuantity =>
      contractQuantity > 0 ? totalQuantity / contractQuantity : 0;

  /// عدد العمالة.
  int get laborCount =>
      _resourceCount('laborCount') ?? workers.where((w) => w.present).length;

  /// عدد السائقين.
  int get driversCount =>
      _resourceCount('driversCount') ??
      workers.where((w) => w.present && w.profession.contains('سائق')).length;

  /// المعدات التي تم العمل بها.
  int get activeEquipmentCount =>
      _resourceCount('activeEquipmentCount') ??
      equipment.where((e) => e.present).length;

  /// الكادر المشرف.
  int get supervisorsCount =>
      _resourceCount('supervisorsCount') ?? workers
      .where((w) =>
          w.present &&
          (w.profession.contains('مشرف') ||
              w.profession.contains('مهندس') ||
              w.profession.contains('ضابط') ||
              w.profession.contains('مدير')))
      .length;

  /// مهندس مساح.
  int get surveyorsCount =>
      _resourceCount('surveyorsCount') ??
      workers.where((w) => w.present && w.profession.contains('مساح')).length;

  int? _resourceCount(String key) {
    final resources = supervisorCostSnapshot['supervisorResources'];
    return resources is Map ? (resources[key] as num?)?.toInt() : null;
  }

  /// تاريخ بصيغة 2026/12/11.
  static String formatDate(DateTime value) {
    final month = value.month.toString().padLeft(2, '0');
    final day = value.day.toString().padLeft(2, '0');
    return '${value.year}/$month/$day';
  }

  // ============================================================
  // التحميل من Firestore
  // ============================================================

  /// يبني مسودة التقرير لمشروع [projectId] بتاريخ [date].
  ///
  /// [draft] يحمل ما كتبه المشرف في النموذج الآن (الأعمال، العمالة،
  /// المعدات، المواد، المحروقات، التوقيعات) حتى يظهر التقرير مطابقًا
  /// لما يُدخل فعليًا لحظة العرض.
  static Future<DailyReportDraft> load({
    required String projectId,
    required DateTime date,
    Map<String, dynamic> draft = const <String, dynamic>{},
  }) async {
    final db = FirebaseFirestore.instance;
    final dayStart = DateTime(date.year, date.month, date.day);
    final dayEnd = dayStart.add(const Duration(days: 1));

    // 1) بيانات المشروع.
    Map<String, dynamic> project = <String, dynamic>{};
    try {
      final doc = await db.collection('projects').doc(projectId).get();
      project = doc.data() ?? <String, dynamic>{};
    } catch (_) {
      // نكمل بالبيانات المتاحة.
    }

    // 2) البنود وحركة التنفيذ.
    var items = <QueryDocumentSnapshot<Map<String, dynamic>>>[];
    var executions = <Map<String, dynamic>>[];
    try {
      final itemsSnapshot = await db
          .collection('items')
          .where('projectId', isEqualTo: projectId)
          .get();
      items = itemsSnapshot.docs;
      final execSnapshot = await db
          .collection('item_executions')
          .where('projectId', isEqualTo: projectId)
          .get();
      executions = execSnapshot.docs.map((d) => d.data()).toList();
    } catch (_) {
      // نكمل بما توفر.
    }
    items = [...items]..sort(_compareItems);

    final previous = <String, double>{};
    final current = <String, double>{};
    for (final execution in executions) {
      final itemId = (execution['itemId'] ?? '').toString().trim();
      if (itemId.isEmpty) continue;
      final at = _dateOf(execution['createdAt']);
      final quantity = ProjectCosts.nonNegative(execution['executedQuantity']);
      if (at == null || at.isBefore(dayStart)) {
        previous[itemId] = (previous[itemId] ?? 0) + quantity;
      } else if (at.isBefore(dayEnd)) {
        current[itemId] = (current[itemId] ?? 0) + quantity;
      }
    }

    final boqRows = <DailyReportBoqRow>[];
    for (var i = 0; i < items.length; i++) {
      final item = items[i].data();
      final itemId = items[i].id;
      var prev = previous[itemId] ?? 0;
      final cur = current[itemId] ?? 0;
      if (!previous.containsKey(itemId) && !current.containsKey(itemId)) {
        prev = ProjectCosts.nonNegative(item['executedQuantity']);
      }
      boqRows.add(DailyReportBoqRow(
        number: i + 1,
        itemId: itemId,
        description: _itemName(item),
        unit: _text(item['unit'], fallback: '—'),
        unitPrice: _unitPrice(item),
        contractQuantity: ProjectCosts.nonNegative(item['contractQuantity']),
        previousQuantity: prev,
        currentQuantity: cur,
        notes: _text(item['notes'] ?? item['notesText']),
      ));
    }

    // 3) التكاليف الفعلية المسجلة من المشرف، وهي مصدر بيان التكلفة في التقرير.
    // نستخدم نفس المحمّل الذي يستخدمه حفظ التقرير لتطابق المعاينة مع النسخة النهائية.
    final supervisorCostSnapshot = await loadSupervisorDailyReportSnapshot(
      firestore: db,
      projectId: projectId,
      reportDate: dayStart,
    );

    // 4) العدد: تسلسل التقرير ضمن تقارير المشروع حتى يوم التقرير.
    var reportNumber = 1;
    try {
      final reports = await db
          .collection('daily_site_reports')
          .where('projectId', isEqualTo: projectId)
          .get();
      var earlier = 0;
      for (final doc in reports.docs) {
        final at = _dateOf(doc.data()['reportDate']);
        if (at == null || at.isBefore(dayStart)) earlier++;
      }
      reportNumber = earlier + 1;
    } catch (_) {
      reportNumber = 1;
    }

    // 4) صور المشروع لهذا اليوم.
    final gallery = <String>[];
    try {
      final photos = await db
          .collection('daily_project_photos')
          .where('projectId', isEqualTo: projectId)
          .get();
      for (final doc in photos.docs) {
        final data = doc.data();
        final at = _dateOf(data['reportDate']) ?? _dateOf(data['createdAt']);
        if (at == null || at.isBefore(dayStart) || !at.isBefore(dayEnd)) {
          continue;
        }
        final url = _text(data['photoUrl']);
        if (url.isNotEmpty) gallery.add(url);
      }
    } catch (_) {
      // لا صور لهذا اليوم.
    }

    // 5) إن لم يُدخل المشرف شيئًا بعد، نبدأ من آخر تقرير محفوظ للمشروع
    //    (نفس العمالة والمعدات والمواد) ليعدّله بدل إعادة كتابته.
    final draftRows = <String, dynamic>{...draft};
    if (!_hasRows(draftRows)) {
      try {
        final saved = await db
            .collection('daily_site_reports')
            .where('projectId', isEqualTo: projectId)
            .get();
        Map<String, dynamic>? latest;
        DateTime? latestDate;
        for (final doc in saved.docs) {
          final at = _dateOf(doc.data()['reportDate']);
          if (at == null) continue;
          if (!at.isBefore(dayStart)) continue;
          if (latestDate == null || at.isAfter(latestDate)) {
            latestDate = at;
            latest = doc.data();
          }
        }
        if (latest != null) {
          draftRows['workers'] = latest['workers'];
          draftRows['equipment'] = latest['equipment'];
          draftRows['materials'] = latest['materials'];
          draftRows['fuel'] = latest['fuel'];
          draftRows['engineerName'] = latest['engineerName'];
          draftRows['sectorOfficer'] = latest['sectorOfficer'];
        }
      } catch (_) {
        // لا تقرير سابق: نبدأ فارغًا.
      }
    }

    draftRows.addAll(withSupervisorResources(supervisorCostSnapshot));

    // 6) ما كتبه المشرف في النموذج الآن.
    final workers = <DailyReportWorker>[
      for (final row in _rows(draftRows['workers']))
        if (_text(row['name']).isNotEmpty)
          DailyReportWorker(
            name: _text(row['name']),
            profession: _text(row['detail'], fallback: '—'),
            equipment: _text(row['equipment'], fallback: '—'),
            hours: _text(row['amount'], fallback: '—'),
            present: row['present'] != false,
          ),
    ];

    final equipment = <DailyReportEquipment>[
      for (final row in _rows(draftRows['equipment']))
        if (_text(row['name']).isNotEmpty)
          DailyReportEquipment(
            code: _text(row['code']),
            name: _text(row['name']),
            detail: _text(row['detail'], fallback: '—'),
            hours: _text(row['amount'], fallback: '—'),
            currentDiesel: ProjectCosts.nonNegative(row['currentDiesel']),
            cumulativeDiesel:
                ProjectCosts.nonNegative(row['cumulativeDiesel']),
            status: _text(row['status'], fallback: 'تعمل'),
            present: row['present'] != false,
          ),
    ];

    final materials = <DailyReportMaterial>[
      for (final row in _rows(draftRows['materials']))
        if (_text(row['name']).isNotEmpty)
          DailyReportMaterial(
            name: _text(row['name']),
            unit: _text(row['detail'], fallback: '—'),
            supplied: ProjectCosts.nonNegative(row['supplied']),
            daily: ProjectCosts.nonNegative(row['amount']),
            previous: ProjectCosts.nonNegative(row['previousExpense']),
            cumulative: row['cumulativeExpense'] == null
                ? ProjectCosts.nonNegative(row['previousExpense']) +
                    ProjectCosts.nonNegative(row['amount'])
                : ProjectCosts.nonNegative(row['cumulativeExpense']),
            remaining: row['remaining'] == null
                ? ProjectCosts.nonNegative(row['supplied']) -
                    (ProjectCosts.nonNegative(row['previousExpense']) +
                        ProjectCosts.nonNegative(row['amount']))
                : ProjectCosts.nonNegative(row['remaining']),
          ),
    ];

    final fuel = <DailyReportFuel>[
      for (final row in _rows(draftRows['fuel']))
        if (_text(row['name']).isNotEmpty)
          DailyReportFuel(
            equipment: _text(row['name']),
            previous: ProjectCosts.nonNegative(row['previous']),
            current: ProjectCosts.nonNegative(row['current']),
          ),
    ];

    final photos = <String>{
      for (final url in (draftRows['photoUrls'] as List<dynamic>? ?? const []))
        if (_text(url).isNotEmpty) _text(url),
      ...gallery,
    }.toList();

    return DailyReportDraft(
      projectId: projectId,
      projectName: _text(
        project['name'] ?? project['projectName'],
        fallback: 'مشروع بدون اسم',
      ),
      district: _text(project['districtName']),
      governorate: _text(project['governorateName'], fallback: 'صنعاء'),
      contractValue: ProjectCosts.nonNegative(project['contractValue']) > 0
          ? ProjectCosts.nonNegative(project['contractValue'])
          : (ProjectCosts.nonNegative(project['boqGrandTotal']) > 0
              ? ProjectCosts.nonNegative(project['boqGrandTotal'])
              : ProjectCosts.nonNegative(project['boqTotal'])),
      contractDuration: ProjectCosts.nonNegative(project['duration']),
      reportNumber: reportNumber,
      date: dayStart,
      engineerName: _text(supervisorCostSnapshot['engineerName'], fallback: '—'),
      sectorOfficer: _text(draftRows['sectorOfficer'], fallback: '—'),
      notes: _text(draftRows['notes']),
      workDescription: _text(draftRows['workDescription']),
      boqRows: boqRows,
      workers: workers,
      equipment: equipment,
      materials: materials,
      fuel: fuel,
      photoUrls: photos,
      supervisorCostSnapshot: supervisorCostSnapshot,
    );
  }

  // ============================================================
  // أدوات داخلية
  // ============================================================

  /// هل يحمل النموذج أي صفوف أدخلها المشرف؟
  static bool _hasRows(Map<String, dynamic> draft) {
    for (final key in const <String>[
      'workers',
      'equipment',
      'materials',
      'fuel',
    ]) {
      if (_rows(draft[key]).isNotEmpty) return true;
    }
    return false;
  }

  static List<Map<String, dynamic>> _rows(dynamic value) {
    if (value is! List) return const <Map<String, dynamic>>[];
    return <Map<String, dynamic>>[
      for (final row in value)
        if (row is Map) Map<String, dynamic>.from(row),
    ];
  }

  static String _text(dynamic value, {String fallback = ''}) {
    final text = (value ?? '').toString().trim();
    return text.isEmpty ? fallback : text;
  }

  static DateTime? _dateOf(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value.trim());
    return null;
  }

  static String _itemName(Map<String, dynamic> item) {
    final name = _text(item['name'] ?? item['typeName']);
    return name.isEmpty ? 'بند بدون اسم' : name;
  }

  /// سعر الوحدة: السعر المخزن ثم سعر جدول الكميات ثم تكلفة التحليل ثم السعر السابق.
  static double _unitPrice(Map<String, dynamic> item) {
    final direct = ProjectCosts.nonNegative(item['unitPrice']);
    if (direct > 0) return direct;
    final boqPrice = ProjectCosts.nonNegative(item['boqUnitPrice']);
    if (boqPrice > 0) return boqPrice;
    final analysis = ProjectCosts.totalUnitCost(item);
    if (analysis > 0) return analysis;
    return ProjectCosts.nonNegative(item['previousPrice']);
  }

  /// ترتيب البنود حسب الكود ثم تاريخ الإنشاء.
  static int _compareItems(
    QueryDocumentSnapshot<Map<String, dynamic>> a,
    QueryDocumentSnapshot<Map<String, dynamic>> b,
  ) {
    final ac = _text(a.data()['code']);
    final bc = _text(b.data()['code']);
    if (ac.isNotEmpty || bc.isNotEmpty) {
      final an = int.tryParse(ac);
      final bn = int.tryParse(bc);
      if (an != null && bn != null) return an.compareTo(bn);
      final byCode = ac.compareTo(bc);
      if (byCode != 0) return byCode;
    }
    final ad = _dateOf(a.data()['createdAt']) ?? DateTime(2000);
    final bd = _dateOf(b.data()['createdAt']) ?? DateTime(2000);
    return ad.compareTo(bd);
  }
}

/// صف بند في جدول «أولاً» بكل أعمدة النموذج الاثني عشر.
class DailyReportBoqRow {
  const DailyReportBoqRow({
    required this.number,
    this.itemId = '',
    required this.description,
    required this.unit,
    required this.unitPrice,
    required this.contractQuantity,
    required this.previousQuantity,
    required this.currentQuantity,
    required this.notes,
  });

  final int number;
  final String itemId;
  final String description;
  final String unit;
  final double unitPrice;
  final double contractQuantity;
  final double previousQuantity;
  final double currentQuantity;
  final String notes;

  double get totalQuantity => previousQuantity + currentQuantity;
  double get currentValue => unitPrice * currentQuantity;
  double get totalValue => unitPrice * totalQuantity;
  double get achievement =>
      contractQuantity > 0 ? totalQuantity / contractQuantity : 0;
}

class DailyReportWorker {
  const DailyReportWorker({
    required this.name,
    required this.profession,
    required this.equipment,
    required this.hours,
    this.present = true,
  });

  final String name;
  final String profession;
  final String equipment;
  final String hours;
  final bool present;
}

class DailyReportEquipment {
  const DailyReportEquipment({
    required this.code,
    required this.name,
    required this.detail,
    required this.hours,
    required this.currentDiesel,
    required this.cumulativeDiesel,
    required this.status,
    this.present = true,
  });

  final String code;
  final String name;
  final String detail;
  final String hours;
  final double currentDiesel;
  final double cumulativeDiesel;
  final String status;
  final bool present;
}

class DailyReportMaterial {
  const DailyReportMaterial({
    required this.name,
    required this.unit,
    required this.supplied,
    required this.daily,
    required this.previous,
    required this.cumulative,
    required this.remaining,
  });

  final String name;
  final String unit;
  final double supplied;
  final double daily;
  final double previous;
  final double cumulative;
  final double remaining;
}

class DailyReportFuel {
  const DailyReportFuel({
    required this.equipment,
    required this.previous,
    required this.current,
  });

  final String equipment;
  final double previous;
  final double current;

  double get cumulative => previous + current;
}
