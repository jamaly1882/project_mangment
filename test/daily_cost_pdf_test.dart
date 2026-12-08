import 'package:azal/features/assignment/daily_cost_pdf_page.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('ينشئ ملف PDF عربي حتى عند عدم وجود بنود', () async {
    final bytes = await buildDailyCostPdf(
      projectName: 'مشروع تجريبي', items: [], generatedAt: DateTime(2026, 12, 8),
    );
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    expect(String.fromCharCodes(bytes), matches(RegExp(r'/Subtype\s*/Image')));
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
  });
}
