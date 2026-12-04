import 'package:azal/core/utils/costs.dart';
import 'package:azal/features/accounting/project_planning_budget.dart';
import 'package:flutter_test/flutter_test.dart';

// ============================================================
// اختبارات الموازنة التخطيطية للمشروع ومقارنتها بالمنصرف الفعلي
// ============================================================

void main() {
  group('ProjectPlanningBudget', () {
    test('يحسب إجمالي الموازنة التخطيطية والفائض/التجاوز', () {
      const budget = ProjectPlanningBudget(
        projectId: 'p1',
        projectCode: 'PRJ-01',
        projectName: 'مشروع طرق',
        contractRevenue: 1000000,
        plannedByCategory: <String, double>{
          ProjectCosts.rawMaterials: 300000,
          ProjectCosts.nonRawMaterials: 100000,
          ProjectCosts.equipment: 150000,
          ProjectCosts.labor: 120000,
          ProjectCosts.driversSupervisors: 80000,
          ProjectCosts.otherExpenses: 50000,
        },
        plannedOverhead: 100000,
        contingencyReserve: 50000,
      );

      expect(budget.plannedDirectTotal, 800000);
      expect(budget.plannedGrandTotal, 950000);
      expect(budget.plannedProfit, 50000);

      final lines = budget.compareWithActual(
        actualByCategory: <String, double>{
          ProjectCosts.rawMaterials: 320000,
          ProjectCosts.nonRawMaterials: 90000,
        },
        actualOverhead: 110000,
      );

      expect(lines.length, 7); // 6 أقسام + التكاليف غير المحملة
      expect(lines.first.key, ProjectCosts.rawMaterials);
      expect(lines.first.isOverBudget, isTrue);
      expect(lines.first.variance, -20000);

      expect(lines[1].key, ProjectCosts.nonRawMaterials);
      expect(lines[1].isOverBudget, isFalse);
      expect(lines[1].variance, 10000);

      expect(lines.last.key, 'overhead');
      expect(lines.last.isOverBudget, isTrue);
      expect(lines.last.variance, -10000);
    });

    test('fromMap / toMap يحافظ على البيانات والأقسام الستة', () {
      const original = ProjectPlanningBudget(
        projectId: 'p2',
        projectCode: 'P2',
        projectName: 'نفق',
        contractRevenue: 500000,
        plannedByCategory: <String, double>{
          ProjectCosts.rawMaterials: 200000,
          ProjectCosts.labor: 50000,
        },
        plannedOverhead: 40000,
        contingencyReserve: 10000,
        notes: 'موازنة أولية',
      );

      final roundtrip = ProjectPlanningBudget.fromMap('p2', original.toMap());
      expect(roundtrip.projectId, 'p2');
      expect(roundtrip.contractRevenue, 500000);
      expect(roundtrip.plannedByCategory[ProjectCosts.rawMaterials], 200000);
      expect(roundtrip.plannedByCategory[ProjectCosts.labor], 50000);
      expect(roundtrip.plannedOverhead, 40000);
      expect(roundtrip.contingencyReserve, 10000);
      expect(roundtrip.notes, 'موازنة أولية');
    });
  });
}
