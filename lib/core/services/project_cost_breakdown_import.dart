import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../utils/cost_lines.dart';
import '../utils/costs.dart';
import 'excel_boq_parser.dart';
import 'project_cost_excel_import.dart';
import 'project_cost_sync.dart';

// =============================================================
// استيراد الكلفة التفصيلية من Excel — مدير التكلفة والإنتاج
// =============================================================
// الملف المتوقع هو ملف «التكلفة التقديرية والموازنة» الذي يُصدَّر
// عادة بعدة أوراق (أو ورقة واحدة بأقسام):
//
//   • بنود العقد        : رقم البند · بند الأعمال · الوحدة · السعر · الكمية · الإجمالي
//   • المواد الأولية    : صنف المادة · الوحدة · سعر الوحدة · الكمية · إجمالي التكلفة
//   • المواد غير الأولية: بنفس أعمدة المواد الأولية
//   • تكلفة العمالة     : تفاصيل الأجور · الوحدة · سعر الوحدة · العدد · الإجمالي
//   • أجور السائقين     : بنفس أعمدة العمالة
//   • مصروفات المعدات   : نوع المعدة · وحدة العمل · عدد المعدات · الإيجار · وحدات العمل
//   • المصروفات الأخرى  : تفاصيل المصروفات · الوحدة · سعر الوحدة · الكمية · الإجمالي
//
// كل بند من بنود العقد يبدأ برقم في عمود «رقم البند» (خلية مدمجة تظهر
// في أول صف من صفوف البند)، وتشترك صفوف البند في الرقم نفسه حتى يظهر
// رقم جديد. الأقسام إما ورقة لكل قسم أو كلها متتابعة في ورقة واحدة
// بفاصل عنوان ورأس أعمدة قبل كل قسم، وقد يتكرر رأس القسم عند انتقال
// الصفحات فيُعامل استمرارًا. أسطر التكلفة تُكتب في حقول CostLines الستة
// المعتمدة على البند (rawMaterialLines ...) مع التكلفة اليدوية عندما لا
// يطابق الإجمالي معادلة القسم، ثم تُحدَّث مجاميع المشروع.
// =============================================================

/// نوع ورقة/قسم في ملف التكلفة.
enum CostBreakdownCategory {
  rawMaterial,
  nonRawMaterial,
  equipment,
  labor,
  driversSupervisors,
  otherExpense,
  contractItems,
  unknown,
}

/// مجموعة بنود ملف التكلفة: بند واحد من بنود العقد وكل أسطر تكاليفه.
class CostBreakdownGroup {
  CostBreakdownGroup({
    required this.serial,
    required this.serialNumber,
    required this.itemName,
  });

  /// نص رقم البند كما ورد في الملف.
  final String serial;

  /// رقم البند كعدد (0 إذا لم يُقرأ).
  final int serialNumber;

  /// وصف البند من عمود «تفاصيل عقد المشروع» أو ورقة بنود العقد.
  String itemName;

  final Map<CostLineKind, List<Map<String, dynamic>>> lines =
      <CostLineKind, List<Map<String, dynamic>>>{};

  void addLine(CostLineKind kind, Map<String, dynamic> line) {
    lines.putIfAbsent(kind, () => <Map<String, dynamic>>[]).add(line);
  }

  bool get hasLines => lines.values.any((List<Map<String, dynamic>> list) {
        return list.isNotEmpty;
      });

  int get lineCount =>
      lines.values.fold<int>(0, (int sum, list) => sum + list.length);

  double totalOf(CostLineKind kind) {
    final CostLineSchema schema = CostLineSchema.of(kind);
    double sum = 0;
    for (final Map<String, dynamic> line
        in lines[kind] ?? const <Map<String, dynamic>>[]) {
      sum += schema.costOf(line);
    }
    return ExcelBoqParser.cleanNumber(sum);
  }

  /// إجمالي كلفة البند في الأقسام الموجودة في الملف.
  double get grandTotal {
    double sum = 0;
    for (final CostLineKind kind in lines.keys) {
      sum += totalOf(kind);
    }
    return ExcelBoqParser.cleanNumber(sum);
  }
}

/// نتيجة قراءة ملف التكلفة التفصيلية.
class CostBreakdownParseResult {
  const CostBreakdownParseResult({
    required this.ok,
    required this.groups,
    required this.warnings,
    required this.foundCategories,
    this.contractItemsCount = 0,
  });

  final bool ok;

  /// بنود الملف التي تحمل أسطر تكلفة واحدة على الأقل.
  final List<CostBreakdownGroup> groups;

  final List<String> warnings;

  /// الأقسام التي عُثر على أوراق لها في الملف.
  final Set<CostLineKind> foundCategories;

  /// عدد بنود العقد المقروءة من ورقة بنود العقد (للمطابقة بالأسماء).
  final int contractItemsCount;

  bool get isEmpty => groups.isEmpty;

  int get lineCount =>
      groups.fold<int>(0, (int sum, group) => sum + group.lineCount);

  Map<CostLineKind, double> totals() {
    final Map<CostLineKind, double> result = <CostLineKind, double>{};
    for (final CostLineKind kind in CostLineKind.values) {
      double sum = 0;
      for (final CostBreakdownGroup group in groups) {
        sum += group.totalOf(kind);
      }
      result[kind] = ExcelBoqParser.cleanNumber(sum);
    }
    return result;
  }
}

/// نتيجة مطابقة مجموعة ملف التكلفة ببند المشروع.
class CostBreakdownMatch {
  const CostBreakdownMatch({
    required this.group,
    this.item,
    this.error,
  });

  final CostBreakdownGroup group;
  final ProjectCostExcelItem? item;

  /// سبب عدم إمكانية الحفظ؛ null يعني أن المجموعة جاهزة للحفظ.
  final String? error;

  bool get canImport => item != null && error == null;
}

/// نتيجة حفظ الكلفة التفصيلية.
class CostBreakdownImportResult {
  const CostBreakdownImportResult({
    required this.updatedItems,
    required this.totalProjectItems,
    required this.updatedLines,
    required this.unmatched,
    required this.projectTotalsSynced,
  });

  final int updatedItems;
  final int totalProjectItems;
  final int updatedLines;
  final List<String> unmatched;
  final bool projectTotalsSynced;
}

// =============================================================
// محلل ملف التكلفة التفصيلية
// =============================================================

class CostBreakdownExcelParser {
  CostBreakdownExcelParser._();

  /// خلية رقمية بالكامل: أرقام وفواصل ومسافات ورموز نسبة/عملة فقط.
  static final RegExp _numericOnlyPattern = RegExp(
    r'^[0-9\u0660-\u0669\u06F0-\u06F9\s,.\u066C\u066B\u066A%\-]+$',
  );

  /// يقرأ كل أوراق الملف ويجمع بنود التكلفة من الأقسام المعروفة.
  ///
  /// يدعم شكلين للملف:
  ///   • ورقة لكل قسم (بنود العقد، المواد الأولية وغير الأولية، ...).
  ///   • كل الأقسام متتابعة في ورقة واحدة، بفاصل عنوان ورأس أعمدة
  ///     «رقم البند ...» قبل كل قسم، مع تكرار رأس القسم عند انتقال الصفحات.
  static CostBreakdownParseResult parseSheets(List<BoqRawSheet> sheets) {
    final List<CostBreakdownGroup> groups = <CostBreakdownGroup>[];
    final Set<CostLineKind> found = <CostLineKind>{};
    final List<String> warnings = <String>[];
    final Map<String, String> contractNames = <String, String>{};
    int contractItemsCount = 0;

    for (final BoqRawSheet sheet in sheets) {
      final List<int> headerRows = _findAllHeaderRows(sheet.rows);
      if (headerRows.isEmpty) {
        // ورقة بلا صف أعمدة (مثل ورقة المعلمات العامة) — لا تُستورد.
        continue;
      }

      // فتح مقطع قسم عند صف الأعمدة، وإغلاقه عند صف الأعمدة التالي
      // أو نهاية الورقة. رأس مكرر للقسم نفسه يُعد استمرارًا للصفحات.
      int segmentStart = -1;
      CostBreakdownCategory segmentCategory = CostBreakdownCategory.unknown;
      String? prevHeaderSignature;
      CostBreakdownCategory? lastDetectedCategory;

      void closeSegment(int endRowIndex) {
        if (segmentStart < 0) return;
        if (segmentCategory == CostBreakdownCategory.contractItems) {
          contractItemsCount += _collectContractNames(
            sheet.rows,
            segmentStart,
            endRowIndex,
            contractNames,
          );
        } else {
          final CostLineKind kind = _kindOf(segmentCategory);
          final Map<int, CostBreakdownGroup> parsed = _readRows(
            sheet.rows,
            segmentStart,
            endRowIndex,
            segmentCategory,
          );
          if (parsed.isEmpty) {
            warnings.add(
              'القسم «${_segmentTitle(sheet.rows, segmentStart)}» '
              'لم يُقرأ منه أي سطر تكلفة — تحقق من أعمدته.',
            );
          } else {
            found.add(kind);
            parsed.forEach((int serialNumber, CostBreakdownGroup sheetGroup) {
              if (!sheetGroup.hasLines) return;
              final CostBreakdownGroup group = _findOrAdd(
                groups,
                serial: sheetGroup.serial,
                serialNumber: serialNumber,
                itemName: sheetGroup.itemName,
              );
              sheetGroup.lines.forEach(
                (CostLineKind k, List<Map<String, dynamic>> imported) {
                  for (final Map<String, dynamic> line in imported) {
                    group.addLine(kind, line);
                  }
                },
              );
            });
          }
        }
        segmentStart = -1;
        segmentCategory = CostBreakdownCategory.unknown;
      }

      for (int i = 0; i < headerRows.length; i++) {
        final int headerRowIndex = headerRows[i];
        final String titleText = _rowsText(
          sheet.rows,
          segmentStart < 0 ? 0 : segmentStart + 1,
          headerRowIndex,
        );
        final String headerText = _rowsText(
          sheet.rows,
          headerRowIndex,
          headerRowIndex + 1,
        );

        // في الملف متعدد الأوراق اسم الورقة يدل على القسم؛ وفي الملف
        // المتراكم في ورقة واحدة يُعتمد عنوان القسم وأعمدته فقط.
        final bool includeSheetName = i == 0;
        CostBreakdownCategory category = detectCategory(
          includeSheetName ? sheet.name : '',
          titleText,
          headerText,
        );

        final String signature = _headerSignature(sheet.rows[headerRowIndex]);

        // رأس بلا عناوين معروفة لكنه مطابق لرأس القسم السابق:
        // تكرار صفحات لنفس القسم (استمرار) وليس قسمًا جديدًا.
        if (category == CostBreakdownCategory.unknown &&
            lastDetectedCategory != null &&
            prevHeaderSignature == signature) {
          category = lastDetectedCategory;
        }
        prevHeaderSignature = signature;

        // رأس غير معروف إطلاقًا: يُتجاهل ويبقى المقطع المفتوح مستمرًا.
        if (category == CostBreakdownCategory.unknown) continue;

        // رأس مكرر للقسم المفتوح: استمرار صفحات — لا مقطعًا جديدًا.
        if (segmentCategory == category) continue;

        // قسم جديد: إغلاق المقطع المفتوح وبدء مقطع جديد.
        closeSegment(headerRowIndex);
        segmentStart = headerRowIndex;
        segmentCategory = category;
        lastDetectedCategory = category;
      }

      // إغلاق المقطع الأخير حتى نهاية الورقة.
      closeSegment(sheet.rows.length);
    }

    // إكمال الأسماء من ورقة بنود العقد إن كانت فاضية.
    for (final CostBreakdownGroup group in groups) {
      if (group.itemName.trim().isEmpty && group.serialNumber > 0) {
        final String? name = contractNames[group.serialNumber.toString()];
        if (name != null && name.trim().isNotEmpty) {
          group.itemName = name;
        }
      }
    }

    // إبقاء البنود التي تحمل أسطر تكلفة فقط.
    final List<CostBreakdownGroup> withLines = groups
        .where((CostBreakdownGroup group) => group.hasLines)
        .toList()
      ..sort((CostBreakdownGroup a, CostBreakdownGroup b) =>
          a.serialNumber.compareTo(b.serialNumber));

    return CostBreakdownParseResult(
      ok: withLines.isNotEmpty,
      groups: withLines,
      warnings: warnings,
      foundCategories: found,
      contractItemsCount: contractItemsCount,
    );
  }

  /// يربط بنود الملف ببنود المشروع: بالرقم أولًا ثم بالاسم ثم تقريبيًا.
  static List<CostBreakdownMatch> matchGroups(
    List<CostBreakdownGroup> groups,
    List<ProjectCostExcelItem> items,
  ) {
    final Map<String, List<ProjectCostExcelItem>> serialIndex =
        <String, List<ProjectCostExcelItem>>{};
    final Map<String, List<ProjectCostExcelItem>> nameIndex =
        <String, List<ProjectCostExcelItem>>{};

    for (final ProjectCostExcelItem item in items) {
      final String serialKey = _serialKey(item.code);
      if (serialKey.isNotEmpty) {
        serialIndex
            .putIfAbsent(serialKey, () => <ProjectCostExcelItem>[])
            .add(item);
      }
      final String nameKey = _nameKey(item.name);
      if (nameKey.isNotEmpty) {
        nameIndex.putIfAbsent(nameKey, () => <ProjectCostExcelItem>[]).add(item);
      }
    }

    final List<CostBreakdownMatch> result = <CostBreakdownMatch>[];
    final Set<String> usedIds = <String>{};

    for (final CostBreakdownGroup group in groups) {
      final List<ProjectCostExcelItem> bySerial = group.serialNumber > 0
          ? (serialIndex[_serialKey(group.serialNumber.toString())] ??
              const <ProjectCostExcelItem>[])
          : const <ProjectCostExcelItem>[];
      final List<ProjectCostExcelItem> byName = group.itemName.trim().isEmpty
          ? const <ProjectCostExcelItem>[]
          : (nameIndex[_nameKey(group.itemName)] ??
              const <ProjectCostExcelItem>[]);

      ProjectCostExcelItem? selected;
      String? error;

      if (bySerial.length == 1) {
        selected = bySerial.single;
      } else if (bySerial.length > 1) {
        error = 'رقم البند ${group.serial} يطابق أكثر من بند في المشروع.';
      } else if (byName.length == 1) {
        selected = byName.single;
      } else if (byName.length > 1) {
        error = 'اسم البند يطابق أكثر من بند في المشروع.';
      } else {
        final List<ProjectCostExcelItem> fuzzy =
            _fuzzyCandidates(group.itemName, items);
        if (fuzzy.length == 1) {
          selected = fuzzy.single;
        } else if (fuzzy.length > 1) {
          error = 'اسم البند يطابق أكثر من بند؛ راجع المجموعة.';
        }
      }

      if (selected == null && error == null) {
        error = 'لم يُعثر على هذا البند داخل المشروع المختار '
            'برقم البند أو الاسم.';
      }

      if (selected != null) {
        if (usedIds.contains(selected.id)) {
          error = 'يوجد أكثر من مجموعة تكلفة لنفس البند؛ '
              'حُذف التكرار من الحفظ.';
        } else {
          usedIds.add(selected.id);
        }
      }

      result.add(
        CostBreakdownMatch(group: group, item: selected, error: error),
      );
    }

    return result;
  }

  // ============================================================
  // اكتشاف نوع الورقة (من العنوان وصف الأعمدة فقط، لا صفوف البيانات)
  // ============================================================

  /// يكتشف نوع الورقة من اسمها وعنوانها وصف أعمدتها.
  ///
  /// النصوص تُطبَّع طرفًا لطرف عبر [_norm] فلا يتأثر الاكتشاف
  /// بالهمزات أو التاء المربوطة أو الياء الأصلية (السائقين ← السايقين،
  /// الضرائب ← الضرايب بعد التطبيع).
  static CostBreakdownCategory detectCategory(
    String sheetName,
    String titleText,
    String headerText,
  ) {
    final String name = _norm(sheetName);
    final String title = _norm(titleText);
    final String header = _norm(headerText);

    final String all = '$name $title $header';
    final String titleAndName = '$name $title';

    // الإبر تُطبَّع قبل المقارنة حتى تطابق النص المطبَّع دائمًا.
    bool has(String needle) => all.contains(_norm(needle));
    bool titleHas(String needle) => titleAndName.contains(_norm(needle));

    // ورقة معلمات عامة تذكر كل الأقسام معًا (لوحة النسب والصناديق)
    // لا تُستورد: لا قاعدة أعمدة واحدة تحكمها.
    final int distinctCategoryHints = <String>{
      'السائقين',
      'العمالة',
      'نوع المعدة',
      'المصروفات الأخرى',
      'الأولية',
      'المواد المباشرة',
    }.where(titleHas).length;
    if (distinctCategoryHints >= 3) {
      return CostBreakdownCategory.unknown;
    }

    // 1) ورقة بنود العقد.
    if (has('بند الأعمال') || has('بنود العقد')) {
      return CostBreakdownCategory.contractItems;
    }

    // 2) أجور السائقين والمشرفين (عنوانها يذكرهم وأعمدتها كأعمدة الأجور).
    if (titleHas('السائقين') || titleHas('المشرفين')) {
      if (!has('نوع المعدة')) {
        return CostBreakdownCategory.driversSupervisors;
      }
    }

    // 3) مصروفات المعدات.
    if (has('نوع المعدة') ||
        has('مصروفات المعدات') ||
        has('استهلاك الديزل')) {
      return CostBreakdownCategory.equipment;
    }

    // 4) تكلفة العمالة.
    if (has('تفاصيل الأجور') ||
        has('الأجور المباشرة') ||
        has('العمالة') ||
        has('أجور العمالة')) {
      return CostBreakdownCategory.labor;
    }

    // 5) المواد غير الأولية (عنوانها يحمل «الغير أولية»).
    if (has('غير أولية') || has('الغير أولية')) {
      return CostBreakdownCategory.nonRawMaterial;
    }

    // 6) المواد الأولية: بعنوانها، أو بأعمدة «صنف/نوع المادة».
    if (has('المواد المباشرة') ||
        has('مواد أولية') ||
        has('الأولية')) {
      return CostBreakdownCategory.rawMaterial;
    }
    if (header.contains(_norm('صنف المادة')) ||
        header.contains(_norm('نوع المادة'))) {
      // عنوان القسم قد يكون مفقودًا أو مدمجًا؛ أعمدة المواد تحسم النوع،
      // و«غير أولية» فُحصت قبلها من العنوان.
      return CostBreakdownCategory.rawMaterial;
    }

    // 7) المصروفات الأخرى.
    if (has('المصروفات الأخرى') ||
        has('مصروفات أخرى') ||
        has('تفاصيل المصروفات') ||
        has('اجمالي تكلفة المصروفات')) {
      return CostBreakdownCategory.otherExpense;
    }

    return CostBreakdownCategory.unknown;
  }

  // ============================================================
  // قراءة ورقة قسم واحد
  // ============================================================

  /// كل صفوف الأعمدة في الورقة: كل صف يحتوي خلية «رقم البند».
  ///
  /// في ملف متراكم بورقة واحدة يظهر صف الأعمدة قبل كل قسم، وقد
  /// يتكرر رأس القسم نفسه عند انتقال الصفحات.
  static List<int> _findAllHeaderRows(List<List<String>> rows) {
    final List<int> result = <int>[];
    for (int r = 0; r < rows.length; r++) {
      for (final String cell in rows[r]) {
        final String n = _norm(cell);
        if (n.contains('رقم البند') || n.contains('رقمالبند')) {
          result.add(r);
          break;
        }
      }
    }
    return result;
  }

  /// بصمة صف الأعمدة للمقارنة بين الأقسام وتكرار الصفحات.
  static String _headerSignature(List<String> headerRow) =>
      _norm(headerRow.join('|'));

  /// عنوان المقطع من أول سطر نصي قبله (لبناء رسائل التحذير).
  static String _segmentTitle(List<List<String>> rows, int headerRowIndex) {
    for (int r = headerRowIndex - 1; r >= 0 && r >= headerRowIndex - 6; r--) {
      for (final String cell in rows[r]) {
        final String text = cell.trim();
        if (text.length >= 4 && _serialNumber(text) == null) return text;
      }
    }
    return 'غير معنون';
  }

  static Map<int, CostBreakdownGroup> _readRows(
    List<List<String>> rows,
    int headerRowIndex,
    int endRowIndex,
    CostBreakdownCategory category,
  ) {
    final _ColumnMap cols = _mapColumns(rows[headerRowIndex], category);
    if (cols.nameColumn == null) return <int, CostBreakdownGroup>{};

    final Map<int, CostBreakdownGroup> groups = <int, CostBreakdownGroup>{};
    CostBreakdownGroup? current;

    final int lastRow = math.min(endRowIndex, rows.length);
    for (int r = headerRowIndex + 1; r < lastRow; r++) {
      final List<String> row = rows[r];
      final String serialText =
          cols.serialColumn == null ? '' : _cell(row, cols.serialColumn!);
      final int? serial = _serialNumber(serialText);
      final String lineName =
          cols.nameColumn == null ? '' : _cell(row, cols.nameColumn!);

      if (serial == null) {
        // صف تكملة: سطر تكلفة لنفس البند الحالي.
        if (lineName.isEmpty || current == null) continue;
        final Map<String, dynamic>? line = _lineFromRow(row, cols, category);
        if (line != null) current.addLine(_kindOf(category), line);
        continue;
      }

      if (current != null && serial == current.serialNumber) {
        // تكرار الرقم في صفوف نفس البند.
        if (lineName.isNotEmpty) {
          final Map<String, dynamic>? line =
              _lineFromRow(row, cols, category);
          if (line != null) current.addLine(_kindOf(category), line);
        }
        continue;
      }

      // بند جديد (أو عودة لرقم بند ظهر سابقًا في الورقة نفسها).
      final String desc = cols.descColumn == null
          ? ''
          : _cell(row, cols.descColumn!);
      final CostBreakdownGroup? existing = groups[serial];
      if (existing != null) {
        current = existing;
        if (current.itemName.trim().isEmpty && desc.trim().isNotEmpty) {
          current.itemName = desc;
        }
      } else {
        current = CostBreakdownGroup(
          serial: serialText.trim(),
          serialNumber: serial,
          itemName: desc,
        );
        groups[serial] = current;
      }

      if (lineName.isNotEmpty) {
        final Map<String, dynamic>? line = _lineFromRow(row, cols, category);
        if (line != null) current.addLine(_kindOf(category), line);
      }
    }

    return groups;
  }

  static _ColumnMap _mapColumns(
    List<String> header,
    CostBreakdownCategory category,
  ) {
    final _ColumnMap cols = _ColumnMap();

    for (int c = 0; c < header.length; c++) {
      final String h = _norm(header[c]);
      if (h.isEmpty) continue;

      if (cols.serialColumn == null &&
          (h.contains(_norm('رقم البند')) || h.contains('رقمالبند'))) {
        cols.serialColumn = c;
        continue;
      }
      if (cols.descColumn == null &&
          (h.contains(_norm('تفاصيل عقد')) ||
              h.contains(_norm('عقد المشروع')))) {
        cols.descColumn = c;
        continue;
      }

      switch (category) {
        case CostBreakdownCategory.rawMaterial:
        case CostBreakdownCategory.nonRawMaterial:
          if (cols.nameColumn == null &&
              (h.contains(_norm('صنف المادة')) ||
                  h.contains(_norm('نوع المادة')))) {
            cols.nameColumn = c;
          } else if (cols.unitColumn == null && _isUnitHeader(h)) {
            cols.unitColumn = c;
          } else if (cols.priceColumn == null &&
              h.contains(_norm('سعر الوحدة'))) {
            cols.priceColumn = c;
          } else if (cols.quantityColumn == null && _isPlainQuantityHeader(h)) {
            cols.quantityColumn = c;
          } else if (cols.totalQuantityColumn == null &&
              h.contains(_norm('اجمالي الكمية'))) {
            cols.totalQuantityColumn = c;
          } else if (cols.perUnitQuantityColumn == null &&
              h.contains(_norm('الكمية')) &&
              h.contains(_norm('لأنتاج'))) {
            cols.perUnitQuantityColumn = c;
          }
          break;

        case CostBreakdownCategory.labor:
        case CostBreakdownCategory.driversSupervisors:
          if (cols.nameColumn == null &&
              h.contains(_norm('تفاصيل الأجور'))) {
            cols.nameColumn = c;
          } else if (cols.unitColumn == null && _isUnitHeader(h)) {
            cols.unitColumn = c;
          } else if (cols.priceColumn == null &&
              h.contains(_norm('سعر الوحدة'))) {
            cols.priceColumn = c;
          } else if (cols.countColumn == null && _isCountHeader(h)) {
            cols.countColumn = c;
          } else if (cols.totalQuantityColumn == null &&
              h.contains(_norm('اجمالي الكمية'))) {
            cols.totalQuantityColumn = c;
          } else if (cols.perUnitQuantityColumn == null &&
              h.contains(_norm('الكمية')) &&
              h.contains(_norm('لأنتاج'))) {
            cols.perUnitQuantityColumn = c;
          }
          break;

        case CostBreakdownCategory.equipment:
          if (cols.nameColumn == null && h.contains(_norm('نوع المعدة'))) {
            cols.nameColumn = c;
          } else if (cols.unitColumn == null &&
              (h.contains(_norm('وحدة عمل المعدة')) ||
                  h == _norm('وحدة عمل'))) {
            cols.unitColumn = c;
          } else if (cols.countColumn == null &&
              h.contains(_norm('عدد المعدات'))) {
            cols.countColumn = c;
          } else if (cols.workUnitsColumn == null &&
              h.contains(_norm('عدد وحدات العمل'))) {
            cols.workUnitsColumn = c;
          } else if (cols.quantityColumn == null &&
              h.contains(_norm('عدد وحدات عمل المعدة'))) {
            cols.quantityColumn = c;
          } else if (cols.adminColumn == null &&
              h.contains(_norm('الرقم الإداري'))) {
            cols.adminColumn = c;
          } else if (cols.priceColumn == null && h.contains(_norm('ايجار'))) {
            // السعر المفضل: شامل المحروقات، وإلا غير شامل.
            if (h.contains(_norm('شامل')) && !h.contains(_norm('غير'))) {
              cols.priceColumn = c;
            } else if (!cols.fallbackPriceColumnFound) {
              cols.fallbackPriceColumn = c;
              cols.fallbackPriceColumnFound = true;
            }
          }
          break;

        case CostBreakdownCategory.otherExpense:
          if (cols.nameColumn == null &&
              h.contains(_norm('تفاصيل المصروفات'))) {
            cols.nameColumn = c;
          } else if (cols.unitColumn == null && _isUnitHeader(h)) {
            cols.unitColumn = c;
          } else if (cols.priceColumn == null &&
              h.contains(_norm('سعر الوحدة'))) {
            cols.priceColumn = c;
          } else if (cols.quantityColumn == null && _isPlainQuantityHeader(h)) {
            cols.quantityColumn = c;
          } else if (cols.totalColumn == null &&
              h.contains(_norm('اجمالي')) &&
              h.contains(_norm('المصروفات'))) {
            cols.totalColumn = c;
          }
          break;

        case CostBreakdownCategory.contractItems:
        case CostBreakdownCategory.unknown:
          break;
      }

      // أعمدة الإجمالي قبل/بعد الضرائب مشتركة بين كل الأقسام.
      if (cols.beforeTaxColumn == null &&
          h.contains(_norm('التكلفة')) &&
          h.contains(_norm('قبل'))) {
        cols.beforeTaxColumn = c;
      } else if (cols.withTaxColumn == null &&
          h.contains(_norm('الضرائب')) &&
          h.contains(_norm('شامل')) &&
          !h.contains(_norm('قبل'))) {
        cols.withTaxColumn = c;
      }
    }

    // سعر المعدات: يُفضَّل شامل المحروقات وإلا غير شامل.
    if (category == CostBreakdownCategory.equipment &&
        cols.priceColumn == null &&
        cols.fallbackPriceColumnFound) {
      cols.priceColumn = cols.fallbackPriceColumn;
    }

    return cols;
  }

  /// يبني سطر تكلفة جاهزًا لحقول CostLines من صف الورقة.
  static Map<String, dynamic>? _lineFromRow(
    List<String> row,
    _ColumnMap cols,
    CostBreakdownCategory category,
  ) {
    final String name = _cell(row, cols.nameColumn!);
    if (name.isEmpty) return null;

    final String unit =
        cols.unitColumn == null ? '' : _cell(row, cols.unitColumn!);
    final double price =
        cols.priceColumn == null ? 0 : _num(row, cols.priceColumn!);
    final double quantity = cols.quantityColumn == null
        ? 0
        : _num(row, cols.quantityColumn!);
    final double totalQuantity = cols.totalQuantityColumn == null
        ? 0
        : _num(row, cols.totalQuantityColumn!);
    final double perUnitQuantity = cols.perUnitQuantityColumn == null
        ? 0
        : _num(row, cols.perUnitQuantityColumn!);
    final double count =
        cols.countColumn == null ? 0 : _num(row, cols.countColumn!);
    final double beforeTax = cols.beforeTaxColumn == null
        ? 0
        : _num(row, cols.beforeTaxColumn!);
    final double withTax =
        cols.withTaxColumn == null ? 0 : _num(row, cols.withTaxColumn!);
    final double sheetTotal =
        cols.totalColumn == null ? 0 : _num(row, cols.totalColumn!);

    // الإجمالي المعتمد: قبل الضرائب، ثم الإجمالي الصريح، ثم شامل الضرائب.
    double total = beforeTax;
    if (total <= 0 && sheetTotal > 0) total = sheetTotal;
    if (total <= 0 && withTax > 0) total = withTax;

    final CostLineSchema schema = CostLineSchema.of(_kindOf(category));
    final Map<String, dynamic> line = <String, dynamic>{};

    switch (category) {
      case CostBreakdownCategory.rawMaterial:
      case CostBreakdownCategory.nonRawMaterial:
        line['materialName'] = name;
        line['unit'] = unit;
        line['unitPrice'] = price;
        line['quantity'] = quantity > 0 ? quantity : totalQuantity;
        break;

      case CostBreakdownCategory.labor:
      case CostBreakdownCategory.driversSupervisors:
        final double effectiveCount = count > 0 ? count : 1;
        double duration = 0;
        if (totalQuantity > 0) {
          duration = totalQuantity / effectiveCount;
        } else if (perUnitQuantity > 0) {
          duration = perUnitQuantity;
        }
        line['job'] = name;
        line['wageBasis'] = _wageBasisOf(unit);
        line['count'] = effectiveCount;
        line['wage'] = price;
        line['duration'] = ExcelBoqParser.cleanNumber(duration);
        break;

      case CostBreakdownCategory.equipment:
        line['equipmentType'] = name;
        line['count'] = count > 0 ? count : 1;
        line['unit'] = unit.isEmpty ? 'ساعة' : unit;
        line['unitPrice'] = price;
        line['quantity'] = quantity > 0
            ? quantity
            : (cols.workUnitsColumn == null ? 0 : _num(row, cols.workUnitsColumn!));
        break;

      case CostBreakdownCategory.otherExpense:
        line['expenseName'] = name;
        line['unit'] = unit.isEmpty ? 'مقطوعية' : unit;
        line['unitPrice'] = price;
        line['quantity'] = quantity > 0 ? quantity : totalQuantity;
        break;

      case CostBreakdownCategory.contractItems:
      case CostBreakdownCategory.unknown:
        return null;
    }

    // لا سطر بلا أي قيمة.
    if (total <= 0 && schema.computedCost(line) <= 0) return null;

    // التكلفة اليدوية عندما لا يطابق إجمالي الورقة معادلة القسم.
    if (total > 0) {
      final double computed = schema.computedCost(line);
      final double tolerance =
          0.005 * math.max(total, math.max(computed, 1.0));
      if ((computed - total).abs() > tolerance) {
        line[CostLineSchema.costKey] = total;
        line[CostLineSchema.manualKey] = true;
      }
    }

    return line;
  }

  // ============================================================
  // ورقة بنود العقد: أسماء البنود حسب الأرقام (للمطابقة والعرض)
  // ============================================================

  static int _collectContractNames(
    List<List<String>> rows,
    int headerRowIndex,
    int endRowIndex,
    Map<String, String> names,
  ) {
    int count = 0;
    final int lastRow = math.min(endRowIndex, rows.length);
    for (int r = headerRowIndex + 1; r < lastRow; r++) {
      final List<String> row = rows[r];
      for (int c = 0; c < row.length; c++) {
        final int? serial = _serialNumber(row[c]);
        if (serial == null || serial <= 0) continue;

        // اسم البند: أول خلية نصية طويلة غير رقمية بعد رقم البند.
        for (int k = c + 1; k < row.length; k++) {
          final String candidate = row[k].trim();
          if (candidate.length < 5) continue;
          if (_isNumericCell(candidate)) {
            continue; // تخطَّ الأعمدة الرقمية.
          }
          final String key = serial.toString();
          if (!names.containsKey(key)) {
            names[key] = candidate;
            count++;
          }
          break;
        }
      }
    }
    return count;
  }

  // ============================================================
  // أدوات نصية ورقمية
  // ============================================================

  static CostLineKind _kindOf(CostBreakdownCategory category) {
    switch (category) {
      case CostBreakdownCategory.rawMaterial:
        return CostLineKind.rawMaterial;
      case CostBreakdownCategory.nonRawMaterial:
        return CostLineKind.nonRawMaterial;
      case CostBreakdownCategory.equipment:
        return CostLineKind.equipment;
      case CostBreakdownCategory.labor:
        return CostLineKind.labor;
      case CostBreakdownCategory.driversSupervisors:
        return CostLineKind.driversSupervisors;
      case CostBreakdownCategory.otherExpense:
        return CostLineKind.otherExpense;
      case CostBreakdownCategory.contractItems:
      case CostBreakdownCategory.unknown:
        throw ArgumentError('القسم لا يقابل قسم تكلفة: $category');
    }
  }

  /// تطبيع شامل للبحث: بدون همزات وتاء مربوطة وفواصل موحدة.
  static String _norm(String input) =>
      ExcelBoqParser.normalizeArabic(input.replaceAll('/', ' '));

  static String _cell(List<String> row, int index) =>
      index < row.length ? row[index].trim() : '';

  static double _num(List<String> row, int index) {
    if (index >= row.length) return 0;
    final double? value = ExcelBoqParser.parseArabicNumber(row[index]);
    return value == null || value < 0 ? 0 : value;
  }

  /// هل الخلية رقمية بالكامل (سعر أو كمية أو نسبة) وليست نصًا وصفًا؟
  static bool _isNumericCell(String cell) {
    final String t = cell.trim();
    if (t.isEmpty) return false;
    return _numericOnlyPattern.hasMatch(t);
  }

  /// هل الخلية رقم بند صحيح (1..99999)؟
  static int? _serialNumber(String text) {
    final double? value = ExcelBoqParser.parseArabicNumber(text);
    if (value == null) return null;
    // رقم البند عدد صحيح؛ تُستبعد الأسعار والكميات العشرية والكبيرة.
    if (value < 1 || value > 99999) return null;
    if (value != value.roundToDouble()) return null;
    return value.toInt();
  }

  static bool _isUnitHeader(String h) {
    if (h.contains(_norm('وحدة عمل'))) return false;
    if (h.contains(_norm('نسب الضرائب'))) return false;
    return h == _norm('الوحدة') || h.contains(_norm('الوحدة '));
  }

  /// عمود الكمية العادي: ليس الإجمالية ولا لكل إنتاج وحدة.
  static bool _isPlainQuantityHeader(String h) {
    if (!h.contains(_norm('كمية'))) return false;
    if (h.contains(_norm('اجمالي'))) return false;
    if (h.contains(_norm('لأنتاج'))) return false;
    return true;
  }

  /// عمود العدد: «العدد» أو «عدد المعدات» فقط.
  static bool _isCountHeader(String h) {
    if (h.contains(_norm('عدد وحدات'))) return false;
    if (h.contains(_norm('عدد المعدات'))) return true;
    return h == _norm('العدد');
  }

  /// أساس الأجرة من وحدة الورقة.
  ///
  /// الإبر من الجذر (يوم/ساع) لتطابق المفرد والجمع بعد التطبيع.
  static String _wageBasisOf(String unit) {
    final String n = _norm(unit);
    if (n.contains(_norm('يوم'))) return 'يومي';
    if (n.contains(_norm('ساع'))) return 'ساعي';
    return 'للوحدة';
  }

  static String _nameKey(String value) =>
      ExcelBoqParser.normalizeArabic(value);

  static String _serialKey(String value) {
    final double? number = ExcelBoqParser.parseArabicNumber(value);
    if (number == null || number < 1 || number > 99999) return '';
    return number.toInt().toString();
  }

  static List<ProjectCostExcelItem> _fuzzyCandidates(
    String groupName,
    List<ProjectCostExcelItem> items,
  ) {
    final String key = _nameKey(groupName);
    if (key.length < 8) return const <ProjectCostExcelItem>[];

    return items.where((ProjectCostExcelItem item) {
      final String other = _nameKey(item.name);
      if (other.length < 8) return false;
      return key.contains(other) || other.contains(key);
    }).toList();
  }

  static String _rowsText(
    List<List<String>> rows,
    int from,
    int toExclusive,
  ) {
    final StringBuffer buffer = StringBuffer();
    for (int r = from; r < toExclusive && r < rows.length; r++) {
      buffer.write(rows[r].join(' | '));
      buffer.write('\n');
    }
    return buffer.toString();
  }

  static CostBreakdownGroup _findOrAdd(
    List<CostBreakdownGroup> groups, {
    required String serial,
    required int serialNumber,
    required String itemName,
  }) {
    for (final CostBreakdownGroup group in groups) {
      if (group.serialNumber == serialNumber) {
        if (group.itemName.trim().isEmpty && itemName.trim().isNotEmpty) {
          group.itemName = itemName;
        }
        return group;
      }
    }
    final CostBreakdownGroup group = CostBreakdownGroup(
      serial: serial,
      serialNumber: serialNumber,
      itemName: itemName,
    );
    groups.add(group);
    return group;
  }
}

/// خريطة أعمدة ورقة القسم.
class _ColumnMap {
  int? serialColumn;
  int? descColumn;
  int? nameColumn;
  int? unitColumn;
  int? priceColumn;
  int? quantityColumn;
  int? totalQuantityColumn;
  int? perUnitQuantityColumn;
  int? countColumn;
  int? workUnitsColumn;
  int? adminColumn;
  int? beforeTaxColumn;
  int? withTaxColumn;
  int? totalColumn;
  int? fallbackPriceColumn;
  bool fallbackPriceColumnFound = false;
}

// =============================================================
// خدمة الحفظ في Firestore
// =============================================================

class CostBreakdownImportService {
  CostBreakdownImportService._();

  static FirebaseFirestore get _firestore => FirebaseFirestore.instance;
  static FirebaseAuth get _auth => FirebaseAuth.instance;

  /// حد Firestore الآمن للعمليات في الدفعة الواحدة.
  static const int _maxOperationsPerBatch = 400;

  /// يحفظ المجموعات المطابقة في بنود المشروع المحدد فقط.
  ///
  /// الأقسام الموجودة في الملف تُستبدل بأخطها من الملف، والأقسام الغائبة
  /// تبقى كما هي. لا يُنشئ بنودًا ولا يحذفها ولا يغيّر الكميات أو قيمة العقد.
  static Future<CostBreakdownImportResult> importMatches({
    required String projectId,
    required List<CostBreakdownMatch> matches,
    required String fileName,
  }) async {
    if (projectId.trim().isEmpty) {
      throw Exception('معرّف المشروع غير صالح.');
    }

    final User? user = _auth.currentUser;
    if (user == null) {
      throw Exception('انتهت جلسة تسجيل الدخول.');
    }

    final snapshot = await _firestore
        .collection('items')
        .where('projectId', isEqualTo: projectId)
        .get();
    if (snapshot.docs.isEmpty) {
      throw Exception('لا توجد بنود في المشروع المختار.');
    }

    final Map<String, QueryDocumentSnapshot<Map<String, dynamic>>> currentById =
        <String, QueryDocumentSnapshot<Map<String, dynamic>>>{
      for (final doc in snapshot.docs) doc.id: doc,
    };

    final List<String> unmatched = <String>[];
    final Set<String> updatedItemIds = <String>{};
    int updatedLines = 0;
    final String sourceName =
        fileName.trim().isEmpty ? 'ملف Excel' : fileName.trim();

    final List<_BreakdownWrite> writes = <_BreakdownWrite>[];

    for (final CostBreakdownMatch match in matches) {
      if (!match.canImport) {
        unmatched.add(
          '${match.group.itemName.isEmpty ? 'بند رقم ${match.group.serial}' : match.group.itemName}: '
          '${match.error ?? 'لم يتم العثور على بند مطابق.'}',
        );
        continue;
      }

      final ProjectCostExcelItem item = match.item!;
      final currentDoc = currentById[item.id];
      if (currentDoc == null ||
          (currentDoc.data()['projectId'] ?? '').toString() != projectId) {
        unmatched.add(
          '${match.group.itemName}: البند لم يعد داخل المشروع.',
        );
        continue;
      }
      if (!updatedItemIds.add(item.id)) {
        // لا نضاعف الحفظ لنفس البند.
        continue;
      }

      final Map<String, dynamic> current = currentDoc.data();
      final double contractQuantity =
          ProjectCosts.nonNegative(current['contractQuantity']);
      final double executedQuantity =
          ProjectCosts.nonNegative(current['executedQuantity']);

      // الأسطر المخططة الحالية ثم استبدال أقسام الملف فقط.
      final CostLines lines = CostLines.fromData(
        current,
        contractQuantity: contractQuantity,
        unit: (current['unit'] ?? '').toString(),
      );

      int groupLines = 0;
      match.group.lines
          .forEach((CostLineKind kind, List<Map<String, dynamic>> imported) {
        if (imported.isEmpty) return;
        lines.byKind[kind] = List<Map<String, dynamic>>.from(imported);
        groupLines += imported.length;
      });
      if (groupLines == 0) continue;
      updatedLines += groupLines;

      final Map<String, dynamic> saveData = lines.toSaveData(
        contractQuantity: contractQuantity,
      );

      saveData.addAll(<String, dynamic>{
        'costsImportedFromExcel': true,
        'costsImportedFileName': sourceName,
        'costsImportedAt': FieldValue.serverTimestamp(),
        'costsImportedBy': user.uid,
        'detailsAdded': true,
        // مرآة تكلفة المنفذ من تكلفة الوحدة الجديدة (كما في الإدخال اليدوي).
        ProjectCosts.executedCostField: ExcelBoqParser.cleanNumber(
          ProjectCosts.totalUnitCost(saveData) * executedQuantity,
        ),
        'updatedAt': FieldValue.serverTimestamp(),
        'updatedBy': user.uid,
      });

      writes.add(_BreakdownWrite(currentDoc.reference, saveData));
      writes.add(
        _BreakdownWrite(
          _firestore.collection('item_details').doc(item.id),
          saveData,
        ),
      );
    }

    if (writes.isEmpty) {
      throw Exception(
        'لا توجد مجموعات تكلفة مطابقة وصالحة للحفظ في المشروع المختار.',
      );
    }

    WriteBatch batch = _firestore.batch();
    int operations = 0;

    Future<void> flushBatch() async {
      if (operations == 0) return;
      await batch.commit();
      batch = _firestore.batch();
      operations = 0;
    }

    for (final _BreakdownWrite write in writes) {
      if (operations >= _maxOperationsPerBatch) {
        await flushBatch();
      }
      batch.set(write.reference, write.data, SetOptions(merge: true));
      operations++;
    }
    await flushBatch();

    // تحديث مجاميع تكاليف المشروع من بنوده.
    bool totalsSynced = true;
    try {
      await ProjectCostSync.applyTotals(projectId);
    } catch (_) {
      totalsSynced = false;
    }

    return CostBreakdownImportResult(
      updatedItems: updatedItemIds.length,
      totalProjectItems: snapshot.docs.length,
      updatedLines: updatedLines,
      unmatched: unmatched,
      projectTotalsSynced: totalsSynced,
    );
  }
}

class _BreakdownWrite {
  const _BreakdownWrite(this.reference, this.data);

  final DocumentReference<Map<String, dynamic>> reference;
  final Map<String, dynamic> data;
}
