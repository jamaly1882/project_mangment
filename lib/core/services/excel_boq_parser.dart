import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

// ============================================================
// قارئ ومستورد جدول كميات المشاريع من ملفات إكسل (BOQ Excel Parser)
// ============================================================
//
// يدعم العمل على الويب (Flutter Web) والجوال (Android / iOS) دون أي
// اعتماد خارجي جديد (يستخدم dart:convert و dart:typed_data فقط):
//
//   • ملفات .xlsx (ZIP + DEFLATE + OOXML SpreadsheetML) — Excel / WPS / Google Sheets.
//   • ملفات .xls (XML Spreadsheet 2003 + ملفات Excel الثنائية القديمة BIFF8 OLE2).
//   • ملفات .csv و .tsv والنصوص الملصوقة مباشرة من إكسل.
//   • تصدير نموذج إكسل جاهز (.xlsx) وتصدير بنود المشروع (.xlsx) باتجاه RTL.
//
// يتعرف تلقائيًا على أعمدة جدول الكميات العربية والإنجليزية، بما فيها
// نموذج «جدول كميات شارع غزة» (م | بيان الاعمال | الوحدة | الكمية |
// سعر الوحدة | الإجمالي | ملاحظات) والأعمدة الأربعة (اسم البند | الوحدة |
// السعر | الإجمالي) حيث تُحسب الكمية تلقائيًا = الإجمالي ÷ السعر إن لم تُذكر.
// ============================================================

/// بند واحد مستخرج من ملف إكسل لجدول الكميات.
class BoqExcelItem {
  BoqExcelItem({
    required this.serialNumber,
    required this.code,
    required this.itemName,
    required this.unit,
    required this.quantity,
    required this.unitPrice,
    required this.totalPrice,
    this.notes = '',
    this.quantityComputedFromTotal = false,
    this.warnings = const <String>[],
  });

  int serialNumber;
  String code;
  String itemName;
  String unit;
  double quantity;
  double unitPrice;
  double totalPrice;
  String notes;
  bool quantityComputedFromTotal;
  List<String> warnings;

  BoqExcelItem copyWith({
    int? serialNumber,
    String? code,
    String? itemName,
    String? unit,
    double? quantity,
    double? unitPrice,
    double? totalPrice,
    String? notes,
    bool? quantityComputedFromTotal,
    List<String>? warnings,
  }) {
    return BoqExcelItem(
      serialNumber: serialNumber ?? this.serialNumber,
      code: code ?? this.code,
      itemName: itemName ?? this.itemName,
      unit: unit ?? this.unit,
      quantity: quantity ?? this.quantity,
      unitPrice: unitPrice ?? this.unitPrice,
      totalPrice: totalPrice ?? this.totalPrice,
      notes: notes ?? this.notes,
      quantityComputedFromTotal:
          quantityComputedFromTotal ?? this.quantityComputedFromTotal,
      warnings: warnings ?? this.warnings,
    );
  }

  Map<String, dynamic> toFirestoreFields({
    required String projectId,
    required String projectName,
    String governorateId = '',
    String? boqFileName,
  }) {
    final String cleanName = itemName.trim();
    final String cleanCode = code.trim().isEmpty ? '$serialNumber' : code.trim();
    final String cleanUnit = unit.trim();
    final String cleanNotes = notes.trim();

    return <String, dynamic>{
      'projectId': projectId,
      'projectName': projectName,
      if (governorateId.trim().isNotEmpty) 'governorateId': governorateId.trim(),
      'name': cleanName,
      'itemDefinitionName': cleanName,
      'typeName': cleanName,
      'code': cleanCode,
      'serialNumber': serialNumber,
      'unit': cleanUnit,
      'contractQuantity': quantity,
      'unitPrice': unitPrice,
      'boqUnitPrice': unitPrice,
      'boqTotal': totalPrice,
      'totalPrice': totalPrice,
      if (cleanNotes.isNotEmpty) 'notes': cleanNotes,
      if (cleanNotes.isNotEmpty) 'notesText': cleanNotes,
      'importedFromExcel': true,
      'source': 'excel_import',
      'customItem': true,
      'itemDefinitionId': null,
      'typeId': null,
      if (boqFileName != null && boqFileName.trim().isNotEmpty)
        'boqFileName': boqFileName.trim(),
      'durationDays': null,
      'contractDurationAdded': false,
      'contractDurationAddedBy': null,
      'contractDurationAddedByName': null,
      'contractDurationAddedAt': null,
      'contractStartDate': null,
      'contractEndDate': null,
      'executionStartDate': null,
      'executionEndDate': null,
      'executedQuantity': 0.0,
      'detailsAdded': false,
      'status': 'active',
    };
  }

  static BoqExcelItem fromFirestore(Map<String, dynamic> data, int fallbackIndex) {
    final int serial = _toInt(data['serialNumber']) ??
        _toInt(data['code']) ??
        (fallbackIndex + 1);
    final String codeText = (data['code'] ?? '').toString().trim();
    final String nameText = (data['name'] ??
            data['typeName'] ??
            data['itemDefinitionName'] ??
            '')
        .toString()
        .trim();
    final String unitText = (data['unit'] ?? '').toString().trim();
    final double qty = _toDouble(data['contractQuantity']);
    final double price = _firstPositive(
      _toDouble(data['unitPrice']),
      _toDouble(data['boqUnitPrice']),
      _toDouble(data['previousPrice']),
    );
    final double savedTotal = _firstPositive(
      _toDouble(data['boqTotal']),
      _toDouble(data['totalPrice']),
    );
    final double total = savedTotal > 0 ? savedTotal : _cleanDouble(qty * price);

    return BoqExcelItem(
      serialNumber: serial,
      code: codeText.isEmpty ? '$serial' : codeText,
      itemName: nameText,
      unit: unitText,
      quantity: qty,
      unitPrice: price,
      totalPrice: total,
      notes: (data['notes'] ?? data['notesText'] ?? '').toString().trim(),
    );
  }

  static int? _toInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value == null) return null;
    final parsed = int.tryParse(value.toString().trim());
    return parsed;
  }

  static double _toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    if (value == null) return 0;
    return ExcelBoqParser.parseArabicNumber(value) ?? 0;
  }

  static double _firstPositive(double a, double b, [double c = 0]) {
    if (a > 0) return a;
    if (b > 0) return b;
    return c > 0 ? c : 0;
  }

  static double _cleanDouble(double value) {
    if (!value.isFinite) return 0;
    final rounded = double.parse(value.toStringAsFixed(4));
    return rounded == -0.0 ? 0.0 : rounded;
  }
}

/// خريطة الأعمدة المكتشفة في ورقة الإكسل أو الملف.
class BoqColumnMapping {
  const BoqColumnMapping({
    required this.headerRowIndex,
    this.codeColumn,
    this.nameColumn,
    this.unitColumn,
    this.quantityColumn,
    this.priceColumn,
    this.totalColumn,
    this.notesColumn,
    this.usedFallbackColumns = false,
    this.isManual = false,
  });

  /// خريطة أعمدة يحددها المستخدم يدويًا عند استيراد أي ملف بأي تنسيق.
  const BoqColumnMapping.manual({
    required this.headerRowIndex,
    this.codeColumn,
    this.nameColumn,
    this.unitColumn,
    this.quantityColumn,
    this.priceColumn,
    this.totalColumn,
    this.notesColumn,
  })  : usedFallbackColumns = false,
        isManual = true;

  final int headerRowIndex;
  final int? codeColumn;
  final int? nameColumn;
  final int? unitColumn;
  final int? quantityColumn;
  final int? priceColumn;
  final int? totalColumn;
  final int? notesColumn;
  final bool usedFallbackColumns;
  final bool isManual;

  BoqColumnMapping copyWith({
    int? headerRowIndex,
    int? codeColumn,
    int? nameColumn,
    int? unitColumn,
    int? quantityColumn,
    int? priceColumn,
    int? totalColumn,
    int? notesColumn,
    bool clearCode = false,
    bool clearUnit = false,
    bool clearQty = false,
    bool clearPrice = false,
    bool clearTotal = false,
    bool clearNotes = false,
    bool? usedFallbackColumns,
    bool? isManual,
  }) {
    return BoqColumnMapping(
      headerRowIndex: headerRowIndex ?? this.headerRowIndex,
      codeColumn: clearCode ? null : (codeColumn ?? this.codeColumn),
      nameColumn: nameColumn ?? this.nameColumn,
      unitColumn: clearUnit ? null : (unitColumn ?? this.unitColumn),
      quantityColumn: clearQty ? null : (quantityColumn ?? this.quantityColumn),
      priceColumn: clearPrice ? null : (priceColumn ?? this.priceColumn),
      totalColumn: clearTotal ? null : (totalColumn ?? this.totalColumn),
      notesColumn: clearNotes ? null : (notesColumn ?? this.notesColumn),
      usedFallbackColumns: usedFallbackColumns ?? this.usedFallbackColumns,
      isManual: isManual ?? this.isManual,
    );
  }

  String get summaryArabic {
    final List<String> parts = <String>[
      if (nameColumn != null) 'اسم البند',
      if (unitColumn != null) 'الوحدة',
      if (quantityColumn != null) 'الكمية',
      if (priceColumn != null) 'السعر',
      if (totalColumn != null) 'الإجمالي',
      if (notesColumn != null) 'ملاحظات',
    ];
    if (parts.isEmpty) return 'لم تُكتشف الأعمدة';
    return parts.join(' • ');
  }
}

/// ورقة عمل خام مقروءة من ملف إكسل.
class BoqRawSheet {
  const BoqRawSheet({
    required this.name,
    required this.rows,
  });

  final String name;
  final List<List<String>> rows;
}

/// نتيجة تحليل ورقة عمل واحدة كجدول كميات.
class BoqParsedSheet {
  const BoqParsedSheet({
    required this.sheetName,
    required this.items,
    required this.skippedSummaryRows,
    required this.supervisionAllowance,
    required this.grandTotal,
    required this.columnMapping,
    required this.warnings,
    required this.errors,
  });

  final String sheetName;
  final List<BoqExcelItem> items;
  final int skippedSummaryRows;
  final double supervisionAllowance;
  final double grandTotal;
  final BoqColumnMapping columnMapping;
  final List<String> warnings;
  final List<String> errors;

  double get itemsTotal {
    double sum = 0;
    for (final BoqExcelItem item in items) {
      sum += item.totalPrice;
    }
    return BoqExcelItem._cleanDouble(sum);
  }

  double get effectiveGrandTotal {
    if (grandTotal > 0 && grandTotal >= itemsTotal) return grandTotal;
    if (supervisionAllowance > 0) {
      return BoqExcelItem._cleanDouble(itemsTotal + supervisionAllowance);
    }
    return itemsTotal;
  }

  int get computedQuantityCount =>
      items.where((BoqExcelItem e) => e.quantityComputedFromTotal).length;
}

/// النتيجة الكاملة لتحليل أي ملف بنود (بكل أوراقه وخصائصه).
class BoqParseResult {
  const BoqParseResult({
    required this.ok,
    required this.fileName,
    required this.sheets,
    required this.rawSheets,
    this.selectedSheetIndex = 0,
    this.errorMessage = '',
    this.detectedFormat = '',
    this.looksLikeScannedPdf = false,
    this.extractedRawText = '',
  });

  final bool ok;
  final String fileName;
  final List<BoqParsedSheet> sheets;
  final List<BoqRawSheet> rawSheets;
  final int selectedSheetIndex;
  final String errorMessage;
  final String detectedFormat;
  final bool looksLikeScannedPdf;
  final String extractedRawText;

  BoqParsedSheet? get selectedSheet {
    if (sheets.isEmpty) return null;
    final int idx = selectedSheetIndex.clamp(0, sheets.length - 1);
    return sheets[idx];
  }

  BoqParseResult selectSheet(int index) {
    if (sheets.isEmpty) return this;
    return BoqParseResult(
      ok: ok,
      fileName: fileName,
      sheets: sheets,
      rawSheets: rawSheets,
      selectedSheetIndex: index.clamp(0, sheets.length - 1),
      errorMessage: errorMessage,
      detectedFormat: detectedFormat,
      looksLikeScannedPdf: looksLikeScannedPdf,
      extractedRawText: extractedRawText,
    );
  }

  /// إعادة تحليل الورقة الحالية بخريطة أعمدة يدوية يختارها المستخدم.
  BoqParseResult withManualMapping(BoqColumnMapping customMapping) {
    if (rawSheets.isEmpty) return this;
    final int idx = selectedSheetIndex.clamp(0, rawSheets.length - 1);
    final List<BoqParsedSheet> updatedSheets =
        List<BoqParsedSheet>.from(sheets);
    final BoqParsedSheet reparsed = parseTableRows(
      rawSheets[idx].rows,
      sheetName: rawSheets[idx].name,
      customMapping: customMapping,
    );
    if (idx < updatedSheets.length) {
      updatedSheets[idx] = reparsed;
    } else {
      updatedSheets.add(reparsed);
    }
    return BoqParseResult(
      ok: updatedSheets.any((BoqParsedSheet s) => s.items.isNotEmpty),
      fileName: fileName,
      sheets: updatedSheets,
      rawSheets: rawSheets,
      selectedSheetIndex: idx,
      errorMessage: reparsed.items.isNotEmpty ? '' : reparsed.errors.join(' '),
      detectedFormat: detectedFormat,
      looksLikeScannedPdf: looksLikeScannedPdf,
      extractedRawText: extractedRawText,
    );
  }
}

// ============================================================
// المحلل الشامل لأي ملف يحتوي على بنود للمشروع
// ============================================================

class ExcelBoqParser {
  ExcelBoqParser._();

  /// تحليل أي ملف بايتات يحتوي على بنود للمشروع:
  /// Excel (.xlsx / .xls / .xlsm) / PDF / Word (.docx) / ODS / HTML / XML / JSON / CSV / TXT / RTF.
  static BoqParseResult parseBytes(
    Uint8List bytes, {
    String fileName = '',
  }) {
    if (bytes.isEmpty) {
      return BoqParseResult(
        ok: false,
        fileName: fileName,
        sheets: const <BoqParsedSheet>[],
        rawSheets: const <BoqRawSheet>[],
        errorMessage: 'الملف فارغ ولا يحتوي على بيانات.',
      );
    }

    final String ext = _extensionOf(fileName);

    try {
      List<BoqRawSheet> rawSheets = const <BoqRawSheet>[];
      String detectedFormat = '';
      bool looksScannedPdf = false;
      String extractedRawText = '';

      // 1) ملفات ZIP: xlsx / xlsm / ods / docx / ots / docm / xml-or-csv داخل zip
      if (_isZip(bytes)) {
        final Map<String, Uint8List> files = _ZipReader.extractAll(bytes);
        if (_hasZipEntry(files, 'xl/workbook.xml')) {
          detectedFormat = ext == 'xlsm' ? 'Excel (.xlsm)' : 'Excel (.xlsx)';
          rawSheets = _XlsxReader.readWorkbook(bytes);
        } else if (_hasZipEntry(files, 'word/document.xml')) {
          detectedFormat = 'Word (.docx)';
          rawSheets = _DocxReader.readWorkbook(bytes);
          extractedRawText = rawSheets
              .expand((BoqRawSheet s) => s.rows)
              .map((List<String> r) => r.where((String c) => c.isNotEmpty).join('\t'))
              .join('\n');
        } else if (_hasZipEntry(files, 'content.xml')) {
          final Uint8List? contentBytes = _findZipEntry(files, 'content.xml');
          final String contentXml =
              contentBytes != null ? _decodeXmlBytes(contentBytes) : '';
          if (contentXml.toLowerCase().contains('<table:table')) {
            detectedFormat = 'جداول LibreOffice (.ods)';
            rawSheets = _OdsReader.readWorkbook(contentXml);
          } else {
            detectedFormat = 'ملف XML مضغوط';
            rawSheets = _GenericXmlReader.readWorkbook(contentXml);
          }
        } else {
          final MapEntry<String, Uint8List>? fallbackEntry =
              _firstReadableZipEntry(files);
          if (fallbackEntry != null) {
            final String txt = _decodeText(fallbackEntry.value);
            detectedFormat = 'ملف مضغوط (${fallbackEntry.key})';
            extractedRawText = txt;
            rawSheets = _parseAnyTextOrStructured(
              txt,
              sheetName: _cleanFileName(fallbackEntry.key, fallback: 'ورقة 1'),
            );
          } else {
            throw const FormatException(
              'الملف المضغوط لا يحتوي على جدول بنود مقروء.',
            );
          }
        }
      }
      // 2) حاوية OLE2 الثنائية (.xls القديم / .doc قديم)
      else if (_isOle2(bytes)) {
        try {
          rawSheets = _Biff8Reader.readWorkbook(bytes);
          if (rawSheets.isNotEmpty) {
            detectedFormat = 'Excel قديم (.xls)';
          } else {
            throw const FormatException('لم يُعثر على جدول Excel ثنائي.');
          }
        } catch (_) {
          final String fallbackText = _extractPrintableTextFromBinary(bytes);
          if (fallbackText.trim().isNotEmpty) {
            detectedFormat = 'ملف ثنائي نصي';
            extractedRawText = fallbackText;
            rawSheets = _parseAnyTextOrStructured(
              fallbackText,
              sheetName: _cleanFileName(fileName, fallback: 'ورقة 1'),
            );
          } else {
            rethrow;
          }
        }
      }
      // 3) ملفات PDF (سواء كان الامتداد .pdf أو يبدأ بتوقيع %PDF)
      else if (_isPdf(bytes) || ext == 'pdf') {
        detectedFormat = 'PDF';
        final _PdfExtractResult pdfRes = _PdfReader.readWorkbook(bytes);
        rawSheets = pdfRes.sheets;
        looksScannedPdf = pdfRes.looksScannedOrEmpty;
        extractedRawText = pdfRes.plainText;
        if (pdfRes.looksScannedOrEmpty) {
          return BoqParseResult(
            ok: false,
            fileName: fileName,
            sheets: const <BoqParsedSheet>[],
            rawSheets: const <BoqRawSheet>[],
            errorMessage:
                'ملف الـ PDF يبدو ممسوحًا ضوئيًا (صورة بدون نص قابل للاستخراج التلقائي). '
                'يمكنك نسخ جدول البنود ولصقه هنا مباشرة، أو إدخال البنود في المعاينة.',
            detectedFormat: detectedFormat,
            looksLikeScannedPdf: true,
            extractedRawText: extractedRawText,
          );
        }
      }
      // 4) ملفات HTML (بما فيها ملفات Excel المحفوظة كـ HTML بامتداد .xls!)
      else if (_looksLikeHtml(bytes) ||
          ext == 'html' ||
          ext == 'htm' ||
          ext == 'xhtml') {
        detectedFormat = 'جدول HTML';
        final String htmlText = _decodeText(bytes);
        rawSheets = _HtmlTableReader.readTables(htmlText);
        if (rawSheets.isEmpty) {
          final String plain = _stripHtmlToText(htmlText);
          extractedRawText = plain;
          rawSheets = <BoqRawSheet>[
            BoqRawSheet(name: 'صفحة HTML', rows: _parseDelimitedRows(plain)),
          ];
        }
      }
      // 5) ملفات XML (بما فيها XML Spreadsheet 2003 و XML عام)
      else if (_looksLikeXmlSpreadsheet(bytes) || ext == 'xml') {
        final String xmlText = _decodeText(bytes);
        if (_looksLikeXmlSpreadsheet(bytes) ||
            xmlText.toLowerCase().contains('urn:schemas-microsoft-com:office:spreadsheet')) {
          detectedFormat = 'Excel XML 2003';
          rawSheets = _XmlSpreadsheetReader.readWorkbook(xmlText);
        } else if (xmlText.toLowerCase().contains('<html') ||
            xmlText.toLowerCase().contains('<table')) {
          detectedFormat = 'جدول HTML';
          rawSheets = _HtmlTableReader.readTables(xmlText);
        } else {
          detectedFormat = 'XML';
          rawSheets = _GenericXmlReader.readWorkbook(xmlText);
        }
        extractedRawText = xmlText;
      }
      // 6) ملفات JSON
      else if (_looksLikeJson(bytes) || ext == 'json') {
        detectedFormat = 'JSON';
        final String jsonText = _decodeText(bytes);
        extractedRawText = jsonText;
        rawSheets = _JsonBoqReader.readJson(jsonText);
      }
      // 7) RTF أو CSV أو TSV أو TXT أو MD أو أي ملف نصي آخر!
      else {
        String text = _decodeText(bytes);
        if (_looksLikeRtf(text) || ext == 'rtf') {
          detectedFormat = 'RTF نصي';
          text = _RtfTextExtractor.extractText(text);
        } else if (ext == 'csv') {
          detectedFormat = 'CSV';
        } else if (ext == 'tsv') {
          detectedFormat = 'TSV';
        } else if (ext == 'md' || ext == 'markdown') {
          detectedFormat = 'Markdown / نص';
        } else if (ext == 'xls') {
          detectedFormat = 'نص / CSV بامتداد xls';
        } else {
          detectedFormat =
              ext.isEmpty ? 'ملف نصي' : 'ملف (.${ext.toUpperCase()})';
        }

        extractedRawText = text;
        if (text.trim().isEmpty) {
          return BoqParseResult(
            ok: false,
            fileName: fileName,
            sheets: const <BoqParsedSheet>[],
            rawSheets: const <BoqRawSheet>[],
            errorMessage:
                'تعذر قراءة محتوى الملف؛ تأكد أن الملف غير تالف أو جرّب لصق البنود مباشرة.',
            detectedFormat: detectedFormat,
          );
        }
        rawSheets = _parseAnyTextOrStructured(
          text,
          sheetName: _cleanFileName(fileName, fallback: 'ورقة 1'),
        );
      }

      return _buildResultFromRawSheets(
        rawSheets,
        fileName: fileName,
        detectedFormat: detectedFormat,
        looksLikeScannedPdf: looksScannedPdf,
        extractedRawText: extractedRawText,
      );
    } catch (e) {
      return BoqParseResult(
        ok: false,
        fileName: fileName,
        sheets: const <BoqParsedSheet>[],
        rawSheets: const <BoqRawSheet>[],
        errorMessage:
            'تعذر قراءة الملف تلقائيًا ($e). يمكنك لصق جدول البنود أو إدخال الأعمدة يدويًا.',
      );
    }
  }

  /// تحليل نص ملصوق مباشرة من إكسل أو PDF أو Word أو CSV / TSV أو نص حر.
  static BoqParseResult parseDelimitedText(
    String text, {
    String fileName = 'لصق جدول البنود',
  }) {
    if (text.trim().isEmpty) {
      return BoqParseResult(
        ok: false,
        fileName: fileName,
        sheets: const <BoqParsedSheet>[],
        rawSheets: const <BoqRawSheet>[],
        errorMessage: 'النص فارغ — الصق جدول البنود أولًا.',
      );
    }

    final String trimmed = text.trim();
    List<BoqRawSheet> rawSheets;
    String fmt = 'نص / جدول ملصوق';

    if (trimmed.contains('<table') && trimmed.contains('<tr')) {
      final List<BoqRawSheet> htmlSheets = _HtmlTableReader.readTables(trimmed);
      if (htmlSheets.isNotEmpty) {
        rawSheets = htmlSheets;
        fmt = 'HTML ملصوق';
      } else {
        rawSheets = <BoqRawSheet>[
          BoqRawSheet(name: 'بيانات ملصوقة', rows: _parseDelimitedRows(text)),
        ];
      }
    } else if ((trimmed.startsWith('[') || trimmed.startsWith('{')) &&
        (trimmed.contains('"') || trimmed.contains(':'))) {
      try {
        rawSheets = _JsonBoqReader.readJson(trimmed);
        fmt = 'JSON ملصوق';
      } catch (_) {
        rawSheets = <BoqRawSheet>[
          BoqRawSheet(name: 'بيانات ملصوقة', rows: _parseDelimitedRows(text)),
        ];
      }
    } else {
      rawSheets = <BoqRawSheet>[
        BoqRawSheet(name: 'بيانات ملصوقة', rows: _parseDelimitedRows(text)),
      ];
    }

    return _buildResultFromRawSheets(
      rawSheets,
      fileName: fileName,
      detectedFormat: fmt,
      extractedRawText: text,
    );
  }

  static BoqParseResult _buildResultFromRawSheets(
    List<BoqRawSheet> rawSheets, {
    required String fileName,
    String detectedFormat = '',
    bool looksLikeScannedPdf = false,
    String extractedRawText = '',
  }) {
    if (rawSheets.isEmpty) {
      return BoqParseResult(
        ok: false,
        fileName: fileName,
        sheets: const <BoqParsedSheet>[],
        rawSheets: const <BoqRawSheet>[],
        errorMessage: 'لم يتم العثور على أي بيانات قابلة للقراءة داخل الملف.',
        detectedFormat: detectedFormat,
        looksLikeScannedPdf: looksLikeScannedPdf,
        extractedRawText: extractedRawText,
      );
    }

    final List<BoqParsedSheet> parsedSheets = <BoqParsedSheet>[];
    int bestSheetIndex = 0;
    int bestScore = -1;

    for (int i = 0; i < rawSheets.length; i++) {
      final BoqParsedSheet parsed = parseTableRows(
        rawSheets[i].rows,
        sheetName: rawSheets[i].name,
      );
      parsedSheets.add(parsed);

      final int score = parsed.items.length * 10 +
          (parsed.columnMapping.isManual
              ? 8
              : (parsed.columnMapping.usedFallbackColumns ? 0 : 5));
      if (score > bestScore) {
        bestScore = score;
        bestSheetIndex = i;
      }
    }

    final bool anyItems =
        parsedSheets.any((BoqParsedSheet s) => s.items.isNotEmpty);
    return BoqParseResult(
      ok: anyItems,
      fileName: fileName,
      sheets: parsedSheets,
      rawSheets: rawSheets,
      selectedSheetIndex: bestSheetIndex,
      detectedFormat: detectedFormat,
      looksLikeScannedPdf: looksLikeScannedPdf,
      extractedRawText: extractedRawText,
      errorMessage: anyItems
          ? ''
          : 'تم فتح الملف، لكن لم تُكتشف أعمدة البنود تلقائيًا. '
              'يمكنك الضغط على «تخصيص الأعمدة يدويًا» لاختيار عمود اسم البند والوحدة والسعر والإجمالي مباشرة.',
    );
  }

  /// اقتراح خريطة أعمدة ابتدائية للواجهة عند فتح أداة تخصيص الأعمدة يدويًا.
  static BoqColumnMapping suggestMapping(List<List<String>> rawRows) {
    final List<List<String>> rows = rawRows
        .map((List<String> r) => r.map((String c) => c.trim()).toList())
        .toList();
    if (rows.isEmpty) return const BoqColumnMapping(headerRowIndex: -1);
    final BoqColumnMapping detected = _detectHeaderMapping(rows);
    if (detected.headerRowIndex >= 0 && detected.nameColumn != null) {
      return detected;
    }
    final BoqColumnMapping fallback = _inferFallbackMapping(rows);
    if (fallback.nameColumn != null) return fallback;

    final int colCount =
        rows.fold<int>(0, (int m, List<String> r) => math.max(m, r.length));
    int bestTextCol = 0;
    int bestTextScore = -1;
    for (int c = 0; c < colCount; c++) {
      int score = 0;
      for (int r = 0; r < math.min(rows.length, 15); r++) {
        final String v = c < rows[r].length ? rows[r][c].trim() : '';
        if (v.isEmpty) continue;
        if (parseArabicNumber(v) == null) {
          score += v.length;
        }
      }
      if (score > bestTextScore) {
        bestTextScore = score;
        bestTextCol = c;
      }
    }
    return BoqColumnMapping(
      headerRowIndex: -1,
      nameColumn: bestTextCol,
      usedFallbackColumns: true,
    );
  }

  /// تحليل شبكة خلايا (صفوف × أعمدة) إلى بنود جدول كميات.
  static BoqParsedSheet parseTableRows(
    List<List<String>> rawRows, {
    String sheetName = 'ورقة 1',
    BoqColumnMapping? customMapping,
  }) {
    final List<List<String>> rows = rawRows
        .map((List<String> r) => r.map((String c) => c.trim()).toList())
        .toList();

    final List<String> warnings = <String>[];
    final List<String> errors = <String>[];

    if (rows.isEmpty) {
      errors.add('الورقة «$sheetName» فارغة.');
      return BoqParsedSheet(
        sheetName: sheetName,
        items: const <BoqExcelItem>[],
        skippedSummaryRows: 0,
        supervisionAllowance: 0,
        grandTotal: 0,
        columnMapping: const BoqColumnMapping(headerRowIndex: -1),
        warnings: warnings,
        errors: errors,
      );
    }

    BoqColumnMapping mapping;
    if (customMapping != null) {
      mapping = customMapping;
    } else {
      mapping = _detectHeaderMapping(rows);
      if (mapping.headerRowIndex < 0) {
        mapping = _inferFallbackMapping(rows);
        if (mapping.headerRowIndex >= 0) {
          warnings.add(
            'لم يُعثر على صف عناوين صريح؛ تم التعرف على ترتيب الأعمدة تلقائيًا.',
          );
        }
      }
      if (mapping.headerRowIndex < 0 && mapping.nameColumn == null) {
        mapping = _inferPlainListMapping(rows);
        if (mapping.nameColumn != null) {
          warnings.add(
            'تمت قراءة البنود من القائمة النصية مباشرة؛ يمكنك مراجعة الوحدة والكمية والسعر في المعاينة.',
          );
        }
      }
    }

    if (mapping.nameColumn == null) {
      errors.add(
        'تعذر التعرف على عمود «اسم البند» تلقائيًا. يمكنك فتح «تخصيص الأعمدة يدويًا» واختيار عمود اسم البند من أعمدة الملف.',
      );
      return BoqParsedSheet(
        sheetName: sheetName,
        items: const <BoqExcelItem>[],
        skippedSummaryRows: 0,
        supervisionAllowance: 0,
        grandTotal: 0,
        columnMapping: mapping,
        warnings: warnings,
        errors: errors,
      );
    }

    if (mapping.quantityColumn == null &&
        (mapping.priceColumn == null || mapping.totalColumn == null)) {
      warnings.add(
        'لم يُعثر على عمود كمية أو عمودَي السعر والإجمالي معًا؛ يمكنك تعديل الوحدة والكمية والسعر لكل بند في المعاينة.',
      );
    }

    final List<BoqExcelItem> items = <BoqExcelItem>[];
    int skippedSummaryRows = 0;
    double supervisionAllowance = 0;
    double detectedGrandTotal = 0;

    final int startRow = mapping.headerRowIndex + 1;
    int effectiveStartRow = startRow;
    if (customMapping == null && startRow < rows.length) {
      // دعم العناوين المدمجة متعددة الصفوف (صف أو صفان إضافيان تحت العنوان الرئيسي).
      for (int subOffset = 0;
          subOffset < 2 && effectiveStartRow < rows.length;
          subOffset++) {
        final List<String> nextRow = rows[effectiveStartRow];
        int? extraPrice = mapping.priceColumn;
        int? extraTotal = mapping.totalColumn;
        int? extraQty = mapping.quantityColumn;
        int? extraUnit = mapping.unitColumn;
        int? extraNotes = mapping.notesColumn;
        bool matchedSubHeader = false;

        for (int c = 0; c < nextRow.length; c++) {
          final String h = normalizeArabic(nextRow[c]);
          if (h.isEmpty) continue;
          if (extraUnit == null && _isUnitHeader(h)) {
            extraUnit = c;
            matchedSubHeader = true;
          } else if (extraPrice == null && _isPriceHeader(h)) {
            extraPrice = c;
            matchedSubHeader = true;
          } else if (extraTotal == null && _isTotalHeader(h)) {
            extraTotal = c;
            matchedSubHeader = true;
          } else if (extraQty == null && _isQuantityHeader(h)) {
            extraQty = c;
            matchedSubHeader = true;
          } else if (extraNotes == null && _isNotesHeader(h)) {
            extraNotes = c;
            matchedSubHeader = true;
          }
        }

        if (matchedSubHeader) {
          mapping = BoqColumnMapping(
            headerRowIndex: mapping.headerRowIndex,
            codeColumn: mapping.codeColumn,
            nameColumn: mapping.nameColumn,
            unitColumn: extraUnit,
            quantityColumn: extraQty,
            priceColumn: extraPrice,
            totalColumn: extraTotal,
            notesColumn: extraNotes,
            usedFallbackColumns: mapping.usedFallbackColumns,
          );
          effectiveStartRow++;
        } else {
          break;
        }
      }
    }

    final bool allowNameOnlyRows = mapping.isManual ||
        mapping.usedFallbackColumns ||
        (mapping.unitColumn == null &&
            mapping.priceColumn == null &&
            mapping.totalColumn == null &&
            mapping.quantityColumn == null);

    int autoSerial = 0;

    for (int r = effectiveStartRow; r < rows.length; r++) {
      final List<String> row = rows[r];
      if (_isRowEmpty(row)) continue;
      if (_looksLikeMarkdownSeparatorRow(row)) {
        skippedSummaryRows++;
        continue;
      }

      // تخطي صف العناوين المتكرر (مثل الصفحة الثانية في جدول كميات شارع غزة).
      if (!mapping.isManual && _looksLikeHeaderRow(row)) {
        skippedSummaryRows++;
        continue;
      }

      final String rawCode = _cellAt(row, mapping.codeColumn);
      final String rawName = _cellAt(row, mapping.nameColumn);
      final String rawUnit = _cellAt(row, mapping.unitColumn);
      final String rawQty = _cellAt(row, mapping.quantityColumn);
      final String rawPrice = _cellAt(row, mapping.priceColumn);
      final String rawTotal = _cellAt(row, mapping.totalColumn);
      final String rawNotes = _cellAt(row, mapping.notesColumn);

      final String cleanName = _cleanItemDescription(rawName);
      final String normName = normalizeArabic(cleanName);
      final String combinedRowText = normalizeArabic(
        row.where((String c) => c.isNotEmpty).join(' '),
      );

      final double? parsedPrice = parseArabicNumber(rawPrice);
      final double? parsedQty = parseArabicNumber(rawQty);
      final double? parsedTotal = parseArabicNumber(rawTotal);

      // التقاط صف «بدل الإشراف 2%» كقيمة إشراف وليس كبند أعمال.
      if (!mapping.isManual &&
          _isSupervisionAllowanceRow(normName, combinedRowText, rawUnit)) {
        final double candidate = _firstNonZero(
          parsedTotal,
          parsedPrice,
          _lastNumberInRow(row),
        );
        if (candidate > 0) {
          supervisionAllowance = candidate;
        }
        skippedSummaryRows++;
        continue;
      }

      // التقاط صفوف الإجماليات («إجمالي الصفحة»، «الإجمالي الكلي للصفحتين»، «الإجمالي الكلي»).
      if (!mapping.isManual &&
          _isSummaryOrTotalRow(
            normName: normName,
            combinedRowText: combinedRowText,
            rawUnit: rawUnit,
            rawCode: rawCode,
            parsedPrice: parsedPrice,
          )) {
        final bool isPageSubtotal = normName.contains('صفحه') ||
            combinedRowText.contains('اجمالي الصفحه');
        if (!isPageSubtotal) {
          final double candidate = _firstNonZero(
            parsedTotal,
            _lastNumberInRow(row),
          );
          if (candidate > 0 && candidate >= detectedGrandTotal) {
            detectedGrandTotal = candidate;
          }
        }
        skippedSummaryRows++;
        continue;
      }

      if (cleanName.isEmpty) {
        skippedSummaryRows++;
        continue;
      }

      final bool hasAnyNumberOrUnit = rawUnit.isNotEmpty ||
          (parsedPrice != null && parsedPrice > 0) ||
          (parsedTotal != null && parsedTotal > 0) ||
          (parsedQty != null && parsedQty > 0);

      if (!hasAnyNumberOrUnit) {
        if (!mapping.isManual && _looksLikeBannerOrTitle(normName)) {
          skippedSummaryRows++;
          continue;
        }
        if (!allowNameOnlyRows && _looksLikeNonItemText(normName)) {
          skippedSummaryRows++;
          continue;
        }
      }

      autoSerial++;

      double qty = parsedQty ?? 0;
      double price = parsedPrice ?? 0;
      double total = parsedTotal ?? 0;
      bool qtyComputed = false;
      final List<String> itemWarnings = <String>[];

      // حساب الكمية تلقائيًا عند غياب عمود الكمية أو فراغها:
      // الكمية = الإجمالي ÷ السعر.
      if (qty <= 0 && price > 0 && total > 0) {
        qty = calculateQuantityFromPriceAndTotal(price, total);
        qtyComputed = true;
      }

      // حساب سعر الوحدة من الإجمالي ÷ الكمية إن غاب السعر.
      if (price <= 0 && qty > 0 && total > 0) {
        price = cleanNumber(total / qty);
      }

      // حساب الإجمالي = الكمية × السعر إن غاب الإجمالي.
      if (total <= 0 && qty > 0 && price > 0) {
        total = cleanNumber(qty * price);
      } else if (total <= 0 && price > 0 && qty <= 0) {
        qty = 1;
        total = cleanNumber(price);
      }

      // في حال وُجد الإجمالي فقط بلا سعر ولا كمية: تُعتبر الكمية 1.
      if (qty <= 0 && price <= 0 && total > 0) {
        qty = 1;
        price = cleanNumber(total);
        itemWarnings.add('السعر غير مذكور؛ تم اعتماد الكمية = 1 والسعر = الإجمالي.');
      }

      if (qty <= 0 && price <= 0 && total <= 0) {
        qty = 1;
        itemWarnings.add('بند مستورد بدون كمية أو سعر — يمكنك تعديل بياناته في المعاينة.');
      } else if (qty <= 0) {
        itemWarnings.add('الكمية غير محددة.');
      }
      if (unitEmpty(rawUnit)) {
        itemWarnings.add('الوحدة غير محددة.');
      }

      final String code = rawCode.trim().isNotEmpty
          ? _normalizeCode(rawCode, autoSerial)
          : '$autoSerial';

      items.add(
        BoqExcelItem(
          serialNumber: autoSerial,
          code: code,
          itemName: cleanName,
          unit: rawUnit.trim(),
          quantity: cleanNumber(qty),
          unitPrice: cleanNumber(price),
          totalPrice: cleanNumber(total),
          notes: rawNotes.trim(),
          quantityComputedFromTotal: qtyComputed,
          warnings: itemWarnings,
        ),
      );
    }

    if (items.isEmpty) {
      errors.add('لم يتم العثور على بنود صاللة بعد صف العناوين.');
    }

    return BoqParsedSheet(
      sheetName: sheetName,
      items: items,
      skippedSummaryRows: skippedSummaryRows,
      supervisionAllowance: cleanNumber(supervisionAllowance),
      grandTotal: cleanNumber(detectedGrandTotal),
      columnMapping: mapping,
      warnings: warnings,
      errors: errors,
    );
  }

  static bool unitEmpty(String value) => value.trim().isEmpty;

  /// حساب الكمية بدقة نظيفة من (الإجمالي ÷ السعر).
  static double calculateQuantityFromPriceAndTotal(
    double unitPrice,
    double totalPrice,
  ) {
    if (unitPrice <= 0 || totalPrice <= 0) return 0;
    return cleanNumber(totalPrice / unitPrice);
  }

  /// إزالة ضوضاء الفاصلة العائمة مثل 10.000000000000001 -> 10.0.
  static double cleanNumber(double value) {
    if (!value.isFinite) return 0;
    final double rounded = double.parse(value.toStringAsFixed(4));
    return rounded == -0.0 ? 0.0 : rounded;
  }

  /// تحويل الأرقام العربية/الفارسية والفواصل العربية والإنجليزية إلى double.
  static double? parseArabicNumber(dynamic raw) {
    if (raw == null) return null;
    if (raw is num) {
      final double d = raw.toDouble();
      return d.isFinite ? d : null;
    }

    String s = raw.toString().trim();
    if (s.isEmpty) return null;

    // تحويل الأرقام العربية-الهندية (٠-٩) والفارسية (۰-۹).
    final StringBuffer normalized = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      final int code = s.codeUnitAt(i);
      if (code >= 0x0660 && code <= 0x0669) {
        normalized.writeCharCode(0x30 + (code - 0x0660));
      } else if (code >= 0x06F0 && code <= 0x06F9) {
        normalized.writeCharCode(0x30 + (code - 0x06F0));
      } else if (code == 0x066B) {
        // الفاصلة العشرية العربية ٫
        normalized.write('.');
      } else if (code == 0x066C || code == 0x002C) {
        // فاصل الآلاف العربي ٬ أو الإنجليزية ,
        continue;
      } else if (code == 0x00A0 || code == 0x200E || code == 0x200F) {
        // مسافة غير منقسمة أو علامات اتجاه
        continue;
      } else {
        normalized.writeCharCode(code);
      }
    }

    s = normalized.toString().trim();
    if (s.isEmpty) return null;

    // إزالة العملة أو الوحدة الملتصبة في نهاية الرقم مثل "2,340.0 ريال" أو "436 م3".
    final RegExp numPattern = RegExp(r'[-+]?\d+(?:\.\d+)?');
    final Match? match = numPattern.firstMatch(s);
    if (match == null) return null;
    return double.tryParse(match.group(0)!);
  }

  /// تطبيع النص العربي لتوحيد البحث في العناوين والتذييلات.
  static String normalizeArabic(String input) {
    final StringBuffer out = StringBuffer();
    for (int i = 0; i < input.length; i++) {
      final int code = input.codeUnitAt(i);
      // إزالة التطويل (ـ) والتشكيل والحركات
      if (code == 0x0640 ||
          (code >= 0x064B && code <= 0x065F) ||
          code == 0x0670) {
        continue;
      }
      if (code == 0x0623 || code == 0x0625 || code == 0x0622 || code == 0x0671) {
        out.write('ا');
      } else if (code == 0x0629) {
        out.write('ه');
      } else if (code == 0x0649) {
        out.write('ي');
      } else if (code == 0x0624) {
        out.write('و');
      } else if (code == 0x0626) {
        out.write('ي');
      } else if (code == 0x00A0 || code == 0x200E || code == 0x200F) {
        out.write(' ');
      } else {
        out.writeCharCode(code);
      }
    }
    return out
        .toString()
        .toLowerCase()
        .replaceAll('اا', 'ا')
        .replaceAll('الجمالي', 'الاجمالي')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  // ============================================================
  // اكتشاف صف العناوين والأعمدة والتذييلات
  // ============================================================

  static BoqColumnMapping _detectHeaderMapping(List<List<String>> rows) {
    final int limit = math.min(rows.length, 50);
    BoqColumnMapping best = const BoqColumnMapping(headerRowIndex: -1);
    int bestScore = 0;

    for (int r = 0; r < limit; r++) {
      final List<String> row = rows[r];
      if (_isRowEmpty(row)) continue;

      int? codeCol;
      int? nameCol;
      int? unitCol;
      int? qtyCol;
      int? priceCol;
      int? totalCol;
      int? notesCol;

      for (int c = 0; c < row.length; c++) {
        final String h = normalizeArabic(row[c]);
        if (h.isEmpty) continue;

        if (_isCodeHeader(h) && codeCol == null) {
          codeCol = c;
        } else if (_isUnitHeader(h) && unitCol == null) {
          unitCol = c;
        } else if (_isNotesHeader(h) && notesCol == null) {
          notesCol = c;
        } else if (_isNameHeader(h) && nameCol == null) {
          nameCol = c;
        } else if (_isTotalHeader(h) && totalCol == null) {
          totalCol = c;
        } else if (_isPriceHeader(h) && priceCol == null) {
          priceCol = c;
        } else if (_isQuantityHeader(h) && qtyCol == null) {
          qtyCol = c;
        }
      }

      int score = 0;
      if (nameCol != null) score += 4;
      if (unitCol != null) score += 2;
      if (priceCol != null) score += 2;
      if (totalCol != null) score += 2;
      if (qtyCol != null) score += 2;
      if (codeCol != null) score += 1;
      if (notesCol != null) score += 1;

      // يقبل صف عناوين يحتوي على اسم البند + عمود آخر، أو اسم البند وحده إن كانت هناك بنود فعلية بعده.
      bool valid = nameCol != null &&
          (unitCol != null ||
              priceCol != null ||
              totalCol != null ||
              qtyCol != null);

      if (!valid && nameCol != null && nameCol >= 0) {
        int nonEmptyCols = row.where((String c) => c.trim().isNotEmpty).length;
        if (nonEmptyCols == 1 && _hasLikelyItemRowsAfter(rows, r + 1, nameCol)) {
          valid = true;
        }
      }

      if (valid && score > bestScore) {
        bestScore = score;
        best = BoqColumnMapping(
          headerRowIndex: r,
          codeColumn: codeCol,
          nameColumn: nameCol,
          unitColumn: unitCol,
          quantityColumn: qtyCol,
          priceColumn: priceCol,
          totalColumn: totalCol,
          notesColumn: notesCol,
          usedFallbackColumns: false,
        );
      }
    }

    return best;
  }

  static bool _hasLikelyItemRowsAfter(
    List<List<String>> rows,
    int startRow,
    int nameCol,
  ) {
    int found = 0;
    for (int r = startRow; r < rows.length; r++) {
      if (nameCol >= rows[r].length) continue;
      final String v = rows[r][nameCol].trim();
      if (v.isEmpty) continue;
      if (!_looksLikeBannerOrTitle(normalizeArabic(v))) {
        found++;
        if (found >= 1) return true;
      }
    }
    return false;
  }

  static BoqColumnMapping _inferFallbackMapping(List<List<String>> rows) {
    for (int r = 0; r < rows.length; r++) {
      final List<String> row = rows[r];
      if (_isRowEmpty(row)) continue;

      // تخطي صفوف العنوان الطويلة ذات الخلية الواحدة.
      final List<int> nonEmptyCols = <int>[];
      for (int c = 0; c < row.length; c++) {
        if (row[c].trim().isNotEmpty) nonEmptyCols.add(c);
      }
      if (nonEmptyCols.length < 3) continue;

      final int colCount = nonEmptyCols.last + 1;
      if (colCount == 4) {
        // اسم البند | الوحدة | السعر | الإجمالي
        return BoqColumnMapping(
          headerRowIndex: r - 1,
          nameColumn: 0,
          unitColumn: 1,
          priceColumn: 2,
          totalColumn: 3,
          usedFallbackColumns: true,
        );
      } else if (colCount == 5) {
        final bool firstIsSerial =
            int.tryParse(row[0].trim()) != null && row[0].trim().length <= 4;
        if (firstIsSerial) {
          // م | اسم البند | الوحدة | السعر | الإجمالي
          return BoqColumnMapping(
            headerRowIndex: r - 1,
            codeColumn: 0,
            nameColumn: 1,
            unitColumn: 2,
            priceColumn: 3,
            totalColumn: 4,
            usedFallbackColumns: true,
          );
        }
        // اسم البند | الوحدة | الكمية | السعر | الإجمالي
        return BoqColumnMapping(
          headerRowIndex: r - 1,
          nameColumn: 0,
          unitColumn: 1,
          quantityColumn: 2,
          priceColumn: 3,
          totalColumn: 4,
          usedFallbackColumns: true,
        );
      } else if (colCount >= 6) {
        final bool firstIsSerial =
            int.tryParse(row[0].trim()) != null && row[0].trim().length <= 4;
        if (firstIsSerial) {
          // م | اسم البند | الوحدة | الكمية | السعر | الإجمالي | ملاحظات
          return BoqColumnMapping(
            headerRowIndex: r - 1,
            codeColumn: 0,
            nameColumn: 1,
            unitColumn: 2,
            quantityColumn: 3,
            priceColumn: 4,
            totalColumn: 5,
            notesColumn: colCount > 6 ? 6 : null,
            usedFallbackColumns: true,
          );
        }
        // اسم البند | الوحدة | الكمية | السعر | الإجمالي | ملاحظات
        return BoqColumnMapping(
          headerRowIndex: r - 1,
          nameColumn: 0,
          unitColumn: 1,
          quantityColumn: 2,
          priceColumn: 3,
          totalColumn: 4,
          notesColumn: 5,
          usedFallbackColumns: true,
        );
      }
    }

    return const BoqColumnMapping(headerRowIndex: -1);
  }

  /// التعرف على قوائم البنود النصية البسيطة بدون صف عناوين ولا أرقام.
  static BoqColumnMapping _inferPlainListMapping(List<List<String>> rows) {
    final int colCount =
        rows.fold<int>(0, (int m, List<String> r) => math.max(m, r.length));
    if (colCount == 0) return const BoqColumnMapping(headerRowIndex: -1);

    int bestCol = -1;
    int bestCount = 0;
    for (int c = 0; c < colCount; c++) {
      int textCount = 0;
      for (int r = 0; r < math.min(rows.length, 25); r++) {
        final String v = _cellAt(rows[r], c);
        if (v.length >= 2 &&
            parseArabicNumber(v) == null &&
            !_looksLikeBannerOrTitle(normalizeArabic(v))) {
          textCount++;
        }
      }
      if (textCount > bestCount) {
        bestCount = textCount;
        bestCol = c;
      }
    }

    if (bestCol >= 0 && bestCount >= 1) {
      return BoqColumnMapping(
        headerRowIndex: -1,
        nameColumn: bestCol,
        usedFallbackColumns: true,
      );
    }
    return const BoqColumnMapping(headerRowIndex: -1);
  }

  static bool _looksLikeMarkdownSeparatorRow(List<String> row) {
    int sepCells = 0;
    int nonEmpty = 0;
    for (final String c in row) {
      final String t = c.trim();
      if (t.isEmpty) continue;
      nonEmpty++;
      if (RegExp(r'^[:\-\s]+$').hasMatch(t) && t.contains('-')) {
        sepCells++;
      }
    }
    return nonEmpty > 0 && sepCells == nonEmpty;
  }

  static bool _looksLikeBannerOrTitle(String norm) {
    if (norm.isEmpty) return true;
    return norm.contains('جدول كميات') ||
        norm.contains('الجمهورية اليمنية') ||
        norm.contains('وزارة الاشغال') ||
        norm.contains('مكتب الاشغال') ||
        norm.contains('الاداره العامه') ||
        norm.startsWith('محافظه ') ||
        norm.startsWith('مديريه ') ||
        norm.startsWith('مشروع ') ||
        norm.startsWith('المشروع ') ||
        norm.startsWith('اسم المشروع') ||
        norm.startsWith('تاريخ ') ||
        norm.startsWith('التاريخ:') ||
        norm.startsWith('صفحه ') ||
        norm.startsWith('page ') ||
        norm == 'بنود المشروع' ||
        norm == 'قائمه البنود' ||
        norm == 'البيان' ||
        norm == 'ملاحظات';
  }

  static bool _looksLikeNonItemText(String norm) {
    if (norm.isEmpty) return true;
    if (_looksLikeBannerOrTitle(norm)) return true;
    return norm.startsWith('توقيع') ||
        norm.startsWith('اعتماد') ||
        norm.startsWith('الاسم:') ||
        norm.startsWith('التوقيع:') ||
        norm.startsWith('ملاحظه:') ||
        norm.startsWith('ملاحظات:');
  }

  static bool _looksLikeHeaderRow(List<String> row) {
    int matches = 0;
    bool hasName = false;
    for (final String cell in row) {
      final String h = normalizeArabic(cell);
      if (h.isEmpty) continue;
      if (_isNameHeader(h)) {
        hasName = true;
        matches++;
      } else if (_isUnitHeader(h) ||
          _isPriceHeader(h) ||
          _isTotalHeader(h) ||
          _isQuantityHeader(h) ||
          _isCodeHeader(h) ||
          _isNotesHeader(h)) {
        matches++;
      }
    }
    return hasName && matches >= 2;
  }

  static bool _isCodeHeader(String h) {
    return h == 'م' ||
        h == 'م.' ||
        h == 'ت' ||
        h == 'ت.' ||
        h == 'الرقم' ||
        h == 'رقم' ||
        h == 'مسلسل' ||
        h == 'تسلسل' ||
        h == 'كود' ||
        h == 'الكود' ||
        h == 'رمز' ||
        h == 'الرمز' ||
        h.contains('رقم البند') ||
        h.contains('رقم م') ||
        h.contains('كود البند') ||
        h.contains('كود الصنف') ||
        h == 'no' ||
        h == 'no.' ||
        h == '#' ||
        h == 'sn' ||
        h == 'sr' ||
        h == 'sr.' ||
        h == 'sr no' ||
        h == 'sr.' ||
        h == 's/n' ||
        h == 'serial' ||
        h == 'serial no' ||
        h == 'code' ||
        h == 'id';
  }

  static bool _isNameHeader(String h) {
    if (h.contains('مالحظ') || h.contains('ملاحظ')) return false;
    if (h.contains('كود') || h.contains('رقم')) return false;
    return h == 'اسم البند' ||
        h == 'البند' ||
        h == 'البنود' ||
        h == 'اسم الصنف' ||
        h == 'الصنف' ||
        h == 'الاصناف' ||
        h == 'الماده' ||
        h == 'الخدمه' ||
        h == 'الخدمات' ||
        h == 'العمل' ||
        h == 'الاعمال' ||
        h == 'البيان' ||
        h == 'بيان' ||
        h == 'الوصف' ||
        h == 'وصف' ||
        h.contains('بيان') ||
        h.contains('وصف') ||
        h.contains('الاعمال') ||
        h.contains('اسم البند') ||
        h.contains('اسم الصنف') ||
        h.contains('توصيف') ||
        h.contains('description') ||
        h.contains('item name') ||
        h.contains('item description') ||
        h.contains('particulars') ||
        h.contains('scope') ||
        h == 'item' ||
        h == 'items' ||
        h == 'name' ||
        h == 'work item' ||
        h == 'work description';
  }

  static bool _isUnitHeader(String h) {
    return h == 'الوحده' ||
        h == 'وحده' ||
        h == 'وحدة القياس' ||
        h == 'الوحده القياسيه' ||
        h.contains('الوحده') ||
        h.contains('وحده القياس') ||
        h.contains('الوحدات') ||
        h == 'unit' ||
        h == 'uom' ||
        h == 'u.o.m' ||
        h == 'measure';
  }

  static bool _isQuantityHeader(String h) {
    if (h.contains('سعر') || h.contains('اجمالي') || h.contains('مبلغ') || h.contains('قيمه')) {
      return false;
    }
    return h == 'الكميه' ||
        h == 'كميه' ||
        h.contains('الكميه') ||
        h.contains('كميه') ||
        h.contains('العدد') ||
        h == 'qty' ||
        h == 'qty.' ||
        h == 'quantity' ||
        h == 'quantities';
  }

  static bool _isPriceHeader(String h) {
    if (h.contains('اجمالي') || h.contains('المبلغ') || h.contains('المجموع')) {
      return false;
    }
    return h == 'سعر الوحده' ||
        h == 'السعر' ||
        h == 'سعر' ||
        h.contains('سعر') ||
        h == 'الفئه' ||
        h == 'فئه' ||
        h.contains('فئه') ||
        h.contains('unit price') ||
        h.contains('unit cost') ||
        h == 'price' ||
        h == 'rate' ||
        h == 'unit rate' ||
        h == 'unit price';
  }

  static bool _isTotalHeader(String h) {
    return h == 'الاجمالي' ||
        h == 'اجمالي' ||
        h.contains('الاجمالي') ||
        h.contains('اجمالي') ||
        h == 'المبلغ' ||
        h.contains('المبلغ') ||
        h.contains('القيمه') ||
        h == 'المجموع' ||
        h.contains('التكلفه') ||
        h == 'total' ||
        h == 'amount' ||
        h == 'total price' ||
        h == 'total cost' ||
        h == 'line total' ||
        h == 'subtotal';
  }

  static bool _isNotesHeader(String h) {
    return h.contains('ملاحظ') ||
        h.contains('مالحظ') ||
        h.contains('ملحوظ') ||
        h.contains('مالحوظ') ||
        h == 'notes' ||
        h == 'remarks' ||
        h == 'note' ||
        h == 'comment' ||
        h == 'comments';
  }

  static bool _isSupervisionAllowanceRow(
    String normName,
    String combinedRowText,
    String rawUnit,
  ) {
    if (rawUnit.trim().isNotEmpty) return false;
    final String target = normName.isNotEmpty ? normName : combinedRowText;
    return target.contains('بدل الاشراف') ||
        target.contains('بدل اشراف') ||
        target.contains('نسبة الاشراف') ||
        target.contains('مصاريف الاشراف');
  }

  static bool _isSummaryOrTotalRow({
    required String normName,
    required String combinedRowText,
    required String rawUnit,
    required String rawCode,
    required double? parsedPrice,
  }) {
    if (rawUnit.trim().isNotEmpty && rawCode.trim().isNotEmpty) {
      return false;
    }
    final String target = normName.isNotEmpty ? normName : combinedRowText;
    if (target.isEmpty) return false;

    if (target.contains('اجمالي الصفحه') ||
        target.contains('الاجمالي الكلي') ||
        target.contains('اجمالي الكلي') ||
        target.contains('المجموع الكلي') ||
        target.contains('الاجمالي العام') ||
        target.contains('الاجمالي للصفحتين') ||
        target.contains('الاجمالي الكلي للصفحتين') ||
        target.startsWith('فقط ') ||
        target.contains('لا غير')) {
      return true;
    }

    if ((target == 'الاجمالي' ||
            target == 'اجمالي' ||
            target == 'المجموع' ||
            target == 'المجموع العام' ||
            target == 'total' ||
            target == 'subtotal' ||
            target == 'grand total' ||
            target.startsWith('الضريبه') ||
            target.startsWith('ضريبه')) &&
        rawUnit.trim().isEmpty &&
        (parsedPrice == null || parsedPrice <= 0)) {
      return true;
    }

    return false;
  }

  static String _cleanItemDescription(String raw) {
    return raw
        .replaceAll(RegExp(r'[\r\n]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String _normalizeCode(String rawCode, int fallbackSerial) {
    final String trimmed = rawCode.trim();
    if (trimmed.isEmpty) return '$fallbackSerial';
    final double? numVal = parseArabicNumber(trimmed);
    if (numVal != null &&
        numVal > 0 &&
        numVal == numVal.roundToDouble() &&
        trimmed.length <= 6) {
      return numVal.toInt().toString();
    }
    return trimmed;
  }

  static String _cellAt(List<String> row, int? col) {
    if (col == null || col < 0 || col >= row.length) return '';
    return row[col].trim();
  }

  static bool _isRowEmpty(List<String> row) {
    for (final String c in row) {
      if (c.trim().isNotEmpty) return false;
    }
    return true;
  }

  static double _firstNonZero(double? a, double? b, [double c = 0]) {
    if (a != null && a > 0) return a;
    if (b != null && b > 0) return b;
    return c > 0 ? c : 0;
  }

  static double _lastNumberInRow(List<String> row) {
    for (int i = row.length - 1; i >= 0; i--) {
      final double? val = parseArabicNumber(row[i]);
      if (val != null && val > 0) return val;
    }
    return 0;
  }

  // ============================================================
  // قراءة النصوص المحددة (.csv / .tsv / TXT / MD / Windows-1256 / UTF-16 / UTF-8)
  // ============================================================

  static String _decodeText(Uint8List bytes) {
    // UTF-16LE BOM (شائع جدًا في Excel العربي عند حفظ CSV / Unicode Text)
    if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
      return _decodeUtf16(bytes, littleEndian: true, startOffset: 2);
    }
    // UTF-16BE BOM
    if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
      return _decodeUtf16(bytes, littleEndian: false, startOffset: 2);
    }
    // UTF-16LE بدون BOM (شائع في ملفات النص المصدرة من Windows)
    if (bytes.length >= 6 &&
        bytes[1] == 0x00 &&
        bytes[3] == 0x00 &&
        bytes[0] != 0x00 &&
        bytes[2] != 0x00) {
      return _decodeUtf16(bytes, littleEndian: true, startOffset: 0);
    }
    // UTF-8 BOM
    int start = 0;
    if (bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF) {
      start = 3;
    }
    final Uint8List slice =
        start > 0 ? bytes.sublist(start) : bytes;
    try {
      final String decoded = utf8.decode(slice, allowMalformed: false);
      return decoded;
    } catch (_) {
      // محاولة فك الترميز كـ UTF-8 متساهل أولًا، فإذا كثرت المحارف التالفة نجرّب Windows-1256 العربي!
      final String utf8Loose = utf8.decode(slice, allowMalformed: true);
      int replacementCount = 0;
      for (int i = 0; i < utf8Loose.length; i++) {
        if (utf8Loose.codeUnitAt(i) == 0xFFFD) replacementCount++;
      }
      if (replacementCount > 0) {
        return decodeWindows1256(slice);
      }
      return utf8Loose;
    }
  }

  /// فك ترميز Windows-1256 / CP1256 العربي (الشائع في ملفات CSV/TXT القديمة على ويندوز).
  static String decodeWindows1256(Uint8List bytes) {
    final StringBuffer out = StringBuffer();
    for (int i = 0; i < bytes.length; i++) {
      final int b = bytes[i];
      if (b < 0x80) {
        out.writeCharCode(b);
      } else {
        out.write(_cp1256Map[b - 0x80]);
      }
    }
    return out.toString();
  }

  static const List<String> _cp1256Map = <String>[
    '\u20AC', '\u067E', '\u201A', '\u0192', '\u201E', '\u2026', '\u2020', '\u2021',
    '\u02C6', '\u2030', '\u0679', '\u2039', '\u0152', '\u0686', '\u0698', '\u0688',
    '\u06AF', '\u2018', '\u2019', '\u201C', '\u201D', '\u2022', '\u2013', '\u2014',
    '\u06A9', '\u2122', '\u0691', '\u203A', '\u0153', '\u200C', '\u200D', '\u06BA',
    '\u00A0', '\u060C', '\u00A2', '\u00A3', '\u00A4', '\u00A5', '\u00A6', '\u00A7',
    '\u00A8', '\u00A9', '\u06BE', '\u00AB', '\u00AC', '\u00AD', '\u00AE', '\u00AF',
    '\u00B0', '\u00B1', '\u00B2', '\u00B3', '\u00B4', '\u00B5', '\u00B6', '\u00B7',
    '\u00B8', '\u00B9', '\u061B', '\u00BB', '\u00BC', '\u00BD', '\u00BE', '\u061F',
    '\u06C1', '\u0621', '\u0622', '\u0623', '\u0624', '\u0625', '\u0626', '\u00D7',
    '\u0627', '\u00E0', '\u0628', '\u0629', '\u062A', '\u00FA', '\u062B', '\u062C',
    '\u062D', '\u062E', '\u062F', '\u0630', '\u0631', '\u0632', '\u00D8', '\u00D9',
    '\u00DA', '\u00DB', '\u00DC', '\u0633', '\u0634', '\u00E8', '\u00E9', '\u00EA',
    '\u00EB', '\u0645', '\u0646', '\u0647', '\u0648', '\u00EC', '\u0649', '\u064A',
    '\u00F0', '\u064B', '\u064C', '\u064D', '\u064E', '\u00F4', '\u064F', '\u0650',
    '\u00F7', '\u0651', '\u00F9', '\u0652', '\u00FB', '\u00FC', '\u200E', '\u200F',
    '\u06D2',
  ];

  static String _decodeUtf16(
    Uint8List bytes, {
    required bool littleEndian,
    int startOffset = 0,
  }) {
    final List<int> codeUnits = <int>[];
    for (int i = startOffset; i + 1 < bytes.length; i += 2) {
      final int unit = littleEndian
          ? (bytes[i] | (bytes[i + 1] << 8))
          : ((bytes[i] << 8) | bytes[i + 1]);
      codeUnits.add(unit);
    }
    return String.fromCharCodes(codeUnits);
  }

  /// تحليل أي نص (CSV / TSV / Markdown جدولي / قائمة بنود مرقمة أو مفصولة بشرطات أو فواصل).
  static List<List<String>> _parseAnyTextOrStructured(
    String text, {
    String sheetName = 'ورقة 1',
  }) {
    final String trimmed = text.trim();
    if (trimmed.isEmpty) return const <BoqRawSheet>[];

    if (trimmed.contains('<table') && trimmed.contains('<tr')) {
      final List<BoqRawSheet> htmlSheets = _HtmlTableReader.readTables(trimmed);
      if (htmlSheets.isNotEmpty) return htmlSheets;
    }
    if ((trimmed.startsWith('[') || trimmed.startsWith('{')) &&
        (trimmed.contains('"') || trimmed.contains(':'))) {
      try {
        return _JsonBoqReader.readJson(trimmed);
      } catch (_) {}
    }
    if (trimmed.startsWith('<?xml') || trimmed.startsWith('<items') || trimmed.startsWith('<boq')) {
      try {
        return _GenericXmlReader.readWorkbook(trimmed);
      } catch (_) {}
    }

    return <BoqRawSheet>[
      BoqRawSheet(name: sheetName, rows: _parseDelimitedRows(text)),
    ];
  }

  static List<List<String>> _parseDelimitedRows(String text) {
    final String normalized = text
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll('\u00A0', ' ')
        .trim();
    if (normalized.isEmpty) return const <List<String>>[];

    // اكتشاف الفاصل: Tab (إكسل) أو ; (إكسل العربي) أو | (Markdown / نص) أو ,
    String delimiter = ',';
    int tabs = 0;
    int semicolons = 0;
    int pipes = 0;
    int commas = 0;
    bool inQuotes = false;
    for (int i = 0; i < normalized.length; i++) {
      final String ch = normalized[i];
      if (ch == '"') {
        inQuotes = !inQuotes;
      } else if (!inQuotes) {
        if (ch == '\n') {
          if (tabs > 0 || semicolons > 0 || pipes > 0 || commas > 0) break;
        } else if (ch == '\t') {
          tabs++;
        } else if (ch == ';') {
          semicolons++;
        } else if (ch == '|') {
          pipes++;
        } else if (ch == ',') {
          commas++;
        }
      }
    }

    if (tabs >= semicolons && tabs >= commas && tabs >= pipes && tabs > 0) {
      delimiter = '\t';
    } else if (semicolons >= commas && semicolons >= pipes && semicolons > 0) {
      delimiter = ';';
    } else if (pipes >= commas && pipes >= 2) {
      delimiter = '|';
    } else {
      delimiter = ',';
    }

    final List<List<String>> rows = <List<String>>[];
    List<String> currentRow = <String>[];
    final StringBuffer cell = StringBuffer();

    for (int i = 0; i < normalized.length; i++) {
      final String ch = normalized[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < normalized.length && normalized[i + 1] == '"') {
            cell.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          cell.write(ch);
        }
      } else {
        if (ch == '"') {
          inQuotes = true;
        } else if (ch == delimiter) {
          currentRow.add(cell.toString().trim());
          cell.clear();
        } else if (ch == '\n') {
          currentRow.add(cell.toString().trim());
          cell.clear();
          rows.add(_cleanDelimitedRow(currentRow, delimiter));
          currentRow = <String>[];
        } else {
          cell.write(ch);
        }
      }
    }

    if (cell.isNotEmpty || currentRow.isNotEmpty) {
      currentRow.add(cell.toString().trim());
      rows.add(_cleanDelimitedRow(currentRow, delimiter));
    }

    // إذا لم يحتوِ النص على أي فواصل جدولية (مثل قائمة بنود نصية أو أسطر بشرطات)
    // نقسم كل سطر بذكاء إلى (م / اسم البند / وحدة / كمية / سعر / إجمالي)!
    final bool hasMultiCol = rows.any((List<String> r) => r.length >= 2);
    if (!hasMultiCol) {
      return _parseFlexiblePlainLines(normalized);
    }

    return rows;
  }

  static List<String> _cleanDelimitedRow(List<String> row, String delimiter) {
    if (delimiter == '|' && row.length >= 2) {
      final List<String> copy = List<String>.from(row);
      if (copy.first.isEmpty) copy.removeAt(0);
      if (copy.isNotEmpty && copy.last.isEmpty) copy.removeLast();
      return copy;
    }
    return row;
  }

  /// تحويل النصوص الحرة والقوائم غير المجدولة إلى أعمدة جدول بنود بشكل ذكي.
  /// أمثلة مدعومة:
  /// - "1- حفر تربة م3 100 250 25000"
  /// - "حفر تربة - م3 - 100 - 25000"
  /// - "• صب خرسانة مسلحة"
  static List<List<String>> _parseFlexiblePlainLines(String text) {
    final List<String> lines = text
        .split('\n')
        .map((String l) => l.trim())
        .where((String l) => l.isNotEmpty)
        .toList();
    final List<List<String>> rows = <List<String>>[];

    for (String line in lines) {
      // إزالة علامات التعداد في بداية السطر مثل "1-" أو "1." أو "•" أو "*"
      String cleaned = line
          .replaceFirst(RegExp(r'^(?:[\-\*\u2022\u25CF\u25E6]+\s+|\d+\s*[\-\.\)\/]\s+)'), '')
          .trim();
      if (cleaned.isEmpty) continue;

      // محاولة التقسيم بشرطات " - " أو " – " أو " : "
      if (RegExp(r'\s+[\-\u2013\u2014]\s+').hasMatch(cleaned)) {
        final List<String> parts = cleaned
            .split(RegExp(r'\s+[\-\u2013\u2014]\s+'))
            .map((String p) => p.trim())
            .where((String p) => p.isNotEmpty)
            .toList();
        if (parts.length >= 2) {
          rows.add(parts);
          continue;
        }
      }

      // محاولة التقاط: [اسم البند] [وحدة اختيارية] [كمية] [سعر] [إجمالي]
      final RegExpMatch? m = RegExp(
        r'^(.+?)\s+([\d,\.]+)\s+([\d,\.]+)(?:\s+([\d,\.]+))?$',
      ).firstMatch(cleaned);
      if (m != null) {
        String head = m.group(1)!.trim();
        final String n1 = m.group(2)!.trim();
        final String n2 = m.group(3)!.trim();
        final String? n3 = m.group(4)?.trim();

        String unit = '';
        final RegExpMatch? unitMatch = RegExp(
          r'\s+(م3|م²|م2|م\.3|م\.2|م\.ط|م ط|مقطوعيه|مقطعية|عدد|عددي|كجم|كغم|طن|لتر|متر|مليون|بند|نقطه|نقطة|يوم|شهر|حبه|حبة)$',
        ).firstMatch(head);
        if (unitMatch != null) {
          unit = unitMatch.group(1)!;
          head = head.substring(0, unitMatch.start).trim();
        }

        if (n3 != null) {
          rows.add(<String>[head, unit, n1, n2, n3]);
        } else {
          rows.add(<String>[head, unit, n1, n2]);
        }
        continue;
      }

      // وإلا: سطر اسم بند واحد
      rows.add(<String>[cleaned]);
    }

    return rows;
  }

  static bool _isZip(Uint8List bytes) {
    return bytes.length >= 4 &&
        bytes[0] == 0x50 &&
        bytes[1] == 0x4B &&
        bytes[2] == 0x03 &&
        bytes[3] == 0x04;
  }

  static bool _isOle2(Uint8List bytes) {
    return bytes.length >= 8 &&
        bytes[0] == 0xD0 &&
        bytes[1] == 0xCF &&
        bytes[2] == 0x11 &&
        bytes[3] == 0xE0 &&
        bytes[4] == 0xA1 &&
        bytes[5] == 0xB1 &&
        bytes[6] == 0x1A &&
        bytes[7] == 0xE1;
  }

  static bool _isPdf(Uint8List bytes) {
    if (bytes.length < 5) return false;
    return bytes[0] == 0x25 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x44 &&
        bytes[3] == 0x46;
  }

  static bool _looksLikeHtml(Uint8List bytes) {
    final int sampleLen = math.min(bytes.length, 1024);
    final String head = _decodeText(bytes.sublist(0, sampleLen))
        .replaceAll('\uFEFF', '')
        .trimLeft()
        .toLowerCase();
    return head.startsWith('<!doctype html') ||
        head.startsWith('<html') ||
        head.contains('<html') ||
        head.contains('<table') ||
        head.contains('<tr') ||
        head.contains('<td');
  }

  static bool _looksLikeJson(Uint8List bytes) {
    final int sampleLen = math.min(bytes.length, 512);
    final String head = _decodeText(bytes.sublist(0, sampleLen))
        .replaceAll('\uFEFF', '')
        .trimLeft();
    return head.startsWith('[') || head.startsWith('{');
  }

  static bool _looksLikeRtf(String text) {
    return text.trimLeft().startsWith(r'{\rtf');
  }

  static bool _hasZipEntry(Map<String, Uint8List> files, String target) {
    final String t = target.toLowerCase();
    for (final String k in files.keys) {
      if (k.toLowerCase() == t) return true;
    }
    return false;
  }

  static Uint8List? _findZipEntry(Map<String, Uint8List> files, String target) {
    final String t = target.toLowerCase();
    for (final MapEntry<String, Uint8List> e in files.entries) {
      if (e.key.toLowerCase() == t) return e.value;
    }
    return null;
  }

  static MapEntry<String, Uint8List>? _firstReadableZipEntry(
    Map<String, Uint8List> files,
  ) {
    for (final MapEntry<String, Uint8List> e in files.entries) {
      final String low = e.key.toLowerCase();
      if (low.endsWith('.csv') ||
          low.endsWith('.tsv') ||
          low.endsWith('.txt') ||
          low.endsWith('.html') ||
          low.endsWith('.htm') ||
          low.endsWith('.xml') ||
          low.endsWith('.json')) {
        return e;
      }
    }
    return null;
  }

  static String _decodeXmlBytes(Uint8List bytes) {
    try {
      return utf8.decode(bytes, allowMalformed: true);
    } catch (_) {
      return _decodeText(bytes);
    }
  }

  static String _stripHtmlToText(String html) {
    return html
        .replaceAll(RegExp(r'<script[\s\S]*?</script>', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'<style[\s\S]*?</style>', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'</(p|div|li|tr|h[1-6])>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .replaceAll(RegExp(r'\n\s*\n+'), '\n')
        .trim();
  }

  static String _extractPrintableTextFromBinary(Uint8List bytes) {
    final List<String> lines = <String>[];
    // 1) استخراج مقاطع UTF-16LE قابلة للقراءة (شائع جدًا في ملفات Word .doc القديمة)
    final StringBuffer cur = StringBuffer();
    for (int i = 0; i + 1 < bytes.length; i += 2) {
      final int u = bytes[i] | (bytes[i + 1] << 8);
      final bool printable = (u >= 0x0020 && u <= 0x007E) ||
          (u >= 0x0600 && u <= 0x06FF) ||
          u == 0x0009;
      if (printable) {
        cur.writeCharCode(u);
      } else {
        if (cur.length >= 4) lines.add(cur.toString().trim());
        cur.clear();
      }
    }
    if (cur.length >= 4) lines.add(cur.toString().trim());

    // 2) إن لم نجد نصًا عربيًا كافيًا بـ UTF-16LE نجرّب ASCII/Windows-1256
    if (lines.join(' ').length < 20) {
      lines.clear();
      final StringBuffer asc = StringBuffer();
      for (int i = 0; i < bytes.length; i++) {
        final int b = bytes[i];
        if ((b >= 0x20 && b <= 0x7E) || b == 0x09) {
          asc.writeCharCode(b);
        } else {
          if (asc.length >= 5) lines.add(asc.toString().trim());
          asc.clear();
        }
      }
      if (asc.length >= 5) lines.add(asc.toString().trim());
    }
    return lines.join('\n');
  }

  static bool _looksLikeXmlSpreadsheet(Uint8List bytes) {
    final int sampleLen = math.min(bytes.length, 512);
    final String head = _decodeText(bytes.sublist(0, sampleLen))
        .replaceAll('\uFEFF', '')
        .trimLeft()
        .toLowerCase();
    return head.startsWith('<?xml') || head.contains('<workbook');
  }

  static String _extensionOf(String fileName) {
    final int dot = fileName.lastIndexOf('.');
    if (dot < 0 || dot == fileName.length - 1) return '';
    return fileName.substring(dot + 1).trim().toLowerCase();
  }

  static String _cleanFileName(String fileName, {required String fallback}) {
    final String trimmed = fileName.trim();
    if (trimmed.isEmpty) return fallback;
    return trimmed;
  }
}

// ============================================================
// قارئ ملفات .xlsx (ZIP + DEFLATE + OOXML)
// ============================================================

class _XlsxReader {
  static List<BoqRawSheet> readWorkbook(Uint8List bytes) {
    final Map<String, Uint8List> files = _ZipReader.extractAll(bytes);

    Uint8List? workbookBytes = _findZipEntry(files, 'xl/workbook.xml');
    if (workbookBytes == null) {
      throw const FormatException('الملف ليس مصنف إكسل صالحًا (xl/workbook.xml غير موجود).');
    }

    // 1) قراءة جدول النصوص المشتركة sharedStrings.xml (اختياري).
    List<String> sharedStrings = const <String>[];
    final Uint8List? sharedStringsBytes =
        _findZipEntry(files, 'xl/sharedstrings.xml');
    if (sharedStringsBytes != null) {
      sharedStrings = _readSharedStrings(_decodeXmlBytes(sharedStringsBytes));
    }

    // 2) قراءة العلاقات xl/_rels/workbook.xml.rels (اختياري لكنه شائع).
    final Map<String, String> relTargets = <String, String>{};
    final Uint8List? relsBytes =
        _findZipEntry(files, 'xl/_rels/workbook.xml.rels');
    if (relsBytes != null) {
      final _XmlNode relsRoot = _XmlParser.parse(_decodeXmlBytes(relsBytes));
      for (final _XmlNode rel in relsRoot.descendantsNamed('Relationship')) {
        final String id = rel.attr('Id');
        final String target = rel.attr('Target');
        if (id.isNotEmpty && target.isNotEmpty) {
          relTargets[id] = _resolveXlTarget(target);
        }
      }
    }

    // 3) قراءة أوراق العمل من xl/workbook.xml.
    final _XmlNode workbookRoot =
        _XmlParser.parse(_decodeXmlBytes(workbookBytes));
    final List<_XmlNode> sheetNodes =
        workbookRoot.descendantsNamed('sheet');

    final List<BoqRawSheet> result = <BoqRawSheet>[];

    for (int i = 0; i < sheetNodes.length; i++) {
      final _XmlNode sheetNode = sheetNodes[i];
      final String sheetName = sheetNode.attr('name').trim().isNotEmpty
          ? sheetNode.attr('name').trim()
          : 'ورقة ${i + 1}';
      if (sheetNode.attr('state').toLowerCase() == 'hidden') {
        // نقرأ حتى المخفية إن كانت الوحيدة، لكن نقدّم الظاهرة أولًا.
      }

      final String rId = sheetNode.attr('id');
      String? sheetPath;
      if (rId.isNotEmpty && relTargets.containsKey(rId)) {
        sheetPath = relTargets[rId];
      } else {
        sheetPath = 'xl/worksheets/sheet${i + 1}.xml';
      }

      Uint8List? sheetBytes = _findZipEntry(files, sheetPath);
      sheetBytes ??= _findZipEntry(files, 'xl/worksheets/sheet${i + 1}.xml');
      if (sheetBytes == null) continue;

      final List<List<String>> rows =
          _readWorksheet(_decodeXmlBytes(sheetBytes), sharedStrings);
      result.add(BoqRawSheet(name: sheetName, rows: rows));
    }

    // احتياطي إن لم تُوجد عقد <sheet> في workbook.xml
    if (result.isEmpty) {
      final List<String> worksheetKeys = files.keys
          .where((String k) =>
              k.toLowerCase().startsWith('xl/worksheets/sheet') &&
              k.toLowerCase().endsWith('.xml'))
          .toList()
        ..sort();
      for (int i = 0; i < worksheetKeys.length; i++) {
        final Uint8List? sheetBytes = files[worksheetKeys[i]];
        if (sheetBytes == null) continue;
        final List<List<String>> rows =
            _readWorksheet(_decodeXmlBytes(sheetBytes), sharedStrings);
        result.add(BoqRawSheet(name: 'ورقة ${i + 1}', rows: rows));
      }
    }

    return result;
  }

  static List<String> _readSharedStrings(String xmlText) {
    final _XmlNode root = _XmlParser.parse(xmlText);
    final List<String> strings = <String>[];
    for (final _XmlNode si in root.descendantsNamed('si')) {
      strings.add(_collectTextNodes(si));
    }
    return strings;
  }

  static List<List<String>> _readWorksheet(
    String xmlText,
    List<String> sharedStrings,
  ) {
    final _XmlNode root = _XmlParser.parse(xmlText);
    final List<List<String>> rows = <List<String>>[];
    int implicitRowIndex = 0;

    for (final _XmlNode rowNode in root.descendantsNamed('row')) {
      final int explicitRow = int.tryParse(rowNode.attr('r')) ?? 0;
      int targetIndex = explicitRow > 0 ? explicitRow - 1 : implicitRowIndex;
      if (targetIndex < implicitRowIndex) targetIndex = implicitRowIndex;
      implicitRowIndex = targetIndex + 1;

      while (rows.length <= targetIndex) {
        rows.add(<String>[]);
      }

      final List<String> rowCells = rows[targetIndex];
      int implicitColIndex = 0;

      for (final _XmlNode cellNode in rowNode.childrenNamed('c')) {
        final String ref = cellNode.attr('r');
        int colIndex = implicitColIndex;
        if (ref.isNotEmpty) {
          final int parsedCol = _columnIndexFromCellRef(ref);
          if (parsedCol >= 0) {
            colIndex = parsedCol;
          }
        }
        implicitColIndex = colIndex + 1;

        final String cellType = cellNode.attr('t').trim().toLowerCase();
        String value = '';

        if (cellType == 'inlinestr') {
          final _XmlNode? isNode = cellNode.firstChildNamed('is');
          value = isNode != null ? _collectTextNodes(isNode) : '';
        } else {
          final _XmlNode? vNode = cellNode.firstChildNamed('v');
          String rawV = vNode != null ? vNode.innerText.trim() : '';

          if (rawV.isEmpty) {
            final _XmlNode? fNode = cellNode.firstChildNamed('f');
            if (fNode != null) {
              rawV = _evaluateSimpleFormula(fNode.innerText.trim(), rows);
            }
          }

          if (cellType == 's') {
            final int? idx = int.tryParse(rawV);
            if (idx != null && idx >= 0 && idx < sharedStrings.length) {
              value = sharedStrings[idx];
            }
          } else if (cellType == 'e') {
            value = '';
          } else if (cellType == 'b') {
            value = rawV == '1' ? 'true' : (rawV == '0' ? 'false' : rawV);
          } else {
            value = rawV;
          }
        }

        while (rowCells.length <= colIndex) {
          rowCells.add('');
        }
        rowCells[colIndex] = value;
      }
    }

    return rows;
  }

  /// تقييم صيغ الجمع والضرب والقسمة البسيطة مثل D2*E2 أو E2/F2 عند غياب القيمة المخزنة.
  static String _evaluateSimpleFormula(
    String formula,
    List<List<String>> rows,
  ) {
    if (formula.isEmpty) return '';
    String expr = formula.startsWith('=') ? formula.substring(1).trim() : formula;
    // إزالة علامة $ في مراجع الخلايا مثل $D2*$E2
    expr = expr.replaceAll(r'$', '');
    // فقط صيغ حسابية بسيطة: خلية أو رقم، عامل (+ - * /)، خلية أو رقم
    final RegExp binOp = RegExp(r'^([A-Za-z]+\d+|\d+(?:\.\d+)?)\s*([\+\-\*\/])\s*([A-Za-z]+\d+|\d+(?:\.\d+)?)$');
    final RegExpMatch? m = binOp.firstMatch(expr);
    if (m == null) return '';

    double? resolveTerm(String term) {
      if (RegExp(r'^\d+(?:\.\d+)?$').hasMatch(term)) {
        return double.tryParse(term);
      }
      final int col = _columnIndexFromCellRef(term);
      final RegExpMatch? rowM = RegExp(r'(\d+)$').firstMatch(term);
      if (col < 0 || rowM == null) return null;
      final int rowIdx = (int.tryParse(rowM.group(1)!) ?? 0) - 1;
      if (rowIdx < 0 || rowIdx >= rows.length) return null;
      if (col >= rows[rowIdx].length) return null;
      return ExcelBoqParser.parseArabicNumber(rows[rowIdx][col]);
    }

    final double? a = resolveTerm(m.group(1)!);
    final double? b = resolveTerm(m.group(3)!);
    if (a == null || b == null) return '';
    final String op = m.group(2)!;
    double res = 0;
    switch (op) {
      case '+':
        res = a + b;
        break;
      case '-':
        res = a - b;
        break;
      case '*':
        res = a * b;
        break;
      case '/':
        if (b == 0) return '';
        res = a / b;
        break;
    }
    if (!res.isFinite) return '';
    final double cleaned = ExcelBoqParser.cleanNumber(res);
    return cleaned == cleaned.roundToDouble()
        ? cleaned.toInt().toString()
        : cleaned.toString();
  }

  static String _collectTextNodes(_XmlNode node) {
    final StringBuffer buffer = StringBuffer();
    void walk(_XmlNode current) {
      if (current.localName == 't') {
        buffer.write(current.innerText);
        return;
      }
      for (final _XmlNode child in current.children) {
        walk(child);
      }
    }

    walk(node);
    return buffer.toString();
  }

  static int _columnIndexFromCellRef(String ref) {
    int col = 0;
    bool hasLetter = false;
    for (int i = 0; i < ref.length; i++) {
      final int code = ref.codeUnitAt(i);
      if (code >= 0x41 && code <= 0x5A) {
        // A-Z
        col = col * 26 + (code - 0x41 + 1);
        hasLetter = true;
      } else if (code >= 0x61 && code <= 0x7A) {
        // a-z
        col = col * 26 + (code - 0x61 + 1);
        hasLetter = true;
      } else {
        break;
      }
    }
    return hasLetter ? col - 1 : -1;
  }

  static String _resolveXlTarget(String target) {
    String cleaned = target.replaceAll('\\', '/').trim();
    if (cleaned.startsWith('/')) {
      cleaned = cleaned.substring(1);
    }
    if (cleaned.startsWith('xl/')) return cleaned;

    // معالجة المسارات النسبية مثل worksheets/sheet1.xml أو ./worksheets/sheet1.xml
    final List<String> base = <String>['xl'];
    for (final String part in cleaned.split('/')) {
      if (part.isEmpty || part == '.') continue;
      if (part == '..') {
        if (base.isNotEmpty) base.removeLast();
      } else {
        base.add(part);
      }
    }
    return base.join('/');
  }

  static Uint8List? _findZipEntry(Map<String, Uint8List> files, String path) {
    final String lower = path.toLowerCase();
    for (final MapEntry<String, Uint8List> entry in files.entries) {
      if (entry.key.toLowerCase() == lower) {
        return entry.value;
      }
    }
    return null;
  }

  static String _decodeXmlBytes(Uint8List bytes) {
    if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
      return ExcelBoqParser._decodeUtf16(bytes, littleEndian: true, startOffset: 2);
    }
    if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
      return ExcelBoqParser._decodeUtf16(bytes, littleEndian: false, startOffset: 2);
    }
    int start = 0;
    if (bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF) {
      start = 3;
    }
    return utf8.decode(bytes.sublist(start), allowMalformed: true);
  }
}

// ============================================================
// قارئ XML Spreadsheet 2003 (ملفات .xls XML)
// ============================================================

class _XmlSpreadsheetReader {
  static List<BoqRawSheet> readWorkbook(String xmlText) {
    final _XmlNode root = _XmlParser.parse(xmlText);
    final List<BoqRawSheet> sheets = <BoqRawSheet>[];
    final List<_XmlNode> worksheets = root.descendantsNamed('Worksheet');

    for (int s = 0; s < worksheets.length; s++) {
      final _XmlNode ws = worksheets[s];
      final String name = ws.attr('name').trim().isNotEmpty
          ? ws.attr('name').trim()
          : 'ورقة ${s + 1}';
      final List<List<String>> rows = <List<String>>[];
      int implicitRow = 0;

      for (final _XmlNode rowNode in ws.descendantsNamed('Row')) {
        final String idxAttr = rowNode.attr('Index');
        final int explicitRow = int.tryParse(idxAttr) ?? 0;
        final int targetRow = explicitRow > 0 ? explicitRow - 1 : implicitRow;
        implicitRow = targetRow + 1;

        while (rows.length <= targetRow) {
          rows.add(<String>[]);
        }
        final List<String> rowCells = rows[targetRow];
        int implicitCol = 0;

        for (final _XmlNode cellNode in rowNode.childrenNamed('Cell')) {
          final String colAttr = cellNode.attr('Index');
          final int explicitCol = int.tryParse(colAttr) ?? 0;
          final int targetCol = explicitCol > 0 ? explicitCol - 1 : implicitCol;
          implicitCol = targetCol + 1;

          final _XmlNode? dataNode = cellNode.firstChildNamed('Data');
          final String value = dataNode != null ? dataNode.innerText.trim() : '';
          while (rowCells.length <= targetCol) {
            rowCells.add('');
          }
          rowCells[targetCol] = value;
        }
      }

      sheets.add(BoqRawSheet(name: name, rows: rows));
    }

    return sheets;
  }
}

// ============================================================
// قارئ ملفات Excel الثنائية القديمة (.xls BIFF8 / OLE2)
// ============================================================

class _Biff8Reader {
  static List<BoqRawSheet> readWorkbook(Uint8List bytes) {
    final Uint8List? workbookStream = _extractOle2WorkbookStream(bytes);
    if (workbookStream == null || workbookStream.length < 4) {
      throw const FormatException('تعذر قراءة جدول Excel الثنائي القديم (.xls).');
    }

    final ByteData data = ByteData.sublistView(workbookStream);
    final int len = workbookStream.length;

    // قراءة جدول السلاسل المشتركة SST ومواقع الأوراق.
    final List<String> sst = <String>[];
    final List<_BiffSheetInfo> sheetInfos = <_BiffSheetInfo>[];
    final List<_BiffCell> cells = <_BiffCell>[];
    final Map<int, _BiffCell> pendingFormulaStringCells = <int, _BiffCell>{};

    int offset = 0;
    int lastRecordId = 0;

    while (offset + 4 <= len) {
      final int recId = data.getUint16(offset, Endian.little);
      final int recLen = data.getUint16(offset + 2, Endian.little);
      final int payloadStart = offset + 4;
      final int payloadEnd = math.min(payloadStart + recLen, len);
      if (payloadStart > len) break;

      if (recId == 0x0085 && recLen >= 8) {
        // BOUNDSHEET
        final int sheetPos = data.getUint32(payloadStart, Endian.little);
        final int visibility = workbookStream[payloadStart + 4];
        final int nameLen = workbookStream[payloadStart + 6];
        final int flags = workbookStream[payloadStart + 7];
        String name = 'ورقة';
        if (payloadStart + 8 <= payloadEnd) {
          name = _readBiffString(
            workbookStream,
            payloadStart + 8,
            payloadEnd,
            nameLen,
            (flags & 0x01) != 0,
          );
        }
        sheetInfos.add(_BiffSheetInfo(name: name, offset: sheetPos, visible: visibility == 0));
      } else if (recId == 0x00FC) {
        // SST — تجميع مع سجلات CONTINUE اللاحقة
        final List<int> sstBuffer = <int>[];
        int p = payloadStart;
        while (p < payloadEnd) {
          sstBuffer.add(workbookStream[p++]);
        }
        int nextOff = payloadEnd;
        while (nextOff + 4 <= len &&
            data.getUint16(nextOff, Endian.little) == 0x003C) {
          final int cLen = data.getUint16(nextOff + 2, Endian.little);
          final int cStart = nextOff + 4;
          final int cEnd = math.min(cStart + cLen, len);
          for (int q = cStart; q < cEnd; q++) {
            sstBuffer.add(workbookStream[q]);
          }
          nextOff = cEnd;
        }
        _parseSst(sstBuffer, sst);
        offset = nextOff;
        lastRecordId = 0x00FC;
        continue;
      } else if (recId == 0x0203 && recLen >= 14) {
        // NUMBER
        final int row = data.getUint16(payloadStart, Endian.little);
        final int col = data.getUint16(payloadStart + 2, Endian.little);
        final double val = data.getFloat64(payloadStart + 6, Endian.little);
        cells.add(_BiffCell(row: row, col: col, value: _formatNum(val)));
      } else if (recId == 0x027E && recLen >= 10) {
        // RK
        final int row = data.getUint16(payloadStart, Endian.little);
        final int col = data.getUint16(payloadStart + 2, Endian.little);
        final int rk = data.getInt32(payloadStart + 6, Endian.little);
        cells.add(_BiffCell(row: row, col: col, value: _formatNum(_decodeRk(rk))));
      } else if (recId == 0x00BD && recLen >= 6) {
        // MULRK
        final int row = data.getUint16(payloadStart, Endian.little);
        final int colFirst = data.getUint16(payloadStart + 2, Endian.little);
        final int count = (recLen - 6) ~/ 6;
        for (int i = 0; i < count; i++) {
          final int rk = data.getInt32(payloadStart + 4 + i * 6 + 2, Endian.little);
          cells.add(_BiffCell(
            row: row,
            col: colFirst + i,
            value: _formatNum(_decodeRk(rk)),
          ));
        }
      } else if (recId == 0x00FD && recLen >= 10) {
        // LABELSST
        final int row = data.getUint16(payloadStart, Endian.little);
        final int col = data.getUint16(payloadStart + 2, Endian.little);
        final int sstIdx = data.getUint32(payloadStart + 6, Endian.little);
        if (sstIdx < sst.length) {
          cells.add(_BiffCell(row: row, col: col, value: sst[sstIdx]));
        }
      } else if (recId == 0x0204 && recLen >= 8) {
        // LABEL
        final int row = data.getUint16(payloadStart, Endian.little);
        final int col = data.getUint16(payloadStart + 2, Endian.little);
        final String text = _readBiffUnicodeString(data, workbookStream, payloadStart + 6, payloadEnd);
        cells.add(_BiffCell(row: row, col: col, value: text));
      } else if (recId == 0x0006 && recLen >= 20) {
        // FORMULA cached result
        final int row = data.getUint16(payloadStart, Endian.little);
        final int col = data.getUint16(payloadStart + 2, Endian.little);
        if (payloadStart + 14 <= payloadEnd) {
          final int b6 = workbookStream[payloadStart + 12];
          final int b7 = workbookStream[payloadStart + 13];
          if (b6 == 0xFF && b7 == 0xFF) {
            final int valType = workbookStream[payloadStart + 6];
            if (valType == 0x00) {
              // Cached string in next STRING record
              final _BiffCell placeholder = _BiffCell(row: row, col: col, value: '');
              pendingFormulaStringCells[cells.length] = placeholder;
              cells.add(placeholder);
            }
          } else {
            final double val = data.getFloat64(payloadStart + 6, Endian.little);
            cells.add(_BiffCell(row: row, col: col, value: _formatNum(val)));
          }
        }
      } else if (recId == 0x0207 && lastRecordId == 0x0006 && recLen >= 3) {
        // STRING cached for previous FORMULA
        if (pendingFormulaStringCells.isNotEmpty) {
          final int lastIdx = pendingFormulaStringCells.keys.last;
          final String text = _readBiffUnicodeString(data, workbookStream, payloadStart, payloadEnd);
          cells[lastIdx] = _BiffCell(
            row: cells[lastIdx].row,
            col: cells[lastIdx].col,
            value: text,
          );
          pendingFormulaStringCells.remove(lastIdx);
        }
      }

      lastRecordId = recId;
      offset = payloadEnd;
    }

    if (cells.isEmpty) return const <BoqRawSheet>[];

    final int maxRow = cells.fold<int>(0, (int m, _BiffCell c) => math.max(m, c.row));
    final int maxCol = cells.fold<int>(0, (int m, _BiffCell c) => math.max(m, c.col));
    final List<List<String>> grid = List<List<String>>.generate(
      maxRow + 1,
      (_) => List<String>.filled(maxCol + 1, ''),
    );
    for (final _BiffCell cell in cells) {
      grid[cell.row][cell.col] = cell.value;
    }

    final String sheetName =
        sheetInfos.isNotEmpty ? sheetInfos.first.name : 'ورقة 1';
    return <BoqRawSheet>[BoqRawSheet(name: sheetName, rows: grid)];
  }

  static double _decodeRk(int rk) {
    final bool isDiv100 = (rk & 0x01) != 0;
    final bool isInt = (rk & 0x02) != 0;
    double val;
    if (isInt) {
      val = (rk >> 2).toDouble();
    } else {
      final Uint8List buf = Uint8List(8);
      final ByteData bd = ByteData.sublistView(buf);
      bd.setUint32(4, rk & 0xFFFFFFFC, Endian.little);
      val = bd.getFloat64(0, Endian.little);
    }
    return isDiv100 ? val / 100.0 : val;
  }

  static String _formatNum(double value) {
    if (!value.isFinite) return '';
    final double cleaned = ExcelBoqParser.cleanNumber(value);
    if (cleaned == cleaned.roundToDouble()) {
      return cleaned.toInt().toString();
    }
    return cleaned.toString();
  }

  static String _readBiffUnicodeString(
    ByteData data,
    Uint8List bytes,
    int start,
    int end,
  ) {
    if (start + 3 > end) return '';
    final int charCount = data.getUint16(start, Endian.little);
    final int flags = bytes[start + 2];
    int pos = start + 3;
    final bool isUnicode = (flags & 0x01) != 0;
    final bool hasExt = (flags & 0x04) != 0;
    final bool hasRich = (flags & 0x08) != 0;
    if (hasRich && pos + 2 <= end) pos += 2;
    if (hasExt && pos + 4 <= end) pos += 4;
    return _readBiffString(bytes, pos, end, charCount, isUnicode);
  }

  static String _readBiffString(
    Uint8List bytes,
    int start,
    int end,
    int charCount,
    bool isUnicode,
  ) {
    if (!isUnicode) {
      final int actualEnd = math.min(start + charCount, end);
      return latin1.decode(bytes.sublist(start, actualEnd), allowInvalid: true);
    }
    final int actualChars = math.min(charCount, (end - start) ~/ 2);
    final List<int> units = <int>[];
    for (int i = 0; i < actualChars; i++) {
      units.add(bytes[start + i * 2] | (bytes[start + i * 2 + 1] << 8));
    }
    return String.fromCharCodes(units);
  }

  static void _parseSst(List<int> buf, List<String> out) {
    if (buf.length < 8) return;
    final Uint8List bytes = Uint8List.fromList(buf);
    final ByteData data = ByteData.sublistView(bytes);
    final int uniqueCount = data.getUint32(4, Endian.little);
    int pos = 8;

    for (int i = 0; i < uniqueCount && pos + 3 <= bytes.length; i++) {
      final int cch = data.getUint16(pos, Endian.little);
      final int flags = bytes[pos + 2];
      pos += 3;
      bool isUnicode = (flags & 0x01) != 0;
      final bool hasExt = (flags & 0x04) != 0;
      final bool hasRich = (flags & 0x08) != 0;
      int rtRuns = 0;
      int extSize = 0;
      if (hasRich && pos + 2 <= bytes.length) {
        rtRuns = data.getUint16(pos, Endian.little);
        pos += 2;
      }
      if (hasExt && pos + 4 <= bytes.length) {
        extSize = data.getUint32(pos, Endian.little);
        pos += 4;
      }

      final int byteLen = isUnicode ? cch * 2 : cch;
      if (pos + byteLen > bytes.length) break;
      out.add(_readBiffString(bytes, pos, bytes.length, cch, isUnicode));
      pos += byteLen + rtRuns * 4 + extSize;
    }
  }

  /// استخراج تيار Workbook من حاوية OLE2 Compound File Binary.
  static Uint8List? _extractOle2WorkbookStream(Uint8List bytes) {
    if (bytes.length < 512) return null;
    final ByteData data = ByteData.sublistView(bytes);

    final int sectorShift = data.getUint16(30, Endian.little);
    final int miniSectorShift = data.getUint16(32, Endian.little);
    final int sectorSize = 1 << sectorShift;
    final int miniSectorSize = 1 << miniSectorShift;
    if (sectorSize <= 0 || sectorSize > 65536) return null;

    final int dirStartSec = data.getInt32(48, Endian.little);
    final int miniCutoff = data.getUint32(56, Endian.little);
    final int miniFatStartSec = data.getInt32(60, Endian.little);
    final int difatStartSec = data.getInt32(68, Endian.little);
    final int difatCount = data.getUint32(72, Endian.little);

    int sectorOffset(int sec) => (sec + 1) * sectorSize;

    // بناء FAT
    final List<int> fatSectors = <int>[];
    for (int i = 0; i < 109; i++) {
      final int sec = data.getInt32(76 + i * 4, Endian.little);
      if (sec >= 0) fatSectors.add(sec);
    }
    int difatSec = difatStartSec;
    int guard = 0;
    while (difatSec >= 0 && difatSec < difatCount + 10000 && guard < 1000) {
      guard++;
      final int base = sectorOffset(difatSec);
      if (base + sectorSize > bytes.length) break;
      final int entriesPerSec = sectorSize ~/ 4 - 1;
      for (int i = 0; i < entriesPerSec; i++) {
        final int sec = data.getInt32(base + i * 4, Endian.little);
        if (sec >= 0) fatSectors.add(sec);
      }
      difatSec = data.getInt32(base + entriesPerSec * 4, Endian.little);
    }

    final List<int> fat = <int>[];
    for (final int fatSec in fatSectors) {
      final int base = sectorOffset(fatSec);
      if (base + sectorSize > bytes.length) break;
      for (int i = 0; i < sectorSize ~/ 4; i++) {
        fat.add(data.getInt32(base + i * 4, Endian.little));
      }
    }

    List<int>? readChain(int startSec, List<int> table, int unitSize, int Function(int) baseOf) {
      final List<int> out = <int>[];
      int sec = startSec;
      int safety = 0;
      while (sec >= 0 && sec < table.length && safety < 100000) {
        safety++;
        final int base = baseOf(sec);
        final int end = math.min(base + unitSize, bytes.length);
        if (base >= bytes.length) break;
        for (int i = base; i < end; i++) {
          out.add(bytes[i]);
        }
        sec = table[sec];
      }
      return out;
    }

    final List<int>? dirBytes =
        readChain(dirStartSec, fat, sectorSize, sectorOffset);
    if (dirBytes == null || dirBytes.length < 128) return null;

    final Uint8List dirArr = Uint8List.fromList(dirBytes);
    final ByteData dirData = ByteData.sublistView(dirArr);

    int workbookStart = -1;
    int workbookSize = -1;
    int rootStart = -1;
    int rootSize = 0;

    for (int off = 0; off + 128 <= dirArr.length; off += 128) {
      final int nameLenBytes = dirData.getUint16(off + 64, Endian.little);
      final int objType = dirArr[off + 66];
      if (nameLenBytes <= 2 || nameLenBytes > 64) continue;

      final int nameChars = (nameLenBytes ~/ 2) - 1;
      final List<int> units = <int>[];
      for (int i = 0; i < nameChars; i++) {
        units.add(dirData.getUint16(off + i * 2, Endian.little));
      }
      final String name = String.fromCharCodes(units).toLowerCase();
      final int startSec = dirData.getInt32(off + 116, Endian.little);
      final int streamSize = dirData.getUint32(off + 120, Endian.little);

      if (objType == 5) {
        rootStart = startSec;
        rootSize = streamSize;
      } else if (name == 'workbook' || name == 'book') {
        workbookStart = startSec;
        workbookSize = streamSize;
      }
    }

    if (workbookStart < 0 || workbookSize <= 0) return null;

    Uint8List? result;
    if (workbookSize >= miniCutoff || rootStart < 0) {
      final List<int>? raw =
          readChain(workbookStart, fat, sectorSize, sectorOffset);
      if (raw != null) {
        result = Uint8List.fromList(raw.sublist(0, math.min(workbookSize, raw.length)));
      }
    } else {
      // تيار صغير داخل MiniStream
      final List<int>? miniStream =
          readChain(rootStart, fat, sectorSize, sectorOffset);
      final List<int> miniFatRaw =
          readChain(miniFatStartSec, fat, sectorSize, sectorOffset) ?? <int>[];
      final List<int> miniFat = <int>[];
      if (miniFatRaw.isNotEmpty) {
        final Uint8List mfBytes = Uint8List.fromList(miniFatRaw);
        final ByteData mfData = ByteData.sublistView(mfBytes);
        for (int i = 0; i + 4 <= mfBytes.length; i += 4) {
          miniFat.add(mfData.getInt32(i, Endian.little));
        }
      }
      if (miniStream != null) {
        final Uint8List miniArr = Uint8List.fromList(miniStream);
        final List<int> raw = <int>[];
        int sec = workbookStart;
        int safety = 0;
        while (sec >= 0 && sec < miniFat.length && safety < 100000) {
          safety++;
          final int base = sec * miniSectorSize;
          final int end = math.min(base + miniSectorSize, miniArr.length);
          if (base >= miniArr.length) break;
          for (int i = base; i < end; i++) {
            raw.add(miniArr[i]);
          }
          sec = miniFat[sec];
        }
        result = Uint8List.fromList(raw.sublist(0, math.min(workbookSize, raw.length)));
      }
    }

    return result;
  }
}

class _BiffSheetInfo {
  const _BiffSheetInfo({
    required this.name,
    required this.offset,
    required this.visible,
  });

  final String name;
  final int offset;
  final bool visible;
}

class _BiffCell {
  const _BiffCell({
    required this.row,
    required this.col,
    required this.value,
  });

  final int row;
  final int col;
  final String value;
}

// ============================================================
// قارئ ZIP خالص + مفكك ضغط DEFLATE خالص (RFC 1951)
// ============================================================

class _ZipEntry {
  const _ZipEntry({
    required this.name,
    required this.compressionMethod,
    required this.compressedSize,
    required this.uncompressedSize,
    required this.localHeaderOffset,
  });

  final String name;
  final int compressionMethod;
  final int compressedSize;
  final int uncompressedSize;
  final int localHeaderOffset;
}

class _ZipReader {
  static Map<String, Uint8List> extractAll(Uint8List bytes) {
    final ByteData data = ByteData.sublistView(bytes);
    final int len = bytes.length;

    // البحث عن End of Central Directory (0x06054b50)
    int eocdOffset = -1;
    final int minOffset = math.max(0, len - 65557);
    for (int i = len - 22; i >= minOffset; i--) {
      if (data.getUint32(i, Endian.little) == 0x06054b50) {
        eocdOffset = i;
        break;
      }
    }
    if (eocdOffset < 0) {
      throw const FormatException('بنية ملف ZIP (.xlsx) غير صالحة.');
    }

    int totalEntries = data.getUint16(eocdOffset + 10, Endian.little);
    int cdOffset = data.getUint32(eocdOffset + 16, Endian.little);

    // دعم ZIP64 إن لزم
    if ((cdOffset == 0xFFFFFFFF || totalEntries == 0xFFFF) && eocdOffset >= 20) {
      final int locOffset = eocdOffset - 20;
      if (locOffset >= 0 &&
          data.getUint32(locOffset, Endian.little) == 0x07064b50) {
        final int zip64Eocd = _readUint64(data, locOffset + 8);
        if (zip64Eocd >= 0 && zip64Eocd + 56 <= len) {
          totalEntries = _readUint64(data, zip64Eocd + 32);
          cdOffset = _readUint64(data, zip64Eocd + 48);
        }
      }
    }

    final Map<String, Uint8List> extracted = <String, Uint8List>{};
    int pos = cdOffset;

    for (int i = 0; i < totalEntries && pos + 46 <= len; i++) {
      if (data.getUint32(pos, Endian.little) != 0x02014b50) break;

      final int method = data.getUint16(pos + 10, Endian.little);
      int compSize = data.getUint32(pos + 20, Endian.little);
      int uncompSize = data.getUint32(pos + 24, Endian.little);
      final int nameLen = data.getUint16(pos + 28, Endian.little);
      final int extraLen = data.getUint16(pos + 30, Endian.little);
      final int commentLen = data.getUint16(pos + 32, Endian.little);
      int localOffset = data.getUint32(pos + 42, Endian.little);

      final int nameStart = pos + 46;
      final int nameEnd = nameStart + nameLen;
      final int extraStart = nameEnd;
      final int extraEnd = extraStart + extraLen;
      if (extraEnd > len) break;

      String entryName =
          utf8.decode(bytes.sublist(nameStart, nameEnd), allowMalformed: true);

      // قراءة الحقول الإضافية (ZIP64 و Unicode Path 0x7075 للأسماء العربية)
      int ex = extraStart;
      while (ex + 4 <= extraEnd) {
        final int headerId = data.getUint16(ex, Endian.little);
        final int dataSize = data.getUint16(ex + 2, Endian.little);
        final int fieldStart = ex + 4;
        final int fieldEnd = math.min(fieldStart + dataSize, extraEnd);
        if (headerId == 0x0001) {
          int fp = fieldStart;
          if (uncompSize == 0xFFFFFFFF && fp + 8 <= fieldEnd) {
            uncompSize = _readUint64(data, fp);
            fp += 8;
          }
          if (compSize == 0xFFFFFFFF && fp + 8 <= fieldEnd) {
            compSize = _readUint64(data, fp);
            fp += 8;
          }
          if (localOffset == 0xFFFFFFFF && fp + 8 <= fieldEnd) {
            localOffset = _readUint64(data, fp);
          }
        } else if (headerId == 0x7075 && dataSize >= 5) {
          // Info-ZIP Unicode Path Extra Field
          entryName = utf8.decode(
            bytes.sublist(fieldStart + 5, fieldEnd),
            allowMalformed: true,
          );
        }
        ex += 4 + dataSize;
      }

      pos = extraEnd + commentLen;

      if (entryName.endsWith('/') || localOffset + 30 > len) continue;
      if (data.getUint32(localOffset, Endian.little) != 0x04034b50) continue;

      final int localNameLen = data.getUint16(localOffset + 26, Endian.little);
      final int localExtraLen = data.getUint16(localOffset + 28, Endian.little);
      final int dataStart = localOffset + 30 + localNameLen + localExtraLen;
      final int dataEnd = dataStart + compSize;
      if (dataStart < 0 || dataEnd > len || dataStart > dataEnd) continue;

      final Uint8List compressed = Uint8List.sublistView(bytes, dataStart, dataEnd);
      if (method == 0) {
        extracted[entryName] = Uint8List.fromList(compressed);
      } else if (method == 8) {
        extracted[entryName] = _InflateDecoder.decompress(
          compressed,
          expectedSize: uncompSize,
        );
      }
    }

    return extracted;
  }

  static Map<String, Uint8List> extractAll(Uint8List bytes) =>
      extractXmlFiles(bytes);

  static int _readUint64(ByteData data, int offset) {
    final int low = data.getUint32(offset, Endian.little);
    final int high = data.getUint32(offset + 4, Endian.little);
    return low + (high * 0x100000000);
  }
}

class _HuffmanTable {
  _HuffmanTable(this.maxLen, this.counts, this.symbols);

  final int maxLen;
  final List<int> counts;
  final List<int> symbols;

  factory _HuffmanTable.fromLengths(List<int> lengths, int start, int count) {
    final List<int> blCount = List<int>.filled(16, 0);
    int maxLen = 0;
    for (int i = 0; i < count; i++) {
      final int l = lengths[start + i];
      if (l > 0 && l <= 15) {
        blCount[l]++;
        if (l > maxLen) maxLen = l;
      }
    }

    final List<int> offsets = List<int>.filled(16, 0);
    int total = 0;
    for (int bits = 1; bits <= 15; bits++) {
      offsets[bits] = total;
      total += blCount[bits];
    }

    final List<int> symbols = List<int>.filled(total, 0);
    for (int i = 0; i < count; i++) {
      final int l = lengths[start + i];
      if (l > 0 && l <= 15) {
        symbols[offsets[l]++] = i;
      }
    }

    return _HuffmanTable(maxLen, blCount, symbols);
  }
}

class _InflateDecoder {
  /// فك ضغط تدفق zlib (المستخدم في ملفات PDF بصيغة FlateDecode).
  static Uint8List decompressZlib(Uint8List input) {
    if (input.length >= 2 && input[0] == 0x78) {
      final int flg = input[1];
      final bool hasDict = (flg & 0x20) != 0;
      int start = hasDict ? 6 : 2;
      if (start < input.length) {
        try {
          return decompress(Uint8List.sublistView(input, start));
        } catch (_) {
          // محاولة فك الضغط كـ DEFLATE خام إذا فشل تخطي ترويسة zlib
        }
      }
    }
    return decompress(input);
  }

  static const List<int> _lenBase = <int>[
    3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31,
    35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258,
  ];
  static const List<int> _lenExtra = <int>[
    0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2,
    3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0,
  ];
  static const List<int> _distBase = <int>[
    1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193,
    257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193,
    12289, 16385, 24577,
  ];
  static const List<int> _distExtra = <int>[
    0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6,
    7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13,
  ];
  static const List<int> _codeLenOrder = <int>[
    16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15,
  ];

  static Uint8List decompress(Uint8List input, {int expectedSize = 0}) {
    final List<int> out = <int>[];
    // expectedSize يُستخدم كتلميح فقط دون حجز مسبق قد يفشل في بعض البيئات.
    if (expectedSize < 0) {
      throw const FormatException('حجم غير متوقع في ملف الإكسل.');
    }

    int bytePos = 0;
    int bitBuf = 0;
    int bitCount = 0;

    int readBits(int n) {
      while (bitCount < n) {
        if (bytePos >= input.length) {
          throw const FormatException('انتهت بيانات DEFLATE قبل اكتمال التدفق.');
        }
        bitBuf |= input[bytePos++] << bitCount;
        bitCount += 8;
      }
      final int value = bitBuf & ((1 << n) - 1);
      bitBuf >>= n;
      bitCount -= n;
      return value;
    }

    void alignToByte() {
      bitBuf = 0;
      bitCount = 0;
    }

    int decodeSymbol(_HuffmanTable table) {
      int code = 0;
      int first = 0;
      int index = 0;
      for (int len = 1; len <= table.maxLen; len++) {
        code |= readBits(1);
        final int count = table.counts[len];
        if (code - first < count) {
          return table.symbols[index + (code - first)];
        }
        index += count;
        first = (first + count) << 1;
        code <<= 1;
      }
      throw const FormatException('رمز Huffman غير صالح في ملف الإكسل.');
    }

    late final _HuffmanTable fixedLitLen;
    late final _HuffmanTable fixedDist;
    bool fixedReady = false;

    void initFixed() {
      if (fixedReady) return;
      final List<int> litLengths = List<int>.filled(288, 0);
      for (int i = 0; i <= 143; i++) {
        litLengths[i] = 8;
      }
      for (int i = 144; i <= 255; i++) {
        litLengths[i] = 9;
      }
      for (int i = 256; i <= 279; i++) {
        litLengths[i] = 7;
      }
      for (int i = 280; i <= 287; i++) {
        litLengths[i] = 8;
      }
      fixedLitLen = _HuffmanTable.fromLengths(litLengths, 0, 288);
      final List<int> distLengths = List<int>.filled(32, 5);
      fixedDist = _HuffmanTable.fromLengths(distLengths, 0, 32);
      fixedReady = true;
    }

    bool isFinal = false;
    while (!isFinal) {
      isFinal = readBits(1) == 1;
      final int blockType = readBits(2);

      if (blockType == 0) {
        alignToByte();
        if (bytePos + 4 > input.length) {
          throw const FormatException('كتلة DEFLATE غير مضغوطة غير مكتملة.');
        }
        final int len = input[bytePos] | (input[bytePos + 1] << 8);
        bytePos += 4;
        if (bytePos + len > input.length) {
          throw const FormatException('طول الكتلة غير المضغوطة يتجاوز الملف.');
        }
        for (int i = 0; i < len; i++) {
          out.add(input[bytePos++]);
        }
        continue;
      }

      _HuffmanTable litLenTable;
      _HuffmanTable distTable;

      if (blockType == 1) {
        initFixed();
        litLenTable = fixedLitLen;
        distTable = fixedDist;
      } else if (blockType == 2) {
        final int hlit = readBits(5) + 257;
        final int hdist = readBits(5) + 1;
        final int hclen = readBits(4) + 4;

        final List<int> codeLenLengths = List<int>.filled(19, 0);
        for (int i = 0; i < hclen; i++) {
          codeLenLengths[_codeLenOrder[i]] = readBits(3);
        }
        final _HuffmanTable codeLenTable =
            _HuffmanTable.fromLengths(codeLenLengths, 0, 19);

        final int totalCodes = hlit + hdist;
        final List<int> allLengths = List<int>.filled(totalCodes, 0);
        int idx = 0;
        while (idx < totalCodes) {
          final int sym = decodeSymbol(codeLenTable);
          if (sym < 16) {
            allLengths[idx++] = sym;
          } else if (sym == 16) {
            if (idx == 0) {
              throw const FormatException('تكرار غير صالح في جدول الأطوال.');
            }
            final int repeat = readBits(2) + 3;
            final int prev = allLengths[idx - 1];
            for (int r = 0; r < repeat && idx < totalCodes; r++) {
              allLengths[idx++] = prev;
            }
          } else if (sym == 17) {
            final int repeat = readBits(3) + 3;
            for (int r = 0; r < repeat && idx < totalCodes; r++) {
              allLengths[idx++] = 0;
            }
          } else if (sym == 18) {
            final int repeat = readBits(7) + 11;
            for (int r = 0; r < repeat && idx < totalCodes; r++) {
              allLengths[idx++] = 0;
            }
          }
        }

        litLenTable = _HuffmanTable.fromLengths(allLengths, 0, hlit);
        distTable = _HuffmanTable.fromLengths(allLengths, hlit, hdist);
      } else {
        throw const FormatException('نوع كتلة DEFLATE غير مدعوم.');
      }

      while (true) {
        final int sym = decodeSymbol(litLenTable);
        if (sym < 256) {
          out.add(sym);
        } else if (sym == 256) {
          break;
        } else {
          final int lenIdx = sym - 257;
          if (lenIdx < 0 || lenIdx >= _lenBase.length) {
            throw const FormatException('رمز طول غير صالح في DEFLATE.');
          }
          final int matchLen = _lenBase[lenIdx] + readBits(_lenExtra[lenIdx]);
          final int distSym = decodeSymbol(distTable);
          if (distSym < 0 || distSym >= _distBase.length) {
            throw const FormatException('رمز مسافة غير صالح في DEFLATE.');
          }
          final int dist =
              _distBase[distSym] + readBits(_distExtra[distSym]);
          if (dist <= 0 || dist > out.length) {
            throw const FormatException('مسافة رجوع غير صالحة في DEFLATE.');
          }
          for (int i = 0; i < matchLen; i++) {
            out.add(out[out.length - dist]);
          }
        }
      }
    }

    return Uint8List.fromList(out);
  }
}

// ============================================================
// محلل XML خفيف خالٍ من الاعتمادات (OOXML & SpreadsheetML)
// ============================================================

class _XmlNode {
  _XmlNode(this.name);

  final String name;
  final Map<String, String> attributes = <String, String>{};
  final List<_XmlNode> children = <_XmlNode>[];
  final StringBuffer _textBuffer = StringBuffer();

  String get localName {
    final int colon = name.indexOf(':');
    return (colon >= 0 ? name.substring(colon + 1) : name).toLowerCase();
  }

  String get innerText => _textBuffer.toString();

  void appendText(String text) {
    _textBuffer.write(text);
  }

  String attr(String localAttrName) {
    final String target = localAttrName.toLowerCase();
    for (final MapEntry<String, String> e in attributes.entries) {
      final int colon = e.key.indexOf(':');
      final String keyLocal =
          (colon >= 0 ? e.key.substring(colon + 1) : e.key).toLowerCase();
      if (keyLocal == target) return e.value;
    }
    return '';
  }

  _XmlNode? firstChildNamed(String local) {
    final String target = local.toLowerCase();
    for (final _XmlNode child in children) {
      if (child.localName == target) return child;
    }
    return null;
  }

  List<_XmlNode> childrenNamed(String local) {
    final String target = local.toLowerCase();
    return children
        .where((_XmlNode c) => c.localName == target)
        .toList();
  }

  List<_XmlNode> descendantsNamed(String local) {
    final String target = local.toLowerCase();
    final List<_XmlNode> out = <_XmlNode>[];
    void walk(_XmlNode current) {
      for (final _XmlNode child in current.children) {
        if (child.localName == target) out.add(child);
        walk(child);
      }
    }

    walk(this);
    return out;
  }
}

class _XmlParser {
  static _XmlNode parse(String xml) {
    final _XmlNode root = _XmlNode('#root');
    final List<_XmlNode> stack = <_XmlNode>[root];
    final int len = xml.length;
    int i = 0;

    while (i < len) {
      final int lt = xml.indexOf('<', i);
      if (lt < 0) {
        final String tail = _decodeXmlEntities(xml.substring(i));
        if (stack.isNotEmpty) stack.last.appendText(tail);
        break;
      }

      if (lt > i) {
        final String text = _decodeXmlEntities(xml.substring(i, lt));
        stack.last.appendText(text);
      }

      // تعليق <!-- ... -->
      if (xml.startsWith('<!--', lt)) {
        final int end = xml.indexOf('-->', lt + 4);
        i = end < 0 ? len : end + 3;
        continue;
      }

      // CDATA <![CDATA[ ... ]]>
      if (xml.startsWith('<![CDATA[', lt)) {
        final int end = xml.indexOf(']]>', lt + 9);
        if (end < 0) {
          stack.last.appendText(xml.substring(lt + 9));
          break;
        }
        stack.last.appendText(xml.substring(lt + 9, end));
        i = end + 3;
        continue;
      }

      // تعليق أو إعلان <? ... ?> أو <!DOCTYPE ...>
      if (lt + 1 < len && (xml[lt + 1] == '?' || xml[lt + 1] == '!')) {
        final int end = xml.indexOf('>', lt + 2);
        i = end < 0 ? len : end + 1;
        continue;
      }

      // وسم إغلاق </name>
      if (lt + 1 < len && xml[lt + 1] == '/') {
        final int gt = xml.indexOf('>', lt + 2);
        if (gt < 0) break;
        if (stack.length > 1) stack.removeLast();
        i = gt + 1;
        continue;
      }

      // وسم فتح <name attr="val"> أو <name/>
      final int gt = _findTagEnd(xml, lt + 1);
      if (gt < 0) break;

      final String rawTag = xml.substring(lt + 1, gt).trim();
      final bool selfClosing = rawTag.endsWith('/');
      final String content =
          selfClosing ? rawTag.substring(0, rawTag.length - 1).trimRight() : rawTag;

      final _XmlNode node = _parseOpenTag(content);
      stack.last.children.add(node);
      if (!selfClosing) {
        stack.add(node);
      }

      i = gt + 1;
    }

    return root;
  }

  static int _findTagEnd(String xml, int start) {
    String? quote;
    for (int i = start; i < xml.length; i++) {
      final String ch = xml[i];
      if (quote != null) {
        if (ch == quote) quote = null;
      } else if (ch == '"' || ch == "'") {
        quote = ch;
      } else if (ch == '>') {
        return i;
      }
    }
    return -1;
  }

  static _XmlNode _parseOpenTag(String content) {
    int pos = 0;
    while (pos < content.length && !_isWhitespace(content.codeUnitAt(pos))) {
      pos++;
    }
    final String tagName = content.substring(0, pos);
    final _XmlNode node = _XmlNode(tagName);

    final int len = content.length;
    while (pos < len) {
      while (pos < len && _isWhitespace(content.codeUnitAt(pos))) {
        pos++;
      }
      if (pos >= len) break;

      final int keyStart = pos;
      while (pos < len &&
          content.codeUnitAt(pos) != 0x3D &&
          !_isWhitespace(content.codeUnitAt(pos))) {
        pos++;
      }
      final String key = content.substring(keyStart, pos);
      while (pos < len && _isWhitespace(content.codeUnitAt(pos))) {
        pos++;
      }
      if (pos >= len || content.codeUnitAt(pos) != 0x3D) {
        if (key.isNotEmpty) node.attributes[key] = '';
        continue;
      }
      pos++; // skip '='
      while (pos < len && _isWhitespace(content.codeUnitAt(pos))) {
        pos++;
      }
      if (pos >= len) break;

      final int quoteChar = content.codeUnitAt(pos);
      if (quoteChar == 0x22 || quoteChar == 0x27) {
        pos++;
        final int valStart = pos;
        while (pos < len && content.codeUnitAt(pos) != quoteChar) {
          pos++;
        }
        final String rawVal = content.substring(valStart, pos);
        if (pos < len) pos++;
        if (key.isNotEmpty) {
          node.attributes[key] = _decodeXmlEntities(rawVal);
        }
      } else {
        final int valStart = pos;
        while (pos < len && !_isWhitespace(content.codeUnitAt(pos))) {
          pos++;
        }
        if (key.isNotEmpty) {
          node.attributes[key] =
              _decodeXmlEntities(content.substring(valStart, pos));
        }
      }
    }

    return node;
  }

  static bool _isWhitespace(int code) {
    return code == 0x20 || code == 0x09 || code == 0x0A || code == 0x0D;
  }

  static String _decodeXmlEntities(String input) {
    if (!input.contains('&')) return input;
    final StringBuffer out = StringBuffer();
    int i = 0;
    while (i < input.length) {
      final int amp = input.indexOf('&', i);
      if (amp < 0) {
        out.write(input.substring(i));
        break;
      }
      if (amp > i) out.write(input.substring(i, amp));
      final int semi = input.indexOf(';', amp + 1);
      if (semi < 0 || semi - amp > 12) {
        out.write('&');
        i = amp + 1;
        continue;
      }
      final String entity = input.substring(amp + 1, semi);
      switch (entity) {
        case 'amp':
          out.write('&');
          break;
        case 'lt':
          out.write('<');
          break;
        case 'gt':
          out.write('>');
          break;
        case 'quot':
          out.write('"');
          break;
        case 'apos':
          out.write("'");
          break;
        default:
          if (entity.startsWith('#x') || entity.startsWith('#X')) {
            final int? code = int.tryParse(entity.substring(2), radix: 16);
            if (code != null) {
              out.writeCharCode(code);
            } else {
              out.write('&$entity;');
            }
          } else if (entity.startsWith('#')) {
            final int? code = int.tryParse(entity.substring(1));
            if (code != null) {
              out.writeCharCode(code);
            } else {
              out.write('&$entity;');
            }
          } else {
            out.write('&$entity;');
          }
      }
      i = semi + 1;
    }
    return out.toString();
  }
}

// ============================================================
// قارئ ملفات Word (.docx / .docm) — جداول وفقرات
// ============================================================

class _DocxReader {
  static List<BoqRawSheet> readWorkbook(Uint8List bytes) {
    final Map<String, Uint8List> files = _ZipReader.extractAll(bytes);
    final Uint8List? docBytes = ExcelBoqParser._findZipEntry(files, 'word/document.xml');
    if (docBytes == null) return const <BoqRawSheet>[];

    final _XmlNode root = _XmlParser.parse(ExcelBoqParser._decodeXmlBytes(docBytes));
    final List<BoqRawSheet> sheets = <BoqRawSheet>[];

    // 1) استخراج كل الجداول <w:tbl>
    final List<_XmlNode> tables = root.descendantsNamed('tbl');
    for (int t = 0; t < tables.length; t++) {
      final List<List<String>> rows = <List<String>>[];
      for (final _XmlNode tr in tables[t].childrenNamed('tr')) {
        final List<String> row = <String>[];
        for (final _XmlNode tc in tr.childrenNamed('tc')) {
          final List<String> cellLines = <String>[];
          for (final _XmlNode p in tc.descendantsNamed('p')) {
            final String txt = _extractParagraphText(p);
            if (txt.isNotEmpty) cellLines.add(txt);
          }
          String cellText = cellLines.join(' ').trim();
          if (cellText.isEmpty) {
            cellText = tc
                .descendantsNamed('t')
                .map((_XmlNode n) => n.innerText)
                .join('')
                .trim();
          }
          int span = 1;
          for (final _XmlNode gs in tc.descendantsNamed('gridSpan')) {
            final int parsed = int.tryParse(gs.attr('val')) ?? 1;
            if (parsed > 1 && parsed <= 12) {
              span = parsed;
              break;
            }
          }
          row.add(cellText);
          for (int k = 1; k < span; k++) {
            row.add('');
          }
        }
        if (row.any((String c) => c.isNotEmpty)) {
          rows.add(row);
        }
      }
      if (rows.isNotEmpty) {
        sheets.add(BoqRawSheet(
          name: tables.length == 1 ? 'جدول Word' : 'جدول Word ${t + 1}',
          rows: rows,
        ));
      }
    }

    // 2) إذا لم يحتوِ المستند على جداول (أو كانت الجداول صغيرة جدًا)، نقرأ الفقرات <w:p> كقائمة بنود
    if (sheets.isEmpty || sheets.every((BoqRawSheet s) => s.rows.length < 2)) {
      final List<List<String>> paraRows = <List<String>>[];
      for (final _XmlNode p in root.descendantsNamed('p')) {
        final String line = _extractParagraphText(p);
        if (line.isNotEmpty) {
          paraRows.addAll(ExcelBoqParser._parseDelimitedRows(line));
        }
      }
      if (paraRows.isNotEmpty) {
        sheets.add(BoqRawSheet(name: 'نص مستند Word', rows: paraRows));
      }
    }

    return sheets;
  }

  static String _extractParagraphText(_XmlNode p) {
    final StringBuffer buf = StringBuffer();
    void walk(_XmlNode node) {
      if (node.localName == 't') {
        buf.write(node.innerText);
        return;
      }
      if (node.localName == 'tab') {
        buf.write('\t');
        return;
      }
      if (node.localName == 'br') {
        buf.write(' ');
        return;
      }
      for (final _XmlNode child in node.children) {
        walk(child);
      }
    }

    walk(p);
    return buf.toString().trim();
  }
}

// ============================================================
// قارئ جداول LibreOffice / OpenDocument (.ods / .ots)
// ============================================================

class _OdsReader {
  static List<BoqRawSheet> readWorkbook(String contentXml) {
    final _XmlNode root = _XmlParser.parse(contentXml);
    final List<BoqRawSheet> sheets = <BoqRawSheet>[];
    final List<_XmlNode> tables = root.descendantsNamed('table');

    for (int t = 0; t < tables.length; t++) {
      final _XmlNode tableNode = tables[t];
      final String name = tableNode.attr('name').trim().isNotEmpty
          ? tableNode.attr('name').trim()
          : 'ورقة ${t + 1}';
      final List<List<String>> rows = <List<String>>[];

      final List<_XmlNode> rowNodes = <_XmlNode>[
        ...tableNode.childrenNamed('table-row'),
        ...tableNode.childrenNamed('table-header-rows').expand(
              (_XmlNode hdr) => hdr.childrenNamed('table-row'),
            ),
      ];

      for (final _XmlNode rowNode in rowNodes) {
        int rowRepeat = int.tryParse(rowNode.attr('number-rows-repeated')) ?? 1;
        if (rowRepeat < 1) rowRepeat = 1;
        if (rowRepeat > 20) rowRepeat = 20;

        final List<String> row = <String>[];
        final List<_XmlNode> cellNodes = <_XmlNode>[
          ...rowNode.childrenNamed('table-cell'),
          ...rowNode.childrenNamed('covered-table-cell'),
        ];
        for (final _XmlNode cellNode in cellNodes) {
          int colRepeat =
              int.tryParse(cellNode.attr('number-columns-repeated')) ?? 1;
          if (colRepeat < 1) colRepeat = 1;
          if (colRepeat > 32) colRepeat = 32;

          final List<String> parts = <String>[];
          for (final _XmlNode p in cellNode.descendantsNamed('p')) {
            final String text = _collectAllText(p).trim();
            if (text.isNotEmpty) parts.add(text);
          }
          final String val = parts.isNotEmpty
              ? parts.join(' ')
              : (cellNode.attr('value').trim().isNotEmpty
                  ? cellNode.attr('value').trim()
                  : _collectAllText(cellNode).trim());
          // لا نكرر الخلايا الفارغة آلاف المرات في نهاية صف ODS
          if (val.isEmpty && colRepeat > 4) colRepeat = 1;
          for (int c = 0; c < colRepeat; c++) {
            row.add(val);
          }
        }

        if (row.any((String c) => c.isNotEmpty)) {
          for (int rr = 0; rr < rowRepeat; rr++) {
            rows.add(List<String>.from(row));
          }
        }
      }

      if (rows.isNotEmpty) {
        sheets.add(BoqRawSheet(name: name, rows: rows));
      }
    }

    return sheets;
  }

  static String _collectAllText(_XmlNode node) {
    final StringBuffer buf = StringBuffer();
    buf.write(node.innerText);
    for (final _XmlNode child in node.children) {
      buf.write(_collectAllText(child));
    }
    return buf.toString();
  }
}

// ============================================================
// قارئ جداول HTML (يشمل ملفات Excel المحفوظة كـ HTML بامتداد .xls)
// ============================================================

class _HtmlTableReader {
  static List<BoqRawSheet> readTables(String html) {
    final List<BoqRawSheet> sheets = <BoqRawSheet>[];
    final RegExp tableRe =
        RegExp(r'<table[^>]*>([\s\S]*?)</table>', caseSensitive: false);
    final Iterable<RegExpMatch> tableMatches = tableRe.allMatches(html);

    int tIdx = 0;
    for (final RegExpMatch tm in tableMatches) {
      tIdx++;
      final String tableBody = tm.group(1) ?? '';
      final List<List<String>> grid = <List<String>>[];
      final Map<int, Map<int, String>> pendingRowSpans = <int, Map<int, String>>{};

      final RegExp rowRe = RegExp(r'<tr[^>]*>([\s\S]*?)</tr>', caseSensitive: false);
      int rIdx = 0;
      for (final RegExpMatch rm in rowRe.allMatches(tableBody)) {
        final String trHtml = rm.group(1) ?? '';
        final List<String> row = <String>[];

        // إدراج خلايا ممتدة من صفوف سابقة (rowspan)
        final Map<int, String>? carry = pendingRowSpans.remove(rIdx);
        if (carry != null) {
          int maxCol = carry.keys.fold<int>(-1, math.max);
          for (int c = 0; c <= maxCol; c++) {
            row.add(carry[c] ?? '');
          }
        }

        final RegExp cellRe = RegExp(
          r'<(td|th)([^>]*)>([\s\S]*?)</\1>',
          caseSensitive: false,
        );
        for (final RegExpMatch cm in cellRe.allMatches(trHtml)) {
          final String attrs = cm.group(2) ?? '';
          final String rawInner = cm.group(3) ?? '';
          final int colspan = _parseSpanAttr(attrs, 'colspan');
          final int rowspan = _parseSpanAttr(attrs, 'rowspan');
          final String text = _decodeHtmlCellText(rawInner);

          while (row.length < 128 && carry != null && carry.containsKey(row.length)) {
            row.add(carry[row.length] ?? '');
          }

          final int colStart = row.length;
          for (int cs = 0; cs < colspan; cs++) {
            row.add(cs == 0 ? text : '');
          }

          if (rowspan > 1 && text.isNotEmpty) {
            final int maxSpan = math.min(rowspan - 1, 20);
            for (int rs = 1; rs <= maxSpan; rs++) {
              final int targetR = rIdx + rs;
              final Map<int, String> map =
                  pendingRowSpans.putIfAbsent(targetR, () => <int, String>{});
              map[colStart] = text;
            }
          }
        }

        if (row.any((String c) => c.isNotEmpty)) {
          grid.add(row);
        }
        rIdx++;
      }

      if (grid.isNotEmpty) {
        sheets.add(BoqRawSheet(
          name: tableMatches.length == 1 ? 'جدول HTML' : 'جدول HTML $tIdx',
          rows: grid,
        ));
      }
    }

    return sheets;
  }

  static int _parseSpanAttr(String attrs, String name) {
    final RegExpMatch? m = RegExp(
      '$name\\s*=\\s*[\"\']?(\\d+)',
      caseSensitive: false,
    ).firstMatch(attrs);
    final int val = m != null ? (int.tryParse(m.group(1)!) ?? 1) : 1;
    return val.clamp(1, 16);
  }

  static String _decodeHtmlCellText(String rawHtml) {
    String s = rawHtml
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'</?(p|div|li)[^>]*>', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'<[^>]+>'), '');
    // فك كيانات HTML الرقمية &#...; و &#x...;
    s = s.replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (Match m) {
      final int? code = int.tryParse(m.group(1)!, radix: 16);
      return code != null ? String.fromCharCode(code) : m.group(0)!;
    });
    s = s.replaceAllMapped(RegExp(r'&#(\d+);'), (Match m) {
      final int? code = int.tryParse(m.group(1)!);
      return code != null ? String.fromCharCode(code) : m.group(0)!;
    });
    return s
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}

// ============================================================
// قارئ ملفات JSON (مصفوفات كائنات / مصفوفات جداول / كائنات متداخلة)
// ============================================================

class _JsonBoqReader {
  static List<BoqRawSheet> readJson(String rawJson) {
    final dynamic decoded = _parseJsonValue(rawJson.trim());
    final List<BoqRawSheet> sheets = <BoqRawSheet>[];

    if (decoded is List) {
      final List<List<String>> rows = _convertListToTableRows(decoded);
      if (rows.isNotEmpty) {
        sheets.add(BoqRawSheet(name: 'بيانات JSON', rows: rows));
      }
    } else if (decoded is Map) {
      final Map<String, dynamic> map = Map<String, dynamic>.from(decoded);
      final List<String> preferredKeys = <String>[
        'items', 'boq', 'rows', 'data', 'records', 'entries', 'table',
        'بنود', 'البنود', 'جدول_الكميات', 'جدول الكميات', 'اعمال', 'الأعمال',
      ];
      final Set<String> visited = <String>{};
      for (final String key in preferredKeys) {
        if (map.containsKey(key) && !visited.contains(key)) {
          visited.add(key);
          final dynamic val = map[key];
          if (val is List) {
            final List<List<String>> rows = _convertListToTableRows(val);
            if (rows.isNotEmpty) {
              sheets.add(BoqRawSheet(name: 'JSON ($key)', rows: rows));
            }
          } else if (val is Map) {
            sheets.addAll(readJsonFromMap(Map<String, dynamic>.from(val)));
          }
        }
      }
      // إن لم نجد المفاتيح المعتادة، نبحث عن أي مصفوفة كائنات أو مصفوفات داخل الكائن
      if (sheets.isEmpty) {
        sheets.addAll(readJsonFromMap(map));
      }
    }

    return sheets;
  }

  static List<BoqRawSheet> readJsonFromMap(Map<String, dynamic> map) {
    final List<BoqRawSheet> sheets = <BoqRawSheet>[];
    for (final MapEntry<String, dynamic> e in map.entries) {
      if (e.value is List) {
        final List<List<String>> rows =
            _convertListToTableRows(e.value as List<dynamic>);
        if (rows.isNotEmpty) {
          sheets.add(BoqRawSheet(name: e.key, rows: rows));
        }
      } else if (e.value is Map) {
        sheets.addAll(readJsonFromMap(Map<String, dynamic>.from(e.value as Map)));
      }
    }
    return sheets;
  }

  static List<List<String>> _convertListToTableRows(List<dynamic> list) {
    if (list.isEmpty) return const <List<String>>[];

    // حالة 1: مصفوفة من مصفوفات [["اسم البند", "الوحدة", ...], ...]
    if (list.every((dynamic e) => e is List)) {
      return list.map<List<String>>((dynamic row) {
        return (row as List<dynamic>)
            .map((dynamic cell) => cell == null ? '' : cell.toString().trim())
            .toList();
      }).toList();
    }

    // حالة 2: مصفوفة من كائنات [{"name":"...", "unit":"...", "price":...}, ...]
    final List<Map<String, dynamic>> objects = list
        .where((dynamic e) => e is Map)
        .map((dynamic e) => Map<String, dynamic>.from(e as Map))
        .toList();
    if (objects.isNotEmpty) {
      final Set<String> keyOrder = <String>{};
      for (final Map<String, dynamic> obj in objects) {
        keyOrder.addAll(obj.keys);
      }
      final List<String> headers = keyOrder.toList();
      final List<List<String>> rows = <List<String>>[headers];
      for (final Map<String, dynamic> obj in objects) {
        rows.add(headers.map((String h) {
          final dynamic v = obj[h];
          return v == null ? '' : v.toString().trim();
        }).toList());
      }
      return rows;
    }

    // حالة 3: مصفوفة نصوص بسيطة ["حفر", "ردم", ...]
    return list
        .map<List<String>>((dynamic e) => <String>[e == null ? '' : e.toString().trim()])
        .where((List<String> r) => r.first.isNotEmpty)
        .toList();
  }

  /// محلل JSON خفيف خالٍ من الاعتمادات (يدعم كامل صيغة RFC 8259).
  static dynamic _parseJsonValue(String src) {
    int pos = 0;
    final int len = src.length;

    void skipWs() {
      while (pos < len) {
        final int c = src.codeUnitAt(pos);
        if (c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D) {
          pos++;
        } else {
          break;
        }
      }
    }

    String parseString() {
      pos++; // skip opening "
      final StringBuffer buf = StringBuffer();
      while (pos < len) {
        final String ch = src[pos++];
        if (ch == '"') return buf.toString();
        if (ch == r'\' && pos < len) {
          final String esc = src[pos++];
          switch (esc) {
            case '"':
              buf.write('"');
              break;
            case r'\':
              buf.write(r'\');
              break;
            case '/':
              buf.write('/');
              break;
            case 'b':
              buf.write('\b');
              break;
            case 'f':
              buf.write('\f');
              break;
            case 'n':
              buf.write('\n');
              break;
            case 'r':
              buf.write('\r');
              break;
            case 't':
              buf.write('\t');
              break;
            case 'u':
              if (pos + 4 <= len) {
                final int? code =
                    int.tryParse(src.substring(pos, pos + 4), radix: 16);
                if (code != null) {
                  buf.writeCharCode(code);
                  pos += 4;
                }
              }
              break;
            default:
              buf.write(esc);
          }
        } else {
          buf.write(ch);
        }
      }
      return buf.toString();
    }

    dynamic parseValue() {
      skipWs();
      if (pos >= len) return null;
      final String ch = src[pos];
      if (ch == '"') return parseString();
      if (ch == '[') {
        pos++;
        final List<dynamic> arr = <dynamic>[];
        skipWs();
        if (pos < len && src[pos] == ']') {
          pos++;
          return arr;
        }
        while (pos < len) {
          arr.add(parseValue());
          skipWs();
          if (pos < len && src[pos] == ',') {
            pos++;
            continue;
          }
          if (pos < len && src[pos] == ']') {
            pos++;
            break;
          }
          break;
        }
        return arr;
      }
      if (ch == '{') {
        pos++;
        final Map<String, dynamic> obj = <String, dynamic>{};
        skipWs();
        if (pos < len && src[pos] == '}') {
          pos++;
          return obj;
        }
        while (pos < len) {
          skipWs();
          if (pos >= len || src[pos] != '"') break;
          final String key = parseString();
          skipWs();
          if (pos < len && src[pos] == ':') pos++;
          final dynamic val = parseValue();
          obj[key] = val;
          skipWs();
          if (pos < len && src[pos] == ',') {
            pos++;
            continue;
          }
          if (pos < len && src[pos] == '}') {
            pos++;
            break;
          }
          break;
        }
        return obj;
      }
      if (src.startsWith('true', pos)) {
        pos += 4;
        return true;
      }
      if (src.startsWith('false', pos)) {
        pos += 5;
        return false;
      }
      if (src.startsWith('null', pos)) {
        pos += 4;
        return null;
      }
      final int start = pos;
      while (pos < len && RegExp(r'[-+0-9eE\.]').hasMatch(src[pos])) {
        pos++;
      }
      final String numStr = src.substring(start, pos);
      return numStr.contains('.') || numStr.contains('e') || numStr.contains('E')
          ? (double.tryParse(numStr) ?? numStr)
          : (int.tryParse(numStr) ?? double.tryParse(numStr) ?? numStr);
    }

    return parseValue();
  }
}

// ============================================================
// قارئ XML عام (أي ملف XML يحتوي على عناصر بنود متكررة)
// ============================================================

class _GenericXmlReader {
  static List<BoqRawSheet> readWorkbook(String xmlText) {
    final _XmlNode root = _XmlParser.parse(xmlText);
    _XmlNode container = root;
    if (root.children.length == 1) {
      container = root.children.first;
    }
    if (container.children.isEmpty) return const <BoqRawSheet>[];

    final String firstTag = container.children.first.localName;
    final List<_XmlNode> records = container.children
        .where((_XmlNode c) => c.localName == firstTag)
        .toList();
    if (records.isEmpty) return const <BoqRawSheet>[];

    final Set<String> colOrder = <String>{};
    for (final _XmlNode rec in records) {
      if (rec.children.isEmpty) {
        colOrder.add('اسم البند');
      } else {
        for (final _XmlNode field in rec.children) {
          colOrder.add(field.localName);
        }
      }
    }
    final List<String> headers = colOrder.toList();
    final List<List<String>> rows = <List<String>>[headers];

    for (final _XmlNode rec in records) {
      if (rec.children.isEmpty) {
        rows.add(<String>[rec.innerText.trim()]);
      } else {
        final Map<String, String> values = <String, String>{};
        for (final _XmlNode field in rec.children) {
          values[field.localName] = _OdsReader._collectAllText(field).trim();
        }
        rows.add(headers.map((String h) => values[h] ?? '').toList());
      }
    }

    return <BoqRawSheet>[BoqRawSheet(name: 'بيانات XML', rows: rows)];
  }
}

// ============================================================
// مستخرج نص RTF (.rtf)
// ============================================================

class _RtfTextExtractor {
  static String extractText(String rtf) {
    final StringBuffer out = StringBuffer();
    int i = 0;
    final int len = rtf.length;
    int skipGroupDepth = 0;
    int depth = 0;

    while (i < len) {
      final String ch = rtf[i];
      if (ch == '{') {
        depth++;
        if (i + 1 < len && rtf[i + 1] == r'\') {
          final String ahead = rtf.substring(
            i + 2,
            math.min(len, i + 16),
          ).toLowerCase();
          if (ahead.startsWith('fonttbl') ||
              ahead.startsWith('colortbl') ||
              ahead.startsWith('stylesheet') ||
              ahead.startsWith('info') ||
              ahead.startsWith('pict') ||
              ahead.startsWith('header') ||
              ahead.startsWith('footer') ||
              ahead.startsWith('*\\')) {
            skipGroupDepth = depth;
          }
        }
        i++;
        continue;
      }
      if (ch == '}') {
        if (skipGroupDepth > 0 && depth == skipGroupDepth) {
          skipGroupDepth = 0;
        }
        if (depth > 0) depth--;
        i++;
        continue;
      }
      if (skipGroupDepth > 0) {
        i++;
        continue;
      }
      if (ch == r'\' && i + 1 < len) {
        final String next = rtf[i + 1];
        if (next == r'\' && i + 3 < len) {
          final int? hex = int.tryParse(rtf.substring(i + 2, i + 4), radix: 16);
          if (hex != null) {
            out.write(ExcelBoqParser.decodeWindows1256(Uint8List.fromList(<int>[hex])));
          }
          i += 4;
          continue;
        }
        if (next == 'u' && i + 2 < len) {
          int j = i + 2;
          if (j < len && rtf[j] == '-') j++;
          while (j < len && RegExp(r'\d').hasMatch(rtf[j])) j++;
          final int? code = int.tryParse(rtf.substring(i + 2, j));
          if (code != null) {
            final int u = code < 0 ? code + 65536 : code;
            out.writeCharCode(u);
          }
          i = j;
          // تخطي محرف الاستبدال الاحتياطي \uN?
          if (i < len && rtf[i] == '?') i++;
          if (i + 1 < len && rtf[i] == '\\' && rtf[i + 1] == "'") i += 4;
          continue;
        }
        int j = i + 1;
        while (j < len && RegExp(r'[a-zA-Z]').hasMatch(rtf[j])) j++;
        final String word = rtf.substring(i + 1, j);
        if (j < len && rtf[j] == '-') j++;
        while (j < len && RegExp(r'\d').hasMatch(rtf[j])) j++;
        if (j < len && rtf[j] == ' ') j++;

        if (word == 'par' || word == 'line') {
          out.write('\n');
        } else if (word == 'tab') {
          out.write('\t');
        } else if (word == 'cell') {
          out.write('\t');
        } else if (word == 'row') {
          out.write('\n');
        }
        i = j;
        continue;
      }
      if (ch == '\r' || ch == '\n') {
        i++;
        continue;
      }
      out.write(ch);
      i++;
    }

    return out.toString().trim();
  }
}

// ============================================================
// مستخرج جداول ونصوص PDF خالص (Pure-Dart PDF Table Extractor)
// يدعم FlateDecode + ObjStm + ToUnicode CMap + العربية (WinAnsi/cp1256)
// ============================================================

class _PdfExtractResult {
  const _PdfExtractResult({
    required this.sheets,
    required this.plainText,
    required this.looksScannedOrEmpty,
  });

  final List<BoqRawSheet> sheets;
  final String plainText;
  final bool looksScannedOrEmpty;
}

class _PdfTextSpan {
  const _PdfTextSpan({
    required this.x,
    required this.y,
    required this.text,
  });

  final double x;
  final double y;
  final String text;
}

class _PdfReader {
  static _PdfExtractResult readWorkbook(Uint8List bytes) {
    final Map<int, String> objTexts = <int, String>{};
    final Map<int, Uint8List> streamBytes = <int, Uint8List>{};
    final int len = bytes.length;

    // 1) فهرسة كل كائنات PDF: N G obj ... endobj
    final RegExp objHeader = RegExp(r'(\d+)\s+(\d+)\s+obj\b');
    final String rawLatin = latin1.decode(bytes, allowInvalid: true);

    for (final RegExpMatch m in objHeader.allMatches(rawLatin)) {
      final int objNum = int.parse(m.group(1)!);
      final int bodyStart = m.end;
      final int endObjIdx = rawLatin.indexOf('endobj', bodyStart);
      final int bodyEnd = endObjIdx < 0 ? math.min(len, bodyStart + 200000) : endObjIdx;
      if (bodyStart >= bodyEnd) continue;

      final String dictPart = rawLatin.substring(bodyStart, bodyEnd);
      objTexts[objNum] = dictPart;

      final int streamRel = dictPart.indexOf('stream');
      if (streamRel >= 0) {
        int dataStart = bodyStart + streamRel + 6;
        if (dataStart < len && bytes[dataStart] == 0x0D) dataStart++;
        if (dataStart < len && bytes[dataStart] == 0x0A) dataStart++;

        final int endStreamIdx = rawLatin.indexOf('endstream', dataStart);
        int dataEnd = endStreamIdx < 0 ? bodyEnd : endStreamIdx;
        while (dataEnd > dataStart &&
            (bytes[dataEnd - 1] == 0x0A || bytes[dataEnd - 1] == 0x0D)) {
          dataEnd--;
        }
        if (dataEnd > dataStart && dataEnd <= len) {
          final Uint8List raw = Uint8List.sublistView(bytes, dataStart, dataEnd);
          if (dictPart.contains('/FlateDecode')) {
            try {
              streamBytes[objNum] = _InflateDecoder.decompressZlib(raw);
            } catch (_) {
              streamBytes[objNum] = raw;
            }
          } else {
            streamBytes[objNum] = Uint8List.fromList(raw);
          }
        }
      }
    }

    // 2) فك ضغط كائنات /Type /ObjStm (ملفات PDF الحديثة 1.5+)
    for (final MapEntry<int, Uint8List> e in List<MapEntry<int, Uint8List>>.from(streamBytes.entries)) {
      final String dict = objTexts[e.key] ?? '';
      if (!dict.contains('/ObjStm')) continue;
      final int nCount = _extractIntKey(dict, '/N') ?? 0;
      final int firstOffset = _extractIntKey(dict, '/First') ?? 0;
      if (nCount <= 0 || firstOffset <= 0 || firstOffset >= e.value.length) continue;
      final String hdr = latin1.decode(e.value.sublist(0, firstOffset), allowInvalid: true);
      final List<int> nums = RegExp(r'\d+')
          .allMatches(hdr)
          .map((Match x) => int.parse(x.group(0)!))
          .toList();
      for (int i = 0; i + 1 < nums.length; i += 2) {
        final int subObj = nums[i];
        final int relStart = nums[i + 1];
        final int absStart = firstOffset + relStart;
        int absEnd = e.value.length;
        if (i + 3 < nums.length) {
          absEnd = math.min(e.value.length, firstOffset + nums[i + 3]);
        }
        if (absStart >= 0 && absStart < absEnd) {
          final String content =
              latin1.decode(e.value.sublist(absStart, absEnd), allowInvalid: true);
          objTexts[subObj] = content;
        }
      }
    }

    // 3) بناء جداول ToUnicode CMap لكل خط
    final Map<int, Map<int, int>> cMapsByObj = <int, Map<int, int>>{};
    for (final MapEntry<int, String> e in objTexts.entries) {
      final String dict = e.value;
      if (!dict.contains('/ToUnicode')) continue;
      final RegExpMatch? refM = RegExp(r'/ToUnicode\s+(\d+)\s+\d+\s+R').firstMatch(dict);
      if (refM == null) continue;
      final int cmapObj = int.parse(refM.group(1)!);
      if (streamBytes.containsKey(cmapObj)) {
        final String cmapText = latin1.decode(streamBytes[cmapObj]!, allowInvalid: true);
        cMapsByObj[e.key] = _parseToUnicodeCMap(cmapText);
      }
    }

    // 4) تجميع موارد الخطوط الافتراضية + الخطوط لكل صفحة
    final Map<String, Map<int, int>> globalFonts = <String, Map<int, int>>{};
    for (final MapEntry<int, String> e in objTexts.entries) {
      final Map<int, int>? cmap = cMapsByObj[e.key];
      if (cmap == null) continue;
      final String dict = e.value;
      final RegExpMatch? nameM = RegExp(r'/BaseFont\s*/([^\s/<>\[\]]+)').firstMatch(dict);
      if (nameM != null) {
        globalFonts[nameM.group(1)!] = cmap;
      }
    }

    // 5) اكتشاف الصفحات /Type /Page (وليس /Type /Pages)
    final List<int> pageObjs = <int>[];
    for (final MapEntry<int, String> e in objTexts.entries) {
      final String dict = e.value;
      if (RegExp(r'/Type\s*/Page(?![a-zA-Z])').hasMatch(dict)) {
        pageObjs.add(e.key);
      }
    }
    pageObjs.sort();

    // 6) استخراج مقاطع النص من كل صفحة
    final List<List<_PdfTextSpan>> pagesSpans = <List<_PdfTextSpan>>[];
    final List<String> plainLines = <String>[];
    int totalReadableChars = 0;

    final List<int> targets = pageObjs.isNotEmpty
        ? pageObjs
        : streamBytes.keys.where((int id) {
            final String d = objTexts[id] ?? '';
            return !d.contains('/Font') &&
                !d.contains('/ToUnicode') &&
                !d.contains('/ObjStm') &&
                !d.contains('/Image');
          }).toList();

    for (final int pObj in targets) {
      final String pageDict = objTexts[pObj] ?? '';
      final Map<String, Map<int, int>> pageFontMaps =
          _resolvePageFontMaps(pageDict, objTexts, cMapsByObj, globalFonts);
      final List<int> contentObjIds = _resolvePageContentIds(pObj, pageDict, streamBytes);
      if (contentObjIds.isEmpty) continue;

      final List<int> combined = <int>[];
      for (final int cid in contentObjIds) {
        final Uint8List? s = streamBytes[cid];
        if (s != null) {
          combined.addAll(s);
          combined.add(0x0A);
        }
      }
      if (combined.isEmpty) continue;

      final List<_PdfTextSpan> spans =
          _extractSpansFromContentStream(Uint8List.fromList(combined), pageFontMaps);
      if (spans.isNotEmpty) {
        pagesSpans.add(spans);
        for (final _PdfTextSpan sp in spans) {
          totalReadableChars += sp.text.replaceAll(RegExp(r'\s+'), '').length;
        }
      }
    }

    // إذا لم نستخرج نصوصًا كافية من الصفحات، نحاول مسح كل التدفقات النصية المضغوطة مباشرة
    if (totalReadableChars < 10 && pageObjs.isEmpty) {
      final List<_PdfTextSpan> allSpans = <_PdfTextSpan>[];
      for (final MapEntry<int, Uint8List> e in streamBytes.entries) {
        final String d = objTexts[e.key] ?? '';
        if (d.contains('/Image') || d.contains('/Font') || d.contains('/ToUnicode')) {
          continue;
        }
        final List<_PdfTextSpan> spans =
            _extractSpansFromContentStream(e.value, globalFonts);
        allSpans.addAll(spans);
        for (final _PdfTextSpan sp in spans) {
          totalReadableChars += sp.text.replaceAll(RegExp(r'\s+'), '').length;
        }
      }
      if (allSpans.isNotEmpty) pagesSpans.add(allSpans);
    }

    if (totalReadableChars < 8 || pagesSpans.isEmpty) {
      return const _PdfExtractResult(
        sheets: <BoqRawSheet>[],
        plainText: '',
        looksScannedOrEmpty: true,
      );
    }

    // 7) تحويل مقاطع كل صفحة إلى جدول بنود ذكي (يدعم جداول الكميات العربية RTL والإنجليزية LTR)
    final List<List<String>> mergedTable = <List<String>>[];
    bool headerAdded = false;
    final List<List<String>> fallbackPagesRows = <List<String>>[];

    for (int p = 0; p < pagesSpans.length; p++) {
      final List<_PdfTextSpan> spans = pagesSpans[p];
      final List<_PdfTextSpan> filtered = spans
          .where((_PdfTextSpan s) => s.text.trim().isNotEmpty)
          .toList();
      if (filtered.isEmpty) continue;

      final List<List<_PdfTextSpan>> yLines = _clusterByY(filtered, tolerance: 2.8);
      for (final List<_PdfTextSpan> line in yLines) {
        line.sort((_PdfTextSpan a, _PdfTextSpan b) => a.x.compareTo(b.x));
        final String textLine = line.map((_PdfTextSpan s) => s.text).join(' ').trim();
        if (textLine.isNotEmpty) plainLines.add(textLine);
      }

      final List<List<String>> pageTable = _extractBoqTableFromPdfPage(yLines);
      if (pageTable.isNotEmpty) {
        for (int r = 0; r < pageTable.length; r++) {
          if (r == 0 && headerAdded && _looksLikePdfHeaderRow(pageTable[r])) {
            continue;
          }
          if (r == 0) headerAdded = true;
          mergedTable.add(pageTable[r]);
        }
      } else {
        fallbackPagesRows.addAll(_buildFallbackRowsFromPdfLines(yLines));
      }
    }

    final List<List<String>> finalRows =
        mergedTable.isNotEmpty ? mergedTable : fallbackPagesRows;
    final List<BoqRawSheet> sheets = finalRows.isNotEmpty
        ? <BoqRawSheet>[BoqRawSheet(name: 'ملف PDF', rows: finalRows)]
        : const <BoqRawSheet>[];

    return _PdfExtractResult(
      sheets: sheets,
      plainText: plainLines.join('\n'),
      looksScannedOrEmpty: sheets.isEmpty,
    );
  }

  static int? _extractIntKey(String dict, String key) {
    final RegExpMatch? m = RegExp('${RegExp.escape(key)}\s+(\d+)').firstMatch(dict);
    return m != null ? int.tryParse(m.group(1)!) : null;
  }

  static Map<int, int> _parseToUnicodeCMap(String cmap) {
    final Map<int, int> map = <int, int>{};

    // beginbfchar: <0001> <0627>
    final RegExp bfCharRe = RegExp(r'beginbfchar([\s\S]*?)endbfchar');
    for (final RegExpMatch block in bfCharRe.allMatches(cmap)) {
      final RegExp pairRe = RegExp(r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>');
      for (final RegExpMatch pm in pairRe.allMatches(block.group(1) ?? '')) {
        final int? src = int.tryParse(pm.group(1)!, radix: 16);
        final int dst = _hexToCodePoint(pm.group(2)!);
        if (src != null && dst > 0) map[src] = dst;
      }
    }

    // beginbfrange: <0001> <0005> <0627> أو <0001> <0005> [<0627> <0628> ...]
    final RegExp bfRangeRe = RegExp(r'beginbfrange([\s\S]*?)endbfrange');
    for (final RegExpMatch block in bfRangeRe.allMatches(cmap)) {
      final String body = block.group(1) ?? '';
      int i = 0;
      while (i < body.length) {
        final int lt1 = body.indexOf('<', i);
        if (lt1 < 0) break;
        final int gt1 = body.indexOf('>', lt1);
        if (gt1 < 0) break;
        final int lt2 = body.indexOf('<', gt1 + 1);
        if (lt2 < 0) break;
        final int gt2 = body.indexOf('>', lt2);
        if (gt2 < 0) break;
        final int startCode = int.tryParse(body.substring(lt1 + 1, gt1).trim(), radix: 16) ?? -1;
        final int endCode = int.tryParse(body.substring(lt2 + 1, gt2).trim(), radix: 16) ?? -1;
        if (startCode < 0 || endCode < startCode || endCode - startCode > 4096) {
          i = gt2 + 1;
          continue;
        }

        int nextPos = gt2 + 1;
        while (nextPos < body.length && RegExp(r'\s').hasMatch(body[nextPos])) {
          nextPos++;
        }
        if (nextPos < body.length && body[nextPos] == '[') {
          final int rb = body.indexOf(']', nextPos + 1);
          if (rb > nextPos) {
            final String arrStr = body.substring(nextPos + 1, rb);
            final List<int> vals = RegExp(r'<([0-9A-Fa-f]+)>')
                .allMatches(arrStr)
                .map((Match m) => _hexToCodePoint(m.group(1)!))
                .toList();
            for (int k = 0; k < vals.length && startCode + k <= endCode; k++) {
              if (vals[k] > 0) map[startCode + k] = vals[k];
            }
            i = rb + 1;
            continue;
          }
        } else if (nextPos < body.length && body[nextPos] == '<') {
          final int gt3 = body.indexOf('>', nextPos + 1);
          if (gt3 > nextPos) {
            final int baseDst = _hexToCodePoint(body.substring(nextPos + 1, gt3).trim());
            for (int c = startCode; c <= endCode; c++) {
              if (baseDst + (c - startCode) > 0) {
                map[c] = baseDst + (c - startCode);
              }
            }
            i = gt3 + 1;
            continue;
          }
        }
        i = gt2 + 1;
      }
    }

    return map;
  }

  static int _hexToCodePoint(String hex) {
    String clean = hex.trim();
    if (clean.length == 0) return 0;
    if (clean.length >= 4 && clean.length.isEven) {
      // UTF-16BE code unit (نتعامل مع النطاق الأساسي BMP وهو الشائع في العربية)
      final int? v = int.tryParse(clean.substring(clean.length - 4), radix: 16);
      return v ?? 0;
    }
    return int.tryParse(clean, radix: 16) ?? 0;
  }

  static Map<String, Map<int, int>> _resolvePageFontMaps(
    String pageDict,
    Map<int, String> objTexts,
    Map<int, Map<int, int>> cMapsByObj,
    Map<String, Map<int, int>> globalFonts,
  ) {
    final Map<String, Map<int, int>> maps = <String, Map<int, int>>{};

    String? resourcesDict = pageDict;
    final RegExpMatch? resRef = RegExp(r'/Resources\s+(\d+)\s+\d+\s+R').firstMatch(pageDict);
    if (resRef != null) {
      resourcesDict = objTexts[int.parse(resRef.group(1)!)] ?? pageDict;
    }

    String? fontDict = resourcesDict;
    if (resourcesDict != null) {
      final RegExpMatch? fontRef = RegExp(r'/Font\s+(\d+)\s+\d+\s+R').firstMatch(resourcesDict);
      if (fontRef != null) {
        fontDict = objTexts[int.parse(fontRef.group(1)!)];
      }
    }

    if (fontDict != null) {
      final RegExp entryRe = RegExp(r'/(F\d+|TT\d+|C\d+|T\d+|Font\d+)\s+(\d+)\s+\d+\s+R');
      for (final RegExpMatch m in entryRe.allMatches(fontDict)) {
        final String fontAlias = m.group(1)!;
        final int fontObj = int.parse(m.group(2)!);
        Map<int, int>? cmap = cMapsByObj[fontObj];
        if (cmap == null) {
          final String fDict = objTexts[fontObj] ?? '';
          final RegExpMatch? nm = RegExp(r'/BaseFont\s*/([^\s/<>\[\]]+)').firstMatch(fDict);
          if (nm != null) cmap = globalFonts[nm.group(1)!];
        }
        if (cmap != null) {
          maps['/$fontAlias'] = cmap;
        }
      }
    }

    // ربط احتياطي لأي خطوط تمتلك CMap
    if (maps.isEmpty && globalFonts.isNotEmpty) {
      int idx = 1;
      for (final Map<int, int> cm in globalFonts.values) {
        maps['/F$idx'] = cm;
        idx++;
      }
    }

    return maps;
  }

  static List<int> _resolvePageContentIds(
    int pageObj,
    String pageDict,
    Map<int, Uint8List> streamBytes,
  ) {
    final List<int> ids = <int>[];
    final RegExpMatch? singleRef = RegExp(r'/Contents\s+(\d+)\s+\d+\s+R').firstMatch(pageDict);
    if (singleRef != null) {
      ids.add(int.parse(singleRef.group(1)!));
      return ids;
    }
    final RegExpMatch? arrRef = RegExp(r'/Contents\s*\[([^\]]+)\]').firstMatch(pageDict);
    if (arrRef != null) {
      for (final RegExpMatch m in RegExp(r'(\d+)\s+\d+\s+R').allMatches(arrRef.group(1)!)) {
        ids.add(int.parse(m.group(1)!));
      }
    } else if (streamBytes.containsKey(pageObj)) {
      ids.add(pageObj);
    }
    return ids;
  }

  static List<_PdfTextSpan> _extractSpansFromContentStream(
    Uint8List contentBytes,
    Map<String, Map<int, int>> fontMaps,
  ) {
    final String src = latin1.decode(contentBytes, allowInvalid: true);
    final List<_PdfTextSpan> spans = <_PdfTextSpan>[];
    final int len = src.length;

    String currentFont = '';
    Map<int, int>? activeCMap;
    double tx = 0;
    double ty = 0;
    double lineX = 0;
    double lineY = 0;
    double fontSize = 10;
    double leading = 12;
    bool inText = false;
    bool hasHexCMap = false;

    final List<String> stack = <String>[];

    String decodePdfToken(String rawToken, bool isHex) {
      if (rawToken.isEmpty) return '';
      final Map<int, int>? cmap = activeCMap ??
          (fontMaps.length == 1 ? fontMaps.values.first : null);

      if (isHex) {
        final String hex = rawToken.replaceAll(RegExp(r'\s+'), '');
        if (hex.isEmpty) return '';
        if (cmap != null && cmap.isNotEmpty) {
          // تجربة 2 بايت (UTF-16/CID) ثم 1 بايت
          final StringBuffer out2 = StringBuffer();
          bool anyMapped2 = false;
          for (int i = 0; i + 3 < hex.length || (i + 2 == hex.length); ) {
            final int step = (cmap.keys.any((int k) => k > 255) && i + 4 <= hex.length) ? 4 : 2;
            final int? code = int.tryParse(hex.substring(i, i + step), radix: 16);
            if (code != null && cmap.containsKey(code)) {
              out2.writeCharCode(cmap[code]!);
              anyMapped2 = true;
            } else if (code != null) {
              out2.writeCharCode(code);
            }
            i += step;
          }
          if (anyMapped2 || hasHexCMap) return out2.toString();
          return out2.toString();
        }
        final StringBuffer out = StringBuffer();
        for (int i = 0; i + 1 < hex.length; i += 2) {
          final int? b = int.tryParse(hex.substring(i, i + 2), radix: 16);
          if (b != null) {
            out.write(_decodePdfByte(b));
          }
        }
        return out.toString();
      } else {
        final List<int> bytesOut = <int>[];
        for (int i = 0; i < rawToken.length; i++) {
          final int c = rawToken.codeUnitAt(i);
          if (c == 0x5C && i + 1 < rawToken.length) {
            final String esc = rawToken[++i];
            switch (esc) {
              case 'n':
                bytesOut.add(0x0A);
                break;
              case 'r':
                bytesOut.add(0x0D);
                break;
              case 't':
                bytesOut.add(0x09);
                break;
              case '(':
                bytesOut.add(0x28);
                break;
              case ')':
                bytesOut.add(0x29);
                break;
              case r'\':
                bytesOut.add(0x5C);
                break;
              default:
                if (esc.codeUnitAt(0) >= 0x30 && esc.codeUnitAt(0) <= 0x37) {
                  int oct = esc.codeUnitAt(0) - 0x30;
                  for (int k = 0; k < 2 && i + 1 < rawToken.length; k++) {
                    final int nxt = rawToken.codeUnitAt(i + 1);
                    if (nxt >= 0x30 && nxt <= 0x37) {
                      oct = oct * 8 + (nxt - 0x30);
                      i++;
                    } else {
                      break;
                    }
                  }
                  bytesOut.add(oct & 0xFF);
                } else {
                  bytesOut.add(esc.codeUnitAt(0) & 0xFF);
                }
            }
          } else {
            bytesOut.add(c & 0xFF);
          }
        }
        if (cmap != null && cmap.isNotEmpty && cmap.keys.any((int k) => k > 255)) {
          final StringBuffer out = StringBuffer();
          for (int i = 0; i + 1 < bytesOut.length; i += 2) {
            final int code = (bytesOut[i] << 8) | bytesOut[i + 1];
            out.writeCharCode(cmap[code] ?? code);
          }
          return out.toString();
        }
        final StringBuffer out = StringBuffer();
        for (final int b in bytesOut) {
          if (cmap != null && cmap.containsKey(b)) {
            out.writeCharCode(cmap[b]!);
          } else {
            out.write(_decodePdfByte(b));
          }
        }
        return out.toString();
      }
    }

    void pushText(String decoded) {
      final String cleaned = _fixVisualArabic(decoded);
      if (cleaned.trim().isNotEmpty) {
        spans.add(_PdfTextSpan(x: tx, y: ty, text: cleaned));
        tx += cleaned.length * fontSize * 0.48;
      }
    }

    bool anyMultiByteCMap = fontMaps.values.any((Map<int, int> m) => m.keys.any((int k) => k > 255));
    hasHexCMap = anyMultiByteCMap;

    int i = 0;
    while (i < len) {
      final int c = src.codeUnitAt(i);
      if (c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D || c == 0x0C) {
        i++;
        continue;
      }
      if (c == 0x25) {
        // تعليق % حتى نهاية السطر
        while (i < len && src.codeUnitAt(i) != 0x0A && src.codeUnitAt(i) != 0x0D) {
          i++;
        }
        continue;
      }
      if (c == 0x28) {
        // سلسلة نصية (...)
        i++;
        final int start = i;
        int depth = 1;
        while (i < len && depth > 0) {
          if (src.codeUnitAt(i) == 0x5C && i + 1 < len) {
            i += 2;
            continue;
          }
          if (src.codeUnitAt(i) == 0x28) depth++;
          if (src.codeUnitAt(i) == 0x29) depth--;
          if (depth > 0) i++;
        }
        final String str = src.substring(start, math.min(i, len));
        if (i < len) i++;
        stack.add('STR:$str');
        continue;
      }
      if (c == 0x3C) {
        if (i + 1 < len && src.codeUnitAt(i + 1) == 0x3C) {
          // قاموس << ... >> — نتجاوزه بأمان
          i += 2;
          continue;
        }
        // سلسلة ست عشرية <...>
        final int start = i + 1;
        final int gt = src.indexOf('>', start);
        if (gt < 0) break;
        final String hex = src.substring(start, gt);
        i = gt + 1;
        stack.add('HEX:$hex');
        continue;
      }
      if (c == 0x3E && i + 1 < len && src.codeUnitAt(i + 1) == 0x3E) {
        i += 2;
        continue;
      }
      if (c == 0x5B) {
        // مصفوفة TJ: [(str) -120 (str)] TJ
        i++;
        final StringBuffer tjDecoded = StringBuffer();
        while (i < len && src.codeUnitAt(i) != 0x5D) {
          final int ch = src.codeUnitAt(i);
          if (ch == 0x20 || ch == 0x09 || ch == 0x0A || ch == 0x0D) {
            i++;
            continue;
          }
          if (ch == 0x28) {
            i++;
            final int st = i;
            int d = 1;
            while (i < len && d > 0) {
              if (src.codeUnitAt(i) == 0x5C && i + 1 < len) {
                i += 2;
                continue;
              }
              if (src.codeUnitAt(i) == 0x28) d++;
              if (src.codeUnitAt(i) == 0x29) d--;
              if (d > 0) i++;
            }
            tjDecoded.write(decodePdfToken(src.substring(st, math.min(i, len)), false));
            if (i < len) i++;
          } else if (ch == 0x3C) {
            final int st = i + 1;
            final int gt = src.indexOf('>', st);
            if (gt < 0) break;
            tjDecoded.write(decodePdfToken(src.substring(st, gt), true));
            i = gt + 1;
          } else {
            final int st = i;
            while (i < len &&
                src.codeUnitAt(i) != 0x20 &&
                src.codeUnitAt(i) != 0x0A &&
                src.codeUnitAt(i) != 0x0D &&
                src.codeUnitAt(i) != 0x28 &&
                src.codeUnitAt(i) != 0x3C &&
                src.codeUnitAt(i) != 0x5D) {
              i++;
            }
            final double? kern = double.tryParse(src.substring(st, i));
            if (kern != null && kern < -150) {
              tjDecoded.write(' ');
            }
          }
        }
        if (i < len) i++; // skip ']'
        stack.add('TJARR:${tjDecoded.toString()}');
        continue;
      }
      if (c == 0x2F) {
        // اسم /Name
        final int st = i;
        i++;
        while (i < len && !RegExp(r'[\s/<>\[\]\(\)]').hasMatch(src[i])) {
          i++;
        }
        stack.add(src.substring(st, i));
        continue;
      }

      // رمز / رقم / معامل
      final int st = i;
      while (i < len && !RegExp(r'[\s<>\[\]\(\)/]').hasMatch(src[i])) {
        i++;
      }
      final String tok = src.substring(st, i);
      if (tok.isEmpty) {
        i++;
        continue;
      }

      switch (tok) {
        case 'BT':
          inText = true;
          tx = 0;
          ty = 0;
          lineX = 0;
          lineY = 0;
          stack.clear();
          break;
        case 'ET':
          inText = false;
          stack.clear();
          break;
        case 'Tf':
          if (stack.length >= 2) {
            currentFont = stack[stack.length - 2];
            fontSize = double.tryParse(stack.last) ?? fontSize;
            activeCMap = fontMaps[currentFont];
            if (activeCMap == null && fontMaps.isNotEmpty) {
              // مطابقة مرنة للأسماء مثل /F1 أو /TT1
              for (final MapEntry<String, Map<int, int>> fe in fontMaps.entries) {
                if (currentFont.toUpperCase().contains(fe.key.toUpperCase().replaceAll('/', ''))) {
                  activeCMap = fe.value;
                  break;
                }
              }
              activeCMap ??= fontMaps.values.first;
            }
          }
          stack.clear();
          break;
        case 'TL':
          if (stack.isNotEmpty) leading = double.tryParse(stack.last) ?? leading;
          stack.clear();
          break;
        case 'Tm':
          if (stack.length >= 6) {
            final double? x = double.tryParse(stack[stack.length - 2]);
            final double? y = double.tryParse(stack[stack.length - 1]);
            if (x != null && y != null) {
              tx = x;
              ty = y;
              lineX = x;
              lineY = y;
            }
          }
          stack.clear();
          break;
        case 'Td':
          if (stack.length >= 2) {
            final double? dx = double.tryParse(stack[stack.length - 2]);
            final double? dy = double.tryParse(stack[stack.length - 1]);
            if (dx != null && dy != null) {
              lineX += dx;
              lineY += dy;
              tx = lineX;
              ty = lineY;
            }
          }
          stack.clear();
          break;
        case 'TD':
          if (stack.length >= 2) {
            final double? dx = double.tryParse(stack[stack.length - 2]);
            final double? dy = double.tryParse(stack[stack.length - 1]);
            if (dx != null && dy != null) {
              leading = -dy;
              lineX += dx;
              lineY += dy;
              tx = lineX;
              ty = lineY;
            }
          }
          stack.clear();
          break;
        case 'T*':
          lineY -= leading;
          tx = lineX;
          ty = lineY;
          stack.clear();
          break;
        case 'Tj':
          if (inText && stack.isNotEmpty) {
            final String top = stack.last;
            if (top.startsWith('STR:')) {
              pushText(decodePdfToken(top.substring(4), false));
            } else if (top.startsWith('HEX:')) {
              pushText(decodePdfToken(top.substring(4), true));
            }
          }
          stack.clear();
          break;
        case 'TJ':
          if (inText && stack.isNotEmpty && stack.last.startsWith('TJARR:')) {
            pushText(stack.last.substring(6));
          }
          stack.clear();
          break;
        case '\'':
          lineY -= leading;
          tx = lineX;
          ty = lineY;
          if (inText && stack.isNotEmpty) {
            final String top = stack.last;
            if (top.startsWith('STR:')) {
              pushText(decodePdfToken(top.substring(4), false));
            } else if (top.startsWith('HEX:')) {
              pushText(decodePdfToken(top.substring(4), true));
            }
          }
          stack.clear();
          break;
        case '"':
          lineY -= leading;
          tx = lineX;
          ty = lineY;
          if (inText && stack.isNotEmpty) {
            final String top = stack.last;
            if (top.startsWith('STR:')) {
              pushText(decodePdfToken(top.substring(4), false));
            } else if (top.startsWith('HEX:')) {
              pushText(decodePdfToken(top.substring(4), true));
            }
          }
          stack.clear();
          break;
        default:
          if (stack.length > 16) stack.removeAt(0);
          stack.add(tok);
      }
    }

    return spans;
  }

  static String _decodePdfByte(int b) {
    if (b >= 0x20 && b <= 0x7E) return String.fromCharCode(b);
    if (b >= 0xA0) return ExcelBoqParser._cp1256Map[b - 0x80];
    return '';
  }

  /// إصلاح اتجاه النص العربي المرئي (Visual RTL) في ملفات PDF الناتجة عن Excel/Word مع الحفاظ على الأرقام واللاتينية.
  static String _fixVisualArabic(String input) {
    if (input.isEmpty) return '';
    bool hasArabic = false;
    for (int i = 0; i < input.length; i++) {
      final int c = input.codeUnitAt(i);
      if (c >= 0x0600 && c <= 0x06FF) {
        hasArabic = true;
        break;
      }
    }
    if (!hasArabic) return input;

    // تقسيم إلى مقاطع عربية وغير عربية مع قلب ترتيب المقاطع وعكس الحروف العربية فقط وإبقاء الأرقام واللاتينية بترتيبها الصحيح
    final List<String> runs = <String>[];
    final List<bool> isArabicRun = <bool>[];
    int i = 0;
    while (i < input.length) {
      final int c = input.codeUnitAt(i);
      final bool ar = (c >= 0x0600 && c <= 0x06FF) ||
          c == 0x0020 ||
          c == 0x0640;
      if (ar && c == 0x0020 && i + 1 < input.length) {
        final int nxt = input.codeUnitAt(i + 1);
        final bool nxtAr = (nxt >= 0x0600 && nxt <= 0x06FF);
        if (!nxtAr) {
          final int st = i;
          while (i < input.length) {
            final int cc = input.codeUnitAt(i);
            final bool ccAr = (cc >= 0x0600 && cc <= 0x06FF) || cc == 0x0640;
            if (ccAr) break;
            i++;
          }
          runs.add(input.substring(st, i));
          isArabicRun.add(false);
          continue;
        }
      }
      final int st = i;
      if ((c >= 0x0600 && c <= 0x06FF) || c == 0x0640) {
        while (i < input.length) {
          final int cc = input.codeUnitAt(i);
          final bool isArLetter = (cc >= 0x0600 && cc <= 0x06FF) || cc == 0x0640;
          final bool isSpaceBetweenAr = cc == 0x0020 &&
              i + 1 < input.length &&
              (input.codeUnitAt(i + 1) >= 0x0600 && input.codeUnitAt(i + 1) <= 0x06FF);
          if (!isArLetter && !isSpaceBetweenAr) break;
          i++;
        }
        runs.add(input.substring(st, i));
        isArabicRun.add(true);
      } else {
        while (i < input.length) {
          final int cc = input.codeUnitAt(i);
          final bool isArLetter = (cc >= 0x0600 && cc <= 0x06FF) || cc == 0x0640;
          if (isArLetter) break;
          i++;
        }
        runs.add(input.substring(st, i));
        isArabicRun.add(false);
      }
    }

    // في PDF العربي المرئي تكون الجملة معكوسة ككل؛ نقلب ترتيب المقاطع ونقلب حروف كل مقطع عربي فقط
    final StringBuffer out = StringBuffer();
    for (int k = runs.length - 1; k >= 0; k--) {
      if (isArabicRun[k]) {
        final List<int> units = runs[k].runes.toList().reversed.toList();
        out.write(String.fromCharCodes(units));
      } else {
        out.write(runs[k]);
      }
    }
    return out.toString().trim();
  }

  static List<List<_PdfTextSpan>> _clusterByY(
    List<_PdfTextSpan> spans, {
    double tolerance = 3.0,
  }) {
    final List<_PdfTextSpan> sorted = List<_PdfTextSpan>.from(spans)
      ..sort((_PdfTextSpan a, _PdfTextSpan b) {
        final int cy = b.y.compareTo(a.y);
        return cy != 0 ? cy : a.x.compareTo(b.x);
      });

    final List<List<_PdfTextSpan>> lines = <List<_PdfTextSpan>>[];
    for (final _PdfTextSpan sp in sorted) {
      if (lines.isEmpty) {
        lines.add(<_PdfTextSpan>[sp]);
        continue;
      }
      final double avgY =
          lines.last.fold<double>(0, (double s, _PdfTextSpan e) => s + e.y) /
              lines.last.length;
      if ((sp.y - avgY).abs() <= tolerance) {
        lines.last.add(sp);
      } else {
        lines.add(<_PdfTextSpan>[sp]);
      }
    }
    return lines;
  }

  static bool _looksLikePdfHeaderRow(List<String> row) {
    int hits = 0;
    bool hasName = false;
    for (final String c in row) {
      final String h = ExcelBoqParser.normalizeArabic(c);
      if (h.isEmpty) continue;
      if (ExcelBoqParser._isNameHeader(h)) {
        hasName = true;
        hits++;
      } else if (ExcelBoqParser._isUnitHeader(h) ||
          ExcelBoqParser._isQuantityHeader(h) ||
          ExcelBoqParser._isPriceHeader(h) ||
          ExcelBoqParser._isTotalHeader(h) ||
          ExcelBoqParser._isCodeHeader(h)) {
        hits++;
      }
    }
    return hasName && hits >= 3;
  }

  /// استخراج جدول كميات من صفحة PDF باتجاه RTL أو LTR اعتمادًا على مواقع أعمدة صف العناوين.
  static List<List<String>> _extractBoqTableFromPdfPage(
    List<List<_PdfTextSpan>> yLines,
  ) {
    int headerLineIdx = -1;
    double headerY = -1;
    final Map<String, double> headerCenters = <String, double>{};
    List<String> detectedHeaders = <String>[];

    for (int li = 0; li < yLines.length; li++) {
      final List<_PdfTextSpan> line = yLines[li];
      final Map<String, double> centers = <String, double>{};
      final List<String> labels = <String>[];

      for (final _PdfTextSpan sp in line) {
        final String norm = ExcelBoqParser.normalizeArabic(sp.text);
        if (norm.isEmpty) continue;
        final double cx = sp.x + sp.text.length * 2.4;
        if (ExcelBoqParser._isCodeHeader(norm) && !centers.containsKey('code')) {
          centers['code'] = cx;
          labels.add('م');
        } else if (ExcelBoqParser._isNameHeader(norm) && !centers.containsKey('name')) {
          centers['name'] = cx;
          labels.add('اسم البند / بيان الأعمال');
        } else if (ExcelBoqParser._isUnitHeader(norm) && !centers.containsKey('unit')) {
          centers['unit'] = cx;
          labels.add('الوحدة');
        } else if (ExcelBoqParser._isQuantityHeader(norm) && !centers.containsKey('qty')) {
          centers['qty'] = cx;
          labels.add('الكمية');
        } else if (ExcelBoqParser._isPriceHeader(norm) && !centers.containsKey('price')) {
          centers['price'] = cx;
          labels.add('سعر الوحدة');
        } else if (ExcelBoqParser._isTotalHeader(norm) && !centers.containsKey('total')) {
          centers['total'] = cx;
          labels.add('الإجمالي');
        }
      }

      if (centers.containsKey('name') && centers.length >= 3) {
        headerLineIdx = li;
        headerY = line.first.y;
        headerCenters.clear();
        headerCenters.addAll(centers);
        detectedHeaders = labels;
        break;
      }
    }

    if (headerLineIdx < 0) return const <List<String>>[];

    // ترتيب الأعمدة بصريًا من اليمين لليسار (الأعلى x إلى الأقل x) إن كان عمود الاسم يمين عمود الوحدة (RTL)
    final bool isRtl = (headerCenters['code'] ?? headerCenters['name']!) >=
        (headerCenters['unit'] ?? headerCenters['qty'] ?? 0);
    final List<String> orderedKeys = headerCenters.keys.toList()
      ..sort((String a, String b) => isRtl
          ? headerCenters[b]!.compareTo(headerCenters[a]!)
          : headerCenters[a]!.compareTo(headerCenters[b]!));

    final List<String> headerRow = orderedKeys.map((String k) {
      switch (k) {
        case 'code':
          return 'م';
        case 'name':
          return 'اسم البند / بيان الأعمال';
        case 'unit':
          return 'الوحدة';
        case 'qty':
          return 'الكمية';
        case 'price':
          return 'سعر الوحدة';
        case 'total':
          return 'الإجمالي';
        default:
          return detectedHeaders.isNotEmpty ? detectedHeaders.first : 'البند';
      }
    }).toList();

    // بناء حدود أفقية غير متناظرة لكل عمود حول مراكز العناوين
    final Map<String, double> xMin = <String, double>{};
    final Map<String, double> xMax = <String, double>{};
    for (int idx = 0; idx < orderedKeys.length; idx++) {
      final String key = orderedKeys[idx];
      final double cx = headerCenters[key]!;
      final double? leftKeyCenter =
          idx + 1 < orderedKeys.length ? headerCenters[orderedKeys[idx + 1]] : null;
      final double? rightKeyCenter =
          idx > 0 ? headerCenters[orderedKeys[idx - 1]] : null;

      if (key == 'code') {
        xMin[key] = cx - 24;
        xMax[key] = cx + 55;
      } else if (key == 'name' && isRtl && leftKeyCenter != null) {
        xMin[key] = leftKeyCenter + 22;
        xMax[key] = (rightKeyCenter != null) ? rightKeyCenter - 20 : cx + 120;
      } else if (key == 'name' && !isRtl && rightKeyCenter != null) {
        xMin[key] = (leftKeyCenter != null) ? leftKeyCenter + 20 : cx - 60;
        xMax[key] = rightKeyCenter - 18;
      } else if (key == 'unit') {
        // عمود الوحدة ضيق جدًا (م3 / م2 / عدد / طن)؛ نمنع تسرب نص البيان إليه
        xMin[key] = math.max(cx - 34, leftKeyCenter != null ? (leftKeyCenter + cx) / 2 : cx - 34);
        xMax[key] = math.min(cx + 34, rightKeyCenter != null ? (rightKeyCenter + cx) / 2 : cx + 34);
      } else {
        xMin[key] = leftKeyCenter != null ? (leftKeyCenter + cx) / 2 : cx - 30;
        xMax[key] = rightKeyCenter != null ? (rightKeyCenter + cx) / 2 : cx + 30;
      }
      if (xMin[key]! >= xMax[key]!) {
        xMin[key] = cx - 28;
        xMax[key] = cx + 28;
      }
    }

    final RegExp numRe = RegExp(r'^[\d,\.]+$');
    final RegExp codeRe = RegExp(r'^\d{1,3}$');

    String? classifySpan(_PdfTextSpan sp) {
      final double cx = sp.x + sp.text.length * 2.2;
      if (isRtl &&
          orderedKeys.contains('name') &&
          orderedKeys.contains('unit') &&
          cx > headerCenters['unit']! + 28 &&
          cx < headerCenters['code']! - 20 &&
          sp.text.length > 4 &&
          !numRe.hasMatch(sp.text.trim())) {
        return 'name';
      }
      String? bestKey;
      double bestDist = 1e9;
      for (final String key in orderedKeys) {
        final double lo = xMin[key]!;
        final double hi = xMax[key]!;
        if (cx >= lo && cx <= hi) {
          final double d = (cx - headerCenters[key]!).abs();
          if (d < bestDist) {
            bestDist = d;
            bestKey = key;
          }
        }
      }
      return bestKey;
    }

    // تجميع المقاطع أسفل صف العنوان إلى أعمدة
    final List<_PdfTextSpan> bodySpans = <_PdfTextSpan>[];
    for (int li = 0; li < yLines.length; li++) {
      if (yLines[li].first.y >= headerY - 1.5) continue;
      for (final _PdfTextSpan sp in yLines[li]) {
        if (sp.y < 15) continue;
        final String norm = ExcelBoqParser.normalizeArabic(sp.text);
        if (norm.isEmpty) continue;
        if (norm.contains('الجمهورية اليمنية') ||
            norm.contains('جدول الكميات والتكلفة') ||
            norm.startsWith('صفحه') ||
            norm.startsWith('صفحة') ||
            norm == 'الاشغال' ||
            norm == 'م' ||
            norm == 'الوحده' ||
            norm == 'الكميه' ||
            norm == 'سعر الوحده' ||
            norm == 'الاجمالي') {
          continue;
        }
        bodySpans.add(sp);
      }
    }

    // تجميع المقاطع حسب السطر أولًا لاكتشاف صفوف البنود (صفوف فيها كمية/سعر/إجمالي أو وحدة + رقم)
    final List<List<_PdfTextSpan>> bodyLines = _clusterByY(bodySpans, tolerance: 3.2);
    final List<Map<String, String>> parsedRows = <Map<String, String>>[];
    final List<double> rowYs = <double>[];
    final List<Map<String, String>> orphanBlocks = <Map<String, String>>[];
    final List<double> orphanYs = <double>[];

    for (final List<_PdfTextSpan> line in bodyLines) {
      final double lineY = line.first.y;
      final Map<String, List<String>> cols = <String, List<String>>{};
      for (final _PdfTextSpan sp in line) {
        String? k = classifySpan(sp);
        if (k == null) continue;
        final String t = sp.text.trim();
        if (k == 'code' && !codeRe.hasMatch(t)) {
          // نص طويل قرب الحافة اليمنى لعمود البيان لا ينتمي لعمود الكود
          if (orderedKeys.contains('name')) {
            k = 'name';
          } else {
            continue;
          }
        }
        cols.putIfAbsent(k, () => <String>[]).add(t);
      }

      final String codeVal = (cols['code'] ?? const <String>[]).join(' ').trim();
      final String nameVal = (cols['name'] ?? const <String>[]).join(' ').trim();
      final String unitVal = (cols['unit'] ?? const <String>[]).join(' ').trim();
      final String qtyVal = (cols['qty'] ?? const <String>[]).join(' ').trim();
      final String priceVal = (cols['price'] ?? const <String>[]).join(' ').trim();
      final String totalVal = (cols['total'] ?? const <String>[]).join(' ').trim();

      // صف بيانات حقيقي يحتوي على رقم كمية/سعر/إجمالي (وليس مجرد رقم كود في سطر منفصل)
      final bool hasNumQty = numRe.hasMatch(qtyVal);
      final bool hasNumPrice = numRe.hasMatch(priceVal);
      final bool hasNumTotal = numRe.hasMatch(totalVal);
      final bool isNumericDataLine =
          (hasNumQty && (hasNumPrice || hasNumTotal || unitVal.isNotEmpty)) ||
          (hasNumPrice && hasNumTotal);

      if (isNumericDataLine) {
        final StringBuffer fullName = StringBuffer();
        if (nameVal.isNotEmpty) fullName.write(nameVal);
        String mergedCode = codeVal;

        // دمج أسطر الوصف والكود الملتفة فوق هذا السطر (ضمن 16 نقطة)
        for (int k = orphanBlocks.length - 1; k >= 0; k--) {
          final double dy = (orphanYs[k] - lineY).abs();
          if (dy <= 16) {
            final String oCode = orphanBlocks[k]['code'] ?? '';
            final String oName = orphanBlocks[k]['name'] ?? '';
            if (mergedCode.isEmpty && oCode.isNotEmpty) {
              mergedCode = oCode;
            }
            if (oName.isNotEmpty) {
              if (fullName.isNotEmpty) {
                fullName.write(' ');
                fullName.write(oName);
              } else {
                fullName.write(oName);
              }
            }
            orphanBlocks.removeAt(k);
            orphanYs.removeAt(k);
          }
        }

        parsedRows.add(<String, String>{
          'code': mergedCode,
          'name': fullName.toString().trim(),
          'unit': unitVal,
          'qty': qtyVal,
          'price': priceVal,
          'total': totalVal,
        });
        rowYs.add(lineY);
      } else if (nameVal.isNotEmpty || codeVal.isNotEmpty || unitVal.isNotEmpty) {
        final bool pureNameOnly = nameVal.isNotEmpty &&
            codeVal.isEmpty &&
            unitVal.isEmpty &&
            qtyVal.isEmpty &&
            priceVal.isEmpty &&
            totalVal.isEmpty;
        final bool pureCodeLine = codeVal.isNotEmpty &&
            codeRe.hasMatch(codeVal) &&
            unitVal.isEmpty &&
            qtyVal.isEmpty &&
            priceVal.isEmpty &&
            totalVal.isEmpty;

        if (pureNameOnly &&
            parsedRows.isNotEmpty &&
            (rowYs.last - lineY).abs() <= 11 &&
            parsedRows.last['name']!.isNotEmpty) {
          parsedRows.last['name'] = '${parsedRows.last['name']} $nameVal'.trim();
        } else if (pureCodeLine &&
            parsedRows.isNotEmpty &&
            (rowYs.last - lineY).abs() <= 11 &&
            parsedRows.last['code']!.isEmpty) {
          parsedRows.last['code'] = codeVal;
          if (nameVal.isNotEmpty) {
            parsedRows.last['name'] = parsedRows.last['name']!.isEmpty
                ? nameVal
                : '${parsedRows.last['name']} $nameVal'.trim();
          }
        } else {
          orphanBlocks.add(<String, String>{
            'code': codeRe.hasMatch(codeVal) ? codeVal : '',
            'name': nameVal.isNotEmpty ? nameVal : (!codeRe.hasMatch(codeVal) ? codeVal : ''),
            'unit': unitVal,
          });
          orphanYs.add(lineY);
        }
      }
    }

    // ربط أي أسماء أو أكواد يتيمة متبقية بأقرب صف بلا اسم أو كود
    for (int o = 0; o < orphanBlocks.length; o++) {
      final Map<String, String> block = orphanBlocks[o];
      final double oy = orphanYs[o];
      int bestIdx = -1;
      double bestDy = 18;
      for (int r = 0; r < parsedRows.length; r++) {
        if (parsedRows[r]['name']!.isEmpty || (parsedRows[r]['code']!.isEmpty && (block['code'] ?? '').isNotEmpty)) {
          final double dy = (rowYs[r] - oy).abs();
          if (dy < bestDy) {
            bestDy = dy;
            bestIdx = r;
          }
        }
      }
      if (bestIdx >= 0) {
        if (parsedRows[bestIdx]['code']!.isEmpty && (block['code'] ?? '').isNotEmpty) {
          parsedRows[bestIdx]['code'] = block['code']!;
        }
        if ((block['name'] ?? '').isNotEmpty) {
          parsedRows[bestIdx]['name'] = parsedRows[bestIdx]['name']!.isEmpty
              ? block['name']!
              : '${parsedRows[bestIdx]['name']} ${block['name']}'.trim();
        }
        if (parsedRows[bestIdx]['unit']!.isEmpty && (block['unit'] ?? '').isNotEmpty) {
          parsedRows[bestIdx]['unit'] = block['unit']!;
        }
      } else if (parsedRows.isNotEmpty && (rowYs.last - oy).abs() <= 12) {
        if ((block['name'] ?? '').isNotEmpty) {
          parsedRows.last['name'] = '${parsedRows.last['name']} ${block['name']}'.trim();
        }
      }
    }

    if (parsedRows.isEmpty) return const <List<String>>[];

    final List<List<String>> table = <List<String>>[headerRow];
    for (final Map<String, String> rMap in parsedRows) {
      table.add(orderedKeys.map((String k) => rMap[k] ?? '').toList());
    }
    return table;
  }

  static List<List<String>> _buildFallbackRowsFromPdfLines(
    List<List<_PdfTextSpan>> yLines,
  ) {
    final List<List<String>> rows = <List<String>>[];
    bool mostlyArabic = true;
    for (final List<_PdfTextSpan> line in yLines) {
      for (final _PdfTextSpan sp in line) {
        if (RegExp(r'[A-Za-z]{3,}').hasMatch(sp.text)) {
          mostlyArabic = false;
          break;
        }
      }
    }

    for (final List<_PdfTextSpan> line in yLines) {
      final List<_PdfTextSpan> ordered = List<_PdfTextSpan>.from(line)
        ..sort((_PdfTextSpan a, _PdfTextSpan b) =>
            mostlyArabic ? b.x.compareTo(a.x) : a.x.compareTo(b.x));
      final List<String> cells = <String>[];
      final StringBuffer cur = StringBuffer();
      double? prevEdge;

      for (final _PdfTextSpan sp in ordered) {
        if (prevEdge != null && (sp.x - prevEdge).abs() > 22 && cur.isNotEmpty) {
          cells.add(cur.toString().trim());
          cur.clear();
        }
        if (cur.isNotEmpty) cur.write(' ');
        cur.write(sp.text.trim());
        prevEdge = sp.x + sp.text.length * 3.0;
      }
      if (cur.isNotEmpty) cells.add(cur.toString().trim());
      if (cells.any((String c) => c.isNotEmpty)) {
        rows.add(cells);
      }
    }
    return rows;
  }
}

// ============================================================
// مُصدّر إكسل (.xlsx) خالص باتجاه RTL — قالب جاهز وتصدير بنود المشروع
// ============================================================

class BoqExcelExporter {
  BoqExcelExporter._();

  /// إنشاء ملف قالب إكسل (.xlsx) جاهز لتعبئة بنود المشروع باتجاه RTL.
  static Uint8List buildTemplateXlsxBytes({String projectName = ''}) {
    final List<List<String>> rows = <List<String>>[
      <String>[
        'م',
        'اسم البند',
        'الوحدة',
        'الكمية',
        'سعر الوحدة',
        'الإجمالي',
        'ملاحظات',
      ],
      <String>[
        '1',
        'أعمال الحفر والردم (مثال — احذف هذا السطر)',
        'م3',
        '100',
        '2500',
        '250000',
        'اختياري',
      ],
    ];

    return _buildXlsx(
      sheetName: 'جدول البنود',
      rows: rows,
      numericColumns: const <int>{0, 3, 4, 5},
      boldRowIndices: const <int>{0},
      titleNote: projectName.trim().isEmpty ? '' : 'المشروع: ${projectName.trim()}',
    );
  }

  /// تصدير بنود المشروع المستوردة إلى ملف إكسل (.xlsx) باتجاه RTL.
  static Uint8List exportItemsToXlsxBytes({
    required String projectName,
    required List<BoqExcelItem> items,
    double supervisionAllowance = 0,
    double grandTotal = 0,
  }) {
    final List<List<String>> rows = <List<String>>[
      <String>[
        'م',
        'اسم البند',
        'الوحدة',
        'الكمية',
        'سعر الوحدة',
        'الإجمالي',
        'ملاحظات',
      ],
    ];

    double sum = 0;
    for (int i = 0; i < items.length; i++) {
      final BoqExcelItem item = items[i];
      sum += item.totalPrice;
      rows.add(<String>[
        item.code.trim().isEmpty ? '${i + 1}' : item.code.trim(),
        item.itemName.trim(),
        item.unit.trim(),
        _numText(item.quantity),
        _numText(item.unitPrice),
        _numText(item.totalPrice),
        item.notes.trim(),
      ]);
    }

    rows.add(<String>['', 'الإجمالي', '', '', '', _numText(sum), '']);
    if (supervisionAllowance > 0) {
      rows.add(<String>['', 'بدل الإشراف', '', '', '', _numText(supervisionAllowance), '']);
    }
    if (grandTotal > 0) {
      rows.add(<String>['', 'الإجمالي الكلي', '', '', '', _numText(grandTotal), '']);
    }

    return _buildXlsx(
      sheetName: 'جدول الكميات',
      rows: rows,
      numericColumns: const <int>{0, 3, 4, 5},
      boldRowIndices: const <int>{0},
      titleNote: projectName.trim().isEmpty ? '' : 'المشروع: ${projectName.trim()}',
    );
  }

  static String _numText(double value) {
    final double cleaned = ExcelBoqParser.cleanNumber(value);
    if (cleaned == cleaned.roundToDouble()) {
      return cleaned.toInt().toString();
    }
    return cleaned.toString();
  }

  static Uint8List _buildXlsx({
    required String sheetName,
    required List<List<String>> rows,
    required Set<int> numericColumns,
    required Set<int> boldRowIndices,
    String titleNote = '',
  }) {
    String escXml(String s) => s
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');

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

    final StringBuffer sheetXml = StringBuffer();
    sheetXml.writeln('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>');
    sheetXml.writeln(
      '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">',
    );
    sheetXml.writeln('<sheetViews><sheetView workbookViewId="0" rightToLeft="1"/></sheetViews>');
    sheetXml.writeln('<cols>');
    sheetXml.writeln('<col min="1" max="1" width="8" customWidth="1"/>');
    sheetXml.writeln('<col min="2" max="2" width="48" customWidth="1"/>');
    sheetXml.writeln('<col min="3" max="3" width="14" customWidth="1"/>');
    sheetXml.writeln('<col min="4" max="4" width="14" customWidth="1"/>');
    sheetXml.writeln('<col min="5" max="5" width="18" customWidth="1"/>');
    sheetXml.writeln('<col min="6" max="6" width="20" customWidth="1"/>');
    sheetXml.writeln('<col min="7" max="7" width="22" customWidth="1"/>');
    sheetXml.writeln('</cols>');
    sheetXml.writeln('<sheetData>');

    int rowNum = 1;
    if (titleNote.trim().isNotEmpty) {
      sheetXml.write('<row r="$rowNum"><c r="A$rowNum" t="inlineStr"><is><t>');
      sheetXml.write(escXml(titleNote.trim()));
      sheetXml.write('</t></is></c></row>');
      rowNum++;
    }

    for (int r = 0; r < rows.length; r++) {
      final List<String> row = rows[r];
      final bool isHeader = boldRowIndices.contains(r);
      sheetXml.write('<row r="$rowNum">');
      for (int c = 0; c < row.length; c++) {
        final String ref = '${colLetter(c)}$rowNum';
        final String val = row[c];
        if (val.isEmpty) continue;
        final bool isNum = !isHeader &&
            numericColumns.contains(c) &&
            double.tryParse(val) != null;
        final String styleAttr = isHeader ? ' s="1"' : '';
        if (isNum) {
          sheetXml.write('<c r="$ref"$styleAttr><v>$val</v></c>');
        } else {
          sheetXml.write('<c r="$ref" t="inlineStr"$styleAttr><is><t>');
          sheetXml.write(escXml(val));
          sheetXml.write('</t></is></c>');
        }
      }
      sheetXml.write('</row>');
      rowNum++;
    }

    sheetXml.writeln('</sheetData></worksheet>');

    final String contentTypes = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
        '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
        '</Types>';

    final String rootRels = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
        '</Relationships>';

    final String safeSheetName = escXml(
        sheetName.replaceAll(RegExp(r'[\[\]\*\?\/\:]'), ' ').trim(),
    );
    final String workbookXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<sheets><sheet name="${safeSheetName.isEmpty ? 'Sheet1' : safeSheetName}" sheetId="1" r:id="rId1"/></sheets>'
        '</workbook>';

    final String workbookRels = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
        '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
        '</Relationships>';

    final String stylesXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
        '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<fonts count="2">'
        '<font><sz val="11"/><name val="Calibri"/></font>'
        '<font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>'
        '</fonts>'
        '<fills count="3">'
        '<fill><patternFill patternType="none"/></fill>'
        '<fill><patternFill patternType="gray125"/></fill>'
        '<fill><patternFill patternType="solid"><fgColor rgb="FF1E3A5F"/><bgColor indexed="64"/></patternFill></fill>'
        '</fills>'
        '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
        '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
        '<cellXfs count="2">'
        '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0" applyAlignment="1"><alignment horizontal="right"/></xf>'
        '<xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1" applyAlignment="1"><alignment horizontal="right"/></xf>'
        '</cellXfs>'
        '</styleSheet>';

    return _ZipBuilder.buildStored(<String, List<int>>{
      '[Content_Types].xml': utf8.encode(contentTypes),
      '_rels/.rels': utf8.encode(rootRels),
      'xl/workbook.xml': utf8.encode(workbookXml),
      'xl/_rels/workbook.xml.rels': utf8.encode(workbookRels),
      'xl/styles.xml': utf8.encode(stylesXml),
      'xl/worksheets/sheet1.xml': utf8.encode(sheetXml.toString()),
    });
  }
}

// ============================================================
// منشئ ملف ZIP قياسي (STORED + CRC-32) لكتابة .xlsx بدون اعتمادات
// ============================================================

class _ZipBuilder {
  static Uint8List buildStored(Map<String, List<int>> files) {
    final List<int> out = <int>[];
    final List<int> centralDir = <int>[];
    final ByteData helper = ByteData(4);
    int entries = 0;

    void writeU16(List<int> target, int v) {
      helper.setUint16(0, v, Endian.little);
      target.add(helper.getUint8(0));
      target.add(helper.getUint8(1));
    }

    void writeU32(List<int> target, int v) {
      helper.setUint32(0, v, Endian.little);
      target.add(helper.getUint8(0));
      target.add(helper.getUint8(1));
      target.add(helper.getUint8(2));
      target.add(helper.getUint8(3));
    }

    for (final MapEntry<String, List<int>> entry in files.entries) {
      entries++;
      final List<int> nameBytes = utf8.encode(entry.key);
      final List<int> contentBytes = entry.value;
      final int crc = _crc32(contentBytes);
      final int localHeaderOffset = out.length;

      // Local File Header
      writeU32(out, 0x04034b50);
      writeU16(out, 20); // version needed
      writeU16(out, 0x0800); // UTF-8 filename flag
      writeU16(out, 0); // STORED
      writeU16(out, 0); // mod time
      writeU16(out, 0); // mod date
      writeU32(out, crc);
      writeU32(out, contentBytes.length);
      writeU32(out, contentBytes.length);
      writeU16(out, nameBytes.length);
      writeU16(out, 0); // extra len
      out.addAll(nameBytes);
      out.addAll(contentBytes);

      // Central Directory Header
      writeU32(centralDir, 0x02014b50);
      writeU16(centralDir, 20); // version made by
      writeU16(centralDir, 20); // version needed
      writeU16(centralDir, 0x0800); // UTF-8 flag
      writeU16(centralDir, 0); // STORED
      writeU16(centralDir, 0); // mod time
      writeU16(centralDir, 0); // mod date
      writeU32(centralDir, crc);
      writeU32(centralDir, contentBytes.length);
      writeU32(centralDir, contentBytes.length);
      writeU16(centralDir, nameBytes.length);
      writeU16(centralDir, 0); // extra len
      writeU16(centralDir, 0); // comment len
      writeU16(centralDir, 0); // disk start
      writeU16(centralDir, 0); // internal attr
      writeU32(centralDir, 0); // external attr
      writeU32(centralDir, localHeaderOffset);
      centralDir.addAll(nameBytes);
    }

    final int cdOffset = out.length;
    out.addAll(centralDir);

    // End of Central Directory
    writeU32(out, 0x06054b50);
    writeU16(out, 0);
    writeU16(out, 0);
    writeU16(out, entries);
    writeU16(out, entries);
    writeU32(out, centralDir.length);
    writeU32(out, cdOffset);
    writeU16(out, 0);

    return Uint8List.fromList(out);
  }

  static final List<int> _crcTable = _makeCrcTable();

  static List<int> _makeCrcTable() {
    final List<int> table = List<int>.filled(256, 0);
    for (int i = 0; i < 256; i++) {
      int c = i;
      for (int k = 0; k < 8; k++) {
        c = (c & 1) != 0 ? (0xEDB88320 ^ (c >>> 1)) : (c >>> 1);
      }
      table[i] = c;
    }
    return table;
  }

  static int _crc32(List<int> bytes) {
    int crc = 0xFFFFFFFF;
    for (final int b in bytes) {
      crc = _crcTable[(crc ^ b) & 0xFF] ^ (crc >>> 8);
    }
    return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
  }
}
