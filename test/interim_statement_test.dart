import 'package:flutter_test/flutter_test.dart';

import 'package:azal/features/admin/interim_statement_pdf.dart';

// ============================================================
// اختبارات حسابات «المستخلص الجاري» (جداول قياس الأعمال المنفذة)
// متوسط العرض، الإجمالي = الطول × متوسط العرض × متوسط الارتفاع،
// الإجمالي اليدوي (سالب للخصم مثل تخصم حجم الفتحة)، ومجموع المقطع.
// ============================================================

void main() {
  test('متوسط العرض = (العرض السفلي + العرض العلوي) / 2', () {
    expect(interimRowWidthAvg(1.2, 1.2), closeTo(1.2, 0.0001));
    expect(interimRowWidthAvg(0.8, 1.0), closeTo(0.9, 0.0001));
    expect(interimRowWidthAvg(1.2, 0.82), closeTo(1.01, 0.0001));
  });

  test('الإجمالي = الطول × متوسط العرض × متوسط الارتفاع', () {
    // 16.7 × 1.2 × 0.8 = 16.032 كما في النموذج الورقي.
    expect(
      interimRowTotal(
        length: 16.7,
        widthBottom: 1.2,
        widthTop: 1.2,
        heightAvg: 0.8,
      ),
      closeTo(16.03, 0.01),
    );
    // 1.5 × 1.01 × 2.1 = 3.18 كما في النموذج.
    expect(
      interimRowTotal(
        length: 1.5,
        widthBottom: 1.2,
        widthTop: 0.82,
        heightAvg: 2.1,
      ),
      closeTo(3.18, 0.001),
    );
  });

  test('الإجمالي اليدوي يتجاوز الحساب — ويُقبل سالبًا للخصم', () {
    expect(
      interimRowTotal(
        length: 10,
        widthBottom: 1,
        widthTop: 1,
        heightAvg: 1,
        manualTotal: -1.09,
      ),
      closeTo(-1.09, 0.0001),
    );
    expect(
      interimRowTotal(
        length: 10,
        widthBottom: 1,
        widthTop: 1,
        heightAvg: 1,
        manualTotal: 7.5,
      ),
      closeTo(7.5, 0.0001),
    );
  });

  test('مجموع المقطع يجمع الإجماليات ويخصم السالبة', () {
    final section = InterimMeasurementSection(
      title: 'الجدار الساند عند المحطة 0+038 — 0+055',
      lines: <InterimMeasurementLine>[
        const InterimMeasurementLine(
          index: 1,
          work: 'أعمال الحفر الانشائي',
          unit: 'م3',
          length: 16.7,
          widthBottom: 1.2,
          widthTop: 1.2,
          heightAvg: 0.8,
          total: 16.03,
          note: '',
        ),
        const InterimMeasurementLine(
          index: 2,
          work: 'البناء بالحجر المقلفع',
          unit: 'م3',
          length: 16.7,
          widthBottom: 1.2,
          widthTop: 1.2,
          heightAvg: 0.8,
          total: 16.0,
          note: '',
        ),
        const InterimMeasurementLine(
          index: 3,
          work: 'تخصم حجم الفتحة',
          unit: 'م3',
          length: 0,
          widthBottom: 0,
          widthTop: 0,
          heightAvg: 0,
          total: -1.09,
          note: 'خصم',
        ),
      ],
    );

    expect(section.sectionTotal, closeTo(30.94, 0.001));
  });

  test('الإجمالي الكلي = مجموع مجموعات المقاطع', () {
    const sectionA = InterimMeasurementSection(
      title: 'أ',
      lines: <InterimMeasurementLine>[
        InterimMeasurementLine(
          index: 1,
          work: 'سطر',
          unit: 'م3',
          length: 2,
          widthBottom: 1,
          widthTop: 1,
          heightAvg: 1,
          total: 2,
          note: '',
        ),
      ],
    );
    const sectionB = InterimMeasurementSection(
      title: 'ب',
      lines: <InterimMeasurementLine>[
        InterimMeasurementLine(
          index: 1,
          work: 'سطر',
          unit: 'م3',
          length: 3,
          widthBottom: 1,
          widthTop: 1,
          heightAvg: 1,
          total: 3,
          note: '',
        ),
      ],
    );

    const data = InterimStatementPdfData(
      projectName: 'مشروع اختبار',
      governorateName: 'صنعاء',
      serialText: '2',
      dayName: 'الأحد',
      dateGregorian: '2026/12/28',
      dateHijri: '1448/7/9',
      sections: <InterimMeasurementSection>[sectionA, sectionB],
    );

    expect(data.grandTotal, closeTo(5, 0.0001));
  });
}
