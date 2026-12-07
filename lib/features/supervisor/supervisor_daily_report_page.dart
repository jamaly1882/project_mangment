import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/services/price_update_info.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/costs.dart';
import '../../core/utils/supervisor_daily_report.dart';
import '../../core/widgets/app_widgets.dart';

// =============================================================
// التقرير اليومي لمشرف المشروع — من واقع تكاليف البنود
// =============================================================
//
// التقرير لا يجمع أرقامًا إدارية (سندات صرف أو ديزل أو صيانة)،
// بل يقرأ مباشرة من وثائق البنود المسندة للمشرف:
//   • الكميات المنفذة خلال الفترة (item_executions).
//   • أسطر التكاليف الفعلية ومجاميع أقسامها الستة.
//   • الأسعار المحدّثة من مدير التكلفة والإنتاج (تظهر في البند
//     كتاريخ آخر تحديث أسعار).
// ومنها يُحسب: تكلفة الوحدة الفعلية، وتكلفة ما نُفِّذ خلال الفترة،
// والفرق عن المخطط، وتوزيع تكلفة الفترة على الأقسام الستة.
// =============================================================

/// نطاق الفترة المعروضة في التقرير.
enum DailyReportRange {
  today('اليوم'),
  week('آخر 7 أيام'),
  month('هذا الشهر'),
  all('كل الفترات');

  const DailyReportRange(this.label);

  final String label;
}

class SupervisorDailyReportPage extends StatefulWidget {
  /// المشاريع المرتبطة بالمشرف (فارغة = بنوده المسندة فقط).
  final List<String> projectIds;

  /// بند واحد يُفتح له التقرير من صفحة البند مباشرة (اختياري).
  final String? focusItemId;

  const SupervisorDailyReportPage({
    super.key,
    this.projectIds = const <String>[],
    this.focusItemId,
  });

  @override
  State<SupervisorDailyReportPage> createState() =>
      _SupervisorDailyReportPageState();
}

class _SupervisorDailyReportPageState extends State<SupervisorDailyReportPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  DailyReportRange _range = DailyReportRange.today;
  String _projectFilter = 'all';

  bool _loading = true;
  String? _error;

  /// بنود المشرف (وثائق كاملة تشمل معرّف الوثيقة).
  List<Map<String, dynamic>> _items = const <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _executions = const <Map<String, dynamic>>[];
  Map<String, String> _projectNames = const <String, String>{};

  /// حالة أسعار التكاليف لكل بند (آخر تحديث من مدير التكلفة والإنتاج).
  Map<String, PriceUpdateInfo> _priceInfoByItem =
      const <String, PriceUpdateInfo>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  // ============================================================
  // التحميل
  // ============================================================

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        throw Exception('يجب تسجيل الدخول أولًا.');
      }

      final linkedProjects = widget.projectIds
          .map((id) => id.trim())
          .where((id) => id.isNotEmpty)
          .toList();

      // 1) أسماء المشاريع.
      final projectsSnapshot =
          await _firestore.collection('projects').get();

      final names = <String, String>{};
      for (final doc in projectsSnapshot.docs) {
        final name = _text(doc.data()['name'], fallback: doc.id);
        names[doc.id] = name;
      }

      // 2) بنود المشرف:
      //    • مشاريع مربوطة بالحساب: كل بنودها.
      //    • بلا ربط: البنود المسندة إليه في item_supervisors فقط.
      Set<String>? assignedItemIds;

      if (linkedProjects.isEmpty) {
        final assignments = await _firestore
            .collection('item_supervisors')
            .where('supervisorId', isEqualTo: user.uid)
            .get();

        assignedItemIds = <String>{
          for (final doc in assignments.docs)
            if (doc.data()['active'] != false)
              _text(doc.data()['itemId']),
        }..remove('');
      }

      // whereIn يقبل ٣٠ قيمة كحد أقصى؛ ما زاد يُقرأ كاملًا ويُصفّى.
      final inQuery = linkedProjects.isNotEmpty && linkedProjects.length <= 30;

      List<QueryDocumentSnapshot<Map<String, dynamic>>> itemDocs;

      if (inQuery) {
        itemDocs = (await _firestore
                .collection('items')
                .where('projectId', whereIn: linkedProjects)
                .get())
            .docs;
      } else {
        itemDocs = (await _firestore.collection('items').get()).docs;
      }

      final items = <Map<String, dynamic>>[];

      for (final doc in itemDocs) {
        if (linkedProjects.isNotEmpty) {
          if (!linkedProjects.contains(_text(doc.data()['projectId']))) {
            continue;
          }
        } else if (!(assignedItemIds?.contains(doc.id) ?? false)) {
          continue;
        }

        items.add(<String, dynamic>{
          ...doc.data(),
          'id': doc.id,
        });
      }

      // 3) سجلات التنفيذ داخل نطاق المشرف.
      List<Map<String, dynamic>> executions;

      if (inQuery) {
        final snapshot = await _firestore
            .collection('item_executions')
            .where('projectId', whereIn: linkedProjects)
            .get();

        executions = snapshot.docs.map((doc) => doc.data()).toList();
      } else {
        final snapshot =
            await _firestore.collection('item_executions').get();

        executions = snapshot.docs.map((doc) => doc.data()).toList();

        if (linkedProjects.isNotEmpty) {
          // مشاريع متعددة فوق حد whereIn: نصفّي يدويًا.
          executions = executions
              .where(
                (execution) =>
                    linkedProjects.contains(_text(execution['projectId'])),
              )
              .toList();
        }
      }

      final itemIds = items.map((item) => _text(item['id'])).toSet();

      if (linkedProjects.isEmpty) {
        // نُبقي فقط حركات البنود المسندة.
        executions = executions
            .where((execution) => itemIds.contains(_text(execution['itemId'])))
            .toList();
      }

      if (!mounted) return;

      final priceInfo = <String, PriceUpdateInfo>{
        for (final item in items)
          _text(item['id']): PriceUpdateInfo.fromData(item),
      };

      setState(() {
        _items = items;
        _executions = executions;
        _projectNames = names;
        _priceInfoByItem = priceInfo;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  // ============================================================
  // الفترة
  // ============================================================

  DateTime get _rangeFrom {
    final now = DateTime.now();

    switch (_range) {
      case DailyReportRange.today:
        return DateTime(now.year, now.month, now.day);
      case DailyReportRange.week:
        return DateTime(now.year, now.month, now.day)
            .subtract(const Duration(days: 6));
      case DailyReportRange.month:
        return DateTime(now.year, now.month, 1);
      case DailyReportRange.all:
        return DateTime(2000, 1, 1);
    }
  }

  DateTime get _rangeTo {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day)
        .add(const Duration(days: 1));
  }

  DailyReport get _report {
    final report = DailyReport.build(
      items: _items,
      executions: _executions,
      from: _rangeFrom,
      to: _rangeTo,
      projectNames: _projectNames,
      projectFilter: _projectFilter == 'all' ? '' : _projectFilter,
    );

    if (widget.focusItemId == null) return report;

    final focused = report.projects
        .map(
          (project) => DayReportProject(
            projectId: project.projectId,
            name: project.name,
            items: project.items
                .where((item) => item.itemId == widget.focusItemId)
                .toList(),
            periodBreakdown: project.periodBreakdown,
          ),
        )
        .where((project) => project.items.isNotEmpty)
        .toList();

    return DailyReport(
      projects: focused,
      from: report.from,
      to: report.to,
      executionsCount: report.executionsCount,
    );
  }

  /// المشاريع المتاحة في القائمة المنسدلة.
  List<DayReportProject> get _availableProjects => DailyReport.build(
        items: _items,
        executions: const <Map<String, dynamic>>[],
        from: _rangeFrom,
        to: _rangeTo,
        projectNames: _projectNames,
      ).projects;

  // ============================================================
  // تنسيق
  // ============================================================

  String _text(dynamic value, {String fallback = ''}) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? fallback : text;
  }

  String _date(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}/${date.year}';

  /// أحدث تحديث لأسعار التكاليف بين بنود المشرف.
  DateTime? get _pricesLastUpdated {
    DateTime? last;

    for (final info in _priceInfoByItem.values) {
      if (info.updatedAt == null) continue;
      if (last == null || info.updatedAt!.isAfter(last)) {
        last = info.updatedAt;
      }
    }

    return last;
  }

  /// عدد بنود المشرف التي لم تُحدَّث أسعارها بعد.
  int get _itemsWithoutPrices => _priceInfoByItem.values
      .where((info) => !info.hasUpdate)
      .length;

  // ============================================================
  // العرض
  // ============================================================

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: widget.focusItemId == null
          ? 'التقرير اليومي'
          : 'التقرير اليومي للبند',
      showBackButton: true,
      actions: [
        IconButton(
          tooltip: 'تحديث',
          icon: const Icon(Icons.refresh),
          onPressed: _loading ? null : _load,
        ),
      ],
      child: _loading
          ? const AppLoading(message: 'جاري تجميع تقرير اليوم من تكاليف البنود...')
          : _error != null
              ? AppError(message: _error!, onRetry: _load)
              : _buildReport(context),
    );
  }

  Widget _buildReport(BuildContext context) {
    final report = _report;
    final projects = _availableProjects;

    return AppPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppPageHeader(
            title: widget.focusItemId == null
                ? 'التقرير اليومي — تكاليف البنود'
                : 'التقرير اليومي للبند',
            subtitle: 'تقرير مبني على ما أدخلته في بنودك من كميات وتكاليف '
                'فعلية، بالأسعار المحدّثة من مدير التكلفة والإنتاج.',
            icon: Icons.today_outlined,
          ),
          AppSpacing.verticalSm,

          // ---------- الفترة ----------
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final range in DailyReportRange.values)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 6),
                    child: ChoiceChip(
                      label: Text(range.label),
                      selected: _range == range,
                      onSelected: (_) => setState(() => _range = range),
                    ),
                  ),
              ],
            ),
          ),
          AppSpacing.verticalSm,

          if (widget.focusItemId == null && projects.length > 1) ...[
            AppDropdown<String>(
              label: 'تصفية بالمشروع',
              value: _projectFilter,
              items: [
                const DropdownMenuItem<String>(
                  value: 'all',
                  child: Text('كل المشاريع'),
                ),
                for (final project in projects)
                  DropdownMenuItem<String>(
                    value: project.projectId,
                    child: Text(project.name),
                  ),
                if (_projectFilter != 'all' &&
                    !projects.any(
                      (project) => project.projectId == _projectFilter,
                    ))
                  DropdownMenuItem<String>(
                    value: _projectFilter,
                    child: const Text('المشروع المحدد'),
                  ),
              ],
              onChanged: (value) {
                if (value != null) {
                  setState(() => _projectFilter = value);
                }
              },
            ),
            AppSpacing.verticalSm,
          ],

          Text(
            'الفترة: ${_date(_rangeFrom)} — ${_date(_rangeTo.subtract(const Duration(days: 1)))}',
            style: AppTextStyles.bodySecondary,
          ),
          AppSpacing.verticalMd,

          // ---------- حصيلة الفترة ----------
          _buildSummaryCard(report),

          AppSpacing.verticalMd,

          // ---------- توزيع الأقسام ----------
          if (report.actualTotal > 0) ...[
            _buildBreakdownCard(report),
            AppSpacing.verticalMd,
          ],

          // ---------- المشاريع والبنود ----------
          if (report.isEmpty)
            const AppEmpty(
              message: 'لا توجد بنود مسندة إليك بعد. '
                  'ستظهر هنا البنود التي يسندها لك مدير المشروع.',
              icon: Icons.inbox_outlined,
            )
          else
            for (final project in report.projects) ...[
              _buildProjectCard(project),
              AppSpacing.verticalMd,
            ],

          AppSpacing.verticalLg,
        ],
      ),
    );
  }

  Widget _buildSummaryCard(DailyReport report) {
    final periodCost = report.periodCost;
    final planned = report.periodPlannedCost;
    final variance = report.periodVariance;

    return AppCard(
      color: AppColors.supervisor.withValues(alpha: 0.04),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.savings_outlined,
                  color: AppColors.supervisor),
              AppSpacing.horizontalSm,
              Expanded(
                child: Text(
                  'حصيلة ${_range.label}',
                  style: AppTextStyles.cardTitle,
                ),
              ),
              AppStatusBadge(
                text: '${report.periodEntries} إدخال تنفيذ',
                color: AppColors.info,
              ),
            ],
          ),
          const Divider(height: 18),
          AppInfoRow(
            label: 'الكمية المنفذة (كل البنود)',
            value: ProjectCosts.formatNumber(report.periodQuantity),
            icon: Icons.done_all_outlined,
          ),
          AppInfoRow(
            label: 'تكلفة ما نُفِّذ من واقع التكاليف الفعلية',
            value: ProjectCosts.formatMoney(periodCost),
            icon: Icons.payments_outlined,
          ),
          AppInfoRow(
            label: 'تكلفة ما نُفِّذ بالأسعار المخططة',
            value: ProjectCosts.formatMoney(planned),
            icon: Icons.timeline_outlined,
          ),
          AppInfoRow(
            label: 'الفرق (فعلي − مخطط)',
            value: variance == 0
                ? 'مطابق'
                : '${variance > 0 ? '+' : '−'}'
                    '${ProjectCosts.formatMoney(variance.abs())}',
            icon: Icons.compare_arrows_outlined,
          ),
          AppSpacing.verticalSm,
          AppInfoRow(
            label: 'إجمالي التكاليف الفعلية المسجلة على بنودك',
            value: ProjectCosts.formatMoney(report.actualTotal),
            icon: Icons.account_balance_wallet_outlined,
          ),
          AppInfoRow(
            label: 'إجمالي التكاليف المخططة لبنودك',
            value: ProjectCosts.formatMoney(report.plannedTotal),
            icon: Icons.price_change_outlined,
          ),
          AppSpacing.verticalSm,
          AppInfoRow(
            label: 'أسعار التكاليف (مدير التكلفة والإنتاج)',
            value: _pricesLastUpdated == null
                ? 'لم يُسجَّل تحديث بعد'
                : 'آخر تحديث: ${_date(_pricesLastUpdated!)}',
            icon: _pricesLastUpdated == null
                ? Icons.info_outline
                : Icons.verified_outlined,
          ),
          if (_itemsWithoutPrices > 0 && _itemsWithoutPrices != _priceInfoByItem.length)
            Text(
              '$_itemsWithoutPrices بندًا لم تُحدَّث أسعاره بعد؛ '
              'تظهر تكلفته بالأسعار المحفوظة القديمة.',
              style: AppTextStyles.small.copyWith(color: AppColors.warning),
            ),
          AppSpacing.verticalSm,
          AppProgress(
            value: report.consumptionRatio,
            label: 'نسبة تكلفة الفترة من إجمالي التكاليف الفعلية '
                '(${(report.consumptionRatio * 100).toStringAsFixed(1)}%)',
            progressColor: AppColors.supervisor,
          ),
          if (report.actualTotal <= 0) ...[
            AppSpacing.verticalSm,
            Text(
              'لم تُسجّل تكاليف فعلية بعد. أدخل كمياتك وتكاليفها من صفحة '
              'البند، وستظهر هنا مباشرة.',
              style: AppTextStyles.small.copyWith(color: AppColors.warning),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBreakdownCard(DailyReport report) {
    final breakdown = report.periodBreakdown;

    double total = 0;
    for (final value in breakdown.values) {
      total += value;
    }

    if (total <= 0) return const SizedBox.shrink();

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppSectionTitle(
            title: 'توزيع تكلفة الفترة على الأقسام',
            subtitle: 'حصة ما نُفِّذ خلال الفترة من كل قسم في بنودك.',
            icon: Icons.pie_chart_outline,
          ),
          for (final category in ProjectCosts.categories)
            if ((breakdown[category.key] ?? 0) > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(category.icon, size: 17, color: category.color),
                        AppSpacing.horizontalXs,
                        Expanded(
                          child: Text(
                            category.label,
                            style: AppTextStyles.small,
                          ),
                        ),
                        Text(
                          ProjectCosts.formatMoney(
                            breakdown[category.key] ?? 0,
                          ),
                          style: AppTextStyles.small.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        minHeight: 6,
                        value: ((breakdown[category.key] ?? 0) / total)
                            .clamp(0.0, 1.0),
                        backgroundColor: category.color.withValues(alpha: 0.12),
                        valueColor:
                            AlwaysStoppedAnimation<Color>(category.color),
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }

  Widget _buildProjectCard(DayReportProject project) {
    final active = project.activeItems;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: AppColors.supervisor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.business_outlined,
                  color: AppColors.supervisor,
                ),
              ),
              AppSpacing.horizontalMd,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(project.name, style: AppTextStyles.cardTitle),
                    AppSpacing.verticalXs,
                    Text(
                      '${project.items.length} بند · '
                      '${active.length} تحرّك خلال ${_range.label}',
                      style: AppTextStyles.small,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Divider(height: 18),
          AppInfoRow(
            label: 'تكلفة الفترة (فعلي)',
            value: ProjectCosts.formatMoney(project.periodCost),
            icon: Icons.payments_outlined,
          ),
          AppInfoRow(
            label: 'الفعلي الكامل للبنود / المخطط',
            value: '${ProjectCosts.formatMoney(project.actualTotal)} / '
                '${ProjectCosts.formatMoney(project.plannedTotal)}',
            icon: Icons.workspace_premium_outlined,
          ),
          if (project.periodQuantity > 0) ...[
            AppSpacing.verticalXs,
            Text(
              'الكمية المنفذة في الفترة: '
              '${ProjectCosts.formatNumber(project.periodQuantity)}',
              style: AppTextStyles.small,
            ),
          ],
          AppSpacing.verticalSm,
          if (active.isEmpty)
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                'لا كمية منفذة مسجلة في ${_range.label}.',
                style: AppTextStyles.small,
              ),
            )
          else
            for (final item in active)
              _ItemReportTile(
                item: item,
                priceInfo: _priceInfoByItem[item.itemId],
              ),
          if (!active.isEmpty && active.length != project.items.length) ...[
            AppSpacing.verticalSm,
            Text(
              'باقي البنود بلا حركة في هذه الفترة.',
              style: AppTextStyles.small,
            ),
          ],
        ],
      ),
    );
  }
}

// =============================================================
// بند داخل التقرير
// =============================================================

class _ItemReportTile extends StatefulWidget {
  const _ItemReportTile({required this.item, this.priceInfo});

  final DayReportItem item;

  /// حالة أسعار التكاليف المعتمدة لهذا البند.
  final PriceUpdateInfo? priceInfo;

  @override
  State<_ItemReportTile> createState() => _ItemReportTileState();
}

class _ItemReportTileState extends State<_ItemReportTile> {
  bool _open = false;

  String _num(double value) => ProjectCosts.formatNumber(value);

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final unit = item.unit;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          item.name,
                          style: AppTextStyles.body.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      AppStatusBadge(
                        text: '+${_num(item.periodQuantity)}'
                            '${unit.isEmpty ? '' : ' $unit'}',
                        color: AppColors.success,
                      ),
                      const SizedBox(width: 6),
                      Icon(
                        _open
                            ? Icons.expand_less
                            : Icons.expand_more,
                        color: AppColors.textSecondary,
                      ),
                    ],
                  ),
                  AppSpacing.verticalXs,
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'المنفذ: ${_num(item.executedQuantity)}'
                          '${unit.isEmpty ? '' : ' $unit'}'
                          ' من ${_num(item.contractQuantity)}',
                          style: AppTextStyles.small,
                        ),
                      ),
                      Text(
                        'تكلفة الفترة: '
                        '${ProjectCosts.formatMoney(item.periodCost)}',
                        style: AppTextStyles.small.copyWith(
                          fontWeight: FontWeight.bold,
                          color: AppColors.supervisor,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (_open) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppInfoRow(
                    label: 'تكلفة الوحدة الفعلية',
                    value: unit.isEmpty
                        ? ProjectCosts.formatMoney(item.unitActualCost)
                        : '${ProjectCosts.formatMoney(item.unitActualCost)} / $unit',
                    icon: Icons.straighten_outlined,
                  ),
                  AppInfoRow(
                    label: 'الفعلي الكامل / المخطط الكامل',
                    value: '${ProjectCosts.formatMoney(item.actualTotal)} / '
                        '${ProjectCosts.formatMoney(item.plannedTotal)}',
                    icon: Icons.summarize_outlined,
                  ),
                  AppInfoRow(
                    label: 'إدخالات التنفيذ في الفترة',
                    value: '${item.periodEntries}',
                    icon: Icons.history_outlined,
                  ),
                  AppInfoRow(
                    label: 'أسعار التكاليف المعتمدة',
                    value: widget.priceInfo?.label ??
                        'لم يُسجَّل تحديث بعد',
                    icon: (widget.priceInfo?.hasUpdate ?? false)
                        ? Icons.verified_outlined
                        : Icons.info_outline,
                  ),
                  if (item.actualTotal > 0) ...[
                    const Divider(height: 16),
                    Text(
                      'الأقسام (الفعلي الكامل):',
                      style: AppTextStyles.small.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    for (final category in ProjectCosts.categories)
                      if ((item.actualBreakdown[category.key] ?? 0) > 0)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Row(
                            children: [
                              Icon(
                                category.icon,
                                size: 15,
                                color: category.color,
                              ),
                              AppSpacing.horizontalXs,
                              Expanded(
                                child: Text(
                                  category.label,
                                  style: AppTextStyles.small,
                                ),
                              ),
                              Text(
                                ProjectCosts.formatMoney(
                                  item.actualBreakdown[category.key] ?? 0,
                                ),
                                style: AppTextStyles.small.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                    if (item.actualLines.isNotEmpty) ...[
                      AppSpacing.verticalSm,
                      Text(
                        'أسطر التكاليف الفعلية التي أدخلتها:',
                        style: AppTextStyles.small.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      for (final line in item.actualLines.take(25))
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  line.label,
                                  style: AppTextStyles.small,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Text(
                                ProjectCosts.formatMoney(line.cost),
                                style: AppTextStyles.small,
                              ),
                            ],
                          ),
                        ),
                    ],
                  ] else
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'لم تُسجّل تكاليف فعلية لهذا البند بعد.',
                        style: AppTextStyles.small
                            .copyWith(color: AppColors.warning),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
