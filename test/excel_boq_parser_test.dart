import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:azal/core/services/excel_boq_parser.dart';
import 'package:azal/core/utils/admin_daily_summary.dart';
import 'package:azal/features/assignment/daily_report_template_data.dart';

void main() {
  group('ExcelBoqParser — أرقام وتطبيع عربي', () {
    test('تحويل الأرقام العربية والفواصل وحذف التطويل', () {
      expect(ExcelBoqParser.parseArabicNumber('١٬٢٣٤٫٥٠'), 1234.5);
      expect(ExcelBoqParser.parseArabicNumber('١٬٨٩٠٫٠٠'), 1890.0);
      expect(ExcelBoqParser.parseArabicNumber('2%'), 0.02);
      expect(ExcelBoqParser.parseArabicNumber('١٥ %'), 0.15);
      expect(ExcelBoqParser.parseArabicNumber('-'), isNull);
      expect(
        ExcelBoqParser.normalizeArabic('إجمــــــــالي الصفحة ( 1 )'),
        'الاجمالي الصفحه ( 1 )',
      );
    });

    test('اشتقاق الكمية تلقائيًا من الإجمالي والسعر عند غياب عمود الكمية', () {
      expect(ExcelBoqParser.calculateQuantityFromPriceAndTotal(1890, 1999005), 1057.15);
      expect(ExcelBoqParser.calculateQuantityFromPriceAndTotal(120, 12000), 100.0);
      expect(ExcelBoqParser.calculateQuantityFromPriceAndTotal(0, 500), 0.0);
    });
  });

  group('ExcelBoqParser — استيراد جدول كميات شارع غزة (23 بندًا)', () {
    test('قراءة الجدول الكامل مع عناوين الصفحات ومجاميعها', () {
      const String gazaBoqCsv = '''
م,بيان الاعمال,الوحدة,الكمية,سعر الوحدة,الإجمالي,ملاحظات
,,الكميات,الاسعار,,,
1,"إزالة طبقة الأسفلت بسمك (12)سم، وإزالة طبقة البيس بسمك (25)سم، مع نقل المخلفات خارج الموقع لمسافة (٦ كم)",م2,4422,315.00,1392930.00,
2,كشط سفلت بسمك (5)سم مع نقل المخلفات خارج الموقع لمسافة (6) كم,م2,6448,280.00,1805440.00,
3,خندقة في جميع أنواع التربة ماعدا الصخرية المتر المكعب (صب + عادم + لبش).,م3,1278,1890.00,2415420.00,
4,إزالة الأنقاض الناتجة عن الخندقة إلى خارج الموقع لمسافة (6) كم.,م3,2000,800.00,1600000.00,
5,دمات توريد وتركيب دمات أسمنتية عادية مقاس (60*40*20) سم.,عدد,280,2700.00,756000.00,
6,توريد وفرش دفن دفان بحص (1 إنش).,م3,1188,4100.00,4870800.00,
7,توريد وفرش دفن دفان بحص (3/4 إنش).,م3,855,3900.00,3334500.00,
8,توريد وفرش دفن بس جلمودي بطبقتين (15) سم لكل طبقة.,م3,1230,5300.00,6519000.00,
9,توريد وفرش دفن دفان ناعم (ميكروسل).,م3,1150,3700.00,4255000.00,
10,توريد وفرش دفن ركام أسمنتي بسماكة (18)سم مع الرش بالماء والدمك.,م3,1230,5600.00,6888000.00,
11,عمل طبقة رابطة (MC-70) بمعدل (0.75) لتر/م2 من المواد المقطرة.,م2,11200,260.00,2912000.00,
12,توريد ورش طبقة تأسيسية (prime coat (MC-30 بمعدل (0.5) لتر/م2,م2,5600,220.00,1232000.00,
13,توريد وخلط ورش ودمك خلطة إسفلتية ساخنة (binder course) بسمك (6)سم مرورية من الدرجة (A) معدل (180-200) كجم/م2.,م2,5600,2800.00,15680000.00,
14,توريد وخلط ورش ودمك خلطة إسفلتية ساخنة (wearing course) بسمك (5)سم مرورية من الدرجة (A) معدل (160-180) كجم/م2.,م2,5600,3300.00,18480000.00,
إجمالي الصفحة ( 1 ),,,,,105473420.00,
م,بيان الاعمال,الوحدة,الكمية,سعر الوحدة,الإجمالي,ملاحظات
15,توريد وتركيب صبات خرسانية مسلحة سمك (20) سم، خلطة (350)كجم/م3 زلط (1)، في جميع المناسيب والارتفاعات.,م3,204,26500.00,5406000.00,
16,توريد وتركيب بردورات خرسانية سابقة الصب (45*30) سم في جميع المناسيب والارتفاعات.,م ط,1360,2800.00,3808000.00,
17,توريد وتركيب بلاط إنترلوك نوع حجري سمك (6)سم لون أحمر مقاس (20*10*6) سم.,م2,2010,2600.00,5226000.00,
18,توريد وتركيب بلاط إنترلوك نوع حجري سمك (6)سم لون رمادي مقاس (20*20*6)سم.,م2,2010,2600.00,5226000.00,
19,توريد وتركيب غطا غرفة تفتيش خرسانية مسلحة سابقة الصب حمولة (40)طن.,عدد,17,35000.00,595000.00,
20,توريد وتركيب أنابيب خرسانية مسلحة مجمعة مقاس (600)مم صنف (2).,م ط,690,11500.00,7935000.00,
21,توريد وتركيب أنابيب خرسانية مسلحة مجمعة مقاس (1000)مم صنف (2).,م ط,48,19200.00,921600.00,
22,توريد وتركيب غرف تفتيش دائرية بقطر (1.5)م على طبق من الإسمنت (350)كجم/م3 زلط (3/4 إنش) وبسمك (25)سم بارتفاع متوسط (1.25)م شاملاً توريد وتركيب غطاء حديد زهر حمولة (40) طن، شاملاً جميع الأعمال.,مقعد,15,220000.00,3300000.00,
23,أعمال طبقة الإسفلت بمادة التعديل Bitumen %٧٩ -60/70 (PMB).,طن,260,52100.00,13546000.00,
إجمالي الصفحة ( 2 ),,,,,171452285.00,
الإجمالي الكلي للصفحتين ( 1 + 2 ),,,,,276925705.00,
بدل اإلشراف 2%,,,,,5538514.10,
الإجمالي الكلي,,,,,282464219.10
''';

      final BoqParseResult result =
          ExcelBoqParser.parseDelimitedText(gazaBoqCsv);

      expect(result.ok, isTrue);
      final BoqParsedSheet sheet = result.selectedSheet!;
      expect(sheet.items.length, 23);
      expect(sheet.skippedSummaryRows, greaterThanOrEqualTo(5));
      expect(sheet.itemsTotal, closeTo(276925705.0, 0.01));
      expect(sheet.grandTotal, closeTo(282464219.10, 0.01));
      expect(sheet.supervisionAllowance, closeTo(5538514.10, 0.01));

      expect(sheet.items.first.serialNumber, 1);
      expect(sheet.items.first.unit, 'م2');
      expect(sheet.items.first.quantity, 4422.0);
      expect(sheet.items.first.unitPrice, 315.0);
      expect(sheet.items.first.totalPrice, 1392930.0);

      expect(sheet.items[14].serialNumber, 15);
      expect(sheet.items[14].unit, 'م3');
      expect(sheet.items[14].quantity, 204.0);
      expect(sheet.items[14].unitPrice, 26500.0);

      expect(sheet.items.last.serialNumber, 23);
      expect(sheet.items.last.quantity, 260.0);
      expect(sheet.items.last.unitPrice, 52100.0);
      expect(sheet.items.last.totalPrice, 13546000.0);
    });
  });

  group('ExcelBoqParser — استيراد أي صيغة ملف (HTML / JSON / Markdown / قائمة نصية / ربط يدوي)', () {
    test('قراءة جدول HTML محفوظ بامتداد xls أو html مع colspan', () {
      const String html = '''
<html><body>
<table>
  <tr><td>م</td><td>اسم البند</td><td>الوحدة</td><td>الكمية</td><td>السعر</td><td>الإجمالي</td></tr>
  <tr><td>1</td><td>حفر تربة عادية</td><td>م3</td><td>200</td><td>1500</td><td>300000</td></tr>
  <tr><td>2</td><td>صب خرسانة مسلحة</td><td>م3</td><td>50</td><td>28000</td><td>1400000</td></tr>
</table>
</body></html>
''';
      final BoqParseResult res = ExcelBoqParser.parseBytes(
        Uint8List.fromList(utf8.encode(html)),
        fileName: 'boq.xls',
      );
      expect(res.ok, isTrue);
      expect(res.selectedSheet!.items.length, 2);
      expect(res.selectedSheet!.items[0].itemName, 'حفر تربة عادية');
      expect(res.selectedSheet!.items[1].totalPrice, 1400000.0);
    });

    test('قراءة ملف JSON يحتوي على مصفوفة بنود', () {
      const String jsonStr = '''
{
  "items": [
    {"name": "أعمال الحفر", "unit": "م3", "qty": 100, "price": 2000, "total": 200000},
    {"name": "أعمال الردم", "unit": "م3", "qty": 80, "price": 1800, "total": 144000}
  ]
}
''';
      final BoqParseResult res = ExcelBoqParser.parseBytes(
        Uint8List.fromList(utf8.encode(jsonStr)),
        fileName: 'items.json',
      );
      expect(res.ok, isTrue);
      expect(res.selectedSheet!.items.length, 2);
      expect(res.selectedSheet!.items[0].itemName, 'أعمال الحفر');
      expect(res.selectedSheet!.items[1].quantity, 80.0);
    });

    test('قراءة جدول Markdown مفصول بعلامة |', () {
      const String md = '''
| م | اسم البند | الوحدة | الكمية | سعر الوحدة | الإجمالي |
|---|---|---|---|---|---|
| 1 | سفلت شارع | م2 | 500 | 2500 | 1250000 |
| 2 | بردورات | م ط | 200 | 3000 | 600000 |
''';
      final BoqParseResult res = ExcelBoqParser.parseBytes(
        Uint8List.fromList(utf8.encode(md)),
        fileName: 'boq.md',
      );
      expect(res.ok, isTrue);
      expect(res.selectedSheet!.items.length, 2);
      expect(res.selectedSheet!.items[0].itemName, 'سفلت شارع');
      expect(res.selectedSheet!.items[1].totalPrice, 600000.0);
    });

    test('قراءة قائمة بنود نصية بسيطة بدون جدول أو أعمدة أرقام', () {
      const String listText = '''
1- أعمال الحفر والردم - م3 - 120 - 360000
2. توريد وتركيب أنابيب - م ط - 50 - 750000
3- دهانات داخلية
''';
      final BoqParseResult res = ExcelBoqParser.parseDelimitedText(listText);
      expect(res.ok, isTrue);
      expect(res.selectedSheet!.items.length, 3);
      expect(res.selectedSheet!.items[0].itemName, 'أعمال الحفر والردم');
      expect(res.selectedSheet!.items[0].totalPrice, 360000.0);
      expect(res.selectedSheet!.items[2].itemName, 'دهانات داخلية');
    });

    test('تخصيص الأعمدة يدويًا يعيد استخراج البنود من أي جدول غير معتاد', () {
      final List<List<String>> raw = <List<String>>[
        <String>['X1', 'وصف حر', 'وحدة', 'كمية', 'سعر', 'مبلغ'],
        <String>['1', 'أعمال عزل مائي', 'م2', '40', '1500', '60000'],
        <String>['2', 'أعمال لياسة', 'م2', '120', '900', '108000'],
      ];
      final BoqParsedSheet parsed = ExcelBoqParser.parseTableRows(
        raw,
        customMapping: const BoqColumnMapping.manual(
          headerRowIndex: 0,
          codeColumn: 0,
          nameColumn: 1,
          unitColumn: 2,
          quantityColumn: 3,
          priceColumn: 4,
          totalColumn: 5,
        ),
      );
      expect(parsed.items.length, 2);
      expect(parsed.items[0].itemName, 'أعمال عزل مائي');
      expect(parsed.items[1].totalPrice, 108000.0);
    });

    test('يدعم الملفات النصية العربية بترميز Windows-1256', () {
      // "حفر" في CP1256: D8 CD D1
      final Uint8List cp1256Bytes = Uint8List.fromList(<int>[
        0xC7, 0xE3, 0xE3, 0x20, 0xC7, 0xE1, 0xC8, 0xE4, 0xCF, 0x2C, 0xC7, 0xE1, 0xE6, 0xCD, 0xCF, 0xC9, 0x0A,
        0x2D, 0x20, 0xCD, 0xD1, 0x20, 0xCA, 0xD1, 0xC8, 0xC9,
      ]);
      final BoqParseResult res =
          ExcelBoqParser.parseBytes(cp1256Bytes, fileName: 'legacy.csv');
      expect(res.ok, isTrue);
      expect(res.selectedSheet!.items.first.itemName, 'حفر تربة');
    });
  });

  group('ExcelBoqParser — صفوف بأعمدة (اسم البند، الوحدة، السعر، الإجمالي)', () {
    test('يدعم الأسعار بدون عمود كمية ويحسب الكمية تلقائيًا', () {
      final BoqParsedSheet sheet = ExcelBoqParser.parseTableRows(
        <List<String>>[
          <String>['اسم البند', 'الوحدة', 'السعر', 'الإجمالي'],
          <String>['أعمال خرسانة مسلحة', 'م3', '25000', '2500000'],
          <String>['أعمال سفلت', 'م2', '3000', '1500000'],
        ],
      );

      expect(sheet.items.length, 2);
      expect(sheet.items[0].itemName, 'أعمال خرسانة مسلحة');
      expect(sheet.items[0].unit, 'م3');
      expect(sheet.items[0].unitPrice, 25000.0);
      expect(sheet.items[0].quantity, 100.0);
      expect(sheet.items[0].totalPrice, 2500000.0);
      expect(sheet.items[1].quantity, 500.0);
      expect(sheet.itemsTotal, 4000000.0);
    });

    test('يدعم العناوين الإنجليزية وأسعار الوحدات المختلطة', () {
      final BoqParsedSheet sheet = ExcelBoqParser.parseTableRows(
        <List<String>>[
          <String>['Item Name', 'Unit', 'Price', 'Total'],
          <String>['Excavation works', 'm3', '1200', '600000'],
        ],
      );

      expect(sheet.items.length, 1);
      expect(sheet.items.first.unitPrice, 1200.0);
      expect(sheet.items.first.quantity, 500.0);
      expect(sheet.items.first.totalPrice, 600000.0);
    });
  });

  group('BoqExcelExporter + ExcelBoqParser — دورة XLSX كاملة', () {
    test('توليد قالب إكسل عربي RTL وقراءته بنجاح تام', () {
      final Uint8List templateBytes = BoqExcelExporter.buildTemplateXlsxBytes();
      expect(templateBytes.isNotEmpty, isTrue);
      expect(templateBytes[0], 0x50);
      expect(templateBytes[1], 0x4B);
      expect(templateBytes[2], 0x03);
      expect(templateBytes[3], 0x04);

      final BoqParseResult parsed = ExcelBoqParser.parseBytes(
        templateBytes,
        fileName: 'boq_template.xlsx',
      );
      expect(parsed.ok, isTrue);
      expect(parsed.selectedSheet!.items.length, 1);
      expect(parsed.selectedSheet!.items.first.itemName, contains('الحفر والردم'));
    });

    test('تصدير بنود إلى XLSX ثم إعادة استيرادها مطابقة تمامًا', () {
      final List<BoqExcelItem> source = <BoqExcelItem>[
        const BoqExcelItem(
          serialNumber: 1,
          code: '1',
          itemName: 'توريد وتركيب أنابيب خرسانية',
          unit: 'م ط',
          quantity: 120,
          unitPrice: 11500,
          totalPrice: 1380000,
          notes: 'شارع غزة',
        ),
        const BoqExcelItem(
          serialNumber: 2,
          code: '2',
          itemName: 'أعمال بردورات خرسانية',
          unit: 'م ط',
          quantity: 250,
          unitPrice: 2800,
          totalPrice: 700000,
        ),
      ];

      final Uint8List xlsx = BoqExcelExporter.exportItemsToXlsxBytes(
        projectName: 'تأهيل شارع غزة',
        items: source,
      );
      final BoqParseResult parsed = ExcelBoqParser.parseBytes(
        xlsx,
        fileName: 'gaza_boq.xlsx',
      );

      expect(parsed.ok, isTrue);
      expect(parsed.selectedSheet!.items.length, 2);
      expect(parsed.selectedSheet!.items[0].itemName, 'توريد وتركيب أنابيب خرسانية');
      expect(parsed.selectedSheet!.items[0].unit, 'م ط');
      expect(parsed.selectedSheet!.items[0].quantity, 120.0);
      expect(parsed.selectedSheet!.items[0].unitPrice, 11500.0);
      expect(parsed.selectedSheet!.items[0].totalPrice, 1380000.0);
      expect(parsed.selectedSheet!.items[0].notes, 'شارع غزة');
      expect(parsed.selectedSheet!.items[1].totalPrice, 700000.0);
    });
  });

  group('توافق التقارير اليومية والإدارية مع بنود BOQ بدون نوع', () {
    test('AdminDailySummaryBuilder يقرأ name و boqUnitPrice و boqTotal', () {
      final AdminDailySummary summary = AdminDailySummaryBuilder.build(
        date: DateTime(2026, 12, 24),
        generatedAt: DateTime(2026, 12, 24, 10),
        projectDocs: <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'p1',
            'name': 'تأهيل شارع غزة',
            'boqGrandTotal': 282464219.1,
          },
        ],
        itemDocs: <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'i1',
            'projectId': 'p1',
            'name': 'أعمال طبقة الإسفلت',
            'importedFromExcel': true,
            'unit': 'طن',
            'boqUnitPrice': 52100,
            'boqTotal': 13546000,
            'contractQuantity': 260,
            'executedQuantity': 10,
            'rawMaterialsActualCost': 40000,
          },
        ],
        executions: const <Map<String, dynamic>>[],
        costChanges: const <Map<String, dynamic>>[],
        vouchers: const <Map<String, dynamic>>[],
      );

      expect(summary.projects.length, 1);
      expect(summary.projects.first.contractValue, closeTo(282464219.1, 0.01));
      expect(summary.projects.first.items.length, 1);
      expect(summary.projects.first.items.first.name, 'أعمال طبقة الإسفلت');
      expect(summary.projects.first.items.first.unitPrice, 52100.0);
    });

    test('DailyReportTemplateData يدعم بنود BOQ بدون نوع', () {
      final DailyReportTemplateData data = DailyReportTemplateData.build(
        project: <String, dynamic>{
          'id': 'p1',
          'name': 'تأهيل شارع غزة',
          'boqTotal': 276925705.0,
        },
        projectName: 'تأهيل شارع غزة',
        reportDate: DateTime(2026, 12, 24),
        items: <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'i1',
            'projectId': 'p1',
            'name': 'إزالة طبقة الأسفلت',
            'importedFromExcel': true,
            'unit': 'م2',
            'contractQuantity': 4422,
            'executedQuantity': 100,
            'boqUnitPrice': 315,
            'boqTotal': 1392930,
            'rawMaterialsActualCost': 5000,
          },
        ],
        projectCosts: const <Map<String, dynamic>>[],
        executions: const <Map<String, dynamic>>[],
        assignmentDocs: const <Map<String, dynamic>>[],
        costsAsSupervisorOnly: false,
      );

      expect(data.contractValue, closeTo(276925705.0, 0.01));
      expect(data.boqRows.length, 1);
      expect(data.boqRows.first.name, 'إزالة طبقة الأسفلت');
      expect(data.boqRows.first.unitPrice, 315.0);
    });
  });
}
