import 'package:flutter_test/flutter_test.dart';

import 'package:azal/core/constants/roles.dart';
import 'package:azal/core/services/governorate_scope.dart';

// ============================================================
// هيكل المحافظات: الأدوار والنطاق
// ============================================================

void main() {
  group('AppRoles — مشرف المحافظة', () {
    test('الدور معرّف وتسميته عربية', () {
      expect(AppRoles.governorateManager, 'governorate_manager');
      expect(
        AppRoles.label(AppRoles.governorateManager),
        'المشرف الرئيسي للمحافظة',
      );
    });

    test('مديره المباشر هو المشرف الرئيسي العام', () {
      expect(
        AppRoles.parentOf(AppRoles.governorateManager),
        AppRoles.generalManager,
      );
    });

    test('ينشئ مديري محافظته الثلاثة فقط', () {
      final creatable = AppRoles.creatableBy(AppRoles.governorateManager);

      expect(creatable, contains(AppRoles.projectsDeptManager));
      expect(creatable, contains(AppRoles.movementDeptManager));
      expect(creatable, contains(AppRoles.financialManager));
      expect(creatable.length, 3);
    });

    test('لا ينشئ مشرف محافظة آخر ولا مستخدمي الإدارات', () {
      final creatable = AppRoles.creatableBy(AppRoles.governorateManager);

      expect(creatable, isNot(contains(AppRoles.governorateManager)));
      expect(creatable, isNot(contains(AppRoles.projectSupervisor)));
      expect(creatable, isNot(contains(AppRoles.projectAccountant)));
    });

    test('مشرف المحافظة نفسه مقيَّد بمحافظة', () {
      expect(AppRoles.isGovernorateScoped(AppRoles.governorateManager), isTrue);
    });

    test('المشرف الرئيسي العام غير مقيَّد بمحافظة', () {
      expect(
        AppRoles.isGovernorateScoped(AppRoles.generalManager),
        isFalse,
      );
    });
  });

  group('AppRoles.governorateOf — المحافظة من وثيقة المستخدم', () {
    test('المشرف الرئيسي العام: بلا محافظة مهما كان الحقل', () {
      expect(
        AppRoles.governorateOf(AppRoles.generalManager, <String, dynamic>{
          'governorateId': 'g1',
        }),
        '',
      );
    });

    test('مشرف المحافظة: تُقرأ محافظته', () {
      expect(
        AppRoles.governorateOf(AppRoles.governorateManager, <String, dynamic>{
          'governorateId': 'sanaa',
        }),
        'sanaa',
      );
    });

    test('مدير إدارة مشاريع محافظة: محافظته تُقرأ', () {
      expect(
        AppRoles.governorateOf(AppRoles.projectsDeptManager, <String, dynamic>{
          'governorateId': 'aden',
        }),
        'aden',
      );
    });

    test('بلا حقل: نص فارغ ولا انهيار', () {
      expect(
        AppRoles.governorateOf(AppRoles.financialManager, <String, dynamic>{}),
        '',
      );
      expect(AppRoles.governorateOf(AppRoles.financialManager, null), '');
    });
  });

  group('GovernorateScope — تقييد البيانات', () {
    test('غير مقيّد: يشمل كل العناصر', () {
      const scope = GovernorateScope.all;

      expect(scope.isScoped, isFalse);
      expect(scope.includes(<String, dynamic>{'governorateId': 'any'}), isTrue);
      expect(scope.includes(const <String, dynamic>{}), isTrue);
      expect(scope.label, 'كل المحافظات');
    });

    test('مقيّد: يشمل محافظته فقط', () {
      const scope = GovernorateScope(
        role: AppRoles.governorateManager,
        governorateId: 'sanaa',
        governorateName: 'صنعاء',
      );

      expect(scope.isScoped, isTrue);
      expect(scope.label, 'صنعاء');
      expect(scope.includes(<String, dynamic>{'governorateId': 'sanaa'}), isTrue);
      expect(scope.includes(<String, dynamic>{'governorateId': 'aden'}), isFalse);
      expect(scope.includes(const <String, dynamic>{}), isFalse);
      expect(scope.includes(null), isFalse);
    });

    test('الفلترة في الذاكرة تحفظ عناصر المحافظة وحدها', () {
      const scope = GovernorateScope(
        role: AppRoles.projectsDeptManager,
        governorateId: 'sanaa',
        governorateName: 'صنعاء',
      );

      final rows = <Map<String, dynamic>>[
        <String, dynamic>{'id': 1, 'governorateId': 'sanaa'},
        <String, dynamic>{'id': 2, 'governorateId': 'aden'},
        <String, dynamic>{'id': 3},
      ];

      final filtered = scope.filter(rows, (row) => row);

      expect(filtered.length, 1);
      expect(filtered.first['id'], 1);
    });

    test('غير المقيَّد يُعيد كل العناصر بلا فلترة', () {
      final rows = <Map<String, dynamic>>[
        <String, dynamic>{'id': 1},
        <String, dynamic>{'id': 2},
      ];

      expect(
        GovernorateScope.all.filter(rows, (row) => row).length,
        2,
      );
    });
  });

  group('GovernorateFields — حقول التسجيل على الحساب', () {
    test('مقيّد: تُكتب المحافظة', () {
      final fields = GovernorateFields.of(
        const GovernorateScope(
          role: AppRoles.governorateManager,
          governorateId: 'sanaa',
          governorateName: 'صنعاء',
        ),
      );

      expect(fields['governorateId'], 'sanaa');
      expect(fields['governorateName'], 'صنعاء');
    });

    test('غير مقيّد: لا تُكتب حقول', () {
      expect(GovernorateFields.of(GovernorateScope.all), isEmpty);
    });
  });

  group('شجرة الأدوار لم تتأثر', () {
    test('مدير التكلفة والإنتاج ما زال تحت مدير المشاريع', () {
      expect(
        AppRoles.parentOf(AppRoles.qualityCostManager),
        AppRoles.projectsDeptManager,
      );
    });

    test('مشرف المشروع تحت مدير التكلفة والإنتاج', () {
      expect(
        AppRoles.parentOf(AppRoles.projectSupervisor),
        AppRoles.qualityCostManager,
      );
    });
  });
}
