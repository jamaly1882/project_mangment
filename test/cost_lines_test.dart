import 'package:flutter_test/flutter_test.dart';

import 'package:azal/core/utils/cost_lines.dart';
import 'package:azal/core/utils/costs.dart';

// ============================================================
// جداول أسطر التكلفة (الأقسام الستة): المعادلات، التثبيت اليدوي،
// المجاميع، الحفظ، والترحيل من الإدخال القديم
// ============================================================

Map<String, dynamic> rawMaterialLine({
  String name = 'إسمنت',
  String unit = 'كيس',
  double unitPrice = 15000,
  double quantity = 40,
  double? cost,
  bool manual = false,
}) {
  return <String, dynamic>{
    'materialName': name,
    'unit': unit,
    'unitPrice': unitPrice,
    'quantity': quantity,
    if (cost != null) CostLineSchema.costKey: cost,
    if (manual) CostLineSchema.manualKey: true,
  };
}

void main() {
  group('معادلات الأقسام الستة', () {
    test('مواد أولية: سعر الوحدة × الكمية', () {
      final schema = CostLineSchema.of(CostLineKind.rawMaterial);

      expect(
        schema.computedCost(rawMaterialLine(unitPrice: 100, quantity: 3)),
        300,
      );
    });

    test('مواد غير أولية: سعر الوحدة × الكمية', () {
      final schema = CostLineSchema.of(CostLineKind.nonRawMaterial);

      expect(
        schema.computedCost(<String, dynamic>{
          'materialName': 'ديزل',
          'unit': 'لتر',
          'unitPrice': 475,
          'quantity': 100,
        }),
        47500,
      );
    });

    test('العمالة: العدد × الأجرة × المدة', () {
      final schema = CostLineSchema.of(CostLineKind.labor);

      expect(
        schema.computedCost(<String, dynamic>{
          'job': 'نجار',
          'wageBasis': 'يومي',
          'count': 2,
          'wage': 12000,
          'duration': 5,
        }),
        120000,
      );
    });

    test('سائقين ومشرفين: العدد × الأجرة × المدة', () {
      final schema = CostLineSchema.of(CostLineKind.driversSupervisors);

      expect(
        schema.computedCost(<String, dynamic>{
          'job': 'سائق حفار',
          'wageBasis': 'يومي',
          'count': 1,
          'wage': 11500,
          'duration': 4,
        }),
        46000,
      );
    });

    test('المعدات: العدد × سعر الوحدة × الكمية', () {
      final schema = CostLineSchema.of(CostLineKind.equipment);

      expect(
        schema.computedCost(<String, dynamic>{
          'equipmentType': 'حفار',
          'count': 1,
          'unit': 'ساعة',
          'unitPrice': 25000,
          'quantity': 8,
        }),
        200000,
      );
    });

    test('مصروفات أخرى: الكمية × التكلفة', () {
      final schema = CostLineSchema.of(CostLineKind.otherExpense);

      expect(
        schema.computedCost(<String, dynamic>{
          'expenseName': 'رسوم ونثريات',
          'unit': 'مقطوع',
          'quantity': 2,
          'unitPrice': 5000,
        }),
        10000,
      );
    });

    test('التكلفة المثبتة يدويًا تتقدم على المحسوبة', () {
      final schema = CostLineSchema.of(CostLineKind.rawMaterial);

      final line = rawMaterialLine(
        unitPrice: 100,
        quantity: 3,
        cost: 999,
        manual: true,
      );

      expect(schema.costOf(line), 999);
      expect(schema.computedCost(line), 300);
    });

    test('بدون تثبيت يدوي تُستخدم القيمة المحسوبة', () {
      final schema = CostLineSchema.of(CostLineKind.rawMaterial);

      final line = rawMaterialLine(unitPrice: 100, quantity: 3, cost: 999);

      expect(schema.costOf(line), 300);
    });

    test('لا يقبل قيما سالبة', () {
      final schema = CostLineSchema.of(CostLineKind.rawMaterial);

      final line = rawMaterialLine(
        unitPrice: -100,
        quantity: 3,
        cost: -50,
        manual: true,
      );

      expect(schema.costOf(line), 0);
    });
  });

  group('CostLines', () {
    CostLines sample() {
      return CostLines(<CostLineKind, List<Map<String, dynamic>>>{
        CostLineKind.rawMaterial: [
          rawMaterialLine(unitPrice: 15000, quantity: 40),
        ],
        CostLineKind.nonRawMaterial: [
          <String, dynamic>{
            'materialName': 'ديزل',
            'unit': 'لتر',
            'unitPrice': 180,
            'quantity': 100,
          },
        ],
        CostLineKind.equipment: [
          <String, dynamic>{
            'equipmentType': 'حفار',
            'count': 1,
            'unit': 'ساعة',
            'unitPrice': 25000,
            'quantity': 8,
          },
        ],
        CostLineKind.labor: [
          <String, dynamic>{
            'job': 'نجار',
            'wageBasis': 'يومي',
            'count': 2,
            'wage': 12000,
            'duration': 5,
          },
        ],
        CostLineKind.driversSupervisors: [
          <String, dynamic>{
            'job': 'سائق',
            'wageBasis': 'يومي',
            'count': 1,
            'wage': 10000,
            'duration': 2,
          },
        ],
        CostLineKind.otherExpense: [
          <String, dynamic>{
            'expenseName': 'أجرة قلعقة',
            'unit': 'مقطوع',
            'quantity': 1,
            'unitPrice': 5000,
          },
        ],
      });
    }

    test('مجاميع الأقسام الستة والإجمالي العام', () {
      final lines = sample();

      expect(lines.totalOf(CostLineKind.rawMaterial), 600000);
      expect(lines.totalOf(CostLineKind.nonRawMaterial), 18000);
      expect(lines.totalOf(CostLineKind.equipment), 200000);
      expect(lines.totalOf(CostLineKind.labor), 120000);
      expect(lines.totalOf(CostLineKind.driversSupervisors), 20000);
      expect(lines.totalOf(CostLineKind.otherExpense), 5000);
      expect(lines.grandTotal, 963000);
      expect(lines.lineCount, 6);
    });

    test('categoryTotals يستخدم مفاتيح الأقسام الستة', () {
      final totals = sample().categoryTotals();

      expect(totals[ProjectCosts.rawMaterials], 600000);
      expect(totals[ProjectCosts.nonRawMaterials], 18000);
      expect(totals[ProjectCosts.equipment], 200000);
      expect(totals[ProjectCosts.labor], 120000);
      expect(totals[ProjectCosts.driversSupervisors], 20000);
      expect(totals[ProjectCosts.otherExpenses], 5000);
    });

    test('toSaveData يكتب الأسطر والمجاميع ومرايا تكلفة الوحدة', () {
      final data = sample().toSaveData(contractQuantity: 100);

      expect(data['rawMaterialLines'], hasLength(1));
      expect(data['rawMaterialsCost'], 600000);
      expect(data['rawMaterialsUnitCost'], 6000);
      expect(data['nonRawMaterialsCost'], 18000);
      expect(data['equipmentCost'], 200000);
      expect(data['laborCost'], 120000);
      expect(data['driversSupervisorsCost'], 20000);
      expect(data['otherExpensesCost'], 5000);
      expect(data[ProjectCosts.totalField], 963000);
      expect(data['costsModel'], 'lines');
      expect(data['costsLineCount'], 6);
    });

    test('ضريبة البند تُضاف مرة واحدة إلى المعدات المخططة لا الفعلية', () {
      final lines = CostLines(<CostLineKind, List<Map<String, dynamic>>>{
        CostLineKind.rawMaterial: [
          rawMaterialLine(unitPrice: 100, quantity: 2),
        ],
        CostLineKind.equipment: [
          <String, dynamic>{
            'equipmentType': 'حفار',
            'count': 2,
            'unit': 'ساعة',
            'unitPrice': 100,
            'quantity': 1,
          },
          <String, dynamic>{
            'equipmentType': 'قلاب',
            'count': 1,
            'unit': 'ساعة',
            'unitPrice': 50,
            'quantity': 2,
          },
        ],
      });

      final planned = lines.toSaveData(
        contractQuantity: 10,
        equipmentTaxRate: 15,
      );
      expect(lines.equipmentTaxAmount(15), 45);
      expect(lines.totalOf(CostLineKind.equipment, equipmentTaxRate: 15), 345);
      expect(lines.grandTotalWithEquipmentTax(15), 545);
      expect(
        lines
            .diff(CostLines(), equipmentTaxRate: 15)
            .linesOf(CostLineKind.equipment)
            .map((row) => row.planned)
            .toList(),
        <double>[230, 115],
      );
      expect(planned['equipmentTaxAmount'], 45);
      expect(planned['equipmentCost'], 345);
      expect(planned['equipmentUnitCost'], 30);
      expect(planned[ProjectCosts.totalField], 545);
      expect(ProjectCosts.totalOf(planned), 545);
      // تكلفة المنفذ تعتمد على تكلفة الوحدة قبل الضريبة المخططة.
      expect(ProjectCosts.totalUnitCost(planned), 50);

      final actual = lines.toSaveData(
        actual: true,
        contractQuantity: 10,
        equipmentTaxRate: 15,
      );
      expect(actual['equipmentActualCost'], 300);
      expect(actual[ProjectCosts.actualTotalField], 500);
      expect(actual, isNot(contains(ProjectCosts.equipmentTaxAmountField)));
    });

    test('ضريبة المشروع لا تُطبق على المعدات ولا تُستخدم كضريبة بند', () {
      expect(
        ProjectCosts.totalOf(<String, dynamic>{
          'projectId': 'p1',
          'equipmentCost': 100,
          'taxRate': 15,
        }),
        100,
      );
      expect(
        ProjectCosts.totalOf(<String, dynamic>{
          'projectId': 'p1',
          'contractQuantity': 10,
          'equipmentCost': 100,
          'taxRate': 15,
        }),
        115,
      );
      expect(
        ProjectCosts.totalOf(<String, dynamic>{
          'equipmentCost': 115,
          'equipmentTaxAmount': 15,
          'equipmentTaxRate': 15,
        }),
        115,
      );

      final restored = CostLines.fromData(<String, dynamic>{
        'contractQuantity': 10,
        'equipmentCost': 345,
        'equipmentTaxAmount': 45,
        'equipmentTaxRate': 15,
      });
      expect(restored.totalOf(CostLineKind.equipment), 300);
      expect(
        restored.totalOf(
          CostLineKind.equipment,
          equipmentTaxRate: 15,
        ),
        345,
      );
    });

    test('toSaveData بوضع الفعلي يكتب حقول Actual', () {
      final data = sample().toSaveData(actual: true, contractQuantity: 10);

      expect(data['rawMaterialActualLines'], isNotNull);
      expect(data['rawMaterialsActualCost'], 600000);
      expect(data['rawMaterialsActualUnitCost'], 60000);
      expect(data[ProjectCosts.actualTotalField], 963000);
      expect(data['rawMaterialsCost'], isNull);
      expect(data['actualCostsModel'], 'lines');
    });

    test('التحقق: وحدة فارغة تُرفض، وسطر سليم يمر', () {
      final bad = CostLines(<CostLineKind, List<Map<String, dynamic>>>{
        CostLineKind.rawMaterial: [rawMaterialLine(unit: '')],
      });

      expect(bad.validate(), isNotEmpty);
      expect(bad.validate().first, contains('الوحدة'));

      final good = CostLines(<CostLineKind, List<Map<String, dynamic>>>{
        CostLineKind.rawMaterial: [rawMaterialLine()],
      });

      expect(good.validate(), isEmpty);
    });

    test('summaryLabel يصف عدد الأسطر لكل قسم', () {
      expect(
        sample().summaryLabel(),
        '1 مواد أولية، 1 غير أولية، 1 معدات، 1 مهن، 1 سائقين/مشرفين، 1 مصروفات أخرى',
      );
      expect(CostLines().summaryLabel(), 'بدون بنود');
    });
  });

  group('مقارنة الأسطر سطرًا بسطر', () {
    CostLines planned() {
      return CostLines(<CostLineKind, List<Map<String, dynamic>>>{
        CostLineKind.rawMaterial: [
          rawMaterialLine(unitPrice: 100, quantity: 5),
          rawMaterialLine(name: 'حديد', unit: 'طن', unitPrice: 1000, quantity: 1),
        ],
        CostLineKind.labor: [
          <String, dynamic>{
            'job': 'نجار',
            'wageBasis': 'يومي',
            'count': 1,
            'wage': 500,
            'duration': 2,
          },
        ],
      });
    }

    CostLines actual() {
      return CostLines(<CostLineKind, List<Map<String, dynamic>>>{
        CostLineKind.rawMaterial: [
          rawMaterialLine(unitPrice: 120, quantity: 5),
          rawMaterialLine(name: 'حديد', unit: 'طن', unitPrice: 500, quantity: 1),
        ],
        CostLineKind.equipment: [
          <String, dynamic>{
            'equipmentType': 'حفار',
            'count': 1,
            'unit': 'ساعة',
            'unitPrice': 300,
            'quantity': 2,
          },
        ],
      });
    }

    test('كل قسم يعطي سطر ملخصًا ثم أسطره', () {
      final diff = planned().diff(actual());

      expect(diff.hasAny, isTrue);
      expect(diff.rows.first.isCategorySummary, isTrue);

      final materialRows = diff.rows
          .where((r) => r.kind == CostLineKind.rawMaterial)
          .toList();

      expect(materialRows, hasLength(3));
      expect(materialRows.first.index, -1);
      expect(materialRows.first.planned, 1500);
      expect(materialRows.first.actual, 1100);
      expect(materialRows.first.delta, -400);

      expect(materialRows[1].label, 'إسمنت (كيس)');
      expect(materialRows[1].planned, 500);
      expect(materialRows[1].actual, 600);
      expect(materialRows[1].overBudget, isTrue);
      expect(materialRows[1].note, 'تجاوز');

      expect(materialRows[2].note, 'أقل من المخطط');
    });

    test('إجماليات الفرق والنسبة والتجاوز', () {
      final diff = planned().diff(actual());

      expect(diff.plannedTotal, 2500);
      expect(diff.actualTotal, 1700);
      expect(diff.delta, -800);
      expect(diff.hasDifference, isTrue);
      expect(diff.overBudget, isFalse);
      expect(diff.overrun, 700);
      expect((diff.ratio * 100).round(), 68);
      expect(diff.summaryLabel(), contains('أقل من المخطط'));
    });
  });

  group('الترحيل من الإدخال القديم (4 أقسام -> 6 أقسام)', () {
    test('رقم مفرد قديم لقسم materialsCost يتحول إلى rawMaterial', () {
      final lines = CostLines.fromData(
        <String, dynamic>{'materialsCost': 5000},
        contractQuantity: 10,
        unit: 'م3',
      );

      final materialLines = lines[CostLineKind.rawMaterial];

      expect(materialLines, hasLength(1));
      expect(lines.totalOf(CostLineKind.rawMaterial), 5000);
    });

    test('أسطر materialLines و fuelActualLines القديمة تُرحّل تلقائيًا', () {
      final planned = CostLines.fromData(<String, dynamic>{
        'materialLines': [rawMaterialLine(unitPrice: 100, quantity: 2)],
      });
      expect(planned.totalOf(CostLineKind.rawMaterial), 200);

      final actual = CostLines.fromData(
        <String, dynamic>{
          'fuelActualLines': [
            <String, dynamic>{
              'fuelType': 'ديزل',
              'quantity': 100,
              'pricePerLiter': 360,
            },
          ],
        },
        actual: true,
      );
      expect(actual.totalOf(CostLineKind.nonRawMaterial), 36000);
      expect(
        actual[CostLineKind.nonRawMaterial].single['materialName'],
        'ديزل',
      );
    });

    test('وثيقة بلا تكاليف تعيد حزمة فارغة', () {
      final lines = CostLines.fromData(<String, dynamic>{});

      expect(lines.isEmpty, isTrue);
      expect(lines.grandTotal, 0);
      expect(lines.validate(), isEmpty);
    });
  });

  // ============================================================
  // ربط الأقسام بمفاتيح ProjectCosts (categoryKey) — كان خطأ بناء
  // حين استُدعي kind.categoryKey دون تعريفه على التعداد.
  // ============================================================

  group('categoryKey على CostLineKind', () {
    test('كل قسم له مفتاح مطابق لقسم من أقسام ProjectCosts', () {
      const expected = <CostLineKind, String>{
        CostLineKind.rawMaterial: 'raw_materials',
        CostLineKind.nonRawMaterial: 'non_raw_materials',
        CostLineKind.equipment: 'equipment',
        CostLineKind.labor: 'labor',
        CostLineKind.driversSupervisors: 'drivers_supervisors',
        CostLineKind.otherExpense: 'other_expenses',
      };

      for (final kind in CostLineKind.values) {
        expect(kind.categoryKey, expected[kind]);
        final category = ProjectCosts.categoryByKey(kind.categoryKey);

        expect(category, isNotNull);
        expect(kind.categoryColor, category!.color);
        expect(kind.categoryLabel, category.label);
        expect(kind.categoryIcon, category.icon);
      }
    });

    test('CostLineSchema يمرّر categoryKey و categoryColor', () {
      for (final schema in CostLineSchema.ordered) {
        expect(schema.categoryKey, schema.kind.categoryKey);
        expect(schema.categoryColor, schema.kind.categoryColor);
      }
    });

    test('costLineKindOfCategoryKey يعيد القسم من مفتاحه', () {
      for (final kind in CostLineKind.values) {
        expect(costLineKindOfCategoryKey(kind.categoryKey), kind);
      }
    });

    test('المفاتيح القديمة materials / fuel تُترجم إلى الأقسام الستة', () {
      expect(normalizeCostCategoryKey('materials'), 'raw_materials');
      expect(normalizeCostCategoryKey('fuel'), 'non_raw_materials');
      expect(costLineKindOfCategoryKey('materials'), CostLineKind.rawMaterial);
      expect(
        costLineKindOfCategoryKey('fuel'),
        CostLineKind.nonRawMaterial,
      );
      expect(costLineKindOfCategoryKey('غير_معروف'), isNull);
    });

    test('categoryTotals مفاتيحه هي مفاتيح الأقسام نفسها', () {
      final totals = CostLines().categoryTotals();

      expect(
        totals.keys.toSet(),
        CostLineKind.values.map((kind) => kind.categoryKey).toSet(),
      );
    });
  });
}
