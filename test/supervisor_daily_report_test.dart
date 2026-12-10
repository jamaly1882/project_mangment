import 'package:azal/core/utils/supervisor_daily_report.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('يجهز تكاليف المشرف الفعلية وحركة يوم التقرير فقط', () {
    final snapshot = buildSupervisorDailyReportSnapshot(
      projectId: 'p1',
      reportDate: DateTime(2026, 12, 10),
      items: [
        {
          'id': 'i1',
          'projectId': 'p1',
          'itemDefinitionName': 'إعادة تأهيل الطريق',
          'unit': 'م²',
          'rawMaterialActualLines': [
            {
              'materialName': 'أسفلت',
              'unit': 'طن',
              'unitPrice': 100,
              'quantity': 3,
            },
            // A seeded row without a quantity must not be presented as a cost.
            {'materialName': 'بيتومين', 'unitPrice': 200, 'quantity': 0},
          ],
          'rawMaterialsActualCost': 300,
          'actualCostsBy': 'supervisor-1',
          'actualCostsUpdatedAt': DateTime(2026, 12, 10, 9),
        },
      ],
      changes: [
        {
          'projectId': 'p1',
          'itemId': 'i1',
          'kind': 'supervisor',
          'amount': 300,
          'createdAt': DateTime(2026, 12, 10, 10),
        },
        {
          'projectId': 'p1',
          'itemId': 'i1',
          'kind': 'supervisor',
          'amount': 99,
          'createdAt': DateTime(2026, 12, 9, 10),
        },
      ],
    );

    expect(snapshot['supervisorCostSummary']['dailyChange'], 300);
    expect(snapshot['supervisorCostSummary']['actualTotal'], 300);
    final items = snapshot['supervisorCostItems'] as List;
    expect(items, hasLength(1));
    expect(items.single['itemName'], 'إعادة تأهيل الطريق');
    final lines = items.single['lines'] as List;
    expect(lines, hasLength(1));
    expect(lines.single['description'], 'أسفلت');
    expect(lines.single['cost'], 300);
    final dailyChanges = snapshot['supervisorCostChanges'] as List;
    expect(dailyChanges, hasLength(1));
    expect(dailyChanges.single['amount'], 300);
  });
}
