import 'package:flutter_test/flutter_test.dart';

import 'package:azal/core/utils/costs.dart';

// ============================================================
// ما إذا كان البند «مفتوحًا» أي لم يُدخل له أي تكلفة بعد:
// تُستعمل هذه الحالة لعرض ملصق «بنود مفتوحة» في قائمة البنود
// ============================================================

void main() {
  group('ProjectCosts.hasCostData', () {
    test('بند بلا بيانات تكلفة لا يُعدّ مفتوحًا', () {
      expect(ProjectCosts.hasCostData(null), isFalse);
      expect(ProjectCosts.hasCostData(<String, dynamic>{}), isFalse);
    });

    test('إجمالي مخطط أو تكلفة وحدة يعتبران تكلفة', () {
      expect(
        ProjectCosts.hasCostData(<String, dynamic>{'totalCost': 100}),
        isTrue,
      );
      expect(
        ProjectCosts.hasCostData(<String, dynamic>{
          'rawMaterialsUnitCost': 100,
        }),
        isTrue,
      );
    });

    test('تكلفة فعلية أو منفذة أو أسطر مفصّلة تعتبر تكلفة', () {
      expect(
        ProjectCosts.hasCostData(<String, dynamic>{
          'rawMaterialsActualCost': 50,
        }),
        isTrue,
      );
      expect(
        ProjectCosts.hasCostData(<String, dynamic>{
          ProjectCosts.executedCostField: 10,
        }),
        isTrue,
      );
      expect(
        ProjectCosts.hasCostData(<String, dynamic>{
          'costsLineCount': 2,
        }),
        isTrue,
      );
    });
  });
}
