import 'package:flutter/material.dart';

import '../../core/constants/roles.dart';
import '../accountant/accountant_page.dart';
import '../accounting/accounting_service.dart';
import '../accounting/accounts_audit_page.dart';
import '../accounting/central_purchasing_page.dart';
import '../accounting/warehouses_page.dart';
import '../admin/admin_page.dart';
import '../admin/projects_dept_dashboard_page.dart';
import '../driver/driver_page.dart';
import '../engineer/engineer_page.dart';
import '../movement/diesel_dashboard_page.dart';
import '../movement/movement_dashboard_page.dart';
import '../movement/workshop_dashboard_page.dart';
import '../project_manager/project_manager_dashboard_page.dart';
import '../quality/quality_cost_dashboard_page.dart';
import '../supervisor/supervisor_page.dart';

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
/// المستخدم [data] من وثيقة `users/{uid}`.
RoleRoute resolveRoleRoute({
  required String role,
  required Map<String, dynamic> data,
}) {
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
      return const RoleRoute.page(AdminPage());

    // ==========================================================
    // مدير إدارة المشاريع — لوحته: ينشئ المشروع ومهندسه وكل
    // مستخدمي إدارته، ويحدد البنود والمواد
    // ==========================================================

    case AppRoles.projectsDeptManager:
      return const RoleRoute.page(ProjectsDeptDashboardPage());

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

      return RoleRoute.page(
        ProjectManagerDashboardPage(
          projectId: effectiveProjectId,
        ),
      );

    // ==========================================================
    // مهندس البند (دور قديم)
    // ==========================================================

    case AppRoles.engineer:
      return const RoleRoute.page(EngineerPage());

    // ==========================================================
    // مشرف المشروع — ميداني
    // ==========================================================

    case AppRoles.supervisor:
    case AppRoles.projectSupervisor:
      // لا نمنع مشرف المشروع من الدخول إن لم يكن مربوطًا بمشروع في
      // وثيقته: لوحة المشرف تقرأ البنود المسندة إليه مباشرة من
      // item_supervisors، فربما أُسندت إليه بنود دون تحديث users.
      // ومع قائمة مشاريع فارغة تُعرض كل بنوده المسندة.
      return RoleRoute.page(
        SupervisorPage(projectIds: projectIds),
      );

    // ==========================================================
    // السائق (دور قديم)
    // ==========================================================

    case AppRoles.driver:
      if (projectIds.isEmpty) {
        return const RoleRoute.error(
          'السائق غير مرتبط بأي مشروع',
        );
      }

      return RoleRoute.page(
        DriverPage(projectIds: projectIds),
      );

    // ==========================================================
    // الأدوار المالية
    // ==========================================================

    case AppRoles.accountant:
    case AppRoles.projectAccountant:
    case AppRoles.accountsManager:
      // المحاسب مربوط بمشروع (projectId من اختيار المدير المالي)،
      // فتُقيَّد كل شاشات الوحدة المالية في مشروعه فقط. إن لم يكن
      // مربوطًا بعد، تُعرض له كل مشاريع الوحدة كما كانت.
      return RoleRoute.page(
        AccountantPage(
          scope: AccountingScope.fromUserData(data),
        ),
      );

    case AppRoles.financialManager:
      // المدير المالي يشرف على الوحدة كاملة، فلا يُقيَّد بمشروع.
      return const RoleRoute.page(AccountantPage());

    case AppRoles.centralPurchasing:
      return const RoleRoute.page(CentralPurchasingPage(isHome: true));

    case AppRoles.warehouses:
      return const RoleRoute.page(WarehousesPage(isHome: true));

    case AppRoles.accountsAudit:
      return const RoleRoute.page(AccountsAuditPage(isHome: true));

    // ==========================================================
    // إدارة الحركة — يضيف المعدة وينقلها بين المشاريع،
    // فتنتقل بياناتها إلى إدارة الديزل والورشة والصيانة.
    // ==========================================================

    case AppRoles.movementDeptManager:
      return const RoleRoute.page(MovementDashboardPage());

    // ==========================================================
    // إدارة الديزل — نافذتا «استهلاك المعدات» (كل معدة بكودها
    // ورقم مشروعها) و«استهلاك الوقود» (كمية كل مشروع في اليوم).
    // مدير المحروقات ومراقب الحركة يعملان في اللوحة نفسها.
    // ==========================================================

    case AppRoles.fuelManager:
    case AppRoles.movementMonitor:
      return const RoleRoute.page(DieselDashboardPage());

    // ==========================================================
    // إدارة الورشة والصيانة — الأعطال وبدلات التواير وقطع
    // الغيار، وكلها تُضاف إلى ملف المعدة.
    // ==========================================================

    case AppRoles.workshopManager:
      return const RoleRoute.page(WorkshopDashboardPage());

    // ==========================================================
    // مدير التكلفة والإنتاج — إدخال الكميات التعاقدية
    // والتكاليف التقديرية لبنود المشاريع المرتبطة به.
    // ==========================================================

    case AppRoles.qualityCostManager:
      // مدير التكلفة والإنتاج يدخل الكمية التعاقدية والتكلفة التقديرية لكل بند،
      // ويفتح بنود أي مشروع مرتبط به. المشرف والمهندس مربوطان
      // بالمشروع فلا يُطلبان عند إدخال البند.
      return RoleRoute.page(
        QualityCostDashboardPage(projectIds: projectIds),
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
