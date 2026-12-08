import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Builds a printable, landscape daily-site report with spreadsheet-like tables.
Future<Uint8List> buildDailySiteReportPdf(Map<String, dynamic> data, String reportId) async {
  final regular = pw.Font.ttf(await rootBundle.load('assets/fonts/NotoKufiArabic-Regular.ttf'));
  final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/NotoKufiArabic-Bold.ttf'));
  final theme = pw.ThemeData.withFont(base: regular, bold: bold);
  final doc = pw.Document(title: 'نموذج تقرير الموقع اليومي');
  final date = _dateText(data['reportDate']);
  final workers = _rows(data['workers']);
  final equipment = _rows(data['equipment']);
  final materials = _rows(data['materials']);
  final photos = await _loadPhotos(data['photoUrls']);
  const border = PdfColor.fromInt(0xff596579);
  const blue = PdfColor.fromInt(0xffdbe3f3);
  const green = PdfColor.fromInt(0xffc8dda8);
  const beige = PdfColor.fromInt(0xfffff2cc);

  pw.Widget cell(String value, {bool boldText = false, PdfColor? color, double size = 8}) => pw.Container(
    alignment: pw.Alignment.center,
    padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
    color: color,
    child: pw.Text(value, textAlign: pw.TextAlign.center, style: pw.TextStyle(fontSize: size, fontWeight: boldText ? pw.FontWeight.bold : pw.FontWeight.normal)),
  );
  pw.Widget section(String title, List<String> headers, List<List<String>> rows, PdfColor color) => pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    children: [
      pw.Container(color: color, padding: const pw.EdgeInsets.all(6), child: pw.Text(title, textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold))),
      pw.Table(
        border: pw.TableBorder.all(color: border, width: .6),
        defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
        children: [
          pw.TableRow(children: headers.map((value) => cell(value, boldText: true, color: blue)).toList()),
          if (rows.isEmpty)
            pw.TableRow(children: [cell('لا توجد بيانات مسجلة', color: PdfColors.white), ...List.generate(headers.length - 1, (_) => cell('—'))])
          else
            ...rows.map((row) => pw.TableRow(children: row.map((value) => cell(value)).toList())),
        ],
      ),
      pw.SizedBox(height: 8),
    ],
  );

  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4.landscape,
    theme: theme,
    margin: const pw.EdgeInsets.all(22),
    maxPages: 100,
    build: (_) => [
      pw.Container(
        decoration: pw.BoxDecoration(border: pw.Border.all(color: border, width: 1)),
        padding: const pw.EdgeInsets.all(10),
        child: pw.Column(children: [
          pw.Text('نموذج تقرير الموقع اليومي', style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 3),
          pw.Text('بيان الأعمال والعمالة والمعدات والمواد والصور الميدانية', style: const pw.TextStyle(fontSize: 9)),
          pw.SizedBox(height: 8),
          pw.Table(
            border: pw.TableBorder.all(color: border, width: .6),
            children: [
              pw.TableRow(children: [cell('اسم المشروع', boldText: true, color: blue), cell((data['projectName'] ?? '—').toString()), cell('التاريخ', boldText: true, color: blue), cell(date), cell('رقم التقرير', boldText: true, color: blue), cell(reportId.length > 8 ? reportId.substring(0, 8) : reportId)]),
              pw.TableRow(children: [cell('ملخص الأعمال', boldText: true, color: blue), pw.Container(padding: const pw.EdgeInsets.all(6), child: pw.Text((data['workDescription'] ?? '—').toString(), style: const pw.TextStyle(fontSize: 8)),), ...List.generate(4, (_) => cell(''))]),
            ],
          ),
        ]),
      ),
      pw.SizedBox(height: 8),
      section('بيان العمالة وساعات العمل في الموقع', ['م', 'اسم العامل', 'المهنة / الصفة', 'ساعات العمل', 'الحضور'], [for (var i = 0; i < workers.length; i++) ['${i + 1}', _text(workers[i]['name']), _text(workers[i]['detail']), _text(workers[i]['amount']), workers[i]['present'] == false ? 'غائب' : 'حاضر']], green),
      section('بيان الآليات والمعدات', ['م', 'اسم المعدة', 'العدد', 'ساعات التشغيل'], [for (var i = 0; i < equipment.length; i++) ['${i + 1}', _text(equipment[i]['name']), _text(equipment[i]['detail']), _text(equipment[i]['amount'])]], beige),
      section('بيان المواد الواردة والمستخدمة', ['م', 'البيان', 'الوحدة', 'الكمية'], [for (var i = 0; i < materials.length; i++) ['${i + 1}', _text(materials[i]['name']), _text(materials[i]['detail']), _text(materials[i]['amount'])]], green),
      section('ملاحظات واعتمادات', ['الملاحظات'], [[(data['notes'] ?? 'لا توجد ملاحظات').toString()]], blue),
      if (photos.isNotEmpty) ...[
        pw.Container(color: blue, padding: const pw.EdgeInsets.all(6), child: pw.Text('صور فوتوغرافية توضح الأعمال المنفذة في الموقع', textAlign: pw.TextAlign.right, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10))),
        pw.SizedBox(height: 6),
        pw.Wrap(spacing: 8, runSpacing: 8, children: photos.map((bytes) => pw.Container(width: 240, height: 145, decoration: pw.BoxDecoration(border: pw.Border.all(color: border)), child: pw.Image(pw.MemoryImage(bytes), fit: pw.BoxFit.cover))).toList()),
      ],
      pw.SizedBox(height: 10),
      pw.Row(children: [pw.Expanded(child: cell('إعداد مشرف الموقع: ____________________')), pw.SizedBox(width: 10), pw.Expanded(child: cell('اعتماد مدير المشروع: ____________________'))]),
    ],
  ));
  return doc.save();
}

List<Map<String, dynamic>> _rows(dynamic value) => value is List
    ? value.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList()
    : <Map<String, dynamic>>[];

String _text(dynamic value) {
  final result = (value ?? '').toString().trim();
  return result.isEmpty ? '—' : result;
}

String _dateText(dynamic value) {
  DateTime? date;
  if (value is Timestamp) date = value.toDate();
  if (value is DateTime) date = value;
  if (value is String) date = DateTime.tryParse(value);
  if (date == null) return '—';
  return '${date.year}/${date.month.toString().padLeft(2, '0')}/${date.day.toString().padLeft(2, '0')}';
}

Future<List<Uint8List>> _loadPhotos(dynamic value) async {
  if (value is! List) return [];
  final result = <Uint8List>[];
  for (final url in value) {
    try {
      final bytes = await NetworkAssetBundle(Uri.parse(url.toString())).load(url.toString());
      result.add(bytes.buffer.asUint8List());
    } catch (_) {
      // A missing/unreachable photo should not prevent the report from printing.
    }
  }
  return result;
}
