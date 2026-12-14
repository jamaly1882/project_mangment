import 'package:flutter/material.dart';

import '../../core/constants/roles.dart';
import '../../core/services/project_access.dart';
import '../accountant/accountant_page.dart' as accountant_page;
import '../accounting/accounting_service.dart' as accounting_service;
import '../accounting/governorate_financial_manager_page.dart'
    as governorate_financial_page;
import '../accounting/accounts_audit_page.dart' as accounts_audit_page;
import '../accounting/central_purchasing_page.dart' as central_purchasing_page;
import '../accounting/warehouses_page.dart' as warehouses_page;
import '../admin/admin_page.dart' as admin_page;
import '../admin/governorate_manager_page.dart' as governorate_manager_page;
import '../admin/projects_dept_dashboard_page.dart' as projects_dept_page;
import '../driver/driver_page.dart' as driver_page;
import '../engineer/engineer_page.dart' as engineer_page;
import '../movement/diesel_dashboard_page.dart' as diesel_page;
import '../movement/movement_dashboard_page.dart' as movement_page;
import '../movement/workshop_dashboard_page.dart' as workshop_page;
import '../project_manager/project_manager_dashboard_page.dart'
    as project_manager_page;
import '../quality/quality_cost_dashboard_page.dart' as quality_page;
import '../supervisor/supervisor_page.dart' as supervisor_page;

// ============================================================
// توجيه المستخدم بعد تسجيل الدخول حسب موقعه في الهيكل الإداري
// ============================================================
//
// يُستخدم من صفحة الدخول وصفحة البداية (Splash) حتى يبقى
// قرار «أي شاشة يفتحها هذا الدور» في مكان واحد.
// ============================================================

/// نتيجة التوجيه: إما شاشة تفتح، أو رسالة تمنع الدخول.
class RoleRoute {
  const RoleRoute.page(this.page) : error = null;

  const RoleRoute.error(this.error) : page = null;

  /// الشاشة التي تُفتح بعد تسجيل الدخول.
  final Widget? page;

  /// رسالة تمنع الدخول (مثل: الحساب غير مرتبط بمشروع).
  final String? error;

  bool get hasError => error != null;
}

/// يحدد الشاشة المناسبة للدور [role] استنادًا إلى بيانات
/// المستخدم [data]، ويعيد صفحة ذلك الدور بعد التحقق من نطاق الوصول.
Future<RoleRoute> resolveRoleRoute({
  required String role,
  required Map<String, dynamic> data,
}) async {
  final String raw = role.trim().toLowerCase();

  // الربط بالمشروع قد يكون قائمة `projectIds` أو حقلًا مفردًا
  // `projectId`، وبعض الحسابات القديمة تخزّن القائمة كنص واحد.
  // نوحّدها كلها في قائمة واحدة حتى لا يُرفض حساب سليم.
  final List<String> projectIds = _projectIdsFrom(data);

  final String projectId = projectIds.isNotEmpty
      ? projectIds.first
      : (data['projectId'] ?? '').toString().trim();

  switch (raw) {
    // ==========================================================
    // المشرف الرئيسي
    // ==========================================================

    case AppRoles.admin:
    case AppRoles.generalManager:
      return RoleRoute.page(admin_page.AdminPage());

    // ==========================================================
    // المشرف الرئيسي للمحافظة
    //
    // يفتح لوحة محافظته بأربع أيقونات: الإشكاليات وطلبات الاحتياج
    // والتقارير وشاشة المدراء الثلاثة. كل بياناته مقيَّدة بمحافظته.
    // ==========================================================

    case AppRoles.governorateManager:
      return RoleRoute.page(governorate_manager_page.GovernorateManagerPage());

    // ==========================================================
    // مدير إدارة المشاريع — لوحته: ينشئ المشروع ومهندسه وكل
    // مستخدمي إدارته، ويحدد البنود والمواد
    // ==========================================================

    case AppRoles.projectsDeptManager:
      return RoleRoute.page(projects_dept_page.ProjectsDeptDashboardPage());

    // ==========================================================
    // مهندس المشروع (= مدير المشروع)
    //
    // يحدده مدير إدارة المشاريع عند بناء المشروع،
    // ويرتبط بمشروع واحد.
    // ==========================================================

    case AppRoles.projectManager:
    case AppRoles.projectEngineer:
      final String effectiveProjectId = projectId.isNotEmpty
          ? projectId
          : (projectIds.isNotEmpty ? projectIds.first : '');

      if (effectiveProjectId.isEmpty) {
        return const RoleRoute.error(
          'مهندس المشروع غير مرتبط بأي مشروع',
        );
      }
      final ProjectAccess engineerAccess = await ProjectAccess.resolve(
        userProjectIds: projectIds,
        userData: data,
      );
      if (!engineerAccess.allows(effectiveProjectId)) {
        return const RoleRoute.error(
          'المشروع المحدد غير تابع لمحافظتك أو غير مسند إلى حسابك.',
        );
      }
      return RoleRoute.page(
        project_manager_page.ProjectManagerDashboardPage(
          projectId: effectiveProjectId,
        ),
      );

    // ==========================================================
    // مهندس البند (دور قديم)
    // ==========================================================

    case AppRoles.engineer:
      final ProjectAccess legacyEngineerAccess = await ProjectAccess.resolve(
        userProjectIds: projectIds,
        userData: data,
      );
      if (!legacyEngineerAccess.isResolved ||
          !legacyEngineerAccess.scope.isValid ||
          legacyEngineerAccess.projectIds.isEmpty) {
        return const RoleRoute.error(
          'حساب المهندس غير مرتبط بمشروع داخل محافظته.',
        );
      }
      return RoleRoute.page(
        engineer_page.EngineerPage(access: legacyEngineerAccess),
      );

    // ==========================================================
    // مشرف المشروع — ميداني
    // ==========================================================

    case AppRoles.supervisor:
    case AppRoles.projectSupervisor:
      final ProjectAccess supervisorAccess = await ProjectAccess.resolve(
        userProjectIds: projectIds,
        userData: data,
      );
      if (!supervisorAccess.isResolved ||
          !supervisorAccess.scope.isValid ||
          supervisorAccess.projectIds.isEmpty) {
        return const RoleRoute.error(
          'مشرف المشروع غير مربوط بمشروع داخل محافظته. اربط الحساب أولًا.',
        );
      }
      return RoleRoute.page(
        supervisor_page.SupervisorPage(
          projectIds: supervisorAccess.projectIds.toList(growable: false),
        ),
      );

    // ==========================================================
    // السائق (دور قديم)
    // ==========================================================

    case AppRoles.driver:
      final ProjectAccess driverAccess = await ProjectAccess.resolve(
        userProjectIds: projectIds,
        userData: data,
      );
      if (!driverAccess.isResolved ||
          !driverAccess.scope.isValid ||
          driverAccess.projectIds.isEmpty) {
        return const RoleRoute.error(
          'السائق غير مرتبط بمشروع داخل محافظته.',
        );
      }
      return RoleRoute.page(
        driver_page.DriverPage(
          projectIds: driverAccess.projectIds.toList(growable: false),
        ),
      );

    // ==========================================================
    // الأدوار المالية
    // ==========================================================

    case AppRoles.accountant:
    case AppRoles.projectAccountant:
    case AppRoles.accountsManager:
      final accountingScope =
          accounting_service.AccountingScope.fromUserData(data);
      final String normalizedAccountingRole = AppRoles.normalize(raw);
      if (AppRoles.bindsSingleProject(normalizedAccountingRole)) {
        final ProjectAccess accountingAccess = await ProjectAccess.resolve(
          userProjectIds: projectIds,
          userData: data,
        );
        if (!accountingScope.isScoped ||
            !accountingAccess.allows(accountingScope.projectId)) {
          return const RoleRoute.error(
            'المحاسب غير مربوط بمشروع داخل محافظته. راجع المدير المالي.',
          );
        }
      }
      return RoleRoute.page(
        accountant_page.AccountantPage(scope: accountingScope),
      );

    case AppRoles.financialManager:
      // لوحة مالية منفصلة: مشاريع المحافظة فقط، ثم لوحة كل مشروع
      // بنطاق projectId واحد حتى لا تتسرب بيانات محافظات أخرى.
      return RoleRoute.page(
        governorate_financial_page.GovernorateFinancialManagerPage(),
      );

    case AppRoles.centralPurchasing:
      return RoleRoute.page(
        central_purchasing_page.CentralPurchasingPage(isHome: true),
      );

    case AppRoles.warehouses:
      return RoleRoute.page(
        warehouses_page.WarehousesPage(isHome: true),
      );

    case AppRoles.accountsAudit:
      return RoleRoute.page(
        accounts_audit_page.AccountsAuditPage(isHome: true),
      );

    // ==========================================================
    // إدارة الحركة — يضيف المعدة وينقلها بين المشاريع،
    // فتنتقل بياناتها إلى إدارة الديزل والورشة والصيانة.
    // ==========================================================

    case AppRoles.movementDeptManager:
      return RoleRoute.page(movement_page.MovementDashboardPage());

    // ==========================================================
    // إدارة الديزل — نافذتا «استهلاك المعدات» (كل معدة بكودها
    // ورقم مشروعها) و«استهلاك الوقود» (كمية كل مشروع في اليوم).
    // مدير المحروقات ومراقب الحركة يعملان في اللوحة نفسها.
    // ==========================================================

    case AppRoles.fuelManager:
    case AppRoles.movementMonitor:
      return RoleRoute.page(diesel_page.DieselDashboardPage());

    // ==========================================================
    // إدارة الورشة والصيانة — الأعطال وبدلات التواير وقطع
    // الغيار، وكلها تُضاف إلى ملف المعدة.
    // ==========================================================

    case AppRoles.workshopManager:
      return RoleRoute.page(workshop_page.WorkshopDashboardPage());

    // ==========================================================
    // مدير التكلفة والإنتاج — إدخال الكميات التعاقدية
    // والتكاليف التقديرية لبنود المشاريع المرتبطة به.
    // ==========================================================

    case AppRoles.qualityCostManager:
      // مدير التكلفة والإنتاج يدخل الكمية التعاقدية والتكلفة التقديرية لكل بند،
      // ويفتح بنود أي مشروع مرتبط به. المشرف والمهندس مربوطان
      // بالمشروع فلا يُطلبان عند إدخال البند.
      return RoleRoute.page(
        quality_page.QualityCostDashboardPage(projectIds: projectIds),
      );

    // ==========================================================
    // دور غير معروف
    // ==========================================================

    default:
      return RoleRoute.error(
        'دور المستخدم غير معروف: $role',
      );
  }
}

// ============================================================
// أدوات قراءة ارتباط المستخدم بالمشاريع
// ============================================================

/// يجمع معرّفات مشاريع المستخدم من `projectIds` (قائمة أو نص)
/// ومن `projectId` المفرد، دون تكرار.
List<String> _projectIdsFrom(Map<String, dynamic> data) {
  final List<String> ids = <String>[];

  void add(dynamic value) {
    final String id = (value ?? '').toString().trim();
    if (id.isNotEmpty && !ids.contains(id)) {
      ids.add(id);
    }
  }

  final dynamic rawList = data['projectIds'];

  if (rawList is Iterable) {
    for (final value in rawList) {
      add(value);
    }
  } else {
    add(rawList);
  }

  add(data['projectId']);

  return ids;
}
