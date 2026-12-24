import 'package:cloud_firestore/cloud_firestore.dart';

import 'costs.dart';
import 'hijri_date.dart';

// ============================================================
// ملخص «كم صرف / كم أنجز» لشاشة المشرف الرئيسي — بنموذج التقرير اليومي
// ============================================================
//
// الشاشة تعرض نفس بنية «التقرير الفني اليومي» (docs/التقرير-اليومي.md)
// لكن لكل المشاريع معًا:
//
//   الغلاف      : بيانات الوحدة واليوم والتاريخ والموافق والعدد.
//   كم صرف      : حركة الصرف اليوم، والرصيد التراكمي، والمقارنة بالمخطط،
//                 وتفصيل الأقسام الستة، ومصادر الصرف المستقلة.
//   كم أنجز     : الكميات المنفذة اليوم والتراكمية ونسب الإنجاز،
//                 والكوادر والمعدات والمواد والمحروقات من التقرير اليومي.
//   المشاريع    : ملخص الصرف والإنجاز لكل مشروع.
//
// هذا الملف حسابي فقط (بلا واجهة) حتى يُختبر، والواجهة تقرأ البيانات من
// Firestore وتبني [AdminDailySummary] ثم تعرضه أو تطبعه.
//
// قواعد الأرقام تتبع اتفاقية التطبيق نفسها:
// - الصرف التراكمي = فعلي البنود (items) + التكاليف المحملة الفعلية،
//   وحركة اليوم = item_cost_changes(kind: supervisor). سندات الصرف
//   والديزل والصيانة مصادر مستقلة تُعرض للمقارنة ولا تُجمع معها.
// - الإنجاز يعتمد على الكميات، فلا تُجمع وحدات مختلفة في رقم واحد:
//   النسبة تُحسب (منفذ ÷ تعاقدي) بعد جمع الكميات المتماثلة الوحدة.
// - أثر تعديل الأسعار (kind: price) ليس صرفًا جديدًا ولا إنجازًا.

/// نوع تقرير المشرف الرئيسي: الصرف وحده، الإنجاز وحده، أو كلاهما.
///
/// يعيش في طبقة الحساب (لا في صفحة الواجهة) لأن الصفحة وملف PDF
/// والاختبارات كلها تحتاجه، فيتجنب الاعتماد الدائري.
enum AdminTotalsReportKind { both, spend, progress }

/// صف بند واحد في ملخص الإنجاز.
class AdminSummaryItemRow {
  const AdminSummaryItemRow({
    required this.number,
    required this.itemId,
    required this.projectId,
    required this.projectCode,
    required this.projectName,
    required this.name,
    required this.unit,
    required this.unitPrice,
    required this.contractQuantity,
    required this.previousQuantity,
    required this.currentQuantity,
    required this.actualCost,
    required this.dailyChange,
  });

  final int number;
  final String itemId;
  final String projectId;
  final String projectCode;
  final String projectName;
  final String name;
  final String unit;
  final double unitPrice;
  final double contractQuantity;

  /// المنفذ سابقًا (كل ما قبل يوم التقرير).
  final double previousQuantity;

  /// المنفذ حاليًا (في يوم التقرير).
  final double currentQuantity;

  /// إجمالي التكلفة الفعلية المسجلة على البند (تراكمي).
  final double actualCost;

  /// صافي حركة تكلفة المشرف على البند في يوم التقرير (قد تكون سالبة).
  final double dailyChange;

  /// الكمية التراكمية المنفذة.
  double get totalQuantity => previousQuantity + currentQuantity;

  /// نسبة الإنجاز بالكمية.
  double get achievement =>
      contractQuantity > 0 ? totalQuantity / contractQuantity : 0;

  /// قيمة المنفذ حاليًا حسب سعر العقد.
  double get currentValue => unitPrice * currentQuantity;
}

/// ملخص مشروع واحد.
class AdminSummaryProject {
  const AdminSummaryProject({
    required this.projectId,
    required this.code,
    required this.name,
    required this.contractValue,
    required this.items,
  });

  final String projectId;
  final String code;
  final String name;
  final double contractValue;
  final List<AdminSummaryItemRow> items;

  double get itemsActual =>
      items.fold<double>(0, (sum, row) => sum + row.actualCost);

  double get dailyChange =>
      items.fold<double>(0, (sum, row) => sum + row.dailyChange);

  double get dailyValue =>
      items.fold<double>(0, (sum, row) => sum + row.currentValue);

  double get contractExecutedValue => items.fold<double>(
        0,
        (sum, row) => sum + row.unitPrice * row.totalQuantity,
      );

  /// الكميات التعاقدية والمنفذة لكل وحدة متماثلة.
  Map<String, List<double>> get quantitiesByUnit {
    final result = <String, List<double>>{};
    for (final row in items) {
      final unit = row.unit.trim().isEmpty ? '—' : row.unit.trim();
      final values = result.putIfAbsent(unit, () => <double>[0, 0]);
      values[0] += row.contractQuantity;
      values[1] += row.totalQuantity;
    }
    return result;
  }

  double get achievementByQuantity {
    var contract = 0.0;
    var executed = 0.0;
    for (final values in quantitiesByUnit.values) {
      contract += values[0];
      executed += values[1];
    }
    return contract > 0 ? executed / contract : 0;
  }

  double get achievementByValue {
    if (contractValue > 0) return contractExecutedValue / contractValue;
    final planned = items.fold<double>(
      0,
      (sum, row) => sum + row.unitPrice * row.contractQuantity,
    );
    return planned > 0 ? contractExecutedValue / planned : 0;
  }

  int get completedItems => items
      .where((row) =>
          row.contractQuantity > 0 &&
          row.totalQuantity >= row.contractQuantity - 0.0001)
      .length;
}

/// مصدر صرف مستقل: يُعرض ولا يُجمع مع المصادر الأخرى.
class AdminSummarySource {
  const AdminSummarySource({
    required this.label,
    required this.dailyAmount,
    required this.cumulativeAmount,
    required this.note,
  });

  final String label;
  final double dailyAmount;
  final double cumulativeAmount;
  final String note;
}

/// صف الأقسام الستة في تفصيل الصرف.
class AdminSummaryCategory {
  const AdminSummaryCategory({
    required this.label,
    required this.actual,
    required this.planned,
  });

  final String label;
  final double actual;
  final double planned;
}

/// صف كادر أو معدة أو مادة مسجل في التقرير اليومي.
class AdminSummaryResourceRow {
  const AdminSummaryResourceRow({
    required this.label,
    required this.detail,
    required this.value,
  });

  final String label;
  final String detail;
  final String value;
}

/// صف «الأعمال التفصيلية المنفذة».
class AdminSummaryWorkRow {
  const AdminSummaryWorkRow({
    required this.itemNumber,
    required this.description,
  });

  final String itemNumber;
  final String description;
}

/// ملخص شاشة المشرف الرئيسي كاملًا.
class AdminDailySummary {
  const AdminDailySummary({
    required this.date,
    required this.generatedAt,
    required this.governorate,
    required this.projects,
    required this.sources,
    required this.categories,
    required this.priceChange,
    required this.laborCount,
    required this.driversCount,
    required this.supervisorsCount,
    required this.surveyorsCount,
    required this.activeEquipmentCount,
    required this.reportCount,
    this.earlierReportCount = 0,
    this.dayReportNumber = 0,
    required this.dailyWorkRows,
    required this.workers,
    required this.equipment,
    required this.fuel,
    required this.materials,
    required this.notes,
  });

  final DateTime date;
  final DateTime generatedAt;
  final String governorate;

  /// المشاريع بعد التصفية، مرتبة بالكود ثم الاسم.
  final List<AdminSummaryProject> projects;

  /// مصادر الصرف المستقلة (سندات، ديزل وصيانة).
  final List<AdminSummarySource> sources;

  /// تفصيل فعلي البنود على الأقسام الستة مع المخطط للمقارنة.
  final List<AdminSummaryCategory> categories;

  /// أثر تعديل الأسعار في يوم التقرير (ليس صرفًا جديدًا).
  final double priceChange;

  final int laborCount;
  final int driversCount;
  final int supervisorsCount;
  final int surveyorsCount;
  final int activeEquipmentCount;

  /// عدد تقارير الموقع المحفوظة في يوم التقرير.
  final int reportCount;

  /// عدد مستندات تقارير الموقع المحفوظة قبل يوم التقرير (لأجل «العدد»).
  final int earlierReportCount;

  /// أعلى رقم تقرير محفوظ في يوم التقرير نفسه (حقل `reportNumber`)؛
  /// صفر = لم تُسجل أرقام فيُحسب العدد من عدد التقارير.
  final int dayReportNumber;

  /// الأعمال المنفذة اليوم (تُطبع في عمودين).
  final List<AdminSummaryWorkRow> dailyWorkRows;

  final List<AdminSummaryResourceRow> workers;
  final List<AdminSummaryResourceRow> equipment;
  final List<AdminSummaryResourceRow> fuel;
  final List<AdminSummaryResourceRow> materials;

  final String notes;

  String get weekday => HijriDate.weekdayName(date);
  String get dateText => AdminDailySummary.formatDate(date);
  String get hijriText => HijriDate.formatDate(date);
  int get reportNumber {
    if (dayReportNumber > 0) return dayReportNumber;
    final sequence = earlierReportCount + reportCount;
    return sequence > 0 ? sequence : 1;
  }

  List<AdminSummaryItemRow> get allItems =>
      <AdminSummaryItemRow>[for (final project in projects) ...project.items];

  /// صافي حركة تكلفة المشرف اليوم (كل المشاريع).
  double get dailySpend =>
      projects.fold<double>(0, (sum, project) => sum + project.dailyChange);

  /// فعلي البنود التراكمي (كل المشاريع).
  double get itemsActualTotal =>
      projects.fold<double>(0, (sum, project) => sum + project.itemsActual);

  /// قيمة المنفذ اليوم حسب أسعار العقد.
  double get dailyValueTotal =>
      projects.fold<double>(0, (sum, project) => sum + project.dailyValue);

  /// إجمالي قيمة العقد.
  double get contractValueTotal =>
      projects.fold<double>(0, (sum, project) => sum + project.contractValue);

  /// قيمة الأعمال المنفذة حسب أسعار العقد (تراكمي).
  double get executedValueTotal => projects.fold<double>(
        0,
        (sum, project) => sum + project.contractExecutedValue,
      );

  /// المخطط التقديري للبنود (كل المشاريع).
  double get plannedTotal =>
      categories.fold<double>(0, (sum, category) => sum + category.planned);

  /// نسبة الصرف من المخطط (فعلي البنود ÷ المخطط).
  double get spendAgainstPlanned =>
      plannedTotal > 0 ? itemsActualTotal / plannedTotal : 0;

  /// الكميات التعاقدية والمنفذة لكل وحدة متماثلة على مستوى كل المشاريع.
  Map<String, List<double>> get quantitiesByUnit {
    final result = <String, List<double>>{};
    for (final project in projects) {
      for (final entry in project.quantitiesByUnit.entries) {
        final values = result.putIfAbsent(entry.key, () => <double>[0, 0]);
        values[0] += entry.value[0];
        values[1] += entry.value[1];
      }
    }
    return result;
  }

  /// نسبة الإنجاز بالكميات (الوحدات المتماثلة فقط).
  double get achievementByQuantity {
    var contract = 0.0;
    var executed = 0.0;
    for (final values in quantitiesByUnit.values) {
      contract += values[0];
      executed += values[1];
    }
    return contract > 0 ? executed / contract : 0;
  }

  /// نسبة الإنجاز بالكميات حسب كل وحدة (لأن الجمع بين الوحدات مضلّل).
  Map<String, double> get achievementByUnit => <String, double>{
        for (final entry in quantitiesByUnit.entries)
          entry.key: entry.value[0] > 0 ? entry.value[1] / entry.value[0] : 0,
      };

  int get totalItems => allItems.length;

  int get completedItems =>
      projects.fold<int>(0, (sum, project) => sum + project.completedItems);

  /// ملخص الصرف وحده: تقرير «كم صرف» المستقل.
  ///
  /// لا يحمل أي بيانات إنجاز (العمالة والمعدات والمواد والأعمال) حتى
  /// لا يظهر في تقرير الصرف ما لا يخصه. المشاريع تبقى كاملة لأن جدول
  /// حركة الصرف اليومية يُبنى منها.
  AdminDailySummary spendOnly() => AdminDailySummary(
        date: date,
        generatedAt: generatedAt,
        governorate: governorate,
        projects: projects,
        sources: sources,
        categories: categories,
        priceChange: priceChange,
        laborCount: 0,
        driversCount: 0,
        supervisorsCount: 0,
        surveyorsCount: 0,
        activeEquipmentCount: 0,
        reportCount: 0,
        earlierReportCount: earlierReportCount,
        dayReportNumber: dayReportNumber,
        dailyWorkRows: const <AdminSummaryWorkRow>[],
        workers: const <AdminSummaryResourceRow>[],
        equipment: const <AdminSummaryResourceRow>[],
        fuel: const <AdminSummaryResourceRow>[],
        materials: const <AdminSummaryResourceRow>[],
        notes: '',
      );

  /// ملخص الإنجاز وحده: تقرير «كم أنجز» المستقل.
  ///
  /// يحتفظ بالعمالة والمعدات والمواد والأعمال لأنها شواهد الإنجاز،
  /// ويُصفّر كل ما يخص الصرف (الحركة والأقسام والمصادر وأثر الأسعار)
  /// حتى لا تتكرر جداول الصرف في تقرير الإنجاز.
  AdminDailySummary progressOnly() => AdminDailySummary(
        date: date,
        generatedAt: generatedAt,
        governorate: governorate,
        projects: projects,
        sources: const <AdminSummarySource>[],
        categories: const <AdminSummaryCategory>[],
        priceChange: 0,
        laborCount: laborCount,
        driversCount: driversCount,
        supervisorsCount: supervisorsCount,
        surveyorsCount: surveyorsCount,
        activeEquipmentCount: activeEquipmentCount,
        reportCount: reportCount,
        earlierReportCount: earlierReportCount,
        dayReportNumber: dayReportNumber,
        dailyWorkRows: dailyWorkRows,
        workers: workers,
        equipment: equipment,
        fuel: fuel,
        materials: materials,
        notes: notes,
      );

  /// تاريخ بصيغة 2026/12/11.
  static String formatDate(DateTime value) {
    final month = value.month.toString().padLeft(2, '0');
    final day = value.day.toString().padLeft(2, '0');
    return '${value.year}/$month/$day';
  }
}

/// بناء الملخص من بيانات Firestore الخام (خرائط فقط).
class AdminDailySummaryBuilder {
  AdminDailySummaryBuilder._();

  /// يبني الملخص.
  ///
  /// [projectDocs]: وثائق `projects`.
  /// [itemDocs]: وثائق `items`.
  /// [executions]: وثائق `item_executions` (لتقسيم الكمية سابقًا/حاليًا).
  /// [costChanges]: وثائق `item_cost_changes`.
  /// [vouchers]: وثائق `vouchers`.
  /// [dieselLogs]: وثائق `diesel_consumption_logs`.
  /// [maintenanceLogs]: وثائق `maintenance_logs`.
  /// [siteReports]: تقارير `daily_site_reports`.
  /// [projectIds]: التصفية بمشاريع محددة (فارغة = كل المشاريع).
  static AdminDailySummary build({
    required DateTime date,
    required DateTime generatedAt,
    String governorate = '',
    required List<Map<String, dynamic>> projectDocs,
    required List<Map<String, dynamic>> itemDocs,
    List<Map<String, dynamic>> executions = const <Map<String, dynamic>>[],
    List<Map<String, dynamic>> costChanges = const <Map<String, dynamic>>[],
    List<Map<String, dynamic>> vouchers = const <Map<String, dynamic>>[],
    List<Map<String, dynamic>> dieselLogs = const <Map<String, dynamic>>[],
    List<Map<String, dynamic>> maintenanceLogs =
        const <Map<String, dynamic>>[],
    List<Map<String, dynamic>> siteReports = const <Map<String, dynamic>>[],
    Set<String> projectIds = const <String>{},
  }) {
    final dayStart = DateTime(date.year, date.month, date.day);
    final dayEnd = dayStart.add(const Duration(days: 1));

    bool inRange(dynamic value) {
      final at = _localDateOf(value);
      return at != null && !at.isBefore(dayStart) && at.isBefore(dayEnd);
    }

    bool allowedProject(String projectId) =>
        projectIds.isEmpty || projectIds.contains(projectId);

    // حركة تكاليف اليوم: صافي تسجيل المشرف (kind = supervisor) لكل بند،
    // وأثر تعديل الأسعار (kind = price) في صف منفصل لا يُحتسب صرفًا.
    final changeByItem = <String, double>{};
    var priceChange = 0.0;
    for (final change in costChanges) {
      final kind = _text(change['kind']);
      if (kind != 'supervisor' && kind != 'price') continue;
      if (!inRange(change['createdAt'])) continue;
      if (!allowedProject(_text(change['projectId']))) continue;
      if (kind == 'price') {
        priceChange += ProjectCosts.toDouble(change['amount']);
        continue;
      }
      final itemId = _text(change['itemId']);
      if (itemId.isEmpty) continue;
      changeByItem[itemId] =
          (changeByItem[itemId] ?? 0) + ProjectCosts.toDouble(change['amount']);
    }

    // كميات التنفيذ: سابقة (قبل اليوم) وحالية (في اليوم).
    final previousByItem = <String, double>{};
    final currentByItem = <String, double>{};
    for (final execution in executions) {
      final itemId = _text(execution['itemId']);
      if (itemId.isEmpty || !allowedProject(_text(execution['projectId']))) {
        continue;
      }
      final at = _localDateOf(execution['createdAt']);
      final quantity = ProjectCosts.nonNegative(execution['executedQuantity']);
      if (at == null || at.isBefore(dayStart)) {
        previousByItem[itemId] = (previousByItem[itemId] ?? 0) + quantity;
      } else if (at.isBefore(dayEnd)) {
        currentByItem[itemId] = (currentByItem[itemId] ?? 0) + quantity;
      }
    }

    // تقارير اليوم فقط (للكوادر والمواد والمحروقات والأعمال الحرة).
    final todayReports = siteReports.where((report) {
      if (!allowedProject(_text(report['projectId']))) return false;
      final at = _localDateOf(report['reportDate'] ?? report['createdAt']);
      return at != null && !at.isBefore(dayStart) && at.isBefore(dayEnd);
    }).toList();

    final projects = <AdminSummaryProject>[];
    var number = 1;
    for (final project in projectDocs) {
      final projectId = _text(project['id'] ?? project['projectId']);
      if (projectId.isEmpty || !allowedProject(projectId)) continue;
      final code = _text(project['code']);
      final name = _text(project['name'], fallback: 'مشروع بدون اسم');

      final rows = <AdminSummaryItemRow>[];
      for (final item in itemDocs) {
        if (_text(item['projectId']) != projectId) continue;
        final itemId = _text(item['id'] ?? item['itemId']);
        final storedExecuted =
            ProjectCosts.nonNegative(item['executedQuantity']);
        final hasExecutions = previousByItem.containsKey(itemId) ||
            currentByItem.containsKey(itemId);
        rows.add(AdminSummaryItemRow(
          number: number,
          itemId: itemId,
          projectId: projectId,
          projectCode: code,
          projectName: name,
          name: _text(
            item['itemDefinitionName'] ?? item['name'] ?? item['typeName'],
            fallback: 'بند بدون اسم',
          ),
          unit: _text(item['unit'], fallback: '—'),
          unitPrice: unitPriceOf(item),
          contractQuantity: ProjectCosts.nonNegative(item['contractQuantity']),
          // بند بلا حركات تنفيذ مسجلة: الكمية المخزنة تُحسب سابقًا، كما في
          // نموذج التقرير اليومي (daily_report_template_data).
          previousQuantity: hasExecutions
              ? (previousByItem[itemId] ?? 0)
              : storedExecuted,
          currentQuantity: currentByItem[itemId] ?? 0,
          actualCost: ProjectCosts.actualTotalOf(item),
          dailyChange: changeByItem[itemId] ?? 0,
        ));
        number++;
      }

      projects.add(AdminSummaryProject(
        projectId: projectId,
        code: code,
        name: name,
        contractValue: ProjectCosts.nonNegative(project['contractValue']),
        items: rows,
      ));
    }
    projects.sort((a, b) {
      final byCode = a.code.compareTo(b.code);
      return byCode != 0 ? byCode : a.name.compareTo(b.name);
    });
    // إعادة ترقيم البنود تسلسليًا بعد الترتيب.
    final ordered = <AdminSummaryProject>[];
    var sequence = 1;
    for (final project in projects) {
      ordered.add(AdminSummaryProject(
        projectId: project.projectId,
        code: project.code,
        name: project.name,
        contractValue: project.contractValue,
        items: <AdminSummaryItemRow>[
          for (final row in project.items)
            AdminSummaryItemRow(
              number: sequence++,
              itemId: row.itemId,
              projectId: row.projectId,
              projectCode: row.projectCode,
              projectName: row.projectName,
              name: row.name,
              unit: row.unit,
              unitPrice: row.unitPrice,
              contractQuantity: row.contractQuantity,
              previousQuantity: row.previousQuantity,
              currentQuantity: row.currentQuantity,
              actualCost: row.actualCost,
              dailyChange: row.dailyChange,
            ),
        ],
      ));
    }

    // تفصيل الأقسام الستة: فعلي ومخطط لكل بند في المشاريع المعروضة.
    final actualByCategory = <String, double>{
      for (final category in ProjectCosts.categories) category.key: 0,
    };
    final plannedByCategory = <String, double>{
      for (final category in ProjectCosts.categories) category.key: 0,
    };
    final shownProjectIds = ordered.map((project) => project.projectId).toSet();
    for (final item in itemDocs) {
      if (!shownProjectIds.contains(_text(item['projectId']))) continue;
      final actual = ProjectCosts.actualBreakdownOf(item);
      final planned = ProjectCosts.breakdownOf(item);
      for (final category in ProjectCosts.categories) {
        actualByCategory[category.key] =
            (actualByCategory[category.key] ?? 0) + (actual[category.key] ?? 0);
        plannedByCategory[category.key] =
            (plannedByCategory[category.key] ?? 0) + (planned[category.key] ?? 0);
      }
    }
    final categories = <AdminSummaryCategory>[
      for (final category in ProjectCosts.categories)
        AdminSummaryCategory(
          label: category.label,
          actual: actualByCategory[category.key] ?? 0,
          planned: plannedByCategory[category.key] ?? 0,
        ),
    ];

    bool inShownProject(dynamic raw) {
      final projectId = _text(raw);
      return projectId.isEmpty || shownProjectIds.contains(projectId);
    }

    final dayVouchers = vouchers.where((voucher) {
      if (_text(voucher['kind']) != 'payment') return false;
      if (!inShownProject(voucher['projectId'])) return false;
      return inRange(voucher['date'] ?? voucher['createdAt']);
    }).toList();
    final allPayments = vouchers.where((voucher) {
      if (_text(voucher['kind']) != 'payment') return false;
      return inShownProject(voucher['projectId']);
    }).toList();

    final dayDiesel = dieselLogs
        .where((log) =>
            inShownProject(log['projectId']) &&
            inRange(log['date'] ?? log['createdAt']))
        .fold<double>(
          0,
          (sum, log) =>
              sum + ProjectCosts.nonNegative(log['totalCost'] ?? log['cost']),
        );
    final allDiesel = dieselLogs
        .where((log) => inShownProject(log['projectId']))
        .fold<double>(
          0,
          (sum, log) =>
              sum + ProjectCosts.nonNegative(log['totalCost'] ?? log['cost']),
        );
    final dayMaintenance = maintenanceLogs
        .where((log) =>
            inShownProject(log['projectId']) &&
            inRange(log['date'] ?? log['createdAt']))
        .fold<double>(
          0,
          (sum, log) => sum + ProjectCosts.nonNegative(log['cost']),
        );
    final allMaintenance = maintenanceLogs
        .where((log) => inShownProject(log['projectId']))
        .fold<double>(
          0,
          (sum, log) => sum + ProjectCosts.nonNegative(log['cost']),
        );

    // عدد تقارير الموقع المحفوظة قبل يوم التقرير (لتسلسل «العدد»)،
    // وأعلى رقم تقرير محفوظ في اليوم نفسه إن وُجد.
    var earlierReportCount = 0;
    var dayReportNumber = 0;
    for (final report in siteReports) {
      if (!allowedProject(_text(report['projectId']))) continue;
      final at = _localDateOf(report['reportDate'] ?? report['createdAt']);
      if (at == null) continue;
      if (at.isBefore(dayStart)) {
        earlierReportCount++;
        continue;
      }
      if (!at.isBefore(dayEnd)) continue;
      final number = ProjectCosts.toDouble(report['reportNumber']).round();
      if (number > dayReportNumber) dayReportNumber = number;
    }

    // الكوادر والمعدات والمواد من تقارير اليوم المحفوظة.
    final workers = <AdminSummaryResourceRow>[];
    final equipment = <AdminSummaryResourceRow>[];
    final fuel = <AdminSummaryResourceRow>[];
    final materials = <AdminSummaryResourceRow>[];
    final seen = <String>{};
    for (final report in todayReports) {
      final projectName = _text(report['projectName'], fallback: 'مشروع');
      for (final row in _rows(report['workers'])) {
        final name = _text(row['name']);
        if (name.isEmpty || !seen.add('w|$projectName|$name')) continue;
        workers.add(AdminSummaryResourceRow(
          label: name,
          detail: _text(row['detail'], fallback: '—'),
          value: '${_text(row['amount'], fallback: '0')} ساعة',
        ));
      }
      for (final row in _rows(report['equipment'])) {
        final name = _text(row['name']);
        if (name.isEmpty || !seen.add('e|$projectName|$name')) continue;
        equipment.add(AdminSummaryResourceRow(
          label: name,
          detail: _text(row['detail'], fallback: '—'),
          value: '${_text(row['amount'], fallback: '0')} ساعة',
        ));
      }
      for (final row in _rows(report['fuel'])) {
        final name = _text(row['name']);
        if (name.isEmpty || !seen.add('f|$projectName|$name')) continue;
        fuel.add(AdminSummaryResourceRow(
          label: name,
          detail: 'السابقة: '
              '${ProjectCosts.formatNumber(ProjectCosts.nonNegative(row['previous']))}'
              ' لتر',
          value: 'الحالية: '
              '${ProjectCosts.formatNumber(ProjectCosts.nonNegative(row['current']))}'
              ' لتر',
        ));
      }
      for (final row in _rows(report['materials'])) {
        final name = _text(row['name']);
        final unit = _text(row['detail'], fallback: '—');
        if (name.isEmpty || !seen.add('m|$projectName|$name|$unit')) continue;
        final daily = ProjectCosts.nonNegative(row['amount']);
        final remaining = ProjectCosts.nonNegative(row['remaining']);
        materials.add(AdminSummaryResourceRow(
          label: name,
          detail: '$unit — مستهلك يومي ${ProjectCosts.formatNumber(daily)}',
          value: 'المتبقي ${ProjectCosts.formatNumber(remaining)}',
        ));
      }
    }

    // الأعمال المنفذة اليوم: بنود لها كمية أو تكلفة اليوم + أعمال النماذج.
    final dailyWork = <AdminSummaryWorkRow>[];
    final seenWork = <String>{};
    for (final project in ordered) {
      for (final row in project.items) {
        if (row.currentQuantity <= 0 && row.dailyChange.abs() <= 0.005) {
          continue;
        }
        final label = '${row.name} — ${project.name}';
        if (!seenWork.add(label)) continue;
        dailyWork.add(AdminSummaryWorkRow(
          itemNumber: '${row.number}',
          description: label,
        ));
      }
    }
    for (final report in todayReports) {
      final projectName = _text(report['projectName']);
      for (final line in _text(report['workDescription']).split('\n')) {
        final description = line.trim();
        if (description.isEmpty) continue;
        final label =
            projectName.isEmpty ? description : '$description — $projectName';
        if (!seenWork.add(label)) continue;
        dailyWork.add(AdminSummaryWorkRow(itemNumber: '—', description: label));
      }
    }

    int countWorkers(bool Function(String profession) test) => workers
        .where((row) => test(row.detail))
        .length;

    final notes = todayReports
        .map((report) => _text(report['notes']))
        .where((value) => value.isNotEmpty)
        .toSet()
        .join('\n');

    return AdminDailySummary(
      date: dayStart,
      generatedAt: generatedAt,
      governorate: governorate.trim(),
      projects: ordered,
      sources: <AdminSummarySource>[
        AdminSummarySource(
          label: 'صرف الديزل والصيانة',
          dailyAmount: dayDiesel + dayMaintenance,
          cumulativeAmount: allDiesel + allMaintenance,
          note: 'من إدارة الحركة والورشة — مصدر منفصل للمقارنة.',
        ),
        AdminSummarySource(
          label: 'سندات الصرف المالية',
          dailyAmount: dayVouchers.fold<double>(
            0,
            (sum, voucher) =>
                sum + ProjectCosts.nonNegative(voucher['amount']),
          ),
          cumulativeAmount: allPayments.fold<double>(
            0,
            (sum, voucher) =>
                sum + ProjectCosts.nonNegative(voucher['amount']),
          ),
          note: 'من إدارة الحسابات — لا تُجمع مع تكاليف البنود لتفادي الازدواج.',
        ),
      ],
      categories: categories,
      priceChange: priceChange,
      laborCount: countWorkers((profession) => true),
      driversCount: countWorkers((profession) => profession.contains('سائق')),
      supervisorsCount: countWorkers(
        (profession) => <String>['مشرف', 'مهندس', 'ضابط', 'مدير']
            .any(profession.contains),
      ),
      surveyorsCount: countWorkers((profession) => profession.contains('مساح')),
      // المعدات التي سُجلت لها ساعات عمل في تقرير اليوم.
      activeEquipmentCount: equipment
          .where((row) => _numberIn(row.value) > 0)
          .length,
      reportCount: todayReports.length,
      earlierReportCount: earlierReportCount,
      dayReportNumber: dayReportNumber,
      dailyWorkRows: dailyWork,
      workers: workers,
      equipment: equipment,
      fuel: fuel,
      materials: materials,
      notes: notes,
    );
  }

  /// سعر وحدة البند: السعر المخزن، ثم سعر جدول الكميات، ثم تكلفة التحليل، ثم السعر السابق.
  static double unitPriceOf(Map<String, dynamic> item) {
    final direct = ProjectCosts.nonNegative(item['unitPrice']);
    if (direct > 0) return direct;
    final boqPrice = ProjectCosts.nonNegative(item['boqUnitPrice']);
    if (boqPrice > 0) return boqPrice;
    final analysis = ProjectCosts.totalUnitCost(item);
    if (analysis > 0) return analysis;
    return ProjectCosts.nonNegative(item['previousPrice']);
  }

  static DateTime? _localDateOf(dynamic value) {
    final date = _dateOf(value);
    if (date == null) return null;
    return date.isUtc ? date.toLocal() : date;
  }

  static DateTime? _dateOf(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value.trim());
    return null;
  }

  /// أول عدد في نص عربي مثل «6 ساعة» أو «الحالية: 40 لتر».
  static double _numberIn(String text) {
    final match = RegExp(r'-?\d+(?:\.\d+)?').firstMatch(text);
    return match == null ? 0 : (double.tryParse(match.group(0)!) ?? 0);
  }

  static List<Map<String, dynamic>> _rows(dynamic value) => value is List
      ? <Map<String, dynamic>>[
          for (final row in value)
            if (row is Map) Map<String, dynamic>.from(row),
        ]
      : const <Map<String, dynamic>>[];

  static String _text(dynamic value, {String fallback = ''}) {
    final text = (value ?? '').toString().trim();
    return text.isEmpty ? fallback : text;
  }
}
