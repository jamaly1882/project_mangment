import 'package:flutter_test/flutter_test.dart';

import 'package:azal/core/constants/unit_analysis_prices.dart';
import 'package:azal/core/services/cost_prices.dart';
import 'package:azal/core/services/unit_analysis_seed.dart';
import 'package:azal/core/utils/cost_lines.dart';

// ============================================================
// جدول تحليل الوحدة المضمّن (الأقسام الستة): اكتمال البيانات وصحة التصنيف
// ============================================================

void main() {
  group('unitAnalysis — اكتمال الجدول', () {
    test('العدد الكلي 133 سطرًا', () {
      expect(unitAnalysisRowCount, 133);
      expect(unitAnalysisAll.length, 133);
      expect(
        unitAnalysisRawMaterialsCount +
            unitAnalysisNonRawMaterialsCount +
            unitAnalysisEquipmentCount +
            unitAnalysisLaborCount +
            unitAnalysisDriversSupervisorsCount +
            unitAnalysisOtherExpensesCount,
        133,
      );
    });

    test('عدد أسطر كل قسم من الأقسام الستة', () {
      expect(unitAnalysisRawMaterials.length, unitAnalysisRawMaterialsCount);
      expect(
        unitAnalysisNonRawMaterials.length,
        unitAnalysisNonRawMaterialsCount,
      );
      expect(unitAnalysisEquipment.length, unitAnalysisEquipmentCount);
      expect(unitAnalysisLabor.length, unitAnalysisLaborCount);
      expect(
        unitAnalysisDriversSupervisors.length,
        unitAnalysisDriversSupervisorsCount,
      );
      expect(
        unitAnalysisOtherExpenses.length,
        unitAnalysisOtherExpensesCount,
      );
    });

    test('كل سطر له اسم ومبلغ موجب', () {
      for (final row in unitAnalysisAll) {
        expect(row.name.trim(), isNotEmpty);
        expect(row.amount, greaterThan(0), reason: row.name);
      }
    });

    test('لا أسطر مكررة داخل القسم نفسه', () {
      for (final rows in <List<UnitAnalysisRow>>[
        unitAnalysisRawMaterials,
        unitAnalysisNonRawMaterials,
        unitAnalysisEquipment,
        unitAnalysisLabor,
        unitAnalysisDriversSupervisors,
        unitAnalysisOtherExpenses,
      ]) {
        final names = rows.map((row) => row.name).toList();
        expect(names.toSet().length, names.length);
      }
    });
  });

  group('unitAnalysis — الأسعار المطابقة للملف', () {
    test('مواد غير أولية (الوقود والمياه): ديزل 475 وبترول 475 وقاز 500 وغاز 325', () {
      final prices = <String, double>{
        for (final row in unitAnalysisNonRawMaterials) row.name: row.amount,
      };

      expect(prices['ديزل'], 475);
      expect(prices['بترول'], 475);
      expect(prices['قاز'], 500);
      expect(prices['غاز'], 325);
    });

    test('سائقين ومشرفين: سائق حرارة D155 = 11,500', () {
      final row = unitAnalysisDriversSupervisors.firstWhere(
        (item) => item.name.contains('D155'),
      );

      expect(row.amount, 11500);
    });

    test('المعدات: حرارة D155 = 23,100', () {
      final row = unitAnalysisEquipment.firstWhere(
        (item) => item.name.contains('D155'),
      );

      expect(row.amount, 23100);
    });

    test('المواد الأولية: أسمنت وحديد G40 موجودة بأسعارها', () {
      final materials = <String, double>{
        for (final row in unitAnalysisRawMaterials) row.name: row.amount,
      };

      expect(materials.containsKey('أسمنت'), isTrue);
      expect(materials['أسمنت'], 4000);
      expect(materials['حديد G40'], 400000);
    });
  });

  group('unitAnalysis — بناء أسطر التكاليف', () {
    test('كل سطر عمالة يبني سطر أجور بسعر وبلا مدة', () {
      final schema = CostLineSchema.of(CostLineKind.labor);
      final row = unitAnalysisLabor.first;
      final entry = PriceEntry(
        label: row.name,
        kind: CostLineKind.labor,
        price: row.amount,
      );

      final line = CostPrices.newLine(CostLineKind.labor, entry);

      expect(line['job'], row.name);
      expect(line['wage'], row.amount);
      expect(line['duration'], 0);
      expect(schema.costOf(line), 0);
    });

    test('كل سطر معدات يبني سطر إهلاك بسعر وبلا كمية', () {
      final schema = CostLineSchema.of(CostLineKind.equipment);
      final row = unitAnalysisEquipment.first;
      final entry = PriceEntry(
        label: row.name,
        kind: CostLineKind.equipment,
        price: row.amount,
      );

      final line = CostPrices.newLine(CostLineKind.equipment, entry);

      expect(line['equipmentType'], row.name);
      expect(line['unitPrice'], row.amount);
      expect(line['quantity'], 0);
      expect(schema.costOf(line), 0);
    });

    test('مواد غير أولية (ديزل) تُبنى بسعر الوحدة', () {
      final entry = PriceEntry(
        label: 'ديزل',
        kind: CostLineKind.nonRawMaterial,
        price: 475,
      );

      final line = CostPrices.newLine(CostLineKind.nonRawMaterial, entry);

      expect(line['materialName'], 'ديزل');
      expect(line['unitPrice'], 475);
    });

    test('المواد الأولية تُبنى بسعر الوحدة ووحدة مناسبة', () {
      final entry = PriceEntry(
        label: 'أسمنت',
        kind: CostLineKind.rawMaterial,
        price: 4000,
      );

      final line = CostPrices.newLine(CostLineKind.rawMaterial, entry);

      expect(line['materialName'], 'أسمنت');
      expect(line['unitPrice'], 4000);
      expect((line['unit'] as String).isNotEmpty, isTrue);
    });
  });

  group('UnitAnalysisSeed — بند جديد', () {
    test('كل الأقسام الستة تُبنى بعدد أسطرها وبلا كميات', () {
      final lines = UnitAnalysisSeed.lines;

      expect(lines[CostLineKind.rawMaterial]!.length, unitAnalysisRawMaterialsCount);
      expect(
        lines[CostLineKind.nonRawMaterial]!.length,
        unitAnalysisNonRawMaterialsCount,
      );
      expect(lines[CostLineKind.equipment]!.length, unitAnalysisEquipmentCount);
      expect(lines[CostLineKind.labor]!.length, unitAnalysisLaborCount);
      expect(
        lines[CostLineKind.driversSupervisors]!.length,
        unitAnalysisDriversSupervisorsCount,
      );
      expect(
        lines[CostLineKind.otherExpense]!.length,
        unitAnalysisOtherExpensesCount,
      );
      expect(UnitAnalysisSeed.lineCount, unitAnalysisRowCount);

      for (final line in lines[CostLineKind.rawMaterial]!) {
        expect(line['quantity'], 0);
      }
      for (final line in lines[CostLineKind.nonRawMaterial]!) {
        expect(line['quantity'], 0);
      }
      for (final line in lines[CostLineKind.equipment]!) {
        expect(line['quantity'], 0);
      }
      for (final line in lines[CostLineKind.labor]!) {
        expect(line['duration'], 0);
      }
      for (final line in lines[CostLineKind.driversSupervisors]!) {
        expect(line['duration'], 0);
      }
      for (final line in lines[CostLineKind.otherExpense]!) {
        expect(line['quantity'], 0);
      }
    });

    test('الأسعار مكتوبة في أسطر البذور', () {
      final material = UnitAnalysisSeed.lines[CostLineKind.rawMaterial]!
          .firstWhere((line) => line['materialName'] == 'أسمنت');
      expect(material['unitPrice'], 4000);

      final nonRaw = UnitAnalysisSeed.lines[CostLineKind.nonRawMaterial]!
          .firstWhere((line) => line['materialName'] == 'ديزل');
      expect(nonRaw['unitPrice'], 475);

      final labor = UnitAnalysisSeed.lines[CostLineKind.labor]!
          .firstWhere((line) => line['job'] == 'عمال');
      expect(labor['wage'], 8500);
    });

    test('بيانات الحفظ تحمل الأسطر والمجاميع الصفرية', () {
      final data = UnitAnalysisSeed.saveData(contractQuantity: 10);

      final planned =
          CostLines.fromData(data, contractQuantity: 10, unit: 'م3');

      expect(planned.lineCount, unitAnalysisRowCount);

      final rawSchema = CostLineSchema.of(CostLineKind.rawMaterial);
      expect(
        data.containsKey(rawSchema.linesFieldFor(actual: true)),
        isTrue,
      );
      final actualLines =
          CostLines.fromData(data, actual: true, contractQuantity: 10);
      expect(actualLines.lineCount, unitAnalysisRowCount);
      expect(
        CostLineKind.values.fold<double>(
          0,
          (sum, kind) => sum + actualLines.totalOf(kind),
        ),
        0,
      );
      expect(
        CostLineKind.values.fold<double>(
          0,
          (sum, kind) => sum + planned.totalOf(kind),
        ),
        0,
      );
      expect(planned[CostLineKind.rawMaterial].first['unitPrice'], isPositive);
    });

    test('إعادة الاستيراد لا تُكرر أسطر البذور', () {
      final planned = CostLines(UnitAnalysisSeed.lines);
      final schema = CostLineSchema.of(CostLineKind.rawMaterial);
      final before = planned[CostLineKind.rawMaterial].length;

      for (final line in planned[CostLineKind.rawMaterial]) {
        final label = CostLineSchema.text(line, schema.titleKey);
        expect(
          unitAnalysisRawMaterials.any(
            (row) => CostPrices.matches(label, row.name),
          ),
          isTrue,
        );
      }

      expect(planned[CostLineKind.rawMaterial].length, before);
      expect(
        UnitAnalysisSeed.lines[CostLineKind.rawMaterial]!.length,
        before,
      );
    });
  });
}
