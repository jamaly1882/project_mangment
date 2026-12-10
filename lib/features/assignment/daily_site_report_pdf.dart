import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/utils/arabic_pdf.dart';
import '../../core/utils/costs.dart';

const _borderColor = PdfColor.fromInt(0xff596579);
const _gridColor = PdfColor.fromInt(0xff87919e);
const _blue = PdfColor.fromInt(0xffdbe3f3);
const _green = PdfColor.fromInt(0xffc8dda8);
const _beige = PdfColor.fromInt(0xfffff2cc);

/// Builds a printable, landscape daily-site report with Arabic RTL tables.
Future<Uint8List> buildDailySiteReportPdf(
  Map<String, dynamic> data,
  String reportId,
) async {
  final fonts = await ArabicPdfFonts.load();
  final doc = pw.Document(title: 'نموذج تقرير الموقع اليومي');
  final date = _dateText(data['reportDate']);
  final workers = _rows(data['workers']);
  final equipment = _rows(data['equipment']);
  final materials = _rows(data['materials']);
  final photos = await _loadPhotos(data['photoUrls']);
  final supervisorCostItems = _rows(data['supervisorCostItems']);
  final costSummary = data['supervisorCostSummary'] is Map
      ? Map<String, dynamic>.from(data['supervisorCostSummary'] as Map)
      : <String, dynamic>{};
  final dailyCostChanges = _rows(data['supervisorCostChanges']);
  final dailyChangeRows = <List<String>>[
    for (final change in dailyCostChanges)
      <String>[
        _text(change['itemName']),
        ProjectCosts.formatMoney(ProjectCosts.toDouble(change['amount'])),
      ],
  ];
  final supervisorCostRows = <List<String>>[
    for (final item in supervisorCostItems)
      for (final line in _rows(item['lines']))
        <String>[
          _text(item['itemName']),
          _text(line['category']),
          '${_text(line['description'])} • ${_text(line['quantityDescription'])}',
          ProjectCosts.formatMoney(ProjectCosts.toDouble(line['cost'])),
        ],
  ];
  final shortId = cleanArabicPdfText(
    reportId.length > 8 ? reportId.substring(0, 8) : reportId,
    placeholder: '—',
  );

  pw.Widget cell(
    dynamic value, {
    bool isBold = false,
    double size = 9,
    pw.TextAlign align = pw.TextAlign.center,
  }) =>
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: fonts.text(
          value,
          size: size,
          isBold: isBold,
          align: align,
          placeholder: '—',
        ),
      );

  pw.Widget infoLabel(String value) => pw.Container(
        color: _blue,
        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: fonts.text(
          value,
          size: 9,
          isBold: true,
          align: pw.TextAlign.center,
        ),
      );

  pw.Widget sectionBar(String title, PdfColor color) => pw.Container(
        width: double.infinity,
        color: color,
        padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 5),
        child: fonts.text(title, size: 10, isBold: true),
      );

  pw.Widget textBox(dynamic value, {String placeholder = '—'}) => pw.Container(
        width: double.infinity,
        constraints: const pw.BoxConstraints(minHeight: 32),
        padding: const pw.EdgeInsets.all(7),
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: _gridColor, width: .6),
        ),
        child: fonts.text(value, size: 9.5, placeholder: placeholder),
      );

  pw.Widget section(
    String title,
    List<String> headers,
    List<List<String>> rows,
    PdfColor color, {
    required List<pw.TableColumnWidth> widths,
  }) {
    final effectiveRows = rows.isEmpty
        ? <List<String>>[
            <String>[
              '—',
              'لا توجد بيانات مسجلة',
              ...List<String>.filled(headers.length - 2, '—'),
            ],
          ]
        : rows;
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        sectionBar(title, color),
        pw.Table(
          border: pw.TableBorder.all(color: _gridColor, width: .6),
          // pw.Table يبدأ من اليسار؛ العكس يجعل «م» والأسماء في الجهة اليمنى.
          columnWidths: rtlTableColumnWidths(widths),
          defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
          children: [
            pw.TableRow(
              decoration: const pw.BoxDecoration(color: _blue),
              children: rtlTableColumns(<pw.Widget>[
                for (final header in headers)
                  cell(header, isBold: true, size: 9),
              ]),
            ),
            for (final row in effectiveRows)
              pw.TableRow(
                children: rtlTableColumns(<pw.Widget>[
                  for (var column = 0; column < headers.length; column++)
                    cell(
                      column < row.length ? row[column] : '—',
                      align: column == 1
                          ? pw.TextAlign.right
                          : pw.TextAlign.center,
                    ),
                ]),
              ),
          ],
        ),
        pw.SizedBox(height: 8),
      ],
    );
  }

  pw.Widget signatureBox(String title) => pw.Container(
        height: 52,
        padding: const pw.EdgeInsets.all(7),
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: _gridColor, width: .6),
        ),
        child: pw.Column(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            fonts.text(title, size: 9, isBold: true, align: pw.TextAlign.center),
            pw.Divider(height: 1, thickness: .5, color: _gridColor),
            fonts.text(
              'الاسم والتوقيع',
              size: 8,
              align: pw.TextAlign.center,
              color: ArabicPdfFonts.mutedColor,
              lineSpacing: 0,
            ),
          ],
        ),
      );

  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4.landscape,
    textDirection: pw.TextDirection.rtl,
    theme: fonts.theme,
    margin: const pw.EdgeInsets.all(22),
    maxPages: 100,
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    footer: fonts.pageFooter,
    build: (_) => [
      pw.Container(
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: _borderColor, width: 1),
        ),
        padding: const pw.EdgeInsets.all(10),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            fonts.text(
              'نموذج تقرير الموقع اليومي',
              size: 17,
              isBold: true,
              align: pw.TextAlign.center,
            ),
            pw.SizedBox(height: 3),
            fonts.text(
              'بيان الأعمال والعمالة والمعدات والمواد والصور الميدانية',
              size: 9,
              align: pw.TextAlign.center,
              color: ArabicPdfFonts.mutedColor,
            ),
            pw.SizedBox(height: 8),
            pw.Table(
              border: pw.TableBorder.all(color: _gridColor, width: .6),
              columnWidths: rtlTableColumnWidths(const <pw.TableColumnWidth>[
                pw.FlexColumnWidth(13),
                pw.FlexColumnWidth(27),
                pw.FlexColumnWidth(10),
                pw.FlexColumnWidth(20),
                pw.FlexColumnWidth(12),
                pw.FlexColumnWidth(18),
              ]),
              defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
              children: [
                pw.TableRow(
                  children: rtlTableColumns(<pw.Widget>[
                    infoLabel('اسم المشروع'),
                    cell(data['projectName'], align: pw.TextAlign.right),
                    infoLabel('التاريخ'),
                    cell(date),
                    infoLabel('رقم التقرير'),
                    cell(shortId),
                  ]),
                ),
              ],
            ),
            pw.SizedBox(height: 6),
            sectionBar('ملخص الأعمال', _blue),
            textBox(data['workDescription']),
          ],
        ),
      ),
      pw.SizedBox(height: 8),
      if (data.containsKey('supervisorCostSummary')) ...[
      pw.Container(
        color: _blue,
        padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 5),
        child: fonts.text(
          'التكاليف الفعلية التي سجلها مشرف المشروع — صافي تسجيلات اليوم: '
          '${ProjectCosts.formatMoney(ProjectCosts.toDouble(costSummary['dailyChange']))} — '
          'الإجمالي التراكمي المسجل: '
          '${ProjectCosts.formatMoney(ProjectCosts.toDouble(costSummary['actualTotal']))}',
          size: 9.5,
          isBold: true,
        ),
      ),
      section(
        'حركة تكاليف مشرف المشروع خلال يوم التقرير',
        const ['البند', 'صافي التغيير اليومي'],
        dailyChangeRows,
        _blue,
        widths: const <pw.TableColumnWidth>[
          pw.FlexColumnWidth(72),
          pw.FlexColumnWidth(28),
        ],
      ),
      section(
        'تفاصيل التكاليف التي سجلها المشرف في يوم التقرير',
        const ['البند', 'قسم التكلفة', 'التفاصيل والكمية', 'التكلفة'],
        supervisorCostRows,
        _green,
        widths: const <pw.TableColumnWidth>[
          pw.FlexColumnWidth(28),
          pw.FlexColumnWidth(24),
          pw.FlexColumnWidth(34),
          pw.FlexColumnWidth(14),
        ],
      ),
      ],
      section(
        'بيان العمالة وساعات العمل في الموقع',
        const ['م', 'اسم العامل', 'المهنة / الصفة', 'ساعات العمل', 'الحضور'],
        [
          for (var i = 0; i < workers.length; i++)
            [
              '${i + 1}',
              _text(workers[i]['name']),
              _text(workers[i]['detail']),
              _text(workers[i]['amount']),
              workers[i]['present'] == false ? 'غائب' : 'حاضر',
            ],
        ],
        _green,
        widths: const <pw.TableColumnWidth>[
          pw.FlexColumnWidth(6),
          pw.FlexColumnWidth(32),
          pw.FlexColumnWidth(32),
          pw.FlexColumnWidth(15),
          pw.FlexColumnWidth(15),
        ],
      ),
      section(
        'بيان الآليات والمعدات',
        const ['م', 'اسم المعدة', 'العدد', 'ساعات التشغيل'],
        [
          for (var i = 0; i < equipment.length; i++)
            [
              '${i + 1}',
              _text(equipment[i]['name']),
              _text(equipment[i]['detail']),
              _text(equipment[i]['amount']),
            ],
        ],
        _beige,
        widths: const <pw.TableColumnWidth>[
          pw.FlexColumnWidth(6),
          pw.FlexColumnWidth(46),
          pw.FlexColumnWidth(22),
          pw.FlexColumnWidth(26),
        ],
      ),
      section(
        'بيان المواد الواردة والمستخدمة',
        const ['م', 'البيان', 'الوحدة', 'الكمية'],
        [
          for (var i = 0; i < materials.length; i++)
            [
              '${i + 1}',
              _text(materials[i]['name']),
              _text(materials[i]['detail']),
              _text(materials[i]['amount']),
            ],
        ],
        _green,
        widths: const <pw.TableColumnWidth>[
          pw.FlexColumnWidth(6),
          pw.FlexColumnWidth(50),
          pw.FlexColumnWidth(20),
          pw.FlexColumnWidth(24),
        ],
      ),
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          sectionBar('ملاحظات واعتمادات', _blue),
          textBox(data['notes'], placeholder: 'لا توجد ملاحظات'),
          pw.SizedBox(height: 8),
        ],
      ),
      if (photos.isNotEmpty) ...[
        sectionBar(
          'صور فوتوغرافية توضح الأعمال المنفذة في الموقع',
          _blue,
        ),
        pw.SizedBox(height: 6),
        pw.Wrap(
          spacing: 8,
          runSpacing: 8,
          children: photos
              .map((bytes) => pw.Container(
                    width: 240,
                    height: 145,
                    decoration: pw.BoxDecoration(
                      border: pw.Border.all(color: _borderColor, width: .6),
                    ),
                    child: pw.Image(
                      pw.MemoryImage(bytes),
                      fit: pw.BoxFit.cover,
                    ),
                  ))
              .toList(),
        ),
        pw.SizedBox(height: 10),
      ],
      pw.Row(
        children: [
          pw.Expanded(child: signatureBox('إعداد مشرف الموقع')),
          pw.SizedBox(width: 10),
          pw.Expanded(child: signatureBox('اعتماد مدير المشروع')),
        ],
      ),
    ],
  ));
  return doc.save();
}

List<Map<String, dynamic>> _rows(dynamic value) => value is List
    ? value
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList()
    : <Map<String, dynamic>>[];

String _text(dynamic value) => cleanArabicPdfText(value, placeholder: '—');

String _dateText(dynamic value) {
  DateTime? date;
  if (value is Timestamp) date = value.toDate();
  if (value is DateTime) date = value;
  if (value is String) date = DateTime.tryParse(value);
  return date == null ? '—' : formatPdfDate(date);
}

Future<List<Uint8List>> _loadPhotos(dynamic value) async {
  if (value is! List) return <Uint8List>[];
  final result = <Uint8List>[];
  for (final entry in value) {
    try {
      if (entry is Uint8List) {
        if (entry.isNotEmpty) result.add(entry);
        continue;
      }
      final url = cleanArabicPdfText(entry);
      if (url.isEmpty) continue;
      final uri = Uri.tryParse(url);
      if (uri == null || !uri.hasScheme) continue;
      final bytes = await NetworkAssetBundle(uri).load(url);
      if (bytes.lengthInBytes > 0) {
        result.add(
          bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        );
      }
    } catch (_) {
      // A missing/unreachable photo should not prevent the report from printing.
    }
  }
  return result;
}
