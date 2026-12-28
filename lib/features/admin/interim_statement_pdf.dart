import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/utils/arabic_pdf.dart';
import '../../core/utils/costs.dart';

// ============================================================
// «مستخلص جاري» — جداول قياس الأعمال المنفذة (مدير إدارة المشاريع)
// ============================================================
// ملف مشابه للنموذج الورقي المرفق: لكل مقطع (مثال: جدول قياس
// الأعمال المنفذة للجدار الساند عند المحطة 0+038 — 0+055) جدول
// بصفوف: بيان العمل، الوحدة، الأبعاد (الطول، عرض سفلي، عرض علوي،
// متوسط العرض، متوسط الارتفاع)، الإجمالي، ملاحظات.
//   متوسط العرض = (العرض السفلي + العرض العلوي) / 2
//   الإجمالي = الطول × متوسط العرض × متوسط الارتفاع
// (ما لم يُدخل الإجمالي يدويًا — مثل خصم حجم الفتحة بقيمة سالبة).
// ترويسة رسمية مكررة أعلى كل صفحة + اسم المشروع + الرقم والتاريخ
// والتواقيع (مهندس المشروع، ضابط القطاع، المهندس المشرف).
// ============================================================

/// متوسط العرض من العرضين السفلي والعلوي.
double interimRowWidthAvg(double widthBottom, double widthTop) =>
    (widthBottom + widthTop) / 2;

/// إجمالي سطر القياس: يدوي إن وُجد (يسمح بالقيم السالبة للخصميات)،
/// وإلا الطول × متوسط العرض × متوسط الارتفاع.
double interimRowTotal({
  required double length,
  required double widthBottom,
  required double widthTop,
  required double heightAvg,
  double? manualTotal,
}) {
  if (manualTotal != null) return manualTotal;
  return length * interimRowWidthAvg(widthBottom, widthTop) * heightAvg;
}

/// سطر قياس جاهز للطباعة (القيم محسوبة مسبقًا).
class InterimMeasurementLine {
  const InterimMeasurementLine({
    required this.index,
    required this.work,
    required this.unit,
    required this.length,
    required this.widthBottom,
    required this.widthTop,
    required this.heightAvg,
    required this.total,
    required this.note,
  });

  final int index;
  final String work;
  final String unit;
  final double length;
  final double widthBottom;
  final double widthTop;
  final double heightAvg;
  final double total;
  final String note;

  double get widthAvg => interimRowWidthAvg(widthBottom, widthTop);
}

/// مقطع قياس واحد (جدول داخل الملف).
class InterimMeasurementSection {
  const InterimMeasurementSection({
    required this.title,
    required this.lines,
  });

  final String title;
  final List<InterimMeasurementLine> lines;

  double get sectionTotal =>
      lines.fold(0, (sum, line) => sum + line.total);
}

/// بيانات المستخلص الجاري الجاهزة للبناء.
class InterimStatementPdfData {
  const InterimStatementPdfData({
    required this.projectName,
    required this.governorateName,
    required this.serialText,
    required this.dayName,
    required this.dateGregorian,
    required this.dateHijri,
    required this.sections,
  });

  final String projectName;
  final String governorateName;
  final String serialText;
  final String dayName;
  final String dateGregorian;
  final String dateHijri;
  final List<InterimMeasurementSection> sections;

  double get grandTotal => sections.fold(
        0,
        (sum, section) => sum + section.sectionTotal,
      );
}

const PdfColor _headerBg = PdfColor.fromInt(0xffd9e2f3);
const PdfColor _borderColor = PdfColor.fromInt(0xff596579);
const PdfColor _gridColor = PdfColor.fromInt(0xff87919e);
const PdfColor _labelBg = PdfColor.fromInt(0xffededed);
const PdfColor _totalBg = PdfColor.fromInt(0xfff8ecc2);

/// يبني ملف PDF للمستخلص الجاري (جداول القياس) بمطابقة النموذج الورقي.
Future<Uint8List> buildInterimStatementPdf(
  InterimStatementPdfData data,
) async {
  final fonts = await ArabicPdfFonts.load();
  final eagle = await _loadAssetImage('assets/icon/yemen_republic_eagle.png');
  final logo = await _loadAssetImage('assets/icon/roads_authority_logo.png');

  final doc = pw.Document(
    title: 'مستخلص جاري — ${data.projectName}',
    theme: fonts.theme,
  );

  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    textDirection: pw.TextDirection.rtl,
    margin: const pw.EdgeInsets.fromLTRB(20, 14, 20, 18),
    // الترويسة الرسمية واسم المشروع ورقم المستخلص تتكرر أعلى كل صفحة
    // كما في النموذج الورقي.
    header: (context) => pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: <pw.Widget>[
        _masthead(fonts, data, eagle, logo),
        pw.SizedBox(height: 6),
        _projectBar(fonts, data),
        pw.SizedBox(height: 6),
        _infoRow(fonts, data),
        pw.SizedBox(height: 8),
      ],
    ),
    footer: (context) => fonts.pageFooter(context),
    build: (_) => <pw.Widget>[
      for (final InterimMeasurementSection section in data.sections) ...<pw.Widget>[
        _sectionTable(fonts, section),
        pw.SizedBox(height: 12),
      ],
      pw.SizedBox(height: 10),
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

String _qty(double value) => ProjectCosts.formatNumber(value);

/// الترويسة الرسمية: الجمهورية يمينًا، النسر في الوسط، شعار الهيئة يسارًا.
pw.Widget _masthead(
  ArabicPdfFonts fonts,
  InterimStatementPdfData data,
  pw.MemoryImage? eagle,
  pw.MemoryImage? logo,
) {
  return pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.center,
    children: <pw.Widget>[
      pw.Expanded(
        flex: 4,
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: <pw.Widget>[
            fonts.text('الجمهورية اليمنية',
                size: 9.5, isBold: true, align: pw.TextAlign.center,
                lineSpacing: 1.1),
            fonts.text('وزارة الإدارة والتنمية المحلية والريفية',
                size: 8, align: pw.TextAlign.center, lineSpacing: 1.1),
            if (data.governorateName.isNotEmpty)
              fonts.text('محافظـــــة ${data.governorateName}',
                  size: 9, isBold: true, align: pw.TextAlign.center,
                  lineSpacing: 1.1),
            fonts.text('الوحدة التنفيذية لإنشاء وصيانة الطرق والأماكن العامة',
                size: 8, isBold: true, align: pw.TextAlign.center,
                lineSpacing: 1.1),
          ],
        ),
      ),
      pw.Expanded(
        flex: 2,
        child: pw.Center(
          child: eagle == null
              ? pw.SizedBox(height: 46)
              : pw.Image(eagle, width: 76, height: 46),
        ),
      ),
      pw.Expanded(
        flex: 3,
        child: pw.Center(
          child: logo == null
              ? pw.SizedBox(height: 46)
              : pw.Image(logo, width: 110, height: 46),
        ),
      ),
    ],
  );
}

/// شريط اسم المشروع بخلفية مميزة.
pw.Widget _projectBar(ArabicPdfFonts fonts, InterimStatementPdfData data) {
  return pw.Container(
    width: double.infinity,
    padding: const pw.EdgeInsets.symmetric(vertical: 5, horizontal: 8),
    decoration: pw.BoxDecoration(
      color: _headerBg,
      border: pw.Border.all(color: _borderColor),
      borderRadius: const pw.BorderRadius.all(pw.Radius.circular(3)),
    ),
    child: fonts.text(
      'إسم المشروع: ${data.projectName}',
      size: 9.5,
      isBold: true,
      align: pw.TextAlign.right,
    ),
  );
}

/// صف معلومات المستخلص: الرقم، اليوم، التاريخ، الموافق.
pw.Widget _infoRow(ArabicPdfFonts fonts, InterimStatementPdfData data) {
  pw.Widget infoCell(String label, String value) => pw.Expanded(
        child: pw.Container(
          padding:
              const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: _gridColor, width: 0.6),
          ),
          child: fonts.text(
            '$label: ${value.isEmpty ? '............' : value}',
            size: 9,
            isBold: true,
            align: pw.TextAlign.right,
          ),
        ),
      );

  return pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    children: <pw.Widget>[
      infoCell('الرقم', data.serialText),
      infoCell('اليوم', data.dayName),
      infoCell('التاريخ', data.dateGregorian),
      infoCell('الموافق', data.dateHijri),
    ],
  );
}

/// جدول قياس مقطع واحد بأعمدة النموذج الورقي.
pw.Widget _sectionTable(
  ArabicPdfFonts fonts,
  InterimMeasurementSection section,
) {
  // الأعمدة بترتيبها العربي المنطقي (الأول في أقصى اليمين).
  final List<String> headers = <String>[
    'م',
    'بيان العمل',
    'الوحدة',
    'الطول',
    'عرض سفلي',
    'عرض علوي',
    'متوسط العرض',
    'متوسط الارتفاع',
    'الإجمالي',
    'ملاحظات',
  ];

  final List<double> widths = <double>[
    16, // م
    128, // بيان العمل
    24, // الوحدة
    38, // الطول
    36, // عرض سفلي
    36, // عرض علوي
    40, // متوسط العرض
    42, // متوسط الارتفاع
    46, // الإجمالي
    70, // ملاحظات
  ];

  pw.TextStyle cellStyle({bool bold = false}) =>
      fonts.textStyle(size: 7.5, isBold: bold, lineSpacing: 1.0);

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
        padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 3),
        child: pw.Text(
          cleanArabicPdfText(text),
          textDirection: pw.TextDirection.rtl,
          textAlign: index == 1 ? pw.TextAlign.right : pw.TextAlign.center,
          style: cellStyle(bold: bold),
        ),
      );

  // شريط عنوان المقطع فوق الجدول.
  final pw.Widget titleBar = pw.Container(
    width: double.infinity,
    padding: const pw.EdgeInsets.symmetric(vertical: 5, horizontal: 8),
    decoration: pw.BoxDecoration(
      color: _labelBg,
      border: pw.Border.all(color: _borderColor),
    ),
    child: fonts.text(
      'جدول قياس الأعمال المنفذة — ${section.title}',
      size: 9.5,
      isBold: true,
      align: pw.TextAlign.center,
    ),
  );

  final List<List<pw.Widget>> rows = <List<pw.Widget>>[
    <pw.Widget>[for (var i = 0; i < headers.length; i++) headerCell(headers[i], i)],
  ];

  for (final InterimMeasurementLine line in section.lines) {
    rows.add(<pw.Widget>[
      dataCell('${line.index}', 0),
      dataCell(line.work, 1),
      dataCell(line.unit, 2),
      dataCell(_qty(line.length), 3),
      dataCell(_qty(line.widthBottom), 4),
      dataCell(_qty(line.widthTop), 5),
      dataCell(_qty(line.widthAvg), 6),
      dataCell(_qty(line.heightAvg), 7),
      dataCell(_qty(line.total), 8, bold: true),
      dataCell(line.note, 9),
    ]);
  }

  // صف مجموع المقطع.
  rows.add(<pw.Widget>[
    dataCell('', 0),
    dataCell('مجموع ${section.title}', 1, bold: true),
    for (var i = 2; i < 8; i++) dataCell('', i),
    dataCell(_qty(section.sectionTotal), 8, bold: true),
    dataCell('', 9),
  ]);

  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    children: <pw.Widget>[
      titleBar,
      pw.Table(
        border: pw.TableBorder.all(color: _gridColor, width: 0.6),
        columnWidths: rtlTableColumnWidths(<pw.TableColumnWidth>[
          for (final double width in widths) pw.FixedColumnWidth(width),
        ]),
        children: <pw.TableRow>[
          // صف الأعمدة يُكرَّر أعلى كل صفحة — علامة repeat على الصف
          // نفسه (إصدارة pdf 3.11 لا تملك معلمة repeatHeaders).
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
      ),
    ],
  );
}

/// خطوط التواقيع الثلاثة أسفل المستخلص.
pw.Widget _signatures(ArabicPdfFonts fonts) {
  pw.Widget slot(String title) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: <pw.Widget>[
          fonts.text(title, size: 10, isBold: true,
              align: pw.TextAlign.center),
          pw.SizedBox(height: 16),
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
      pw.Expanded(child: slot('مهندس المشروع')),
      pw.Expanded(child: slot('ضابط القطاع')),
      pw.Expanded(child: slot('المهندس المشرف')),
    ],
  );
}
