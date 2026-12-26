import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/constants/unit_analysis_prices.dart';
import '../../core/services/cost_prices.dart';
import '../../core/services/unit_analysis_import.dart';
import '../../core/services/project_cost_sync.dart';
import '../../core/services/project_access.dart';
import '../../core/services/governorate_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/cost_lines.dart';
import '../../core/utils/costs.dart';
import '../../core/widgets/app_widgets.dart';

import 'price_import_dialog.dart';
import 'project_cost_excel_import_page.dart';
import 'project_items_prices_page.dart';

/// ============================================================
/// استيراد جدول أسعار التكاليف على مستوى المشروع
/// ============================================================
///
/// مدير التكلفة والإنتاج يلصق جدول التحليل مرة واحدة، فيُوزَّع على بنود
/// المشروع كلها بحسب اسم كل سطر:
///   • المهنة + المصاريف        → العمالة
///   • المعدة + الإهلاك         → المعدات
///   • ديزل/بترول/غاز/قاز/زيت   → المحروقات
///   • بقية عمود المحروقات      → المواد
///
/// الأسطر التي لا يقابلها بند في المشروع تُعرض في نهاية الاستيراد
/// ليضيفها المدير يدويًا داخل بندها.
class ProjectPricesPage extends StatefulWidget {
  /// المشاريع المرتبطة بالمدير، بعد تقاطعها مع نطاق الوصول الموثوق.
  final List<String> projectIds;
  final ProjectAccess access;

  const ProjectPricesPage({
    super.key,
    this.projectIds = const <String>[],
    required this.access,
  });

  @override
  State<ProjectPricesPage> createState() => _ProjectPricesPageState();
}

class _ProjectPricesPageState extends State<ProjectPricesPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _tableController = TextEditingController();

  String _search = '';
  bool _applying = false;

  /// معرّف المشروع الجاري استيراد تكاليفه بضغطة واحدة.
  String? _importingProjectId;

  /// تقدّم الاستيراد: «٣ / ١٢».
  String? _progress;

  /// Cache the authoritative governorate lookup for project cards. The
  /// governorateId on each project, not its legacy display name, determines
  /// whether the Sanaa-only reference import is offered.
  final Map<String, Future<bool>> _sanaaByGovernorateId = <String, Future<bool>>{};

  Future<bool> _isSanaaProjectData(Map<String, dynamic> project) {
    final governorateId = _text(project['governorateId']);
    if (governorateId.isEmpty) return Future<bool>.value(false);
    return _sanaaByGovernorateId.putIfAbsent(governorateId, () async {
      final name = await GovernorateNames.resolveById(governorateId);
      return GovernorateNames.isSanaa(name);
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _tableController.dispose();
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

  /// استيراد أسعار التحليل لكل بنود مشروع بضغطة واحدة (بلا لصق).
  Future<void> _importAnalysisForProject(
    Map<String, dynamic> project,
    String projectId,
  ) async {
    if (_applying || _importingProjectId != null) return;
    try {
      final projectDoc =
          await _firestore.collection('projects').doc(projectId).get();
      final actualGovernorateName = await GovernorateNames.resolveById(
        _text(projectDoc.data()?['governorateId']),
      );
      if (!GovernorateNames.isSanaa(actualGovernorateName)) {
        AppWidgets.showWarning(
          context,
          'جدول تحليل التكاليف المرجعي الحالي مخصص لمشاريع صنعاء فقط.',
        );
        return;
      }
    } catch (e) {
      AppWidgets.showError(context, 'تعذر التحقق من محافظة المشروع: $e');
      return;
    }

    final user = _auth.currentUser;
    if (user == null) {
      AppWidgets.showError(context, 'انتهت جلسة تسجيل الدخول.');
      return;
    }

    final name = _text(project['name'], fallback: 'المشروع');

    final confirmed = await AppWidgets.showConfirmDialog(
      context: context,
      title: 'استيراد التكاليف لكل بنود المشروع',
      message: 'سيُطبَّق جدول تحليل الوحدة ($unitAnalysisYear) على '
          'كل بنود «$name»: '
          '$unitAnalysisRawMaterialsCount مواد أولية، '
          '$unitAnalysisNonRawMaterialsCount غير أولية، '
          '$unitAnalysisEquipmentCount معدة، '
          '$unitAnalysisLaborCount مهنة، '
          '$unitAnalysisDriversSupervisorsCount سائق/مشرف، '
          '$unitAnalysisOtherExpensesCount مصروفات أخرى.\n\n'
          'السطر الموجود يُحدَّث سعره، وغير الموجود يُضاف بلا كميات '
          '(التكلفة صفر حتى يدخل المشرف كمياته).',
      confirmText: 'استيراد للكل',
    );

    if (!confirmed) return;

    setState(() {
      _importingProjectId = projectId;
      _progress = null;
    });

    try {
      final result = await UnitAnalysisImporter.importToProject(
        projectId: projectId,
        userId: user.uid,
        onProgress: (done, total) {
          if (!mounted) return;
          setState(() => _progress = '$done / $total');
        },
      );

      ProjectCostTotals? totals;
      try {
        totals = await ProjectCostSync.applyTotals(projectId);
      } catch (e) {
        debugPrint('تعذرت مزامنة تكاليف المشروع: $e');
      }

      if (!mounted) return;
      setState(() => _importingProjectId = null);

      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('نتيجة استيراد التكاليف'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Text(
                <String>[
                  'حُدِّث ${result.itemsUpdated} بندًا من '
                      '${result.totalItems} في المشروع.',
                  if (result.updatedPrices > 0)
                    'أسعار محدَّثة: ${result.updatedPrices}',
                  if (result.addedLines > 0)
                    'أسطر مضافة بلا كميات: ${result.addedLines}',
                  if (result.itemsUpdated == 0)
                    'كل البنود كانت تحتوي أسطر التحليل بأسعارها.',
                  if (result.failedItems > 0)
                    'تعذر استيراد ${result.failedItems} بندًا؛ '
                        'أعد المحاولة له لاحقًا.',
                  if (totals != null)
                    'إجمالي تكلفة المشروع: '
                        '${ProjectCosts.formatMoney(totals.displayTotal)}',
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
      setState(() => _importingProjectId = null);
      AppWidgets.showError(
        context,
        'تعذر استيراد التكاليف لكل البنود:\n$e',
      );
    }
  }

  Future<void> _importFor(
    Map<String, dynamic> project,
    String projectId,
  ) async {
    if (_applying) return;

    final user = _auth.currentUser;
    if (user == null) {
      AppWidgets.showError(context, 'انتهت جلسة تسجيل الدخول.');
      return;
    }

    _tableController.clear();

    final entries = await showDialog<List<PriceEntry>>(
      context: context,
      builder: (_) => PriceImportDialog(
        controller: _tableController,
        title: 'تحديث أسعار المشروع من جدول',
        subtitle:
            'الصق جدول التحليل. تُوزَّع الأسعار على بنود المشروع كلها '
            'بحسب اسم كل سطر: المهنة ← العمالة، المعدة ← المعدات، '
            'ديزل/بترول/غاز/قاز/زيت ← المحروقات، وبقية المواد ← المواد، '
            'وكل سطر يُصنَّف في أحد الأقسام الستة ويمكن تعديل قسمه قبل '
            'التطبيق.',
      ),
    );

    if (entries == null || entries.isEmpty) return;

    // معاينة سريعة للتوزيع قبل الحفظ.
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('تأكيد تحديث الأسعار'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'سيُطبَّق ${entries.length} سعرًا على كل بنود المشروع.'
                  '\nالأسعار القديمة تُستبدل، وتُعاد تكلفة البنود والمشروع.',
                  style: AppTextStyles.bodySecondary,
                ),
                AppSpacing.verticalSm,
                for (final kind in CostLineKind.values)
                  if (entries.any((entry) => entry.kind == kind))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        '${_kindLabel(kind)}: '
                        '${entries.where((e) => e.kind == kind).length} سطرًا',
                        style: AppTextStyles.small,
                      ),
                    ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('تطبيق'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() => _applying = true);

    try {
      final result = await CostPrices.applyToProject(
        projectId: projectId,
        entries: entries,
        userId: user.uid,
        projectName: _text(project['name']),
      );

      ProjectCostTotals? totals;
      try {
        totals = await ProjectCostSync.applyTotals(projectId);
      } catch (e) {
        debugPrint('تعذرت مزامنة تكاليف المشروع: $e');
      }

      if (!mounted) return;
      setState(() => _applying = false);

      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('نتيجة الاستيراد'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Text(
                <String>[
                  'حُدِّث ${result.updatedLines} سعرًا في '
                      '${result.itemsTouched} بندًا من ${result.totalItems}.',
                  if (totals != null)
                    'إجمالي تكلفة المشروع: '
                        '${ProjectCosts.formatMoney(totals.displayTotal)}',
                  if (result.unmatched.isNotEmpty)
                    'أسطر بلا بند مطابق (${result.unmatched.length}):\n'
                        '${result.unmatched.take(12).join('، ')}',
                ].join('\n\n'),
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
      setState(() => _applying = false);
      AppWidgets.showError(context, 'تعذر استيراد الأسعار:\n$e');
    }
  }

  String _kindLabel(CostLineKind kind) {
    switch (kind) {
      case CostLineKind.rawMaterial:
        return 'تكاليف المواد الأولية';
      case CostLineKind.nonRawMaterial:
        return 'تكاليف المواد غير الأولية';
      case CostLineKind.equipment:
        return 'مصروفات المعدات';
      case CostLineKind.labor:
        return 'تكلفة أجور العمالة';
      case CostLineKind.driversSupervisors:
        return 'تكاليف أجور السائقين والمشرفين';
      case CostLineKind.otherExpense:
        return 'مصروفات أخرى غير المواد والأجور';
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: 'تعديل وتحديث أسعار التكاليف',
      showBackButton: true,
      child: AppPage(
        scrollable: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AppPageHeader(
              title: 'تعديل وتحديث أسعار التكاليف',
              subtitle:
                  'حدّد المشروع ثم اضغط «تحديث الأسعار من جدول تلصقه» لتحديث '
                  'الأقسام الستة (المواد، المواد غير الأولية، المعدات، العمالة، '
                  'السائقون والمشرفون، المصروفات الأخرى) في كل بنود المشروع '
                  'دفعة واحدة، أو «تعديل أسعار البنود» لتعديل بند بند.',
              icon: Icons.price_change_outlined,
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
            if (_applying)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: AppLoading(message: 'جاري تطبيق الأسعار على البنود...'),
              ),
            if (_importingProjectId != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  'جارٍ استيراد التكاليف لكل البنود: '
                  '${_progress ?? '...'}',
                  style: AppTextStyles.small,
                  textAlign: TextAlign.center,
                ),
              ),
            Expanded(
              child: StreamBuilder<
                  List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
                stream: widget.access.projectsStream(
                  _firestore.collection('projects'),
                ),
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return AppError(
                      message: 'تعذر تحميل المشاريع:\n${snapshot.error}',
                      onRetry: () => setState(() {}),
                    );
                  }

                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const AppLoading(message: 'جاري تحميل المشاريع...');
                  }

                  final docs = (snapshot.data ??
                          <QueryDocumentSnapshot<Map<String, dynamic>>>[])
                      // الجدول صار لكل مشروع: إذا حُدِّدت مشاريع فالالتزام
                      // بها حتى للحسابات غير المقيدة (المدير العام)، فلا
                      // تظهر مشاريع أخرى في جدول مشروع واحد.
                      // جدول لكل مشروع: القائمة الممرَّرة تُقيّد المشاريع،
                      // ولا تُعرض مشاريع أخرى إلا للمدير العام بلا تقييد.
                      .where(
                        (doc) => widget.projectIds.isNotEmpty
                            ? widget.projectIds.contains(doc.id)
                            : widget.access.unrestricted,
                      )
                      .where((doc) => _matches(doc.data()))
                      .toList();

                  if (docs.isEmpty) {
                    return const AppEmpty(
                      message: 'لا توجد مشاريع مطابقة.',
                      icon: Icons.business_outlined,
                    );
                  }

                  return ListView.separated(
                    itemCount: docs.length,
                    separatorBuilder: (_, __) => AppSpacing.verticalSm,
                    itemBuilder: (context, index) {
                      final doc = docs[index];
                      final data = doc.data();

                      final name = _text(data['name'], fallback: 'مشروع');
                      final code = _text(data['code']);

                      final Future<bool> sanaaProject =
                          _isSanaaProjectData(data);
                      final bool busy =
                          _applying || _importingProjectId != null;

                      return AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: AppColors.qualityCostManager
                                        .withValues(alpha: 0.10),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: const Icon(
                                    Icons.table_chart_outlined,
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
                                        code.isEmpty
                                            ? name
                                            : '$name — $code',
                                        style: AppTextStyles.cardTitle,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      AppSpacing.verticalXs,
                                      const Text(
                                        'حدّث أسعار الأقسام الستة لكل بنود '
                                        'المشروع من جدول واحد، أو افتح البنود '
                                        'لتعديل أسعار بند بند.',
                                        style: AppTextStyles.bodySecondary,
                                      ),
                                    ],
                                  ),
                                ),
                                if (_importingProjectId == doc.id)
                                  const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                              ],
                            ),
                            AppSpacing.verticalSm,
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: <Widget>[
                                OutlinedButton.icon(
                                  onPressed: busy
                                      ? null
                                      : () => Navigator.push(
                                            context,
                                            MaterialPageRoute<void>(
                                              builder: (_) =>
                                                  ProjectCostExcelImportPage(
                                                projectId: doc.id,
                                                projectName: name,
                                                access: widget.access,
                                              ),
                                            ),
                                          ),
                                  icon: const Icon(
                                    Icons.upload_file_outlined,
                                    size: 18,
                                  ),
                                  label: const Text('استيراد ملف Excel'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: busy
                                      ? null
                                      : () => _importFor(data, doc.id),
                                  icon: const Icon(
                                    Icons.find_in_page_outlined,
                                    size: 18,
                                  ),
                                  label: const Text(
                                    'تحديث الأسعار من جدول تلصقه',
                                  ),
                                ),
                                FutureBuilder<bool>(
                                  future: sanaaProject,
                                  builder: (context, scopeSnapshot) {
                                    if (scopeSnapshot.data != true) {
                                      return const SizedBox.shrink();
                                    }
                                    return OutlinedButton.icon(
                                      onPressed: busy
                                          ? null
                                          : () => _importAnalysisForProject(
                                                data,
                                                doc.id,
                                              ),
                                      icon: const Icon(
                                        Icons.download_for_offline_outlined,
                                        size: 18,
                                      ),
                                      label: const Text(
                                        'استيراد أسعار التحليل المرجعي',
                                      ),
                                    );
                                  },
                                ),
                                TextButton.icon(
                                  onPressed: busy
                                      ? null
                                      : () => Navigator.push(
                                            context,
                                            MaterialPageRoute(
                                              builder: (_) =>
                                                  ProjectItemsPricesPage(
                                                projectId: doc.id,
                                                projectName: name,
                                              ),
                                            ),
                                          ),
                                  icon: const Icon(Icons.list_alt, size: 18),
                                  label: const Text('تعديل أسعار البنود'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
