import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../core/utils/arabic_pdf.dart';
import '../../core/widgets/app_widgets.dart';

/// A frozen copy of the selected project's report and period, shared by the
/// preview, print and download actions. No additional Firestore reads.
class ManagementReportSection {
  const ManagementReportSection({required this.title, required this.headers, required this.rows});

  final String title;
  final List<String> headers;
  final List<List<String>> rows;
}

class ManagementReportPreviewPage extends StatelessWidget {
  const ManagementReportPreviewPage({
    super.key,
    required this.title,
    required this.projectName,
    required this.period,
    required this.generatedAt,
    required this.sections,
    this.notes = '',
  });

  final String title;
  final String projectName;
  final String period;
  final DateTime generatedAt;
  final List<ManagementReportSection> sections;
  final String notes;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: AppBarBrandTitle(title),
        ),
        body: PdfPreview(
          pdfFileName: 'management_report_${generatedAt.millisecondsSinceEpoch}.pdf',
          canChangeOrientation: false,
          canChangePageFormat: false,
          initialPageFormat: PdfPageFormat.a4,
          build: (_) => buildManagementReportPdf(
            title: title, projectName: projectName, period: period,
            generatedAt: generatedAt, sections: sections, notes: notes,
          ),
        ),
      );
}

Future<Uint8List> buildManagementReportPdf({
  required String title,
  required String projectName,
  required String period,
  required DateTime generatedAt,
  required List<ManagementReportSection> sections,
  String notes = '',
}) async {
  final fonts = await ArabicPdfFonts.load();
  final document = pw.Document(theme: fonts.theme);
  const navy = PdfColor.fromInt(0xff173b68);
  const gold = PdfColor.fromInt(0xfff8ecc2);
  pw.Widget text(String value, {double size = 11, bool bold = false}) => pw.Text(
        cleanArabicPdfText(value), textDirection: pw.TextDirection.rtl,
        style: fonts.textStyle(size: size, isBold: bold),
      );
  pw.Widget banner(String label, PdfColor color) => pw.Container(
        width: double.infinity, padding: const pw.EdgeInsets.all(10),
        color: color, child: text(label, bold: true),
      );
  document.addPage(pw.Page(
    pageFormat: PdfPageFormat.a4,
    textDirection: pw.TextDirection.rtl,
    build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      banner('إدارة المشاريع — التقارير المالية والفنية', gold),
      pw.SizedBox(height: 90),
      pw.Center(child: text(title, size: 26, bold: true)),
      pw.SizedBox(height: 35),
      pw.Center(child: text(projectName, size: 20, bold: true)),
      pw.SizedBox(height: 30),
      text('الفترة: $period'),
      text('تاريخ إعداد التقرير: ${formatPdfDateTime(generatedAt)}'),
      pw.Spacer(),
      banner('إعداد ومراجعة واعتماد التقرير', gold),
      pw.SizedBox(height: 20),
      text('إعداد: ........................................'),
      text('مراجعة مدير إدارة المشاريع: ........................................'),
      text('الاعتماد: ........................................'),
    ]),
  ));
  document.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    textDirection: pw.TextDirection.rtl,
    margin: const pw.EdgeInsets.all(28),
    header: (_) => pw.Container(
      padding: const pw.EdgeInsets.only(bottom: 10),
      decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: navy, width: 2))),
      child: text('$title — $projectName\nالفترة: $period', bold: true),
    ),
    footer: (context) => pw.Center(child: text('صفحة ${context.pageNumber} / ${context.pagesCount}', size: 9)),
    build: (_) => [
      for (final section in sections) ...[
        pw.SizedBox(height: 12),
        banner(section.title, gold),
        if (section.rows.isEmpty)
          text('لا توجد بيانات خلال الفترة المحددة.')
        else
          pw.TableHelper.fromTextArray(
            headers: rtlTableColumns(section.headers),
            data: section.rows.map((row) => rtlTableColumns(row)).toList(),
            headerStyle: fonts.textStyle(size: 10, isBold: true),
            cellStyle: fonts.textStyle(size: 9),
            headerDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xffd9e2f3)),
            cellAlignment: pw.Alignment.centerRight,
            cellPadding: const pw.EdgeInsets.all(6),
          ),
      ],
      if (notes.isNotEmpty) ...[
        pw.SizedBox(height: 16), banner('ملاحظات التقرير ومصادر البيانات', gold), text(notes),
      ],
    ],
  ));
  return document.save();
}
