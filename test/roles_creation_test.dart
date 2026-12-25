import 'package:flutter_test/flutter_test.dart';

import 'package:azal/core/constants/roles.dart';

// ============================================================
// قاعدة إنشاء الحسابات: «كل إدارة تنشئ مستخدميها»
// المشرف الرئيسي ينشئ رؤساء الإدارات الثلاثة فقط، وكل
// رئيس إدارة ينشئ كل من في إدارته، وبقية الأدوار لا تنشئ.
// ============================================================

void main() {
  group('من ينشئ مَن', () {
    test('المشرف الرئيسي ينشئ مشرف المحافظة فقط', () {
      // بعد إضافة طبقة «مشرف المحافظة» صار المشرف الرئيسي ينشئ
      // مشرف محافظة واحدًا لكل محافظة، وهو من ينشئ رؤساء الإدارات.
      expect(
        AppRoles.creatableBy(AppRoles.generalManager),
        <String>[AppRoles.governorateManager],
      );
      // الدور القديم admin = المشرف الرئيسي.
      expect(
        AppRoles.creatableBy(AppRoles.admin),
        AppRoles.creatableBy(AppRoles.generalManager),
      );
    });

    test('مدير إدارة المشاريع ينشئ كل إدارته', () {
      expect(
        AppRoles.creatableBy(AppRoles.projectsDeptManager),
        <String>[
          AppRoles.qualityCostManager,
          AppRoles.sectorOfficer,
          AppRoles.projectSupervisor,
        ],
      );
    });

    test('مدير إدارة الحركة ينشئ كل إدارته', () {
      expect(
        AppRoles.creatableBy(AppRoles.movementDeptManager),
        <String>[
          AppRoles.fuelManager,
          AppRoles.movementMonitor,
          AppRoles.workshopManager,
        ],
      );
    });

    test('المدير المالي ينشئ المحاسب والمشتريات المركزية والمخازن والحسابات والمراجعة', () {
      expect(
        AppRoles.creatableBy(AppRoles.financialManager),
        <String>[
          AppRoles.projectAccountant,
          AppRoles.centralPurchasing,
          AppRoles.warehouses,
          AppRoles.accountsAudit,
        ],
      );

      // المحاسب والأقسام المالية الفرعية تتبع المدير المالي مباشرة.
      expect(
        AppRoles.parentOf(AppRoles.projectAccountant),
        AppRoles.financialManager,
      );
      expect(
        AppRoles.parentOf(AppRoles.centralPurchasing),
        AppRoles.financialManager,
      );
      expect(
        AppRoles.parentOf(AppRoles.warehouses),
        AppRoles.financialManager,
      );
      expect(
        AppRoles.parentOf(AppRoles.accountsAudit),
        AppRoles.financialManager,
      );

      // «إدارة الحسابات» دور قديم صار مكافئًا للمحاسب.
      expect(
        AppRoles.normalize(AppRoles.accountsManager),
        AppRoles.projectAccountant,
      );
    });

    test('تسمية مدير التكلفة والإنتاج', () {
      expect(AppRoles.label(AppRoles.qualityCostManager), 'مدير التكلفة والإنتاج');
    });

    test('اسم حساب المشتروات', () {
      expect(AppRoles.label(AppRoles.centralPurchasing), 'المشتروات');
    });

    test('بقية الأدوار لا تنشئ حسابات إطلاقًا', () {
      for (final String role in <String>[
        AppRoles.qualityCostManager,
        AppRoles.projectSupervisor,
        AppRoles.fuelManager,
        AppRoles.movementMonitor,
        AppRoles.workshopManager,
        AppRoles.accountsManager,
        AppRoles.projectAccountant,
        AppRoles.centralPurchasing,
        AppRoles.warehouses,
        AppRoles.accountsAudit,
        AppRoles.user,
        '',
      ]) {
        expect(
          AppRoles.creatableBy(role),
          isEmpty,
          reason: 'الدور $role يجب ألا ينشئ أحدًا',
        );
      }
    });

    test('رؤساء الإدارات هم أبناء مشرف المحافظة المباشرون', () {
      expect(AppRoles.isDepartmentHead(AppRoles.projectsDeptManager), isTrue);
      expect(AppRoles.isDepartmentHead(AppRoles.movementDeptManager), isTrue);
      expect(AppRoles.isDepartmentHead(AppRoles.financialManager), isTrue);

      expect(AppRoles.isDepartmentHead(AppRoles.generalManager), isFalse);
      expect(AppRoles.isDepartmentHead(AppRoles.qualityCostManager), isFalse);
      expect(AppRoles.isDepartmentHead(AppRoles.fuelManager), isFalse);

      // مشرف المحافظة ينشئ رؤساء الإدارات الثلاثة، وكلهم تحته مباشرة.
      for (final String head in AppRoles.creatableBy(
        AppRoles.governorateManager,
      )) {
        expect(AppRoles.parentOf(head), AppRoles.governorateManager);
        expect(AppRoles.isDepartmentHead(head), isTrue);
      }
    });

    test('كل دور (عدا المشرف والرؤساء) له رئيس إدارة واحد ينشئه', () {
      final Map<String, List<String>> creators = <String, List<String>>{};
      for (final String head in <String>[
        AppRoles.generalManager,
        AppRoles.governorateManager,
        AppRoles.projectsDeptManager,
        AppRoles.sectorOfficer,
        AppRoles.movementDeptManager,
        AppRoles.financialManager,
      ]) {
        for (final String created in AppRoles.creatableBy(head)) {
          creators.putIfAbsent(created, () => <String>[]).add(head);
        }
      }

      // كل دور في الهيكل (عدا المشرف الرئيسي) ينشئه مديره المباشر.
      // استثناء مقصود: مشرف المشروع ينشئه ضابط القطاع (مديره المباشر)
      // وكذلك مدير إدارة المشاريع من صفحة إدارة المستخدمين.
      for (final String role in AppRoles.all) {
        if (role == AppRoles.generalManager) continue;
        expect(
          creators[role] ?? const <String>[],
          contains(AppRoles.parentOf(role)),
          reason: 'الدور $role يجب أن ينشئه مديره المباشر ${AppRoles.parentOf(role)}',
        );
        if (role != AppRoles.projectSupervisor) {
          expect(
            creators[role]?.length,
            1,
            reason: 'الدور $role يجب أن ينشئه واحد فقط: ${creators[role]}',
          );
        }
      }
    });
  });

  // ============================================================
  // ربط الأدوار بالمشاريع
  // ============================================================

  group('ربط المحاسب بالمشروع', () {
    test('المحاسب مربوط بمشروع واحد', () {
      expect(AppRoles.bindsSingleProject(AppRoles.projectAccountant), isTrue);
      expect(AppRoles.bindsMultipleProjects(AppRoles.projectAccountant), isFalse);

      // الحساب القديم «محاسب» يُعامَل محاسبًا بعد التطبيع.
      expect(AppRoles.bindsSingleProject(AppRoles.accountant), isTrue);
      expect(AppRoles.bindsSingleProject(AppRoles.accountsManager), isTrue);
    });

    test('المحاسب يحتاج ربطًا صريحًا بمشروع داخل محافظته', () {
      expect(
        AppRoles.requiresProjectBinding(AppRoles.projectAccountant),
        isTrue,
      );
      expect(
        AppRoles.requiresProjectBinding(AppRoles.projectSupervisor),
        isTrue,
      );
    });

    test('بقية الأدوار غير الميدانية لا تُربط بمشروع', () {
      for (final String role in <String>[
        AppRoles.generalManager,
        AppRoles.projectsDeptManager,
        AppRoles.financialManager,
        AppRoles.qualityCostManager,
        AppRoles.fuelManager,
        AppRoles.workshopManager,
      ]) {
        expect(
          AppRoles.bindsSingleProject(role),
          isFalse,
          reason: 'الدور $role يجب ألا يُربط بمشروع واحد',
        );
      }
    });
  });

  // ============================================================
  // التعرف على حساب مشرف البند/المشروع
  // ============================================================
  // صفحات إنشاء الحسابات تكتب الدور بصيغ مختلفة:
  // project_supervisor (الهيكل الجديد) أو supervisor/driver (قديمة).
  // كلها يجب أن تُعامل كحساب مشرف ميداني واحد.

  group('isFieldSupervisor', () {
    test('يقبل دور مشرف المشروع الجديد والقديم والسائق القديم', () {
      expect(AppRoles.isFieldSupervisor(AppRoles.projectSupervisor), isTrue);
      expect(AppRoles.isFieldSupervisor(AppRoles.supervisor), isTrue);
      expect(AppRoles.isFieldSupervisor(AppRoles.driver), isTrue);
      // احتمال وجود مسافات أو حروف كبيرة في البيانات القديمة.
      expect(AppRoles.isFieldSupervisor(' Project_Supervisor '), isTrue);
    });

    test('حسابات مهندس المشروع القديمة تعمل كمشرف مشروع', () {
      // أُلغي منصب مهندس المشروع؛ مفاتيحه القديمة تُطبَّع إلى المشرف.
      expect(AppRoles.normalize('project_engineer'), AppRoles.projectSupervisor);
      expect(AppRoles.normalize(AppRoles.projectManager), AppRoles.projectSupervisor);
      expect(AppRoles.normalize(AppRoles.engineer), AppRoles.projectSupervisor);
      expect(AppRoles.isFieldSupervisor('project_engineer'), isTrue);
      expect(AppRoles.label('project_engineer'), 'مشرف المشروع');
    });

    test('يرفض بقية الأدوار', () {
      expect(AppRoles.isFieldSupervisor(AppRoles.qualityCostManager), isFalse);
      expect(AppRoles.isFieldSupervisor(AppRoles.admin), isFalse);
      expect(AppRoles.isFieldSupervisor(''), isFalse);
      expect(AppRoles.isFieldSupervisor(null), isFalse);
    });
  });
}
