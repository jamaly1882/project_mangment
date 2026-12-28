import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/utils/arabic_pdf.dart';
import '../../core/utils/costs.dart';

// ============================================================
// «مستخلص نهائي» (مخالصة ختامية) لمشروع — مدير إدارة المشاريع
// ============================================================
// ملف مشابه لنموذج المستخلص الختامي الورقي:
//   1) ترويسة رسمية + عنوان المخالصة باسم المشروع.
//   2) جدول بنود العقد: الكمية التعاقدية، سعر العقد، سعر الأمر
//      التغييري، المنفذ حتى تاريخه، المستخلص السابق، المستخلص الحالي.
//   3) بيان الحسابات: الأعمال المنجزة، بدل الإشراف، ضمان الصيانة،
//      الدفعة المقدمة، المستخلصات السابقة، الخصميات، والمبلغ المستحق.
//   4) خطوط التواقيع: المقاول، مدير المشروع، مدير إدارة المشاريع.
// المستخلص السابق والأمر التغييري بلا سجلات في التطبيق حاليًا
// فيُظهران صفرًا و«—»، والنسب قابلة للتعديل من صفحة الإصدار.
// ============================================================

/// بند واحد داخل جدول المستخلص.
class FinalStatementItem {
  FinalStatementItem({
    required this.index,
    required this.name,
    required this.unit,
    required this.contractQuantity,
    required this.unitPrice,
    required this.executedQuantity,
  });

  final int index;
  final String name;
  final String unit;
  final double contractQuantity;
  final double unitPrice;
  final double executedQuantity;

  double get contractTotal => contractQuantity * unitPrice;
  double get executedTotal => executedQuantity * unitPrice;

  /// المستخلص السابق: لا يوجد سجل مستخلصات سابقة في التطبيق (المرحلة الأولى).
  double get previousQuantity => 0;
  double get previousTotal => 0;

  /// المستخلص الحالي: كل المنفذ حتى تاريخه (مخالصة ختامية).
  double get currentQuantity => executedQuantity;
  double get currentTotal => executedTotal;
}

/// بيانات المستخلص النهائي الجاهزة للبناء.
class FinalStatementData {
  FinalStatementData({
    required this.projectName,
    required this.projectCode,
    required this.governorateName,
    required this.doneDateText,
    required this.supervisionPercent,
    required this.maintenancePercent,
    required this.advancePercent,
    required this.otherDeductions,
    required this.previousFrom,
    required this.previousTo,
    required this.items,
  });

  final String projectName;
  final String projectCode;
  final String governorateName;
  final String doneDateText;
  final double supervisionPercent;
  final double maintenancePercent;
  final double advancePercent;
  final double otherDeductions;
  final int previousFrom;
  final int previousTo;
  final List<FinalStatementItem> items;

  /// قيمة الأعمال المنجزة حتى تاريخه.
  double get doneTotal =>
      items.fold(0, (sum, item) => sum + item.executedTotal);

  double get supervisionAmount => doneTotal * supervisionPercent / 100;

  /// الإجمالي قبل الخصميات (الأعمال المنجزة + بدل الإشراف).
  double get grossTotal => doneTotal + supervisionAmount;

  double get maintenanceAmount => grossTotal * maintenancePercent / 100;
  double get advanceAmount => grossTotal * advancePercent / 100;

  /// المستخلصات السابقة: صفر في المرحلة الأولى (لا سجل لها).
  double get previousTotal => 0;

  double get totalDeductions =>
      maintenanceAmount + advanceAmount + previousTotal + otherDeductions;

  /// إجمالي المبلغ المستحق للمقاول.
  double get netPayable => grossTotal - totalDeductions;
}

const PdfColor _headerBg = PdfColor.fromInt(0xffd9e2f3);
const PdfColor _borderColor = PdfColor.fromInt(0xff596579);
const PdfColor _gridColor = PdfColor.fromInt(0xff87919e);
const PdfColor _labelBg = PdfColor.fromInt(0xffededed);
const PdfColor _totalBg = PdfColor.fromInt(0xfff8ecc2);

/// يبني ملف PDF للمستخلص النهائي بمطابقة بنية النموذج الورقي.
Future<Uint8List> buildFinalStatementPdf(FinalStatementData data) async {
  final fonts = await ArabicPdfFonts.load();
  final eagle = await _loadAssetImage('assets/icon/yemen_republic_eagle.png');
  final logo = await _loadAssetImage('assets/icon/roads_authority_logo.png');

  final doc = pw.Document(
    title: 'مستخلص نهائي — ${data.projectName}',
    theme: fonts.theme,
  );

  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4.landscape,
    textDirection: pw.TextDirection.rtl,
    margin: const pw.EdgeInsets.fromLTRB(24, 18, 24, 20),
    footer: (context) => fonts.pageFooter(context),
    build: (_) => <pw.Widget>[
      _masthead(fonts, data, eagle, logo),
      pw.SizedBox(height: 8),
      _titleBlock(fonts, data),
      pw.SizedBox(height: 8),
      _itemsTable(fonts, data),
      pw.SizedBox(height: 12),
      _accountsTable(fonts, data),
      pw.SizedBox(height: 16),
      _signatures(fonts),
    ],
  ));

  return doc.save();
}

Future<pw.MemoryImage?> _loadAssetImage(String assetPath) async {
  try {
    final data = await rootBundle.load(assetPath);
    final bytes =
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    return bytes.isEmpty ? null : pw.MemoryImage(bytes);
  } catch (_) {
    return null;
  }
}

String _money(double value) => ProjectCosts.formatMoney(
      value,
      withCurrency: false,
    );

String _qty(double value) => ProjectCosts.formatNumber(value);

/// الترويسة الرسمية: الجمهورية يمينًا، النسر في الوسط، شعار الهيئة يسارًا.
pw.Widget _masthead(
  ArabicPdfFonts fonts,
  FinalStatementData data,
  pw.MemoryImage? eagle,
  pw.MemoryImage? logo,
) {
  return pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.center,
    children: <pw.Widget>[
      pw.Expanded(
        flex: 3,
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: <pw.Widget>[
            fonts.text('الجمهورية اليمنية',
                size: 10, isBold: true, align: pw.TextAlign.center),
            if (data.governorateName.isNotEmpty)
              fonts.text('محافظة ${data.governorateName}',
                  size: 9, isBold: true, align: pw.TextAlign.center),
          ],
        ),
      ),
      pw.Expanded(
        flex: 2,
        child: pw.Center(
          child: eagle == null
              ? pw.SizedBox(height: 52)
              : pw.Image(eagle, width: 86, height: 52),
        ),
      ),
      pw.Expanded(
        flex: 3,
        child: pw.Center(
          child: logo == null
              ? pw.SizedBox(height: 52)
              : pw.Image(logo, width: 120, height: 52),
        ),
      ),
    ],
  );
}

pw.Widget _titleBlock(ArabicPdfFonts fonts, FinalStatementData data) {
  final String codeLine = data.projectCode.trim().isEmpty
      ? ''
      : '  (رقم المشروع: ${data.projectCode.trim()})';

  return pw.Container(
    width: double.infinity,
    padding: const pw.EdgeInsets.symmetric(vertical: 8, horizontal: 10),
    decoration: pw.BoxDecoration(
      color: _headerBg,
      border: pw.Border.all(color: _borderColor),
      borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.center,
      children: <pw.Widget>[
        fonts.text(
          'مخالصة ختامية (مستخلص نهائي) لمشروع: ${data.projectName}$codeLine',
          size: 12.5,
          isBold: true,
          align: pw.TextAlign.center,
        ),
        pw.SizedBox(height: 3),
        fonts.text(
          'بيان الأعمال المنفذة حتى تاريخ ${data.doneDateText} وقيمة المستحق النهائي',
          size: 9.5,
          align: pw.TextAlign.center,
        ),
      ],
    ),
  );
}

/// جدول بنود العقد بأعمدة النموذج الورقي (صفحة عرضية).
pw.Widget _itemsTable(ArabicPdfFonts fonts, FinalStatementData data) {
  // الأعمدة بترتيبها العربي المنطقي (الأول في أقصى اليمين).
  final List<String> headers = <String>[
    'م',
    'بيان الأعمال',
    'الوحدة',
    'الكمية التعاقدية',
    'سعر الوحدة بحسب العقد',
    'سعر الوحدة بحسب الأمر التغييري',
    'الكمية المنفذة حتى تاريخه',
    'الإجمالي حتى تاريخه',
    'المستخلص السابق — الكمية',
    'المستخلص السابق — الإجمالي',
    'المستخلص الحالي — الكمية',
    'المستخلص الحالي — الإجمالي',
  ];

  final List<double> widths = <double>[
    20, // م
    168, // بيان الأعمال
    30, // الوحدة
    46, // الكمية التعاقدية
    48, // سعر العقد
    50, // سعر الأمر التغييري
    48, // الكمية المنفذة
    60, // الإجمالي حتى تاريخه
    42, // السابق كمية
    52, // السابق إجمالي
    42, // الحالي كمية
    52, // الحالي إجمالي
  ];

  pw.TextStyle cellStyle({bool bold = false}) =>
      fonts.textStyle(size: 7.2, isBold: bold, lineSpacing: 1.0);

  pw.Widget headerCell(String label, int index) => pw.Container(
        alignment: pw.Alignment.center,
        padding: const pw.EdgeInsets.all(3),
        child: pw.Text(
          cleanArabicPdfText(label),
          textDirection: pw.TextDirection.rtl,
          textAlign: pw.TextAlign.center,
          style: cellStyle(bold: true),
        ),
      );

  pw.Widget dataCell(
    String text,
    int index, {
    bool bold = false,
  }) =>
      pw.Container(
        alignment: index == 1 ? pw.Alignment.centerRight : pw.Alignment.center,
        padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 2.5),
        child: pw.Text(
          // الخلايا الفارغة تُترك فارغة عمدًا؛ «—» تُمرَّر نصًا صريحًا.
          cleanArabicPdfText(text),
          textDirection: pw.TextDirection.rtl,
          textAlign: index == 1 ? pw.TextAlign.right : pw.TextAlign.center,
          style: cellStyle(bold: bold),
        ),
      );

  final List<List<pw.Widget>> rows = <List<pw.Widget>>[
    <pw.Widget>[
      for (var i = 0; i < headers.length; i++) headerCell(headers[i], i),
    ],
  ];

  for (final FinalStatementItem item in data.items) {
    rows.add(<pw.Widget>[
      dataCell('${item.index}', 0),
      dataCell(item.name, 1),
      dataCell(item.unit, 2),
      dataCell(_qty(item.contractQuantity), 3),
      dataCell(_money(item.unitPrice), 4),
      dataCell('—', 5),
      dataCell(_qty(item.executedQuantity), 6),
      dataCell(_money(item.executedTotal), 7),
      dataCell(_qty(item.previousQuantity), 8),
      dataCell(_money(item.previousTotal), 9),
      dataCell(_qty(item.currentQuantity), 10),
      dataCell(_money(item.currentTotal), 11),
    ]);
  }

  // صف الإجمالي — كما في النموذج الورقي أسفل الجدول.
  rows.add(<pw.Widget>[
    dataCell('', 0),
    dataCell('إجمالي الأعمال المنفذة حتى تاريخه', 1, bold: true),
    for (var i = 2; i < 7; i++) dataCell('', i),
    dataCell(_money(data.doneTotal), 7, bold: true),
    dataCell('', 8),
    dataCell(_money(data.previousTotal), 9, bold: true),
    dataCell('', 10),
    dataCell(_money(data.doneTotal), 11, bold: true),
  ]);

  return pw.Table(
    border: pw.TableBorder.all(color: _gridColor, width: 0.6),
    columnWidths: rtlTableColumnWidths(<pw.TableColumnWidth>[
      for (var i = 0; i < widths.length; i++)
        pw.FixedColumnWidth(widths[i]),
    ]),
    children: <pw.TableRow>[
      // صف الأعمدة يُكرَّر أعلى كل صفحة — علامة repeat على الصف نفسه
      // (إصدارة pdf 3.11 لا تملك معلمة repeatHeaders على الجدول).
      for (final List<pw.Widget> row in rows)
        pw.TableRow(
          repeat: identical(row, rows.first),
          decoration: pw.BoxDecoration(
            color: identical(row, rows.first)
                ? _headerBg
                : identical(row, rows.last)
                    ? _totalBg
                    : null,
          ),
          children: rtlTableColumns(row),
        ),
    ],
  );
}

/// بيان الحسابات: الأعمال المنجزة والبدلات والخصميات والمستحق النهائي.
pw.Widget _accountsTable(ArabicPdfFonts fonts, FinalStatementData data) {
  pw.TableRow row(
    String label,
    String value, {
    bool bold = false,
    bool shaded = false,
  }) {
    return pw.TableRow(
      decoration: pw.BoxDecoration(
        color: bold ? _totalBg : (shaded ? _labelBg : null),
      ),
      children: <pw.Widget>[
        pw.Container(
          alignment: pw.Alignment.centerRight,
          padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: fonts.text(label, size: 10, isBold: bold),
        ),
        pw.Container(
          alignment: pw.Alignment.center,
          padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: fonts.text(value,
              size: 10.5, isBold: bold, align: pw.TextAlign.center),
        ),
      ],
    );
  }

  // (النص، القيمة، إبراز، تظليل)
  final List<List<dynamic>> entries = <List<dynamic>>[
    <dynamic>['البيان', 'القيمة', true, true],
    <dynamic>[
      '1) الأعمال المنجزة حتى تاريخ ${data.doneDateText}',
      _money(data.doneTotal),
      false,
      false
    ],
    <dynamic>[
      '2) بدل الإشراف ${_percentText(data.supervisionPercent)}',
      _money(data.supervisionAmount),
      false,
      true
    ],
    <dynamic>[
      'الإجمالي (الأعمال المنجزة + بدل الإشراف)',
      _money(data.grossTotal),
      true,
      false
    ],
    <dynamic>[
      '3) ضمان الصيانة ${_percentText(data.maintenancePercent)}',
      _money(data.maintenanceAmount),
      false,
      true
    ],
    <dynamic>[
      '4) الدفعة المقدمة ${_percentText(data.advancePercent)}',
      _money(data.advanceAmount),
      false,
      true
    ],
    <dynamic>[
      '5) المستخلصات السابقة من (${data.previousFrom}) إلى (${data.previousTo})',
      _money(data.previousTotal),
      false,
      false
    ],
    <dynamic>['6) خصميات أخرى', _money(data.otherDeductions), false, true],
    <dynamic>['إجمالي الخصميات', _money(data.totalDeductions), true, false],
    <dynamic>[
      'إجمالي المبلغ المستحق للمقاول',
      _money(data.netPayable),
      true,
      true
    ],
  ];

  final List<pw.TableRow> rows = <pw.TableRow>[
    for (final List<dynamic> entry in entries)
      row(
        entry[0] as String,
        entry[1] as String,
        bold: entry[2] as bool,
        shaded: entry[3] as bool,
      ),
  ];

  return pw.Container(
    width: 420,
    child: pw.Align(
      alignment: pw.Alignment.centerRight,
      child: pw.Table(
        border: pw.TableBorder.all(color: _gridColor, width: 0.6),
        columnWidths: rtlTableColumnWidths(<pw.TableColumnWidth>[
          const pw.FlexColumnWidth(3),
          const pw.FlexColumnWidth(2),
        ]),
        children: rows,
      ),
    ),
  );
}

String _percentText(double percent) {
  final String text = percent == percent.roundToDouble()
      ? percent.round().toString()
      : ProjectCosts.formatNumber(percent);
  return '$text%';
}

/// خطوط التواقيع الثلاثة أسفل المستخلص.
pw.Widget _signatures(ArabicPdfFonts fonts) {
  pw.Widget slot(String title) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: <pw.Widget>[
          fonts.text(title, size: 10, isBold: true,
              align: pw.TextAlign.center),
          pw.SizedBox(height: 14),
          fonts.text('الاسم: ..............................',
              size: 9, align: pw.TextAlign.center),
          pw.SizedBox(height: 6),
          fonts.text('التوقيع: ..............................',
              size: 9, align: pw.TextAlign.center),
        ],
      );

  return pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: <pw.Widget>[
      pw.Expanded(child: slot('المقاول')),
      pw.Expanded(child: slot('مدير المشروع')),
      pw.Expanded(child: slot('مدير إدارة المشاريع')),
    ],
  );
}
