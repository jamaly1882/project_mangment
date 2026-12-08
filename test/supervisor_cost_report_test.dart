import 'package:flutter_test/flutter_test.dart';
import 'package:azal/core/utils/supervisor_cost_report.dart';

void main() {
  test('التراكمي من فعلي البنود والفترة من الحركة مع عزل المشاريع', () {
    final report = SupervisorCostReport.calculate(
      items: [
        {'projectId': 'a', 'rawMaterialsActualCost': 60, 'laborActualCost': 40, 'rawMaterialsCost': 999},
        {'projectId': 'b', 'rawMaterialsActualCost': 1000},
      ],
      changes: [
        {'projectId': 'a', 'kind': 'supervisor', 'amount': 25, 'createdAt': DateTime(2026, 12, 8, 10)},
        {'projectId': 'a', 'kind': 'supervisor', 'amount': -5, 'createdAt': DateTime(2026, 12, 8, 12)},
        {'projectId': 'a', 'kind': 'price', 'amount': 7, 'createdAt': DateTime(2026, 12, 8, 15)},
        {'projectId': 'a', 'kind': 'supervisor', 'amount': 80, 'createdAt': DateTime(2026, 12, 9)},
        {'projectId': 'b', 'kind': 'supervisor', 'amount': 200, 'createdAt': DateTime(2026, 12, 8)},
      ],
      projectId: 'a', start: DateTime(2026, 12, 8), endExclusive: DateTime(2026, 12, 9),
    );
    expect(report.actual, 100);
    expect(report.supervisorChange, 20);
    expect(report.priceChange, 7);
  });

  test('الصفر الفعلي لا يستبدل بالمخطط', () {
    final report = SupervisorCostReport.calculate(
      items: [{'projectId': 'a', 'rawMaterialsActualCost': 0, 'rawMaterialsCost': 900}],
      changes: [],
    );
    expect(report.actual, 0);
  });
}
