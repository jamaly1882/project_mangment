import 'package:flutter_test/flutter_test.dart';
import 'package:azal/core/services/supervisor_cost_lines.dart';
import 'package:azal/core/services/unit_analysis_seed.dart';
import 'package:azal/core/utils/cost_lines.dart';

void main() {
  test('يظهر اختيار المدير فقط دون بقية أسعار التحليل', () {
    final planned = CostLines(UnitAnalysisSeed.lines);
    final schema = CostLineSchema.of(CostLineKind.rawMaterial);
    final first = planned[CostLineKind.rawMaterial].first;
    final second = planned[CostLineKind.rawMaterial][1];
    first[CostLineSchema.pickedKey] = true;
    second[CostLineSchema.pickedKey] = false;
    final names = SupervisorCostLines.selectedNames(
      planned,
      isSanaaScope: true,
    );
    expect(names[CostLineKind.rawMaterial], [first[schema.titleKey]]);
    expect(names[CostLineKind.labor], isEmpty);
  });

  test('أسماء مرجع صنعاء لا تصنف تلقائيًا تكاليف أمانة العاصمة', () {
    final kind = CostLineKind.rawMaterial;
    final row = UnitAnalysisSeed.rowsOf(kind).first;
    final planned = CostLines({
      kind: [buildCostLine(kind: kind, label: row.name, price: row.amount)],
    });

    expect(
      SupervisorCostLines.selectedNames(planned)[kind],
      [row.name],
    );
    expect(
      SupervisorCostLines.selectedNames(planned, isSanaaScope: true)[kind],
      isEmpty,
    );
  });

  test('الأسطر المخصصة والقديمة تبقى متاحة والأسطر الملغاة لا تظهر', () {
    final planned = CostLines({
      CostLineKind.rawMaterial: [
        buildCostLine(kind: CostLineKind.rawMaterial, label: 'مادة مخصصة', price: 10),
        {...buildCostLine(kind: CostLineKind.rawMaterial, label: 'ملغاة', price: 4),
          CostLineSchema.pickedKey: false},
      ],
    });
    expect(SupervisorCostLines.selectedNames(planned)[CostLineKind.rawMaterial],
        ['مادة مخصصة']);
  });

  test('السعر من البند والكميات السابقة محفوظة والأسطر الجديدة بلا كمية', () {
    final planned = CostLines({CostLineKind.rawMaterial: [
      {...buildCostLine(kind: CostLineKind.rawMaterial, label: 'أسمنت', price: 20),
        CostLineSchema.pickedKey: true},
      {...buildCostLine(kind: CostLineKind.rawMaterial, label: 'مادة جديدة', price: 30),
        CostLineSchema.pickedKey: true},
    ]});
    final actual = CostLines({CostLineKind.rawMaterial: [
      {...buildCostLine(kind: CostLineKind.rawMaterial, label: 'أسمنت', price: 10),
        'quantity': 3},
      {...buildCostLine(kind: CostLineKind.rawMaterial, label: 'سابق', price: 5),
        'quantity': 2},
    ]});
    final lines = SupervisorCostLines.prepare(planned: planned, actual: actual)
        [CostLineKind.rawMaterial];
    expect(lines.first['quantity'], 3);
    expect(lines.first['unitPrice'], 20);
    expect(lines.first[CostLineSchema.costKey], 60);
    expect(lines.firstWhere((e) => e['materialName'] == 'سابق')['quantity'], 2);
    expect(lines.firstWhere((e) => e['materialName'] == 'مادة جديدة')['quantity'], 0);
  });
}
