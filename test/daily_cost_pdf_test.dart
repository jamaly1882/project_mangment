import 'package:azal/features/assignment/daily_cost_pdf_page.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('ينشئ ملف PDF عربي حتى عند عدم وجود بنود', () async {
    final bytes = await buildDailyCostPdf(
      projectName: 'مشروع تجريبي', items: [], generatedAt: DateTime(2026, 12, 8),
    );
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });

  test('ينشئ تقريراً متعدد الصفحات للبنود والتكاليف الفعلية', () async {
    final bytes = await buildDailyCostPdf(
      projectName: 'مشروع تجريبي',
      generatedAt: DateTime(2026, 12, 8),
      items: List.generate(30, (i) => {
        'itemDefinitionName': 'بند $i',
        'rawMaterialsActualCost': 100,
        'rawMaterialActualLines': [
          {'materialName': 'أسمنت', 'unit': 'كيس', 'quantity': 10, 'unitPrice': 10},
        ],
      }),
    );
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });
}
