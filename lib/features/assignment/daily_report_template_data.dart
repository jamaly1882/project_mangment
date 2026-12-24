import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/services/project_team.dart';
import '../../core/utils/arabic_pdf.dart';
import '../../core/utils/costs.dart';
import '../../core/utils/hijri_date.dart';
import '../../core/utils/supervisor_daily_report.dart';

// ============================================================
// تنسيق الأرقام كما في نموذج التقرير
// ============================================================

/// يجمع خانات الأرقام بفواصل الآلاف: 194,490,990.
String templateGroupDigits(String digits) {
  final negative = digits.startsWith('-');
  final unsigned = negative ? digits.substring(1) : digits;
  final buffer = StringBuffer();
  for (var i = 0; i < unsigned.length; i++) {
    if (i > 0 && (unsigned.length - i) % 3 == 0) buffer.write(',');
    buffer.write(unsigned[i]);
  }
  return negative ? '-$buffer' : buffer.toString();
}

/// كمية بخانتين عشريتين دائماً: 2,359.00 — كما في جدول الكميات.
String templateQty(double value) {
  final fixed = value.toStringAsFixed(2);
  final parts = fixed.split('.');
  return '${templateGroupDigits(parts[0])}.${parts[1]}';
}

/// مبلغ بأرقام مجمعة وبكسور عند اللزوم: 169,800 / 8,259.5.
String templateMoney(double value) {
  final rounded = (value * 100).roundToDouble() / 100;
  if (rounded == rounded.roundToDouble()) {
    return templateGroupDigits('${rounded.round()}');
  }
  final fixed = rounded.toStringAsFixed(2);
  final parts = fixed.split('.');
  final fraction = parts[1].replaceFirst(RegExp(r'0+$'), '');
  return templateGroupDigits(parts[0]) + (fraction.isEmpty ? '' : '.$fraction');
}

/// نسبة إنجاز بخانتين عشريتين: 1.27%.
String templatePercent(double value) => '${value.toStringAsFixed(2)}%';

// ============================================================
// صفوف نموذج التقرير
// ============================================================

/// صف بند في «ملخص بكميات الأعمال المنفذة ونسب الإنجاز لبنود المشروع».
class TemplateBoqRow {
  const TemplateBoqRow({
    required this.number,
    required this.description,
    required this.notes,
    required this.unit,
    required this.unitPrice,
    required this.contractQuantity,
    required this.previousQuantity,
    required this.currentQuantity,
    required this.itemId,
  });

  final int number;
  final String description;
  final String notes;
  final String unit;
  final double unitPrice;
  final double contractQuantity;
  final double previousQuantity;
  final double currentQuantity;
  final String itemId;

  /// الإجمالي الكلي للاعمال (الكمية التراكمية).
  double get totalQuantity => previousQuantity + currentQuantity;

  /// قيمة المنفذ حالياً (ريال).
  double get currentValue => unitPrice * currentQuantity;

  /// أجمالي قيمة الأعمال المنفذة (ريال).
  double get totalValue => unitPrice * totalQuantity;

  /// نسبة الإنجاز للبند.
  double get achievement =>
      contractQuantity > 0 ? totalQuantity / contractQuantity : 0;
}

/// صف في «ملخص بالأعمال التفصيلية المنفذة لبنود المشروع».
class TemplateWorkRow {
  const TemplateWorkRow({required this.itemNumber, required this.description});

  final String itemNumber;
  final String description;
}

/// عمود مادة في «المواد الموردة مخزنياً ومصروفاتها».
class TemplateMaterialColumn {
  const TemplateMaterialColumn({
    required this.name,
    required this.unit,
    required this.supplied,
    required this.previous,
    required this.daily,
    required this.cumulative,
    required this.remaining,
  });

  final String name;
  final String unit;
  final double supplied;
  final double previous;
  final double daily;
  final double cumulative;
  final double remaining;
}

/// صف في «بيان كميات المحروقات (الديزل – لتر)».
class TemplateFuelRow {
  const TemplateFuelRow({
    required this.equipment,
    required this.previous,
    required this.current,
  });

  final String equipment;
  final double previous;
  final double current;

  double get cumulative => previous + current;
}

/// صف عمالة في «اسماء العمالين في الموقع وساعات العمل».
class TemplateWorkerRow {
  const TemplateWorkerRow({
    required this.name,
    required this.profession,
    required this.equipment,
    required this.hours,
    required this.present,
  });

  final String name;
  final String profession;
  final String equipment;
  final String hours;
  final bool present;
}

/// صف معدة في «المعدات التي تم العمل بها».
class TemplateEquipmentRow {
  const TemplateEquipmentRow({
    required this.name,
    required this.detail,
    required this.hours,
    required this.present,
  });

  final String name;
  final String detail;
  final String hours;
  final bool present;
}

/// تكلفة فعلية سجّلها المشرف على بند من بنود المشروع.
class TemplateSupervisorCostLine {
  const TemplateSupervisorCostLine({
    required this.category,
    required this.description,
    required this.unit,
    required this.quantityDescription,
    required this.cost,
  });

  final String category;
  final String description;
  final String unit;
  final String quantityDescription;
  final double cost;
}

/// بند له تكلفة فعلية مسجلة من المشرف وقت حفظ التقرير.
class TemplateSupervisorCostItem {
  const TemplateSupervisorCostItem({
    required this.itemId,
    required this.itemName,
    required this.itemCode,
    required this.unit,
    required this.executedQuantity,
    required this.actualTotal,
    required this.supervisorName,
    required this.lines,
  });

  final String itemId;
  final String itemName;
  final String itemCode;
  final String unit;
  final double executedQuantity;
  final double actualTotal;
  final String supervisorName;
  final List<TemplateSupervisorCostLine> lines;
}

/// صافي حركة تكلفة المشرف على بند في يوم التقرير.
class TemplateSupervisorCostChange {
  const TemplateSupervisorCostChange({
    required this.itemId,
    required this.itemName,
    required this.amount,
  });

  final String itemId;
  final String itemName;
  final double amount;
}

/// ملخص التكلفة الفعلية المحفوظة مع التقرير.
class TemplateSupervisorCostSummary {
  const TemplateSupervisorCostSummary({
    this.dailyChange = 0,
    this.priceChange = 0,
    this.actualTotal = 0,
    this.plannedTotal = 0,
    this.recordedCount = 0,
    this.dailyRecordedCount = 0,
    this.pendingCount = 0,
    this.lineCount = 0,
  });

  final double dailyChange;
  final double priceChange;
  final double actualTotal;
  final double plannedTotal;
  final int recordedCount;
  final int dailyRecordedCount;
  final int pendingCount;
  final int lineCount;

  double get variance => actualTotal - plannedTotal;
}

// ============================================================
// حمولات بيانات النموذج
// ============================================================

/// كل بيانات «نموذج التقرير الفني اليومي» محسوبة من مخزن Firestore.
///
/// تُبنى من تقرير محفوظ (`daily_site_reports`) وبنود المشروع وحركة التنفيذ
/// لملء جدول الكميات، مع لقطة تكاليف المشرف والصور المحفوظة وقت التقرير.
class DailyReportTemplateData {
  const DailyReportTemplateData({
    required this.reportId,
    required this.projectId,
    required this.projectName,
    required this.district,
    required this.governorate,
    required this.contractValue,
    required this.contractDuration,
    required this.reportNumber,
    required this.date,
    required this.dateText,
    required this.hijriText,
    required this.weekday,
    required this.engineerName,
    required this.sectorOfficer,
    required this.workDescription,
    required this.notes,
    required this.boqRows,
    required this.workRows,
    required this.materials,
    required this.fuelRows,
    required this.workers,
    required this.equipment,
    required this.photoUrls,
    required this.laborCount,
    required this.driversCount,
    required this.activeEquipmentCount,
    required this.supervisorsCount,
    required this.surveyorsCount,
    required this.hasProjectData,
    this.supervisorCostItems = const <TemplateSupervisorCostItem>[],
    this.supervisorActualCostItems = const <TemplateSupervisorCostItem>[],
    this.supervisorCostChanges = const <TemplateSupervisorCostChange>[],
    this.supervisorCostSummary = const TemplateSupervisorCostSummary(),
    this.hasSupervisorCostSnapshot = false,
  });

  final String reportId;
  final String projectId;
  final String projectName;

  /// المديرية.
  final String district;

  /// المحافظة.
  final String governorate;

  /// قيمة العقد (ريال).
  final double contractValue;

  /// مدة العقد بالأيام (0 = غير محددة).
  final double contractDuration;

  /// العدد — تسلسل التقرير ضمن تقارير المشروع.
  final int reportNumber;

  final DateTime date;
  final String dateText;
  final String hijriText;
  final String weekday;

  /// المهندس المنفذ (التوقيع الأول).
  final String engineerName;

  /// ضابط القطاع (التوقيع الثاني).
  final String sectorOfficer;

  final String workDescription;
  final String notes;
  final List<TemplateBoqRow> boqRows;
  final List<TemplateWorkRow> workRows;
  final List<TemplateMaterialColumn> materials;
  final List<TemplateFuelRow> fuelRows;
  final List<TemplateWorkerRow> workers;
  final List<TemplateEquipmentRow> equipment;
  final List<String> photoUrls;

  /// عدد العمالة / الكادر التنفيذي.
  final int laborCount;

  /// عدد السائقين.
  final int driversCount;

  /// المعدات التي تم العمل بها.
  final int activeEquipmentCount;

  /// الكادر المشرف.
  final int supervisorsCount;

  /// مهندس مساح.
  final int surveyorsCount;

  /// هل توفرت بيانات المشروع (المديرية وقيمة العقد)؟
  final bool hasProjectData;

  /// لقطة تكاليف المشرف الفعلية المحفوظة مع التقرير.
  /// تكاليف المشرف التي تغيّرت أو سُجلت في يوم التقرير.
  final List<TemplateSupervisorCostItem> supervisorCostItems;

  /// آخر إجمالي فعلي مسجل على كل بند؛ مصدر أرقام التكلفة في جدول البنود.
  final List<TemplateSupervisorCostItem> supervisorActualCostItems;

  final List<TemplateSupervisorCostChange> supervisorCostChanges;
  final TemplateSupervisorCostSummary supervisorCostSummary;
  final bool hasSupervisorCostSnapshot;

  /// صافي تكاليف المشرف المسجلة اليوم على هذا البند، أو null إذا لم يتغير.
  double? dailySupervisorCostForItem(String itemId) {
    if (itemId.isEmpty) return null;
    for (final change in supervisorCostChanges) {
      if (change.itemId == itemId) return change.amount;
    }
    for (final item in supervisorCostItems) {
      if (item.itemId == itemId) return item.actualTotal;
    }
    return null;
  }

  /// آخر إجمالي تكلفة فعلية مسجلة من المشرف على هذا البند.
  double? supervisorActualCostForItem(String itemId) {
    if (itemId.isEmpty) return null;
    for (final item in supervisorActualCostItems) {
      if (item.itemId == itemId) return item.actualTotal;
    }
    return null;
  }

  /// مجموع قيمة الأعمال المنجزة في المشروع (ريال).
  double get totalExecutedValue {
    var sum = 0.0;
    for (final row in boqRows) {
      sum += row.totalValue;
    }
    return sum;
  }

  /// مجموع قيمة المنفذ حالياً (ريال).
  double get totalCurrentValue {
    var sum = 0.0;
    for (final row in boqRows) {
      sum += row.currentValue;
    }
    return sum;
  }

  /// مجموع الكميات التراكمية المنفذة.
  double get totalExecutedQuantity {
    var sum = 0.0;
    for (final row in boqRows) {
      sum += row.totalQuantity;
    }
    return sum;
  }

  /// مجموع الكميات التعاقدية.
  double get totalContractQuantity {
    var sum = 0.0;
    for (final row in boqRows) {
      sum += row.contractQuantity;
    }
    return sum;
  }

  /// نسبة الإنجاز التراكمية بالقيمة (مقابل قيمة العقد).
  double get achievementByValue =>
      contractValue > 0 ? totalExecutedValue / contractValue : 0;

  /// نسبة الإنجاز اليومية بالقيمة (مقابل قيمة العقد).
  double get todayAchievementByValue =>
      contractValue > 0 ? totalCurrentValue / contractValue : 0;

  /// نسبة الإنجاز بالكميات (إجمالي الكميات المنفذة / التعاقدية).
  double get achievementByQuantity => totalContractQuantity > 0
      ? totalExecutedQuantity / totalContractQuantity
      : 0;

  // ============================================================
  // التحميل
  // ============================================================

  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  /// يبني بيانات النموذج لتقرير محفوظ.
  static Future<DailyReportTemplateData> load(
    Map<String, dynamic> report,
    String reportId,
  ) async {
    report = withSupervisorResources(report);
    final date = _dateOf(report['reportDate']) ?? DateTime.now();
    final dayStart = DateTime(date.year, date.month, date.day);
    final dayEnd = dayStart.add(const Duration(days: 1));

    final projectId = (report['projectId'] ?? '').toString().trim();

    // بيانات المشروع: المديرية والمحافظة وقيمة العقد ومدة العقد.
    Map<String, dynamic> projectData = <String, dynamic>{};
    if (projectId.isNotEmpty) {
      try {
        final project = await _firestore.collection('projects').doc(projectId).get();
        projectData = project.data() ?? <String, dynamic>{};
      } catch (_) {
        // تقرير قديم بلا مشروع مرتبط: نكمل بالبيانات المخزنة في التقرير.
      }
    }

    // بنود المشروع وحركة التنفيذ.
    var items = <QueryDocumentSnapshot<Map<String, dynamic>>>[];
    var executions = <Map<String, dynamic>>[];
    if (projectId.isNotEmpty) {
      try {
        final itemsSnapshot = await _firestore
            .collection('items')
            .where('projectId', isEqualTo: projectId)
            .get();
        items = itemsSnapshot.docs;
        final executionsSnapshot = await _firestore
            .collection('item_executions')
            .where('projectId', isEqualTo: projectId)
            .get();
        executions = executionsSnapshot.docs.map((doc) => doc.data()).toList();
      } catch (_) {
        // حتى لا يتعذر إصدار التقرير عند ضعف الشبكة.
      }
    }

    items = [...items]..sort(_compareItems);

    // كميات التنفيذ لكل بند: السابقة (قبل يوم التقرير) والحالية (في يومه).
    final previousByItem = <String, double>{};
    final currentByItem = <String, double>{};
    for (final execution in executions) {
      final itemId = (execution['itemId'] ?? '').toString().trim();
      if (itemId.isEmpty) continue;
      final at = _dateOf(execution['createdAt']);
      final quantity = ProjectCosts.nonNegative(execution['executedQuantity']);
      if (at == null || at.isBefore(dayStart)) {
        previousByItem[itemId] = (previousByItem[itemId] ?? 0) + quantity;
      } else if (at.isBefore(dayEnd)) {
        currentByItem[itemId] = (currentByItem[itemId] ?? 0) + quantity;
      }
    }

    final boqRows = <TemplateBoqRow>[];
    final numberByItem = <String, int>{};
    for (var i = 0; i < items.length; i++) {
      final item = items[i].data();
      final itemId = items[i].id;
      numberByItem[itemId] = i + 1;

      var previous = previousByItem[itemId] ?? 0;
      final current = currentByItem[itemId] ?? 0;

      // بند بلا حركات تنفيذ مسجلة: تُحسب الكمية المخزنة سابقاً.
      if (!previousByItem.containsKey(itemId) &&
          !currentByItem.containsKey(itemId)) {
        previous = ProjectCosts.nonNegative(item['executedQuantity']);
      }

      boqRows.add(TemplateBoqRow(
        number: i + 1,
        description: _itemName(item),
        notes: _text(item['notes'] ?? item['notesText']),
        unit: _text(item['unit'], fallback: '—'),
        unitPrice: _unitPriceOf(item),
        contractQuantity: ProjectCosts.nonNegative(item['contractQuantity']),
        previousQuantity: previous,
        currentQuantity: current,
        itemId: itemId,
      ));
    }

    // الأعمال التفصيلية المنفذة: حركات يوم التقرير ثم وصف الأعمال الحر.
    final workRows = <TemplateWorkRow>[];
    final seenDescriptions = <String>{};
    final dayExecutions = executions.where((execution) {
      final at = _dateOf(execution['createdAt']);
      return at != null && !at.isBefore(dayStart) && at.isBefore(dayEnd);
    }).toList()
      ..sort((a, b) {
        final ad = _dateOf(a['createdAt']) ?? dayStart;
        final bd = _dateOf(b['createdAt']) ?? dayStart;
        return ad.compareTo(bd);
      });
    for (final execution in dayExecutions) {
      final itemId = (execution['itemId'] ?? '').toString().trim();
      final description = _text(
        execution['itemName'] ?? execution['typeName'],
        fallback: 'بند بدون اسم',
      );
      if (!seenDescriptions.add(description)) continue;
      workRows.add(TemplateWorkRow(
        itemNumber: numberByItem.containsKey(itemId)
            ? '${numberByItem[itemId]}'
            : '—',
        description: description,
      ));
    }
    for (final line in _text(report['workDescription']).split('\n')) {
      final description = line.trim();
      if (description.isEmpty) continue;
      if (!seenDescriptions.add(description)) continue;
      workRows.add(TemplateWorkRow(itemNumber: '—', description: description));
    }

    // العمالة والمعدات والمواد والمحروقات.
    final workers = <TemplateWorkerRow>[];
    for (final row in _rows(report['workers'])) {
      final name = _text(row['name']);
      if (name.isEmpty) continue;
      workers.add(TemplateWorkerRow(
        name: name,
        profession: _text(row['detail'], fallback: '—'),
        equipment: _text(row['equipment'], fallback: '—'),
        hours: _text(row['amount'], fallback: '0'),
        present: row['present'] != false,
      ));
    }

    final equipmentRows = <TemplateEquipmentRow>[];
    for (final row in _rows(report['equipment'])) {
      final name = _text(row['name']);
      if (name.isEmpty) continue;
      equipmentRows.add(TemplateEquipmentRow(
        name: name,
        detail: _text(row['detail'], fallback: '—'),
        hours: _text(row['amount'], fallback: '0'),
        present: row['present'] != false,
      ));
    }

    final materials = <TemplateMaterialColumn>[];
    for (final row in _rows(report['materials'])) {
      final name = _text(row['name']);
      if (name.isEmpty) continue;
      final daily = ProjectCosts.nonNegative(row['amount']);
      final previous = ProjectCosts.nonNegative(row['previousExpense']);
      final supplied = ProjectCosts.nonNegative(row['supplied']);
      final cumulative = row['cumulativeExpense'] == null
          ? previous + daily
          : ProjectCosts.nonNegative(row['cumulativeExpense']);
      final remaining = row['remaining'] == null
          ? supplied - cumulative
          : ProjectCosts.nonNegative(row['remaining']);
      materials.add(TemplateMaterialColumn(
        name: name,
        unit: _text(row['detail'], fallback: '—'),
        supplied: supplied,
        previous: previous,
        daily: daily,
        cumulative: cumulative,
        remaining: remaining,
      ));
    }

    final fuelRows = <TemplateFuelRow>[];
    for (final row in _rows(report['fuel'])) {
      final name = _text(row['name']);
      if (name.isEmpty) continue;
      fuelRows.add(TemplateFuelRow(
        equipment: name,
        previous: ProjectCosts.nonNegative(row['previous']),
        current: ProjectCosts.nonNegative(row['current']),
      ));
    }

    // لقطة يوم التقرير، وإجمالي التكلفة الفعلية على جميع البنود.
    List<TemplateSupervisorCostItem> parseCostItems(dynamic rawItems) =>
        <TemplateSupervisorCostItem>[
          for (final row in _rows(rawItems))
            TemplateSupervisorCostItem(
              itemId: _text(row['itemId']),
              itemName: _text(row['itemName'], fallback: 'بند بدون اسم'),
              itemCode: _text(row['itemCode']),
              unit: _text(row['unit']),
              executedQuantity:
                  ProjectCosts.nonNegative(row['executedQuantity']),
              actualTotal: ProjectCosts.nonNegative(row['actualTotal']),
              supervisorName: _text(row['supervisorName'], fallback: '—'),
              lines: <TemplateSupervisorCostLine>[
                for (final line in _rows(row['lines']))
                  TemplateSupervisorCostLine(
                    category:
                        _text(line['category'], fallback: 'تكاليف أخرى'),
                    description:
                        _text(line['description'], fallback: 'تكلفة مسجلة'),
                    unit: _text(line['unit']),
                    quantityDescription:
                        _text(line['quantityDescription']),
                    cost: ProjectCosts.nonNegative(line['cost']),
                  ),
              ],
            ),
        ];
    final supervisorCostItems = parseCostItems(report['supervisorCostItems']);
    var supervisorActualCostItems =
        parseCostItems(report['supervisorActualCostItems']);
    if (supervisorActualCostItems.isEmpty && supervisorCostItems.isNotEmpty) {
      supervisorActualCostItems = supervisorCostItems;
    }

    final supervisorCostChanges = <TemplateSupervisorCostChange>[
      for (final row in _rows(report['supervisorCostChanges']))
        TemplateSupervisorCostChange(
          itemId: _text(row['itemId']),
          itemName: _text(row['itemName'], fallback: 'بند بدون اسم'),
          amount: ProjectCosts.toDouble(row['amount']),
        ),
    ];
    final rawCostSummary = report['supervisorCostSummary'];
    final costSummary = rawCostSummary is Map
        ? Map<String, dynamic>.from(rawCostSummary)
        : const <String, dynamic>{};
    final hasSupervisorCostSnapshot = rawCostSummary is Map ||
        report['supervisorCostItems'] is List ||
        report['supervisorCostChanges'] is List;
    final itemActualTotal = supervisorCostItems.fold<double>(
      0,
      (sum, item) => sum + item.actualTotal,
    );
    final dailyChangeTotal = supervisorCostChanges.fold<double>(
      0,
      (sum, change) => sum + change.amount,
    );
    final supervisorCostSummary = TemplateSupervisorCostSummary(
      dailyChange: costSummary.containsKey('dailyChange')
          ? ProjectCosts.toDouble(costSummary['dailyChange'])
          : dailyChangeTotal,
      priceChange: ProjectCosts.toDouble(costSummary['priceChange']),
      actualTotal: costSummary.containsKey('actualTotal')
          ? ProjectCosts.nonNegative(costSummary['actualTotal'])
          : itemActualTotal,
      plannedTotal: ProjectCosts.nonNegative(costSummary['plannedTotal']),
      recordedCount: ProjectCosts.toDouble(
        costSummary['recordedCount'] ?? supervisorCostItems.length,
      ).round(),
      dailyRecordedCount: ProjectCosts.toDouble(
        costSummary['dailyRecordedCount'] ?? supervisorCostItems.length,
      ).round(),
      pendingCount: ProjectCosts.toDouble(costSummary['pendingCount']).round(),
      lineCount: ProjectCosts.toDouble(
        costSummary['lineCount'] ??
            supervisorCostItems.fold<int>(
              0,
              (sum, item) => sum + item.lines.length,
            ),
      ).round(),
    );

    // العدد: تسلسل التقرير بين تقارير المشروع بترتيب التاريخ.
    var reportNumber = 1;
    if ((report['reportNumber'] ?? 0) is num &&
        ProjectCosts.toDouble(report['reportNumber']) > 0) {
      reportNumber = ProjectCosts.toDouble(report['reportNumber']).round();
    } else if (projectId.isNotEmpty) {
      reportNumber = await _computeReportNumber(
        projectId,
        dayStart,
        reportId,
        _dateOf(report['createdAt']),
      );
    }

    // أسماء التوقيعات.
    final engineerName = report['engineerNameSource'] == 'projectSupervisor'
        ? _text(report['engineerName'])
        : await ProjectTeam.reportEngineerName(projectId);
    final sectorOfficer = _text(report['sectorOfficer']);

    final contractValue = ProjectCosts.nonNegative(projectData['contractValue']);

    // Include photos uploaded from the project's photo gallery for this report
    // day, even if they were added after the report itself was saved.
    final photoUrls = <String>{
      if (report['photoUrls'] is List)
        for (final url in report['photoUrls'] as List)
          if (_text(url).isNotEmpty) _text(url),
    };
    if (projectId.isNotEmpty) {
      try {
        final projectPhotos = await _firestore
            .collection('daily_project_photos')
            .where('projectId', isEqualTo: projectId)
            .get();
        for (final photoDoc in projectPhotos.docs) {
          final photo = photoDoc.data();
          final photoDate =
              _dateOf(photo['reportDate']) ?? _dateOf(photo['createdAt']);
          if (photoDate == null || !_sameDay(photoDate, dayStart)) continue;
          final url = _text(photo['photoUrl']);
          if (url.isNotEmpty) photoUrls.add(url);
        }
      } catch (_) {
        // Keep saved report photos available even if the gallery is offline.
      }
    }

    return DailyReportTemplateData(
      reportId: reportId,
      projectId: projectId,
      projectName: _text(
        report['projectName'] ?? projectData['name'],
        fallback: 'مشروع بدون اسم',
      ),
      district: _text(projectData['districtName'] ?? report['district']),
      governorate: _text(
        projectData['governorateName'] ?? report['governorate'],
        fallback: 'صنعاء',
      ),
      contractValue: contractValue > 0
          ? contractValue
          : (ProjectCosts.nonNegative(projectData['boqGrandTotal']) > 0
              ? ProjectCosts.nonNegative(projectData['boqGrandTotal'])
              : (ProjectCosts.nonNegative(projectData['boqTotal']) > 0
                  ? ProjectCosts.nonNegative(projectData['boqTotal'])
                  : _itemsContractValue(boqRows))),
      contractDuration: ProjectCosts.nonNegative(projectData['duration']),
      reportNumber: reportNumber,
      date: dayStart,
      dateText: formatPdfDate(dayStart),
      hijriText: HijriDate.formatDate(dayStart),
      weekday: HijriDate.weekdayName(dayStart),
      engineerName: engineerName.isEmpty ? '—' : engineerName,
      sectorOfficer: sectorOfficer.isEmpty ? '—' : sectorOfficer,
      workDescription: _text(report['workDescription']),
      notes: _text(report['notes']),
      boqRows: boqRows,
      workRows: workRows,
      materials: materials,
      fuelRows: fuelRows,
      workers: workers,
      equipment: equipmentRows,
      photoUrls: photoUrls.toList(),
      laborCount: (report['laborCount'] as num?)?.toInt() ?? workers.length,
      driversCount: (report['driversCount'] as num?)?.toInt() ?? workers
          .where((row) => row.profession.contains('سائق'))
          .length,
      activeEquipmentCount: (report['activeEquipmentCount'] as num?)?.toInt() ??
          equipmentRows.where((row) => row.present).length,
      supervisorsCount: (report['supervisorsCount'] as num?)?.toInt() ?? workers
          .where((row) =>
              row.profession.contains('مشرف') ||
              row.profession.contains('مهندس') ||
              row.profession.contains('ضابط') ||
              row.profession.contains('محاسب') ||
              row.profession.contains('إدار') ||
              row.profession.contains('مدير'))
          .length,
      surveyorsCount: (report['surveyorsCount'] as num?)?.toInt() ??
          workers.where((row) => row.profession.contains('مساح')).length,
      hasProjectData: projectData.isNotEmpty,
      supervisorCostItems: supervisorCostItems,
      supervisorActualCostItems: supervisorActualCostItems,
      supervisorCostChanges: supervisorCostChanges,
      supervisorCostSummary: supervisorCostSummary,
      hasSupervisorCostSnapshot: hasSupervisorCostSnapshot,
    );
  }

  /// ترتيب البنود: حسب الكود إن وُجد ثم الإنشاء.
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

  /// سعر الوحدة: السعر المخزن، ثم سعر جدول الكميات، ثم تكلفة التحليل، ثم السعر السابق.
  static double _unitPriceOf(Map<String, dynamic> item) {
    final direct = ProjectCosts.nonNegative(item['unitPrice']);
    if (direct > 0) return direct;
    final boqPrice = ProjectCosts.nonNegative(item['boqUnitPrice']);
    if (boqPrice > 0) return boqPrice;
    final analysis = ProjectCosts.totalUnitCost(item);
    if (analysis > 0) return analysis;
    return ProjectCosts.nonNegative(item['previousPrice']);
  }

  /// القيمة التعاقدية التقديرية من صفوف البنود.
  static double _itemsContractValue(List<TemplateBoqRow> rows) {
    var sum = 0.0;
    for (final row in rows) {
      sum += row.unitPrice * row.contractQuantity;
    }
    return sum;
  }

  /// رقم التقرير بالتسلسل ضمن تقارير المشروع حتى يوم التقرير.
  static Future<int> _computeReportNumber(
    String projectId,
    DateTime dayStart,
    String reportId,
    DateTime? createdAt,
  ) async {
    try {
      final snapshot = await _firestore
          .collection('daily_site_reports')
          .where('projectId', isEqualTo: projectId)
          .get();
      final mine = createdAt ?? DateTime(2100);
      var number = 1;
      for (final doc in snapshot.docs) {
        if (doc.id == reportId) continue;
        final date = _dateOf(doc.data()['reportDate']);
        if (date == null || date.isBefore(dayStart)) {
          number++;
        } else if (_sameDay(date, dayStart)) {
          // نفس اليوم: يعتمد الترتيب حسب وقت الإنشاء ثم المعرف.
          final theirs = _dateOf(doc.data()['createdAt']) ?? DateTime(2000);
          if (theirs.isBefore(mine) ||
              (theirs.isAtSameMomentAs(mine) && doc.id.compareTo(reportId) < 0)) {
            number++;
          }
        }
      }
      return number;
    } catch (_) {
      return 1;
    }
  }

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  static String _itemName(Map<String, dynamic> item) {
    final name = _text(item['name'] ?? item['typeName']);
    return name.isEmpty ? 'بند بدون اسم' : name;
  }

  static DateTime? _dateOf(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  static List<Map<String, dynamic>> _rows(dynamic value) => value is List
      ? value
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList()
      : <Map<String, dynamic>>[];

  static String _text(dynamic value, {String fallback = ''}) {
    final text = (value ?? '').toString().trim();
    return text.isEmpty ? fallback : text;
  }
}
