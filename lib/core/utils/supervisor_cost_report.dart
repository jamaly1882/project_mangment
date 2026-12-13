import 'package:cloud_firestore/cloud_firestore.dart';

import 'cost_lines.dart';
import 'costs.dart';

/// ملخص تكاليف البنود الفعلية وحركتها، مستقل عن السندات المالية.
class SupervisorCostReport {
  SupervisorCostReport({
    required this.actual,
    required this.categories,
    required this.supervisorChange,
    required this.priceChange,
  });

  final double actual;
  final Map<String, double> categories;
  final double supervisorChange;
  final double priceChange;

  /// يقرأ ختم الوقت من Firestore أو DateTime أو نص ISO.
  static DateTime? dateOf(dynamic raw) {
    if (raw is Timestamp) return raw.toDate();
    if (raw is DateTime) return raw;
    if (raw is String) return DateTime.tryParse(raw.trim());
    return null;
  }

  static SupervisorCostReport calculate({
    required Iterable<Map<String, dynamic>> items,
    required Iterable<Map<String, dynamic>> changes,
    String? projectId,
    DateTime? start,
    DateTime? endExclusive,
  }) {
    bool belongs(Map<String, dynamic> data) =>
        projectId == null || (data['projectId'] ?? '').toString() == projectId;
    final totals = <String, double>{
      for (final c in ProjectCosts.categories) c.key: 0,
    };
    for (final item in items.where(belongs)) {
      final breakdown = ProjectCosts.actualBreakdownOf(item);
      for (final c in ProjectCosts.categories) {
        totals[c.key] = totals[c.key]! + (breakdown[c.key] ?? 0);
      }
    }
    double supervisor = 0;
    double price = 0;
    for (final change in changes.where(belongs)) {
      final date = dateOf(change['createdAt']);
      if (date == null ||
          (start != null && date.isBefore(start)) ||
          (endExclusive != null && !date.isBefore(endExclusive))) {
        continue;
      }
      final amount = ProjectCosts.toDouble(change['amount']);
      if (change['kind'] == 'supervisor') supervisor += amount;
      if (change['kind'] == 'price') price += amount;
    }
    return SupervisorCostReport(
      actual: totals.values.fold(0.0, (a, b) => a + b),
      categories: totals,
      supervisorChange: supervisor,
      priceChange: price,
    );
  }
}

/// ما سجّله مشرف المشروع فعلاً على بند واحد، دون أسطر كتالوج الأسعار الصفرية.
class SupervisorItemCostRecord {
  const SupervisorItemCostRecord({
    required this.itemId,
    required this.name,
    required this.code,
    required this.typeName,
    required this.unit,
    required this.contractQuantity,
    required this.executedQuantity,
    required this.plannedLines,
    required this.equipmentTaxRate,
    required this.recordedLines,
    required this.unitemizedByCategory,
    required this.storedActualTotal,
    required this.supervisorId,
    required this.supervisorName,
    required this.assignedSupervisorName,
    required this.recordedAt,
    required this.hasSupervisorStamp,
    required this.hasUnpricedQuantity,
    required this.dayChange,
    required this.actualSourceName,
  });

  final String itemId;
  final String name;
  final String code;
  final String typeName;
  final String unit;
  final double contractQuantity;
  final double executedQuantity;

  /// مخطط المدير للمقارنة فقط؛ لا يدخل ضمن الفعلي المسجَّل.
  final CostLines plannedLines;

  /// ضريبة المعدات الخاصة بهذا البند (للمخطط فقط).
  final double equipmentTaxRate;

  /// الأسطر الفعلية التي أُدخلت لها كميات أو تكلفة موجبة فقط.
  final CostLines recordedLines;

  /// فرق موجب بين مجاميع قديمة محفوظة ومجموع الأسطر المفصلة (بمفتاح القسم).
  final Map<String, double> unitemizedByCategory;

  /// الإجمالي الفعلي المخزن في الوثيقة المختارة قبل التسوية.
  final double storedActualTotal;

  final String supervisorId;
  final String supervisorName;
  final String assignedSupervisorName;
  final DateTime? recordedAt;

  /// وجود `actualCostsBy` أو `actualCostsUpdatedAt` يدل على حفظ من شاشة المشرف.
  final bool hasSupervisorStamp;

  /// كميات سجّلها المشرف لكن سعرها المعتمد لا يزال صفراً.
  final bool hasUnpricedQuantity;

  /// صافي تغيّر المشرف لهذا البند داخل فترة التقرير (قد يكون سالباً عند التصحيح).
  final double dayChange;

  /// `'items'` أو `'item_details'` — المصدر الذي أُخذت منه التكاليف الفعلية.
  final String actualSourceName;

  double get plannedTotal =>
      plannedLines.grandTotalWithEquipmentTax(equipmentTaxRate);

  double get actualTotal =>
      recordedLines.grandTotal +
      unitemizedByCategory.values.fold<double>(0, (sum, v) => sum + v);

  /// موجب = تجاوز المخطط، سالب = أقل من المخطط.
  double get variance => actualTotal - plannedTotal;

  int get recordedLineCount => recordedLines.lineCount;

  bool get hasRecordedCosts => recordedLineCount > 0 || actualTotal > 0.005;

  bool get hasExecutionWithoutCost => executedQuantity > 0 && !hasRecordedCosts;

  double unitemizedOf(CostLineKind kind) =>
      unitemizedByCategory[kind.categoryKey] ?? 0;

  Map<String, double> get actualByCategory => <String, double>{
        for (final schema in CostLineSchema.ordered)
          schema.categoryKey:
              recordedLines.totalOf(schema.kind) + unitemizedOf(schema.kind),
      };
}

/// تجميع تقارير البنود من واقع ما سجّله مشرف المشروع فقط.
///
/// القواعد:
/// 1) `items/{id}` هو المرجع المشترك، ولا تُستخدم `item_details/{id}` إلا إذا
///    كان ختم حفظها أحدث أو كانت وثيقة البند بلا أي بيانات فعلية. لا يُجمع
///    المستندان معاً لأنهما نسختان للبند نفسه.
/// 2) تُستبعد أسطر جدول التحليل المزروعة بالسعر فقط (كمياتها صفر)، بما فيها
///    العمالة بعدد ١ ومدة ٠ والمعدات بعدد ١ وكمية ٠.
/// 3) الرصيد التراكمي = كميات المشرف بأسعارها المعتمدة الحالية، بينما حركة
///    يوم التقرير تُقرأ من `item_cost_changes(kind: 'supervisor')`، ويُعرض
///    أثر تحديث الأسعار `kind: 'price'` منفصلاً لا كصرف مشرف جديد.
class SupervisorRecordedCosts {
  const SupervisorRecordedCosts({
    required this.items,
    required this.period,
  });

  final List<SupervisorItemCostRecord> items;
  final SupervisorCostReport period;

  List<SupervisorItemCostRecord> get recorded =>
      items.where((record) => record.hasRecordedCosts).toList(growable: false);

  List<SupervisorItemCostRecord> get pending =>
      items.where((record) => !record.hasRecordedCosts).toList(growable: false);

  double get actualTotal =>
      items.fold<double>(0, (sum, record) => sum + record.actualTotal);

  double get plannedTotal =>
      items.fold<double>(0, (sum, record) => sum + record.plannedTotal);

  double get variance => actualTotal - plannedTotal;

  int get recordedLineCount =>
      items.fold<int>(0, (sum, record) => sum + record.recordedLineCount);

  int get unpricedItemCount =>
      items.where((record) => record.hasUnpricedQuantity).length;

  double get supervisorChange => period.supervisorChange;

  double get priceChange => period.priceChange;

  Map<String, double> get actualByCategory {
    final totals = <String, double>{
      for (final c in ProjectCosts.categories) c.key: 0,
    };
    for (final record in items) {
      final breakdown = record.actualByCategory;
      for (final c in ProjectCosts.categories) {
        totals[c.key] = totals[c.key]! + (breakdown[c.key] ?? 0);
      }
    }
    return totals;
  }

  Map<String, double> get plannedByCategory {
    final totals = <String, double>{
      for (final c in ProjectCosts.categories) c.key: 0,
    };
    for (final record in items) {
      for (final schema in CostLineSchema.ordered) {
        totals[schema.categoryKey] = totals[schema.categoryKey]! +
            record.plannedLines.totalOf(
              schema.kind,
              equipmentTaxRate: record.equipmentTaxRate,
            );
      }
    }
    return totals;
  }

  static SupervisorRecordedCosts build({
    required Iterable<Map<String, dynamic>> items,
    Map<String, Map<String, dynamic>> itemDetails = const {},
    Map<String, Map<String, dynamic>> assignments = const {},
    Iterable<Map<String, dynamic>> changes = const [],
    Map<String, String> userNames = const {},
    String? projectId,
    DateTime? start,
    DateTime? endExclusive,
  }) {
    bool belongs(Map<String, dynamic> item) =>
        projectId == null || _str(item['projectId']) == projectId;

    final changeList = changes.toList(growable: false);
    final records = <SupervisorItemCostRecord>[
      for (final item in items.where(belongs))
        forItem(
          item: item,
          itemId: _str(item['id'] ?? item['itemId']),
          details: _detailsFor(item, itemDetails),
          assignment: _detailsFor(item, assignments),
          changes: changeList,
          userNames: userNames,
          projectId: projectId,
          start: start,
          endExclusive: endExclusive,
        ),
    ]..sort((a, b) {
        final byName = a.name.compareTo(b.name);
        return byName != 0 ? byName : a.code.compareTo(b.code);
      });

    return SupervisorRecordedCosts(
      items: records,
      period: SupervisorCostReport.calculate(
        items: items,
        changes: changeList,
        projectId: projectId,
        start: start,
        endExclusive: endExclusive,
      ),
    );
  }

  static SupervisorItemCostRecord forItem({
    required Map<String, dynamic> item,
    String? itemId,
    Map<String, dynamic>? details,
    Map<String, dynamic>? assignment,
    Iterable<Map<String, dynamic>> changes = const [],
    Map<String, String> userNames = const {},
    String? projectId,
    DateTime? start,
    DateTime? endExclusive,
  }) {
    final id = (itemId ?? _str(item['id'] ?? item['itemId'])).trim();
    final unit = _str(item['unit'], fallback: _str(details?['unit']));
    final contractQuantity = ProjectCosts.nonNegative(
      item.containsKey('contractQuantity')
          ? item['contractQuantity']
          : details?['contractQuantity'],
    );
    final executedQuantity = ProjectCosts.nonNegative(
      item.containsKey('executedQuantity')
          ? item['executedQuantity']
          : details?['executedQuantity'],
    );

    // اختيار نسخة الفعلي دون جمع النسختين معاً.
    final itemAt = SupervisorCostReport.dateOf(item[ProjectCosts.actualAtField]);
    final detailsAt =
        SupervisorCostReport.dateOf(details?[ProjectCosts.actualAtField]);
    final bool useDetails;
    if (details == null) {
      useDetails = false;
    } else if (detailsAt != null &&
        (itemAt == null || detailsAt.isAfter(itemAt))) {
      useDetails = true;
    } else {
      useDetails = itemAt == null &&
          !_hasActualContent(item) &&
          _hasActualContent(details);
    }
    final Map<String, dynamic> actualSource =
        useDetails && details != null ? details : item;

    final plannedSource = !_hasPlannedContent(item) &&
            details != null &&
            _hasPlannedContent(details)
        ? details
        : item;
    final plannedLines = CostLines.fromData(
      plannedSource,
      contractQuantity: contractQuantity,
      unit: unit,
    );
    final recordedLines = CostLines.fromData(
      actualSource,
      actual: true,
      contractQuantity: contractQuantity,
      unit: unit,
    ).recordedActualOnly();

    final storedBreakdown = ProjectCosts.actualBreakdownOf(actualSource);
    final unitemized = <String, double>{};
    for (final schema in CostLineSchema.ordered) {
      final stored = storedBreakdown[schema.categoryKey] ?? 0;
      final detailed = recordedLines.totalOf(schema.kind);
      final remainder = stored - detailed;
      if (remainder > 0.01) unitemized[schema.categoryKey] = remainder;
    }

    var hasUnpriced = false;
    for (final schema in CostLineSchema.ordered) {
      for (final line in recordedLines[schema.kind]) {
        if (schema.hasConsumedQuantity(line) && schema.costOf(line) <= 0) {
          hasUnpriced = true;
        }
      }
    }

    final activeAssignment =
        assignment != null && assignment['active'] != false ? assignment : null;
    final assignedId = _firstNonEmpty(<String>[
      _str(activeAssignment?['supervisorId']),
      _str(item['supervisorId']),
      _str(details?['supervisorId']),
      _str(item['driverId']),
      _str(details?['driverId']),
    ]);
    String userLabel(String uid) => _str(userNames[uid]);
    final assignedName = _firstNonEmpty(<String>[
      userLabel(assignedId),
      _str(activeAssignment?['supervisorName']),
      _str(item['supervisorName']),
      _str(details?['supervisorName']),
      'غير مسند',
    ]);

    final recordedBy = _str(actualSource[ProjectCosts.actualByField]);
    final recordedAt =
        SupervisorCostReport.dateOf(actualSource[ProjectCosts.actualAtField]);
    final supervisorId = recordedBy.isNotEmpty ? recordedBy : assignedId;
    final supervisorName = recordedBy.isNotEmpty
        ? _firstNonEmpty(<String>[
            userLabel(recordedBy),
            if (recordedBy == assignedId && assignedName != 'غير مسند')
              assignedName,
            'مشرف المشروع',
          ])
        : assignedName;

    double dayChange = 0;
    if (id.isNotEmpty) {
      for (final change in changes) {
        if (_str(change['itemId']) != id) continue;
        if (projectId != null && _str(change['projectId']) != projectId) {
          continue;
        }
        if (change['kind'] != 'supervisor') continue;
        final date = SupervisorCostReport.dateOf(change['createdAt']);
        if (date == null ||
            (start != null && date.isBefore(start)) ||
            (endExclusive != null && !date.isBefore(endExclusive))) {
          continue;
        }
        dayChange += ProjectCosts.toDouble(change['amount']);
      }
    }

    return SupervisorItemCostRecord(
      itemId: id,
      name: _firstNonEmpty(<String>[
        _str(item['itemDefinitionName']),
        _str(item['name']),
        _str(details?['itemDefinitionName']),
        _str(details?['name']),
        'بند بدون اسم',
      ]),
      code: _str(item['code'], fallback: _str(details?['code'])),
      typeName: _firstNonEmpty(<String>[
        _str(item['typeName']),
        _str(item['itemTypeName']),
        _str(details?['itemTypeName']),
        _str(details?['typeName']),
      ]),
      unit: unit,
      contractQuantity: contractQuantity,
      executedQuantity: executedQuantity,
      plannedLines: plannedLines,
      equipmentTaxRate: ProjectCosts.equipmentTaxRateOf(plannedSource),
      recordedLines: recordedLines,
      unitemizedByCategory: unitemized,
      storedActualTotal: ProjectCosts.actualTotalOf(actualSource),
      supervisorId: supervisorId,
      supervisorName: supervisorName,
      assignedSupervisorName: assignedName,
      recordedAt: recordedAt,
      hasSupervisorStamp: recordedBy.isNotEmpty || recordedAt != null,
      hasUnpricedQuantity: hasUnpriced,
      dayChange: dayChange,
      actualSourceName: useDetails ? 'item_details' : 'items',
    );
  }

  static Map<String, dynamic>? _detailsFor(
    Map<String, dynamic> item,
    Map<String, Map<String, dynamic>> byId,
  ) {
    if (byId.isEmpty) return null;
    final id = _str(item['id'] ?? item['itemId']);
    if (id.isNotEmpty && byId.containsKey(id)) return byId[id];
    return null;
  }

  static bool _hasActualContent(Map<String, dynamic> data) {
    if (_str(data[ProjectCosts.actualByField]).isNotEmpty) return true;
    if (data[ProjectCosts.actualAtField] != null) return true;
    if (ProjectCosts.actualTotalOf(data) > 0) return true;
    for (final schema in CostLineSchema.ordered) {
      final stored = data[schema.actualLinesField];
      if (stored is! List) continue;
      for (final raw in stored) {
        if (raw is Map &&
            schema.isRecordedActual(Map<String, dynamic>.from(raw))) {
          return true;
        }
      }
    }
    return false;
  }

  static bool _hasPlannedContent(Map<String, dynamic> data) {
    if (ProjectCosts.totalOf(data) > 0) return true;
    for (final schema in CostLineSchema.ordered) {
      final stored = data[schema.linesField];
      if (stored is List && stored.isNotEmpty) return true;
    }
    return false;
  }

  static String _str(dynamic value, {String fallback = ''}) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? fallback : text;
  }

  static String _firstNonEmpty(Iterable<String> values) {
    for (final value in values) {
      if (value.trim().isNotEmpty) return value.trim();
    }
    return '';
  }
}
