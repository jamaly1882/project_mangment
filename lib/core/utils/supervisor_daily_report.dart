import 'costs.dart';
import 'cost_lines.dart';

// ============================================================
// التقرير اليومي لمشرف المشروع — من واقع تكاليف البنود
// ============================================================
//
// المشرف يسجّل داخل كل بند مسند إليه شيئين:
//   1) الكميات المنفذة يومًا بيوم (مجموعة `item_executions`).
//   2) أسطر التكاليف **الفعلية** التي استهلكها البند فعليًا
//      (`rawMaterialActualLines`، `laborActualLines` ... إلخ)
//      ومجاميع أقسامها الستة في وثيقة البند.
//
// هذا الملف يبني التقرير اليومي من نفس هذه التكاليف — لا من أرقام
// إدارية أخرى (سندات صرف أو ديزل أو صيانة) — بحيث يعكس التقرير ما
// أدخله المشرف فعلًا في بنوده:
//   • الكمية المنفذة خلال الفترة لكل بند.
//   • التكلفة الفعلية الكاملة المسجلة للبند من أسطر تكاليفه.
//   • تكلفة الوحدة الفعلية، ومنها تكلفة ما نُفِّذ خلال الفترة.
//   • تفصيل الأقسام الستة لحصة الفترة (مواد، عمالة، معدات ...).
//   • مقارنة بحصة الفترة من التكاليف المخططة (أسعار مدير التكلفة
//     والإنتاج) لإظهار الفرق.
//
// الحساب هنا **نقي** (لا يقرأ Firestore) حتى يمكن اختباره،
// والصفحة تقرأ الوثائق وتمرّرها إليه.

/// سطر تكلفة داخل بند، كما أدخله المشرف أو كما خطّطه المدير.
class DayCostLine {
  const DayCostLine({
    required this.kind,
    required this.label,
    required this.unit,
    required this.price,
    required this.cost,
  });

  final CostLineKind kind;

  /// اسم المادة أو المهنة أو المعدة أو المصروف.
  final String label;

  /// الوحدة (كيس، ساعة، يوم ...).
  final String unit;

  /// السعر أو الأجرة أو الإهلاك للوحدة.
  final double price;

  /// التكلفة المحتسبة للسطر.
  final double cost;

  /// اسم القسم، مثل: «تكاليف المواد الأولية».
  String get categoryLabel => kind.categoryLabel;
}

/// بند واحد داخل التقرير اليومي مع تكاليفه الفعلية وحصة الفترة.
class DayReportItem {
  const DayReportItem({
    required this.itemId,
    required this.projectId,
    required this.projectName,
    required this.name,
    required this.unit,
    required this.contractQuantity,
    required this.executedQuantity,
    required this.periodQuantity,
    required this.periodEntries,
    required this.plannedTotal,
    required this.actualTotal,
    required this.plannedBreakdown,
    required this.actualBreakdown,
    required this.plannedLines,
    required this.actualLines,
  });

  final String itemId;
  final String projectId;
  final String projectName;

  /// اسم البند كما يظهر للمشرف.
  final String name;

  /// وحدة البند (م³، متر طولي ...).
  final String unit;

  /// الكمية التعاقدية.
  final double contractQuantity;

  /// إجمالي الكمية المنفذة على البند.
  final double executedQuantity;

  /// الكمية المنفذة خلال فترة التقرير.
  final double periodQuantity;

  /// عدد إدخالات التنفيذ خلال الفترة.
  final int periodEntries;

  /// التكلفة المخططة للبند كاملة (أسعار مدير التكلفة والإنتاج).
  final double plannedTotal;

  /// التكلفة الفعلية المسجلة للبند كاملة (من أسطر تكاليفه).
  final double actualTotal;

  /// مجاميع الأقسام الستة المخططة.
  final Map<String, double> plannedBreakdown;

  /// مجاميع الأقسام الستة الفعلية.
  final Map<String, double> actualBreakdown;

  /// أسطر التكاليف المخططة (للمقارنة بالأسعار المتفق عليها).
  final List<DayCostLine> plannedLines;

  /// أسطر التكاليف الفعلية التي أدخلها المشرف.
  final List<DayCostLine> actualLines;

  /// الكمية التي حُسبت عليها تكلفة البند:
  /// المنفذة إن وُجدت، وإلا التعاقدية (نفس منطق صفحة البند).
  double get baseQuantity =>
      executedQuantity > 0 ? executedQuantity : contractQuantity;

  /// تكلفة الوحدة الفعلية = التكلفة الفعلية ÷ الكمية المحسوب عليها.
  double get unitActualCost =>
      baseQuantity > 0 ? actualTotal / baseQuantity : 0;

  /// تكلفة الوحدة المخططة.
  double get unitPlannedCost =>
      baseQuantity > 0 ? plannedTotal / baseQuantity : 0;

  /// نسبة ما نُفِّذ في الفترة من الكمية المحسوب عليها التكلفة.
  double get periodRatio =>
      baseQuantity > 0 ? periodQuantity / baseQuantity : 0;

  /// تكلفة ما نُفِّذ خلال الفترة من واقع التكاليف الفعلية للبند.
  double get periodCost => unitActualCost * periodQuantity;

  /// تكلفة ما نُفِّذ خلال الفترة من واقع الأسعار المخططة.
  double get periodPlannedCost => unitPlannedCost * periodQuantity;

  /// الفرق بين تكلفة الفترة الفعلية والمخططة.
  double get periodVariance => periodCost - periodPlannedCost;

  /// حصة كل قسم من التكاليف الفعلية للفترة.
  Map<String, double> get periodBreakdown => <String, double>{
        for (final entry in actualBreakdown.entries)
          entry.key: entry.value * periodRatio,
      };

  /// هل للبند تكلفة فعلية مسجلة؟
  bool get hasActualCosts => actualTotal > 0;

  /// نسبة التنفيذ من الكمية التعاقدية (للعرض فقط؛ قد تتجاوز 100%).
  double get progress {
    if (contractQuantity <= 0) return 0;
    final value = executedQuantity / contractQuantity;
    return value < 0 ? 0 : value;
  }

  /// هل تحرّك البند خلال الفترة (كمية أو تكلفة)؟
  bool get hasPeriodActivity => periodQuantity > 0 || periodEntries > 0;
}

/// مشروع داخل التقرير اليومي: بنوده وتكاليفه.
class DayReportProject {
  const DayReportProject({
    required this.projectId,
    required this.name,
    required this.items,
    required this.periodBreakdown,
  });

  final String projectId;
  final String name;
  final List<DayReportItem> items;

  /// حصة الفترة من الأقسام الستة على مستوى المشروع.
  final Map<String, double> periodBreakdown;

  double get plannedTotal =>
      items.fold<double>(0, (sum, item) => sum + item.plannedTotal);

  double get actualTotal =>
      items.fold<double>(0, (sum, item) => sum + item.actualTotal);

  double get periodCost =>
      items.fold<double>(0, (sum, item) => sum + item.periodCost);

  double get periodPlannedCost =>
      items.fold<double>(0, (sum, item) => sum + item.periodPlannedCost);

  double get periodVariance => periodCost - periodPlannedCost;

  double get periodQuantity =>
      items.fold<double>(0, (sum, item) => sum + item.periodQuantity);

  int get periodEntries =>
      items.fold<int>(0, (sum, item) => sum + item.periodEntries);

  /// البنود التي تحرّكت خلال الفترة.
  List<DayReportItem> get activeItems =>
      items.where((item) => item.hasPeriodActivity).toList();

  bool get hasActualCosts => items.any((item) => item.hasActualCosts);
}

/// التقرير اليومي كاملًا: مشاريع المشرف وحصيلة الفترة.
class DailyReport {
  const DailyReport({
    required this.projects,
    required this.from,
    required this.to,
    required this.executionsCount,
  });

  final List<DayReportProject> projects;

  /// بداية الفترة (شاملة).
  final DateTime from;

  /// نهاية الفترة (غير شاملة).
  final DateTime to;

  /// عدد إدخالات التنفيذ التي وقعت داخل الفترة.
  final int executionsCount;

  /// هل لا توجد بنود مسندة؟
  bool get isEmpty => projects.isEmpty;

  int get itemsCount =>
      projects.fold<int>(0, (sum, project) => sum + project.items.length);

  double get plannedTotal =>
      projects.fold<double>(0, (sum, project) => sum + project.plannedTotal);

  double get actualTotal =>
      projects.fold<double>(0, (sum, project) => sum + project.actualTotal);

  /// إجمالي تكلفة ما نُفِّذ خلال الفترة من واقع التكاليف الفعلية.
  double get periodCost =>
      projects.fold<double>(0, (sum, project) => sum + project.periodCost);

  double get periodPlannedCost => projects.fold<double>(
        0,
        (sum, project) => sum + project.periodPlannedCost,
      );

  double get periodVariance => periodCost - periodPlannedCost;

  double get periodQuantity =>
      projects.fold<double>(0, (sum, project) => sum + project.periodQuantity);

  int get periodEntries =>
      projects.fold<int>(0, (sum, project) => sum + project.periodEntries);

  /// إجمالي حصة الفترة من الأقسام الستة.
  Map<String, double> get periodBreakdown {
    final result = <String, double>{
      for (final category in ProjectCosts.categories) category.key: 0.0,
    };

    for (final project in projects) {
      for (final entry in project.periodBreakdown.entries) {
        result[entry.key] = (result[entry.key] ?? 0) + entry.value;
      }
    }

    return result;
  }

  /// عدد البنود التي تحرّكت خلال الفترة.
  int get activeItemCount => projects.fold<int>(
        0,
        (sum, project) => sum + project.activeItems.length,
      );

  /// نسبة تكلفة الفترة من التكلفة الفعلية المسجلة (0..1).
  double get consumptionRatio {
    if (actualTotal <= 0) return 0;
    return (periodCost / actualTotal).clamp(0.0, 1.0);
  }

  /// يبني التقرير من وثائق البنود وسجلات التنفيذ.
  ///
  /// [items] وثائق البنود، ويجب أن يحمل كل عنصر مفتاح `id`.
  /// [executions] سجلات `item_executions` (كمية + تاريخ + itemId).
  /// [projectNames] أسماء المشاريع (معرّف ← اسم) لتسمية الأقسام.
  /// [projectFilter] معرّف مشروع لعرض مشروع واحد فقط (فارغ = الكل).
  factory DailyReport.build({
    required Iterable<Map<String, dynamic>> items,
    required Iterable<Map<String, dynamic>> executions,
    required DateTime from,
    required DateTime to,
    Map<String, String> projectNames = const <String, String>{},
    String projectFilter = '',
  }) {
    // 1) كميات الفترة مجمّعة على البند.
    final periodQuantity = <String, double>{};
    final periodEntries = <String, int>{};
    var executionsInRange = 0;

    for (final execution in executions) {
      final itemId = _text(execution['itemId']);
      if (itemId.isEmpty) continue;

      final date = _dateOf(execution['createdAt'] ?? execution['date']);
      if (date == null) continue;
      if (date.isBefore(from) || !date.isBefore(to)) continue;

      final quantity = ProjectCosts.nonNegative(
        execution['executedQuantity'] ?? execution['quantity'],
      );

      periodQuantity[itemId] = (periodQuantity[itemId] ?? 0) + quantity;
      periodEntries[itemId] = (periodEntries[itemId] ?? 0) + 1;
      executionsInRange++;
    }

    // 2) بناء بنود المشرف.
    final byProject = <String, List<DayReportItem>>{};

    for (final item in items) {
      final itemId = _text(item['id']);
      if (itemId.isEmpty) continue;

      final projectId = _text(item['projectId']);
      if (projectFilter.isNotEmpty && projectId != projectFilter) continue;

      final name = _text(
        item['itemDefinitionName'],
        fallback: _text(
          item['name'],
          fallback: _text(item['typeName'], fallback: 'بند'),
        ),
      );

      final projectName = _text(
        item['projectName'],
        fallback: projectNames[projectId] ?? projectId,
      );

      byProject.putIfAbsent(projectId, () => <DayReportItem>[]).add(
            DayReportItem(
              itemId: itemId,
              projectId: projectId,
              projectName: projectName,
              name: name,
              unit: _text(item['unit']),
              contractQuantity:
                  ProjectCosts.nonNegative(item['contractQuantity']),
              executedQuantity:
                  ProjectCosts.nonNegative(item['executedQuantity']),
              periodQuantity: periodQuantity[itemId] ?? 0,
              periodEntries: periodEntries[itemId] ?? 0,
              plannedTotal: ProjectCosts.totalOf(item),
              actualTotal: ProjectCosts.actualTotalOf(item),
              plannedBreakdown: ProjectCosts.breakdownOf(item),
              actualBreakdown: ProjectCosts.actualBreakdownOf(item),
              plannedLines: costLinesOf(item, actual: false),
              actualLines: costLinesOf(item, actual: true),
            ),
          );
    }

    // 3) تجميع المشاريع.
    final projects = <DayReportProject>[];

    byProject.forEach((projectId, projectItems) {
      projectItems.sort((a, b) => a.name.compareTo(b.name));

      final breakdown = <String, double>{
        for (final category in ProjectCosts.categories) category.key: 0.0,
      };

      for (final item in projectItems) {
        for (final entry in item.periodBreakdown.entries) {
          breakdown[entry.key] = (breakdown[entry.key] ?? 0) + entry.value;
        }
      }

      final fallbackName =
          projectItems.isEmpty ? projectId : projectItems.first.projectName;

      projects.add(
        DayReportProject(
          projectId: projectId,
          name: _text(projectNames[projectId], fallback: fallbackName),
          items: projectItems,
          periodBreakdown: breakdown,
        ),
      );
    });

    projects.sort((a, b) => a.name.compareTo(b.name));

    return DailyReport(
      projects: projects,
      from: from,
      to: to,
      executionsCount: executionsInRange,
    );
  }

  /// أسطر التكاليف المحفوظة في وثيقة البند (المخططة أو الفعلية).
  static List<DayCostLine> costLinesOf(
    Map<String, dynamic> item, {
    required bool actual,
  }) {
    final lines = <DayCostLine>[];

    for (final schema in CostLineSchema.ordered) {
      final stored = item[schema.linesFieldFor(actual: actual)];
      if (stored is! List) continue;

      for (final raw in stored) {
        if (raw is! Map) continue;

        final line = Map<String, dynamic>.from(raw);
        final label = (line[schema.titleKey] ?? '').toString().trim();
        if (label.isEmpty) continue;

        lines.add(
          DayCostLine(
            kind: schema.kind,
            label: label,
            unit: (line['unit'] ?? '').toString().trim(),
            price: CostLineSchema.number(line, schema.priceKey),
            cost: schema.costOf(line),
          ),
        );
      }
    }

    return lines;
  }
}

String _text(dynamic value, {String fallback = ''}) {
  final text = (value ?? '').toString().trim();
  return text.isEmpty ? fallback : text;
}

/// يحوّل تاريخًا محفوظًا في Firestore (Timestamp) أو نصًا أو رقمًا
/// إلى [DateTime] دون ربط هذا الملف بحزمة Firestore.
DateTime? _dateOf(dynamic value) {
  if (value == null) return null;
  if (value is DateTime) return value;

  try {
    final dynamic converted = value.toDate();
    if (converted is DateTime) return converted;
  } catch (_) {
    // ليست Timestamp؛ نجرّب الأنواع الأخرى.
  }

  if (value is String) return DateTime.tryParse(value);
  if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);

  return null;
}
