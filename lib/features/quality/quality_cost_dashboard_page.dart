import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/widgets/app_widgets.dart';
import '../../core/services/item_approvals.dart';
import '../../core/services/need_requests_service.dart';
import '../accounting/project_planning_budget_page.dart';
import '../project_manager/items_page.dart';
import 'approvals_page.dart';
import 'item_prices_page.dart';
import 'non_matching_requests_page.dart';
import 'project_items_page.dart';
import 'project_overhead_costs_page.dart';
import 'project_prices_page.dart';
import 'project_tax_settings_page.dart';

// =============================================================
// لوحة مدير التكلفة والإنتاج
// =============================================================
// مهامه حسب الهيكل الإداري:
//   • إدخال الكمية التعاقدية لكل بند.
//   • تحديد التكلفة التقديرية لكل بند.
//   • متابعة التكلفة الفعلية ومشرف كل بند.
//
// المشرف والمهندس مربوطان بالمشروع مسبقًا، فلا يُطلبان عند إدخال
// البند. هذه اللوحة تعرض مشاريع المدير (أو كل المشاريع إن لم يكن
// مربوطًا بمشروع) وتفتح صفحة بنود المشروع مباشرة.
// =============================================================

class QualityCostDashboardPage extends StatefulWidget {
  /// المشاريع المرتبطة بالمدير (فارغة = كل المشاريع).
  final List<String> projectIds;

  const QualityCostDashboardPage({
    super.key,
    this.projectIds = const <String>[],
  });

  @override
  State<QualityCostDashboardPage> createState() =>
      _QualityCostDashboardPageState();
}

class _QualityCostDashboardPageState extends State<QualityCostDashboardPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  final TextEditingController _searchController = TextEditingController();
  String _search = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _text(dynamic value, {String fallback = ''}) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? fallback : text;
  }

  Future<void> _logout() async {
    final confirmed = await AppWidgets.showConfirmDialog(
      context: context,
      title: 'تسجيل الخروج',
      message: 'هل تريد تسجيل الخروج من الحساب؟',
      confirmText: 'خروج',
      danger: true,
    );

    if (!confirmed) return;

    await _auth.signOut();
  }

  void _openItems(String projectId) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ItemsPage(projectId: projectId),
      ),
    );
  }

  bool _matches(Map<String, dynamic> data) {
    if (_search.isEmpty) return true;

    final name = _text(data['name']).toLowerCase();
    final code = _text(data['code']).toLowerCase();

    return name.contains(_search) || code.contains(_search);
  }

  /// بطاقة «إضافة ومتابعة بنود المشروع» (نُقلت من لوحة مهندس المشروع).
  Widget _buildItemsManagementCard() {
    return AppCard(
      padding: EdgeInsets.zero,
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ProjectItemsPage(
            projectIds: widget.projectIds,
          ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: AppColors.qualityCostManager.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(
                Icons.list_alt,
                color: AppColors.qualityCostManager,
              ),
            ),
            AppSpacing.horizontalMd,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('البنود', style: AppTextStyles.cardTitle),
                  AppSpacing.verticalXs,
                  const Text(
                    'إضافة ومتابعة بنود المشروع',
                    style: AppTextStyles.bodySecondary,
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.arrow_forward_ios,
              size: 16,
              color: AppColors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool linkedOnly = widget.projectIds.isNotEmpty;

    return AppScaffold(
      title: 'التكلفة والإنتاج',
      actions: <Widget>[
        IconButton(
          tooltip: 'تسجيل الخروج',
          onPressed: _logout,
          icon: const Icon(Icons.logout_outlined),
        ),
      ],
      child: AppPage(
        scrollable: false,
        padding: EdgeInsets.zero,
        child: CustomScrollView(
          slivers: <Widget>[
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    AppDashboardHero(
                      eyebrow: 'إدارة التكلفة والإنتاج',
                      title: 'بنود المشاريع',
                      subtitle:
                          'أدخل البنود وكمياتها التعاقدية وتكاليفها وأسعارها. '
                          'مهندس المشروع للعرض والإحصاءات، والمشرف لتسجيل '
                          'الكميات المنفذة.',
                      icon: Icons.fact_check_outlined,
                      badgeText: linkedOnly ? 'المشاريع المرتبطة' : 'كل المشاريع',
                      badgeIcon: Icons.filter_alt_outlined,
                      badgeColor: AppColors.qualityCostManager,
                    ),
                    AppSpacing.verticalMd,

                    // إدخال ومتابعة البنود من صلاحية مدير التكلفة والإنتاج.
                    _buildItemsManagementCard(),
                    AppSpacing.verticalMd,
                    AppTextField(
                      controller: _searchController,
                      label: 'البحث',
                      hint: 'ابحث باسم المشروع أو بكوده',
                      prefixIcon: Icons.search,
                      onChanged: (value) {
                        setState(() => _search = value.trim().toLowerCase());
                      },
                    ),
                    AppSectionTitle(
                      title: 'إعدادات وموازنات المشاريع',
                      subtitle: 'أسعار البنود والتكاليف المحملة والضرائب',
                      icon: Icons.tune_outlined,
                    ),
                    AppResponsiveGrid(
                      minItemWidth: 320,
                      spacing: 12,
                      children: <Widget>[
                        AppOutlinedButton(
                          label: 'أسعار التكاليف (الأقسام الستة على البنود)',
                          icon: Icons.price_change_outlined,
                          expanded: true,
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ItemPricesPage(
                                projectIds: widget.projectIds,
                              ),
                            ),
                          ),
                        ),
                        AppOutlinedButton(
                          label: 'استيراد جدول الأسعار على مستوى المشروع',
                          icon: Icons.table_chart_outlined,
                          expanded: true,
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ProjectPricesPage(
                                projectIds: widget.projectIds,
                              ),
                            ),
                          ),
                        ),
                        AppOutlinedButton(
                          label: 'تكاليف محملة على المشروع',
                          icon: Icons.account_balance_wallet_outlined,
                          expanded: true,
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ProjectOverheadCostsPage(
                                projectIds: widget.projectIds,
                              ),
                            ),
                          ),
                        ),
                        AppOutlinedButton(
                          label: 'الموازنة التخطيطية للمشروع',
                          icon: Icons.pie_chart_outline,
                          expanded: true,
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ProjectPlanningBudgetPage(
                                projectIds: widget.projectIds,
                              ),
                            ),
                          ),
                        ),
                        AppOutlinedButton(
                          label: 'إعدادات الضريبة (%) للمشاريع',
                          icon: Icons.percent_outlined,
                          expanded: true,
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ProjectTaxSettingsPage(
                                projectIds: widget.projectIds,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    AppSectionTitle(
                      title: 'طلبات تحتاج مراجعتك',
                      subtitle: 'تابع قرارات الكميات الإضافية وتمديد الوقت',
                      icon: Icons.fact_check_outlined,
                    ),
                    AppResponsiveGrid(
                      minItemWidth: 280,
                      spacing: 12,
                      children: <Widget>[
                        _ApprovalTile(
                          title: 'الكميات الإضافية',
                          icon: Icons.add_chart_outlined,
                          color: AppColors.warning,
                          stream: ItemApprovals.stream(
                            kind: ApprovalKind.extraQuantity,
                            status: ApprovalStatus.pending,
                          ),
                          projectIds: widget.projectIds,
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ApprovalsPage(
                                kind: ApprovalKind.extraQuantity,
                                projectIds: widget.projectIds,
                              ),
                            ),
                          ),
                        ),
                        _ApprovalTile(
                          title: 'تمديد الوقت',
                          icon: Icons.more_time_outlined,
                          color: AppColors.info,
                          stream: ItemApprovals.stream(
                            kind: ApprovalKind.timeExtension,
                            status: ApprovalStatus.pending,
                          ),
                          projectIds: widget.projectIds,
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ApprovalsPage(
                                kind: ApprovalKind.timeExtension,
                                projectIds: widget.projectIds,
                              ),
                            ),
                          ),
                        ),
                        _ApprovalTile(
                          title: 'تجاوزت التكاليف',
                          icon: Icons.trending_up,
                          color: AppColors.danger,
                          stream: ItemApprovals.stream(
                            kind: ApprovalKind.costOverrun,
                            status: ApprovalStatus.pending,
                          ),
                          projectIds: widget.projectIds,
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ApprovalsPage(
                                kind: ApprovalKind.costOverrun,
                                projectIds: widget.projectIds,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    // إشعار طلبات الاحتياج الناتجة عن تجاوز التكاليف:
                    // يصل الطلب هنا فور محاولة المشرف حفظ تكاليف فوق
                    // المخططة، ويُتابَع قراره من «تجاوزت التكاليف».
                    _CostOverrunNeedTile(
                      projectIds: widget.projectIds,
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ApprovalsPage(
                            kind: ApprovalKind.costOverrun,
                            projectIds: widget.projectIds,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    _NonMatchingTile(
                      projectIds: widget.projectIds,
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => NonMatchingRequestsPage(
                            projectIds: widget.projectIds,
                          ),
                        ),
                      ),
                    ),
                    AppSectionTitle(
                      title: linkedOnly ? 'المشاريع المرتبطة' : 'المشاريع',
                      subtitle: linkedOnly
                          ? 'المشاريع المرتبطة بحسابك فقط'
                          : 'اختر مشروعًا لفتح البنود وإدارتها',
                      icon: Icons.business_outlined,
                    ),
                  ],
                ),
              ),
            ),
            StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: _firestore.collection('projects').snapshots(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return SliverFillRemaining(
                    hasScrollBody: false,
                    child: AppError(
                      message: 'تعذر تحميل المشاريع: ${snapshot.error}',
                      onRetry: () => setState(() {}),
                    ),
                  );
                }

                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const SliverFillRemaining(
                    hasScrollBody: false,
                    child: AppLoading(message: 'جاري تحميل المشاريع...'),
                  );
                }

                final docs = (snapshot.data?.docs ??
                        <QueryDocumentSnapshot<Map<String, dynamic>>>[])
                    .where(
                      (doc) => linkedOnly
                          ? widget.projectIds.contains(doc.id)
                          : true,
                    )
                    .where((doc) => _matches(doc.data()))
                    .toList();

                if (docs.isEmpty) {
                  return SliverFillRemaining(
                    hasScrollBody: false,
                    child: AppEmpty(
                      message: linkedOnly
                          ? 'لا توجد مشاريع مرتبطة بحسابك. '
                              'اطلب من مدير إدارة المشاريع ربطك بالمشروع.'
                          : 'لا توجد مشاريع حتى الآن.',
                      icon: Icons.business_outlined,
                    ),
                  );
                }

                return SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final doc = docs[index];
                        final data = doc.data();
                        final name = _text(data['name'], fallback: 'مشروع');
                        final code = _text(data['code']);
                        final active = data['status'] != 'inactive';

                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: AppCard(
                            onTap: () => _openItems(doc.id),
                            child: Row(
                              children: <Widget>[
                                Container(
                                  width: 48,
                                  height: 48,
                                  decoration: BoxDecoration(
                                    color: AppColors.qualityCostManager
                                        .withValues(alpha: 0.10),
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: const Icon(
                                    Icons.business_outlined,
                                    color: AppColors.qualityCostManager,
                                  ),
                                ),
                                AppSpacing.horizontalMd,
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(
                                        code.isEmpty ? name : '$name — $code',
                                        style: AppTextStyles.cardTitle,
                                      ),
                                      AppSpacing.verticalXs,
                                      Text(
                                        'اضغط لإضافة البنود وإدخال الكميات التعاقدية والتكاليف',
                                        style: AppTextStyles.bodySecondary,
                                      ),
                                    ],
                                  ),
                                ),
                                AppStatusBadge(
                                  text: active ? 'نشط' : 'موقوف',
                                  color: active
                                      ? AppColors.success
                                      : AppColors.danger,
                                ),
                                AppSpacing.horizontalSm,
                                const Icon(
                                  Icons.arrow_back_ios_new,
                                  size: 16,
                                  color: AppColors.textSecondary,
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                      childCount: docs.length,
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

}


// =============================================================
// بطاقة اختصار لطلبات الموافقة (كمية إضافية / تمديد وقت)
// =============================================================

class _ApprovalTile extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color color;
  final Stream<List<ItemApproval>> stream;
  final List<String> projectIds;
  final VoidCallback onTap;

  const _ApprovalTile({
    required this.title,
    required this.icon,
    required this.color,
    required this.stream,
    required this.projectIds,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: color),
              ),
              const Spacer(),
              StreamBuilder<List<ItemApproval>>(
                stream: stream,
                builder: (context, snapshot) {
                  final count = (snapshot.data ?? <ItemApproval>[])
                      .where(
                        (approval) =>
                            projectIds.isEmpty ||
                            projectIds.contains(approval.projectId),
                      )
                      .length;

                  if (count == 0) return const SizedBox.shrink();

                  return AppStatusBadge(
                    text: '$count',
                    color: color,
                  );
                },
              ),
            ],
          ),
          AppSpacing.verticalSm,
          Text(
            title,
            style: AppTextStyles.body.copyWith(fontWeight: FontWeight.bold),
          ),
          AppSpacing.verticalXs,
          Text(
            'طلبات بانتظار قرارك',
            style: AppTextStyles.small,
          ),
        ],
      ),
    );
  }
}

/// إشعار «طلبات الاحتياج» الناتجة عن تجاوز التكاليف.
///
/// يظهر للمدير بمجرد أن يحاول مشرف حفظ تكاليف تتجاوز المخططة، فيرى العدد
/// بشارة حمراء ويُفتح على صفحة قرارات «تجاوزت التكاليف».
class _CostOverrunNeedTile extends StatelessWidget {
  const _CostOverrunNeedTile({
    required this.projectIds,
    required this.onTap,
  });

  final List<String> projectIds;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: AppColors.warning.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.assignment_outlined,
              color: AppColors.warning,
            ),
          ),
          AppSpacing.horizontalMd,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'طلبات الاحتياج (تجاوز التكاليف)',
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'تجاوزات أوقف عندها النظام حفظ تكاليف المشرفين وتنتظر قرارك',
                  style: AppTextStyles.small,
                ),
              ],
            ),
          ),
          StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: FirebaseFirestore.instance
                .collection('need_requests')
                .snapshots(),
            builder: (context, snapshot) {
              final count = (snapshot.data?.docs ?? const []).where((doc) {
                final d = doc.data();
                if (!NeedRequestStatus.isWaitingForCostManager(
                  (d['status'] ?? '').toString().trim(),
                )) {
                  return false;
                }
                if (projectIds.isEmpty) return true;
                return projectIds.contains(
                  (d['projectId'] ?? '').toString(),
                );
              }).length;

              if (count == 0) {
                return const Icon(
                  Icons.arrow_back_ios_new,
                  size: 16,
                  color: AppColors.textSecondary,
                );
              }
              return AppStatusBadge(text: '$count', color: AppColors.warning);
            },
          ),
        ],
      ),
    );
  }
}

class _NonMatchingTile extends StatelessWidget {
  const _NonMatchingTile({
    required this.projectIds,
    required this.onTap,
  });

  final List<String> projectIds;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: AppColors.danger.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.rule_folder_outlined,
              color: AppColors.danger,
            ),
          ),
          AppSpacing.horizontalMd,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'الطلبات غير المطابقة',
                  style: AppTextStyles.body.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 2),
                Text(
                  'طلبات الاحتياج المحالة من المشرف الرئيسي لعدم مطابقتها للتكاليف',
                  style: AppTextStyles.small,
                ),
              ],
            ),
          ),
          StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: FirebaseFirestore.instance
                .collection('need_requests')
                .snapshots(),
            builder: (context, snapshot) {
              final count = (snapshot.data?.docs ?? const []).where((doc) {
                final d = doc.data();
                if ((d['status'] ?? '').toString().trim() !=
                    'non_matching_cost_mgr') {
                  return false;
                }
                if (projectIds.isEmpty) return true;
                return projectIds.contains((d['projectId'] ?? '').toString());
              }).length;

              if (count == 0) {
                return const Icon(
                  Icons.arrow_back_ios_new,
                  size: 16,
                  color: AppColors.textSecondary,
                );
              }
              return AppStatusBadge(text: '$count', color: AppColors.danger);
            },
          ),
        ],
      ),
    );
  }
}
