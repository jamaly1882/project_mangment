import 'package:flutter_test/flutter_test.dart';

import 'package:azal/core/services/excel_boq_parser.dart';
import 'package:azal/core/services/project_cost_breakdown_import.dart';
import 'package:azal/core/services/project_cost_excel_import.dart';
import 'package:azal/core/utils/cost_lines.dart';

// =============================================================
// اختبارات استيراد الكلفة التفصيلية من Excel
// =============================================================
// الصفوف تحاكي ملف «التكلفة التقديرية والموازنة»: ورقة لكل قسم،
// رأس جدول يحتوي «رقم البند» و«تفاصيل عقد المشروع»، وكل بند يبدأ برقم
// مدمج في أول صف من صفوفه وتتبعه أسطر تكلفته.
// =============================================================

List<List<String>> _materialsSheet({
  bool nonRaw = false,
}) {
  // رأي الأعمدة كما في الملف الفعلي (بعد الخلايا المدمجة لتفاصيل العقد):
  // 0 رقم البند | 1 تفاصيل عقد المشروع | (2 عمود مدمج بلا عنوان: الإجمالي)
  // 3 صنف المادة | 4 الوحدة | 5 سعر الوحدة | 6 الكمية | 7 اجمالي الكمية
  // 8 الكمية/لإنتاج وحدة | 9 التكلفة/لإنتاج وحدة | 10 اجمالي التكلفة قبل
  // الضرائب | 11 إجمالي التكلفة شامل الضرائب
  return <List<String>>[
    <String>[
      'تكلفة المواد المباشره ${nonRaw ? '( الغير أولية )' : '( ألاولية :- اسمنت - كري - رمل )'}',
    ],
    <String>[
      'رقم البند',
      'تفاصيل عقد المشروع',
      '',
      'صنف المادة',
      'الوحدة',
      'سعر الوحده',
      'الكميه',
      'اجمالي الكمية',
      'الكمية /لأنتاج وحدة1',
      'التكلفة/لأنتاج وحدة1',
      'اجمالي التكلفة قبل الضرائب',
      'إجمالي التكلفة شامل الضرائب',
    ],
    <String>[
      '1',
      'توريد وتنفيذ انابيب PVC قطر 4 هنش مع كل ما يتعلق به من حفر وردم',
      '13,351,940.00',
      'مواسير بلاستيك 4 هنش',
      'عدد',
      '10,000.00',
      '407.00',
      '407.00',
      '0.17',
      '1,725.31',
      '4,070,000.00',
      '4,376,344.09',
    ],
    <String>[
      '',
      '',
      '',
      'لي حلزوني قطر 2 هنش',
      'م.ط',
      '1,200.00',
      '400.00',
      '400.00',
      '0.17',
      '203.48',
      '480,000.00',
      '516,129.03',
    ],
    <String>['', '', '5,660.00', '', '', '', '', '', '', '', '', ''],
    <String>['', '', '13,351,940.00', '', '', '', '', '', '', '', '', ''],
    <String>[
      '2',
      'توريد وتنفيذ قواعد مسلحة بأبعاد 100×100×120 سم',
      '28,364,000.00',
      'حديد تسليح 8 مم',
      'طن',
      '4,300.00',
      '12.00',
      '12.00',
      '0.01',
      '51.60',
      '51,600.00',
      '55,479.10',
    ],
    <String>[
      '',
      '',
      '',
      'اسمنت مقاوم للكبريتات',
      'كيس',
      '850.00',
      '120.00',
      '120.00',
      '0.01',
      '10.20',
      '102,000.00',
      '109,685.10',
    ],
  ];
}

List<List<String>> _laborSheet({bool drivers = false}) {
  // 0 رقم البند | 1 تفاصيل عقد المشروع | 2 تفاصيل الاجور | 3 الوحدة
  // 4 سعر الوحدة | 5 العدد | 6 اجمالي الكمية | 7 قبل الضرائب | 8 شامل
  // التكلفة = الأجرة × اجمالي الكمية (العدد × المدة).
  return <List<String>>[
    <String>[
      'تكلفة الأجور المباشره ${drivers ? '( السائقين )' : '( العمالة )'}',
    ],
    <String>[
      'رقم البند',
      'تفاصيل عقد المشروع',
      'تفاصيل الاجور',
      'الوحدة',
      'سعر الوحده',
      'العدد',
      'اجمالي الكمية',
      'اجمالي التكلفة قبل الضرائب',
      'إجمالي التكلفة شامل الضرائب',
    ],
    drivers
        ? <String>[
            '1',
            'توريد وتنفيذ انابيب PVC قطر 4 هنش مع كل ما يتعلق به من حفر وردم',
            'سائق قلاب 30 طن',
            'يوم',
            '8,000.00',
            '1',
            '30.00',
            '240,000.00',
            '258,064.52',
          ]
        : <String>[
            '1',
            'توريد وتنفيذ انابيب PVC قطر 4 هنش مع كل ما يتعلق به من حفر وردم',
            'معلم بناء',
            'يوم',
            '5,000.00',
            '2',
            '60.00',
            '300,000.00',
            '322,580.65',
          ],
    drivers
        ? <String>[
            '',
            '',
            'سائق دركتل D155',
            'يوم',
            '9,000.00',
            '1',
            '15.00',
            '135,000.00',
            '145,161.29',
          ]
        : <String>[
            '',
            '',
            'مساعد معلم',
            'يوم',
            '3,500.00',
            '2',
            '60.00',
            '210,000.00',
            '225,806.45',
          ],
    drivers
        ? <String>[
            '2',
            'توريد وتنفيذ قواعد مسلحة بأبعاد 100×100×120 سم',
            'سائق شيول 950',
            'يوم',
            '7,000.00',
            '1',
            '10.00',
            '70,000.00',
            '75,268.82',
          ]
        : <String>[
            '2',
            'توريد وتنفيذ قواعد مسلحة بأبعاد 100×100×120 سم',
            'عمال نظافة',
            'يوم',
            '2,000.00',
            '5',
            '20.00',
            '40,000.00',
            '43,010.75',
          ],
    <String>['', '', '', '', '', '', '', '', ''],
  ];
}

List<List<String>> _equipmentSheet() {
  // 0 رقم البند | 1 تفاصيل عقد المشروع | 2 نوع المعدة | 3 الرقم الإداري
  // 4 وحدة عمل المعدة | 5 عدد المعدات | 6 عدد وحدات العمل | 7 الإيجار غير شامل
  // 8 الإيجار شامل المحروقات | 9 عدد وحدات عمل المعدة | 10 اجمالي تكلفة المعدات
  return <List<String>>[
    <String>['تكلفة مصروفات المعدات'],
    <String>[
      'رقم البند',
      'تفاصيل عقد المشروع',
      'نوع المعدة',
      'الرقم الإداري',
      'وحدة عمل المعدة',
      'عدد المعدات',
      'عدد وحدات العمل',
      'سعرايجارالوحدة للمعدات التجاري غير شامل المحروقات',
      'سعرايجارالوحدة للمعدات التجاري شامل المحروقات',
      'عدد وحدات عمل المعدة',
      'اجمالي تكلفة المعدات',
    ],
    <String>[
      '1',
      'توريد وتنفيذ انابيب PVC قطر 4 هنش مع كل ما يتعلق به من حفر وردم',
      'قلاب 30 طن',
      'A-101',
      'كم',
      '2',
      '300.00',
      '900.00',
      '1,100.00',
      '300.00',
      '660,000.00',
    ],
    <String>[
      '',
      '',
      'دركتل D155',
      'A-102',
      'ساعة',
      '1',
      '200.00',
      '2,500.00',
      '2,800.00',
      '200.00',
      '560,000.00',
    ],
    <String>[
      '2',
      'توريد وتنفيذ قواعد مسلحة بأبعاد 100×100×120 سم',
      'شيول 950',
      'A-103',
      'كم',
      '1',
      '150.00',
      '1,200.00',
      '1,400.00',
      '150.00',
      '210,000.00',
    ],
  ];
}

List<List<String>> _otherExpensesSheet() {
  // 0 رقم البند | 1 تفاصيل عقد المشروع | 2 تفاصيل المصروفات الأخرى
  // 3 الوحدة | 4 سعر الوحدة | 5 الكمية | 6 اجمالي تكلفة المصروفات
  return <List<String>>[
    <String>['تكلفة المصروفات الأخرى المباشرة غير المواد والأجور'],
    <String>[
      'رقم البند',
      'تفاصيل عقد المشروع',
      'تفاصيل المصروفات الأخرى',
      'الوحدة',
      'سعر الوحده',
      'الكميه',
      'اجمالي تكلفة المصروفات',
    ],
    <String>[
      '1',
      'توريد وتنفيذ انابيب PVC قطر 4 هنش مع كل ما يتعلق به من حفر وردم',
      'نقل الحديد',
      'مقطوعية',
      '50,000.00',
      '2.00',
      '100,000.00',
    ],
    <String>['', '', 'اختبارات الخرسانة', 'عدد', '15,000.00', '10.00', '150,000.00'],
    <String>[
      '2',
      'توريد وتنفيذ قواعد مسلحة بأبعاد 100×100×120 سم',
      'تنقلات',
      'مقطوعية',
      '30,000.00',
      '1.00',
      '30,000.00',
    ],
  ];
}

List<List<String>> _contractItemsSheet() {
  return <List<String>>[
    <String>['بنود العقد'],
    <String>[
      'رقم البند',
      'بند الاعمال',
      'الوحدة',
      'سعر الوحدة',
      'الكمية بحسب الدراسة',
      'الإجمالي بحسب التكلفة',
    ],
    <String>[
      '1',
      'توريد وتنفيذ انابيب PVC قطر 4 هنش مع كل ما يتعلق به من حفر وردم',
      'م.ط',
      '5,660.00',
      '2,359.00',
      '13,351,940.00',
    ],
    <String>[
      '2',
      'توريد وتنفيذ قواعد مسلحة بأبعاد 100×100×120 سم',
      'عدد',
      '123,000.00',
      '2.00',
      '28,364,000.00',
    ],
  ];
}

/// ورقة معلمات عامة (لا تُستورد).
List<List<String>> _overviewSheet() {
  return <List<String>>[
    <String>['التكلفة التقديرية والموازنة'],
    <String>[
      'أنواع الصناديق',
      'الوحدات',
      'المواد الأولية',
      'المواد الغير أولية',
      'العمالة',
      'السائقين',
      'المعدات',
      'المصروفات الأخرى',
    ],
    <String>['مواد أولية', '2.00%', 'نقل البيتومين', 'ديناكور', 'معلم بناء', 'سائق دركتل D155', 'دركتل D155', 'نقل الحديد'],
  ];
}

ProjectCostExcelItem _item(String id, String code, String name) {
  return ProjectCostExcelItem(
    id: id,
    data: <String, dynamic>{
      'code': code,
      'name': name,
      'serialNumber': int.tryParse(code),
    },
  );
}

void main() {
  test('اكتشاف نوع الأوراق من العنوان ورأس الجدول', () {
    expect(
      CostBreakdownExcelParser.detectCategory(
        'المواد الأولية',
        'تكلفة المواد المباشره ( ألاولية :- اسمنت - كري - رمل )',
        'رقم البند | تفاصيل عقد المشروع | صنف المادة | الوحدة | سعر الوحده | الكميه | اجمالي التكلفة قبل الضرائب',
      ),
      CostBreakdownCategory.rawMaterial,
    );

    expect(
      CostBreakdownExcelParser.detectCategory(
        'المواد غير الأولية',
        'تكلفة المواد المباشره ( الغير أولية )',
        'رقم البند | تفاصيل عقد المشروع | صنف المادة | الوحدة | سعر الوحده',
      ),
      CostBreakdownCategory.nonRawMaterial,
    );

    expect(
      CostBreakdownExcelParser.detectCategory(
        'العمالة',
        'تكلفة الأجور المباشره ( العمالة )',
        'رقم البند | تفاصيل عقد المشروع | تفاصيل الاجور | العدد | سعر الوحده',
      ),
      CostBreakdownCategory.labor,
    );

    expect(
      CostBreakdownExcelParser.detectCategory(
        'السائقين',
        'تكلفة الأجور المباشره ( السائقين )',
        'رقم البند | تفاصيل عقد المشروع | تفاصيل الاجور | العدد | سعر الوحده',
      ),
      CostBreakdownCategory.driversSupervisors,
    );

    // حتى بلا اسم ورقة: عنوان القسم يكفي (ملف متراكم في ورقة واحدة).
    expect(
      CostBreakdownExcelParser.detectCategory(
        '',
        'تكلفة الأجور المباشره ( السائقين )',
        'رقم البند | تفاصيل عقد المشروع | تفاصيل الاجور | العدد | سعر الوحده',
      ),
      CostBreakdownCategory.driversSupervisors,
    );

    // قسم المواد الأولية يُعرف من أعمدته حتى لو فقد عنوانه (ملف متراكم).
    expect(
      CostBreakdownExcelParser.detectCategory(
        '',
        '',
        'رقم البند | تفاصيل عقد المشروع | صنف المادة | الوحدة | سعر الوحده',
      ),
      CostBreakdownCategory.rawMaterial,
    );

    // و«غير أولية» تفوز بأولويتها على «المواد المباشرة» من العنوان.
    expect(
      CostBreakdownExcelParser.detectCategory(
        '',
        'تكلفة المواد المباشره ( الغير أولية )',
        'رقم البند | تفاصيل عقد المشروع | صنف المادة | الوحدة | سعر الوحده',
      ),
      CostBreakdownCategory.nonRawMaterial,
    );

    expect(
      CostBreakdownExcelParser.detectCategory(
        'المعدات',
        'تكلفة مصروفات المعدات',
        'رقم البند | تفاصيل عقد المشروع | نوع المعدة | استهلاك الديزل / وحدة عمل للمعدة | سعرايجارالوحدة للمعدات التجاري شامل المحروقات',
      ),
      CostBreakdownCategory.equipment,
    );

    expect(
      CostBreakdownExcelParser.detectCategory(
        'مصروفات أخرى',
        'تكلفة المصروفات الأخرى المباشرة غير المواد والأجور',
        'رقم البند | تفاصيل عقد المشروع | تفاصيل المصروفات الأخرى | اجمالي تكلفة المصروفات',
      ),
      CostBreakdownCategory.otherExpense,
    );

    expect(
      CostBreakdownExcelParser.detectCategory(
        'بنود العقد',
        '',
        'رقم البند | بند الاعمال | الوحدة | سعر الوحدة | الكمية بحسب الدراسة | الإجمالي بحسب التكلفة',
      ),
      CostBreakdownCategory.contractItems,
    );

    // ورقة المعلمات العامة بلا رأس أعمدة معروف.
    expect(
      CostBreakdownExcelParser.detectCategory(
        'الموازنة',
        'أنواع الصناديق | المواد الأولية | العمالة | السائقين | المعدات | المصروفات الأخرى',
        '',
      ),
      CostBreakdownCategory.unknown,
    );

    // تجنب الخلط: ورقة المعدات لا تصنف كسائقين بسبب سائق في بياناتها.
    expect(
      CostBreakdownExcelParser.detectCategory(
        '',
        'تكلفة مصروفات المعدات',
        'رقم البند | تفاصيل عقد المشروع | نوع المعدة | وحدة عمل المعدة | عدد وحدات العمل',
      ),
      CostBreakdownCategory.equipment,
    );
  });

  test('قراءة ملف الكلفة التفصيلية متعدد الأوراق', () {
    final List<BoqRawSheet> sheets = <BoqRawSheet>[
      BoqRawSheet(name: 'المواد الأولية', rows: _materialsSheet()),
      BoqRawSheet(name: 'المواد غير الاولية', rows: _materialsSheet(nonRaw: true)),
      BoqRawSheet(name: 'العمالة', rows: _laborSheet()),
      BoqRawSheet(name: 'السائقين', rows: _laborSheet(drivers: true)),
      BoqRawSheet(name: 'المعدات', rows: _equipmentSheet()),
      BoqRawSheet(name: 'مصروفات أخرى', rows: _otherExpensesSheet()),
      BoqRawSheet(name: 'بنود العقد', rows: _contractItemsSheet()),
      BoqRawSheet(name: 'الموازنة', rows: _overviewSheet()),
    ];

    final CostBreakdownParseResult result =
        CostBreakdownExcelParser.parseSheets(sheets);

    expect(result.ok, isTrue);
    expect(result.groups.length, 2);
    expect(result.foundCategories, containsAll(<CostLineKind>[
      CostLineKind.rawMaterial,
      CostLineKind.nonRawMaterial,
      CostLineKind.labor,
      CostLineKind.driversSupervisors,
      CostLineKind.equipment,
      CostLineKind.otherExpense,
    ]));
    expect(result.contractItemsCount, 2);

    // البند الأول: رقمه 1 واسمه من تفاصيل العقد.
    final CostBreakdownGroup first =
        result.groups.firstWhere((CostBreakdownGroup g) => g.serialNumber == 1);
    expect(first.itemName, contains('انابيب PVC'));
    expect(first.hasLines, isTrue);

    // المواد الأولية: سطران (مواسير + لي حلزوني).
    final List<Map<String, dynamic>> raw =
        first.lines[CostLineKind.rawMaterial]!;
    expect(raw.length, 2);
    expect(raw[0]['materialName'], 'مواسير بلاستيك 4 هنش');
    expect(raw[0]['unit'], 'عدد');
    expect(raw[0]['unitPrice'], 10000.0);
    expect(raw[0]['quantity'], 407.0);
    // المعادلة مطابقة للإجمالي فلا حاجة لتكلفة يدوية.
    expect(raw[0][CostLineSchema.manualKey], isNull);
    expect(CostLineSchema.of(CostLineKind.rawMaterial).costOf(raw[0]),
        4070000.0);

    // المواد غير الأولية: سطران للبند الأول.
    final List<Map<String, dynamic>> nonRaw =
        first.lines[CostLineKind.nonRawMaterial]!;
    expect(nonRaw.length, 2);
    expect(nonRaw[0]['materialName'], 'مواسير بلاستيك 4 هنش');

    // العمالة: سطران، والمدة = اجمالي الكمية ÷ العدد.
    final List<Map<String, dynamic>> labor =
        first.lines[CostLineKind.labor]!;
    expect(labor.length, 2);
    expect(labor[0]['job'], 'معلم بناء');
    expect(labor[0]['wageBasis'], 'يومي');
    expect(labor[0]['count'], 2.0);
    expect(labor[0]['wage'], 5000.0);
    expect(labor[0]['duration'], 30.0);
    expect(CostLineSchema.of(CostLineKind.labor).costOf(labor[0]), 300000.0);

    // السائقون: سطران للبند الأول من ورقة السائقين.
    final List<Map<String, dynamic>> drivers =
        first.lines[CostLineKind.driversSupervisors]!;
    expect(drivers.length, 2);
    expect(drivers[0]['job'], 'سائق قلاب 30 طن');
    expect(drivers[0]['duration'], 30.0);
    expect(drivers[1]['job'], 'سائق دركتل D155');

    // المعدات: سطران، والسعر من عمود «شامل المحروقات».
    final List<Map<String, dynamic>> equipment =
        first.lines[CostLineKind.equipment]!;
    expect(equipment.length, 2);
    expect(equipment[0]['equipmentType'], 'قلاب 30 طن');
    expect(equipment[0]['unit'], 'كم');
    expect(equipment[0]['count'], 2.0);
    expect(equipment[0]['unitPrice'], 1100.0);
    expect(equipment[0]['quantity'], 300.0);
    // الإجمالي من الورقة يطابق المعادلة: 2 × 1,100 × 300.
    expect(CostLineSchema.of(CostLineKind.equipment).costOf(equipment[0]),
        660000.0);

    // المصروفات الأخرى: سطران.
    final List<Map<String, dynamic>> other =
        first.lines[CostLineKind.otherExpense]!;
    expect(other.length, 2);
    expect(other[0]['expenseName'], 'نقل الحديد');
    expect(other[0]['quantity'], 2.0);

    // إجمالي البند الأول = مجموع الأقسام الستة.
    expect(
      first.grandTotal,
      first.totalOf(CostLineKind.rawMaterial) +
          first.totalOf(CostLineKind.nonRawMaterial) +
          first.totalOf(CostLineKind.equipment) +
          first.totalOf(CostLineKind.labor) +
          first.totalOf(CostLineKind.driversSupervisors) +
          first.totalOf(CostLineKind.otherExpense),
    );

    // البند الثاني من ورقة المواد الأولية: سطران.
    final CostBreakdownGroup second =
        result.groups.firstWhere((CostBreakdownGroup g) => g.serialNumber == 2);
    expect(second.lines[CostLineKind.rawMaterial]!.length, 2);
    expect(second.lines[CostLineKind.labor]!.length, 1);
    expect(second.lines[CostLineKind.driversSupervisors]!.length, 1);
    expect(second.lines[CostLineKind.equipment]!.length, 1);
    expect(second.lines[CostLineKind.otherExpense]!.length, 1);

    // مجاميع الأقسام على مستوى الملف.
    final Map<CostLineKind, double> totals = result.totals();
    expect(totals[CostLineKind.rawMaterial], 4070000 + 480000 + 51600 + 102000);
    expect(
      totals[CostLineKind.nonRawMaterial],
      totals[CostLineKind.rawMaterial],
    );
    expect(totals[CostLineKind.equipment], 660000 + 560000 + 210000);
  });

  test('التكلفة اليدوية عندما لا يطابق الإجمالي معادلة القسم', () {
    // سطر عمالة إجماليه لا يطابق العدد × الأجرة × المدة.
    final List<BoqRawSheet> sheets = <BoqRawSheet>[
      BoqRawSheet(
        name: 'العمالة',
        rows: <List<String>>[
          <String>['تكلفة الأجور المباشره ( العمالة )'],
          <String>[
            'رقم البند',
            'تفاصيل عقد المشروع',
            'تفاصيل الاجور',
            'الوحدة',
            'سعر الوحده',
            'العدد',
            'اجمالي الكمية',
            'اجمالي التكلفة قبل الضرائب',
            'إجمالي التكلفة شامل الضرائب',
          ],
          <String>[
            '1',
            'بند تجريبي للاختبار',
            'نجار',
            'يوم',
            '4,000.00',
            '3',
            '90.00',
            '405,000.00',
            '437,096.77',
          ],
        ],
      ),
    ];

    final CostBreakdownParseResult result =
        CostBreakdownExcelParser.parseSheets(sheets);
    final CostBreakdownGroup group = result.groups.single;
    final Map<String, dynamic> line =
        group.lines[CostLineKind.labor]!.single;

    // المعادلة تعطي 3 × 4,000 × 30 = 360,000 بينما الإجمالي 405,000.
    expect(line[CostLineSchema.manualKey], isTrue);
    expect(line[CostLineSchema.costKey], 405000.0);
    expect(CostLineSchema.of(CostLineKind.labor).costOf(line), 405000.0);
  });

  test('المطابقة برقم البند ثم الاسم والتقارب', () {
    final CostBreakdownParseResult result = CostBreakdownExcelParser.parseSheets(
      <BoqRawSheet>[
        BoqRawSheet(name: 'المواد الأولية', rows: _materialsSheet()),
        BoqRawSheet(name: 'بنود العقد', rows: _contractItemsSheet()),
      ],
    );

    final List<ProjectCostExcelItem> items = <ProjectCostExcelItem>[
      _item('item-1', '1', 'توريد وتنفيذ انابيب PVC قطر 4 هنش مع كل ما يتعلق به'),
      _item('item-2', '2', 'توريد وتنفيذ قواعد مسلحة بأبعاد 100×100×120 سم'),
    ];

    final List<CostBreakdownMatch> matches =
        CostBreakdownExcelParser.matchGroups(result.groups, items);

    expect(matches.length, 2);
    expect(matches[0].canImport, isTrue);
    expect(matches[0].item!.id, 'item-1');
    expect(matches[1].canImport, isTrue);
    expect(matches[1].item!.id, 'item-2');
  });

  test('بند غير موجود في المشروع يظهر سبب عدم المطابقة', () {
    final CostBreakdownParseResult result = CostBreakdownExcelParser.parseSheets(
      <BoqRawSheet>[BoqRawSheet(name: 'المواد الأولية', rows: _materialsSheet())],
    );

    final List<CostBreakdownMatch> matches =
        CostBreakdownExcelParser.matchGroups(result.groups, <ProjectCostExcelItem>[
      _item('item-9', '9', 'بند آخر غير ذي صلة بالملف نهائيًا'),
    ]);

    expect(matches.length, 2);
    expect(matches[0].canImport, isFalse);
    expect(matches[0].error, contains('لم يُعثر'));
  });

  test('ورقة واحدة بلا رأس أعمدة لا تُقرأ ولا تُفسد البقية', () {
    final List<BoqRawSheet> sheets = <BoqRawSheet>[
      BoqRawSheet(name: 'ملخص', rows: _overviewSheet()),
      BoqRawSheet(name: 'مصروفات أخرى', rows: _otherExpensesSheet()),
    ];

    final CostBreakdownParseResult result =
        CostBreakdownExcelParser.parseSheets(sheets);

    expect(result.ok, isTrue);
    expect(result.foundCategories, <CostLineKind>{CostLineKind.otherExpense});
    expect(result.groups.length, 2);
  });

  test('صفوف البند المدمجة تُسند لبند الصف الأول وليس بندًا جديدًا', () {
    // أرقام البنود تتصاعد: 1 ثم 2 — أرقام الأسعار المدمجة (مثل 5,660)
    // أو الإجماليات (مثل 13,351,940) في عمود الرقم لا تُفتح بندًا جديدًا.
    final CostBreakdownParseResult result = CostBreakdownExcelParser.parseSheets(
      <BoqRawSheet>[BoqRawSheet(name: 'المواد الأولية', rows: _materialsSheet())],
    );

    expect(result.groups.length, 2);
    expect(
      result.groups.map((CostBreakdownGroup g) => g.serialNumber).toList(),
      <int>[1, 2],
    );
    // البند الأول يحمل سطريه (المواسير واللي) والصفوف المدمجة بلا أسماء
    // لا تضيف أسطرًا.
    expect(result.groups.first.lines[CostLineKind.rawMaterial]!.length, 2);
  });

  test('كل الأقسام متتابعة في ورقة واحدة تُقرأ كلها بأقسامها الصحيحة', () {
    // ملف واحد بورقة واحدة: كل قسم له عنوانه وصف أعمدته الخاص، والأقسام
    // متتابعة تحت بعضها كما تُصدَّر من نظام التكلفة.
    final List<List<String>> rows = <List<String>>[
      <String>['التكلفة التقديرية والموازنة لمشروع تاهيل وترميم شارع 28'],
      ..._contractItemsSheet().sublist(1),
      <String>['تكلفة المواد المباشره ( ألاولية :- اسمنت - كري - رمل - احجار - حديد - اسفلت )'],
      ..._materialsSheet().sublist(1),
      <String>['تكلفة المواد المباشره ( الغير أولية )'],
      ..._materialsSheet(nonRaw: true).sublist(1),
      <String>['تكلفة الأجور المباشره ( العمالة )'],
      ..._laborSheet().sublist(1),
      <String>['تكلفة الأجور المباشره ( السائقين )'],
      ..._laborSheet(drivers: true).sublist(1),
      <String>['تكلفة مصروفات المعدات'],
      ..._equipmentSheet().sublist(1),
      <String>['تكلفة المصروفات الأخرى المباشرة غير المواد والأجور'],
      ..._otherExpensesSheet().sublist(1),
    ];

    final CostBreakdownParseResult result = CostBreakdownExcelParser.parseSheets(
      <BoqRawSheet>[BoqRawSheet(name: 'التكلفة التقديرية', rows: rows)],
    );

    expect(result.ok, isTrue);
    expect(result.groups.length, 2);
    expect(result.foundCategories.length, 6);
    expect(result.foundCategories, containsAll(<CostLineKind>[
      CostLineKind.rawMaterial,
      CostLineKind.nonRawMaterial,
      CostLineKind.labor,
      CostLineKind.driversSupervisors,
      CostLineKind.equipment,
      CostLineKind.otherExpense,
    ]));
    expect(result.contractItemsCount, 2);
    expect(result.warnings, isEmpty);

    // البند الأول يحمل أسطر كل الأقسام الستة.
    final CostBreakdownGroup first =
        result.groups.firstWhere((CostBreakdownGroup g) => g.serialNumber == 1);
    expect(first.itemName, contains('انابيب PVC'));
    expect(first.lines[CostLineKind.rawMaterial]!.length, 2);
    expect(first.lines[CostLineKind.nonRawMaterial]!.length, 2);
    expect(first.lines[CostLineKind.labor]!.length, 2);
    expect(first.lines[CostLineKind.driversSupervisors]!.length, 2);
    expect(first.lines[CostLineKind.equipment]!.length, 2);
    expect(first.lines[CostLineKind.otherExpense]!.length, 2);

    // الأقسام لم تتداخل: كل سطر في قسمه.
    expect(first.lines[CostLineKind.labor]![0]['job'], 'معلم بناء');
    expect(
      first.lines[CostLineKind.driversSupervisors]![0]['job'],
      'سائق قلاب 30 طن',
    );
    expect(first.lines[CostLineKind.equipment]![0]['equipmentType'], 'قلاب 30 طن');
    expect(first.lines[CostLineKind.otherExpense]![0]['expenseName'], 'نقل الحديد');

    // مجاميع الأقسام مطابقة لقراءة الأوراق المنفصلة.
    final Map<CostLineKind, double> totals = result.totals();
    expect(totals[CostLineKind.rawMaterial], 4070000 + 480000 + 51600 + 102000);
    expect(totals[CostLineKind.equipment], 660000 + 560000 + 210000);
  });

  test('تكرار رأس القسم عند انتقال الصفحات يُعد استمرارًا لا قسمًا جديدًا', () {
    // ورقة المعدات: الرأس يتكرر في منتصف بيانات البند الأول (نفس أعمدة
    // القسم)، فتُقرأ الأسطر بعده كسطور لنفس البند لا قسمًا جديدًا.
    final List<List<String>> body = _equipmentSheet().sublist(1);
    final List<List<String>> rows = <List<String>>[
      <String>['تكلفة مصروفات المعدات'],
      body[0],
      body[1],
      body[0],
      body[2],
      body[3],
    ];

    final CostBreakdownParseResult result = CostBreakdownExcelParser.parseSheets(
      <BoqRawSheet>[BoqRawSheet(name: 'المعدات', rows: rows)],
    );

    expect(result.ok, isTrue);
    expect(result.groups.length, 2);
    expect(result.foundCategories, <CostLineKind>{CostLineKind.equipment});
    expect(result.warnings, isEmpty);

    // البند الأول يحمل قلاب + دركتل (قبل وبعد الرأس المكرر).
    final CostBreakdownGroup first =
        result.groups.firstWhere((CostBreakdownGroup g) => g.serialNumber == 1);
    expect(first.lines[CostLineKind.equipment]!.length, 2);
    expect(first.lines[CostLineKind.equipment]![0]['equipmentType'], 'قلاب 30 طن');
    expect(first.lines[CostLineKind.equipment]![1]['equipmentType'], 'دركتل D155');

    final CostBreakdownGroup second =
        result.groups.firstWhere((CostBreakdownGroup g) => g.serialNumber == 2);
    expect(second.lines[CostLineKind.equipment]!.length, 1);
    expect(second.lines[CostLineKind.equipment]![0]['equipmentType'], 'شيول 950');
  });

  test('قسم بنود العقد وحده في ورقة متراكمة يغذي أسماء البنود دون أسطر', () {
    // ورقة متراكمة: بنود العقد ثم مصروفات أخرى — بنود العقد تُستخدم
    // للأسماء فقط ولا تُنتج أسطر تكلفة.
    final List<List<String>> rows = <List<String>>[
      <String>['التكلفة التقديرية والموازنة'],
      ..._contractItemsSheet().sublist(1),
      <String>['تكلفة المصروفات الأخرى المباشرة غير المواد والأجور'],
      ..._otherExpensesSheet().sublist(1),
    ];

    final CostBreakdownParseResult result = CostBreakdownExcelParser.parseSheets(
      <BoqRawSheet>[BoqRawSheet(name: 'Sheet1', rows: rows)],
    );

    expect(result.ok, isTrue);
    expect(result.foundCategories, <CostLineKind>{CostLineKind.otherExpense});
    expect(result.groups.length, 2);
    expect(result.contractItemsCount, 2);
    // أسماء البنود اكتملت من ورقة بنود العقد.
    expect(
      result.groups.first.itemName,
      contains('انابيب PVC'),
    );
  });
}
