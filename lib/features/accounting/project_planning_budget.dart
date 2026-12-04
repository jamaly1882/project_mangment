import '../../core/utils/costs.dart';

// ============================================================
// الموازنة التخطيطية للمشروع (على مستوى المشروع)
// ============================================================

/// سطر موازنة تخطيطية لفئة من فئات التكلفة الستة.
class PlanningCategoryLine {
  const PlanningCategoryLine({
    required this.category,
    required this.itemsPlanned,
    required this.budgetLimit,
    required this.actualSpent,
  });

  final CostCategory category;

  /// مجموع المخطط من بنود المشروع لهذه الفئة.
  final double itemsPlanned;

  /// السقف المعتمد في الموازنة التخطيطية (إن لم يُحدَّد يساوي مجموع البنود).
  final double budgetLimit;

  /// المنصرف الفعلي المسجل لهذه الفئة.
  final double actualSpent;

  double get effectiveBudget => budgetLimit > 0 ? budgetLimit : itemsPlanned;

  /// المتبقي = الموازنة المعتمدة - المنصرف الفعلي (سالب يعني تجاوزًا).
  double get variance => effectiveBudget - actualSpent;

  bool get isOverBudget => actualSpent > effectiveBudget && effectiveBudget > 0;

  double get utilizationPercent =>
      effectiveBudget > 0 ? (actualSpent / effectiveBudget) * 100 : 0;
}

/// الموازنة التخطيطية الشاملة لمشروع واحد.
class ProjectPlanningBudget {
  const ProjectPlanningBudget({
    required this.projectId,
    this.projectCode = '',
    this.projectName = '',
    this.contractRevenue = 0,
    this.itemsPlannedByCategory = const <String, double>{},
    this.itemsActualByCategory = const <String, double>{},
    this.categoryBudgetLimits = const <String, double>{},
    this.overheadPlannedFromDocs = 0,
    this.overheadBudgetLimit = 0,
    this.overheadActual = 0,
    this.contingencyReserve = 0,
    this.fiscalPeriod = '',
    this.notes = '',
  });

  final String projectId;
  final String projectCode;
  final String projectName;

  /// قيمة العقد / الإيرادات التقديرية للمشروع.
  final double contractRevenue;

  /// مجموع المخطط في البنود حسب الفئات الستة.
  final Map<String, double> itemsPlannedByCategory;

  /// مجموع المنصرف الفعلي في البنود حسب الفئات الستة.
  final Map<String, double> itemsActualByCategory;

  /// مخصصات الموازنة التخطيطية الاختيارية على مستوى المشروع لكل فئة.
  final Map<String, double> categoryBudgetLimits;

  /// مجموع التكاليف المحملة المخططة المسجلة في `project_overhead_costs`.
  final double overheadPlannedFromDocs;

  /// مخصص الموازنة التخطيطية للتكاليف المحملة على المشروع.
  final double overheadBudgetLimit;

  /// المنصرف الفعلي للتكاليف المحملة على المشروع.
  final double overheadActual;

  /// احتياطي الطوارئ والمخاطر على مستوى المشروع.
  final double contingencyReserve;

  final String fiscalPeriod;
  final String notes;

  String get label {
    if (projectCode.isNotEmpty && projectName.isNotEmpty) {
      return '$projectCode — $projectName';
    }
    if (projectName.isNotEmpty) return projectName;
    if (projectCode.isNotEmpty) return projectCode;
    return projectId;
  }

  List<PlanningCategoryLine> get categoryLines => <PlanningCategoryLine>[
        for (final category in ProjectCosts.categories)
          PlanningCategoryLine(
            category: category,
            itemsPlanned: ProjectCosts.nonNegative(
              itemsPlannedByCategory[category.key],
            ),
            budgetLimit: ProjectCosts.nonNegative(
              categoryBudgetLimits[category.key],
            ),
            actualSpent: ProjectCosts.nonNegative(
              itemsActualByCategory[category.key],
            ),
          ),
      ];

  double get totalItemsBudget => categoryLines.fold<double>(
        0,
        (sum, line) => sum + line.effectiveBudget,
      );

  double get totalItemsPlanned => categoryLines.fold<double>(
        0,
        (sum, line) => sum + line.itemsPlanned,
      );

  double get totalItemsActual => categoryLines.fold<double>(
        0,
        (sum, line) => sum + line.actualSpent,
      );

  double get effectiveOverheadBudget => overheadBudgetLimit > 0
      ? overheadBudgetLimit
      : overheadPlannedFromDocs;

  /// إجمالي الموازنة التخطيطية للمشروع = بنود + تكاليف محملة + احتياطي طوارئ.
  double get totalPlannedBudget =>
      totalItemsBudget + effectiveOverheadBudget + contingencyReserve;

  /// إجمالي المنصرف الفعلي للمشروع = بنود فعلي + تكاليف محملة فعلي.
  double get totalActualSpent => totalItemsActual + overheadActual;

  /// المتبقي من الموازنة التخطيطية (موجب = وفر، سالب = تجاوز).
  double get remainingBudget => totalPlannedBudget - totalActualSpent;

  bool get isOverBudget =>
      totalActualSpent > totalPlannedBudget && totalPlannedBudget > 0;

  double get utilizationPercent =>
      totalPlannedBudget > 0 ? (totalActualSpent / totalPlannedBudget) * 100 : 0;

  /// صافي الربح / الفائض التخطيطي المستهدف.
  double get expectedProfit => contractRevenue - totalPlannedBudget;

  double get expectedMarginPercent =>
      contractRevenue > 0 ? (expectedProfit / contractRevenue) * 100 : 0;

  factory ProjectPlanningBudget.fromMaps({
    required String projectId,
    required Map<String, dynamic> projectData,
    Map<String, dynamic>? savedBudget,
  }) {
    final Map<String, double> limits = <String, double>{};
    final rawLimits = savedBudget?['categoryBudgetLimits'];
    if (rawLimits is Map) {
      for (final category in ProjectCosts.categories) {
        limits[category.key] =
            ProjectCosts.nonNegative(rawLimits[category.key]);
      }
    }

    return ProjectPlanningBudget(
      projectId: projectId,
      projectCode: (projectData['code'] ?? '').toString().trim(),
      projectName: (projectData['name'] ?? '').toString().trim(),
      contractRevenue: ProjectCosts.nonNegative(
        savedBudget?['contractRevenue'] ?? projectData['contractValue'],
      ),
      itemsPlannedByCategory: ProjectCosts.breakdownOf(projectData),
      itemsActualByCategory: ProjectCosts.actualBreakdownOf(projectData),
      categoryBudgetLimits: limits,
      overheadPlannedFromDocs: ProjectCosts.overheadPlannedOf(projectData),
      overheadBudgetLimit:
          ProjectCosts.nonNegative(savedBudget?['overheadBudgetLimit']),
      overheadActual: ProjectCosts.overheadActualOf(projectData),
      contingencyReserve:
          ProjectCosts.nonNegative(savedBudget?['contingencyReserve']),
      fiscalPeriod: (savedBudget?['fiscalPeriod'] ?? '').toString().trim(),
      notes: (savedBudget?['notes'] ?? '').toString().trim(),
    );
  }

  Map<String, dynamic> toSaveMap({required String userId}) {
    return <String, dynamic>{
      'projectId': projectId,
      'projectCode': projectCode,
      'projectName': projectName,
      'contractRevenue': contractRevenue,
      'categoryBudgetLimits': <String, double>{
        for (final category in ProjectCosts.categories)
          category.key:
              ProjectCosts.nonNegative(categoryBudgetLimits[category.key]),
      },
      'overheadBudgetLimit': overheadBudgetLimit,
      'contingencyReserve': contingencyReserve,
      'totalItemsBudget': totalItemsBudget,
      'effectiveOverheadBudget': effectiveOverheadBudget,
      'totalPlannedBudget': totalPlannedBudget,
      'expectedProfit': expectedProfit,
      'fiscalPeriod': fiscalPeriod,
      'notes': notes,
      'updatedBy': userId,
    };
  }
}
