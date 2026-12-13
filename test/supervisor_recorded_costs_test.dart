import 'package:flutter_test/flutter_test.dart';

import 'package:azal/core/constants/unit_analysis_prices.dart';
import 'package:azal/core/services/unit_analysis_seed.dart';
import 'package:azal/core/utils/cost_lines.dart';
import 'package:azal/core/utils/supervisor_cost_report.dart';

Map<String, dynamic> _line({
  required CostLineKind kind,
  required String label,
  required double price,
  required double quantity,
  double count = 1,
}) {
  final line = buildCostLine(kind: kind, label: label, price: price);
  switch (kind) {
    case CostLineKind.rawMaterial:
    case CostLineKind.nonRawMaterial:
    case CostLineKind.otherExpense:
      line['quantity'] = quantity;
      break;
    case CostLineKind.equipment:
      line['count'] = count;
      line['quantity'] = quantity;
      break;
    case CostLineKind.labor:
    case CostLineKind.driversSupervisors:
      line['count'] = count;
      line['duration'] = quantity;
      break;
  }
  return line;
}

void main() {
  final day = DateTime(2026, 12, 9);
  final nextDay = DateTime(2026, 12, 10);

  group('تمييز أسطر المشرف عن كتالوج الأسعار', () {
    test('جدول التحليل المزروع كاملاً بكميات صفرية ليس تكلفة مسجَّلة', () {
      final item = <String, dynamic>{
        'id': 'i1',
        'projectId': 'p1',
        'itemDefinitionName': 'أعمال الأسفلت',
        'contractQuantity': 100,
        'unit': 'م²',
        ...UnitAnalysisSeed.saveData(contractQuantity: 100),
      };

      final report = SupervisorRecordedCosts.build(
        items: [item],
        projectId: 'p1',
        start: day,
        endExclusive: nextDay,
      );

      expect(unitAnalysisRowCount, greaterThan(100));
      expect(
        CostLines.fromData(item, actual: true).lineCount,
        unitAnalysisRowCount,
      );
      expect(report.recorded, isEmpty);
      expect(report.pending, hasLength(1));
      expect(report.actualTotal, 0);
      expect(report.recordedLineCount, 0);
    });

    test('عدد العمالة ١ مع مدة ٠ ومعدة بعدد ١ وكمية ٠ لا يُعدان استهلاكاً', () {
      final labor = CostLineSchema.of(CostLineKind.labor);
      final equipment = CostLineSchema.of(CostLineKind.equipment);
      final seededLabor = buildCostLine(
        kind: CostLineKind.labor,
        label: 'نجار مسلّح',
        price: 13830,
      );
      final seededEquipment = buildCostLine(
        kind: CostLineKind.equipment,
        label: 'حفارة D155',
        price: 23100,
      );

      expect(seededLabor['count'], 1);
      expect(seededLabor['duration'], 0);
      expect(labor.hasConsumedQuantity(seededLabor), isFalse);
      expect(labor.isRecordedActual(seededLabor), isFalse);
      expect(equipment.hasConsumedQuantity(seededEquipment), isFalse);
      expect(equipment.isRecordedActual(seededEquipment), isFalse);

      // عند إلغاء التعليم تُصفَّر كل عوامل الكمية أيضاً.
      final deselected = _line(
        kind: CostLineKind.labor,
        label: 'عمال',
        price: 8500,
        quantity: 0,
        count: 0,
      );
      expect(labor.isRecordedActual(deselected), isFalse);
    });

    test('كمية بلا سعر معتمد تظهر للمتابعة بقيمة صفر وتنبيه صريح', () {
      final schema = CostLineSchema.of(CostLineKind.rawMaterial);
      final record = SupervisorRecordedCosts.forItem(
        item: {
          'id': 'i2',
          'projectId': 'p1',
          'itemDefinitionName': 'ردميات',
          'actualCostsBy': 'sup1',
          'rawMaterialActualLines': [
            _line(
              kind: CostLineKind.rawMaterial,
              label: 'ماء',
              price: 0,
              quantity: 4,
            ),
          ],
        },
        userNames: const {'sup1': 'سالم'},
      );

      expect(record.hasRecordedCosts, isTrue);
      expect(record.hasUnpricedQuantity, isTrue);
      expect(record.actualTotal, 0);
      final line = record.recordedLines[CostLineKind.rawMaterial].single;
      expect(
        schema.describeRecordedQuantity(line),
        contains('بانتظار اعتماد السعر'),
      );
    });

    test('السطر المستبعد لا يظهر حتى مع وجود كمية أو تكلفة', () {
      final excluded = _line(
        kind: CostLineKind.otherExpense,
        label: 'نقل',
        price: 500,
        quantity: 2,
      )..[CostLineSchema.excludedKey] = true;
      final schema = CostLineSchema.of(CostLineKind.otherExpense);
      expect(schema.isRecordedActual(excluded), isFalse);
    });
  });

  group('SupervisorRecordedCosts — مصدر الحقيقة وحركة اليوم', () {
    test('يحسب أسطر المشرف فقط بلا مضاعفة items مع item_details', () {
      // كما يفعل محرر المشرف: يعدّل كمية السطر المزروع نفسه ولا يضيف اسماً مكرراً.
      final seededRaw = <Map<String, dynamic>>[
        for (final raw in UnitAnalysisSeed.lines[CostLineKind.rawMaterial]!)
          Map<String, dynamic>.from(raw),
      ];
      final bitumen = seededRaw.firstWhere(
        (line) => line['materialName'] == 'بيتومين خام',
      );
      bitumen['quantity'] = 2;
      bitumen['picked'] = true;

      final actualLines = <String, dynamic>{
        'rawMaterialActualLines': seededRaw,
        'laborActualLines': [
          _line(
            kind: CostLineKind.labor,
            label: 'نجار مسلّح',
            price: 10000,
            quantity: 3,
            count: 2,
          ),
        ],
        'actualCostsBy': 'sup1',
        'actualCostsUpdatedAt': DateTime(2026, 12, 9, 11, 30),
      };
      final saved = CostLines({
        CostLineKind.rawMaterial: [
          _line(
            kind: CostLineKind.rawMaterial,
            label: 'بيتومين خام',
            price: 420000,
            quantity: 2,
          ),
        ],
        CostLineKind.labor: [
          _line(
            kind: CostLineKind.labor,
            label: 'نجار مسلّح',
            price: 10000,
            quantity: 3,
            count: 2,
          ),
        ],
      }).toSaveData(actual: true, contractQuantity: 100);

      final item = <String, dynamic>{
        'id': 'i1',
        'projectId': 'p1',
        'itemDefinitionName': 'طبقة إسفلتية',
        'code': 'A-1',
        'contractQuantity': 100,
        'executedQuantity': 40,
        'unit': 'م²',
        'rawMaterialsCost': 1000000,
        'equipmentLines': [
          _line(
            kind: CostLineKind.equipment,
            label: 'حفار',
            price: 1000,
            quantity: 1,
          ),
        ],
        'equipmentCost': 1150,
        'equipmentTaxRate': 15,
        'equipmentTaxAmount': 150,
        ...actualLines,
        ...saved,
      };
      // نسخة المرآة في item_details تحمل البيانات نفسها ولا يجوز جمعها مرتين.
      final details = <String, dynamic>{...item, ...actualLines, ...saved};

      final report = SupervisorRecordedCosts.build(
        items: [item],
        itemDetails: {'i1': details},
        assignments: {
          'i1': {
            'itemId': 'i1',
            'supervisorId': 'sup1',
            'supervisorName': 'اسم قديم',
            'active': true,
          },
        },
        userNames: const {'sup1': 'أحمد المشرف'},
        projectId: 'p1',
        start: day,
        endExclusive: nextDay,
        changes: [
          {
            'projectId': 'p1',
            'itemId': 'i1',
            'kind': 'supervisor',
            'amount': 900000,
            'createdBy': 'sup1',
            'createdAt': DateTime(2026, 12, 9, 9),
          },
          {
            'projectId': 'p1',
            'itemId': 'i1',
            'kind': 'supervisor',
            'amount': -20000,
            'createdBy': 'sup1',
            'createdAt': DateTime(2026, 12, 9, 11, 30),
          },
          {
            'projectId': 'p1',
            'itemId': 'i1',
            'kind': 'supervisor',
            'amount': 50000,
            'createdAt': DateTime(2026, 12, 8, 9),
          },
          {
            'projectId': 'p1',
            'itemId': 'i1',
            'kind': 'price',
            'amount': 30000,
            'createdAt': DateTime(2026, 12, 9, 12),
          },
          {
            'projectId': 'p2',
            'itemId': 'i9',
            'kind': 'supervisor',
            'amount': 777777,
            'createdAt': DateTime(2026, 12, 9, 10),
          },
        ],
      );

      expect(report.items, hasLength(1));
      final record = report.recorded.single;
      expect(record.actualSourceName, 'items');
      expect(record.recordedLineCount, 2);
      // 2 × 420000 + 2 × 3 × 10000 = 900000 (وليس 1800000 ولا مخطط البند).
      expect(record.actualTotal, 900000);
      expect(report.actualTotal, 900000);
      expect(record.plannedTotal, 1001150);
      expect(report.plannedByCategory['equipment'], 1150);
      expect(record.supervisorName, 'أحمد المشرف');
      expect(record.hasSupervisorStamp, isTrue);
      expect(record.dayChange, 880000);
      expect(report.supervisorChange, 880000);
      expect(report.priceChange, 30000);
    });

    test('يستخدم item_details عند غياب الفعلي في items أو عند كون ختمها أحدث', () {
      final seededOnly = <String, dynamic>{
        'id': 'i3',
        'projectId': 'p1',
        'itemDefinitionName': 'أعمال حجر',
        ...UnitAnalysisSeed.saveData(contractQuantity: 10),
      };
      final detailsSave = CostLines({
        CostLineKind.rawMaterial: [
          _line(
            kind: CostLineKind.rawMaterial,
            label: 'حجر جدران',
            price: 500,
            quantity: 20,
          ),
        ],
      }).toSaveData(actual: true, contractQuantity: 10);

      final fallback = SupervisorRecordedCosts.forItem(
        item: seededOnly,
        details: {
          ...detailsSave,
          'supervisorId': 'sup2',
          'supervisorName': 'مشرف التفاصيل',
          'actualCostsBy': 'sup2',
          'actualCostsUpdatedAt': DateTime(2026, 12, 9, 8),
        },
      );
      expect(fallback.actualSourceName, 'item_details');
      expect(fallback.actualTotal, 10000);
      expect(fallback.supervisorName, 'مشرف التفاصيل');

      final newerDetails = SupervisorRecordedCosts.forItem(
        item: {
          ...seededOnly,
          ...detailsSave,
          'actualCostsBy': 'sup2',
          'actualCostsUpdatedAt': DateTime(2026, 12, 9, 8),
        },
        details: {
          ...CostLines({
            CostLineKind.rawMaterial: [
              _line(
                kind: CostLineKind.rawMaterial,
                label: 'حجر جدران',
                price: 500,
                quantity: 30,
              ),
            ],
          }).toSaveData(actual: true, contractQuantity: 10),
          'actualCostsBy': 'sup2',
          'actualCostsUpdatedAt': DateTime(2026, 12, 9, 9),
        },
      );
      expect(newerDetails.actualSourceName, 'item_details');
      expect(newerDetails.actualTotal, 15000);
    });

    test('يُبقي التكلفة اليدوية والرصيد القديم وفرق المجاميع المحفوظة', () {
      final manual = SupervisorRecordedCosts.forItem(
        item: {
          'id': 'i4',
          'projectId': 'p1',
          'otherExpenseActualLines': [
            {
              'expenseName': 'فحص مختبر',
              'unit': 'مقطوعية',
              'unitPrice': 0,
              'quantity': 0,
              'manual': true,
              'cost': 1500,
            },
          ],
          'otherExpensesActualCost': 1500,
          'rawMaterialActualLines': [
            _line(
              kind: CostLineKind.rawMaterial,
              label: 'أسمنت',
              price: 1000,
              quantity: 2,
            ),
          ],
          // رصيد قديم أعلى من تفصيل الأسطر لا يضيع من التقرير.
          'rawMaterialsActualCost': 5000,
        },
      );
      expect(manual.recordedLineCount, 2);
      expect(manual.unitemizedOf(CostLineKind.rawMaterial), closeTo(3000, 1e-9));
      expect(manual.actualTotal, closeTo(6500, 1e-9));
      final manualLine =
          manual.recordedLines[CostLineKind.otherExpense].single;
      expect(
        CostLineSchema.of(CostLineKind.otherExpense)
            .describeRecordedQuantity(manualLine),
        'تكلفة مسجّلة مباشرة',
      );

      final legacy = SupervisorRecordedCosts.forItem(
        item: {
          'id': 'i5',
          'projectId': 'p1',
          'itemDefinitionName': 'بند قديم',
          'rawMaterialsActualCost': 7000,
          'supervisorName': 'مشرف قديم',
        },
      );
      expect(legacy.hasRecordedCosts, isTrue);
      expect(legacy.actualTotal, 7000);
      expect(legacy.hasSupervisorStamp, isFalse);
      expect(legacy.supervisorName, 'مشرف قديم');
    });
  });
}
