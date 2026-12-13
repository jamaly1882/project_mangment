import 'package:flutter_test/flutter_test.dart';

import 'package:azal/core/services/project_cost_sync.dart';
import 'package:azal/core/utils/costs.dart';

// ============================================================
// تجميع تكاليف المشروع من بنوده (الأقسام الستة) + تكاليف غير محملة على البنود:
// مخطط (إدخال مدير المشروع) / فعلي (تسجيل مشرف البند) / معتمد
// ============================================================

void main() {
  group('ProjectCostTotals.fromItems', () {
    test('يجمع التكاليف المخططة من البنود (الستة + التوافق مع القديم)', () {
      final totals = ProjectCostTotals.fromItems([
        <String, dynamic>{'rawMaterialsCost': 100.0, 'laborCost': 50.0},
        <String, dynamic>{
          'equipmentCost': 200.0,
          'nonRawMaterialsCost': 25.0,
          'driversSupervisorsCost': 30.0,
          'otherExpensesCost': 15.0,
        },
      ]);

      expect(totals.total, 420.0);
      expect(totals.breakdown[ProjectCosts.rawMaterials], 100.0);
      expect(totals.breakdown[ProjectCosts.nonRawMaterials], 25.0);
      expect(totals.breakdown[ProjectCosts.driversSupervisors], 30.0);
      expect(totals.breakdown[ProjectCosts.otherExpenses], 15.0);
      expect(totals.itemCount, 2);
      expect(totals.costedItemCount, 2);
      expect(totals.hasActual, isFalse);
      expect(totals.displayTotal, 420.0);
    });

    test('يدخل صافي ضريبة المعدات في بند المشروع وإجماليه المخطط', () {
      final totals = ProjectCostTotals.fromItems([
        <String, dynamic>{
          'itemId': 'i1',
          'contractQuantity': 10,
          'equipmentCost': 345.0,
          'equipmentTaxRate': 15.0,
          'equipmentTaxAmount': 45.0,
          'totalCost': 545.0,
        },
      ]);

      expect(totals.breakdown[ProjectCosts.equipment], 345.0);
      expect(totals.total, 545.0);
      expect(totals.grandPlannedTotal, 545.0);
    });

    test('يدعم الحقول القديمة materialsCost و fuelCost عند التجميع', () {
      final totals = ProjectCostTotals.fromItems([
        <String, dynamic>{'materialsCost': 100.0, 'fuelCost': 25.0},
      ]);

      expect(totals.total, 125.0);
      expect(totals.breakdown[ProjectCosts.rawMaterials], 100.0);
      expect(totals.breakdown[ProjectCosts.nonRawMaterials], 25.0);
    });

    test('الفعلي يعتمَد قسمًا قسمًا والإجمالي يتبعه', () {
      final totals = ProjectCostTotals.fromItems([
        <String, dynamic>{
          'rawMaterialsCost': 100.0,
          'rawMaterialsActualCost': 120.0,
          'laborCost': 10.0,
        },
        <String, dynamic>{'nonRawMaterialsCost': 40.0},
      ]);

      expect(totals.total, 150.0);
      expect(totals.actualTotal, 120.0);
      // 120 (فعلي بدل مخططها) + 10 (لا فعلي لها) + 40
      expect(totals.effectiveTotal, 170.0);
      expect(totals.actualItemCount, 1);
      expect(totals.displayTotal, 170.0);
      expect(totals.hasActual, isTrue);
    });

    test('يجمع التكاليف غير المحملة على البنود ضمن الإجمالي الكلي للمشروع', () {
      final totals = ProjectCostTotals.fromItems(
        [
          <String, dynamic>{'rawMaterialsCost': 1000.0},
        ],
        overheadItems: [
          <String, dynamic>{
            'plannedCost': 300.0,
            'actualCost': 350.0,
          },
          <String, dynamic>{
            'plannedCost': 200.0,
          },
        ],
      );

      expect(totals.total, 1000.0);
      expect(totals.overheadPlannedTotal, 500.0);
      expect(totals.overheadActualTotal, 350.0);
      expect(totals.overheadEffectiveTotal, 550.0);
      expect(totals.overheadCount, 2);
      expect(totals.hasOverhead, isTrue);
      expect(totals.grandPlannedTotal, 1500.0);
      expect(totals.grandEffectiveTotal, 1550.0);
    });

    test('بند بلا تكلفة لا يدخل ضمن البنود المكلفة', () {
      final totals = ProjectCostTotals.fromItems([
        <String, dynamic>{'rawMaterialsCost': 0.0},
        <String, dynamic>{'rawMaterialsCost': 5.0},
      ]);

      expect(totals.itemCount, 2);
      expect(totals.costedItemCount, 1);
      expect(totals.total, 5.0);
    });

    test('قائمة فارغة تعيد أصفارًا آمنة', () {
      final totals =
          ProjectCostTotals.fromItems(const <Map<String, dynamic>>[]);

      expect(totals.total, 0);
      expect(totals.actualTotal, 0);
      expect(totals.itemCount, 0);
      expect(totals.hasCosts, isFalse);
      expect(totals.displayTotal, 0);
    });

    test('empty() آمن قبل وصول البيانات', () {
      final totals = ProjectCostTotals.empty();

      expect(totals.total, 0);
      expect(totals.displayTotal, 0);
      expect(totals.hasCosts, isFalse);
      expect(totals.breakdown['labor'], 0.0);
    });

    test('يجمع عدد أسطر التكلفة المخططة والفعلية', () {
      final totals = ProjectCostTotals.fromItems([
        <String, dynamic>{'rawMaterialsCost': 10.0, 'costsLineCount': 3},
        <String, dynamic>{
          'laborCost': 20.0,
          'costsLineCount': 2,
          'actualCostsLineCount': 4,
        },
        <String, dynamic>{'nonRawMaterialsCost': 5.0},
      ]);

      expect(totals.lineCount, 5);
      expect(totals.actualLineCount, 4);
      expect(totals.hasLines, isTrue);
    });

    test('toFields يحتوي مجاميع المخطط والفعلي والمعتمد وغير المحملة', () {
      final totals = ProjectCostTotals.fromItems(
        [
          <String, dynamic>{
            'rawMaterialsCost': 100.0,
            'rawMaterialsActualCost': 120.0,
          },
        ],
        overheadItems: [
          <String, dynamic>{'plannedCost': 50.0, 'actualCost': 60.0},
        ],
      );

      final fields = totals.toFields();

      expect(fields['rawMaterialsCost'], 100.0);
      expect(fields['rawMaterialsActualCost'], 120.0);
      expect(fields['totalCost'], 100.0);
      expect(fields['actualTotalCost'], 120.0);
      expect(fields['effectiveTotalCost'], 120.0);
      expect(fields[ProjectCosts.overheadPlannedField], 50.0);
      expect(fields[ProjectCosts.overheadActualField], 60.0);
      expect(fields[ProjectCosts.grandPlannedField], 150.0);
      expect(fields[ProjectCosts.grandEffectiveField], 180.0);
      expect(fields['costsSource'], 'auto_from_items');
    });
  });
}
