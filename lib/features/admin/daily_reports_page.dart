import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../core/services/project_access.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/admin_daily_summary.dart';
import '../../core/utils/costs.dart';
import '../../core/utils/project_execution_progress.dart';
import '../../core/utils/stream_combine.dart';
import '../../core/widgets/app_widgets.dart';
import '../../core/widgets/supervisor_cost_report_card.dart';
import '../assignment/daily_report_output_page.dart';
import 'admin_totals_report_page.dart';
import 'management_report_preview_page.dart';

// =============================================================
// تقارير يومية — المشرف الرئيسي
// =============================================================
// تحتوي هذه الصفحة على تقارير المشرف الرئيسي:
//   1) كم صرف المشروع
//   2) كم أنجز المشروع
//   3) تقرير «كم صرف» المستقل بنموذج التقرير اليومي
//   4) تقرير «كم أنجز» المستقل بنموذج التقرير اليومي
// =============================================================

class DailyReportsPage extends StatelessWidget {
  const DailyReportsPage({
    super.key,
    this.projectIds = const <String>[],
    this.showSupervisorCosts = false,
    this.cumulative = false,
  });

  final List<String> projectIds;
  final bool showSupervisorCosts;
  final bool cumulative;

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: cumulative ? 'التقرير التراكمي' : 'تقارير يومية',
      showBackButton: true,
      child: AppPage(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppPageHeader(
              title: cumulative ? 'التقرير التراكمي' : 'تقارير يومية',
              subtitle: cumulative
                  ? 'اختر تقرير الصرف أو الإنجاز لعرض حركة كل الفترات وإجمالي كل مشروع.'
                  : 'اختر التقرير لمتابعة الصرف اليومي والإجمالي أو نسبة الإنجاز الفعلي لكل مشروع.',
              icon: Icons.assessment_outlined,
            ),
            if (showSupervisorCosts) ...[
              AppSpacing.verticalLg,
              _SupervisorLiveCosts(projectIds: projectIds),
            ],
            AppSpacing.verticalLg,
            // تقريران مستقلان: لكل واحد صفحته وPDF الخاص به.
            AppResponsiveGrid(
              minItemWidth: 260,
              spacing: 12,
              children: <Widget>[
                _ReportChoiceCard(
                  title: 'تقرير كم صرف',
                  subtitle:
                      'بنموذج التقرير اليومي: حركة الصرف اليومي والرصيد '
                      'التراكمي والمقارنة بالمخطط، والأقسام الستة ومصادر '
                      'الصرف، مع معاينة وطباعة PDF',
                  icon: Icons.payments_outlined,
                  color: AppColors.danger,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => AdminTotalsReportPage(
                        projectIds: projectIds,
                        kind: AdminTotalsReportKind.spend,
                      ),
                    ),
                  ),
                ),
                _ReportChoiceCard(
                  title: 'تقرير كم أنجز',
                  subtitle:
                      'بنموذج التقرير اليومي: الكميات المنفذة ونسب الإنجاز '
                      'لكل بند ومشروع، والأعمال المنفذة والعمالة والمعدات '
                      'والمواد، مع معاينة وطباعة PDF',
                  icon: Icons.trending_up_outlined,
                  color: AppColors.success,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => AdminTotalsReportPage(
                        projectIds: projectIds,
                        kind: AdminTotalsReportKind.progress,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            AppSpacing.verticalLg,
            if (!cumulative) ...[
              _ReportChoiceCard(
                title: 'إخراج التقارير المحفوظة',
                subtitle: 'عرض التقرير اليومي بصيغة منظمة تشمل الأعمال والعمالة والمعدات والمواد والصور',
                icon: Icons.print_outlined,
                color: AppColors.success,
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => DailyReportArchivePage(projectIds: projectIds),
                  ),
                ),
              ),
              AppSpacing.verticalMd,
            ],
            Row(
              children: [
                Expanded(
                  child: _ReportChoiceCard(
                    title: 'كم صرف المشروع',
                    subtitle:
                        'مصروفات البنود، التكاليف المحملة، سندات الصرف، والديزل والصيانة',
                    icon: Icons.payments_outlined,
                    color: AppColors.danger,
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ProjectSpentReportPage(
                          projectIds: projectIds,
                          initialAllPeriods: cumulative,
                        ),
                      ),
                    ),
                  ),
                ),
                AppSpacing.horizontalMd,
                Expanded(
                  child: _ReportChoiceCard(
                    title: 'كم أنجز المشروع',
                    subtitle:
                        'الكميات المنفذة يوميًا وإجمالي الإنجاز التعاقدي لكل بند ومشروع',
                    icon: Icons.trending_up_outlined,
                    color: AppColors.success,
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ProjectProgressReportPage(
                          projectIds: projectIds,
                          initialAllPeriods: cumulative,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// ملخص مباشر للمشاريع المسندة، دون الحاجة إلى إنشاء تقرير موقع يدويًا.
class _SupervisorLiveCosts extends StatelessWidget {
  const _SupervisorLiveCosts({required this.projectIds});

  final List<String> projectIds;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ProjectAccess>(
      future: ProjectAccess.resolve(userProjectIds: projectIds),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Text('تعذر التحقق من المشاريع المسندة.');
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final access = snapshot.data!;
        if (!access.isResolved || !access.scope.isValid) {
          return const Text('تعذر التحقق من نطاق المحافظة والإسناد.');
        }
        final requested = projectIds
            .map((id) => id.trim())
            .where((id) => id.isNotEmpty)
            .toSet();
        if (!access.unrestricted && !access.projectIds.containsAll(requested)) {
          return const Text('أحد المشاريع خارج نطاق المحافظة أو الإسناد.');
        }
        final ids = requested.isNotEmpty
            ? requested
            : (access.unrestricted ? const <String>{} : access.projectIds);
        return _buildProjects(ids);
      },
    );
  }

  Widget _buildProjects(Set<String> ids) {
    if (ids.isEmpty) {
      return const Text('لا توجد مشاريع مسندة لعرض تقرير تكاليفها.');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('تقرير التكاليف المباشر', style: AppTextStyles.cardTitle),
        const Text('يتحدث تلقائيًا عند حفظ تكاليف البنود، دون إنشاء تقرير موقع.'),
        for (final id in ids) ...[
          AppSpacing.verticalMd,
          StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: FirebaseFirestore.instance.collection('projects').doc(id).snapshots(),
            builder: (context, snapshot) {
              if (snapshot.hasError) return const Text('تعذر تحميل بيانات المشروع.');
              if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
              if (!snapshot.data!.exists) return const Text('المشروع المسند غير موجود.');
              final name = (snapshot.data!.data()?['name'] ?? '').toString().trim();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(name.isEmpty ? 'مشروع بدون اسم' : name, style: AppTextStyles.cardTitle),
                  AppSpacing.verticalXs,
                  SupervisorCostReportCard(projectId: id, periodLabel: 'كل الفترات'),
                ],
              );
            },
          ),
        ],
      ],
    );
  }
}

class _ReportChoiceCard extends StatelessWidget {
  const _ReportChoiceCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(icon, size: 30, color: color),
          ),
          AppSpacing.verticalMd,
          Text(
            title,
            textAlign: TextAlign.center,
            style: AppTextStyles.cardTitle,
          ),
          AppSpacing.verticalXs,
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: AppTextStyles.bodySecondary,
          ),
        ],
      ),
    );
  }
}

enum _ReportRange {
  today('اليوم'),
  week('آخر 7 أيام'),
  month('هذا الشهر'),
  all('كل الفترات');

  const _ReportRange(this.label);
  final String label;
}

DateTime? _rangeStart(_ReportRange range) {
  final now = DateTime.now();
  switch (range) {
    case _ReportRange.today:
      return DateTime(now.year, now.month, now.day);
    case _ReportRange.week:
      return DateTime(now.year, now.month, now.day)
          .subtract(const Duration(days: 6));
    case _ReportRange.month:
      return DateTime(now.year, now.month, 1);
    case _ReportRange.all:
      return null;
  }
}

DateTime? _readTimestamp(dynamic v) {
  if (v is Timestamp) return v.toDate();
  if (v is DateTime) return v;
  if (v is String) return DateTime.tryParse(v);
  return null;
}

bool _inRange(dynamic ts, DateTime? start) {
  if (start == null) return true;
  final date = _readTimestamp(ts);
  if (date == null) return false;
  return !date.isBefore(start);
}

// =============================================================
// 1) كم صرف المشروع
// =============================================================

class ProjectSpentReportPage extends StatefulWidget {
  const ProjectSpentReportPage({
    super.key,
    this.projectIds = const <String>[],
    this.initialAllPeriods = false,
  });

  final List<String> projectIds;
  final bool initialAllPeriods;

  @override
  State<ProjectSpentReportPage> createState() => _ProjectSpentReportPageState();
}

class _ProjectSpentReportPageState extends State<ProjectSpentReportPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  _ReportRange _range = _ReportRange.today;
  String _projectFilter = 'all';
  late final Future<ProjectAccess> _accessFuture;
  late Stream<_SpentSnapshot> _stream;
  late final Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
      _itemsStream;
  late final Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
      _changesStream;

  @override
  void initState() {
    super.initState();
    if (widget.initialAllPeriods) _range = _ReportRange.all;
    _accessFuture = ProjectAccess.resolve(userProjectIds: widget.projectIds);
    _itemsStream = _scopedStream('items');
    _changesStream = _scopedStream('item_cost_changes');
    _stream = _watch();
  }

  void _reload() {
    setState(() {
      _stream = _watch();
    });
  }

  Set<String>? _authorizedProjectIds(ProjectAccess access) {
    if (!access.isResolved || !access.scope.isValid) {
      throw StateError('تعذر التحقق من نطاق المحافظة والتعيين.');
    }
    final requested = widget.projectIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet();
    if (!access.unrestricted && !access.projectIds.containsAll(requested)) {
      throw StateError('أحد المشاريع خارج نطاق المحافظة أو الإسناد.');
    }
    if (requested.isNotEmpty) return requested;
    return access.unrestricted ? null : access.projectIds;
  }

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _withinProjectScope(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> documents,
    Set<String>? projectIds,
  ) {
    if (projectIds == null) return documents;
    return documents.where((doc) {
      final id = (doc.data()['projectId'] ?? '').toString().trim();
      return id.isNotEmpty && projectIds.contains(id);
    }).toList(growable: false);
  }

  Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>> _scopedStream(
    String collection,
  ) {
    return Stream<ProjectAccess>.fromFuture(_accessFuture).asyncExpand((access) {
      try {
        final projectIds = _authorizedProjectIds(access);
        return access.recordsStream(_firestore.collection(collection)).map(
              (documents) => _withinProjectScope(documents, projectIds),
            );
      } catch (error, stackTrace) {
        return Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>>.error(
          error,
          stackTrace,
        );
      }
    });
  }

  /// بثّ مباشر لنفس لقطة الصرف: المشاريع والبنود والمصروفات
  /// الخمس بأحدث قيمة من كل مجموعة، فأي صرف يُسجَّل في أي
  /// متصفح يظهر في التقرير فورًا دون تحديث.
  Stream<_SpentSnapshot> _watch() {
    return Stream<ProjectAccess>.fromFuture(_accessFuture).asyncExpand((access) {
      try {
        final projectIds = _authorizedProjectIds(access);
        return combineLatestAll<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
          <Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>>>[
            access.projectsStream(_firestore.collection('projects')),
            access.recordsStream(_firestore.collection('items')),
            access.recordsStream(_firestore.collection('project_overhead_costs')),
            access.recordsStream(_firestore.collection('vouchers')),
            access.recordsStream(_firestore.collection('diesel_consumption_logs')),
            access.recordsStream(_firestore.collection('maintenance_logs')),
          ],
        ).map(
          (results) => _SpentSnapshot(
            projects: projectIds == null
                ? results[0]
                : results[0]
                    .where((doc) => projectIds.contains(doc.id))
                    .toList(),
            items: _withinProjectScope(results[1], projectIds),
            overheads: _withinProjectScope(results[2], projectIds),
            vouchers: _withinProjectScope(results[3], projectIds),
            dieselLogs: _withinProjectScope(results[4], projectIds),
            maintenanceLogs: _withinProjectScope(results[5], projectIds),
          ),
        );
      } catch (error, stackTrace) {
        return Stream<_SpentSnapshot>.error(error, stackTrace);
      }
    });
  }

  String _text(dynamic v, {String fallback = ''}) {
    final s = (v ?? '').toString().trim();
    return s.isEmpty ? fallback : s;
  }

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: 'كم صرف المشروع',
      showBackButton: true,
      actions: [
        IconButton(
          tooltip: 'تحديث',
          icon: const Icon(Icons.refresh),
          onPressed: _reload,
        ),
      ],
      child: StreamBuilder<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
        stream: _itemsStream,
        builder: (context, itemsSnapshot) {
          if (itemsSnapshot.hasError) {
            return AppError(message: 'تعذر تحميل تكاليف البنود: ${itemsSnapshot.error}', onRetry: _reload);
          }
          return StreamBuilder<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
            stream: _changesStream,
            builder: (context, changesSnapshot) {
              if (changesSnapshot.hasError) {
                return AppError(message: 'تعذر تحميل حركة تكاليف البنود: ${changesSnapshot.error}', onRetry: _reload);
              }
              if (!changesSnapshot.hasData) {
                return const AppLoading(message: 'جاري تحميل حركة التكاليف...');
              }
              return StreamBuilder<_SpentSnapshot>(
        stream: _stream,
        builder: (context, snap) {
          if (snap.hasError) {
            return AppError(
              message: 'تعذر تحميل التقرير:\n${snap.error}',
              onRetry: _reload,
            );
          }
          if (snap.connectionState == ConnectionState.waiting && !snap.hasData) {
            return const AppLoading(message: 'جاري احتساب مصروفات المشاريع...');
          }

          final data = snap.data!;
          final start = _rangeStart(_range);

          final projects = data.projects
              .where((p) =>
                  widget.projectIds.isEmpty || widget.projectIds.contains(p.id))
              .toList()
            ..sort((a, b) =>
                _text(a.data()['name']).compareTo(_text(b.data()['name'])));

          final filteredProjects = _projectFilter == 'all'
              ? projects
              : projects.where((p) => p.id == _projectFilter).toList();

          double grandItemsActual = 0;
          double grandSupervisorPeriod = 0;
          double grandPricePeriod = 0;
          double grandItemsPlanned = 0;
          double grandOverheadActual = 0;
          double grandVouchersPeriod = 0;
          double grandMovementPeriod = 0;

          final List<_ProjectSpendSummary> summaries = [];

          for (final p in filteredProjects) {
            final pid = p.id;
            final pItems = (itemsSnapshot.data ?? data.items)
                .where((d) => _text(d.data()['projectId']) == pid)
                .toList();

            double itemsActual = 0;
            double itemsPlanned = 0;
            final catActual = <String, double>{
              for (final c in ProjectCosts.categories) c.key: 0,
            };

            for (final item in pItems) {
              final m = item.data();
              itemsPlanned += ProjectCosts.totalOf(m);
              final ab = ProjectCosts.actualBreakdownOf(m);
              for (final c in ProjectCosts.categories) {
                final v = ab[c.key] ?? 0;
                catActual[c.key] = (catActual[c.key] ?? 0) + v;
                itemsActual += v;
              }
            }

            double supervisorPeriod = 0;
            double pricePeriod = 0;
            for (final change in changesSnapshot.data!) {
              final m = change.data();
              if (_text(m['projectId']) != pid ||
                  !_inRange(m['createdAt'], start)) continue;
              final amount = ProjectCosts.toDouble(m['amount']);
              if (m['kind'] == 'supervisor') supervisorPeriod += amount;
              if (m['kind'] == 'price') pricePeriod += amount;
            }
            grandSupervisorPeriod += supervisorPeriod;
            grandPricePeriod += pricePeriod;

            double overheadActual = 0;
            double overheadPlanned = 0;
            for (final o in data.overheads) {
              if (_text(o.data()['projectId']) != pid) continue;
              overheadPlanned +=
                  ProjectCosts.nonNegative(o.data()['plannedAmount']);
              overheadActual +=
                  ProjectCosts.nonNegative(o.data()['actualAmount']);
            }

            double vouchersPeriod = 0;
            for (final v in data.vouchers) {
              final m = v.data();
              if (_text(m['projectId']) != pid) continue;
              if (_text(m['kind']) != 'payment') continue;
              if (!_inRange(m['date'] ?? m['createdAt'], start)) continue;
              vouchersPeriod += ProjectCosts.nonNegative(m['amount']);
            }

            double dieselPeriod = 0;
            for (final d in data.dieselLogs) {
              final m = d.data();
              if (_text(m['projectId']) != pid) continue;
              if (!_inRange(m['date'] ?? m['createdAt'], start)) continue;
              dieselPeriod += ProjectCosts.nonNegative(m['totalCost'] ?? m['cost']);
            }

            double maintPeriod = 0;
            for (final mDoc in data.maintenanceLogs) {
              final m = mDoc.data();
              if (_text(m['projectId']) != pid) continue;
              if (!_inRange(m['date'] ?? m['createdAt'], start)) continue;
              maintPeriod += ProjectCosts.nonNegative(m['cost']);
            }

            final movementPeriod = dieselPeriod + maintPeriod;

            grandItemsActual += itemsActual;
            grandItemsPlanned += itemsPlanned;
            grandOverheadActual += overheadActual;
            grandVouchersPeriod += vouchersPeriod;
            grandMovementPeriod += movementPeriod;

            summaries.add(
              _ProjectSpendSummary(
                projectId: pid,
                name: _text(p.data()['name'], fallback: 'مشروع'),
                code: _text(p.data()['code']),
                itemsPlanned: itemsPlanned,
                itemsActual: itemsActual,
                supervisorPeriod: supervisorPeriod,
                pricePeriod: pricePeriod,
                overheadPlanned: overheadPlanned,
                overheadActual: overheadActual,
                vouchersInPeriod: vouchersPeriod,
                movementInPeriod: movementPeriod,
                categoryActual: catActual,
              ),
            );
          }

          return AppPage(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const AppPageHeader(
                  title: 'كم صرف المشروع',
                  subtitle:
                      'يعرض التقرير التكلفة التراكمية وصافي حركة الفترة المسجلة من المشرف، مع أثر تغيير الأسعار بشكل مستقل.',
                  icon: Icons.payments_outlined,
                ),
                AppSpacing.verticalSm,
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final r in _ReportRange.values)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 6),
                          child: ChoiceChip(
                            label: Text(r.label),
                            selected: _range == r,
                            onSelected: (_) => setState(() => _range = r),
                          ),
                        ),
                    ],
                  ),
                ),
                AppSpacing.verticalSm,
                AppDropdown<String>(
                  label: 'تصفية بالمشروع',
                  value: _projectFilter,
                  items: [
                    const DropdownMenuItem<String>(
                      value: 'all',
                      child: Text('كل المشاريع'),
                    ),
                    for (final p in projects)
                      DropdownMenuItem<String>(
                        value: p.id,
                        child: Text(
                          _text(p.data()['name'], fallback: 'مشروع'),
                        ),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _projectFilter = v);
                  },
                ),
                AppSpacing.verticalMd,
                AppCard(
                  color: AppColors.danger.withValues(alpha: 0.05),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'الإجمالي العام',
                        style: AppTextStyles.cardTitle,
                      ),
                      const Divider(height: 16),
                      AppInfoRow(
                        label: 'سندات الصرف المالية (${_range.label})',
                        value: ProjectCosts.formatMoney(grandVouchersPeriod),
                        icon: Icons.receipt_long_outlined,
                      ),
                      AppSpacing.verticalXs,
                      AppInfoRow(
                        label: 'صرف الديزل والصيانة (${_range.label})',
                        value: ProjectCosts.formatMoney(grandMovementPeriod),
                        icon: Icons.local_gas_station_outlined,
                      ),
                      AppSpacing.verticalXs,
                      AppInfoRow(
                        label: 'صافي تكاليف المشرف (${_range.label})',
                        value: ProjectCosts.formatMoney(grandSupervisorPeriod),
                        icon: Icons.today_outlined,
                      ),
                      AppSpacing.verticalXs,
                      AppInfoRow(
                        label: 'أثر تعديل الأسعار (${_range.label})',
                        value: ProjectCosts.formatMoney(grandPricePeriod),
                        icon: Icons.price_change_outlined,
                      ),
                      AppSpacing.verticalXs,
                      AppInfoRow(
                        label: 'تكاليف البنود الفعلية (إجمالي تراكمي)',
                        value: ProjectCosts.formatMoney(grandItemsActual),
                        icon: Icons.list_alt_outlined,
                      ),
                      AppSpacing.verticalXs,
                      AppInfoRow(
                        label: 'التكاليف المحملة الفعلية على المشاريع',
                        value: ProjectCosts.formatMoney(grandOverheadActual),
                        icon: Icons.account_balance_wallet_outlined,
                      ),
                      AppSpacing.verticalXs,
                      AppInfoRow(
                        label: 'المقدر المخطط للبنود',
                        value: ProjectCosts.formatMoney(grandItemsPlanned),
                        icon: Icons.timeline_outlined,
                      ),
                    ],
                  ),
                ),
                AppSpacing.verticalSm,
                Text(
                  'حركة الفترة هي صافي الإضافات والتصحيحات المسجلة بعد تفعيل هذا التحديث؛ السجلات القديمة لا يمكن توزيعها يوميًا. أثر الأسعار ليس صرفًا جديدًا.',
                  style: AppTextStyles.small,
                ),
                AppSpacing.verticalMd,
                if (summaries.isEmpty)
                  const AppEmpty(
                    message: 'لا توجد مشاريع للعرض.',
                    icon: Icons.apartment_outlined,
                  )
                else
                  for (final s in summaries) ...[
                    _buildProjectSpendCard(s),
                    AppSpacing.verticalSm,
                  ],
              ],
            ),
          );
        },
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildProjectSpendCard(_ProjectSpendSummary s) {
    final totalActual = s.itemsActual + s.overheadActual;
    final totalPlanned = s.itemsPlanned + s.overheadPlanned;
    final ratio = totalPlanned > 0 ? (totalActual / totalPlanned).clamp(0.0, 1.0) : 0.0;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  s.code.isNotEmpty ? '${s.code} — ${s.name}' : s.name,
                  style: AppTextStyles.cardTitle,
                ),
              ),
              AppStatusBadge(
                text: ProjectCosts.formatCompactMoney(totalActual),
                color: totalActual > totalPlanned && totalPlanned > 0
                    ? AppColors.danger
                    : AppColors.primary,
              ),
            ],
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.description_outlined),
            label: const Text('عرض التقرير المنسق / طباعة PDF'),
            onPressed: () => Navigator.push(context, MaterialPageRoute(
              builder: (_) => ManagementReportPreviewPage(
                title: 'تقرير صرف المشروع',
                projectName: s.code.isEmpty ? s.name : '${s.code} — ${s.name}',
                period: _range.label, generatedAt: DateTime.now(),
                sections: [
                  ManagementReportSection(
                    title: 'أولاً: حركة الصرف خلال الفترة',
                    headers: const ['البيان', 'المبلغ'],
                    rows: [
                      ['سندات الصرف المالية', ProjectCosts.formatMoney(s.vouchersInPeriod)],
                      ['الديزل والصيانة', ProjectCosts.formatMoney(s.movementInPeriod)],
                      ['صافي تكاليف المشرف', ProjectCosts.formatMoney(s.supervisorPeriod)],
                      ['أثر تعديل الأسعار (ليس صرفاً جديداً)', ProjectCosts.formatMoney(s.pricePeriod)],
                    ],
                  ),
                  ManagementReportSection(
                    title: 'ثانياً: مقارنة التكاليف التراكمية بالمخطط',
                    headers: const ['البيان', 'الفعلي التراكمي', 'المخطط'],
                    rows: [
                      ['تكاليف البنود', ProjectCosts.formatMoney(s.itemsActual), ProjectCosts.formatMoney(s.itemsPlanned)],
                      ['التكاليف المحملة', ProjectCosts.formatMoney(s.overheadActual), ProjectCosts.formatMoney(s.overheadPlanned)],
                      ['الإجمالي', ProjectCosts.formatMoney(totalActual), ProjectCosts.formatMoney(totalPlanned)],
                    ],
                  ),
                  ManagementReportSection(
                    title: 'ثالثاً: تفصيل تكاليف البنود الفعلية',
                    headers: const ['قسم التكلفة', 'الفعلي التراكمي'],
                    rows: [for (final category in ProjectCosts.categories)
                      [category.label, ProjectCosts.formatMoney(s.categoryActual[category.key] ?? 0)]],
                  ),
                ],
                notes: 'حركة الفترة تمثل صافي الإضافات والتصحيحات. السجلات القديمة لا يمكن توزيعها يومياً. '
                    'سندات الصرف وتكاليف البنود والديزل والصيانة مصادر منفصلة قد تتداخل؛ لا تجمع معاً لتجنب تكرار الصرف. '
                    'المقارنة مع المخطط تراكمية لجميع الفترات.',
              ),
            )),
          ),
          const Divider(height: 16),
          AppInfoRow(
            label: 'سندات الصرف (${_range.label})',
            value: ProjectCosts.formatMoney(s.vouchersInPeriod),
            icon: Icons.receipt_long_outlined,
          ),
          AppSpacing.verticalXs,
          AppInfoRow(
            label: 'ديزل وصيانة (${_range.label})',
            value: ProjectCosts.formatMoney(s.movementInPeriod),
            icon: Icons.local_gas_station_outlined,
          ),
          AppSpacing.verticalXs,
          AppInfoRow(
            label: 'صافي تكاليف المشرف (${_range.label})',
            value: ProjectCosts.formatMoney(s.supervisorPeriod),
            icon: Icons.today_outlined,
          ),
          AppSpacing.verticalXs,
          AppInfoRow(
            label: 'أثر تعديل الأسعار (${_range.label})',
            value: ProjectCosts.formatMoney(s.pricePeriod),
            icon: Icons.price_change_outlined,
          ),
          AppSpacing.verticalXs,
          AppInfoRow(
            label: 'فعلي البنود التراكمي / المخطط',
            value:
                '${ProjectCosts.formatMoney(s.itemsActual)} / ${ProjectCosts.formatMoney(s.itemsPlanned)}',
            icon: Icons.payments_outlined,
          ),
          AppSpacing.verticalXs,
          AppInfoRow(
            label: 'التكاليف المحملة (فعلي / مخطط)',
            value:
                '${ProjectCosts.formatMoney(s.overheadActual)} / ${ProjectCosts.formatMoney(s.overheadPlanned)}',
            icon: Icons.account_balance_wallet_outlined,
          ),
          if (s.itemsActual > 0) ...[
            const Divider(height: 14),
            for (final c in ProjectCosts.categories)
              if ((s.categoryActual[c.key] ?? 0) > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(c.label, style: AppTextStyles.small),
                      ),
                      Text(
                        ProjectCosts.formatMoney(s.categoryActual[c.key] ?? 0),
                        style: AppTextStyles.small.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
          ],
          if (totalPlanned > 0) ...[
            AppSpacing.verticalSm,
            AppProgress(
              value: ratio,
              label:
                  'نسبة الصرف من المخطط (${(totalActual / totalPlanned * 100).toStringAsFixed(1)}%)',
              progressColor: totalActual > totalPlanned
                  ? AppColors.danger
                  : AppColors.primary,
            ),
          ],
        ],
      ),
    );
  }
}

class _SpentSnapshot {
  const _SpentSnapshot({
    required this.projects,
    required this.items,
    required this.overheads,
    required this.vouchers,
    required this.dieselLogs,
    required this.maintenanceLogs,
  });

  final List<QueryDocumentSnapshot<Map<String, dynamic>>> projects;
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> items;
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> overheads;
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> vouchers;
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> dieselLogs;
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> maintenanceLogs;
}

class _ProjectSpendSummary {
  const _ProjectSpendSummary({
    required this.projectId,
    required this.name,
    required this.code,
    required this.itemsPlanned,
    required this.itemsActual,
    required this.supervisorPeriod,
    required this.pricePeriod,
    required this.overheadPlanned,
    required this.overheadActual,
    required this.vouchersInPeriod,
    required this.movementInPeriod,
    required this.categoryActual,
  });

  final String projectId;
  final String name;
  final String code;
  final double itemsPlanned;
  final double itemsActual;
  final double supervisorPeriod;
  final double pricePeriod;
  final double overheadPlanned;
  final double overheadActual;
  final double vouchersInPeriod;
  final double movementInPeriod;
  final Map<String, double> categoryActual;
}

// =============================================================
// 2) كم أنجز المشروع
// =============================================================

class ProjectProgressReportPage extends StatefulWidget {
  const ProjectProgressReportPage({
    super.key,
    this.projectIds = const <String>[],
    this.initialAllPeriods = false,
  });

  final List<String> projectIds;
  final bool initialAllPeriods;

  @override
  State<ProjectProgressReportPage> createState() =>
      _ProjectProgressReportPageState();
}

class _ProjectProgressReportPageState extends State<ProjectProgressReportPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  _ReportRange _range = _ReportRange.today;
  String _projectFilter = 'all';
  late final Future<ProjectAccess> _accessFuture;
  late Stream<_ProgressSnapshot> _stream;

  @override
  void initState() {
    super.initState();
    if (widget.initialAllPeriods) _range = _ReportRange.all;
    _accessFuture = ProjectAccess.resolve(userProjectIds: widget.projectIds);
    _stream = _watch();
  }

  void _reload() {
    setState(() {
      _stream = _watch();
    });
  }

  /// بثّ مباشر لنفس لقطة الإنجاز: المشاريع والبنود والتنفيذات
  /// بأحدث قيمة من كل مجموعة، فأي تنفيذ يُسجَّل يظهر فورًا.
  Stream<_ProgressSnapshot> _watch() {
    return Stream<ProjectAccess>.fromFuture(_accessFuture).asyncExpand((access) {
      try {
        if (!access.isResolved || !access.scope.isValid) {
          throw StateError('تعذر التحقق من نطاق المحافظة والتعيين.');
        }
        final requested = widget.projectIds
            .map((id) => id.trim())
            .where((id) => id.isNotEmpty)
            .toSet();
        if (!access.unrestricted &&
            !access.projectIds.containsAll(requested)) {
          throw StateError('أحد المشاريع خارج نطاق المحافظة أو الإسناد.');
        }
        final Set<String>? allowed = requested.isNotEmpty
            ? requested
            : (access.unrestricted ? null : access.projectIds);

        List<QueryDocumentSnapshot<Map<String, dynamic>>> scopedRecords(
          List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
        ) =>
            allowed == null
                ? docs
                : docs
                    .where((doc) => allowed.contains(
                        (doc.data()['projectId'] ?? '').toString()))
                    .toList(growable: false);

        return combineLatestAll<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
          <Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>>>[
            access.projectsStream(_firestore.collection('projects')),
            access.recordsStream(_firestore.collection('items')),
            access.recordsStream(_firestore.collection('item_executions')),
          ],
        ).map(
          (results) => _ProgressSnapshot(
            projects: allowed == null
                ? results[0]
                : results[0]
                    .where((doc) => allowed.contains(doc.id))
                    .toList(),
            items: scopedRecords(results[1]),
            executions: scopedRecords(results[2]),
          ),
        );
      } catch (error, stackTrace) {
        return Stream<_ProgressSnapshot>.error(error, stackTrace);
      }
    });
  }

  String _text(dynamic v, {String fallback = ''}) {
    final s = (v ?? '').toString().trim();
    return s.isEmpty ? fallback : s;
  }

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: 'كم أنجز المشروع',
      showBackButton: true,
      actions: [
        IconButton(
          tooltip: 'تحديث',
          icon: const Icon(Icons.refresh),
          onPressed: _reload,
        ),
      ],
      child: StreamBuilder<_ProgressSnapshot>(
        stream: _stream,
        builder: (context, snap) {
          if (snap.hasError) {
            return AppError(
              message: 'تعذر تحميل التقرير:\n${snap.error}',
              onRetry: _reload,
            );
          }
          if (snap.connectionState == ConnectionState.waiting && !snap.hasData) {
            return const AppLoading(message: 'جاري احتساب إنجاز المشاريع...');
          }

          final data = snap.data!;
          final start = _rangeStart(_range);

          final projects = data.projects
              .where((p) =>
                  widget.projectIds.isEmpty || widget.projectIds.contains(p.id))
              .toList()
            ..sort((a, b) =>
                _text(a.data()['name']).compareTo(_text(b.data()['name'])));

          final filteredProjects = _projectFilter == 'all'
              ? projects
              : projects.where((p) => p.id == _projectFilter).toList();

          return AppPage(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const AppPageHeader(
                  title: 'كم أنجز المشروع',
                  subtitle:
                      'نسبة الإنجاز الفعلية لكل مشروع والكميات المنفذة خلال الفترة المحددة.',
                  icon: Icons.trending_up_outlined,
                ),
                AppSpacing.verticalSm,
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final r in _ReportRange.values)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 6),
                          child: ChoiceChip(
                            label: Text(r.label),
                            selected: _range == r,
                            onSelected: (_) => setState(() => _range = r),
                          ),
                        ),
                    ],
                  ),
                ),
                AppSpacing.verticalSm,
                AppDropdown<String>(
                  label: 'تصفية بالمشروع',
                  value: _projectFilter,
                  items: [
                    const DropdownMenuItem<String>(
                      value: 'all',
                      child: Text('كل المشاريع'),
                    ),
                    for (final p in projects)
                      DropdownMenuItem<String>(
                        value: p.id,
                        child: Text(
                          _text(p.data()['name'], fallback: 'مشروع'),
                        ),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _projectFilter = v);
                  },
                ),
                AppSpacing.verticalMd,
                if (filteredProjects.isEmpty)
                  const AppEmpty(
                    message: 'لا توجد مشاريع للعرض.',
                    icon: Icons.apartment_outlined,
                  )
                else
                  for (final p in filteredProjects) ...[
                    _buildProjectProgressCard(p, data, start),
                    AppSpacing.verticalSm,
                  ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildProjectProgressCard(
    QueryDocumentSnapshot<Map<String, dynamic>> projectDoc,
    _ProgressSnapshot data,
    DateTime? start,
  ) {
    final pid = projectDoc.id;
    final pName = _text(projectDoc.data()['name'], fallback: 'مشروع');
    final pCode = _text(projectDoc.data()['code']);

    final pItems = data.items
        .where((d) => _text(d.data()['projectId']) == pid)
        .toList();

    final ProjectExecutionProgress progress =
        ProjectExecutionProgress.fromItems(
      pItems.map((item) => item.data()),
    );
    final int completedItems = progress.completedItemCount;

    final Map<String, double> periodQtyByItem = {};
    double periodExecCount = 0;
    for (final ex in data.executions) {
      final m = ex.data();
      if (_text(m['projectId']) != pid) continue;
      if (!_inRange(m['createdAt'] ?? m['date'], start)) continue;
      final qty = ProjectCosts.nonNegative(m['executedQuantity'] ?? m['quantity']);
      final itemId = _text(m['itemId']);
      periodQtyByItem[itemId] = (periodQtyByItem[itemId] ?? 0) + qty;
      periodExecCount += qty;
    }

    // لا نجمع كميات البنود ذات الوحدات المختلفة. نعرض متوسط نسب البنود
    // القابلة للقياس ونبقي نسبة كل بند مستقلة أدناه.
    final double overallProgress = progress.progress;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  pCode.isNotEmpty ? '$pCode — $pName' : pName,
                  style: AppTextStyles.cardTitle,
                ),
              ),
              AppStatusBadge(
                text: '${(overallProgress * 100).toStringAsFixed(1)}%',
                color: overallProgress >= 1 ? AppColors.success : AppColors.primary,
              ),
            ],
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.description_outlined),
            label: const Text('عرض التقرير المنسق / طباعة PDF'),
            onPressed: () => Navigator.push(context, MaterialPageRoute(
              builder: (_) => ManagementReportPreviewPage(
                title: 'تقرير إنجاز المشروع', projectName: pCode.isEmpty ? pName : '$pCode — $pName',
                period: _range.label, generatedAt: DateTime.now(),
                sections: [
                  ManagementReportSection(
                    title: 'أولاً: ملخص المشروع', headers: const ['البيان', 'القيمة'],
                    rows: [
                      ['عدد البنود', '${pItems.length}'],
                      ['البنود المكتملة', '$completedItems'],
                    ],
                  ),
                  ManagementReportSection(
                    title: 'ثانياً: كميات الأعمال المنفذة ونسب الإنجاز',
                    headers: const ['البند', 'الوحدة', 'التعاقدي', 'منفذ الفترة', 'المنفذ التراكمي', 'الإنجاز %'],
                    rows: [for (final item in pItems)
                      _progressReportRow(item, periodQtyByItem[item.id] ?? 0)],
                  ),
                ],
                notes: 'منفذ الفترة مأخوذ من حركات التنفيذ، والتراكمي من إجمالي البند. '
                    'لا تُجمع الكميات ذات الوحدات المختلفة في إجمالي واحد. نسبة كل بند = المنفذ التراكمي ÷ التعاقدي × 100.',
              ),
            )),
          ),
          const Divider(height: 16),
          AppInfoRow(
            label: 'عدد البنود / المكتملة',
            value: '${pItems.length} بند ($completedItems مكتمل)',
            icon: Icons.list_alt_outlined,
          ),
          AppSpacing.verticalXs,
          AppInfoRow(
            label: 'المنفذ خلال (${_range.label})',
            value: '${ProjectCosts.formatNumber(periodExecCount)} وحدة',
            icon: Icons.today_outlined,
          ),
          AppSpacing.verticalSm,
          SupervisorCostReportCard(
            projectId: pid,
            start: start,
            periodLabel: _range.label,
          ),
          AppSpacing.verticalSm,
          AppProgress(
            value: overallProgress,
            label: 'متوسط نسبة تنفيذ البنود القابلة للقياس',
            progressColor: overallProgress >= 1
                ? AppColors.success
                : AppColors.primary,
          ),
          if (pItems.isNotEmpty) ...[
            const Divider(height: 18),
            for (final item in pItems) ...[
              Builder(
                builder: (context) {
                  final m = item.data();
                  final itemName = _text(
                    m['itemDefinitionName'],
                    fallback: _text(m['name'], fallback: 'بند'),
                  );
                  final unit = _text(m['unit']);
                  final contract = ProjectCosts.nonNegative(m['contractQuantity']);
                  final executed = ProjectCosts.nonNegative(m['executedQuantity']);
                  final pct = contract > 0
                      ? (executed / contract * 100).clamp(0, 120)
                      : 0.0;
                  final periodQty = periodQtyByItem[item.id] ?? 0;

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(itemName, style: AppTextStyles.small),
                            ),
                            Text(
                              '${ProjectCosts.formatNumber(executed)} / ${ProjectCosts.formatNumber(contract)} $unit (${pct.toStringAsFixed(0)}%)',
                              style: AppTextStyles.small.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        if (periodQty > 0)
                          Text(
                            'منفذ في (${_range.label}): +${ProjectCosts.formatNumber(periodQty)} $unit',
                            style: AppTextStyles.small.copyWith(
                              color: AppColors.success,
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _ProgressSnapshot {
  const _ProgressSnapshot({
    required this.projects,
    required this.items,
    required this.executions,
  });

  final List<QueryDocumentSnapshot<Map<String, dynamic>>> projects;
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> items;
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> executions;
}

List<String> _progressReportRow(
  QueryDocumentSnapshot<Map<String, dynamic>> item,
  double periodQuantity,
) {
  final data = item.data();
  final contract = ProjectCosts.nonNegative(data['contractQuantity']);
  final executed = ProjectCosts.nonNegative(data['executedQuantity']);
  return [
    (data['itemDefinitionName'] ?? data['name'] ?? 'بند').toString(),
    (data['unit'] ?? '—').toString(),
    ProjectCosts.formatNumber(contract),
    ProjectCosts.formatNumber(periodQuantity),
    ProjectCosts.formatNumber(executed),
    contract > 0 ? (executed / contract * 100).toStringAsFixed(1) : '—',
  ];
}
