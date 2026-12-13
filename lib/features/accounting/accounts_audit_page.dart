import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/services/project_access.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/widgets/app_widgets.dart';
import 'accounting_format.dart';
import 'accounting_models.dart';
import 'accounting_reports_page.dart';
import 'accounting_service.dart';
import 'project_budget_page.dart';
import 'project_planning_budget_page.dart';

// =============================================================
// الحسابات والمراجعة — تدقيق السندات والقيود والموازنات
// =============================================================

class AccountsAuditPage extends StatefulWidget {
  const AccountsAuditPage({
    super.key,
    this.isHome = false,
  });

  final bool isHome;

  @override
  State<AccountsAuditPage> createState() => _AccountsAuditPageState();
}

class _AccountsAuditPageState extends State<AccountsAuditPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final AccountingService _service = AccountingService();
  ProjectAccess _access = ProjectAccess.pending;
  Future<AccountingSnapshot>? _summaryFuture;

  @override
  void initState() {
    super.initState();
    _loadAccess();
  }

  Future<void> _loadAccess() async {
    final access = await ProjectAccess.resolve();
    if (!mounted) return;
    setState(() {
      _access = access;
      if (access.isResolved && access.scope.isValid) {
        _summaryFuture = _loadScopedSnapshot(access);
      }
    });
  }

  Future<AccountingSnapshot> _loadScopedSnapshot(ProjectAccess access) async {
    if (access.unrestricted) return _service.loadSnapshot();

    final List<AccountingSnapshot> parts = await Future.wait(
      access.projectIds.map(
        (projectId) => _service.loadSnapshot(projectId: projectId),
      ),
    );
    final List<Voucher> vouchers = <Voucher>[
      for (final part in parts) ...part.vouchers,
    ];
    final List<JournalEntry> entries = <JournalEntry>[
      for (final part in parts) ...part.entries,
    ];
    final OpeningBalance opening = OpeningBalance(
      cash: parts.fold<double>(0, (sum, part) => sum + part.opening.cash),
      bank: parts.fold<double>(0, (sum, part) => sum + part.opening.bank),
    );
    return AccountingSnapshot(
      vouchers: vouchers,
      entries: entries,
      opening: opening,
      movements: buildCashMovements(vouchers: vouchers, entries: entries),
    );
  }

  String _auditFilter = 'all';
  bool _saving = false;

  static const Map<String, String> _auditLabels = <String, String>{
    'pending': 'بانتظار المراجعة',
    'reviewed': 'تم التدقيق',
    'flagged': 'ملاحظة مراجعة',
  };

  String _text(dynamic v, {String fallback = ''}) {
    final s = (v ?? '').toString().trim();
    return s.isEmpty ? fallback : s;
  }

  Color _auditColor(String status) {
    switch (status) {
      case 'reviewed':
        return AppColors.success;
      case 'flagged':
        return AppColors.danger;
      case 'pending':
      default:
        return AppColors.warning;
    }
  }

  Future<void> _logout() async {
    await FirebaseAuth.instance.signOut();
    if (!mounted) return;
    Navigator.of(context).pushNamedAndRemoveUntil('/', (route) => false);
  }

  Future<void> _reviewDoc({
    required String collection,
    required String docId,
    required String title,
    required String status,
    String existingNote = '',
  }) async {
    final DocumentSnapshot<Map<String, dynamic>> existing =
        await _firestore.collection(collection).doc(docId).get();
    if (!_access.allowsRecord(
      existing.data()?['projectId']?.toString(),
      existing.data()?['governorateId']?.toString(),
    )) {
      AppWidgets.showError(context, 'السجل خارج نطاق محافظتك.');
      return;
    }
    final noteCtrl = TextEditingController(text: existingNote);
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('${_auditLabels[status] ?? status} — $title'),
        content: AppTextField(
          controller: noteCtrl,
          label: 'ملاحظة المراجع',
          maxLines: 3,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('حفظ المراجعة'),
          ),
        ],
      ),
    );

    if (ok != true) {
      noteCtrl.dispose();
      return;
    }

    setState(() => _saving = true);
    try {
      await _firestore.collection(collection).doc(docId).set(
        <String, dynamic>{
          'auditStatus': status,
          'auditNote': noteCtrl.text.trim(),
          'auditedBy': _auth.currentUser?.uid ?? '',
          'auditedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
      if (!mounted) return;
      AppWidgets.showSuccess(context, 'تم تسجيل نتيجة المراجعة.');
    } catch (e) {
      if (!mounted) return;
      AppWidgets.showError(context, 'تعذر حفظ المراجعة:\n$e');
    } finally {
      noteCtrl.dispose();
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_access.isResolved) {
      return AppScaffold(
        title: 'الحسابات والمراجعة',
        showBackButton: !widget.isHome,
        child: const AppLoading(message: 'جاري التحقق من نطاق المحافظة...'),
      );
    }
    if (!_access.scope.isValid) {
      return AppScaffold(
        title: 'الحسابات والمراجعة',
        showBackButton: !widget.isHome,
        child: const AppError(message: 'تعذر التحقق من محافظة الحساب.'),
      );
    }
    return DefaultTabController(
      length: 2,
      child: AppScaffold(
        title: 'الحسابات والمراجعة',
        showBackButton: !widget.isHome,
        actions: [
          IconButton(
            tooltip: 'ميزانية المشاريع الفعلية',
            icon: const Icon(Icons.pie_chart_outline),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => ProjectBudgetPage(
                  canViewAllProjects: true,
                  access: _access,
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'الموازنة التخطيطية للمشروع',
            icon: const Icon(Icons.assignment_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => ProjectPlanningBudgetPage(
                  readOnly: true,
                  access: _access,
                  projectIds: _access.projectIds.toList(growable: false),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'التقارير المالية',
            icon: const Icon(Icons.bar_chart),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => AccountingReportsPage(
                  canViewAllProjects: true,
                  access: _access,
                ),
              ),
            ),
          ),
          if (widget.isHome)
            IconButton(
              tooltip: 'تسجيل الخروج',
              icon: const Icon(Icons.logout),
              onPressed: _logout,
            ),
        ],
        child: AppPage(
          scrollable: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AppPageHeader(
                title: 'الحسابات والمراجعة',
                subtitle:
                    'مراجعة وتدقيق السندات والقيود اليومية وموازنات المشاريع واعتمادها.',
                icon: Icons.fact_check_outlined,
              ),
              FutureBuilder<AccountingSnapshot>(
                future: _summaryFuture,
                builder: (context, snap) {
                  if (!snap.hasData) return const SizedBox.shrink();
                  final s = snap.data!;
                  final cash = FinanceMath.balance(
                    opening: s.opening,
                    movements: s.movements,
                    filter: MoneyBoxFilter.cash,
                  );
                  final bank = FinanceMath.balance(
                    opening: s.opening,
                    movements: s.movements,
                    filter: MoneyBoxFilter.bank,
                  );
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: AppCard(
                      color: AppColors.accountsAudit.withValues(alpha: 0.06),
                      child: Row(
                        children: [
                          Expanded(
                            child: AppInfoRow(
                              label: 'رصيد الصندوق',
                              value: formatMoney(cash, decimals: 0),
                              icon: Icons.savings_outlined,
                            ),
                          ),
                          Expanded(
                            child: AppInfoRow(
                              label: 'رصيد البنك',
                              value: formatMoney(bank, decimals: 0),
                              icon: Icons.account_balance_outlined,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    ChoiceChip(
                      label: const Text('الكل'),
                      selected: _auditFilter == 'all',
                      onSelected: (_) => setState(() => _auditFilter = 'all'),
                    ),
                    const SizedBox(width: 6),
                    for (final e in _auditLabels.entries) ...[
                      ChoiceChip(
                        label: Text(e.value),
                        selected: _auditFilter == e.key,
                        onSelected: (_) =>
                            setState(() => _auditFilter = e.key),
                      ),
                      const SizedBox(width: 6),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 8),
              const TabBar(
                tabs: [
                  Tab(text: 'مراجعة السندات'),
                  Tab(text: 'مراجعة القيود اليومية'),
                ],
              ),
              const SizedBox(height: 8),
              Expanded(
                child: TabBarView(
                  children: [
                    _buildVouchersAuditList(),
                    _buildEntriesAuditList(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildVouchersAuditList() {
    return StreamBuilder<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
      stream: _access.recordsStream(_firestore.collection('vouchers')),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const AppLoading(message: 'جاري تحميل السندات...');
        }
        if (snap.hasError) {
          return AppError(message: 'تعذر التحميل:\n${snap.error}');
        }

        final docs = (snap.data ??
                <QueryDocumentSnapshot<Map<String, dynamic>>>[])
            .where((doc) {
          final st = _text(doc.data()['auditStatus'], fallback: 'pending');
          return _auditFilter == 'all' || st == _auditFilter;
        }).toList();

        if (docs.isEmpty) {
          return const AppEmpty(
            message: 'لا توجد سندات مطابقة لحالة المراجعة.',
            icon: Icons.receipt_long_outlined,
          );
        }

        return ListView.separated(
          padding: const EdgeInsets.only(bottom: 24),
          itemCount: docs.length,
          separatorBuilder: (_, __) => AppSpacing.verticalSm,
          itemBuilder: (context, index) {
            final doc = docs[index];
            final d = doc.data();
            final status = _text(d['auditStatus'], fallback: 'pending');
            final number = _text(d['number'], fallback: doc.id);
            final kindLabel = _text(d['kind']) == 'receipt' ? 'قبض' : 'صرف';
            final amount =
                (d['amount'] is num) ? (d['amount'] as num).toDouble() : 0.0;

            return AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'سند $kindLabel — $number',
                          style: AppTextStyles.cardTitle,
                        ),
                      ),
                      AppStatusBadge(
                        text: _auditLabels[status] ?? status,
                        color: _auditColor(status),
                      ),
                    ],
                  ),
                  const Divider(height: 14),
                  AppInfoRow(
                    label: 'الطرف / المشروع',
                    value:
                        '${_text(d['partyName'], fallback: '—')} • ${_text(d['projectName'], fallback: 'عام')}',
                    icon: Icons.person_outline,
                  ),
                  AppSpacing.verticalXs,
                  AppInfoRow(
                    label: 'المبلغ',
                    value: formatMoney(amount, decimals: 0),
                    icon: Icons.payments_outlined,
                  ),
                  if (_text(d['auditNote']).isNotEmpty) ...[
                    AppSpacing.verticalXs,
                    Text('ملاحظة المراجع: ${_text(d['auditNote'])}',
                        style: AppTextStyles.small),
                  ],
                  AppSpacing.verticalSm,
                  Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _saving
                            ? null
                            : () => _reviewDoc(
                                  collection: 'vouchers',
                                  docId: doc.id,
                                  title: number,
                                  status: 'reviewed',
                                  existingNote: _text(d['auditNote']),
                                ),
                        icon: const Icon(Icons.verified_outlined,
                            size: 16, color: AppColors.success),
                        label: const Text('تم التدقيق'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _saving
                            ? null
                            : () => _reviewDoc(
                                  collection: 'vouchers',
                                  docId: doc.id,
                                  title: number,
                                  status: 'flagged',
                                  existingNote: _text(d['auditNote']),
                                ),
                        icon: const Icon(Icons.flag_outlined,
                            size: 16, color: AppColors.danger),
                        label: const Text('تسجيل ملاحظة'),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildEntriesAuditList() {
    return StreamBuilder<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
      stream: _access.recordsStream(_firestore.collection('journal_entries')),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const AppLoading(message: 'جاري تحميل القيود...');
        }
        if (snap.hasError) {
          return AppError(message: 'تعذر التحميل:\n${snap.error}');
        }

        final docs = (snap.data ??
                <QueryDocumentSnapshot<Map<String, dynamic>>>[])
            .where((doc) {
          final st = _text(doc.data()['auditStatus'], fallback: 'pending');
          return _auditFilter == 'all' || st == _auditFilter;
        }).toList();

        if (docs.isEmpty) {
          return const AppEmpty(
            message: 'لا توجد قيود مطابقة لحالة المراجعة.',
            icon: Icons.menu_book_outlined,
          );
        }

        return ListView.separated(
          padding: const EdgeInsets.only(bottom: 24),
          itemCount: docs.length,
          separatorBuilder: (_, __) => AppSpacing.verticalSm,
          itemBuilder: (context, index) {
            final doc = docs[index];
            final d = doc.data();
            final status = _text(d['auditStatus'], fallback: 'pending');
            final number = _text(d['number'], fallback: doc.id);
            final entry = JournalEntry.fromMap(doc.id, d);

            return AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          number,
                          style: AppTextStyles.cardTitle,
                        ),
                      ),
                      AppStatusBadge(
                        text: entry.isBalanced ? 'متوازن' : 'غير متوازن',
                        color: entry.isBalanced
                            ? AppColors.info
                            : AppColors.danger,
                      ),
                      const SizedBox(width: 6),
                      AppStatusBadge(
                        text: _auditLabels[status] ?? status,
                        color: _auditColor(status),
                      ),
                    ],
                  ),
                  const Divider(height: 14),
                  AppInfoRow(
                    label: 'البيان',
                    value: entry.description.isEmpty ? '—' : entry.description,
                    icon: Icons.notes_outlined,
                  ),
                  AppSpacing.verticalXs,
                  AppInfoRow(
                    label: 'إجمالي المدين / الدائن',
                    value:
                        '${formatMoney(entry.totalDebit, decimals: 0)} / ${formatMoney(entry.totalCredit, decimals: 0)}',
                    icon: Icons.balance_outlined,
                  ),
                  if (_text(d['auditNote']).isNotEmpty) ...[
                    AppSpacing.verticalXs,
                    Text('ملاحظة المراجع: ${_text(d['auditNote'])}',
                        style: AppTextStyles.small),
                  ],
                  AppSpacing.verticalSm,
                  Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _saving
                            ? null
                            : () => _reviewDoc(
                                  collection: 'journal_entries',
                                  docId: doc.id,
                                  title: number,
                                  status: 'reviewed',
                                  existingNote: _text(d['auditNote']),
                                ),
                        icon: const Icon(Icons.verified_outlined,
                            size: 16, color: AppColors.success),
                        label: const Text('تم التدقيق'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _saving
                            ? null
                            : () => _reviewDoc(
                                  collection: 'journal_entries',
                                  docId: doc.id,
                                  title: number,
                                  status: 'flagged',
                                  existingNote: _text(d['auditNote']),
                                ),
                        icon: const Icon(Icons.flag_outlined,
                            size: 16, color: AppColors.danger),
                        label: const Text('تسجيل ملاحظة'),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
