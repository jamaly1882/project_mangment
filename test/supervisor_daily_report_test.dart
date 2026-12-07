import 'package:flutter_test/flutter_test.dart';

import 'package:azal/core/utils/cost_lines.dart';
import 'package:azal/core/utils/costs.dart';
import 'package:azal/core/utils/supervisor_daily_report.dart';

// ============================================================
// التقرير اليومي لمشرف المشروع — من واقع تكاليف البنود
// ============================================================
//
// التقرير لا يجمع سندات صرف ولا ديزل ولا صيانة؛ يقرأ:
//   • الكميات المنفذة يومًا بيوم (item_executions).
//   • أسطر التكاليف الفعلية للبند ومجاميع أقسامها الستة.
//   • الأسطر المخططة (أسعار مدير التكلفة والإنتاج) للمقارنة.
// ومنها يحسب تكلفة ما نُفِّذ في الفترة = تكلفة الوحدة × الكمية المنفذة.

Map<String, dynamic> buildItem({
  String id = 'item-1',
  String projectId = 'project-1',
  String name = 'أعمال الحفر',
  String unit = 'م³',
  double contract = 100,
  double executed = 40,
  double planned = 0,
  double actual = 0,
}) {
  return <String, dynamic>{
    'id': id,
    'projectId': projectId,
    'projectName': 'مشروع طريق إب',
    'itemDefinitionName': name,
    'unit': unit,
    'contractQuantity': contract,
    'executedQuantity': executed,
    // أسطر المواد الأولية الفعلية: أسمنت 1000 × 10 = 10000
    'rawMaterialActualLines': <Map<String, dynamic>>[
      <String, dynamic>{
        'materialName': 'أسمنت',
        'unit': 'كيس',
        'unitPrice': 1000,
        'quantity': 10,
        CostLineSchema.excludedKey: false,
      },
    ],
    'rawMaterialsActualCost':
        actual > 0 ? actual : 10000.0,
    // أسطر مخطط: نفس السطر بسعر أعلى (1200).
    'rawMaterialLines': <Map<String, dynamic>>[
      <String, dynamic>{
        'materialName': 'أسمنت',
        'unit': 'كيس',
        'unitPrice': 1200,
        'quantity': 10,
        CostLineSchema.excludedKey: false,
      },
    ],
    'rawMaterialsCost': planned > 0 ? planned : 12000.0,
    'actualTotalCost': actual > 0 ? actual : 10000.0,
    'totalCost': planned > 0 ? planned : 12000.0,
  };
}

Map<String, dynamic> buildExecution({
  String itemId = 'item-1',
  String projectId = 'project-1',
  double quantity = 10,
  DateTime? at,
}) {
  return <String, dynamic>{
    'itemId': itemId,
    'projectId': projectId,
    'executedQuantity': quantity,
    'createdAt': at ?? DateTime.now(),
  };
}

void main() {
  group('التقرير اليومي من تكاليف البنود', () {
    test('يحسب تكلفة الوحدة وتكلفة الفترة من التكاليف الفعلية', () {
      final report = DailyReport.build(
        items: <Map<String, dynamic>>[buildItem()],
        executions: <Map<String, dynamic>>[
          buildExecution(quantity: 10),
        ],
        from: DateTime.now().subtract(const Duration(days: 1)),
        to: DateTime.now().add(const Duration(days: 1)),
      );

      final item = report.projects.single.items.single;

      // الفعلي 10000 على كمية محسوب عليها 40 → 250 للوحدة.
      expect(item.unitActualCost, 250);
      expect(item.periodQuantity, 10);
      expect(item.periodCost, 2500);
      // المخطط 12000 / 40 = 300 للوحدة.
      expect(item.periodPlannedCost, 3000);
      expect(item.periodVariance, -500);
    });

    test('يستبعد الحركات خارج الفترة', () {
      final report = DailyReport.build(
        items: <Map<String, dynamic>>[buildItem()],
        executions: <Map<String, dynamic>>[
          buildExecution(
            quantity: 10,
            at: DateTime.now().subtract(const Duration(days: 10)),
          ),
          buildExecution(quantity: 5),
        ],
        from: DateTime.now().subtract(const Duration(days: 1)),
        to: DateTime.now().add(const Duration(days: 1)),
      );

      expect(report.executionsCount, 1);
      expect(report.periodQuantity, 5);
      expect(report.projects.single.items.single.periodEntries, 1);
    });

    test('توزيع الأقسام على الفترة يتبع نسبة الكمية المنفذة', () {
      final report = DailyReport.build(
        items: <Map<String, dynamic>>[buildItem()],
        executions: <Map<String, dynamic>>[buildExecution(quantity: 10)],
        from: DateTime.now().subtract(const Duration(days: 1)),
        to: DateTime.now().add(const Duration(days: 1)),
      );

      final breakdown = report.periodBreakdown;

      // 10 من 40 = ربع الحصة: 10000 × 0.25 = 2500.
      expect(breakdown['raw_materials'], 2500);
      expect(report.periodCost, 2500);
    });

    test('بلا حركة: تكلفة الفترة صفر مع بقاء التكلفة الفعلية الكاملة', () {
      final report = DailyReport.build(
        items: <Map<String, dynamic>>[buildItem()],
        executions: const <Map<String, dynamic>>[],
        from: DateTime.now(),
        to: DateTime.now().add(const Duration(days: 1)),
      );

      expect(report.periodCost, 0);
      expect(report.actualTotal, 10000);
      expect(report.activeItemCount, 0);
      expect(report.projects.single.hasActualCosts, isTrue);
    });

    test('تصفية المشروع تستبعد بنود غيره', () {
      final report = DailyReport.build(
        items: <Map<String, dynamic>>[
          buildItem(),
          buildItem(id: 'item-2', projectId: 'project-2', name: 'ردم'),
        ],
        executions: const <Map<String, dynamic>>[],
        from: DateTime.now(),
        to: DateTime.now().add(const Duration(days: 1)),
        projectFilter: 'project-2',
      );

      expect(report.projects.single.projectId, 'project-2');
      expect(report.projects.single.items.single.name, 'ردم');
    });

    test('أسطر التكاليف الفعلية والمخططة تُقرأ بالاسم والسعر', () {
      final item = buildItem();

      final actual = DailyReport.costLinesOf(item, actual: true);
      final planned = DailyReport.costLinesOf(item, actual: false);

      expect(actual.single.label, 'أسمنت');
      expect(actual.single.price, 1000);
      expect(actual.single.cost, 10000);
      expect(actual.single.kind, CostLineKind.rawMaterial);
      expect(planned.single.price, 1200);
    });

    test('يستخدم الكمية التعاقدية إن لم يُنفَّذ شيء لحساب الوحدة', () {
      final report = DailyReport.build(
        items: <Map<String, dynamic>>[buildItem(executed: 0)],
        executions: const <Map<String, dynamic>>[],
        from: DateTime.now(),
        to: DateTime.now().add(const Duration(days: 1)),
      );

      final item = report.projects.single.items.single;

      expect(item.baseQuantity, 100);
      expect(item.unitActualCost, 100);
      expect(ProjectCosts.totalOf(buildItem()), greaterThan(0));
    });
  });
}
