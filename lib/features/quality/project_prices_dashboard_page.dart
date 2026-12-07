import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/services/cost_prices.dart';
import '../../core/services/price_update_info.dart';
import '../../core/services/project_cost_sync.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/costs.dart';
import '../../core/widgets/app_widgets.dart';

import 'item_prices_page.dart';
import 'project_prices_page.dart';

/// ============================================================
/// أسعار التكاليف وتحديثها — مدير التكلفة والإنتاج
/// ============================================================
///
/// هذه الصفحة هي المدخل الموحّد لصلاحية الأسعار:
///   • تعرض لكل مشروع: عدد بنوده، البنود التي لها أسعار معتمدة،
///     إجمالي التكاليف (مخطط/فعلي)، وآخر تاريخ لتحديث الأسعار.
///   • تفتح تحرير أسعار أي بند سطرًا بسطر.
///   • زر «نشر الأسعار المعتمدة» يُحدِّث أسعار كل بنود المشروع دفعة
///     واحدة: تنتقل أحدث الأسعار إلى تكليف المشرفين وتبقى الكميات
///     التي أدخلوها كما هي، ويُختم تاريخ التحديث — فيظهر في صفحة
///     المشرف والتقرير اليومي أن التكاليف محسوبة بأحدث الأسعار.
class ProjectPricesDashboardPage extends StatefulWidget {
  /// المشاريع المرتبطة بالمدير (فارغة = كل المشاريع).
  final List<String> projectIds;

  const ProjectPricesDashboardPage({
    super.key,
    this.projectIds = const <String>[],
  });

  @override
  State<ProjectPricesDashboardPage> createState() =>
      _ProjectPricesDashboardPageState();
}

class _ProjectPricesDashboardPageState
    extends State<ProjectPricesDashboardPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  final TextEditingController _searchController = TextEditingController();
  String _search = '';

  /// مشروع يجري نشر أسعاره الآن.
  String? _refreshingProjectId;

  /// مشروع تُعرض بنوده للاختيار.
  String? _expandedProjectId;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _text(dynamic value, {String fallback = ''}) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? fallback : text;
  }

  bool _matches(Map<String, dynamic> data) {
    if (_search.isEmpty) return true;

    return _text(data['name']).toLowerCase().contains(_search) ||
        _text(data['code']).toLowerCase().contains(_search);
  }

  /// بنود مشروع من لقطة البنود الكاملة.
  List<QueryDocumentSnapshot<Map<String, dynamic>>> _itemsOfProject(
    QuerySnapshot<Map<String, dynamic>>? snapshot,
    String projectId,
  ) {
    return (snapshot?.docs ??
            <QueryDocumentSnapshot<Map<String, dynamic>>>[])
        .where((doc) => _text(doc.data()['projectId']) == projectId)
        .toList()
      ..sort((a, b) => _text(
            a.data()['name'],
            fallback: _text(a.data()['typeName']),
          ).compareTo(
            _text(b.data()['name'], fallback: _text(b.data()['typeName'])),
          ));
  }

  // ============================================================
  // نشر الأسعار المعتمدة على كل بنود المشروع
  // ============================================================

  Future<void> _refreshProjectPrices(
    QueryDocumentSnapshot<Map<String, dynamic>> project,
  ) async {
    if (_refreshingProjectId != null) return;

    final user = _auth.currentUser;
    if (user == null) {
      AppWidgets.showError(context, 'انتهت جلسة تسجيل الدخول.');
      return;
    }

    final name = _text(project.data()['name'], fallback: 'المشروع');

    final confirmed = await AppWidgets.showConfirmDialog(
      context: context,
      title: 'نشر الأسعار المعتمدة',
      message: 'ستُطبَّق أحدث الأسعار المعتمدة من هذه الصفحة على كل بنود '
          '«$name» وتكليف مشرفيها:\n\n'
          '• السعر الجديد يحلّ محل القديم في تكليف المشرف.\n'
          '• الكميات التي أدخلها المشرف لا تُمسّ.\n'
          '• الأسطر الجديدة تُضاف بلا كميات حتى يدخل المشرف كمياتها.\n'
          '• يُختم تاريخ التحديث فيظهر في صفحة المشرف والتقرير اليومي.',
      confirmText: 'نشر الأسعار',
    );

    if (!confirmed) return;

    setState(() => _refreshingProjectId = project.id);

    try {
      final result = await CostPrices.refreshProjectPrices(
        projectId: project.id,
        userId: user.uid,
      );

      ProjectCostTotals? totals;
      try {
        totals = await ProjectCostSync.applyTotals(project.id);
      } catch (e) {
        debugPrint('تعذرت مزامنة تكاليف المشروع: $e');
      }

      if (!mounted) return;

      // اللقطة الحيّة للبنود ستحدّث الأرقام المعروضة تلقائيًا.
      setState(() => _refreshingProjectId = null);

      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('تم نشر الأسعار'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Text(
                <String>[
                  'المشروع: $name',
                  'بنود المشروع: ${result.itemsCount}',
                  'بنود تحدّث سعرها أو أُضيف لها سطر: ${result.updatedItems}',
                  'أسطر تغيّر سعرها في تكليف المشرف: ${result.updatedLines}',
                  'أسطر جديدة أُضيفت بلا كميات: ${result.addedLines}',
                  if (totals != null)
                    'إجمالي تكلفة المشروع: '
                        '${ProjectCosts.formatMoney(totals.displayTotal)}',
                  'انعكست الأسعار الآن في صفحة المشرف والتقرير اليومي.',
                ].join('\n'),
                style: AppTextStyles.body,
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('حسنًا'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _refreshingProjectId = null);
      AppWidgets.showError(context, 'تعذر نشر الأسعار:\n$e');
    }
  }

  // ============================================================
  // فتح أسعار بند
  // ============================================================

  void _openItemPrices(
    QueryDocumentSnapshot<Map<String, dynamic>> item,
    String projectId,
  ) {
    final data = item.data();

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ItemPriceEditorPage(
          itemId: item.id,
          projectId: projectId,
          itemName: _text(
            data['name'],
            fallback: _text(data['typeName'], fallback: 'بند'),
          ),
        ),
      ),
    );
  }

  // ============================================================
  // العرض
  // ============================================================

  @override
  Widget build(BuildContext context) {
    final linkedOnly = widget.projectIds.isNotEmpty;

    return AppScaffold(
      title: 'أسعار التكاليف',
      showBackButton: true,
      child: AppPage(
        scrollable: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AppPageHeader(
              title: 'تحديث أسعار التكاليف',
              subtitle: 'الأسعار المعتمدة هنا هي التي تُحسب بها تكاليف '
                  'المشرف والتقرير اليومي. انشرها لتصل إلى كل بنود المشروع '
                  'فورًا مع بقاء كميات المشرفين.',
              icon: Icons.price_change_outlined,
            ),
            AppSpacing.verticalSm,

            Row(
              children: [
                Expanded(
                  child: AppOutlinedButton(
                    label: 'أسعار البنود (سطر بسطر)',
                    icon: Icons.list_alt_outlined,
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
                ),
                AppSpacing.horizontalSm,
                Expanded(
                  child: AppOutlinedButton(
                    label: 'استيراد جدول الأسعار',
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
                ),
              ],
            ),

            AppSpacing.verticalMd,
            AppTextField(
              controller: _searchController,
              label: 'البحث',
              hint: 'اسم المشروع أو كوده',
              prefixIcon: Icons.search,
              onChanged: (value) {
                setState(() => _search = value.trim().toLowerCase());
              },
            ),
            AppSpacing.verticalMd,

            Expanded(
              child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                // بلا ربط: نقرأ البنود كلها؛ ومع الربط نقرأ بنود
                // المشاريع المرتبطة فقط (الحد الأعلى لـ whereIn ٣٠).
                stream: linkedOnly
                    ? _firestore
                        .collection('items')
                        .where(
                          'projectId',
                          whereIn: widget.projectIds.take(30).toList(),
                        )
                        .snapshots()
                    : _firestore.collection('items').snapshots(),
                builder: (context, itemsSnapshot) =>
                    _buildProjectsList(itemsSnapshot),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProjectsList(
    AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>> itemsSnapshot,
  ) {
    final linkedOnly = widget.projectIds.isNotEmpty;

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _firestore.collection('projects').snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return AppError(
            message: 'تعذر تحميل المشاريع:\n${snapshot.error}',
            onRetry: () => setState(() {}),
          );
        }

        if (snapshot.connectionState == ConnectionState.waiting ||
            itemsSnapshot.connectionState == ConnectionState.waiting) {
          return const AppLoading(
            message: 'جاري تحميل المشاريع وأسعارها...',
          );
        }

        final docs = (snapshot.data?.docs ??
                <QueryDocumentSnapshot<Map<String, dynamic>>>[])
            .where(
              (doc) =>
                  linkedOnly ? widget.projectIds.contains(doc.id) : true,
            )
            .where((doc) => _matches(doc.data()))
            .toList();

        if (docs.isEmpty) {
          return AppEmpty(
            message: linkedOnly
                ? 'لا توجد مشاريع مرتبطة بحسابك.'
                : 'لا توجد مشاريع حتى الآن.',
            icon: Icons.business_outlined,
          );
        }

        return ListView.separated(
          itemCount: docs.length,
          separatorBuilder: (_, __) => AppSpacing.verticalSm,
          itemBuilder: (context, index) => _buildProjectCard(
            docs[index],
            _itemsOfProject(itemsSnapshot.data, docs[index].id),
          ),
        );
      },
    );
  }

  Widget _buildProjectCard(
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> items,
  ) {
    final data = doc.data();
    final name = _text(data['name'], fallback: 'مشروع');
    final code = _text(data['code']);
    final planned = ProjectCosts.totalOf(data);
    final actual = ProjectCosts.actualTotalOf(data);

    final summary = PriceUpdateSummary.fromItems(
      items.map((item) => item.data()),
    );

    final refreshing = _refreshingProjectId == doc.id;
    final expanded = _expandedProjectId == doc.id;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: AppColors.qualityCostManager.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.business_outlined,
                  color: AppColors.qualityCostManager,
                ),
              ),
              AppSpacing.horizontalMd,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      code.isEmpty ? name : '$name — $code',
                      style: AppTextStyles.cardTitle,
                      overflow: TextOverflow.ellipsis,
                    ),
                    AppSpacing.verticalXs,
                    Text(
                      'المخطط: ${ProjectCosts.formatMoney(planned)}'
                      ' · الفعلي: ${ProjectCosts.formatMoney(actual)}',
                      style: AppTextStyles.small,
                    ),
                  ],
                ),
              ),
              if (refreshing)
                const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                AppStatusBadge(
                  text: summary.isFresh ? 'أسعار محدّثة' : 'تحتاج تحديثًا',
                  color: summary.isFresh
                      ? AppColors.success
                      : AppColors.warning,
                ),
            ],
          ),
          const Divider(height: 18),
          AppInfoRow(
            label: 'البنود بأسعار معتمدة',
            value: summary.itemsLabel,
            icon: Icons.inventory_2_outlined,
          ),
          AppInfoRow(
            label: 'آخر تحديث للأسعار',
            value: _lastUpdateLabel(summary.lastUpdatedAt),
            icon: Icons.update_outlined,
          ),
          if (summary.staleItems > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '${summary.staleItems} بندًا بلا تحديث أسعار حديث. '
                'راجع أسعاره ثم انشرها لضمان حساب تكلفة المشرف بالأسعار '
                'المعتمدة.',
                style: AppTextStyles.small.copyWith(color: AppColors.warning),
              ),
            ),
          AppSpacing.verticalSm,
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed:
                      refreshing ? null : () => _refreshProjectPrices(doc),
                  icon: const Icon(Icons.publish_outlined, size: 18),
                  label: const Text('نشر الأسعار المعتمدة'),
                ),
              ),
              AppSpacing.horizontalSm,
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => setState(() {
                    _expandedProjectId =
                        _expandedProjectId == doc.id ? null : doc.id;
                  }),
                  icon: Icon(
                    expanded ? Icons.expand_less : Icons.unfold_more_outlined,
                    size: 18,
                  ),
                  label: Text(expanded ? 'إخفاء البنود' : 'أسعار البنود'),
                ),
              ),
            ],
          ),
          if (expanded) ...[
            AppSpacing.verticalSm,
            if (items.isEmpty)
              Text(
                'لا توجد بنود في هذا المشروع بعد.',
                style: AppTextStyles.small,
              )
            else
              for (final item in items) _buildItemRow(item, doc.id),
          ],
        ],
      ),
    );
  }

  String _lastUpdateLabel(DateTime? date) {
    if (date == null) return 'لم يُسجَّل بعد';

    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  Widget _buildItemRow(
    QueryDocumentSnapshot<Map<String, dynamic>> item,
    String projectId,
  ) {
    final data = item.data();
    final name = _text(
      data['name'],
      fallback: _text(data['typeName'], fallback: 'بند'),
    );
    final unit = _text(data['unit']);
    final planned = ProjectCosts.totalOf(data);
    final actual = ProjectCosts.actualTotalOf(data);
    final info = PriceUpdateInfo.fromData(data);

    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  unit.isEmpty ? name : '$name — $unit',
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  'مخطط: ${ProjectCosts.formatMoney(planned)}'
                  ' · فعلي: ${ProjectCosts.formatMoney(actual)}'
                  ' · ${info.label}',
                  style: AppTextStyles.small,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          AppSpacing.horizontalSm,
          TextButton.icon(
            onPressed: () => _openItemPrices(item, projectId),
            icon: const Icon(Icons.edit_outlined, size: 16),
            label: const Text('تحرير'),
          ),
        ],
      ),
    );
  }
}
