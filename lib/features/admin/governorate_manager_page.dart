import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/constants/roles.dart';
import '../../core/services/governorate_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/widgets/app_widgets.dart';
import 'admin_reports_hub_page.dart';
import 'department_users_page.dart';
import 'issues_page.dart';
import 'need_requests_page.dart';
import 'projects_page.dart';
import '../assignment/project_site_photos_page.dart';

// =============================================================
// لوحة المشرف الرئيسي للمحافظة
// =============================================================
// يظهر له — كما طُلب — أيقونات المتابعة:
//   1) الإشكاليات
//   2) طلبات الاحتياج
//   3) التقارير
//   4) عرض المشاريع: قائمة مشاريع محافظته، والضغط على أي مشروع
//      يعرض بنوده كاملة للقراءة فقط (بنفس واجهة «عرض المشاريع»
//      لدى مدير إدارة المشاريع دون استيراد أو تعديل).
//   5) شاشة المدراء الثلاثة وصفحة صور المشاريع.
//
// وكل ما يُفتح من هنا مقيَّد بمحافظته: المشاريع، الإشكاليات، الطلبات،
// والتقارير — لأن المستخدمين الذين ينشئهم المدراء يرثون `governorateId`.
// =============================================================

class GovernorateManagerPage extends StatefulWidget {
  const GovernorateManagerPage({super.key});

  @override
  State<GovernorateManagerPage> createState() => _GovernorateManagerPageState();
}

class _GovernorateManagerPageState extends State<GovernorateManagerPage> {
  GovernorateScope _scope = GovernorateScope.unresolved;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final scope = await GovernorateScope.current();
    if (!mounted) return;
    setState(() => _scope = scope);
  }

  Future<void> _logout() async {
    await FirebaseAuth.instance.signOut();
    if (!mounted) return;
    Navigator.of(context).pushNamedAndRemoveUntil('/', (route) => false);
  }

  void _push(Widget page) {
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    if (!_scope.isResolved) {
      return const AppScaffold(
        title: 'مشرف المحافظة',
        showBackButton: false,
        child: AppLoading(message: 'جاري التحقق من نطاق المحافظة...'),
      );
    }
    if (!_scope.isValid ||
        _scope.role != AppRoles.governorateManager ||
        !_scope.isScoped) {
      return AppScaffold(
        title: 'مشرف المحافظة',
        showBackButton: false,
        child: AppError(
          message: 'تعذر التحقق من المحافظة المرتبطة بهذا الحساب.',
        ),
      );
    }
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: const AppBarBrandTitle('مشرف المحافظة'),
          actions: <Widget>[
            IconButton(
              tooltip: 'تسجيل الخروج',
              onPressed: _logout,
              icon: const Icon(Icons.logout),
            ),
          ],
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 40),
              children: <Widget>[
                AppDashboardHero(
                  eyebrow: 'المشرف الرئيسي للمحافظة',
                  title: _scope.label,
                  subtitle:
                      'متابعة الإشكاليات وطلبات الاحتياج والتقارير، وإدارة '
                      'مديري المحافظة الثلاثة.',
                  icon: Icons.account_balance_outlined,
                  badgeText: _scope.label,
                  badgeIcon: Icons.location_on_outlined,
                  badgeColor: AppColors.primary,
                ),
                const SizedBox(height: 28),

                // ==========================================================
                // شاشة المدراء الثلاثة
                // ==========================================================
                const AppSectionTitle(
                  title: 'المدراء الثلاثة',
                  subtitle:
                      'مدير إدارة المشاريع، مدير الحركة، والمدير المالي — '
                      'كلهم تابعون لمحافظتك',
                  icon: Icons.groups_2_outlined,
                ),
                AppSpacing.verticalSm,
                AppCard(
                  onTap: () => _push(
                    DepartmentUsersPage(
                      title: 'مدراء المحافظة',
                      subtitle:
                          'ينشئ كل مدير مستخدمي إدارته، وكلهم يرثون '
                          'محافظة «${_scope.label}» تلقائيًا.',
                      roles: AppRoles.creatableBy(AppRoles.governorateManager),
                    ),
                  ),
                  child: Row(
                    children: <Widget>[
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: AppColors.projectsDeptManager.withValues(
                            alpha: 0.10,
                          ),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.groups_2_outlined,
                          color: AppColors.projectsDeptManager,
                        ),
                      ),
                      AppSpacing.horizontalMd,
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              'شاشة المدراء الثلاثة',
                              style: AppTextStyles.cardTitle,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'إضافة مدير إدارة المشاريع ومدير الحركة '
                              'والمدير المالي',
                              style: AppTextStyles.small,
                            ),
                          ],
                        ),
                      ),
                      const Icon(
                        Icons.chevron_left,
                        size: 18,
                        color: AppColors.textSecondary,
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 28),

                // ==========================================================
                // المتابعة والتقارير
                // ==========================================================
                const AppSectionTitle(
                  title: 'المتابعة والتقارير',
                  subtitle: 'بيانات محافظتك فقط',
                  icon: Icons.insights_outlined,
                ),
                AppSpacing.verticalSm,
                AppResponsiveGrid(
                  children: <Widget>[
                    _tile(
                      icon: Icons.report_problem_outlined,
                      title: 'الإشكاليات',
                      subtitle: 'مشاكل ومعوقات مشاريع محافظتك',
                      color: AppColors.danger,
                      onTap: () => _push(
                        const IssuesPage(canCreateIssues: false),
                      ),
                    ),
                    _tile(
                      icon: Icons.assignment_turned_in_outlined,
                      title: 'طلبات الاحتياج',
                      subtitle: 'مراجعة واعتماد طلبات المحافظة',
                      color: AppColors.centralPurchasing,
                      onTap: () => _push(const NeedRequestsPage()),
                    ),
                    _tile(
                      icon: Icons.assessment_outlined,
                      title: 'التقارير',
                      subtitle: 'التقرير اليومي والتراكمي لمحافظتك',
                      color: AppColors.info,
                      onTap: () => _push(const AdminReportsHubPage()),
                    ),
                    _tile(
                      icon: Icons.folder_copy_outlined,
                      title: 'عرض المشاريع',
                      subtitle: 'اختر المشروع لعرض بنوده كاملة',
                      color: AppColors.primary,
                      onTap: () => _push(
                        ProjectsPage(
                          governorateId: _scope.isScoped
                              ? _scope.governorateId
                              : null,
                          governorateName: _scope.governorateName.isNotEmpty
                              ? _scope.governorateName
                              : _scope.label,
                          showExcelImport: false,
                          viewItemsOnly: true,
                        ),
                      ),
                    ),
                    _tile(
                      icon: Icons.photo_library_outlined,
                      title: 'صور المشاريع',
                      subtitle:
                          'صور مواقع محافظتك وصور تقاريرها اليومية داخل التطبيق',
                      color: AppColors.success,
                      onTap: () => _push(
                        const ProjectSitePhotosPage(canUpload: false),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _tile({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color color,
    required VoidCallback onTap,
  }) {
    return AppCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color),
          ),
          AppSpacing.verticalSm,
          Text(
            title,
            style: AppTextStyles.body.copyWith(fontWeight: FontWeight.bold),
          ),
          AppSpacing.verticalXs,
          Text(subtitle, style: AppTextStyles.small),
        ],
      ),
    );
  }
}

/// عدّاد مشاريع المحافظة (يُستخدم لاحقًا في الإحصاءات إن لزم).
Future<int> governorateProjectsCount(String governorateId) async {
  if (governorateId.isEmpty) return 0;

  final aggregate = await FirebaseFirestore.instance
      .collection('projects')
      .where('governorateId', isEqualTo: governorateId)
      .count()
      .get();

  return aggregate.count ?? 0;
}
