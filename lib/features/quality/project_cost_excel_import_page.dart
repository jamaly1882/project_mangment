import 'package:flutter/material.dart';

import '../../core/services/excel_boq_parser.dart';
import '../../core/services/media_picker_service.dart';
import '../../core/services/project_access.dart';
import '../../core/services/project_cost_breakdown_import.dart';
import '../../core/services/project_cost_excel_import.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/cost_lines.dart';
import '../../core/utils/costs.dart';
import '../../core/widgets/app_widgets.dart';

// =============================================================
// استيراد الكلفة إلى بنود مشروع واحد — مدير التكلفة والإنتاج
// =============================================================
// المشروع ثابت من الصفحة السابقة. الملف يُقرأ محليًا، ثم تُعرض المطابقات
// قبل أي كتابة. لا يوجد اختيار مشروع آخر ولا جدول أسعار مرجعي مضمّن.
//
// وضعان يُكتشفان تلقائيًا من الملف:
//   • كلفة تفصيلية: ملف «التكلفة التقديرية والموازنة» بأوراقه
//     (بنود العقد، المواد الأولية وغير الأولية، المعدات، أجور
//     السائقين، العمالة، المصروفات الأخرى) — يُستورد كل سطر تكلفة
//     إلى أقسام البنود الستة مع تحديث مجاميع المشروع.
//   • أسعار فقط: قالب جدول الكميات (اسم البند/السعر/الإجمالي) —
//     يُحدّث سعر الوحدة والإجمالي دون مس الكميات أو قيمة العقد.
// =============================================================

class ProjectCostExcelImportPage extends StatefulWidget {
  const ProjectCostExcelImportPage({
    super.key,
    required this.projectId,
    required this.projectName,
    required this.access,
  });

  final String projectId;
  final String projectName;
  final ProjectAccess access;

  @override
  State<ProjectCostExcelImportPage> createState() =>
      _ProjectCostExcelImportPageState();
}

class _ProjectCostExcelImportPageState
    extends State<ProjectCostExcelImportPage> {
  // وضع الأسعار فقط.
  BoqParseResult? _parseResult;
  List<ProjectCostExcelMatch> _matches = <ProjectCostExcelMatch>[];

  // وضع الكلفة التفصيلية.
  CostBreakdownParseResult? _breakdown;
  List<CostBreakdownMatch> _breakdownMatches = <CostBreakdownMatch>[];
  final Map<CostLineKind, double> _breakdownTotals =
      <CostLineKind, double>{};

  int _projectItemsCount = 0;

  bool _pickingFile = false;
  bool _loadingMatches = false;
  bool _saving = false;

  bool get _breakdownMode => _breakdown != null && _breakdown!.ok;

  int get _matchedCount => _breakdownMode
      ? _breakdownMatches.where((match) => match.canImport).length
      : _matches.where((match) => match.canImport).length;

  int get _unmatchedCount =>
      (_breakdownMode ? _breakdownMatches.length : _matches.length) -
      _matchedCount;

  bool get _busy => _pickingFile || _loadingMatches || _saving;

  Future<void> _pickFile() async {
    if (!widget.access.allows(widget.projectId)) {
      AppWidgets.showError(
        context,
        'هذا المشروع خارج نطاق صلاحيتك.',
      );
      return;
    }
    if (_busy) return;

    setState(() => _pickingFile = true);
    try {
      final PickedFileBytes? picked =
          await MediaPickerService.instance.pickFileBytes(
        allowedExtensions: <String>['xlsx', 'xls', 'xlsm'],
      );
      if (picked == null) return;

      final BoqParseResult result = ExcelBoqParser.parseBytes(
        picked.data,
        fileName: picked.name,
      );
      if (!mounted) return;

      // ملف الكلفة التفصيلية: أوراق الأقسام الستة وبنود العقد.
      final CostBreakdownParseResult breakdown =
          CostBreakdownExcelParser.parseSheets(result.rawSheets);
      if (breakdown.ok) {
        await _applyBreakdown(result, breakdown);
        return;
      }

      final BoqParsedSheet? sheet = result.selectedSheet;
      if (!result.ok || sheet == null || sheet.items.isEmpty) {
        setState(() {
          _parseResult = result;
          _matches = <ProjectCostExcelMatch>[];
          _breakdown = null;
          _breakdownMatches = <CostBreakdownMatch>[];
          _projectItemsCount = 0;
        });
        AppWidgets.showError(
          context,
          result.errorMessage.isNotEmpty
              ? result.errorMessage
              : 'لم يُعثر على بنود صالحة. تأكد من أن الملف يحتوي على أوراق '
                  'التكلفة (بنود العقد والمواد والأجور والمعدات) أو قالب '
                  'جدول الكميات باسم البند والسعر والإجمالي.',
        );
        return;
      }

      await _applyResult(result);
    } catch (e) {
      if (!mounted) return;
      AppWidgets.showError(context, 'تعذر فتح ملف Excel:\n$e');
    } finally {
      if (mounted) setState(() => _pickingFile = false);
    }
  }

  // ============================================================
  // وضع الكلفة التفصيلية
  // ============================================================

  Future<void> _applyBreakdown(
    BoqParseResult result,
    CostBreakdownParseResult breakdown,
  ) async {
    setState(() {
      _parseResult = result;
      _breakdown = breakdown;
      _breakdownMatches = <CostBreakdownMatch>[];
      _projectItemsCount = 0;
      _loadingMatches = true;
    });

    try {
      // هذا الاستعلام مقيد بمعرّف المشروع المختار فقط.
      final List<ProjectCostExcelItem> projectItems =
          await ProjectCostExcelImportService.loadProjectItems(
        widget.projectId,
      );

      final List<CostBreakdownMatch> matches =
          CostBreakdownExcelParser.matchGroups(breakdown.groups, projectItems);

      final Map<CostLineKind, double> totals = <CostLineKind, double>{};
      for (final CostBreakdownMatch match in matches) {
        if (!match.canImport) continue;
        match.group.lines
            .forEach((CostLineKind kind, List<Map<String, dynamic>> _) {
          totals[kind] =
              (totals[kind] ?? 0) + match.group.totalOf(kind);
        });
      }

      if (!mounted) return;
      setState(() {
        _breakdownMatches = matches;
        _breakdownTotals
          ..clear()
          ..addAll(totals);
        _projectItemsCount = projectItems.length;
        _loadingMatches = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingMatches = false);
      AppWidgets.showError(
        context,
        'تعذر مطابقة ملف الكلفة مع بنود المشروع:\n$e',
      );
    }
  }

  Future<void> _saveBreakdown() async {
    if (_matchedCount == 0 || _busy) {
      AppWidgets.showWarning(
        context,
        'لا توجد بنود مطابقة وجاهزة للحفظ.',
      );
      return;
    }

    final double grandTotal = _breakdownTotals.values
        .fold<double>(0, (double sum, value) => sum + value);

    final bool confirmed = await AppWidgets.showConfirmDialog(
      context: context,
      title: 'تأكيد استيراد الكلفة التفصيلية',
      message: 'سيتم تحديث كلفة ${_matchedCount} بندًا في '
          '«${widget.projectName}» من ملف التكلفة:\n\n'
          '• الأقسام الموجودة في الملف (المواد الأولية وغير الأولية '
          'والمعدات وأجور السائقين والعمالة والمصروفات الأخرى) تُستبدل '
          'بأسطرها من الملف.\n'
          '• الأقسام الغائبة عن الملف تبقى كما هي.\n\n'
          'الإجمالي المستورد: ${ProjectCosts.formatMoney(grandTotal)}\n\n'
          'لن يتم إنشاء أو حذف بنود، ولن تتغير الكميات أو مدة العقد أو '
          'قيمة العقد.',
      confirmText: 'استيراد الكلفة',
    );
    if (!confirmed || !mounted) return;

    setState(() => _saving = true);
    try {
      final CostBreakdownImportResult result =
          await CostBreakdownImportService.importMatches(
        projectId: widget.projectId,
        matches: _breakdownMatches,
        fileName: _parseResult?.fileName ?? '',
      );

      if (!mounted) return;
      setState(() {
        _parseResult = null;
        _breakdown = null;
        _breakdownMatches = <CostBreakdownMatch>[];
        _breakdownTotals.clear();
        _projectItemsCount = 0;
      });

      await showDialog<void>(
        context: context,
        builder: (dialogContext) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('نتيجة استيراد الكلفة'),
            content: SingleChildScrollView(
              child: Text(
                <String>[
                  'تم تحديث كلفة ${result.updatedItems} بندًا من '
                      '${result.totalProjectItems} بندًا في المشروع '
                      '(${result.updatedLines} سطر تكلفة).',
                  if (result.projectTotalsSynced)
                    'تم تحديث مجاميع تكاليف المشروع من بنوده.'
                  else
                    'تم حفظ البنود لكن تعذرت مزامنة مجاميع المشروع.',
                  if (result.unmatched.isNotEmpty)
                    'بنود لم تُحفظ (${result.unmatched.length}):\n'
                        '${result.unmatched.join('\n')}',
                  'لم يتم إنشاء أو حذف بنود أو تغيير قيمة العقد.',
                ].join('\n\n'),
                style: AppTextStyles.body,
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('حسنًا'),
              ),
            ],
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      AppWidgets.showError(context, 'تعذر حفظ الاستيراد:\n$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // ============================================================
  // وضع الأسعار فقط
  // ============================================================

  Future<void> _applyResult(BoqParseResult result) async {
    setState(() {
      _parseResult = result;
      _matches = <ProjectCostExcelMatch>[];
      _projectItemsCount = 0;
      _loadingMatches = true;
    });

    try {
      // هذا الاستعلام مقيد بمعرّف المشروع المختار فقط.
      final List<ProjectCostExcelItem> projectItems =
          await ProjectCostExcelImportService.loadProjectItems(
        widget.projectId,
      );
      final BoqParsedSheet? sheet = result.selectedSheet;
      if (sheet == null) {
        throw Exception('لم يتم العثور على ورقة Excel صالحة.');
      }

      final List<ProjectCostExcelMatch> matches =
          ProjectCostExcelImportService.matchRows(
        sheet.items,
        projectItems,
        // محلل BOQ يولّد كودًا تسلسليًا عند غياب عمود كود؛ في هذه الحالة
        // نعتمد على الاسم فقط ولا نطابق الأرقام التسلسلية عشوائيًا.
        hasCodeColumn: sheet.columnMapping.codeColumn != null,
      );

      if (!mounted) return;
      setState(() {
        _matches = matches;
        _projectItemsCount = projectItems.length;
        _loadingMatches = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingMatches = false);
      AppWidgets.showError(
        context,
        'تعذر مطابقة الملف مع بنود المشروع:\n$e',
      );
    }
  }

  Future<void> _save() async {
    if (_matchedCount == 0 || _busy) {
      AppWidgets.showWarning(
        context,
        'لا توجد صفوف مطابقة وجاهزة للحفظ.',
      );
      return;
    }

    final confirmed = await AppWidgets.showConfirmDialog(
      context: context,
      title: 'تأكيد استيراد تكاليف المشروع',
      message: 'سيتم تحديث ${_matchedCount} بندًا في «${widget.projectName}» '
          'من ملف Excel. الصفوف غير المطابقة لن تُحفظ.\n\n'
          'لن يتم إنشاء أو حذف بنود، ولن تتغير الكميات أو مدة العقد أو قيمة العقد.',
      confirmText: 'حفظ المطابقات',
    );
    if (!confirmed || !mounted) return;

    setState(() => _saving = true);
    try {
      final ProjectCostExcelImportResult result =
          await ProjectCostExcelImportService.importMatches(
        projectId: widget.projectId,
        matches: _matches,
        fileName: _parseResult?.fileName ?? '',
      );

      if (!mounted) return;
      setState(() {
        _parseResult = null;
        _matches = <ProjectCostExcelMatch>[];
        _projectItemsCount = 0;
      });

      await showDialog<void>(
        context: context,
        builder: (dialogContext) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('نتيجة استيراد Excel'),
            content: SingleChildScrollView(
              child: Text(
                <String>[
                  'تم تحديث ${result.updatedItems} بندًا من '
                      '${result.totalProjectItems} بندًا في المشروع.',
                  if (result.unmatched.isNotEmpty)
                    'صفوف لم تُحفظ (${result.unmatched.length}):\n'
                        '${result.unmatched.join('\n')}',
                  if (!result.summarySynced)
                    'تم حفظ البنود لكن تعذرت مزامنة ملخص جدول الكميات.',
                  'لم يتم إنشاء أو حذف بنود أو تغيير قيمة العقد.',
                ].join('\n\n'),
                style: AppTextStyles.body,
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('حسنًا'),
              ),
            ],
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      AppWidgets.showError(context, 'تعذر حفظ الاستيراد:\n$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.access.isResolved) {
      return AppScaffold(
        title: 'استيراد كلفة المشروع',
        showBackButton: true,
        child: const AppLoading(message: 'جاري التحقق من صلاحية المشروع...'),
      );
    }
    if (!widget.access.allows(widget.projectId)) {
      return AppScaffold(
        title: 'استيراد كلفة المشروع',
        showBackButton: true,
        child: const AppError(
          message: 'هذا المشروع خارج نطاق صلاحيتك أو غير مسند إلى حسابك.',
        ),
      );
    }

    final String projectName = widget.projectName.trim().isEmpty
        ? 'المشروع المختار'
        : widget.projectName;
    final BoqParseResult? parseResult = _parseResult;
    final bool breakdownMode = _breakdownMode;
    final bool hasPreview = parseResult != null && !_loadingMatches;
    final bool showSaveBar =
        hasPreview && (breakdownMode || _matches.isNotEmpty);

    return AppScaffold(
      title: 'استيراد كلفة المشروع من Excel',
      showBackButton: true,
      // الشريط السفلي الثابت: زر الاستيراد ظاهر دائمًا مهما طالت
      // المعاينة — لا حاجة للنزول داخل القائمة للضغط عليه.
      bottomBar: showSaveBar ? _buildStickySaveBar(breakdownMode) : null,
      child: AppPage(
        scrollable: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            AppPageHeader(
              title: projectName,
              subtitle: breakdownMode
                  ? 'ملف الكلفة التفصيلية مقروء — راجع الأقسام '
                      'والمطابقة ثم احفظ.'
                  : 'اختر ملف الكلفة الذي يحتوي كل الأقسام (بنود العقد '
                      'والمواد الأولية وغير الأولية والمعدات وأجور السائقين '
                      'والعمالة والمصروفات الأخرى) في ورقة واحدة أو عدة '
                      'أوراق، أو قالب الأسعار. تظهر المعاينة قبل الحفظ.',
              icon: Icons.upload_file_outlined,
            ),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    'ملف الكلفة التقديرية: بنود العقد + المواد الأولية '
                    'وغير الأولية + المعدات + أجور السائقين + العمالة '
                    '+ المصروفات الأخرى — في ورقة واحدة أو عدة أوراق.',
                    style: AppTextStyles.bodySecondary,
                  ),
                  AppSpacing.verticalSm,
                  AppButton(
                    label: _pickingFile
                        ? 'جارٍ قراءة ملف Excel...'
                        : 'اختيار ملف Excel',
                    icon: Icons.file_upload_outlined,
                    expanded: true,
                    loading: _pickingFile,
                    onPressed: _busy ? null : _pickFile,
                  ),
                  if (parseResult != null) ...<Widget>[
                    AppSpacing.verticalSm,
                    Text(
                      'الملف: ${parseResult.fileName}'
                      '${parseResult.detectedFormat.isEmpty ? '' : ' — ${parseResult.detectedFormat}'}',
                      style: AppTextStyles.small,
                    ),
                  ],
                ],
              ),
            ),
            AppSpacing.verticalMd,
            if (_loadingMatches)
              const AppLoading(
                  message: 'جاري مطابقة الملف مع بنود المشروع...')
            else if (parseResult == null)
              const AppEmpty(
                icon: Icons.table_view_outlined,
                message: 'اختر ملف Excel لعرض المعاينة. لن يتم أي حفظ قبل تأكيدك.',
              )
            else
              // المعاينة كاملة داخل قائمة تمرير واحدة: بطاقات الملخص
              // والمجاميع ثم بطاقات البنود، وشريط الاستيراد السفلي
              // يبقى ثابتًا فوقها.
              Expanded(
                child: _buildPreviewList(breakdownMode),
              ),
          ],
        ),
      ),
    );
  }

  // ============================================================
  // قائمة المعاينة + الشريط السفلي الثابت
  // ============================================================

  /// قائمة المعاينة الواحدة: بطاقات الملخص أولًا (تُمرَّر مع البقية)
  /// ثم بطاقة كل بند، أو رسالة فارغة إن لم تُقرأ أي بنود.
  Widget _buildPreviewList(bool breakdownMode) {
    final int matchCount =
        breakdownMode ? _breakdownMatches.length : _matches.length;

    // الوضع القديم بلا صفوف: رسالة فارغة فقط كما كان سابقًا.
    if (!breakdownMode && matchCount == 0) {
      return ListView(
        children: const <Widget>[
          AppEmpty(
            icon: Icons.search_off_outlined,
            message: 'لا توجد صفوف بنود مقروءة في الملف.',
          ),
        ],
      );
    }

    final List<Widget> leading = breakdownMode
        ? <Widget>[
            _buildBreakdownStatsCard(),
            _buildBreakdownTotalsCard(),
          ]
        : <Widget>[_buildLegacyStatsCard()];
    final bool hasMatches = matchCount > 0;
    final int itemCount = leading.length + (hasMatches ? matchCount : 1);

    return ListView.separated(
      itemCount: itemCount,
      separatorBuilder: (_, __) => AppSpacing.verticalSm,
      itemBuilder: (context, index) {
        if (index < leading.length) {
          return leading[index];
        }
        if (!hasMatches) {
          return AppEmpty(
            icon: Icons.search_off_outlined,
            message: breakdownMode
                ? 'لا توجد بنود تكلفة مقروءة في الملف.'
                : 'لا توجد صفوف بنود مقروءة في الملف.',
          );
        }
        final int matchIndex = index - leading.length;
        return breakdownMode
            ? _buildBreakdownMatchCard(_breakdownMatches[matchIndex])
            : _buildMatchCard(_matches[matchIndex]);
      },
    );
  }

  /// شريط الاستيراد الثابت أسفل الصفحة: ملخص الجاهزية وزر الاستيراد
  /// والتنبيه، ظاهرة دائمًا دون الحاجة للنزول داخل قائمة المعاينة.
  Widget _buildStickySaveBar(bool breakdownMode) {
    final String label = breakdownMode
        ? (_matchedCount == 0
            ? 'لا توجد بنود جاهزة للحفظ'
            : 'استيراد كلفة $_matchedCount بندًا')
        : (_matchedCount == 0
            ? 'لا توجد صفوف جاهزة للحفظ'
            : 'حفظ تكاليف $_matchedCount بندًا');

    return Material(
      color: AppColors.surface,
      elevation: 10,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                'جاهزة للحفظ: $_matchedCount  |  غير المطابقة: $_unmatchedCount',
                style: AppTextStyles.small,
                textAlign: TextAlign.center,
              ),
              AppSpacing.verticalSm,
              AppButton(
                label: label,
                icon: Icons.save_outlined,
                expanded: true,
                loading: _saving,
                onPressed: _matchedCount == 0 || _busy
                    ? null
                    : (breakdownMode ? _saveBreakdown : _save),
              ),
              AppSpacing.verticalSm,
              Text(
                breakdownMode
                    ? 'الحفظ يستبدل أقسام الملف في البنود المطابقة فقط، '
                        'ولا ينشئ أو يحذف بنودًا ولا يغيّر الكميات أو قيمة العقد.'
                    : 'الحفظ يطبّق على البنود المطابقة في هذا المشروع فقط، '
                        'ولا ينشئ أو يحذف بنودًا ولا يغيّر الكميات أو قيمة العقد.',
                style: AppTextStyles.small,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ============================================================
  // معاينة الكلفة التفصيلية
  // ============================================================

  /// بطاقة ملخص قراءة الملف (أعداد البنود والأسطر والمطابقة + تحذيرات
  /// المحلل) — تظهر أول عنصر داخل قائمة المعاينة.
  Widget _buildBreakdownStatsCard() {
    final CostBreakdownParseResult breakdown = _breakdown!;

    return AppCard(
      color: AppColors.info.withValues(alpha: 0.06),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'بنود الملف: ${breakdown.groups.length}  |  '
            'أسطر التكلفة: ${breakdown.lineCount}  |  '
            'بنود المشروع: $_projectItemsCount  |  '
            'جاهزة للحفظ: $_matchedCount  |  '
            'غير المطابقة: $_unmatchedCount',
            style: AppTextStyles.body,
          ),
          if (breakdown.warnings.isNotEmpty) ...<Widget>[
            AppSpacing.verticalXs,
            Text(
              breakdown.warnings.join('\n'),
              style: AppTextStyles.small.copyWith(
                color: AppColors.warning,
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// بطاقة مجاميع الأقسام الستة المستوردة — ثاني عنصر في قائمة المعاينة.
  Widget _buildBreakdownTotalsCard() {
    final CostBreakdownParseResult breakdown = _breakdown!;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('مجاميع الأقسام المستوردة', style: AppTextStyles.sectionTitle),
          AppSpacing.verticalSm,
          for (final CostLineSchema schema in CostLineSchema.ordered)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: <Widget>[
                  Icon(
                    breakdown.foundCategories.contains(schema.kind)
                        ? Icons.check_circle
                        : Icons.remove_circle_outline,
                    size: 18,
                    color: breakdown.foundCategories.contains(schema.kind)
                        ? AppColors.success
                        : AppColors.textLight,
                  ),
                  AppSpacing.horizontalSm,
                  Expanded(
                    child: Text(
                      schema.title,
                      style: AppTextStyles.bodySecondary,
                    ),
                  ),
                  Text(
                    ProjectCosts.formatMoney(
                      _breakdownTotals[schema.kind] ?? 0,
                    ),
                    style: AppTextStyles.body.copyWith(
                      fontWeight: FontWeight.bold,
                      color: schema.categoryColor,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// بطاقة ملخص الوضع القديم (قالب أسعار جدول الكميات).
  Widget _buildLegacyStatsCard() {
    return AppCard(
      color: AppColors.info.withValues(alpha: 0.06),
      child: Text(
        'صفوف الملف: ${_matches.length}  |  '
        'بنود المشروع: $_projectItemsCount  |  '
        'جاهزة للحفظ: $_matchedCount  |  '
        'غير المطابقة: $_unmatchedCount',
        style: AppTextStyles.body,
      ),
    );
  }

  Widget _buildMatchCard(ProjectCostExcelMatch match) {
    final BoqExcelItem row = match.row;
    final ProjectCostExcelItem? item = match.item;
    final bool valid = match.canImport;

    return AppCard(
      color: valid
          ? null
          : AppColors.warning.withValues(alpha: 0.06),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(
                valid
                    ? Icons.check_circle_outline
                    : Icons.warning_amber_outlined,
                color: valid ? AppColors.success : AppColors.warning,
              ),
              AppSpacing.horizontalSm,
              Expanded(
                child: Text(
                  row.itemName,
                  style: AppTextStyles.cardTitle,
                ),
              ),
            ],
          ),
          AppSpacing.verticalXs,
          Text(
            <String>[
              if (row.code.trim().isNotEmpty) 'كود الملف: ${row.code}',
              'سعر الوحدة: ${ProjectCosts.formatMoney(row.unitPrice)}',
              'الإجمالي: ${ProjectCosts.formatMoney(row.totalPrice)}',
            ].join('  |  '),
            style: AppTextStyles.small,
          ),
          if (item != null) ...<Widget>[
            AppSpacing.verticalXs,
            Text(
              'البند المطابق: ${item.name.isEmpty ? item.code : item.name}',
              style: AppTextStyles.bodySecondary,
            ),
          ],
          if (match.error != null) ...<Widget>[
            AppSpacing.verticalXs,
            Text(
              match.error!,
              style: AppTextStyles.small.copyWith(
                color: AppColors.danger,
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// بطاقة معاينة مجموعة كلفة (بند من الملف) وأسطر أقسامه.
  Widget _buildBreakdownMatchCard(CostBreakdownMatch match) {
    final CostBreakdownGroup group = match.group;
    final ProjectCostExcelItem? item = match.item;
    final bool valid = match.canImport;

    return AppCard(
      color: valid ? null : AppColors.warning.withValues(alpha: 0.06),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(
                valid ? Icons.check_circle_outline : Icons.warning_amber_outlined,
                color: valid ? AppColors.success : AppColors.warning,
              ),
              AppSpacing.horizontalSm,
              Expanded(
                child: Text(
                  group.itemName.trim().isEmpty
                      ? 'بند رقم ${group.serial}'
                      : group.itemName,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.cardTitle,
                ),
              ),
              AppSpacing.horizontalSm,
              Text(
                ProjectCosts.formatMoney(group.grandTotal),
                style: AppTextStyles.body.copyWith(
                  fontWeight: FontWeight.bold,
                  color: AppColors.primary,
                ),
              ),
            ],
          ),
          AppSpacing.verticalXs,
          Text(
            'رقم البند في الملف: ${group.serial}',
            style: AppTextStyles.small,
          ),
          AppSpacing.verticalXs,
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: <Widget>[
              for (final CostLineSchema schema in CostLineSchema.ordered)
                if (group.lines[schema.kind]?.isNotEmpty ?? false)
                  Text(
                    '${schema.title}: ${group.lines[schema.kind]!.length} '
                    '(${ProjectCosts.formatMoney(group.totalOf(schema.kind))})',
                    style: AppTextStyles.small.copyWith(
                      color: schema.categoryColor,
                    ),
                  ),
            ],
          ),
          if (item != null) ...<Widget>[
            AppSpacing.verticalXs,
            Text(
              'البند المطابق: ${item.name.isEmpty ? item.code : item.name}',
              style: AppTextStyles.bodySecondary,
            ),
          ],
          if (match.error != null) ...<Widget>[
            AppSpacing.verticalXs,
            Text(
              match.error!,
              style: AppTextStyles.small.copyWith(
                color: AppColors.danger,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
