import 'package:azal/core/services/unit_analysis_seed.dart';
import 'package:azal/core/utils/cost_lines.dart';
import 'package:azal/features/assignment/daily_cost_pdf_page.dart';
import 'package:flutter/services.dart';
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
    // قد تسبق اسم الخط بادئة subset مثل ABCDEF+Amiri-Regular.
    expect(pdf, contains('Amiri-Regular'));
    expect(pdf, contains('Amiri-Bold'));
    // النص يبقى متجهياً، بينما تُضمّن صورتا الشعار في ترويسة كل صفحة.
    expect(pdf, contains('/Subtype /Image'));
    expect(
      RegExp(r'/Subtype\s*/Image').allMatches(pdf).length,
      greaterThanOrEqualTo(2),
    );
  });

  test('يضيف صور الموقع إلى تقرير التكاليف المنفصل', () async {
    final image = await rootBundle.load('assets/icon/roads_authority_logo.png');
    final photo = image.buffer.asUint8List(
      image.offsetInBytes,
      image.lengthInBytes,
    );
    final bytes = await buildDailyCostPdf(
      projectName: 'مشروع تجريبي',
      items: const [],
      generatedAt: DateTime(2026, 12, 8),
      reportDate: DateTime(2026, 12, 8),
      sitePhotos: [photo],
    );
    final pdf = String.fromCharCodes(bytes);
    expect(pdf, startsWith('%PDF-'));
    expect(pdf, contains('/Subtype /Image'));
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
    expect(pdf, contains('Amiri-Regular'));
    expect(pdf, contains('Amiri-Bold'));
  });

  test('مشروع بجدول تحليل مزروع فقط يصدر بصفحة واحدة وبلا تفريع صفحات صفرية', () async {
    final bytes = await buildDailyCostPdf(
      projectName: 'مشروع لم يبدأ تسجيل التكاليف',
      generatedAt: DateTime(2026, 12, 9, 8, 49),
      reportDate: DateTime(2026, 12, 9),
      items: [
        {
          'id': 'i1',
          'projectId': 'p1',
          'itemDefinitionName': 'طبقة أساس',
          'code': 'B-1',
          'contractQuantity': 500,
          'unit': 'م²',
          'supervisorName': 'مشرف البند',
          ...UnitAnalysisSeed.saveData(contractQuantity: 500),
        },
      ],
      projectId: 'p1',
    );
    final pdf = String.fromCharCodes(bytes);
    expect(pdf, startsWith('%PDF-'));
    expect(RegExp(r'/Type\s*/Page\b').allMatches(pdf).length, 1);
    expect(pdf, contains('/Subtype /Image'));
  });

  test('يُنشئ PDF من تسجيلات المشرف مع البنود المنتظرة وحركة اليوم', () async {
    final rawLines = <Map<String, dynamic>>[
      for (final raw in UnitAnalysisSeed.lines[CostLineKind.rawMaterial]!)
        Map<String, dynamic>.from(raw),
    ];
    rawLines.firstWhere((l) => l['materialName'] == 'بيتومين خام')['quantity'] = 2;
    final saved = CostLines({
      CostLineKind.rawMaterial: rawLines,
      CostLineKind.labor: [
        {
          'job': 'نجار مسلّح',
          'wageBasis': 'يومي',
          'count': 2,
          'wage': 10000,
          'duration': 3,
        },
      ],
      CostLineKind.nonRawMaterial: [
        {
          'materialName': 'ماء',
          'unit': 'م³',
          'unitPrice': 0,
          'quantity': 5,
        },
      ],
    }).toSaveData(actual: true, contractQuantity: 100);

    final item = <String, dynamic>{
      'id': 'i1',
      'projectId': 'p1',
      'itemDefinitionName': 'طبقة رابطة (A-1)',
      'code': 'A-1',
      'typeName': 'أعمال أسفلت',
      'contractQuantity': 100,
      'executedQuantity': 35,
      'unit': 'م²',
      'rawMaterialsCost': 950000,
      'actualCostsBy': 'sup1',
      'actualCostsUpdatedAt': DateTime(2026, 12, 9, 10, 15),
      ...saved,
    };

    final bytes = await buildDailyCostPdf(
      projectName: 'مشروع تجريبي\u200f',
      generatedAt: DateTime(2026, 12, 9, 12),
      reportDate: DateTime(2026, 12, 9),
      projectId: 'p1',
      items: [
        item,
        {
          'id': 'i2',
          'projectId': 'p1',
          'itemDefinitionName': 'أعمال قنوات',
          'code': 'C-2',
          'contractQuantity': 20,
          'executedQuantity': 4,
          'unit': 'م.ط',
          'supervisorId': 'sup2',
          'supervisorName': 'خالد',
        },
      ],
      itemDetails: {
        'i1': {
          ...item,
          ...saved,
          'actualCostsBy': 'sup1',
          'actualCostsUpdatedAt': DateTime(2026, 12, 9, 10, 15),
        },
      },
      assignments: {
        'i1': {'itemId': 'i1', 'supervisorId': 'sup1', 'active': true},
      },
      userNames: const {'sup1': 'أحمد المشرف', 'sup2': 'خالد'},
      costChanges: [
        {
          'projectId': 'p1',
          'itemId': 'i1',
          'kind': 'supervisor',
          'amount': 900000,
          'createdBy': 'sup1',
          'createdAt': DateTime(2026, 12, 9, 10, 15),
        },
        {
          'projectId': 'p1',
          'itemId': 'i1',
          'kind': 'price',
          'amount': 12000,
          'createdAt': DateTime(2026, 12, 9, 11),
        },
      ],
    );

    final pdf = String.fromCharCodes(bytes);
    expect(pdf, startsWith('%PDF-'));
    expect(pdf, contains('/FontFile2'));
    expect(pdf, contains('Amiri-Regular'));
    expect(pdf, contains('Amiri-Bold'));
    expect(pdf, contains('/Subtype /Image'));
  });
}
