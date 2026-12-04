import 'package:cloud_firestore/cloud_firestore.dart';

import '../utils/costs.dart';

// ============================================================
// نتيجة تجميع تكاليف بنود المشروع + التكاليف المحملة على المشروع
// ============================================================

/// تكلفة المشروع تتكوّن من:
/// 1) مجموع تكاليف بنوده في الأقسام الستة:
///    المواد الأولية، المواد غير الأولية، مصروفات المعدات،
///    أجور العمالة، أجور السائقين والمشرفين، مصروفات أخرى غير المواد والأجور.
/// 2) التكاليف المحملة على المشروع (`project_overhead_costs`).
///
/// يفرّق الحساب بين المخطط والفعلي والمعتمد.
class ProjectCostTotals {
  const ProjectCostTotals({
    required this.breakdown,
    required this.total,
    required this.itemCount,
    required this.costedItemCount,
    this.actualBreakdown = const <String, double>{},
    this.actualTotal = 0,
    this.effectiveBreakdown = const <String, double>{},
    this.effectiveTotal = 0,
    this.actualItemCount = 0,
    this.lineCount = 0,
    this.actualLineCount = 0,
    this.overheadPlanned = 0,
    this.overheadActual = 0,
  });

  /// مبالغ كل قسم المخططة على البنود.
  final Map<String, double> breakdown;

  /// إجمالي التكلفة المخططة لبنود المشروع.
  final double total;

  /// عدد بنود المشروع كلها.
  final int itemCount;

  /// عدد البنود التي لها تكلفة مخططة مسجلة.
  final int costedItemCount;

  /// مبالغ كل قسم الفعلية (ما سجله مشرف البند).
  final Map<String, double> actualBreakdown;

  /// إجمالي التكلفة الفعلية لبنود المشروع.
  final double actualTotal;

  /// الفعلي عند توفره وإلا المخطط، قسمًا قسمًا.
  final Map<String, double> effectiveBreakdown;

  /// الإجمالي المعتمد لبنود المشروع.
  final double effectiveTotal;

  /// عدد البنود التي سجل مشرفها تكلفة فعلية.
  final int actualItemCount;

  /// عدد أسطر التكلفة المفصّلة المخططة في بنود المشروع.
  final int lineCount;

  /// عدد أسطر التكلفة الفعلية التي سجلها مشرفو البنود.
  final int actualLineCount;

  /// التكاليف المحملة على المشروع (المخططة).
  final double overheadPlanned;

  /// التكاليف المحملة على المشروع (الفعلية).
  final double overheadActual;

  /// التكاليف المحملة المعتمدة (الفعلية إن وُجدت، وإلا المخططة).
  double get overheadEffective =>
      overheadActual > 0 ? overheadActual : overheadPlanned;

  /// الإجمالي الشامل المخطط (البنود + التكاليف المحملة على المشروع).
  double get grandTotal => total + overheadPlanned;

  /// الإجمالي الشامل الفعلي (البنود + التكاليف المحملة الفعلية).
  double get grandActualTotal => actualTotal + overheadActual;

  /// الإجمالي الشامل المعتمد للمشروع.
  double get grandEffectiveTotal =>
      (effectiveTotal > 0 ? effectiveTotal : total) + overheadEffective;

  bool get hasCosts => (costedItemCount > 0 && total > 0) || overheadPlanned > 0;

  bool get hasActual =>
      (actualItemCount > 0 && actualTotal > 0) || overheadActual > 0;

  bool get hasOverhead => overheadPlanned > 0 || overheadActual > 0;

  /// هل للمشروع تكاليف مفصّلة بأسطر؟
  bool get hasLines => lineCount > 0 || actualLineCount > 0;

  /// المبلغ الذي يُعرض على أنه «إجمالي تكلفة بنود المشروع».
  double get displayTotal => effectiveTotal > 0 ? effectiveTotal : total;

  /// الإجمالي الشامل للعرض (شاملًا التكاليف المحملة على المشروع).
  double get displayGrandTotal =>
      grandEffectiveTotal > 0 ? grandEffectiveTotal : grandTotal;

  Map<String, double> get displayBreakdown =>
      hasActual ? actualBreakdown : breakdown;

  ProjectCostTotals withOverhead({
    required double planned,
    required double actual,
  }) {
    return ProjectCostTotals(
      breakdown: breakdown,
      total: total,
      itemCount: itemCount,
      costedItemCount: costedItemCount,
      actualBreakdown: actualBreakdown,
      actualTotal: actualTotal,
      effectiveBreakdown: effectiveBreakdown,
      effectiveTotal: effectiveTotal,
      actualItemCount: actualItemCount,
      lineCount: lineCount,
      actualLineCount: actualLineCount,
      overheadPlanned: planned < 0 ? 0 : planned,
      overheadActual: actual < 0 ? 0 : actual,
    );
  }

  /// حقول جاهزة للكتابة في وثيقة المشروع.
  Map<String, dynamic> toFields() {
    final fields = <String, dynamic>{
      // المخطط على البنود.
      for (final category in ProjectCosts.categories)
        category.totalField: breakdown[category.key] ?? 0,
      ProjectCosts.totalField: total,

      // الفعلي على البنود.
      for (final category in ProjectCosts.categories)
        category.actualField: actualBreakdown[category.key] ?? 0,
      ProjectCosts.actualTotalField: actualTotal,

      // المعتمد على البنود.
      ProjectCosts.effectiveTotalField:
          effectiveTotal > 0 ? effectiveTotal : total,

      // التكاليف المحملة على المشروع والإجمالي الشامل.
      ProjectCosts.overheadPlannedField: overheadPlanned,
      ProjectCosts.overheadActualField: overheadActual,
      ProjectCosts.overheadEffectiveField: overheadEffective,
      ProjectCosts.grandTotalField: grandTotal,
      ProjectCosts.grandActualField: grandActualTotal,
      ProjectCosts.grandEffectiveField: grandEffectiveTotal,

      'costsSource': 'auto_from_items',
      'costsItemCount': costedItemCount,
      'costsActualItemCount': actualItemCount,
      'costsProjectItemCount': itemCount,
      'costsLineCount': lineCount,
      'actualCostsLineCount': actualLineCount,
      'costsUpdatedAt': FieldValue.serverTimestamp(),
    };

    return fields;
  }

  static ProjectCostTotals empty() {
    final zero = _zeroBreakdown();

    return ProjectCostTotals(
      breakdown: zero,
      total: 0,
      itemCount: 0,
      costedItemCount: 0,
      actualBreakdown: zero,
      effectiveBreakdown: zero,
    );
  }

  /// تجميع التكاليف من قائمة بنود (خرائط بيانات).
  static ProjectCostTotals fromItems(
    Iterable<Map<String, dynamic>> items, {
    double overheadPlanned = 0,
    double overheadActual = 0,
  }) {
    final breakdown = _zeroBreakdown();
    final actualBreakdown = _zeroBreakdown();
    final effectiveBreakdown = _zeroBreakdown();

    double total = 0;
    double actualTotal = 0;
    double effectiveTotal = 0;

    int costed = 0;
    int actuals = 0;
    int count = 0;
    int lineCount = 0;
    int actualLineCount = 0;

    for (final item in items) {
      count++;

      final planned = ProjectCosts.breakdownOf(item);
      final actual = ProjectCosts.actualBreakdownOf(item);
      final effective = ProjectCosts.effectiveBreakdownOf(item);

      if (ProjectCosts.totalOf(item) > 0) costed++;
      if (ProjectCosts.hasActualValues(item)) actuals++;

      lineCount += _count(item['costsLineCount']);
      actualLineCount += _count(item['actualCostsLineCount']);

      for (final category in ProjectCosts.categories) {
        final key = category.key;

        breakdown[key] = (breakdown[key] ?? 0) + (planned[key] ?? 0);
        actualBreakdown[key] =
            (actualBreakdown[key] ?? 0) + (actual[key] ?? 0);
        effectiveBreakdown[key] =
            (effectiveBreakdown[key] ?? 0) + (effective[key] ?? 0);

        total += planned[key] ?? 0;
        actualTotal += actual[key] ?? 0;
        effectiveTotal += effective[key] ?? 0;
      }
    }

    return ProjectCostTotals(
      breakdown: breakdown,
      total: total,
      itemCount: count,
      costedItemCount: costed,
      actualBreakdown: actualBreakdown,
      actualTotal: actualTotal,
      effectiveBreakdown: effectiveBreakdown,
      effectiveTotal: effectiveTotal,
      actualItemCount: actuals,
      lineCount: lineCount,
      actualLineCount: actualLineCount,
      overheadPlanned: overheadPlanned < 0 ? 0 : overheadPlanned,
      overheadActual: overheadActual < 0 ? 0 : overheadActual,
    );
  }

  static int _count(dynamic value) => value is num ? value.toInt() : 0;

  static Map<String, double> _zeroBreakdown() {
    return <String, double>{
      for (final category in ProjectCosts.categories) category.key: 0.0,
    };
  }
}

// ============================================================
// مزامنة تكاليف المشروع مع بنوده + التكاليف المحملة عليه
// ============================================================

class ProjectCostSync {
  ProjectCostSync._();

  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  /// قراءة بنود المشروع والتكاليف المحملة عليه وحساب مجاميعه.
  static Future<ProjectCostTotals> totalsFor(String projectId) async {
    final items = await _firestore
        .collection('items')
        .where('projectId', isEqualTo: projectId)
        .get();

    double overheadPlanned = 0;
    double overheadActual = 0;

    try {
      final overheads = await _firestore
          .collection('project_overhead_costs')
          .where('projectId', isEqualTo: projectId)
          .get();

      for (final doc in overheads.docs) {
        final data = doc.data();
        overheadPlanned += ProjectCosts.nonNegative(data['plannedAmount']);
        overheadActual += ProjectCosts.nonNegative(data['actualAmount']);
      }
    } catch (_) {
      // لا يُفشل حساب البنود إذا لم تتوفر مجموعة التكاليف المحملة بعد.
    }

    return ProjectCostTotals.fromItems(
      items.docs.map((doc) => doc.data()),
      overheadPlanned: overheadPlanned,
      overheadActual: overheadActual,
    );
  }

  /// حساب تكاليف المشروع وكتابتها في وثيقة المشروع.
  static Future<ProjectCostTotals> applyTotals(
    String projectId, {
    WriteBatch? batch,
  }) async {
    final totals = await totalsFor(projectId);

    final fields = totals.toFields();

    if (batch != null) {
      batch.set(
        _firestore.collection('projects').doc(projectId),
        fields,
        SetOptions(merge: true),
      );
    } else {
      await _firestore
          .collection('projects')
          .doc(projectId)
          .set(fields, SetOptions(merge: true));
    }

    return totals;
  }
}
