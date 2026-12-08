import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../core/utils/costs.dart';
import '../../core/utils/cost_lines.dart';
import '../admin/daily_reports_page.dart';

/// اختيار المشروع قبل عرض تقرير تكاليف البنود، دون إنشاء تقرير موقع يدوي.
class DailyCostProjectPage extends StatefulWidget {
  const DailyCostProjectPage({super.key, this.projectIds = const [], this.supervisorMode = false});

  final List<String> projectIds;
  final bool supervisorMode;

  @override
  State<DailyCostProjectPage> createState() => _DailyCostProjectPageState();
}

class _DailyCostProjectPageState extends State<DailyCostProjectPage> {
  late Future<List<_Project>> _projects;

  @override
  void initState() {
    super.initState();
    _projects = _loadProjects();
  }

  Future<List<_Project>> _loadProjects() async {
    final db = FirebaseFirestore.instance;
    final ids = widget.projectIds.map((id) => id.trim()).where((id) => id.isNotEmpty).toSet();
    if (widget.supervisorMode && ids.isEmpty) {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) throw StateError('يجب تسجيل الدخول أولاً');
      final assignments = await db.collection('item_supervisors')
          .where('supervisorId', isEqualTo: uid).get();
      ids.addAll(assignments.docs.map((d) => d.data())
          .where((d) => d['active'] != false)
          .map((d) => (d['projectId'] ?? '').toString().trim())
          .where((id) => id.isNotEmpty));
      if (ids.isEmpty) return [];
    }
    final docs = ids.isEmpty
        ? (await db.collection('projects').get()).docs
            .map((d) => _Project(d.id, _name(d.data()))).toList()
        : (await Future.wait(ids.map((id) => db.collection('projects').doc(id).get())))
            .where((d) => d.exists)
            .map((d) => _Project(d.id, _name(d.data()!))).toList();
    docs.sort((a, b) => a.name.compareTo(b.name));
    return docs;
  }

  static String _name(Map<String, dynamic> data) {
    final name = (data['name'] ?? data['projectName'] ?? '').toString().trim();
    return name.isEmpty ? 'مشروع بدون اسم' : name;
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(title: const Text('التقرير اليومي')),
      body: FutureBuilder<List<_Project>>(
        future: _projects,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('تعذر تحميل المشاريع: ${snapshot.error}', textAlign: TextAlign.center),
              TextButton(onPressed: () => setState(() => _projects = _loadProjects()), child: const Text('إعادة المحاولة')),
            ]));
          }
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final projects = snapshot.data!;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text('اختر المشروع لعرض تقرير تكاليف بنوده بصيغة PDF.', style: TextStyle(fontSize: 16)),
              const SizedBox(height: 8),
              const Text('يعرض التقرير التكاليف الفعلية الحالية وقت إنشائه، وليس حركة يوم محدد.'),
              const SizedBox(height: 12),
              if (projects.isEmpty) const Text('لا توجد مشاريع متاحة.'),
              for (final project in projects)
                Card(child: ListTile(
                  leading: const Icon(Icons.picture_as_pdf_outlined),
                  title: Text(project.name),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => Navigator.push(context, MaterialPageRoute(
                    builder: (_) => DailyCostPdfPage(projectId: project.id, projectName: project.name),
                  )),
                )),
              if (!widget.supervisorMode || projects.isNotEmpty) ...[
              const Divider(),
              ListTile(
                leading: const Icon(Icons.article_outlined),
                title: const Text('تقارير الموقع والخيارات الأخرى'),
                onTap: () => Navigator.push(context, MaterialPageRoute(
                  builder: (_) => DailyReportsPage(
                    projectIds: widget.supervisorMode ? projects.map((p) => p.id).toList() : widget.projectIds,
                    showSupervisorCosts: widget.supervisorMode,
                  ),
                )),
              ),
              ],
            ],
          );
        },
      ),
    ),
  );
}

class _Project {
  const _Project(this.id, this.name);
  final String id;
  final String name;
}

class DailyCostPdfPage extends StatefulWidget {
  const DailyCostPdfPage({super.key, required this.projectId, required this.projectName});
  final String projectId;
  final String projectName;

  @override
  State<DailyCostPdfPage> createState() => _DailyCostPdfPageState();
}

class _DailyCostPdfPageState extends State<DailyCostPdfPage> {
  late Future<List<Map<String, dynamic>>> _items;
  late DateTime _generatedAt;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _generatedAt = DateTime.now();
    _items = FirebaseFirestore.instance.collection('items')
        .where('projectId', isEqualTo: widget.projectId).get()
        .then((snapshot) => snapshot.docs.map((doc) => doc.data()).toList());
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(title: Text('تقرير ${widget.projectName}'), actions: [
        IconButton(tooltip: 'تحديث البيانات', icon: const Icon(Icons.refresh),
            onPressed: () => setState(_reload)),
      ]),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _items,
        builder: (context, snapshot) {
          if (snapshot.hasError) return Center(child: Text('تعذر تحميل تكاليف البنود: ${snapshot.error}'));
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final items = snapshot.data!;
          return PdfPreview(
            key: ValueKey(_generatedAt),
            initialPageFormat: PdfPageFormat.a4.landscape,
            canChangePageFormat: false,
            canChangeOrientation: false,
            canDebug: false,
            pdfFileName: 'تقرير تكاليف المشروع.pdf',
            build: (format) => buildDailyCostPdf(
              projectName: widget.projectName, items: items,
              generatedAt: _generatedAt, format: format,
            ),
          );
        },
      ),
    ),
  );
}

/// لقطة للتكاليف الفعلية الحالية، وليست تقرير حركة بتاريخ سابق.
Future<Uint8List> buildDailyCostPdf({
  required String projectName,
  required List<Map<String, dynamic>> items,
  required DateTime generatedAt,
  PdfPageFormat format = PdfPageFormat.a4,
}) async {
  if (kIsWeb) {
    // ui.Picture.toImage/toByteData is not reliably supported by every Flutter
    // web renderer. Use embedded PDF text in browsers instead of leaving
    // PdfPreview waiting forever on a canvas readback.
    _webReportFont ??= rootBundle.load('assets/fonts/NotoKufiArabic-Regular.ttf')
        .then((data) => pw.Font.ttf(data));
    await _webReportFont;
  } else {
    await (_reportFont ??= (FontLoader(_reportFontFamily)
          ..addFont(rootBundle.load('assets/fonts/NotoKufiArabic-Bold.ttf')))
        .load());
  }
  const margin = 30.0;
  final width = format.width - 2 * margin;
  final doc = pw.Document(title: 'تقرير تكاليف بنود المشروع');
  final content = <Future<pw.Widget>>[];

  void addText(String text, {double size = 11, double indent = 0}) {
    if (kIsWeb) {
      final font = _webReportFont!;
      content.add(font.then((pdfFont) => pw.Padding(
        padding: pw.EdgeInsets.only(right: indent, bottom: 3),
        child: pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text(
            text,
            textDirection: pw.TextDirection.rtl,
            textAlign: pw.TextAlign.right,
            style: pw.TextStyle(font: pdfFont, fontSize: size),
          ),
        ),
      )));
      return;
    }
    // On native renderers, retain Flutter's Arabic shaping, concurrently across
    // all report lines so large projects don't stall the PDF preview.
    content.add(_renderReportText(text, width - indent, size).then((line) => pw.Padding(
      padding: pw.EdgeInsets.only(right: indent, bottom: 3),
      child: line,
    )));
  }

  final sorted = [...items]..sort((a, b) => _itemName(a).compareTo(_itemName(b)));
  final date = '${generatedAt.year}/${generatedAt.month.toString().padLeft(2, '0')}/${generatedAt.day.toString().padLeft(2, '0')} ${generatedAt.hour.toString().padLeft(2, '0')}:${generatedAt.minute.toString().padLeft(2, '0')}';
  final total = sorted.fold<double>(0, (sum, item) => sum + ProjectCosts.actualTotalOf(item));
  addText('تقرير تكاليف بنود المشروع', size: 18);
  addText('المشروع: $projectName');
  addText('تاريخ إنشاء التقرير: \u2066$date\u2069');
  addText('التكاليف الفعلية الحالية وقت إنشاء التقرير، وليست حركة يوم محدد.', size: 9);
  content.add(Future.value(pw.SizedBox(height: 8)));
  if (sorted.isEmpty) addText('لا توجد بنود لهذا المشروع.');
  for (final item in sorted) {
    addText(_itemName(item), size: 14);
    final breakdown = ProjectCosts.actualBreakdownOf(item);
    final actualLines = CostLines.fromData(item, actual: true);
    content.add(_buildItemCostTable(width, breakdown, actualLines));
    addText('إجمالي البند: ${ProjectCosts.formatMoney(ProjectCosts.actualTotalOf(item))}');
    content.add(Future.value(pw.Divider()));
  }
  addText('إجمالي تكاليف البنود الفعلية: ${ProjectCosts.formatMoney(total)}', size: 13);
  final resolvedContent = await Future.wait(content);
  doc.addPage(pw.MultiPage(
    pageFormat: format,
    maxPages: 1000,
    margin: const pw.EdgeInsets.all(margin),
    build: (_) => resolvedContent,
  ));
  return doc.save();
}

Future<pw.Widget> _buildItemCostTable(
  double width,
  Map<String, double> breakdown,
  CostLines actualLines,
) async {
  final rows = <List<String>>[
    ['التصنيف', 'البيان والتفاصيل', 'التكلفة'],
  ];
  final categoryRows = <bool>[true];
  for (final schema in CostLineSchema.ordered) {
    final category = ProjectCosts.categories.firstWhere(
      (entry) => entry.key == schema.kind.categoryKey,
    );
    rows.add([category.shortLabel, 'إجمالي التصنيف', ProjectCosts.formatMoney(breakdown[category.key] ?? 0)]);
    categoryRows.add(true);
    for (final line in actualLines[schema.kind]) {
      if (line[CostLineSchema.excludedKey] == true) continue;
      final details = schema.fields
          .where((field) => field.key != schema.titleKey && line[field.key] != null)
          .map((field) => '${field.label.replaceAll('*', '').trim()}: ${line[field.key]}')
          .join('، ');
      rows.add([
        category.shortLabel,
        [schema.describe(line), if (details.isNotEmpty) details].join(' — '),
        ProjectCosts.formatMoney(schema.costOf(line)),
      ]);
      categoryRows.add(false);
    }
  }

  final tableRows = <pw.TableRow>[];
  for (var rowIndex = 0; rowIndex < rows.length; rowIndex++) {
    final row = rows[rowIndex];
    final cellWidths = [width * .22, width * .58, width * .20];
    final cells = <pw.Widget>[];
    for (var column = 0; column < row.length; column++) {
      final rendered = await _renderReportText(row[column], cellWidths[column] - 8, rowIndex == 0 ? 9 : 8);
      cells.add(pw.Container(
        width: cellWidths[column],
        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        alignment: pw.Alignment.centerRight,
        child: rendered,
      ));
    }
    tableRows.add(pw.TableRow(
      decoration: rowIndex == 0
          ? const pw.BoxDecoration(color: PdfColor.fromInt(0xffdbe3f3))
          : categoryRows[rowIndex]
              ? const pw.BoxDecoration(color: PdfColor.fromInt(0xfff2f4f8))
              : null,
      children: cells,
    ));
  }
  return pw.Table(
    border: pw.TableBorder.all(color: const PdfColor.fromInt(0xff87919e), width: .55),
    columnWidths: {0: pw.FixedColumnWidth(width * .22), 1: pw.FixedColumnWidth(width * .58), 2: pw.FixedColumnWidth(width * .20)},
    defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
    children: tableRows,
  );
}

const _reportFontFamily = 'DailyCostReportKufi';
Future<void>? _reportFont;
Future<pw.Font>? _webReportFont;

final Map<String, Future<Uint8List>> _renderedReportLines = {};

Future<pw.Widget> _renderReportText(String text, double width, double size) async {
  if (kIsWeb) {
    final font = await (_webReportFont ??= rootBundle
        .load('assets/fonts/NotoKufiArabic-Regular.ttf')
        .then((data) => pw.Font.ttf(data)));
    return pw.Text(
      text,
      textDirection: pw.TextDirection.rtl,
      textAlign: pw.TextAlign.right,
      style: pw.TextStyle(font: font, fontSize: size),
    );
  }
  // PdfPreview may invoke its build callback more than once (for example when
  // switching between preview and print). Reusing the shaped raster prevents
  // expensive Flutter canvas work from making the preview appear stuck.
  final cacheKey = '${width.toStringAsFixed(2)}|$size|$text';
  final png = await (_renderedReportLines[cacheKey] ??= _renderReportLinePng(text, width, size));
  final painter = TextPainter(
    text: TextSpan(text: text, style: TextStyle(
      fontFamily: _reportFontFamily,
      fontFamilyFallback: const ['Roboto'],
      fontSize: size,
    )),
    textDirection: TextDirection.rtl,
  )..layout(maxWidth: width);
  final result = pw.Align(
    alignment: pw.Alignment.centerRight,
    child: pw.Image(
      pw.MemoryImage(png),
      width: painter.width,
      height: painter.height,
    ),
  );
  painter.dispose();
  return result;
}

Future<Uint8List> _renderReportLinePng(String text, double width, double size) async {
  const scale = 3.0; // 216 dpi at PDF point size.
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        color: Colors.black,
        fontFamily: _reportFontFamily,
        fontFamilyFallback: const ['Roboto'],
        fontSize: size,
      ),
    ),
    textAlign: TextAlign.right,
    textDirection: TextDirection.rtl,
  );
  try {
    painter.layout(maxWidth: width);
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)..scale(scale);
    painter.paint(canvas, ui.Offset.zero);
    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(
        (painter.width * scale).ceil(),
        (painter.height * scale).ceil(),
      );
      try {
        final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        return png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes);
      } finally {
        image.dispose();
      }
    } finally {
      picture.dispose();
    }
  } finally {
    painter.dispose();
  }
}

String _itemName(Map<String, dynamic> item) {
  final name = (item['itemDefinitionName'] ?? item['name'] ?? '').toString().trim();
  return name.isEmpty ? 'بند بدون اسم' : name;
}
