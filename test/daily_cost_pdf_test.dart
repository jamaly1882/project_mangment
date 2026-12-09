import 'package:azal/features/assignment/daily_cost_pdf_page.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('ينشئ ملف PDF عربياً بنص مضمّن حتى عند عدم وجود بنود', () async {
    final bytes = await buildDailyCostPdf(
      projectName: 'مشروع تجريبي',
      items: const [],
      generatedAt: DateTime(2026, 12, 8, 8, 49),
    );
    final pdf = String.fromCharCodes(bytes);
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    expect(pdf, contains('/FontFile2'));
    expect(pdf, contains('/Amiri-Regular'));
    expect(pdf, contains('/Amiri-Bold'));
    // النص أصبح متجهياً قابلاً للطباعة الحادة بدلاً من صور سطور مرسومة.
    expect(pdf, isNot(matches(RegExp(r'/Subtype\s*/Image'))));
  });

  test('ينشئ تقريراً متعدد الصفحات للبنود والتكاليف الفعلية', () async {
    final bytes = await buildDailyCostPdf(
      projectName: 'مشروع تجريبي (A-12)',
      generatedAt: DateTime(2026, 12, 8),
      items: List.generate(30, (i) => {
        'itemDefinitionName': 'بند $i',
        'rawMaterialsActualCost': 100,
        'rawMaterialActualLines': [
          {'materialName': 'أسمنت', 'unit': 'كيس', 'quantity': 10, 'unitPrice': 10},
        ],
      }),
    );
    final pdf = String.fromCharCodes(bytes);
    expect(pdf, startsWith('%PDF-'));
    expect(RegExp(r'/Type\s*/Page\b').allMatches(pdf).length, greaterThan(1));
    expect(pdf, contains('/FontFile2'));
  });

  test('يتعامل مع جميع أقسام التكلفة والأسطر المستبعدة والنصوص المختلطة', () async {
    final bytes = await buildDailyCostPdf(
      projectName: 'مشروع الخمسين\u200f',
      generatedAt: DateTime(2024, 12, 25, 8, 49),
      items: [
        {
          'itemDefinitionName': 'أعمال الخرسانة والحديد (B-3)',
          'rawMaterialsActualCost': 420000,
          'nonRawMaterialsActualCost': 6330,
          'equipmentActualCost': 620,
          'laborActualCost': 41490,
          'driversSupervisorsActualCost': 3000,
          'otherExpensesActualCost': 500.5,
          'rawMaterialActualLines': [
            {
              'materialName': 'حديد تسليح',
              'unit': 'طن',
              'quantity': 12,
              'unitPrice': 35000,
            },
          ],
          'nonRawMaterialActualLines': [
            {
              'materialName': 'ديزل',
              'unit': 'لتر',
              'quantity': 21.1,
              'unitPrice': 300,
            },
          ],
          'equipmentActualLines': [
            {
              'equipmentType': 'حفارة',
              'count': 1,
              'unit': 'ساعة',
              'unitPrice': 620,
              'quantity': 1,
            },
          ],
          'laborActualLines': [
            {
              'job': 'نجار مسلّح',
              'wageBasis': 'يومي',
              'count': 3,
              'wage': 13830,
              'duration': 1,
            },
          ],
          'driversSupervisorsActualLines': [
            {
              'job': 'سائق شاحنة',
              'wageBasis': 'يومي',
              'count': 1,
              'wage': 3000,
              'duration': 1,
            },
          ],
          'otherExpenseActualLines': [
            {
              'expenseName': 'نقل وفحص مواد',
              'unit': 'مقطوعية',
              'unitPrice': 500.5,
              'quantity': 1,
            },
            {
              'expenseName': 'سطر مستبعد',
              'unit': 'مقطوعية',
              'unitPrice': 999,
              'quantity': 1,
              'excluded': true,
            },
          ],
        },
      ],
    );
    final pdf = String.fromCharCodes(bytes);
    expect(pdf, startsWith('%PDF-'));
    expect(pdf, contains('/Amiri-Regular'));
    expect(pdf, contains('/Amiri-Bold'));
  });
}
