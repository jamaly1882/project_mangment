import 'package:flutter_test/flutter_test.dart';

import 'package:azal/features/admin/final_statement_pdf.dart';

// ============================================================
// اختبارات حسابات «المستخلص النهائي» (مخالصة ختامية)
// الأعمال المنجزة، بدل الإشراف، ضمان الصيانة، الدفعة المقدمة،
// الخصميات، وإجمالي المبلغ المستحق.
// ============================================================

void main() {
  FinalStatementData buildData({
    double supervision = 3,
    double maintenance = 5,
    double advance = 20,
    double other = 0,
  }) {
    return FinalStatementData(
      projectName: 'مشروع اختبار',
      projectCode: '133',
      governorateName: 'صنعاء',
      doneDateText: '1448/4/10',
      supervisionPercent: supervision,
      maintenancePercent: maintenance,
      advancePercent: advance,
      otherDeductions: other,
      previousFrom: 0,
      previousTo: 0,
      items: <FinalStatementItem>[
        FinalStatementItem(
          index: 1,
          name: 'أعمال ردم بمواد مستعارة',
          unit: 'م3',
          contractQuantity: 100,
          unitPrice: 10,
          executedQuantity: 50,
        ),
        FinalStatementItem(
          index: 2,
          name: 'فرش طبقة أساس',
          unit: 'م3',
          contractQuantity: 10,
          unitPrice: 200,
          executedQuantity: 2,
        ),
        FinalStatementItem(
          index: 3,
          name: 'بند لم يبدأ تنفيذه',
          unit: 'م',
          contractQuantity: 40,
          unitPrice: 5,
          executedQuantity: 0,
        ),
      ],
    );
  }

  test('إجمالي الأعمال المنجزة = مجموع (المنفذ × سعر الوحدة)', () {
    final data = buildData();
    // 50×10 + 2×200 + 0×5 = 900
    expect(data.doneTotal, 900);
  });

  test('أعمدة السابق والحالي: السابق صفر والحالي كل المنفذ', () {
    final data = buildData();
    expect(data.previousTotal, 0);
    for (final item in data.items) {
      expect(item.previousQuantity, 0);
      expect(item.previousTotal, 0);
      expect(item.currentQuantity, item.executedQuantity);
      expect(item.currentTotal, item.executedTotal);
    }
  });

  test('الإجمالي قبل الخصميات = المنجز + بدل الإشراف', () {
    final data = buildData();
    expect(data.supervisionAmount, closeTo(27, 0.001)); // 3% من 900
    expect(data.grossTotal, closeTo(927, 0.001));
  });

  test('الخصميات = ضمان الصيانة + الدفعة المقدمة + السابق + أخرى', () {
    final data = buildData(other: 100);
    expect(data.maintenanceAmount, closeTo(46.35, 0.001)); // 5% من 927
    expect(data.advanceAmount, closeTo(185.4, 0.001)); // 20% من 927
    expect(data.totalDeductions, closeTo(331.75, 0.001));
  });

  test('المبلغ المستحق = الإجمالي قبل الخصميات − الخصميات', () {
    final data = buildData(other: 100);
    expect(data.netPayable, closeTo(595.25, 0.001));
  });

  test('نسب معدلة تُحتسب فورًا', () {
    final data = buildData(supervision: 0, maintenance: 0, advance: 0);
    expect(data.grossTotal, 900);
    expect(data.totalDeductions, 0);
    expect(data.netPayable, 900);
  });
}
