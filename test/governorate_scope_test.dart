import 'package:flutter_test/flutter_test.dart';

import 'package:azal/core/constants/roles.dart';
import 'package:azal/core/services/governorate_scope.dart';
import 'package:azal/core/services/project_access.dart';

// ============================================================
// هيكل المحافظات: الأدوار والنطاق
// ============================================================

void main() {
  group('GovernorateNames — مصدر الأسعار القديمة', () {
    test('يتعرف على صنعاء مع بادئة محافظة ومسافات', () {
      expect(GovernorateNames.isSanaa('صنعاء'), isTrue);
      expect(GovernorateNames.isSanaa('محافظة صنعاء'), isTrue);
      expect(GovernorateNames.isSanaa(' محافظة   صنعاء '), isTrue);
    });

    test('لا يخلط أمانة العاصمة بصنعاء', () {
      expect(GovernorateNames.isSanaa('أمانة العاصمة'), isFalse);
    });
  });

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

    test('المحاسب لا يدخل دون إسناد مشروع صريح', () {
      expect(AppRoles.requiresProjectBinding(AppRoles.projectAccountant), isTrue);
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

  group('GovernorateScope.fromUserData — إعادة استخدام ملف المستخدم', () {
    test('يبني النطاق المحدد من البيانات المقروءة', () {
      final scope = GovernorateScope.fromUserData(<String, dynamic>{
        'role': AppRoles.governorateManager,
        'governorateId': 'sanaa',
        'governorateName': 'صنعاء',
      });

      expect(scope.isResolved, isTrue);
      expect(scope.isValid, isTrue);
      expect(scope.governorateId, 'sanaa');
      expect(scope.governorateName, 'صنعاء');
    });

    test('يرفض غياب بيانات المستخدم بأمان', () {
      final scope = GovernorateScope.fromUserData(null);

      expect(scope.isResolved, isFalse);
      expect(scope.isValid, isFalse);
      expect(scope.canSeeAll, isFalse);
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

    test('نطاق المحافظة بلا معرّف غير صالح ولا يتحول إلى نطاق عام', () {
      const scope = GovernorateScope(
        role: AppRoles.governorateManager,
        governorateId: '',
        governorateName: '',
      );

      expect(scope.isValid, isFalse);
      expect(scope.includes(<String, dynamic>{'governorateId': 'sanaa'}), isFalse);
      expect(scope.filter(<Map<String, dynamic>>[
        <String, dynamic>{'governorateId': 'sanaa'},
      ], (row) => row), isEmpty);
    });

    test('النطاق غير المحسوم يمنع العرض بدل منح كل المحافظات', () {
      expect(GovernorateScope.unresolved.isResolved, isFalse);
      expect(GovernorateScope.unresolved.isValid, isFalse);
      expect(GovernorateScope.unresolved.includes(const <String, dynamic>{}), isFalse);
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

    test('مشرف المشروع تحت ضابط القطاع', () {
      expect(
        AppRoles.parentOf(AppRoles.projectSupervisor),
        AppRoles.sectorOfficer,
      );
    });

    test('ضابط القطاع تحت مدير إدارة المشاريع', () {
      expect(
        AppRoles.parentOf(AppRoles.sectorOfficer),
        AppRoles.projectsDeptManager,
      );
    });
  });

  group('ProjectAccess — المحافظة ∩ الإسناد', () {
    test('النطاق المؤقت/المرفوض لا يسمح بقراءة أي مشروع', () {
      expect(ProjectAccess.pending.isLoading, isTrue);
      expect(ProjectAccess.pending.allows('p1'), isFalse);
      expect(ProjectAccess.denied.unrestricted, isFalse);
      expect(ProjectAccess.denied.allows('p1'), isFalse);
    });

    test('الحساب المقيّد يرى المشروع المسند داخل المحافظة فقط', () {
      const access = ProjectAccess(
        scope: GovernorateScope(
          role: AppRoles.projectSupervisor,
          governorateId: 'sanaa',
          governorateName: 'صنعاء',
        ),
        projectIds: <String>{'p-sanaa-1'},
        isRestricted: true,
        assignmentRestricted: true,
      );

      expect(access.allows('p-sanaa-1'), isTrue);
      expect(access.allows('p-sanaa-2'), isFalse);
      expect(access.allows('p-aden-1'), isFalse);
      expect(access.allows(null), isFalse);
    });

    test('الإسناد لا يتجاوز المحافظة حتى عند ورود مشروع مخالف', () {
      // قائمة projectIds المحسوبة هي تقاطع المحافظة والإسناد، لا الإسناد وحده.
      const access = ProjectAccess(
        scope: GovernorateScope(
          role: AppRoles.projectSupervisor,
          governorateId: 'sanaa',
          governorateName: 'صنعاء',
        ),
        projectIds: <String>{'p-sanaa-1'},
        isRestricted: true,
        assignmentRestricted: true,
      );

      expect(access.allows('p-aden-1'), isFalse);
      expect(access.allowsRecord('', 'sanaa'), isFalse);
    });

    test('مدير المحافظة يرى سجلًا بلا مشروع إذا ورث governorateId فقط', () {
      const access = ProjectAccess(
        scope: GovernorateScope(
          role: AppRoles.financialManager,
          governorateId: 'sanaa',
          governorateName: 'صنعاء',
        ),
        projectIds: <String>{'p-sanaa-1'},
        isRestricted: true,
      );

      expect(access.allowsRecord('', 'sanaa'), isTrue);
      expect(access.allowsRecord('', 'aden'), isFalse);
      expect(access.allowsRecord('p-aden-1', 'sanaa'), isFalse);
      expect(access.allowsRecord('p-sanaa-1', 'aden'), isTrue);
    });

    test('النطاق العام محصور بالمشرف الرئيسي', () {
      expect(ProjectAccess.all.unrestricted, isTrue);
      expect(ProjectAccess.all.allows('any-project'), isTrue);
    });
  });
}
