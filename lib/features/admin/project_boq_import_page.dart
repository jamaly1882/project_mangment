import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../core/services/excel_boq_parser.dart';
import '../../core/services/media_picker_service.dart';
import '../../core/services/project_boq_import.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/app_tap_feedback.dart';
import '../../core/utils/costs.dart';
import '../../core/utils/file_download.dart';
import '../../core/utils/file_read.dart';
import '../../core/widgets/app_widgets.dart';

// ============================================================
// صفحة استيراد أي ملف لبنود المشروع — مدير إدارة المشاريع
// ============================================================
//
// عند اختيار أي مشروع لدى مدير إدارة المشاريع تتاح له هذه الصفحة
// لاستيراد أي ملف يحتوي على بنود المشروع:
//   • Excel (.xlsx / .xlsm / .xls)
//   • PDF (.pdf — نصي أو جداول كميات عربية/إنجليزية)
//   • Word (.docx / .doc) / LibreOffice (.ods)
//   • HTML (.html / .htm) / XML (.xml) / JSON (.json)
//   • CSV / TSV / TXT / Markdown / RTF أو لصق مباشر لأي نص
//
// يدعم الاستيراد التلقائي + أداة تخصيص الأعمدة يدويًا لأي تنسيق غير معتاد.
// تظهر البنود فورًا لمدير التكلفة والإنتاج ليختار البند (فتظهر الوحدة
// والكمية تلقائيًا) ويضيف فقط المدة الزمنية للعقد.
// ============================================================

class ProjectBoqImportPage extends StatefulWidget {
  const ProjectBoqImportPage({
    super.key,
    required this.projectId,
    required this.projectName,
    this.projectCode = '',
  });

  final String projectId;
  final String projectName;
  final String projectCode;

  @override
  State<ProjectBoqImportPage> createState() => _ProjectBoqImportPageState();
}

class _ProjectBoqImportPageState extends State<ProjectBoqImportPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final TextEditingController _searchController = TextEditingController();

  String _search = '';
  String _statusFilter = 'all'; // all | pending_duration | duration_set

  bool _pickingFile = false;
  bool _savingImport = false;
  bool _exporting = false;

  // حالة معاينة الملف المختار قبل التأكيد والحفظ
  BoqParseResult? _parseResult;
  List<BoqExcelItem> _previewItems = <BoqExcelItem>[];
  BoqImportMode _importMode = BoqImportMode.replaceExisting;
  bool _updateContractValue = true;
  bool _hasManualPreview = false;
  String _manualImportSourceLabel = 'إدخال يدوي';

  // حالة أداة تخصيص ربط الأعمدة يدويًا (لأي ملف أو تنسيق غير معتاد)
  bool _showManualMapper = false;
  int _mapHeaderRow = -1;
  int? _mapCodeCol;
  int? _mapNameCol;
  int? _mapUnitCol;
  int? _mapQtyCol;
  int? _mapPriceCol;
  int? _mapTotalCol;
  int? _mapNotesCol;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  CollectionReference<Map<String, dynamic>> get _itemsCollection =>
      _firestore.collection('items');

  DocumentReference<Map<String, dynamic>> get _projectRef =>
      _firestore.collection('projects').doc(widget.projectId);

  // ============================================================
  // اختيار أي ملف وقراءة بنوده (Excel / PDF / Word / ODS / HTML / XML / JSON / CSV / TXT...)
  // ============================================================

  Future<void> _pickAndParseExcelFile() async {
    setState(() => _pickingFile = true);
    try {
      final PickedFileBytes? picked =
          await MediaPickerService.instance.pickFileBytes(
        allowedExtensions: null,
      );
      if (picked == null) {
        if (mounted) setState(() => _pickingFile = false);
        return;
      }

      final BoqParseResult result = ExcelBoqParser.parseBytes(
        picked.data,
        fileName: picked.name,
      );

      if (!mounted) return;

      _applyParsedResult(result);
      if (!result.ok) {
        if (result.looksLikeScannedPdf) {
          AppWidgets.showWarning(
            context,
            'ملف الـ PDF يبدو ممسوحًا ضوئيًا؛ يمكنك لصق البنود أو إضافتها يدويًا في المعاينة.',
          );
        } else if (result.rawSheets.isNotEmpty) {
          AppWidgets.showWarning(
            context,
            'تم فتح الملف (${result.detectedFormat.isEmpty ? "تنسيق مخصص" : result.detectedFormat}) — اختر الأعمدة يدويًا من الأسفل لاستيراد البنود.',
          );
        } else {
          AppWidgets.showError(
            context,
            result.errorMessage.isNotEmpty
                ? result.errorMessage
                : 'تعذر استخراج البنود تلقائيًا من الملف المختار؛ يمكنك لصق البنود أو إضافتها يدويًا.',
          );
        }
      }
    } catch (e) {
      if (!mounted) return;
      AppWidgets.showError(context, 'تعذر فتح الملف: $e');
    } finally {
      if (mounted) setState(() => _pickingFile = false);
    }
  }

  void _applyParsedResult(BoqParseResult result, {bool forceOpenMapper = false}) {
    final BoqParsedSheet? sheet = result.selectedSheet;
    final List<BoqExcelItem> items = sheet != null
        ? sheet.items.map((BoqExcelItem item) => item.copyWith()).toList()
        : <BoqExcelItem>[];

    final bool hasRawRows =
        result.rawSheets.isNotEmpty && result.selectedSheetIndex < result.rawSheets.length;
    final bool shouldOpenMapper =
        hasRawRows && (forceOpenMapper || items.isEmpty);

    setState(() {
      _parseResult = result;
      _hasManualPreview = false;
      _previewItems = items;
      _manualImportSourceLabel = result.fileName;
      if (shouldOpenMapper) {
        _showManualMapper = true;
        _initManualMapperState();
      } else if (!forceOpenMapper && items.isNotEmpty) {
        _showManualMapper = false;
        if (sheet != null) {
          _syncManualMapperFromMapping(sheet.columnMapping, result.rawSheets[result.selectedSheetIndex].rows);
        }
      }
    });
  }

  void _initManualMapperState() {
    final BoqParseResult? res = _parseResult;
    if (res == null ||
        res.rawSheets.isEmpty ||
        res.selectedSheetIndex >= res.rawSheets.length) {
      return;
    }
    final List<List<String>> rawRows = res.rawSheets[res.selectedSheetIndex].rows;
    final BoqColumnMapping suggested = ExcelBoqParser.suggestMapping(rawRows);
    _syncManualMapperFromMapping(suggested, rawRows);
  }

  void _syncManualMapperFromMapping(
    BoqColumnMapping mapping,
    List<List<String>> rawRows,
  ) {
    final int maxRow = math.min(rawRows.length, 30);
    _mapHeaderRow = mapping.headerRowIndex.clamp(-1, maxRow - 1);
    final int colCount =
        rawRows.fold<int>(0, (int m, List<String> r) => math.max(m, r.length));
    int? clampCol(int? c) => (c != null && c >= 0 && c < colCount) ? c : null;

    _mapCodeCol = clampCol(mapping.codeColumn);
    _mapNameCol = clampCol(mapping.nameColumn) ?? (colCount > 0 ? 0 : null);
    _mapUnitCol = clampCol(mapping.unitColumn);
    _mapQtyCol = clampCol(mapping.quantityColumn);
    _mapPriceCol = clampCol(mapping.priceColumn);
    _mapTotalCol = clampCol(mapping.totalColumn);
    _mapNotesCol = clampCol(mapping.notesColumn);
  }

  void _applyManualColumnMapping() {
    final BoqParseResult? res = _parseResult;
    if (res == null || _mapNameCol == null) {
      AppWidgets.showWarning(context, 'اختر عمود «اسم البند» أولًا.');
      return;
    }

    final BoqColumnMapping custom = BoqColumnMapping.manual(
      headerRowIndex: _mapHeaderRow,
      codeColumn: _mapCodeCol,
      nameColumn: _mapNameCol,
      unitColumn: _mapUnitCol,
      quantityColumn: _mapQtyCol,
      priceColumn: _mapPriceCol,
      totalColumn: _mapTotalCol,
      notesColumn: _mapNotesCol,
    );
    final BoqParseResult updated = res.withManualMapping(custom);
    _applyParsedResult(updated);
    if (updated.ok && updated.selectedSheet != null) {
      AppWidgets.showSuccess(
        context,
        'تم استخراج ${updated.selectedSheet!.items.length} بندًا وفق ربط الأعمدة المختار.',
      );
    } else {
      AppWidgets.showWarning(
        context,
        updated.errorMessage.isNotEmpty
            ? updated.errorMessage
            : 'لم يُعثر على بنود بهذا الربط؛ جرّب تغيير صف العناوين أو عمود اسم البند.',
      );
    }
  }

  void _resetToAutoMapping() {
    final BoqParseResult? res = _parseResult;
    if (res == null ||
        res.rawSheets.isEmpty ||
        res.selectedSheetIndex >= res.rawSheets.length) {
      return;
    }
    final BoqRawSheet raw = res.rawSheets[res.selectedSheetIndex];
    final BoqParsedSheet reparsed =
        ExcelBoqParser.parseTableRows(raw.rows, sheetName: raw.name);
    final List<BoqParsedSheet> newSheets = List<BoqParsedSheet>.from(res.sheets);
    if (res.selectedSheetIndex < newSheets.length) {
      newSheets[res.selectedSheetIndex] = reparsed;
    } else {
      newSheets.add(reparsed);
    }
    _applyParsedResult(BoqParseResult(
      ok: newSheets.any((BoqParsedSheet s) => s.items.isNotEmpty),
      fileName: res.fileName,
      sheets: newSheets,
      rawSheets: res.rawSheets,
      selectedSheetIndex: res.selectedSheetIndex,
      errorMessage: reparsed.items.isNotEmpty ? '' : reparsed.errors.join(' '),
      detectedFormat: res.detectedFormat,
      looksLikeScannedPdf: res.looksLikeScannedPdf,
      extractedRawText: res.extractedRawText,
    ));
  }

  void _convertExtractedTextLinesToItems() {
    final BoqParseResult? res = _parseResult;
    final String raw = res?.extractedRawText.trim() ?? '';
    if (raw.isEmpty) {
      AppWidgets.showWarning(context, 'لا يوجد نص خام مستخرج لتحويله إلى بنود.');
      return;
    }
    final List<String> lines = raw
        .split(RegExp(r'\r?\n'))
        .map((String l) => l.trim())
        .where((String l) => l.isNotEmpty)
        .toList();
    if (lines.isEmpty) return;

    final List<BoqExcelItem> items = <BoqExcelItem>[];
    for (int i = 0; i < lines.length; i++) {
      final String cleaned = lines[i]
          .replaceFirst(RegExp(r'^(?:[\-\*\u2022]+\s+|\d+\s*[\-\.\)\/]\s+)'), '')
          .trim();
      if (cleaned.isEmpty) continue;
      items.add(BoqExcelItem(
        serialNumber: i + 1,
        code: '${i + 1}',
        itemName: cleaned,
        unit: '',
        quantity: 1,
        unitPrice: 0,
        totalPrice: 0,
        warnings: const <String>['مستخرج كسطر نصي — راجع الوحدة والسعر.'],
      ));
    }
    setState(() {
      _previewItems = items;
      _showManualMapper = false;
    });
    AppWidgets.showSuccess(
      context,
      'تم تحويل ${items.length} سطرًا إلى بنود قابلة للتعديل في المعاينة.',
    );
  }

  void _startManualBlankPreview({String sourceLabel = 'إدخال يدوي'}) {
    setState(() {
      _parseResult = null;
      _hasManualPreview = true;
      _manualImportSourceLabel = sourceLabel;
      _showManualMapper = false;
      _previewItems = <BoqExcelItem>[
        BoqExcelItem(
          serialNumber: 1,
          code: '1',
          itemName: '',
          unit: '',
          quantity: 1,
          unitPrice: 0,
          totalPrice: 0,
        ),
      ];
    });
    _addManualPreviewRow();
  }

  void _switchSheet(int index) {
    final BoqParseResult? current = _parseResult;
    if (current == null) return;
    _applyParsedResult(current.selectSheet(index));
  }

  // ============================================================
  // لصق بنود المشروع من أي مصدر (Excel / Word / PDF / نص / CSV / JSON / HTML)
  // ============================================================

  Future<void> _showPasteExcelDialog({String initialText = ''}) async {
    final TextEditingController pasteController =
        TextEditingController(text: initialText);

    final String? pasted = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Row(
              children: <Widget>[
                Icon(Icons.content_paste_go_outlined, color: AppColors.primary),
                SizedBox(width: 10),
                Expanded(child: Text('لصق بنود المشروع من أي مصدر')),
              ],
            ),
            content: SizedBox(
              width: 580,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const Text(
                    'انسخ جدول البنود من Excel أو Word أو PDF أو أي نص/قائمة بنود '
                    '(اسم البند، الوحدة، الكمية، السعر، الإجمالي) والصقه هنا مباشرة:',
                    style: AppTextStyles.bodySecondary,
                  ),
                  AppSpacing.verticalSm,
                  TextField(
                    controller: pasteController,
                    maxLines: 10,
                    minLines: 6,
                    textAlign: TextAlign.right,
                    decoration: const InputDecoration(
                      hintText:
                          'اسم البند\tالوحدة\tالكمية\tالسعر\tالإجمالي\n'
                          'أعمال الحفر\tم3\t100\t2500\t250000\n'
                          'أو قائمة نصية:\n1- أعمال الحفر والردم - م3 - 100 - 250000',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('إلغاء'),
              ),
              ElevatedButton.icon(
                onPressed: () =>
                    Navigator.pop(dialogContext, pasteController.text),
                icon: const Icon(Icons.table_view_outlined),
                label: const Text('تحليل واستخراج البنود'),
              ),
            ],
          ),
        );
      },
    );

    pasteController.dispose();

    if (pasted == null || pasted.trim().isEmpty) return;

    final BoqParseResult result =
        ExcelBoqParser.parseDelimitedText(pasted);
    if (!mounted) return;

    if (!result.ok && result.rawSheets.isEmpty) {
      AppWidgets.showError(
        context,
        result.errorMessage.isNotEmpty
            ? result.errorMessage
            : 'تعذر قراءة البنود من النص الملصوق.',
      );
      return;
    }

    _applyParsedResult(result);
    if (!result.ok && result.rawSheets.isNotEmpty) {
      AppWidgets.showWarning(
        context,
        'تم تحليل النص الملصوق — يمكنك تخصيص ربط الأعمدة يدويًا من المعاينة.',
      );
    }
  }

  // ============================================================
  // تحميل نموذج إكسل جاهز / تصدير البنود إلى إكسل
  // ============================================================

  Future<void> _downloadExcelTemplate() async {
    try {
      final bytes = BoqExcelExporter.buildTemplateXlsxBytes(
        projectName: widget.projectName,
      );
      final path = await saveOrDownloadFile(bytes, 'نموذج-بنود-المشروع.xlsx');
      if (!mounted) return;
      AppWidgets.showSuccess(
        context,
        'تم تجهيز نموذج الإكسل الجاهز ($path)',
      );
    } catch (e) {
      if (!mounted) return;
      AppWidgets.showError(context, 'تعذر تنزيل النموذج: $e');
    }
  }

  Future<void> _exportCurrentItemsToExcel(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) async {
    if (docs.isEmpty) {
      AppWidgets.showWarning(context, 'لا توجد بنود لتصديرها بعد.');
      return;
    }

    setState(() => _exporting = true);
    try {
      final List<QueryDocumentSnapshot<Map<String, dynamic>>> sorted =
          List<QueryDocumentSnapshot<Map<String, dynamic>>>.from(docs)
            ..sort(_compareItemDocs);

      final List<BoqExcelItem> items = <BoqExcelItem>[];
      for (int i = 0; i < sorted.length; i++) {
        items.add(BoqExcelItem.fromFirestore(sorted[i].data(), i));
      }

      final DocumentSnapshot<Map<String, dynamic>> projectSnap =
          await _projectRef.get();
      final Map<String, dynamic> pData =
          projectSnap.data() ?? <String, dynamic>{};

      final bytes = BoqExcelExporter.exportItemsToXlsxBytes(
        projectName: widget.projectName,
        items: items,
        supervisionAllowance:
            ProjectCosts.nonNegative(pData['boqSupervisionAllowance']),
        grandTotal: ProjectCosts.nonNegative(pData['boqGrandTotal']),
      );
      final String safeProject = widget.projectName
          .replaceAll(RegExp(r'[\\/:*?"<>|]'), ' ')
          .trim();
      final path = await saveOrDownloadFile(
        bytes,
        'جدول-بنود-$safeProject.xlsx',
      );

      if (!mounted) return;
      AppWidgets.showSuccess(context, 'تم تصدير البنود إلى إكسل ($path)');
    } catch (e) {
      if (!mounted) return;
      AppWidgets.showError(context, 'تعذر تصدير البنود: $e');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  // ============================================================
  // تأكيد وحفظ الاستيراد في Firestore
  // ============================================================

  Future<void> _confirmAndSaveImport() async {
    final List<BoqExcelItem> validToSave = _previewItems
        .where((BoqExcelItem item) => item.itemName.trim().isNotEmpty)
        .toList();
    if (validToSave.isEmpty) {
      AppWidgets.showWarning(context, 'لا توجد بنود صالحة في المعاينة لحفظها.');
      return;
    }

    final bool confirmed = await AppWidgets.showConfirmDialog(
      context: context,
      title: 'تأكيد استيراد البنود',
      message: _importMode == BoqImportMode.replaceExisting
          ? 'سيتم استيراد ${validToSave.length} بندًا إلى «${widget.projectName}» '
              'واستبدال البنود السابقة غير المنفذة. هل تريد المتابعة؟'
          : 'سيتم إضافة ${validToSave.length} بندًا إلى بنود «${widget.projectName}». '
              'هل تريد المتابعة؟',
      confirmText: 'استيراد وحفظ',
    );

    if (!confirmed || !mounted) return;

    setState(() => _savingImport = true);
    try {
      final BoqParsedSheet? sheet = _parseResult?.selectedSheet;
      final String sourceName = _parseResult?.fileName.isNotEmpty == true
          ? _parseResult!.fileName
          : _manualImportSourceLabel;
      final BoqImportResult result =
          await ProjectBoqImportService.importItemsToProject(
        projectId: widget.projectId,
        projectName: widget.projectName,
        items: validToSave,
        mode: _importMode,
        boqFileName: sourceName,
        supervisionAllowance: sheet?.supervisionAllowance ?? 0,
        grandTotal: sheet?.grandTotal ?? 0,
        updateContractValue: _updateContractValue,
      );

      if (!mounted) return;
      setState(() {
        _parseResult = null;
        _hasManualPreview = false;
        _showManualMapper = false;
        _previewItems = <BoqExcelItem>[];
      });

      AppWidgets.showSuccess(
        context,
        'تم استيراد ${result.importedCount} بندًا بنجاح إلى المشروع '
        '(الإجمالي: ${ProjectCosts.formatNumber(result.grandTotal)})',
      );
    } catch (e) {
      if (!mounted) return;
      AppWidgets.showError(
        context,
        'تعذر حفظ البنود المستوردة: ${e.toString().replaceFirst('Exception: ', '')}',
      );
    } finally {
      if (mounted) setState(() => _savingImport = false);
    }
  }

  // ============================================================
  // تعديل بند في المعاينة أو تعديل/حذف بند محفوظ
  // ============================================================

  Future<void> _editPreviewItem(int index) async {
    final BoqExcelItem current = _previewItems[index];
    final BoqExcelItem? edited = await _showBoqItemEditorDialog(
      title: 'تعديل البند في المعاينة',
      initial: current,
    );
    if (edited == null || !mounted) return;

    setState(() {
      _previewItems[index] = edited;
    });
  }

  Future<void> _addManualPreviewRow() async {
    final BoqExcelItem created = BoqExcelItem(
      serialNumber: _previewItems.length + 1,
      code: '${_previewItems.length + 1}',
      itemName: '',
      unit: '',
      quantity: 1,
      unitPrice: 0,
      totalPrice: 0,
    );
    final BoqExcelItem? edited = await _showBoqItemEditorDialog(
      title: 'إضافة سطر إلى المعاينة',
      initial: created,
    );
    if (edited == null || !mounted) return;

    setState(() {
      if (_parseResult == null) _hasManualPreview = true;
      _previewItems.add(edited);
    });
  }

  Future<void> _editSavedItem(
    String itemId,
    Map<String, dynamic> data,
    int fallbackIndex,
  ) async {
    final BoqExcelItem initial =
        BoqExcelItem.fromFirestore(data, fallbackIndex);
    final BoqExcelItem? edited = await _showBoqItemEditorDialog(
      title: 'تعديل بيانات البند',
      initial: initial,
    );
    if (edited == null || !mounted) return;

    try {
      await _itemsCollection.doc(itemId).update(<String, dynamic>{
        'name': edited.itemName.trim(),
        'itemDefinitionName': edited.itemName.trim(),
        'typeName': edited.itemName.trim(),
        'code': edited.code.trim(),
        'unit': edited.unit.trim(),
        'contractQuantity': edited.quantity,
        'unitPrice': edited.unitPrice,
        'boqUnitPrice': edited.unitPrice,
        'boqTotal': edited.totalPrice,
        'totalPrice': edited.totalPrice,
        'notes': edited.notes.trim(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      await ProjectBoqImportService.syncProjectBoqSummary(widget.projectId);
      if (!mounted) return;
      AppWidgets.showSuccess(context, 'تم تعديل بيانات البند بنجاح');
    } catch (e) {
      if (!mounted) return;
      AppWidgets.showError(context, 'تعذر حفظ التعديل: $e');
    }
  }

  Future<void> _deleteSavedItem(
    String itemId,
    Map<String, dynamic> data,
  ) async {
    final String name =
        (data['name'] ?? data['typeName'] ?? 'هذا البند').toString();
    final bool confirmed = await AppWidgets.showConfirmDialog(
      context: context,
      title: 'حذف البند',
      message: 'هل تريد حذف البند «$name» من بنود المشروع؟',
      confirmText: 'حذف',
      danger: true,
    );
    if (!confirmed || !mounted) return;

    try {
      await _itemsCollection.doc(itemId).delete();
      await ProjectBoqImportService.syncProjectBoqSummary(widget.projectId);
      if (!mounted) return;
      AppWidgets.showSuccess(context, 'تم حذف البند وتحديث إجمالي المشروع');
    } catch (e) {
      if (!mounted) return;
      AppWidgets.showError(context, 'تعذر حذف البند: $e');
    }
  }

  Future<BoqExcelItem?> _showBoqItemEditorDialog({
    required String title,
    required BoqExcelItem initial,
  }) async {
    final TextEditingController codeCtrl =
        TextEditingController(text: initial.code);
    final TextEditingController nameCtrl =
        TextEditingController(text: initial.itemName);
    final TextEditingController unitCtrl =
        TextEditingController(text: initial.unit);
    final TextEditingController qtyCtrl = TextEditingController(
      text: initial.quantity > 0 ? ProjectCosts.toEditText(initial.quantity) : '',
    );
    final TextEditingController priceCtrl = TextEditingController(
      text: initial.unitPrice > 0 ? ProjectCosts.toEditText(initial.unitPrice) : '',
    );
    final TextEditingController totalCtrl = TextEditingController(
      text: initial.totalPrice > 0 ? ProjectCosts.toEditText(initial.totalPrice) : '',
    );
    final TextEditingController notesCtrl =
        TextEditingController(text: initial.notes);

    bool updatingInternally = false;
    void recalcTotal() {
      if (updatingInternally) return;
      final double qty =
          ExcelBoqParser.parseArabicNumber(qtyCtrl.text) ?? 0;
      final double price =
          ExcelBoqParser.parseArabicNumber(priceCtrl.text) ?? 0;
      if (qty > 0 && price > 0) {
        updatingInternally = true;
        totalCtrl.text = ProjectCosts.toEditText(qty * price);
        updatingInternally = false;
      }
    }

    final BoqExcelItem? result = await showDialog<BoqExcelItem>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return Directionality(
              textDirection: TextDirection.rtl,
              child: AlertDialog(
                title: Text(title, textAlign: TextAlign.right),
                content: SizedBox(
                  width: 520,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Expanded(
                              flex: 1,
                              child: AppTextField(
                                controller: codeCtrl,
                                label: 'م / الكود',
                                hint: '1',
                              ),
                            ),
                            AppSpacingHorizontal.md,
                            Expanded(
                              flex: 3,
                              child: AppTextField(
                                controller: unitCtrl,
                                label: 'الوحدة (اختياري)',
                                hint: 'م3، م2، طن، م ط، عدد...',
                              ),
                            ),
                          ],
                        ),
                        AppSpacing.verticalSm,
                        AppTextField(
                          controller: nameCtrl,
                          label: 'اسم البند (بيان الأعمال) *',
                          hint: 'أدخل اسم البند',
                          maxLines: 3,
                        ),
                        AppSpacing.verticalSm,
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: AppNumberField(
                                controller: qtyCtrl,
                                label: 'الكمية',
                                hint: '0',
                                onChanged: (_) => setDialogState(recalcTotal),
                              ),
                            ),
                            AppSpacingHorizontal.sm,
                            Expanded(
                              child: AppNumberField(
                                controller: priceCtrl,
                                label: 'سعر الوحدة (السعر)',
                                hint: '0',
                                onChanged: (_) => setDialogState(recalcTotal),
                              ),
                            ),
                            AppSpacingHorizontal.sm,
                            Expanded(
                              child: AppNumberField(
                                controller: totalCtrl,
                                label: 'الإجمالي',
                                hint: '0',
                              ),
                            ),
                          ],
                        ),
                        AppSpacing.verticalSm,
                        AppTextField(
                          controller: notesCtrl,
                          label: 'ملاحظات (اختياري)',
                          hint: 'أي ملاحظات من جدول الكميات',
                          maxLines: 2,
                        ),
                      ],
                    ),
                  ),
                ),
                actions: <Widget>[
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: const Text('إلغاء'),
                  ),
                  ElevatedButton.icon(
                    onPressed: () {
                      final String name = nameCtrl.text.trim();
                      if (name.isEmpty) {
                        AppWidgets.showWarning(context, 'أدخل اسم البند');
                        return;
                      }
                      final String unit = unitCtrl.text.trim();

                      double qty =
                          ExcelBoqParser.parseArabicNumber(qtyCtrl.text) ?? 0;
                      double price =
                          ExcelBoqParser.parseArabicNumber(priceCtrl.text) ?? 0;
                      double total =
                          ExcelBoqParser.parseArabicNumber(totalCtrl.text) ?? 0;

                      if (qty <= 0 && price > 0 && total > 0) {
                        qty = ExcelBoqParser.calculateQuantityFromPriceAndTotal(
                          price,
                          total,
                        );
                      } else if (total <= 0 && qty > 0 && price > 0) {
                        total = ExcelBoqParser.cleanNumber(qty * price);
                      } else if (price <= 0 && qty > 0 && total > 0) {
                        price = ExcelBoqParser.cleanNumber(total / qty);
                      }
                      if (qty <= 0) qty = 1;

                      Navigator.pop(
                        dialogContext,
                        BoqExcelItem(
                          serialNumber: initial.serialNumber,
                          code: codeCtrl.text.trim().isEmpty
                              ? '${initial.serialNumber}'
                              : codeCtrl.text.trim(),
                          itemName: name,
                          unit: unit,
                          quantity: ExcelBoqParser.cleanNumber(qty),
                          unitPrice: ExcelBoqParser.cleanNumber(price),
                          totalPrice: ExcelBoqParser.cleanNumber(total),
                          notes: notesCtrl.text.trim(),
                        ),
                      );
                    },
                    icon: const Icon(Icons.check),
                    label: const Text('حفظ'),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    codeCtrl.dispose();
    nameCtrl.dispose();
    unitCtrl.dispose();
    qtyCtrl.dispose();
    priceCtrl.dispose();
    totalCtrl.dispose();
    notesCtrl.dispose();
    return result;
  }

  // ============================================================
  // أدوات مساعدة للترتيب والتنسيق
  // ============================================================

  int _compareItemDocs(
    QueryDocumentSnapshot<Map<String, dynamic>> a,
    QueryDocumentSnapshot<Map<String, dynamic>> b,
  ) {
    final Map<String, dynamic> da = a.data();
    final Map<String, dynamic> db = b.data();

    final int? sa = _serialOf(da);
    final int? sb = _serialOf(db);
    if (sa != null && sb != null && sa != sb) {
      return sa.compareTo(sb);
    }
    if (sa != null && sb == null) return -1;
    if (sa == null && sb != null) return 1;

    final String ca = (da['code'] ?? '').toString().trim();
    final String cb = (db['code'] ?? '').toString().trim();
    if (ca.isNotEmpty && cb.isNotEmpty) {
      final int byCode = ca.compareTo(cb);
      if (byCode != 0) return byCode;
    }
    final String na = (da['name'] ?? '').toString().trim();
    final String nb = (db['name'] ?? '').toString().trim();
    return na.compareTo(nb);
  }

  int? _serialOf(Map<String, dynamic> data) {
    final dynamic s = data['serialNumber'];
    if (s is int && s > 0) return s;
    if (s is num && s > 0) return s.toInt();
    final String code = (data['code'] ?? '').toString().trim();
    return int.tryParse(code);
  }

  String _formatNum(double value) => ProjectCosts.formatNumber(value);

  // ============================================================
  // الواجهة
  // ============================================================

  @override
  Widget build(BuildContext context) {
    final String displayTitle = widget.projectCode.trim().isEmpty
        ? widget.projectName
        : '${widget.projectName} — ${widget.projectCode}';

    final bool hasActivePreview = _parseResult != null || _hasManualPreview;

    return AppScaffold(
      title: 'استيراد بنود المشروع (أي ملف)',
      showBackButton: true,
      child: AppPage(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            AppPageHeader(
              title: 'استيراد أي ملف فيه بنود للمشروع',
              subtitle:
                  'المشروع: $displayTitle — اختر أي ملف يحتوي على بنود أو جدول كميات '
                  '(Excel / PDF / Word / ODS / HTML / XML / JSON / CSV / TXT أو أي ملف آخر). '
                  'تظهر البنود تلقائيًا لمدير التكلفة والإنتاج لإضافة مدة العقد فقط.',
              icon: Icons.upload_file_outlined,
            ),
            AppSpacing.verticalMd,

            StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: _itemsCollection
                  .where('projectId', isEqualTo: widget.projectId)
                  .snapshots(),
              builder: (context, itemsSnap) {
                final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs =
                    itemsSnap.data?.docs ??
                        <QueryDocumentSnapshot<Map<String, dynamic>>>[];
                final int totalCount = docs.length;
                int durationSetCount = 0;
                double liveTotal = 0;
                for (final QueryDocumentSnapshot<Map<String, dynamic>> d
                    in docs) {
                  final Map<String, dynamic> data = d.data();
                  if (ProjectCosts.nonNegative(data['durationDays']) > 0) {
                    durationSetCount++;
                  }
                  liveTotal += _itemTotalOf(data);
                }
                liveTotal = ExcelBoqParser.cleanNumber(liveTotal);

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    // بطاقة أدوات الاستيراد
                    _buildImportActionsCard(docs),
                    AppSpacing.verticalMd,

                    // شريط الإحصاءات
                    _buildSummaryStats(
                      totalItems: totalCount,
                      durationSetCount: durationSetCount,
                      totalBoqValue: liveTotal,
                    ),
                    AppSpacing.verticalMd,

                    // لوحة المعاينة عند اختيار أي ملف أو لصق جدول أو إدخال يدوي
                    if (hasActivePreview) ...<Widget>[
                      _buildImportPreviewCard(existingCount: totalCount),
                      AppSpacing.verticalLg,
                    ],

                    // قائمة البنود المستوردة حاليًا
                    AppSectionTitle(
                      title: 'بنود المشروع المستوردة',
                      subtitle:
                          'تظهر هذه البنود مباشرة لمدير التكلفة والإنتاج لاختيار البند '
                          'وعرض الوحدة والكمية وإضافة المدة الزمنية للعقد.',
                      icon: Icons.table_chart_outlined,
                    ),
                    _buildImportedItemsSection(itemsSnap),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildImportActionsCard(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> currentDocs,
  ) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const AppSectionTitle(
            title: 'استيراد أي ملف يحتوي على بنود للمشروع',
            subtitle:
                'يدعم جميع صيغ الملفات: Excel (.xlsx / .xlsm / .xls) و PDF و Word (.docx) و ODS و HTML و XML و JSON و CSV و TXT و Markdown و RTF — مع كشف تلقائي للأعمدة وتخصيص يدوي لأي تنسيق غير معتاد.',
            icon: Icons.folder_open_outlined,
          ),
          AppSpacing.verticalSm,
          AppButton(
            text: _pickingFile
                ? 'جارٍ فتح الملف وتحليله...'
                : 'اختيار واستيراد أي ملف بنود (Excel / PDF / Word / CSV / أي ملف)',
            icon: Icons.upload_file_outlined,
            loading: _pickingFile,
            expanded: true,
            onPressed: (_pickingFile || _savingImport)
                ? null
                : _pickAndParseExcelFile,
          ),
          AppSpacing.verticalSm,
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: <Widget>[
              AppOutlinedButton(
                text: 'لصق بنود من أي مصدر',
                icon: Icons.content_paste_go_outlined,
                onPressed: (_pickingFile || _savingImport)
                    ? null
                    : () => _showPasteExcelDialog(),
              ),
              AppOutlinedButton(
                text: 'إضافة بند يدويًا في المعاينة',
                icon: Icons.playlist_add_outlined,
                onPressed: (_pickingFile || _savingImport)
                    ? null
                    : () => _startManualBlankPreview(),
              ),
              AppOutlinedButton(
                text: 'تحميل نموذج إكسل جاهز (.xlsx)',
                icon: Icons.download_outlined,
                onPressed: _downloadExcelTemplate,
              ),
              if (currentDocs.isNotEmpty)
                AppOutlinedButton(
                  text: _exporting ? 'جارٍ التصدير...' : 'تصدير البنود إلى إكسل (.xlsx)',
                  icon: Icons.file_download_outlined,
                  onPressed: _exporting
                      ? null
                      : () => _exportCurrentItemsToExcel(currentDocs),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryStats({
    required int totalItems,
    required int durationSetCount,
    required double totalBoqValue,
  }) {
    return AppResponsiveGrid(
      minItemWidth: 220,
      spacing: 12,
      children: <Widget>[
        AppStatCard(
          title: 'عدد البنود المستوردة',
          value: '$totalItems بند',
          icon: Icons.format_list_numbered,
          color: AppColors.primary,
        ),
        AppStatCard(
          title: 'إجمالي جدول الكميات',
          value: totalBoqValue > 0 ? _formatNum(totalBoqValue) : '—',
          icon: Icons.payments_outlined,
          color: AppColors.success,
        ),
        AppStatCard(
          title: 'بنود حُددت مدتها الزمنية',
          value: '$durationSetCount / $totalItems',
          icon: Icons.timelapse_outlined,
          color: durationSetCount == totalItems && totalItems > 0
              ? AppColors.success
              : AppColors.warning,
        ),
      ],
    );
  }

  Widget _buildImportPreviewCard({required int existingCount}) {
    final BoqParseResult? result = _parseResult;
    final BoqParsedSheet? sheet = result?.selectedSheet;
    final bool hasRawSheet = result != null &&
        result.rawSheets.isNotEmpty &&
        result.selectedSheetIndex < result.rawSheets.length;
    final bool canSave = _previewItems.any((BoqExcelItem i) => i.itemName.trim().isNotEmpty);
    final double previewTotal = ExcelBoqParser.cleanNumber(
      _previewItems.fold<double>(0, (double s, BoqExcelItem i) => s + i.totalPrice),
    );
    final String sourceLabel = result != null
        ? (result.fileName.isNotEmpty ? result.fileName : _manualImportSourceLabel)
        : _manualImportSourceLabel;

    return AppCard(
      color: AppColors.surface,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: (canSave ? AppColors.success : AppColors.warning)
                      .withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  canSave ? Icons.preview_outlined : Icons.tune_outlined,
                  color: canSave ? AppColors.success : AppColors.warning,
                ),
              ),
              AppSpacingHorizontal.md,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Text(
                          'معاينة البنود قبل الحفظ',
                          style: AppTextStyles.cardTitle,
                        ),
                        if (result != null && result.detectedFormat.isNotEmpty)
                          AppStatusBadge(
                            text: 'الصيغة: ${result.detectedFormat}',
                            color: AppColors.primary,
                          ),
                        if (sheet != null && sheet.columnMapping.isManual)
                          const AppStatusBadge(
                            text: 'ربط يدوي',
                            color: AppColors.info,
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      sheet != null
                          ? 'الملف: $sourceLabel • ${_previewItems.length} بند • '
                              'الأعمدة: ${sheet.columnMapping.summaryArabic}'
                          : 'المصدر: $sourceLabel • ${_previewItems.length} بند في المعاينة',
                      style: AppTextStyles.bodySecondary,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'إلغاء المعاينة',
                onPressed: () {
                  setState(() {
                    _parseResult = null;
                    _hasManualPreview = false;
                    _showManualMapper = false;
                    _previewItems = <BoqExcelItem>[];
                  });
                },
                icon: const Icon(Icons.close),
              ),
            ],
          ),

          // اختيار ورقة العمل/الجدول إن احتوى الملف على أكثر من ورقة أو جدول
          if (result != null && result.sheets.length > 1) ...<Widget>[
            AppSpacing.verticalMd,
            DropdownButtonFormField<int>(
              initialValue: result.selectedSheetIndex,
              decoration: const InputDecoration(
                labelText: 'الورقة / الجدول المختار من الملف',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.table_rows_outlined),
              ),
              items: <DropdownMenuItem<int>>[
                for (int i = 0; i < result.sheets.length; i++)
                  DropdownMenuItem<int>(
                    value: i,
                    child: Text(
                      '${result.sheets[i].sheetName} (${result.sheets[i].items.length} بند)',
                    ),
                  ),
              ],
              onChanged: (int? idx) {
                if (idx != null) _switchSheet(idx);
              },
            ),
          ],

          // تنبيح خاص عند اختيار ملف PDF ممسوح ضوئيًا أو غير قابل للقراءة التلقائية
          if (result != null && result.looksLikeScannedPdf) ...<Widget>[
            AppSpacing.verticalMd,
            _noticeBanner(
              icon: Icons.document_scanner_outlined,
              color: AppColors.warning,
              text:
                  'ملف الـ PDF المحدد يبدو ممسوحًا ضوئيًا (صورة بدون نص رقمي). '
                  'يمكنك نسخ جدول البنود من الـ PDF ولصقه هنا مباشرة، أو إضافة البنود في المعاينة وحفظها.',
            ),
            AppSpacing.verticalSm,
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: <Widget>[
                AppOutlinedButton(
                  text: 'لصق البنود من الـ PDF',
                  icon: Icons.content_paste_go_outlined,
                  onPressed: () => _showPasteExcelDialog(
                    initialText: result.extractedRawText,
                  ),
                ),
                AppOutlinedButton(
                  text: 'إضافة بنود يدويًا في المعاينة',
                  icon: Icons.playlist_add_outlined,
                  onPressed: () => _startManualBlankPreview(
                    sourceLabel: result.fileName.isEmpty
                        ? 'ملف PDF'
                        : result.fileName,
                  ),
                ),
              ],
            ),
          ] else if (result != null && !result.ok && _previewItems.isEmpty) ...<Widget>[
            AppSpacing.verticalMd,
            _noticeBanner(
              icon: Icons.info_outline,
              color: AppColors.warning,
              text: result.errorMessage.isNotEmpty
                  ? result.errorMessage
                  : 'لم تُكتشف أعمدة البنود تلقائيًا — يمكنك تحديد الأعمدة يدويًا بالأسفل أو لصق البنود مباشرة.',
            ),
            AppSpacing.verticalSm,
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: <Widget>[
                if (hasRawSheet)
                  AppOutlinedButton(
                    text: _showManualMapper
                        ? 'إخفاء أداة ربط الأعمدة'
                        : 'تخصيص ربط الأعمدة يدويًا',
                    icon: Icons.view_column_outlined,
                    onPressed: () {
                      setState(() {
                        _showManualMapper = !_showManualMapper;
                        if (_showManualMapper) _initManualMapperState();
                      });
                    },
                  ),
                if (result.extractedRawText.trim().isNotEmpty) ...<Widget>[
                  AppOutlinedButton(
                    text: 'تحويل الأسطر المستخرجة إلى بنود',
                    icon: Icons.format_list_bulleted_outlined,
                    onPressed: _convertExtractedTextLinesToItems,
                  ),
                  AppOutlinedButton(
                    text: 'تعديل النص الخام ولصقه',
                    icon: Icons.edit_note_outlined,
                    onPressed: () => _showPasteExcelDialog(
                      initialText: result.extractedRawText,
                    ),
                  ),
                ],
                AppOutlinedButton(
                  text: 'إضافة سطر يدويًا',
                  icon: Icons.add,
                  onPressed: _addManualPreviewRow,
                ),
              ],
            ),
          ],

          // زر فتح/إغلاق أداة تخصيص ربط الأعمدة حتى لو تم الاستخراج التلقائي (للتعديل عند الحاجة)
          if (hasRawSheet && _previewItems.isNotEmpty) ...<Widget>[
            AppSpacing.verticalSm,
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () {
                  setState(() {
                    _showManualMapper = !_showManualMapper;
                    if (_showManualMapper) _initManualMapperState();
                  });
                },
                icon: Icon(
                  _showManualMapper
                      ? Icons.keyboard_arrow_up
                      : Icons.tune_outlined,
                  size: 18,
                ),
                label: Text(
                  _showManualMapper
                      ? 'إخفاء أداة تخصيص ربط الأعمدة'
                      : 'تعديل ربط الأعمدة يدويًا (لأي تنسيق ملف)',
                ),
              ),
            ),
          ],

          // لوحة تخصيص ربط الأعمدة يدويًا
          if (hasRawSheet && _showManualMapper) ...<Widget>[
            AppSpacing.verticalSm,
            _buildManualColumnMapper(
              result.rawSheets[result.selectedSheetIndex].rows,
            ),
          ],

          // تنبيهات التحليل الذكي
          if (sheet != null && sheet.computedQuantityCount > 0) ...<Widget>[
            AppSpacing.verticalSm,
            _noticeBanner(
              icon: Icons.calculate_outlined,
              color: AppColors.info,
              text:
                  'تم حساب الكمية تلقائيًا لـ ${sheet.computedQuantityCount} بندًا بقسمة الإجمالي على السعر لعدم وجود عمود كمية صريح.',
            ),
          ],
          if (sheet != null &&
              (sheet.skippedSummaryRows > 0 ||
                  sheet.supervisionAllowance > 0 ||
                  sheet.grandTotal > 0)) ...<Widget>[
            AppSpacing.verticalSm,
            _noticeBanner(
              icon: Icons.info_outline,
              color: AppColors.primary,
              text: <String>[
                if (sheet.skippedSummaryRows > 0)
                  'تم تجاوز ${sheet.skippedSummaryRows} صف عناوين/إجماليات',
                if (sheet.supervisionAllowance > 0)
                  'بدل الإشراف: ${_formatNum(sheet.supervisionAllowance)}',
                if (sheet.grandTotal > 0)
                  'الإجمالي الكلي في الملف: ${_formatNum(sheet.grandTotal)}',
              ].join(' • '),
            ),
          ],
          if (sheet != null)
            for (final String warn in sheet.warnings) ...<Widget>[
              AppSpacing.verticalXs,
              _noticeBanner(
                icon: Icons.warning_amber_rounded,
                color: AppColors.warning,
                text: warn,
              ),
            ],

          if (_previewItems.isNotEmpty) ...<Widget>[
            AppSpacing.verticalMd,

            // خيارات الاستيراد (استبدال أو دمع) عند وجود بنود سابقة
            if (existingCount > 0) ...<Widget>[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const Text(
                      'طريقة الحفظ (المشروع يحتوي حاليًا على بنود سابقة):',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    RadioListTile<BoqImportMode>(
                      value: BoqImportMode.replaceExisting,
                      groupValue: _importMode,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('استبدال البنود السابقة بالبنود المستوردة الجديدة'),
                      subtitle: const Text(
                        'البنود التي سُجّل لها تنفيذ فعلي أو تكلفة فعلية تبقى محفوظة تلقائيًا.',
                        style: AppTextStyles.small,
                      ),
                      onChanged: (BoqImportMode? v) {
                        if (v != null) setState(() => _importMode = v);
                      },
                    ),
                    RadioListTile<BoqImportMode>(
                      value: BoqImportMode.append,
                      groupValue: _importMode,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('إضافة (دمع) إلى البنود الحالية'),
                      onChanged: (BoqImportMode? v) {
                        if (v != null) setState(() => _importMode = v);
                      },
                    ),
                  ],
                ),
              ),
              AppSpacing.verticalSm,
            ],

            if (previewTotal > 0)
              CheckboxListTile(
                value: _updateContractValue,
                contentPadding: EdgeInsets.zero,
                title: const Text('تحديث قيمة العقد للمشروع بإجمالي جدول الكميات'),
                subtitle:
                    Text('إجمالي البنود في المعاينة: ${_formatNum(previewTotal)}'),
                onChanged: (bool? value) {
                  setState(() => _updateContractValue = value ?? true);
                },
              ),

            const Divider(),

            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    'البنود المستخرجة (${_previewItems.length}) — اضغط تعديل لتصحيح أي سطر قبل الحفظ:',
                    style: AppTextStyles.body.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
                TextButton.icon(
                  onPressed: _addManualPreviewRow,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('إضافة سطر'),
                ),
              ],
            ),
            AppSpacing.verticalSm,

            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 420),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: _previewItems.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final BoqExcelItem item = _previewItems[index];
                  return _PreviewItemRow(
                    item: item,
                    formatNum: _formatNum,
                    onEdit: () => _editPreviewItem(index),
                    onDelete: () {
                      setState(() {
                        _previewItems.removeAt(index);
                      });
                    },
                  );
                },
              ),
            ),

            AppSpacing.verticalMd,

            Row(
              children: <Widget>[
                Expanded(
                  child: AppButton(
                    text: _savingImport
                        ? 'جارٍ حفظ البنود...'
                        : 'تأكيد واستيراد ${_previewItems.length} بندًا إلى المشروع',
                    icon: Icons.save_alt_outlined,
                    loading: _savingImport,
                    expanded: true,
                    onPressed: (_savingImport || !canSave)
                        ? null
                        : _confirmAndSaveImport,
                  ),
                ),
                AppSpacingHorizontal.sm,
                AppOutlinedButton(
                  text: 'إلغاء',
                  onPressed: _savingImport
                      ? null
                      : () {
                          setState(() {
                            _parseResult = null;
                            _hasManualPreview = false;
                            _showManualMapper = false;
                            _previewItems = <BoqExcelItem>[];
                          });
                        },
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildManualColumnMapper(List<List<String>> rawRows) {
    final int maxCols =
        rawRows.fold<int>(0, (int m, List<String> r) => math.max(m, r.length));
    final int previewRowCount = math.min(rawRows.length, 6);
    final int headerChoicesCount = math.min(rawRows.length, 30);

    String colLetter(int index) {
      int n = index + 1;
      final List<int> chars = <int>[];
      while (n > 0) {
        final int rem = (n - 1) % 26;
        chars.add(0x41 + rem);
        n = (n - 1) ~/ 26;
      }
      return String.fromCharCodes(chars.reversed);
    }

    String colLabel(int colIdx) {
      String sample = '';
      final int sampleStart = (_mapHeaderRow + 1).clamp(0, rawRows.length);
      for (int r = sampleStart; r < rawRows.length; r++) {
        final String v = colIdx < rawRows[r].length ? rawRows[r][colIdx].trim() : '';
        if (v.isNotEmpty) {
          sample = v.length > 22 ? '${v.substring(0, 22)}…' : v;
          break;
        }
      }
      if (sample.isEmpty && _mapHeaderRow >= 0 && _mapHeaderRow < rawRows.length) {
        final String h =
            colIdx < rawRows[_mapHeaderRow].length ? rawRows[_mapHeaderRow][colIdx].trim() : '';
        if (h.isNotEmpty) {
          sample = h.length > 22 ? '${h.substring(0, 22)}…' : h;
        }
      }
      return sample.isEmpty ? 'عمود ${colLetter(colIdx)}' : '${colLetter(colIdx)}: $sample';
    }

    Widget optionalColDropdown({
      required String label,
      required IconData icon,
      required int? value,
      required ValueChanged<int?> onChanged,
    }) {
      final int? safeVal = (value != null && value < maxCols) ? value : null;
      return DropdownButtonFormField<int?>(
        key: ValueKey<String>('$label-$safeVal-$_mapHeaderRow'),
        initialValue: safeVal,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          prefixIcon: Icon(icon, size: 18),
        ),
        items: <DropdownMenuItem<int?>>[
          const DropdownMenuItem<int?>(
            value: null,
            child: Text('— بدون —'),
          ),
          for (int c = 0; c < maxCols; c++)
            DropdownMenuItem<int?>(
              value: c,
              child: Text(
                colLabel(c),
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: onChanged,
      );
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const Text(
            'تخصيص ربط الأعمدة يدويًا (لأي ملف أو جدول غير معتاد)',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          const Text(
            'تصفّح معاينة خلايا الملف أدناه، ثم حدد صف العناوين وعمود «اسم البند» وأي أعمدة أخرى موجودة في ملفك.',
            style: AppTextStyles.small,
          ),
          AppSpacing.verticalSm,

          // معاينة أول 6 صفوف خام من الملف
          if (previewRowCount > 0 && maxCols > 0)
            Container(
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.border),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  headingRowHeight: 34,
                  dataRowMinHeight: 30,
                  dataRowMaxHeight: 42,
                  columns: <DataColumn>[
                    const DataColumn(label: Text('#', style: AppTextStyles.small)),
                    for (int c = 0; c < math.min(maxCols, 12); c++)
                      DataColumn(
                        label: Text(
                          'عمود ${colLetter(c)}',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: c == _mapNameCol
                                ? AppColors.primary
                                : AppColors.textPrimary,
                          ),
                        ),
                      ),
                  ],
                  rows: <DataRow>[
                    for (int r = 0; r < previewRowCount; r++)
                      DataRow(
                        color: WidgetStateProperty.resolveWith<Color?>(
                          (_) => r == _mapHeaderRow
                              ? AppColors.primary.withValues(alpha: 0.10)
                              : null,
                        ),
                        cells: <DataCell>[
                          DataCell(Text('${r + 1}', style: AppTextStyles.small)),
                          for (int c = 0; c < math.min(maxCols, 12); c++)
                            DataCell(
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 140),
                                child: Text(
                                  c < rawRows[r].length ? rawRows[r][c] : '',
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyles.small,
                                ),
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ),

          AppSpacing.verticalMd,

          // صف العناوين
          DropdownButtonFormField<int>(
            key: ValueKey<String>('hdr-$_mapHeaderRow-${rawRows.length}'),
            initialValue: _mapHeaderRow.clamp(-1, headerChoicesCount - 1),
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'صف العناوين (تبدأ قراءة البنود من السطر الذي يليه)',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.table_chart_outlined, size: 18),
            ),
            items: <DropdownMenuItem<int>>[
              const DropdownMenuItem<int>(
                value: -1,
                child: Text('بدون صف عناوين (قراءة من أول سطر)'),
              ),
              for (int r = 0; r < headerChoicesCount; r++)
                DropdownMenuItem<int>(
                  value: r,
                  child: Text(
                    'السطر ${r + 1}: ${rawRows[r].where((c) => c.trim().isNotEmpty).take(4).join(' | ')}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (int? v) {
              if (v != null) setState(() => _mapHeaderRow = v);
            },
          ),
          AppSpacing.verticalSm,

          // عمود اسم البند (إلزامي)
          DropdownButtonFormField<int>(
            key: ValueKey<String>('name-$_mapNameCol-$_mapHeaderRow'),
            initialValue: (_mapNameCol != null && _mapNameCol! < maxCols)
                ? _mapNameCol
                : (maxCols > 0 ? 0 : null),
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'عمود اسم البند / بيان الأعمال (مطلوب) *',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.label_outline, size: 18),
            ),
            items: <DropdownMenuItem<int>>[
              for (int c = 0; c < maxCols; c++)
                DropdownMenuItem<int>(
                  value: c,
                  child: Text(colLabel(c), overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (int? v) => setState(() => _mapNameCol = v),
          ),
          AppSpacing.verticalSm,

          // بقية الأعمدة الاختيارية
          LayoutBuilder(
            builder: (context, constraints) {
              final double itemWidth = constraints.maxWidth >= 560
                  ? (constraints.maxWidth - 12) / 2
                  : constraints.maxWidth;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: <Widget>[
                  SizedBox(
                    width: itemWidth,
                    child: optionalColDropdown(
                      label: 'عمود م / الكود (اختياري)',
                      icon: Icons.tag_outlined,
                      value: _mapCodeCol,
                      onChanged: (int? v) => setState(() => _mapCodeCol = v),
                    ),
                  ),
                  SizedBox(
                    width: itemWidth,
                    child: optionalColDropdown(
                      label: 'عمود الوحدة (اختياري)',
                      icon: Icons.straighten_outlined,
                      value: _mapUnitCol,
                      onChanged: (int? v) => setState(() => _mapUnitCol = v),
                    ),
                  ),
                  SizedBox(
                    width: itemWidth,
                    child: optionalColDropdown(
                      label: 'عمود الكمية (اختياري)',
                      icon: Icons.numbers_outlined,
                      value: _mapQtyCol,
                      onChanged: (int? v) => setState(() => _mapQtyCol = v),
                    ),
                  ),
                  SizedBox(
                    width: itemWidth,
                    child: optionalColDropdown(
                      label: 'عمود سعر الوحدة (اختياري)',
                      icon: Icons.sell_outlined,
                      value: _mapPriceCol,
                      onChanged: (int? v) => setState(() => _mapPriceCol = v),
                    ),
                  ),
                  SizedBox(
                    width: itemWidth,
                    child: optionalColDropdown(
                      label: 'عمود الإجمالي (اختياري)',
                      icon: Icons.receipt_long_outlined,
                      value: _mapTotalCol,
                      onChanged: (int? v) => setState(() => _mapTotalCol = v),
                    ),
                  ),
                  SizedBox(
                    width: itemWidth,
                    child: optionalColDropdown(
                      label: 'عمود الملاحظات (اختياري)',
                      icon: Icons.notes_outlined,
                      value: _mapNotesCol,
                      onChanged: (int? v) => setState(() => _mapNotesCol = v),
                    ),
                  ),
                ],
              );
            },
          ),

          AppSpacing.verticalMd,
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: <Widget>[
              AppButton(
                text: 'تطبيق ربط الأعمدة واستخراج البنود',
                icon: Icons.check_circle_outline,
                onPressed: _applyManualColumnMapping,
              ),
              AppOutlinedButton(
                text: 'إعادة الاستخراج التلقائي',
                icon: Icons.auto_fix_high_outlined,
                onPressed: _resetToAutoMapping,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildImportedItemsSection(
    AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>> snapshot,
  ) {
    if (snapshot.hasError) {
      return AppError(
        message: 'تعذر تحميل بنود المشروع:\n${snapshot.error}',
        onRetry: () => setState(() {}),
      );
    }

    if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
      return const AppLoading(message: 'جاري تحميل بنود المشروع...');
    }

    final List<QueryDocumentSnapshot<Map<String, dynamic>>> allDocs =
        List<QueryDocumentSnapshot<Map<String, dynamic>>>.from(
      snapshot.data?.docs ?? <QueryDocumentSnapshot<Map<String, dynamic>>>[],
    )..sort(_compareItemDocs);

    if (allDocs.isEmpty) {
      return AppCard(
        color: AppColors.background,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Column(
            children: <Widget>[
              const Icon(
                Icons.upload_file_outlined,
                size: 54,
                color: AppColors.textLight,
              ),
              AppSpacing.verticalSm,
              const Text(
                'لم تُستورد بنود لهذا المشروع بعد',
                style: AppTextStyles.cardTitle,
                textAlign: TextAlign.center,
              ),
              AppSpacing.verticalXs,
              const Text(
                'اضغط على «اختيار واستيراد أي ملف بنود» أعلاه لاستيراد جدول كميات المشروع من أي ملف '
                '(Excel / PDF / Word / ODS / HTML / XML / JSON / CSV / TXT أو لصق مباشر).',
                style: AppTextStyles.bodySecondary,
                textAlign: TextAlign.center,
              ),
              AppSpacing.verticalMd,
              AppButton(
                text: 'استيراد أي ملف بنود للمشروع الآن',
                icon: Icons.upload_file_outlined,
                onPressed: _pickAndParseExcelFile,
              ),
            ],
          ),
        ),
      );
    }

    final String query = _search.trim().toLowerCase();
    final List<QueryDocumentSnapshot<Map<String, dynamic>>> filtered =
        allDocs.where((QueryDocumentSnapshot<Map<String, dynamic>> doc) {
      final Map<String, dynamic> data = doc.data();
      final double duration = ProjectCosts.nonNegative(data['durationDays']);
      if (_statusFilter == 'pending_duration' && duration > 0) return false;
      if (_statusFilter == 'duration_set' && duration <= 0) return false;

      if (query.isEmpty) return true;
      final String name = (data['name'] ?? data['typeName'] ?? '')
          .toString()
          .toLowerCase();
      final String code = (data['code'] ?? '').toString().toLowerCase();
      final String unit = (data['unit'] ?? '').toString().toLowerCase();
      return name.contains(query) ||
          code.contains(query) ||
          unit.contains(query);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        AppTextField(
          controller: _searchController,
          label: 'بحث في البنود المستوردة',
          hint: 'اسم البند أو رقمه أو الوحدة',
          prefixIcon: Icons.search,
          onChanged: (String v) => setState(() => _search = v),
        ),
        AppSpacing.verticalSm,
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            _filterChip('الكل (${allDocs.length})', 'all'),
            _filterChip(
              'بانتظار مدة العقد (${allDocs.where((d) => ProjectCosts.nonNegative(d.data()['durationDays']) <= 0).length})',
              'pending_duration',
            ),
            _filterChip(
              'حُددت مدتها (${allDocs.where((d) => ProjectCosts.nonNegative(d.data()['durationDays']) > 0).length})',
              'duration_set',
            ),
          ],
        ),
        AppSpacing.verticalSm,

        if (filtered.isEmpty)
          const AppEmpty(
            icon: Icons.search_off,
            message: 'لا توجد بنود مطابقة للبحث أو التصفية.',
          )
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: filtered.length,
            separatorBuilder: (_, __) => AppSpacing.verticalSm,
            itemBuilder: (context, index) {
              final QueryDocumentSnapshot<Map<String, dynamic>> doc =
                  filtered[index];
              final Map<String, dynamic> data = doc.data();
              return _ImportedBoqItemCard(
                itemId: doc.id,
                data: data,
                indexInList: index,
                formatNum: _formatNum,
                itemTotal: _itemTotalOf(data),
                onEdit: () => _editSavedItem(doc.id, data, index),
                onDelete: () => _deleteSavedItem(doc.id, data),
              );
            },
          ),
      ],
    );
  }

  Widget _filterChip(String label, String value) {
    final bool selected = _statusFilter == value;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => setState(() => _statusFilter = value),
    );
  }

  Widget _noticeBanner({
    required IconData icon,
    required Color color,
    required String text,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: AppTextStyles.bodySecondary.copyWith(
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  double _itemTotalOf(Map<String, dynamic> data) {
    final double boqTotal = ProjectCosts.nonNegative(data['boqTotal']);
    if (boqTotal > 0) return boqTotal;
    final double totalPrice = ProjectCosts.nonNegative(data['totalPrice']);
    if (totalPrice > 0) return totalPrice;
    final double qty = ProjectCosts.nonNegative(data['contractQuantity']);
    final double unitPrice = ProjectCosts.nonNegative(data['unitPrice']) > 0
        ? ProjectCosts.nonNegative(data['unitPrice'])
        : ProjectCosts.nonNegative(data['boqUnitPrice']);
    if (qty > 0 && unitPrice > 0) {
      return ExcelBoqParser.cleanNumber(qty * unitPrice);
    }
    return 0;
  }
}

// ============================================================
// صف بند في جدول المعاينة
// ============================================================

class _PreviewItemRow extends StatelessWidget {
  const _PreviewItemRow({
    required this.item,
    required this.formatNum,
    required this.onEdit,
    required this.onDelete,
  });

  final BoqExcelItem item;
  final String Function(double) formatNum;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              item.code,
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                color: AppColors.primary,
                fontSize: 12,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  item.itemName,
                  style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  children: <Widget>[
                    Text(
                      'الوحدة: ${item.unit.isEmpty ? '—' : item.unit}',
                      style: AppTextStyles.small,
                    ),
                    Text(
                      'الكمية: ${formatNum(item.quantity)}'
                      '${item.quantityComputedFromTotal ? ' (محسوبة)' : ''}',
                      style: AppTextStyles.small,
                    ),
                    Text(
                      'السعر: ${formatNum(item.unitPrice)}',
                      style: AppTextStyles.small,
                    ),
                    Text(
                      'الإجمالي: ${formatNum(item.totalPrice)}',
                      style: AppTextStyles.small.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.success,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'تعديل',
            icon: const Icon(Icons.edit_outlined, size: 20),
            onPressed: onEdit,
          ),
          IconButton(
            tooltip: 'حذف من المعاينة',
            icon: const Icon(Icons.delete_outline, size: 20, color: AppColors.danger),
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}

// ============================================================
// بطاقة بند مستورد محفوظ في Firestore
// ============================================================

class _ImportedBoqItemCard extends StatelessWidget {
  const _ImportedBoqItemCard({
    required this.itemId,
    required this.data,
    required this.indexInList,
    required this.formatNum,
    required this.itemTotal,
    required this.onEdit,
    required this.onDelete,
  });

  final String itemId;
  final Map<String, dynamic> data;
  final int indexInList;
  final String Function(double) formatNum;
  final double itemTotal;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final String name =
        (data['name'] ?? data['typeName'] ?? 'بند بدون اسم').toString().trim();
    final String code = (data['code'] ?? '${indexInList + 1}').toString().trim();
    final String unit = (data['unit'] ?? '').toString().trim();
    final double qty = ProjectCosts.nonNegative(data['contractQuantity']);
    final double unitPrice = ProjectCosts.nonNegative(data['unitPrice']) > 0
        ? ProjectCosts.nonNegative(data['unitPrice'])
        : ProjectCosts.nonNegative(data['boqUnitPrice']);
    final String notes = (data['notes'] ?? '').toString().trim();
    final int durationDays =
        ProjectCosts.nonNegative(data['durationDays']).round();
    final bool hasDuration = durationDays > 0;

    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                constraints: const BoxConstraints(minWidth: 36),
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  code.isEmpty ? '${indexInList + 1}' : code,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: AppColors.primary,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  name,
                  style: AppTextStyles.cardTitle.copyWith(fontSize: 15),
                ),
              ),
              AppStatusBadge(
                text: hasDuration ? 'مدة العقد: $durationDays يوم' : 'بانتظار مدة العقد',
                color: hasDuration ? AppColors.success : AppColors.warning,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 16,
            runSpacing: 8,
            children: <Widget>[
              _metaTag(Icons.straighten_outlined, 'الوحدة', unit.isEmpty ? '—' : unit),
              _metaTag(
                Icons.numbers_outlined,
                'الكمية',
                qty > 0 ? formatNum(qty) : '—',
              ),
              _metaTag(
                Icons.sell_outlined,
                'السعر',
                unitPrice > 0 ? formatNum(unitPrice) : '—',
              ),
              _metaTag(
                Icons.receipt_long_outlined,
                'الإجمالي',
                itemTotal > 0 ? formatNum(itemTotal) : '—',
                valueColor: AppColors.success,
              ),
            ],
          ),
          if (notes.isNotEmpty) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              'ملاحظات: $notes',
              style: AppTextStyles.small,
            ),
          ],
          const Divider(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: <Widget>[
              TextButton.icon(
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('تعديل'),
              ),
              const SizedBox(width: 8),
              TextButton.icon(
                onPressed: onDelete,
                icon: const Icon(
                  Icons.delete_outline,
                  size: 18,
                  color: AppColors.danger,
                ),
                label: const Text(
                  'حذف',
                  style: TextStyle(color: AppColors.danger),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _metaTag(
    IconData icon,
    String label,
    String value, {
    Color? valueColor,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon, size: 15, color: AppColors.textSecondary),
        const SizedBox(width: 4),
        Text('$label: ', style: AppTextStyles.small),
        Text(
          value,
          style: AppTextStyles.small.copyWith(
            fontWeight: FontWeight.w700,
            color: valueColor ?? AppColors.textPrimary,
          ),
        ),
      ],
    );
  }
}
