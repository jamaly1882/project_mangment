import 'package:flutter_test/flutter_test.dart';

import 'package:azal/core/services/price_update_info.dart';

// ============================================================
// حالة أسعار التكاليف (تحديث مدير التكلفة والإنتاج)
// ============================================================
//
// كل حفظ للأسعار يختم البند بـ priceUpdatedAt؛ وهذه الحالة تظهر في
// صفحة المشرف والتقرير اليومي ليعرف أن تكلفته مبنية على الأسعار
// المعتمدة، ومتى حُدِّثت آخر مرة.

DateTime fixedDate({int day = 7, int month = 12, int year = 2026}) =>
    DateTime(year, month, day);

void main() {
  group('حالة تحديث الأسعار', () {
    test('وثيقة بلا حقول أسعار: لا يوجد تحديث', () {
      final info = PriceUpdateInfo.fromData(<String, dynamic>{
        'name': 'أعمال الحفر',
      });

      expect(info.hasUpdate, isFalse);
      expect(info.label, 'أسعار التكاليف لم تُعتمد بعد');
      expect(info.tableNote, contains('لم يُسجَّل تحديث'));
    });

    test('يقرأ تاريخ التحديث وعدد الأسعار المتغيرة', () {
      final info = PriceUpdateInfo.fromData(<String, dynamic>{
        'priceUpdatedBy': 'manager-1',
        'priceUpdatedAt': fixedDate(),
        'priceUpdatedCount': 7,
        'priceUpdatedItemName': 'أعمال الحفر',
      });

      expect(info.hasUpdate, isTrue);
      expect(info.updatedBy, 'manager-1');
      expect(info.changedCount, 7);
      expect(info.label, contains('07/12/2026'));
      expect(info.label, contains('7 سعرًا'));
      expect(info.tableNote, contains('للقراءة فقط'));
    });

    test('يقبل التواريخ النصية كما يقبل DateTime', () {
      final info = PriceUpdateInfo.fromData(<String, dynamic>{
        'priceUpdatedAt': '2026-12-07T10:00:00.000',
      });

      expect(info.hasUpdate, isTrue);
      expect(info.changedCount, 0);
      expect(info.label, contains('07/12/2026'));
    });

    test('isNewerThan يقارن التحديث بتاريخ محفوظ سابق', () {
      final info = PriceUpdateInfo.fromData(<String, dynamic>{
        'priceUpdatedAt': fixedDate(),
      });

      expect(info.isNewerThan(fixedDate(day: 1)), isTrue);
      expect(info.isNewerThan(fixedDate(day: 9)), isFalse);
      expect(
        const PriceUpdateInfo().isNewerThan(fixedDate(day: 1)),
        isFalse,
      );
    });
  });

  group('ملخص أسعار المشروع', () {
    test('يجمع البنود ذات الأسعار وآخر تحديث', () {
      final recent = DateTime.now().subtract(const Duration(days: 2));
      final older = DateTime.now().subtract(const Duration(days: 9));

      final summary = PriceUpdateSummary.fromItems(<Map<String, dynamic>>[
        <String, dynamic>{
          'rawMaterialsCost': 5000.0,
          'priceUpdatedAt': older,
          'priceUpdatedCount': 2,
        },
        <String, dynamic>{
          'rawMaterialsCost': 3000.0,
          'priceUpdatedAt': recent,
          'priceUpdatedCount': 3,
        },
        <String, dynamic>{'name': 'بند بلا أسعار'},
      ]);

      expect(summary.itemsCount, 3);
      expect(summary.itemsWithPrices, 2);
      expect(summary.changedLines, 5);
      expect(summary.lastUpdatedAt, recent);
      expect(summary.isFresh, isTrue);
      expect(summary.staleItems, 0);
      expect(summary.itemsLabel, '2 بند بأسعار معتمدة من 3');
    });

    test('بند بأسعار قديمة يُحتسب في حاجة إلى تحديث', () {
      final empty = PriceUpdateSummary.fromItems(
        const <Map<String, dynamic>>[],
      );

      expect(empty.itemsCount, 0);
      expect(empty.lastUpdatedAt, isNull);
      expect(empty.isFresh, isFalse);

      final summary = PriceUpdateSummary.fromItems(<Map<String, dynamic>>[
        <String, dynamic>{
          'rawMaterialsCost': 5000.0,
          'priceUpdatedAt':
              DateTime.now().subtract(const Duration(days: 90)),
        },
      ]);

      expect(summary.staleItems, 1);
      expect(summary.isFresh, isFalse);
    });

    test('يعتبر الأسعار القديمة بلا تاريخ في حاجة إلى مراجعة', () {
      final summary = PriceUpdateSummary.fromItems(<Map<String, dynamic>>[
        <String, dynamic>{'rawMaterialsCost': 5000.0},
      ]);

      expect(summary.itemsWithPrices, 1);
      expect(summary.lastUpdatedAt, isNull);
      expect(summary.staleItems, 1);
      expect(summary.isFresh, isFalse);
    });
  });
}
