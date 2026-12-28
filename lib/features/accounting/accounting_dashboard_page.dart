import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/constants/roles.dart';
import '../../core/services/governorate_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/stream_combine.dart';
import '../../core/widgets/app_widgets.dart';
import '../admin/department_users_page.dart';
import 'accounting_format.dart';
import 'accounting_models.dart';
import 'accounting_reports_page.dart';
import 'accounting_service.dart';
import 'accounting_widgets.dart';
import 'accounts_audit_page.dart';
import 'cash_box_page.dart';
import 'central_purchasing_page.dart';
import 'chart_of_accounts_page.dart';
import 'journal_entries_page.dart';
import 'project_budget_page.dart';
import 'project_planning_budget_page.dart';
import 'voucher_form_page.dart';
import 'vouchers_page.dart';
import 'warehouses_page.dart';

// ============================================================
// لوحة الإدارة المالية — المدير المالي والمحاسب
// ============================================================
//
// • المدير المالي (financial_manager):
//   - ينشئ حساب المحاسب (DepartmentUsersPage) من قسم
//     «مستخدمو الإدارة المالية».
//   - يتابع السندات والصندوق والقيود والتقارير في وضع إشراف
//     (عرض فقط) — الإدخال مسؤولية المحاسب.
//
// • المحاسب (project_accountant، ومعه الحساب القديم
//   accountant / accounts_manager بعد التطبيع):
//   - مسؤول عن كل أعمال الوحدة: سندات القبض والصرف، الصندوق،
//     والقيود اليومية والتقارير.
//
// الرصيد والأرقام كلها مشتقّة من نفس مصدر البيانات:
// vouchers + journal_entries + finance_settings/opening.
// ============================================================

class AccountingDashboardPage extends StatefulWidget {
  const AccountingDashboardPage({
    super.key,
    this.scope = AccountingScope.none,
  });

  /// مشروع المحاسب (فارغ = كل مشاريع الوحدة).
  ///
  /// المدير المالي يفتحها بلا نطاق (إشراف شامل)، والمحاسب تُمرَّر
  /// له وثيقته فيُقيَّد كل شيء بمشروعه.
  final AccountingScope scope;

  @override
  State<AccountingDashboardPage> createState() =>
      _AccountingDashboardPageState();
}

class _AccountingDashboardPageState extends State<AccountingDashboardPage> {
  final AccountingService _service = AccountingService();

  late Stream<_DashboardData> _stream;

  @override
  void initState() {
    super.initState();
    _stream = _watch();
  }

  void _reload() {
    setState(() {
      _stream = _watch();
    });
  }

  String _role = '';
  String _userName = '';
  GovernorateScope? _governorate;

  bool get isFinanceManager => _role == AppRoles.financialManager;
  bool get canEdit => _role == AppRoles.projectAccountant;

  /// هوية المستخدم ودوره للوحة: تُقرأ مرة واحدة عند بدء البث
  /// لأنها تحدد النطاق نفسه، لكن الأرصدة والقوائم بثوث مباشرة
  /// في [_watch] فتتحدث دون تحديث يدوي.
  Future<void> _resolveIdentity() async {
    String resolvedRole = '';
    String resolvedName = '';
    final User? user = FirebaseAuth.instance.currentUser;

    if (user != null) {
      try {
        final DocumentSnapshot<Map<String, dynamic>> doc =
            await FirebaseFirestore.instance
                .collection('users')
                .doc(user.uid)
                .get();
        final Map<String, dynamic> data = doc.data() ?? <String, dynamic>{};

        resolvedRole = AppRoles.normalize(data['role']?.toString());
        resolvedName = (data['name'] ?? '').toString().trim();
      } catch (_) {
        // نكمل ببيانات حساب الدخول.
      }
    }

    if (resolvedName.isEmpty) {
      resolvedName = (user?.displayName ?? '').trim();
    }

    _role = resolvedRole;
    _userName = resolvedName;

    if (!isFinanceManager) return;

    try {
      _governorate = await GovernorateScope.current();
    } catch (_) {
      _governorate = null;
    }
  }


  /// بثّ مباشر للوحة: لقطة السندات والقيود والرصيد الافتتاحي من
  /// [AccountingService.watchSnapshot]، ودور المستخدم وبيانات
  /// المحاسبين والمشاريع (للمدير المالي) بثوثًا أيضًا، فنفس
  /// الأرصدة والقوائم في أي متصفح آخر دون تحديث يدوي. تعذّر
  /// قراءة أي قائمة جانبية لا يوقف اللوحة (قيم افتراضية)، ونطاق
  /// المحافظة يبقى شرطًا صلبًا كما في التحميل الواحد.
  Stream<_DashboardData> _watch() async* {
    await _resolveIdentity();
    final GovernorateScope? governorate = _governorate;

    final Stream<AccountingSnapshot> snapshotStream =
        _service.watchSnapshot(projectId: widget.scope.projectId);

    if (!isFinanceManager) {
      yield* snapshotStream.map(
        (snapshot) => _DashboardData(
          snapshot: snapshot,
          role: _role,
          userName: _userName,
          isFinanceManager: isFinanceManager,
          canEdit: canEdit,
          accountants: const <_AccountantInfo>[],
          projects: const <_ProjectRef>[],
          deptRoleCounts: const <String, int>{},
        ),
      );
      return;
    }

    if (governorate == null) {
      yield* snapshotStream.map(
        (_) => throw StateError('تعذّر حسم نطاق المحافظة للمدير المالي.'),
      );
      return;
    }

    final Stream<(List<_AccountantInfo>, Map<String, int>)> accountantsStream =
        governorate
            .usersQuery(FirebaseFirestore.instance.collection('users'))
            .snapshots()
            .map((users) {
      final Map<String, int> counters = <String, int>{};
      final List<_AccountantInfo> list = users.docs.where((doc) {
        final Map<String, dynamic> data = doc.data();
        final normalized = AppRoles.normalize(data['role']?.toString());
        final AccountingScope accountantScope =
            AccountingScope.fromUserData(data);
        if (widget.scope.isScoped &&
            accountantScope.projectId != widget.scope.projectId) {
          return false;
        }
        counters[normalized] = (counters[normalized] ?? 0) + 1;
        return normalized == AppRoles.projectAccountant;
      }).map((doc) {
        final Map<String, dynamic> data = doc.data();
        final AccountingScope accountantScope =
            AccountingScope.fromUserData(data);

        return _AccountantInfo(
          name: (data['name'] ?? '').toString().trim(),
          username: (data['username'] ?? '').toString().trim(),
          active: data['active'] != false,
          projectId: accountantScope.projectId,
          project: accountantScope.label,
          hasProject: accountantScope.isScoped,
        );
      }).toList();
      return (list, counters);
    }).handleError((Object _) {
      return (const <_AccountantInfo>[], const <String, int>{});
    });

    final Stream<List<_ProjectRef>> projectsStream = governorate
        .projectsQuery(FirebaseFirestore.instance.collection('projects'))
        .snapshots()
        .map(
          (projSnap) => projSnap.docs
              .where(
                (d) =>
                    d.data()['isActive'] != false &&
                    (!widget.scope.isScoped || d.id == widget.scope.projectId),
              )
              .map(
                (d) => _ProjectRef(
                  id: d.id,
                  code: (d.data()['code'] ?? '').toString().trim(),
                  name: (d.data()['name'] ?? '').toString().trim(),
                ),
              )
              .toList()
            ..sort((a, b) => a.name.compareTo(b.name)),
        )
        .handleError((Object _) => const <_ProjectRef>[]);

    yield* combineLatest3<AccountingSnapshot,
            (List<_AccountantInfo>, Map<String, int>), List<_ProjectRef>>(
      snapshotStream,
      accountantsStream,
      projectsStream,
    ).map(
      (values) => _DashboardData(
        snapshot: values.$1,
        role: _role,
        userName: _userName,
        isFinanceManager: isFinanceManager,
        canEdit: canEdit,
        accountants: values.$2.$1,
        projects: values.$3,
        deptRoleCounts: values.$2.$2,
      ),
    );
  }

  Future<void> _logout() async {
    await FirebaseAuth.instance.signOut();
    if (!mounted) return;
    Navigator.of(context).pushNamedAndRemoveUntil('/', (route) => false);
  }

  Future<void> _open(Widget page) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => page),
    );

    if (!mounted) return;
    _reload();
  }

  Future<void> _openAccountants({
    String? initialRole,
    _ProjectRef? project,
    bool openAddOnStart = false,
  }) async {
    await _open(
      DepartmentUsersPage(
        title: 'مستخدمو الإدارة المالية',
        subtitle:
            'المدير المالي ينشئ محاسبًا لكل مشروع، وينشئ حسابات: '
            'المشتروات، المخازن، والحسابات والمراجعة.',
        roles: AppRoles.creatableBy(AppRoles.financialManager),
        initialRole: initialRole,
        initialProjectId: project?.id,
        initialProjectCode: project?.code,
        initialProjectName: project?.name,
        openAddOnStart: openAddOnStart,
      ),
    );
  }

  Future<void> _openVoucherForm(VoucherKind kind) async {
    final bool? saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => VoucherFormPage(
          kind: kind,
          scope: widget.scope,
        ),
      ),
    );

    if (saved == true && mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: 'الإدارة المالية',
      actions: <Widget>[
        IconButton(
          tooltip: 'تحديث',
          icon: const Icon(Icons.refresh),
          onPressed: _reload,
        ),
        IconButton(
          tooltip: 'تسجيل الخروج',
          icon: const Icon(Icons.logout),
          onPressed: _logout,
        ),
      ],
      child: StreamBuilder<_DashboardData>(
        stream: _stream,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return AppError(
              message: 'تعذر تحميل لوحة الإدارة المالية:\n${snapshot.error}',
              onRetry: _reload,
            );
          }

          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const AppLoading(
              message: 'جاري تحميل الحسابات والصندوق...',
            );
          }

          final _DashboardData data = snapshot.data!;

          final List<Voucher> vouchers = data.snapshot.vouchers;
          final List<JournalEntry> entries = data.snapshot.entries;
          final OpeningBalance opening = data.snapshot.opening;
          final List<CashMovement> movements = data.snapshot.movements;

          final double cashBalance = FinanceMath.balance(
            opening: opening,
            movements: movements,
            filter: MoneyBoxFilter.cash,
          );
          final double bankBalance = FinanceMath.balance(
            opening: opening,
            movements: movements,
            filter: MoneyBoxFilter.bank,
          );

          final DateTime now = DateTime.now();
          final List<Voucher> monthVouchers = filterVouchers(
            vouchers,
            start: startOfMonth(now),
            end: endOfMonth(now),
          );
          final double monthReceipts =
              sumVouchers(monthVouchers, VoucherKind.receipt);
          final double monthPayments =
              sumVouchers(monthVouchers, VoucherKind.payment);

          final List<Voucher> receipts =
              vouchers.where((v) => v.isReceipt).toList();
          final List<Voucher> payments =
              vouchers.where((v) => v.isPayment).toList();

          return RefreshIndicator(
            onRefresh: () async {
              _reload();
              await _stream.first;
            },
            child: AppContentFrame(
              maxWidth: 1280,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                children: <Widget>[
                  _header(data),

                  if (data.canEdit) ...<Widget>[
                    const SizedBox(height: 12),
                    _projectScopeCard(),
                  ],

                  const SizedBox(height: 16),

                  LayoutBuilder(
                    builder: (context, constraints) {
                      final double width = constraints.maxWidth > 760
                          ? (constraints.maxWidth - 30) / 4
                          : (constraints.maxWidth - 10) / 2;

                      return Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: <Widget>[
                          SizedBox(
                            width: width,
                            child: AccountingMetricCard(
                              title: 'رصيد الصندوق',
                              value: formatMoney(cashBalance, decimals: 0),
                              icon: Icons.savings_outlined,
                              color: cashBalance >= 0
                                  ? AppColors.primary
                                  : AppColors.danger,
                              subtitle: 'الصندوق النقدي',
                            ),
                          ),
                          SizedBox(
                            width: width,
                            child: AccountingMetricCard(
                              title: 'رصيد البنك',
                              value: formatMoney(bankBalance, decimals: 0),
                              icon: Icons.account_balance_outlined,
                              color: AppColors.info,
                              subtitle: 'بنك وشيكات',
                            ),
                          ),
                          SizedBox(
                            width: width,
                            child: AccountingMetricCard(
                              title: 'قبض هذا الشهر',
                              value: formatMoney(monthReceipts, decimals: 0),
                              icon: Icons.south_west,
                              color: AppColors.success,
                              subtitle: '${monthVouchers.where((v) => v.isReceipt).length} سند',
                            ),
                          ),
                          SizedBox(
                            width: width,
                            child: AccountingMetricCard(
                              title: 'صرف هذا الشهر',
                              value: formatMoney(monthPayments, decimals: 0),
                              icon: Icons.north_east,
                              color: AppColors.danger,
                              subtitle: '${monthVouchers.where((v) => v.isPayment).length} سند',
                            ),
                          ),
                        ],
                      );
                    },
                  ),

                  if (data.isFinanceManager) ...<Widget>[
                    const SizedBox(height: 20),
                    const AppSectionTitle(
                      title: 'إنشاء محاسب لكل مشروع',
                      subtitle:
                          'أنشئ محاسبًا خاصًا بكل مشروع، أو أدر حسابات '
                          'المشتروات والمخازن والحسابات والمراجعة.',
                      icon: Icons.group,
                    ),
                    AppManagementCard(
                      title: data.accountants.isEmpty
                          ? 'إنشاء محاسب للمشروع'
                          : 'المحاسبون (${data.accountants.length})',
                      subtitle: data.accountants.isEmpty
                          ? 'لا يوجد محاسب بعد. أنشئ حساب محاسب لكل مشروع '
                              'لإدارة سنداته وصندوقه وقيوده.'
                          : data.accountants
                              .map((accountant) => accountant.name.isEmpty
                                  ? accountant.username
                                  : accountant.name)
                              .join('، '),
                      icon: Icons.person_add_alt_1,
                      color: AppColors.projectAccountant,
                      onTap: () => _openAccountants(
                        initialRole: AppRoles.projectAccountant,
                      ),
                    ),
                    if (data.projects.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 8),
                      AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            const Text(
                              'تغطية المشاريع بالمحاسبين',
                              style: AppTextStyles.cardTitle,
                            ),
                            const SizedBox(height: 8),
                            for (final _ProjectRef project in data.projects) ...[
                              Builder(
                                builder: (context) {
                                  final matched = data.accountants
                                      .where((a) => a.projectId == project.id)
                                      .toList();
                                  final hasAcc = matched.isNotEmpty;
                                  final accName = hasAcc
                                      ? matched
                                          .map((a) => a.name.isEmpty
                                              ? a.username
                                              : a.name)
                                          .join('، ')
                                      : 'بدون محاسب';

                                  return Padding(
                                    padding:
                                        const EdgeInsets.symmetric(vertical: 4),
                                    child: Row(
                                      children: <Widget>[
                                        Icon(
                                          hasAcc
                                              ? Icons.check_circle_outline
                                              : Icons.person_add_outlined,
                                          size: 18,
                                          color: hasAcc
                                              ? AppColors.success
                                              : AppColors.warning,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: <Widget>[
                                              Text(
                                                project.label,
                                                style: AppTextStyles.body
                                                    .copyWith(
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                              Text(
                                                accName,
                                                style: AppTextStyles.small,
                                              ),
                                            ],
                                          ),
                                        ),
                                        TextButton.icon(
                                          onPressed: () => _openAccountants(
                                            initialRole:
                                                AppRoles.projectAccountant,
                                            project: project,
                                            openAddOnStart: true,
                                          ),
                                          icon: const Icon(Icons.add, size: 16),
                                          label: const Text('إنشاء محاسب'),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    const AppSectionTitle(
                      title: 'حسابات الإدارة المالية',
                      subtitle:
                          'المشتروات • المخازن • الحسابات والمراجعة',
                      icon: Icons.account_tree_outlined,
                    ),
                    _buildFinancialDeptAccounts(data),
                    const SizedBox(height: 8),
                    AppCard(
                      color: AppColors.info.withValues(alpha: 0.06),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          const Icon(
                            Icons.visibility_outlined,
                            color: AppColors.info,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'أنت في وضع الإشراف: تراجع السندات والصندوق '
                              'والقيود والموازنات وتدير حسابات المشاريع والإدارة المالية.',
                              style: AppTextStyles.bodySecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  if (data.canEdit) ...<Widget>[
                    const SizedBox(height: 20),
                    const AppSectionTitle(
                      title: 'إجراءات سريعة',
                      icon: Icons.bolt_outlined,
                    ),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: AppButton(
                            text: 'سند قبض',
                            icon: Icons.south_west,
                            onPressed: () =>
                                _openVoucherForm(VoucherKind.receipt),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: AppButton(
                            text: 'سند صرف',
                            icon: Icons.north_east,
                            onPressed: () =>
                                _openVoucherForm(VoucherKind.payment),
                          ),
                        ),
                      ],
                    ),
                  ],

                  const SizedBox(height: 20),

                  const AppSectionTitle(
                    title: 'العمليات المحاسبية',
                    subtitle: 'كل ما هو مسؤول عنه المحاسب في الوحدة',
                    icon: Icons.account_balance_wallet_outlined,
                  ),

                  LayoutBuilder(
                    builder: (context, constraints) {
                      final double width = constraints.maxWidth > 760
                          ? (constraints.maxWidth - 30) / 3
                          : (constraints.maxWidth - 10) / 2;

                      final List<Widget> cards = <Widget>[
                        AppManagementCard(
                          title: VoucherKind.receipt.plural,
                          subtitle:
                              '${receipts.length} سند — ${formatMoney(sumVouchers(receipts, VoucherKind.receipt), decimals: 0)} ريال',
                          icon: Icons.south_west,
                          color: AppColors.success,
                          onTap: () => _open(
                            VouchersPage(
                              kind: VoucherKind.receipt,
                              canEdit: data.canEdit,
                              scope: widget.scope,
                            ),
                          ),
                        ),
                        AppManagementCard(
                          title: VoucherKind.payment.plural,
                          subtitle:
                              '${payments.length} سند — ${formatMoney(sumVouchers(payments, VoucherKind.payment), decimals: 0)} ريال',
                          icon: Icons.north_east,
                          color: AppColors.danger,
                          onTap: () => _open(
                            VouchersPage(
                              kind: VoucherKind.payment,
                              canEdit: data.canEdit,
                              scope: widget.scope,
                            ),
                          ),
                        ),
                        AppManagementCard(
                          title: 'الصندوق',
                          subtitle:
                              'الرصيد ${formatMoney(cashBalance, decimals: 0)} ريال',
                          icon: Icons.account_balance_wallet,
                          color: AppColors.primary,
                          onTap: () => _open(
                            CashBoxPage(
                              canEdit: data.canEdit,
                              scope: widget.scope,
                            ),
                          ),
                        ),
                        AppManagementCard(
                          title: 'القيود اليومية',
                          subtitle:
                              '${entries.length} قيد — تشمل قيود السندات',
                          icon: Icons.menu_book_outlined,
                          color: AppColors.primaryDark,
                          onTap: () => _open(
                            JournalEntriesPage(
                              canEdit: data.canEdit,
                              scope: widget.scope,
                            ),
                          ),
                        ),
                        if (data.isFinanceManager || widget.scope.isScoped) ...<Widget>[
                          AppManagementCard(
                            title: 'ميزانية المشاريع',
                            subtitle:
                                'أصول وخصوم وإيرادات ومصروفات المشروع، '
                                'وما يشمله كل قسم',
                            icon: Icons.pie_chart_outline,
                            color: AppColors.financialManager,
                            onTap: () => _open(
                              ProjectBudgetPage(
                                scope: widget.scope,
                                canViewAllProjects: data.isFinanceManager,
                              ),
                            ),
                          ),
                          AppManagementCard(
                            title: 'الموازنة التخطيطية للمشروع',
                            subtitle:
                                'الموازنة التقديرية للمشروع ومقارنتها '
                                'بالمنصرف الفعلي',
                            icon: Icons.assignment_outlined,
                            color: AppColors.qualityCostManager,
                            onTap: () => _open(
                              ProjectPlanningBudgetPage(
                                fixedProjectId: widget.scope.isScoped
                                    ? widget.scope.projectId
                                    : null,
                                readOnly: !data.isFinanceManager,
                              ),
                            ),
                          ),
                        ],
                        AppManagementCard(
                          title: 'التقارير المالية',
                          subtitle: 'ملخص الفترة والحركة حسب المشروع والميزان',
                          icon: Icons.bar_chart,
                          color: AppColors.info,
                          onTap: () => _open(
                            AccountingReportsPage(
                              scope: widget.scope,
                              canViewAllProjects: data.isFinanceManager,
                            ),
                          ),
                        ),
                        AppManagementCard(
                          title: 'دليل الحسابات',
                          subtitle:
                              '${financeChartOfAccounts.length} حسابًا معتمدًا',
                          icon: Icons.account_tree_outlined,
                          color: AppColors.warning,
                          onTap: () => _open(const ChartOfAccountsPage()),
                        ),
                      ];

                      return Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: cards
                            .map(
                              (card) => SizedBox(width: width, child: card),
                            )
                            .toList(),
                      );
                    },
                  ),

                  const SizedBox(height: 20),

                  AppSectionTitle(
                    title: 'آخر السندات',
                    subtitle: vouchers.isEmpty
                        ? 'لم تُسجَّل سندات بعد'
                        : 'أحدث ${vouchers.length < 5 ? vouchers.length : 5} سند',
                    icon: Icons.history,
                  ),

                  if (vouchers.isEmpty)
                    AppCard(
                      child: AccountingEmptyState(
                        title: 'لا توجد سندات بعد',
                        message: data.isFinanceManager
                            ? 'أنشئ حساب المحاسب وحدد له مشروعه ليبدأ '
                                'بتسجيل سندات القبض والصرف.'
                            : 'ابدأ بتسجيل سند قبض أو صرف؛ سيُرحَّل تلقائيًا '
                                'إلى القيود اليومية.',
                        icon: Icons.receipt_long_outlined,
                        actionText: data.canEdit ? 'سند قبض جديد' : null,
                        onAction: data.canEdit
                            ? () => _openVoucherForm(VoucherKind.receipt)
                            : null,
                      ),
                    )
                  else
                    for (final Voucher voucher in vouchers.take(5))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: AppCard(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          onTap: () => _open(
                            VouchersPage(
                              kind: voucher.kind,
                              canEdit: data.canEdit,
                              scope: widget.scope,
                            ),
                          ),
                          child: Row(
                            children: <Widget>[
                              Icon(
                                voucherKindIcon(voucher.kind),
                                color: voucherKindColor(voucher.kind),
                                size: 20,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      '${voucher.number} — ${voucher.partyName}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTextStyles.body.copyWith(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 13,
                                      ),
                                    ),
                                    Text(
                                      '${formatDate(voucher.date)}  •  '
                                      '${voucher.method.shortLabel}',
                                      style: AppTextStyles.small,
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                formatMoney(voucher.amount, decimals: 0),
                                style: AppTextStyles.cardTitle.copyWith(
                                  fontSize: 14,
                                  color: voucherKindColor(voucher.kind),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildFinancialDeptAccounts(_DashboardData data) {
    final int purchasingCount =
        data.deptRoleCounts[AppRoles.centralPurchasing] ?? 0;
    final int warehousesCount = data.deptRoleCounts[AppRoles.warehouses] ?? 0;
    final int auditCount = data.deptRoleCounts[AppRoles.accountsAudit] ?? 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _deptAccountCard(
          title: 'المشتروات',
          subtitle: 'أوامر الشراء المركزية وطلبات الاحتياج ($purchasingCount حساب)',
          icon: Icons.shopping_cart_outlined,
          color: AppColors.centralPurchasing,
          onOpenWorkspace: () => _open(const CentralPurchasingPage()),
          onManageUser: () => _openAccountants(
            initialRole: AppRoles.centralPurchasing,
          ),
        ),
        const SizedBox(height: 8),
        _deptAccountCard(
          title: 'المخازن',
          subtitle: 'أرصدة المخازن والوارد والمنصرف للمشاريع ($warehousesCount حساب)',
          icon: Icons.warehouse_outlined,
          color: AppColors.warehouses,
          onOpenWorkspace: () => _open(const WarehousesPage()),
          onManageUser: () => _openAccountants(
            initialRole: AppRoles.warehouses,
          ),
        ),
        const SizedBox(height: 8),
        _deptAccountCard(
          title: 'الحسابات والمراجعة',
          subtitle: 'مراجعة وتدقيق السندات والقيود والموازنات ($auditCount حساب)',
          icon: Icons.fact_check_outlined,
          color: AppColors.accountsAudit,
          onOpenWorkspace: () => _open(const AccountsAuditPage()),
          onManageUser: () => _openAccountants(
            initialRole: AppRoles.accountsAudit,
          ),
        ),
      ],
    );
  }

  Widget _deptAccountCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    required VoidCallback onOpenWorkspace,
    required VoidCallback onManageUser,
  }) {
    return AppCard(
      child: Row(
        children: <Widget>[
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: AppTextStyles.cardTitle),
                const SizedBox(height: 2),
                Text(subtitle, style: AppTextStyles.small),
              ],
            ),
          ),
          TextButton(
            onPressed: onManageUser,
            child: const Text('الحساب'),
          ),
          FilledButton(
            onPressed: onOpenWorkspace,
            child: const Text('فتح'),
          ),
        ],
      ),
    );
  }

  /// بطاقة «مشروع المحاسب»: توضح حدود البيانات المعروضة.
  Widget _projectScopeCard() {
    final bool scoped = widget.scope.isScoped;

    return AppCard(
      color: (scoped ? AppColors.info : AppColors.warning)
          .withValues(alpha: 0.06),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            scoped ? Icons.apartment_outlined : Icons.apartment,
            color: scoped ? AppColors.info : AppColors.warning,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  scoped
                      ? 'مشروعك: ${widget.scope.label}'
                      : 'لم تُربط بمشروع بعد',
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  scoped
                      ? 'كل ما تسجّله من سندات وقيود وصندوق يخصّ هذا '
                          'المشروع فقط، ولا يظهر لك غيره. وميزانية '
                          'المشاريع تُعرض لمشروعك وحده.'
                      : 'تُعرض لك حركة الوحدة، لكن ميزانية المشاريع '
                          'مخصّصة لمشروع المحاسب المربوط فقط. اطلب من '
                          'المدير المالي ربطك بمشروع لتظهر لك ميزانيته '
                          'ولا تصل إلى ميزانية مشروع آخر.',
                  style: AppTextStyles.bodySecondary,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _header(_DashboardData data) {
    final String title = data.isFinanceManager
        ? 'لوحة المدير المالي'
        : data.canEdit
            ? 'لوحة المحاسب'
            : 'الإدارة المالية';

    final String subtitle = data.isFinanceManager
        ? 'تنشئ المحاسب وتحدد له مشروعه، وتتابع أعماله: السندات '
            'والصندوق والقيود والتقارير — عرض واعتماد.'
        : data.canEdit
            ? 'مسؤول عن كل أعمال المشروع: سندات القبض والصرف، الصندوق، '
                'والقيود اليومية.'
            : 'عرض حركة الوحدة المالية: السندات والصندوق والقيود.';
    final Color roleColor = data.isFinanceManager
        ? AppColors.financialManager
        : AppColors.projectAccountant;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        AppDashboardHero(
          eyebrow: 'الإدارة المالية',
          title: title,
          subtitle: subtitle,
          icon: Icons.account_balance_rounded,
          badgeText: AppRoles.label(data.role),
          badgeIcon: Icons.badge_outlined,
          badgeColor: roleColor,
        ),
        const SizedBox(height: 12),
        AppCard(
          color: AppColors.primary.withValues(alpha: 0.045),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.person_outline,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      data.userName.isEmpty
                          ? 'مرحبًا بك'
                          : 'مرحبًا ${data.userName}',
                      style: AppTextStyles.cardTitle,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      data.isFinanceManager
                          ? 'المحاسب هو من يُدخل السندات والقيود، وأنت تراجع '
                              'وتتابع.'
                          : 'كل سند تحفظه يُرحَّل تلقائيًا إلى قيد يومية '
                              'متوازن.',
                      style: AppTextStyles.bodySecondary,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

}

// ============================================================
// بيانات اللوحة
// ============================================================

class _DashboardData {
  const _DashboardData({
    required this.snapshot,
    required this.role,
    required this.userName,
    required this.isFinanceManager,
    required this.canEdit,
    required this.accountants,
    this.projects = const <_ProjectRef>[],
    this.deptRoleCounts = const <String, int>{},
  });

  final AccountingSnapshot snapshot;
  final String role;
  final String userName;
  final bool isFinanceManager;
  final bool canEdit;
  final List<_AccountantInfo> accountants;
  final List<_ProjectRef> projects;
  final Map<String, int> deptRoleCounts;
}

class _ProjectRef {
  const _ProjectRef({
    required this.id,
    required this.code,
    required this.name,
  });

  final String id;
  final String code;
  final String name;

  String get label {
    if (code.isNotEmpty && name.isNotEmpty) return '$code — $name';
    if (name.isNotEmpty) return name;
    if (code.isNotEmpty) return code;
    return id;
  }
}

class _AccountantInfo {
  const _AccountantInfo({
    required this.name,
    required this.username,
    required this.active,
    this.projectId = '',
    this.project = '',
    this.hasProject = false,
  });

  final String name;
  final String username;
  final bool active;

  final String projectId;

  /// اسم مشروع المحاسب («كل مشاريع الوحدة» إن لم يُربط).
  final String project;
  final bool hasProject;
}
