import 'package:flutter_test/flutter_test.dart';

import 'package:azal/core/constants/roles.dart';
import 'package:azal/core/services/governorate_scope.dart';
import 'package:azal/core/services/project_access.dart';
import 'package:azal/core/services/sector_scope.dart';

// ============================================================
// القطاعات وضابط القطاع
// ============================================================
// ضابط القطاع دور تابع لمدير إدارة المشاريع، يُحدَّد له قطاع واحد
// من جدول القطاعات، فلا يرى إلا مشاريع ذلك القطاع، وينشئ مشرف
// المشروع داخل قطاعه.
// ============================================================

void main() {
  group('دور ضابط القطاع في الهيكل', () {
    test('المفتاح والتسمية والمدير المباشر', () {
      expect(AppRoles.sectorOfficer, 'sector_officer');
      expect(AppRoles.label(AppRoles.sectorOfficer), 'ضابط القطاع');
      expect(
        AppRoles.parentOf(AppRoles.sectorOfficer),
        AppRoles.projectsDeptManager,
      );
    });

    test('مدير إدارة المشاريع ينشئ ضابط القطاع', () {
      expect(
        AppRoles.creatableBy(AppRoles.projectsDeptManager),
        contains(AppRoles.sectorOfficer),
      );
    });

    test('ضابط القطاع ينشئ مشرف المشروع فقط', () {
      expect(
        AppRoles.creatableBy(AppRoles.sectorOfficer),
        <String>[AppRoles.projectSupervisor],
      );
      expect(
        AppRoles.parentOf(AppRoles.projectSupervisor),
        AppRoles.sectorOfficer,
      );
    });

    test('ضابط القطاع مقيَّد بمحافظة وبقطاع صريح', () {
      expect(AppRoles.isGovernorateScoped(AppRoles.sectorOfficer), isTrue);
      expect(AppRoles.bindsSector(AppRoles.sectorOfficer), isTrue);
      expect(AppRoles.requiresSectorBinding(AppRoles.sectorOfficer), isTrue);
      // لا يُربط بمشروع واحد ولا بقائمة مشاريع: قطاعه يحدد مشاريعه.
      expect(AppRoles.bindsSingleProject(AppRoles.sectorOfficer), isFalse);
      expect(AppRoles.bindsMultipleProjects(AppRoles.sectorOfficer), isFalse);
      expect(AppRoles.requiresProjectBinding(AppRoles.sectorOfficer), isFalse);
    });

    test('بقية الأدوار لا تُربط بقطاع', () {
      for (final String role in <String>[
        AppRoles.generalManager,
        AppRoles.governorateManager,
        AppRoles.projectsDeptManager,
        AppRoles.qualityCostManager,
        AppRoles.projectSupervisor,
        'project_engineer',
        AppRoles.projectAccountant,
        AppRoles.financialManager,
      ]) {
        expect(AppRoles.bindsSector(role), isFalse, reason: role);
        expect(AppRoles.sectorOf(role, <String, dynamic>{'sectorId': 's1'}), '');
      }
    });

    test('قطاع المستخدم يُقرأ من وثيقته لضابط القطاع فقط', () {
      const Map<String, dynamic> data = <String, dynamic>{
        'role': AppRoles.sectorOfficer,
        'governorateId': 'sanaa',
        'sectorId': 'sec-1',
        'sectorName': 'قطاع طريق إب',
      };

      expect(AppRoles.sectorOf(AppRoles.sectorOfficer, data), 'sec-1');
      expect(
        AppRoles.sectorNameOf(AppRoles.sectorOfficer, data),
        'قطاع طريق إب',
      );
      // نفس الحقل على دور آخر لا يمنح نطاقًا.
      expect(AppRoles.sectorOf(AppRoles.qualityCostManager, data), '');
    });
  });

  group('GovernorateScope — نطاق القطاع', () {
    test('يقرأ sectorId وsectorName من وثيقة المستخدم', () {
      final GovernorateScope scope = GovernorateScope.fromUserData(
        <String, dynamic>{
          'role': AppRoles.sectorOfficer,
          'governorateId': 'sanaa',
          'governorateName': 'صنعاء',
          'sectorId': 'sec-1',
          'sectorName': 'قطاع طريق إب',
          'districtName': 'بني حشيش',
        },
      );

      expect(scope.isSectorScoped, isTrue);
      expect(scope.isSectorOfficer, isTrue);
      expect(scope.sectorId, 'sec-1');
      expect(scope.sectorLabel, 'قطاع طريق إب');
      expect(scope.districtName, 'بني حشيش');
      expect(scope.isValid, isTrue);
    });

    test('ضابط القطاع بلا قطاع = نطاق غير صالح (رفض آمن)', () {
      final GovernorateScope scope = GovernorateScope.fromUserData(
        <String, dynamic>{
          'role': AppRoles.sectorOfficer,
          'governorateId': 'sanaa',
          'governorateName': 'صنعاء',
        },
      );

      expect(scope.isResolved, isTrue);
      expect(scope.isSectorScoped, isFalse);
      expect(scope.isValid, isFalse);
    });

    test('بقية الأدوار لا تتأثر بحقل sectorId', () {
      final GovernorateScope scope = GovernorateScope.fromUserData(
        <String, dynamic>{
          'role': AppRoles.qualityCostManager,
          'governorateId': 'sanaa',
          'sectorId': 'sec-1',
        },
      );

      expect(scope.isSectorScoped, isFalse);
      expect(scope.isValid, isTrue);
    });
  });

  group('SectorFields — حقول القطاع على المستخدم', () {
    test('تُكتب عند وجود قطاع فقط', () {
      final Map<String, dynamic> fields = SectorFields.of(
        sectorId: ' sec-1 ',
        sectorName: ' قطاع طريق إب ',
        districtId: 'd1',
        districtName: 'بني حشيش',
      );

      expect(fields['sectorId'], 'sec-1');
      expect(fields['sectorName'], 'قطاع طريق إب');
      expect(fields['districtId'], 'd1');
      expect(fields['districtName'], 'بني حشيش');

      expect(
        SectorFields.of(sectorId: '', sectorName: 'أي اسم'),
        isEmpty,
      );
    });
  });

  group('ProjectSectors — قراءة المشروع', () {
    test('المشروع يتبع القطاع بمعرّفه', () {
      final Map<String, dynamic> project = <String, dynamic>{
        'name': 'طريق إب',
        'sectorId': 'sec-1',
        'sectorName': 'قطاع طريق إب',
      };

      expect(ProjectSectors.projectInSector(project, 'sec-1'), isTrue);
      expect(ProjectSectors.projectInSector(project, 'sec-2'), isFalse);
      expect(ProjectSectors.projectInSector(project, ''), isFalse);
      expect(ProjectSectors.projectInSector(null, 'sec-1'), isFalse);
      expect(ProjectSectors.nameOfProject(project), 'قطاع طريق إب');
    });

    test('اسم عرض القطاع من الكود والاسم', () {
      const ProjectSector sector = ProjectSector(
        id: 'sec-1',
        name: 'قطاع طريق إب',
        code: 'SEC-01',
        governorateId: 'sanaa',
        governorateName: 'صنعاء',
        districtId: 'd1',
        districtName: 'بني حشيش',
        active: true,
        officerName: 'م/ أحمد',
      );

      expect(sector.displayName, 'SEC-01 — قطاع طريق إب');
      expect(sector.fullLabel, 'SEC-01 — قطاع طريق إب (بني حشيش)');
    });
  });

  group('ProjectAccess — نطاق القطاع', () {
    test('الحساب المقيَّد بقطاع يرى مشاريع قطاعه المسموحة فقط', () {
      const ProjectAccess access = ProjectAccess(
        scope: GovernorateScope(
          role: AppRoles.sectorOfficer,
          governorateId: 'sanaa',
          governorateName: 'صنعاء',
          sectorId: 'sec-1',
          sectorName: 'قطاع طريق إب',
        ),
        projectIds: <String>{'p1'},
        isRestricted: true,
        sectorRestricted: true,
      );

      expect(access.allows('p1'), isTrue);
      expect(access.allows('p2'), isFalse);
      expect(
        access.allowsProjectData('p1', <String, dynamic>{
          'governorateId': 'sanaa',
          'sectorId': 'sec-1',
        }),
        isTrue,
      );
      // مشروع في المحافظة نفسها لكن قطاع آخر: مرفوض.
      expect(
        access.allowsProjectData('p2', <String, dynamic>{
          'governorateId': 'sanaa',
          'sectorId': 'sec-2',
        }),
        isFalse,
      );
      // مشروع بلا قطاع: مرفوض.
      expect(
        access.allowsProjectData('p3', <String, dynamic>{
          'governorateId': 'sanaa',
        }),
        isFalse,
      );
    });

    test('لا يسمح بمشروع صريح من محافظة أخرى ويقبل القطاع القديم بلا محافظة', () {
      const ProjectAccess access = ProjectAccess(
        scope: GovernorateScope(
          role: AppRoles.sectorOfficer,
          governorateId: 'sanaa',
          governorateName: 'صنعاء',
          sectorId: 'sec-1',
          sectorName: 'قطاع طريق إب',
        ),
        projectIds: <String>{'legacy', 'other-governorate'},
        isRestricted: true,
        sectorRestricted: true,
      );

      expect(
        access.allowsProjectData('legacy', <String, dynamic>{
          'sectorId': 'sec-1',
        }),
        isTrue,
      );
      expect(
        access.allowsProjectData('other-governorate', <String, dynamic>{
          'governorateId': 'aden',
          'sectorId': 'sec-1',
        }),
        isFalse,
      );
    });

    test('النطاق غير المقيَّد بقطاع لا يفرض شرط القطاع', () {
      const ProjectAccess access = ProjectAccess(
        scope: GovernorateScope(
          role: AppRoles.projectsDeptManager,
          governorateId: 'sanaa',
          governorateName: 'صنعاء',
        ),
        projectIds: <String>{'p1'},
        isRestricted: true,
      );

      expect(
        access.allowsProjectData('p1', <String, dynamic>{
          'governorateId': 'sanaa',
          'sectorId': 'sec-2',
        }),
        isTrue,
      );
    });
  });
}
