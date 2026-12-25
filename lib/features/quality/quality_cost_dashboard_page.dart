import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/widgets/app_widgets.dart';
import '../../core/services/item_approvals.dart';
import '../../core/services/project_access.dart';
import '../../core/utils/costs.dart';
import '../accounting/project_planning_budget_page.dart';
import '../project_manager/items_page.dart';
import 'approvals_page.dart';
import 'item_prices_page.dart';
import 'non_matching_requests_page.dart';
import 'project_costs_page.dart';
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
  ProjectAccess _access = ProjectAccess.pending;

  @override
  void initState() {
    super.initState();
    _loadAccess();
  }

  Future<void> _loadAccess() async {
    final ProjectAccess access = await ProjectAccess.resolve(
      userProjectIds: widget.projectIds,
    );
    if (!mounted) return;
    setState(() => _access = access);
  }

  List<String> get _visibleProjectIds {
    final Set<String> requested = widget.projectIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet();
    if (_access.unrestricted) {
      return requested.toList(growable: false);
    }
    final Set<String> visible = requested.isEmpty
        ? _access.projectIds
        : _access.projectIds.intersection(requested);
    return visible.toList(growable: false);
  }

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

  /// اختيار مشروع واحد قبل أي تعديل على التكاليف.
  ///
  /// كل جدول تكاليف صار لكل مشروع على حدة: لا تُعدَّل أسعار مشروع من
  /// شاشة تجمع مشاريع متعددة، ولا يتأثر مشروع آخر بأي تعديل.
  Future<void> _chooseProject({
    required String title,
    required Future<void> Function(String projectId, String projectName) onSelected,
  }) async {
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs;
    try {
      docs = await _access
          .projectsStream(_firestore.collection('projects'))
          .first;
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر تحميل المشاريع: $error')),
      );
      return;
    }

    final Set<String> visible = _visibleProjectIds.toSet();
    final List<QueryDocumentSnapshot<Map<String, dynamic>>> projects = docs
        .where((doc) =>
            _access.unrestricted || visible.contains(doc.id))
        .toList()
      ..sort((a, b) => _text(a.data()['name'])
          .compareTo(_text(b.data()['name'])));

    if (!mounted) return;
    if (projects.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('لا توجد مشاريع متاحة لحسابك.')),
      );
      return;
    }

    final QueryDocumentSnapshot<Map<String, dynamic>>? selected =
        await showDialog<QueryDocumentSnapshot<Map<String, dynamic>>>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: 460,
            height: 420,
            child: ListView.separated(
              itemCount: projects.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final doc = projects[index];
                final Map<String, dynamic> data = doc.data();
                final String name = _text(data['name'], fallback: 'مشروع');
                final String code = _text(data['code']);
                final double total =
                    ProjectCosts.nonNegative(data[ProjectCosts.totalField]);
                return ListTile(
                  title: Text(name),
                  subtitle: Text(
                    '${code.isEmpty ? '' : 'رقم: $code  |  '}'
                    'تكلفة هذا المشروع: ${ProjectCosts.formatMoney(total)}',
                  ),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => Navigator.pop(dialogContext, doc),
                );
              },
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
          ],
        ),
      ),
    );

    if (selected == null) return;
    final String name = _text(selected.data()['name'], fallback: 'مشروع');
    await onSelected(selected.id, name);
  }

  void _openProjectCosts(String projectId, String projectName) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ProjectCostsPage(
          projectId: projectId,
          projectName: projectName,
        ),
      ),
    );
  }

  void _openItems(String projectId, {String projectName = ''}) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ItemsPage(
          projectId: projectId,
          projectName: projectName,
          contractDurationOnly: true,
        ),
      ),
    );
  }

  bool _matches(Map<String, dynamic> data) {
    if (_search.isEmpty) return true;

    final name = _text(data['name']).toLowerCase();
    final code = _text(data['code']).toLowerCase();

    return name.contains(_search) || code.contains(_search);
  }

  /// بطاقة «بنود المشاريع ومدة العقد»: اختيار المشروع ثم البند وإضافة المدة الزمنية فقط.
  Widget _buildItemsManagementCard() {
    return AppCard(
      padding: EdgeInsets.zero,
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ProjectItemsPage(
            projectIds: _visibleProjectIds,
            access: _access,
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
                Icons.timelapse_outlined,
                color: AppColors.qualityCostManager,
              ),
            ),
            AppSpacing.horizontalMd,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('بنود المشاريع ومدة العقد', style: AppTextStyles.cardTitle),
                  AppSpacing.verticalXs,
                  const Text(
                    'اختر المشروع ثم اختر البند (تظهر الوحدة والكمية تلقائيًا) وأضف فقط المدة الزمنية للعقد',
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

  /// بطاقة «تعديل وتحديث أسعار التكاليف»: مدخل واضح للتحديث الجماعي من جدول
  /// واحد لكل بنود المشروع (الأقسام الستة: مواد، مواد غير أولية، معدات،
  /// عمالة، سائقون ومشرفون، مصروفات أخرى).
  Widget _buildPriceUpdateCard() {
    return AppCard(
      padding: EdgeInsets.zero,
      onTap: () => _chooseProject(
        title: 'اختر المشروع لتحديث أسعار تكاليفه',
        onSelected: (projectId, projectName) async {
          if (!mounted) return;
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ProjectPricesPage(
                projectIds: <String>[projectId],
                access: _access,
              ),
            ),
          );
        },
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: AppColors.info.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(
                Icons.price_change_outlined,
                color: AppColors.info,
              ),
            ),
            AppSpacing.horizontalMd,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'تعديل وتحديث أسعار التكاليف',
                    style: AppTextStyles.cardTitle,
                  ),
                  AppSpacing.verticalXs,
                  const Text(
                    'الصق جدول الأسعار مرة واحدة ليُحدَّث كل بند في المشروع '
                    'في أقسامه الستة، أو عدّل أسعار بند واحد على حدة.',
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

  /// بطاقة «إدخال تكاليف جديدة»: تفتح بنود المشاريع لاختيار بند وإضافة أسطر
  /// تكاليف جديدة بأسعارها في أي من الأقسام الستة.
  Widget _buildNewCostsCard() {
    return AppCard(
      padding: EdgeInsets.zero,
      onTap: () => _chooseProject(
        title: 'اختر المشروع لإدخال تكاليفه',
        onSelected: (projectId, projectName) async {
          if (!mounted) return;
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ItemPricesPage(
                projectIds: <String>[projectId],
                access: _access,
              ),
            ),
          );
        },
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(
                Icons.playlist_add_outlined,
                color: AppColors.primary,
              ),
            ),
            AppSpacing.horizontalMd,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'إدخال تكاليف جديدة',
                    style: AppTextStyles.cardTitle,
                  ),
                  AppSpacing.verticalXs,
                  const Text(
                    'اختر البند أو ابحث باسمه، ثم أضف أسطر تكاليف جديدة '
                    '(مواد، مواد غير أولية، معدات، عمالة، سائقون ومشرفون، '
                    'مصروفات أخرى) وحدّد سعر كل سطر.',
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

  /// بطاقة «تكاليف كل مشروع»: مدخل واحد يبدأ باختيار المشروع ثم يعرض
  /// جدول تكاليفه وحده (أسعار بنوده + المحملة + الموازنة + الضريبة).
  Widget _buildProjectCostsCard() {
    return AppCard(
      padding: EdgeInsets.zero,
      onTap: () => _chooseProject(
        title: 'اختر المشروع لعرض تكاليفه',
        onSelected: (projectId, projectName) async =>
            _openProjectCosts(projectId, projectName),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: AppColors.success.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(
                Icons.account_balance_wallet_outlined,
                color: AppColors.success,
              ),
            ),
            AppSpacing.horizontalMd,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'تكاليف كل مشروع (جدول مستقل)',
                    style: AppTextStyles.cardTitle,
                  ),
                  AppSpacing.verticalXs,
                  const Text(
                    'لكل مشروع جدول تكاليفه وحده: أسعار بنوده وتكاليفه '
                    'المحملة وموازنته وضريبته. تعديل مشروع لا يمس غيره.',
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
    if (!_access.isResolved) {
      return const AppScaffold(
        title: 'التكلفة والإنتاج',
        child: AppLoading(message: 'جاري التحقق من نطاق المحافظة والمشاريع...'),
      );
    }
    if (!_access.scope.isValid ||
        (!_access.unrestricted && !_access.scope.isScoped)) {
      return const AppScaffold(
        title: 'التكلفة والإنتاج',
        child: AppError(message: 'تعذر التحقق من صلاحية المحافظة والمشاريع.'),
      );
    }

    final List<String> projectIds = _visibleProjectIds;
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
                      title: 'بنود المشاريع ومدة العقد',
                      subtitle:
                          'اختر المشروع ثم اختر البند فتظهر الوحدة والكمية '
                          'المستوردة تلقائيًا، وأضف فقط المدة الزمنية للعقد، '
                          'وتابع التكاليف والأسعار.',
                      icon: Icons.fact_check_outlined,
                      badgeText: linkedOnly ? 'المشاريع المرتبطة' : 'كل المشاريع',
                      badgeIcon: Icons.filter_alt_outlined,
                      badgeColor: AppColors.qualityCostManager,
                    ),
                    AppSpacing.verticalMd,

                    // إدخال ومتابعة البنود من صلاحية مدير التكلفة والإنتاج.
                    _buildItemsManagementCard(),
                    AppSpacing.verticalSm,

                    // جدول تكاليف مستقل لكل مشروع (اختر المشروع أولًا).
                    _buildProjectCostsCard(),
                    AppSpacing.verticalSm,

                    // تعديل/تحديث أسعار التكاليف بجدول واحد لكل بنود المشروع.
                    _buildPriceUpdateCard(),
                    AppSpacing.verticalSm,

                    // إدخال أسطر تكاليف جديدة بأسعارها في بند محدد.
                    _buildNewCostsCard(),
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
                      subtitle: 'التكاليف المحملة والموازنة التخطيطية والضرائب',
                      icon: Icons.tune_outlined,
                    ),
                    AppResponsiveGrid(
                      minItemWidth: 320,
                      spacing: 12,
                      children: <Widget>[
                        AppOutlinedButton(
                          label: 'تكاليف محملة على المشروع',
                          icon: Icons.account_balance_wallet_outlined,
                          expanded: true,
                          onPressed: () => _chooseProject(
                            title: 'اختر المشروع لإدارة تكاليفه المحملة',
                            onSelected: (projectId, projectName) async {
                              if (!mounted) return;
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => ProjectOverheadCostsPage(
                                    projectIds: <String>[projectId],
                                    fixedProjectId: projectId,
                                    access: _access,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        AppOutlinedButton(
                          label: 'الموازنة التخطيطية للمشروع',
                          icon: Icons.pie_chart_outline,
                          expanded: true,
                          onPressed: () => _chooseProject(
                            title: 'اختر المشروع لعرض موازنته',
                            onSelected: (projectId, projectName) async {
                              if (!mounted) return;
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => ProjectPlanningBudgetPage(
                                    projectIds: <String>[projectId],
                                    fixedProjectId: projectId,
                                    access: _access,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        AppOutlinedButton(
                          label: 'إعدادات الضريبة (%) حسب البند',
                          icon: Icons.percent_outlined,
                          expanded: true,
                          onPressed: () => _chooseProject(
                            title: 'اختر المشروع لإعدادات ضريبته',
                            onSelected: (projectId, projectName) async {
                              if (!mounted) return;
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => ProjectTaxSettingsPage(
                                    projectIds: <String>[projectId],
                                    access: _access,
                                    fixedProjectId: projectId,
                                  ),
                                ),
                              );
                            },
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
                            access: _access,
                            kind: ApprovalKind.extraQuantity,
                            status: ApprovalStatus.pending,
                          ),
                          projectIds: projectIds,
                          unrestricted: _access.unrestricted,
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ApprovalsPage(
                                kind: ApprovalKind.extraQuantity,
                                projectIds: projectIds,
                                access: _access,
                              ),
                            ),
                          ),
                        ),
                        _ApprovalTile(
                          title: 'تمديد الوقت',
                          icon: Icons.more_time_outlined,
                          color: AppColors.info,
                          stream: ItemApprovals.stream(
                            access: _access,
                            kind: ApprovalKind.timeExtension,
                            status: ApprovalStatus.pending,
                          ),
                          projectIds: projectIds,
                          unrestricted: _access.unrestricted,
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ApprovalsPage(
                                kind: ApprovalKind.timeExtension,
                                projectIds: projectIds,
                                access: _access,
                              ),
                            ),
                          ),
                        ),
                        _ApprovalTile(
                          title: 'تجاوزت التكاليف',
                          icon: Icons.trending_up,
                          color: AppColors.danger,
                          stream: ItemApprovals.stream(
                            access: _access,
                            kind: ApprovalKind.costOverrun,
                            status: ApprovalStatus.pending,
                          ),
                          projectIds: projectIds,
                          unrestricted: _access.unrestricted,
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ApprovalsPage(
                                kind: ApprovalKind.costOverrun,
                                projectIds: projectIds,
                                access: _access,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _NonMatchingTile(
                      projectIds: projectIds,
                      access: _access,
                      unrestricted: _access.unrestricted,
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => NonMatchingRequestsPage(
                            projectIds: projectIds,
                            access: _access,
                          ),
                        ),
                      ),
                    ),
                    AppSectionTitle(
                      title: linkedOnly ? 'المشاريع المرتبطة' : 'المشاريع',
                      subtitle: 'اختر مشروعًا ثم اختر البند لعرض الوحدة والكمية وإضافة المدة الزمنية للعقد فقط',
                      icon: Icons.business_outlined,
                    ),
                  ],
                ),
              ),
            ),
            StreamBuilder<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
              stream: _access.projectsStream(_firestore.collection('projects')),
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

                final docs = (snapshot.data ??
                        <QueryDocumentSnapshot<Map<String, dynamic>>>[])
                    .where(
                      (doc) => _access.unrestricted || projectIds.contains(doc.id),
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
                        final int boqCount =
                            (data['boqItemsCount'] is num)
                                ? (data['boqItemsCount'] as num).toInt()
                                : 0;

                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: AppCard(
                            onTap: () => _openItems(doc.id, projectName: name),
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
                                        boqCount > 0
                                            ? '$boqCount بند مستورد — اضغط لاختيار البند وإضافة المدة الزمنية للعقد'
                                            : 'اضغط لاختيار البند وعرض الوحدة والكمية وإضافة المدة الزمنية للعقد فقط',
                                        style: AppTextStyles.bodySecondary,
                                      ),
                                      AppSpacing.verticalXs,
                                      // تكاليف هذا المشروع وحدها (من وثيقته).
                                      Text(
                                        'التكلفة المخططة: ${ProjectCosts.formatMoney(ProjectCosts.nonNegative(data[ProjectCosts.totalField]))}'
                                        '  |  الفعلية: ${ProjectCosts.formatMoney(ProjectCosts.nonNegative(data[ProjectCosts.actualTotalField]))}',
                                        style: AppTextStyles.small,
                                      ),
                                      AppSpacing.verticalXs,
                                      Align(
                                        alignment: AlignmentDirectional.centerStart,
                                        child: OutlinedButton.icon(
                                          onPressed: () =>
                                              _openProjectCosts(doc.id, name),
                                          icon: const Icon(
                                            Icons.account_balance_wallet_outlined,
                                            size: 18,
                                          ),
                                          label: const Text('تكاليف هذا المشروع'),
                                        ),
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
  final bool unrestricted;
  final VoidCallback onTap;

  const _ApprovalTile({
    required this.title,
    required this.icon,
    required this.color,
    required this.stream,
    required this.projectIds,
    required this.unrestricted,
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
                        (approval) => unrestricted ||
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

class _NonMatchingTile extends StatelessWidget {
  const _NonMatchingTile({
    required this.projectIds,
    required this.access,
    required this.unrestricted,
    required this.onTap,
  });

  final List<String> projectIds;
  final ProjectAccess access;
  final bool unrestricted;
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
          StreamBuilder<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
            stream: access.recordsStream(
              FirebaseFirestore.instance.collection('need_requests'),
            ),
            builder: (context, snapshot) {
              final count = (snapshot.data ?? const []).where((doc) {
                final data = doc.data();
                if ((data['status'] ?? '').toString().trim() !=
                    'non_matching_cost_mgr') {
                  return false;
                }
                final projectId = (data['projectId'] ?? '').toString().trim();
                return unrestricted || projectIds.contains(projectId);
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
