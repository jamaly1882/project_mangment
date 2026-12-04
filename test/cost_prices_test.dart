import 'package:flutter_test/flutter_test.dart';

import 'package:azal/core/services/cost_prices.dart';
import 'package:azal/core/utils/cost_lines.dart';

// ============================================================
// أسعار التكاليف: تصنيف أسطر التحليل على الأقسام الستة وقراءة الجدول
// ============================================================

void main() {
  group('CostPrices.classify — توزيع بنود التحليل على الأقسام الستة', () {
    test('الوقود والمياه والمواد غير الأولية: بترول، ديزل، غاز، قاز، زيت، ماء', () {
      for (final label in const <String>[
        'بترول',
        'ديزل',
        'غاز',
        'قاز',
        'زيت',
        'ماء زجاجة',
        'ماء متر',
      ]) {
        expect(
          CostPrices.classify(label),
          CostLineKind.nonRawMaterial,
          reason: label,
        );
      }
    });

    test('السائقون والمشرفون يُصنَّفون في قسم سائقين ومشرفين', () {
      for (final label in const <String>[
        'سائق حفارة D155',
        'مشرف',
        'مساعد مشغل',
        'مساعد سائق',
      ]) {
        expect(
          CostPrices.classify(label),
          CostLineKind.driversSupervisors,
          reason: label,
        );
      }
    });

    test('المهنة الأخرى تُصنَّف عمالة', () {
      for (final label in const <String>[
        'غرابيل',
        'مفرزة',
        'عمال',
      ]) {
        expect(
          CostPrices.classify(label),
          CostLineKind.labor,
          reason: label,
        );
      }
    });

    test('المعدات تبقى في قسم المعدات', () {
      for (final label in const <String>[
        'حفارة D155',
        'قلاب 20 طن',
        'دكاكة ترابية',
        'بوكات',
        'كمبريش هواء',
        'دينا',
      ]) {
        expect(
          CostPrices.classify(label),
          CostLineKind.equipment,
          reason: label,
        );
      }
    });

    test('المواد الأولية تُصنَّف rawMaterial والمصاريف النثرية otherExpense', () {
      for (final label in const <String>[
        'أسمنت',
        'حجر جدران',
        'رصيف 25 سم',
        'حديد حماية',
      ]) {
        expect(
          CostPrices.classify(label),
          CostLineKind.rawMaterial,
          reason: label,
        );
      }

      for (final label in const <String>[
        'أجرة قلعقة',
        'خطة إستنكية',
      ]) {
        expect(
          CostPrices.classify(label),
          CostLineKind.otherExpense,
          reason: label,
        );
      }
    });
  });

  group('CostPrices.parseTable — التوزيع بموضع العمود', () {
    test('تصنيف عمود المهنة وعمود المعدة وعمود غير الأولية', () {
      final entries = CostPrices.parseTable(
        'مشرف | 12,000 | دكاكة صغيرة | 2,360 | ماء زجاجة | 15,000',
      );

      expect(
        entries.map((e) => e.kind).toList(),
        <CostLineKind>[
          CostLineKind.driversSupervisors,
          CostLineKind.equipment,
          CostLineKind.nonRawMaterial,
        ],
      );
    });

    test('الوقود داخل عمود المحروقات يُصنَّف nonRawMaterial', () {
      final entries = CostPrices.parseTable(
        'عمال | 8,500 | فيكسس | 2,310 | غاز | 325',
      );

      expect(entries[0].kind, CostLineKind.labor);
      expect(entries[1].kind, CostLineKind.equipment);
      expect(entries[2].kind, CostLineKind.nonRawMaterial);
      expect(entries[2].label, 'غاز');
      expect(entries[2].price, 325);
    });

    test('isFuel يميز الوقود عن بقية المواد', () {
      for (final fuel in const <String>[
        'ديزل',
        'بترول',
        'غاز',
        'قاز',
        'زيت',
      ]) {
        expect(CostPrices.isFuel(fuel), isTrue, reason: fuel);
      }

      for (final material in const <String>[
        'ماء زجاجة',
        'حجر جدران',
        'رصيف 25 سم',
        'حديد حماية',
      ]) {
        expect(CostPrices.isFuel(material), isFalse, reason: material);
      }
    });
  });

  group('CostPrices.parsePrice — أرقام الجدول', () {
    test('يقبل الفواصل والأرقام العربية', () {
      expect(CostPrices.parsePrice('11,500'), 11500);
      expect(CostPrices.parsePrice('٤٧٥'), 475);
      expect(CostPrices.parsePrice('420,000'), 420000);
    });

    test('يرفض خلايا الخطأ والنصوص', () {
      expect(CostPrices.parsePrice('#REF!'), isNull);
      expect(CostPrices.parsePrice('البريموث'), isNull);
      expect(CostPrices.parsePrice(''), isNull);
    });
  });

  group('CostPrices.applyPriceToLine — استبدال السعر', () {
    test('السعر الجديد يحل محل القديم وتُعاد التكلفة', () {
      final schema = CostLineSchema.of(CostLineKind.rawMaterial);
      final line = <String, dynamic>{
        'materialName': 'أسمنت',
        'unit': 'طن',
        'unitPrice': 100.0,
        'quantity': 10.0,
      };

      expect(schema.costOf(line), 1000);

      final changed = CostPrices.applyPriceToLine(schema, line, 200);

      expect(changed, isTrue);
      expect(CostPrices.priceOf(CostLineKind.rawMaterial, line), 200);
      expect(schema.costOf(line), 2000);
    });
  });

  group('CostPrices.newLine — أسطر مستوردة بلا كميات', () {
    test('السطر المستورد بسعر بلا كميات لا يفشل التدقيق لكل الأقسام الستة', () {
      for (final kind in CostLineKind.values) {
        final entry = PriceEntry(label: 'بند', kind: kind, price: 100);
        final line = CostPrices.newLine(kind, entry);
        final schema = CostLineSchema.of(kind);

        expect(schema.validateLine(line, 0), isEmpty, reason: kind.name);
        expect(schema.costOf(line), 0, reason: kind.name);
        expect(CostPrices.priceOf(kind, line), 100, reason: kind.name);
      }
    });
  });
}
