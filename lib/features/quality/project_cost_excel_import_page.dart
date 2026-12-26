import 'package:flutter/material.dart';

import '../../core/services/excel_boq_parser.dart';
import '../../core/services/media_picker_service.dart';
import '../../core/services/project_access.dart';
import '../../core/services/project_cost_excel_import.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/costs.dart';
import '../../core/widgets/app_widgets.dart';

// =============================================================
// استيراد أسعار Excel إلى بنود مشروع واحد — مدير التكلفة والإنتاج
// =============================================================
// المشروع ثابت من الصفحة السابقة. الملف يُقرأ محليًا، ثم تُعرض المطابقات
// قبل أي كتابة. لا يوجد اختيار مشروع آخر ولا جدول أسعار مرجعي مضمّن.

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
  BoqParseResult? _parseResult;
  List<ProjectCostExcelMatch> _matches = <ProjectCostExcelMatch>[];
  int _projectItemsCount = 0;

  bool _pickingFile = false;
  bool _loadingMatches = false;
  bool _saving = false;

  int get _matchedCount =>
      _matches.where((match) => match.canImport).length;
  int get _unmatchedCount => _matches.length - _matchedCount;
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

      final BoqParsedSheet? sheet = result.selectedSheet;
      if (!result.ok || sheet == null || sheet.items.isEmpty) {
        setState(() {
          _parseResult = result;
          _matches = <ProjectCostExcelMatch>[];
          _projectItemsCount = 0;
        });
        AppWidgets.showError(
          context,
          result.errorMessage.isNotEmpty
              ? result.errorMessage
              : 'لم يُعثر على بنود صالحة. تأكد من وجود أعمدة اسم البند '
                  'والسعر والإجمالي في القالب الأول.',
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
        title: 'استيراد تكاليف المشروع',
        showBackButton: true,
        child: const AppLoading(message: 'جاري التحقق من صلاحية المشروع...'),
      );
    }
    if (!widget.access.allows(widget.projectId)) {
      return AppScaffold(
        title: 'استيراد تكاليف المشروع',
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

    return AppScaffold(
      title: 'استيراد تكاليف المشروع من Excel',
      showBackButton: true,
      child: AppPage(
        scrollable: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            AppPageHeader(
              title: projectName,
              subtitle:
                  'اختر ملف Excel الخاص بهذا المشروع فقط. ستطابق الصفوف '
                  'ببنوده الموجودة، ثم تظهر المعاينة قبل الحفظ.',
              icon: Icons.upload_file_outlined,
            ),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    'القالب المتوقع: م/كود، اسم البند، الوحدة، الكمية، '
                    'سعر الوحدة، الإجمالي.',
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
            if (parseResult != null && parseResult.sheets.length > 1) ...<Widget>[
              AppSpacing.verticalSm,
              DropdownButtonFormField<int>(
                initialValue: parseResult.selectedSheetIndex,
                decoration: const InputDecoration(
                  labelText: 'ورقة Excel',
                  border: OutlineInputBorder(),
                ),
                items: <DropdownMenuItem<int>>[
                  for (int i = 0; i < parseResult.sheets.length; i++)
                    DropdownMenuItem<int>(
                      value: i,
                      child: Text(parseResult.sheets[i].sheetName),
                    ),
                ],
                onChanged: _busy
                    ? null
                    : (int? index) {
                        if (index != null) {
                          _applyResult(parseResult.selectSheet(index));
                        }
                      },
              ),
            ],
            AppSpacing.verticalMd,
            if (_loadingMatches)
              const AppLoading(message: 'جاري مطابقة الصفوف مع بنود المشروع...')
            else if (parseResult == null)
              const AppEmpty(
                icon: Icons.table_view_outlined,
                message: 'اختر ملف Excel لعرض المعاينة. لن يتم أي حفظ قبل تأكيدك.',
              )
            else if (_matches.isEmpty)
              const AppEmpty(
                icon: Icons.search_off_outlined,
                message: 'لا توجد صفوف بنود مقروءة في الملف.',
              )
            else ...<Widget>[
              AppCard(
                color: AppColors.info.withValues(alpha: 0.06),
                child: Text(
                  'صفوف الملف: ${_matches.length}  |  '
                  'بنود المشروع: $_projectItemsCount  |  '
                  'جاهزة للحفظ: $_matchedCount  |  '
                  'غير المطابقة: $_unmatchedCount',
                  style: AppTextStyles.body,
                ),
              ),
              AppSpacing.verticalSm,
              Expanded(
                child: ListView.separated(
                  itemCount: _matches.length,
                  separatorBuilder: (_, __) => AppSpacing.verticalSm,
                  itemBuilder: (context, index) =>
                      _buildMatchCard(_matches[index]),
                ),
              ),
              AppSpacing.verticalMd,
              AppButton(
                label: _matchedCount == 0
                    ? 'لا توجد صفوف جاهزة للحفظ'
                    : 'حفظ تكاليف $_matchedCount بندًا',
                icon: Icons.save_outlined,
                expanded: true,
                loading: _saving,
                onPressed: _matchedCount == 0 || _busy ? null : _save,
              ),
              AppSpacing.verticalSm,
              Text(
                'الحفظ يطبّق على البنود المطابقة في هذا المشروع فقط، '
                'ولا ينشئ أو يحذف بنودًا ولا يغيّر الكميات أو قيمة العقد.',
                style: AppTextStyles.small,
                textAlign: TextAlign.center,
              ),
            ],
          ],
        ),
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
}
