import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/constants/roles.dart';
import '../../core/services/governorate_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/widgets/app_widgets.dart';
import '../admin/department_users_page.dart';
import '../accountant/accountant_page.dart';
import 'accounting_service.dart';

// ============================================================
// لوحة المدير المالي للمحافظة
// ============================================================
// لا نفتح AccountantPage بنطاق فارغ؛ فذلك يعني «كل مشاريع الوحدة».
// تعرض هذه الصفحة مشاريع المحافظة فقط، ثم تفتح لوحة مالية منفصلة
// ومقيّدة بمشروع واحد. بهذا لا تتسرب سندات أو قيود محافظة أخرى إلى
// قائمة أو شاشة فرعية حتى مع بقاء AccountantPage مشتركة بين الأدوار.
// ============================================================

class GovernorateFinancialManagerPage extends StatefulWidget {
  const GovernorateFinancialManagerPage({super.key});

  @override
  State<GovernorateFinancialManagerPage> createState() =>
      _GovernorateFinancialManagerPageState();
}

class _GovernorateFinancialManagerPageState
    extends State<GovernorateFinancialManagerPage> {
  GovernorateScope _scope = GovernorateScope.unresolved;

  @override
  void initState() {
    super.initState();
    _loadScope();
  }

  Future<void> _loadScope() async {
    final GovernorateScope scope = await GovernorateScope.current();
    if (!mounted) return;
    setState(() => _scope = scope);
  }

  Future<void> _logout() async {
    await FirebaseAuth.instance.signOut();
    if (!mounted) return;
    Navigator.of(context).pushNamedAndRemoveUntil('/', (route) => false);
  }

  void _openProject(QueryDocumentSnapshot<Map<String, dynamic>> project) {
    final Map<String, dynamic> data = project.data();
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => AccountantPage(
          scope: AccountingScope(
            projectId: project.id,
            projectCode: (data['code'] ?? '').toString().trim(),
            projectName:
                (data['name'] ?? data['projectName'] ?? '').toString().trim(),
            role: AppRoles.financialManager,
          ),
        ),
      ),
    );
  }

  void _openUsers() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => DepartmentUsersPage(
          title: 'مستخدمو الإدارة المالية',
          subtitle:
              'حسابات إدارتك في محافظة «${_scope.label}» فقط؛ '
              'كل مستخدم جديد يرث المحافظة تلقائيًا.',
          roles: AppRoles.creatableBy(AppRoles.financialManager),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_scope.isResolved) {
      return const AppScaffold(
        title: 'الإدارة المالية',
        showBackButton: false,
        child: AppLoading(message: 'جاري التحقق من نطاق المحافظة...'),
      );
    }

    if (!_scope.isValid ||
        _scope.role != AppRoles.financialManager ||
        !_scope.isScoped) {
      return AppScaffold(
        title: 'الإدارة المالية',
        showBackButton: false,
        child: AppError(
          message:
              'تعذر التحقق من محافظة الحساب المالي. أعد تسجيل الدخول أو راجع المشرف الرئيسي.',
          onRetry: _loadScope,
        ),
      );
    }

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: const AppBarBrandTitle('الإدارة المالية للمحافظة'),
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
                  eyebrow: 'المدير المالي للمحافظة',
                  title: _scope.label,
                  subtitle:
                      'تُعرض هنا مشاريع محافظتك فقط. افتح مشروعًا لمراجعة '
                      'سنداته وصندوقه وقيوده وموازناته وتقاريره.',
                  icon: Icons.account_balance_outlined,
                  badgeText: 'محافظة مقيّدة',
                  badgeIcon: Icons.location_on_outlined,
                  badgeColor: AppColors.financialManager,
                ),
                const SizedBox(height: 22),
                AppCard(
                  onTap: _openUsers,
                  child: Row(
                    children: <Widget>[
                      const Icon(
                        Icons.manage_accounts_outlined,
                        color: AppColors.financialManager,
                        size: 28,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            const Text(
                              'مستخدمو الإدارة المالية',
                              style: AppTextStyles.cardTitle,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'إدارة المحاسبين والمشتريات المركزية والمخازن '
                              'والمراجعة لمحافظة «${_scope.label}».',
                              style: AppTextStyles.bodySecondary,
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_left),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                const AppSectionTitle(
                  title: 'مشاريع المحافظة',
                  subtitle: 'كل مشروع يفتح لوحة مالية مستقلة ومقيّدة به.',
                  icon: Icons.apartment_outlined,
                ),
                const SizedBox(height: 10),
                StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                  stream: _scope
                      .projectsQuery(
                        FirebaseFirestore.instance.collection('projects'),
                      )
                      .snapshots(),
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return AppError(
                        message: 'تعذر تحميل مشاريع المحافظة: ${snapshot.error}',
                      );
                    }
                    if (!snapshot.hasData) {
                      return const AppLoading(
                        message: 'جاري تحميل مشاريع المحافظة...',
                      );
                    }

                    final List<QueryDocumentSnapshot<Map<String, dynamic>>>
                        projects = snapshot.data!.docs
                            .where((doc) => doc.data()['isActive'] != false)
                            .toList()
                          ..sort((a, b) {
                            final String aCode =
                                (a.data()['code'] ?? '').toString();
                            final String bCode =
                                (b.data()['code'] ?? '').toString();
                            final int byCode = aCode.compareTo(bCode);
                            if (byCode != 0) return byCode;
                            final String aName = (a.data()['name'] ?? '')
                                .toString();
                            final String bName = (b.data()['name'] ?? '')
                                .toString();
                            return aName.compareTo(bName);
                          });

                    if (projects.isEmpty) {
                      return const AppEmpty(
                        icon: Icons.apartment_outlined,
                        title: 'لا توجد مشاريع نشطة في المحافظة',
                        message:
                            'عند إنشاء مشروع للمحافظة سيظهر هنا تلقائيًا.',
                      );
                    }

                    return AppResponsiveGrid(
                      minItemWidth: 280,
                      spacing: 12,
                      children: projects.map((project) {
                        final Map<String, dynamic> data = project.data();
                        final String code =
                            (data['code'] ?? '').toString().trim();
                        final String name = (data['name'] ??
                                data['projectName'] ??
                                'مشروع بدون اسم')
                            .toString()
                            .trim();
                        final String district =
                            (data['districtName'] ?? '').toString().trim();

                        return AppCard(
                          onTap: () => _openProject(project),
                          child: Row(
                            children: <Widget>[
                              Container(
                                width: 48,
                                height: 48,
                                decoration: BoxDecoration(
                                  color: AppColors.financialManager
                                      .withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: const Icon(
                                  Icons.account_balance_wallet_outlined,
                                  color: AppColors.financialManager,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      code.isEmpty ? 'مشروع' : code,
                                      style: AppTextStyles.small,
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      name,
                                      style: AppTextStyles.cardTitle,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    if (district.isNotEmpty) ...<Widget>[
                                      const SizedBox(height: 3),
                                      Text(
                                        district,
                                        style: AppTextStyles.bodySecondary,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const Icon(Icons.chevron_left),
                            ],
                          ),
                        );
                      }).toList(),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
