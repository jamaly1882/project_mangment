import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../core/utils/arabic_pdf.dart';
import '../../core/utils/cost_lines.dart';
import '../../core/utils/costs.dart';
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
  // نص متجهي مضمّن بخط Amiri على الويب وبقية المنصات؛ لا حاجة لتحويل السطور
  // إلى صور أو لتشكيل الحروف يدوياً لأن pdf/bidi تتولى ذلك مع TextDirection.rtl.
  final fonts = await ArabicPdfFonts.load();
  final name = cleanArabicPdfText(
    projectName,
    placeholder: 'مشروع بدون اسم',
  );
  final sorted = [...items]
    ..sort((a, b) => _itemName(a).compareTo(_itemName(b)));
  final total = sorted.fold<double>(
    0,
    (sum, item) => sum + ProjectCosts.actualTotalOf(item),
  );
  const margin = 28.0;
  final doc = pw.Document(title: 'تقرير تكاليف بنود المشروع');

  doc.addPage(pw.MultiPage(
    pageFormat: format,
    textDirection: pw.TextDirection.rtl,
    theme: fonts.theme,
    maxPages: 1000,
    margin: const pw.EdgeInsets.all(margin),
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    footer: fonts.pageFooter,
    build: (_) => [
      fonts.text('تقرير تكاليف بنود المشروع', size: 17, isBold: true),
      pw.SizedBox(height: 4),
      fonts.text('المشروع: $name', size: 11.5, isBold: true),
      fonts.text(
        'تاريخ إنشاء التقرير: ${formatPdfDateTime(generatedAt)}',
        size: 10,
      ),
      fonts.text(
        'التكاليف الفعلية الحالية وقت إنشاء التقرير، وليست حركة يوم محدد.',
        size: 9,
        color: ArabicPdfFonts.mutedColor,
      ),
      pw.SizedBox(height: 8),
      if (sorted.isEmpty)
        pw.Container(
          padding: const pw.EdgeInsets.all(12),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: _costBorderColor, width: .6),
          ),
          child: fonts.text(
            'لا توجد بنود لهذا المشروع.',
            size: 11,
            align: pw.TextAlign.center,
          ),
        ),
      for (final item in sorted) ...[
        pw.SizedBox(height: 4),
        fonts.text(_itemName(item), size: 13, isBold: true),
        pw.SizedBox(height: 4),
        _buildItemCostTable(fonts, item),
        pw.Padding(
          padding: const pw.EdgeInsets.only(top: 4),
          child: fonts.text(
            'إجمالي البند: '
            '${ProjectCosts.formatMoney(ProjectCosts.actualTotalOf(item))}',
            size: 10.5,
            isBold: true,
          ),
        ),
        pw.SizedBox(height: 4),
        pw.Divider(color: _costBorderColor, thickness: .6),
      ],
      if (sorted.isNotEmpty) ...[
        pw.SizedBox(height: 4),
        pw.Container(
          color: const PdfColor.fromInt(0xffedf1f7),
          padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: fonts.text(
            'إجمالي تكاليف البنود الفعلية: ${ProjectCosts.formatMoney(total)}',
            size: 12,
            isBold: true,
          ),
        ),
      ],
    ],
  ));
  return doc.save();
}

const _costBorderColor = PdfColor.fromInt(0xff87919e);
const _costHeaderColor = PdfColor.fromInt(0xffdbe3f3);
const _costSummaryColor = PdfColor.fromInt(0xfff2f4f8);

pw.Widget _buildItemCostTable(
  ArabicPdfFonts fonts,
  Map<String, dynamic> item,
) {
  final breakdown = ProjectCosts.actualBreakdownOf(item);
  final actualLines = CostLines.fromData(item, actual: true);

  pw.Widget cell(
    String value, {
    double size = 9,
    bool isBold = false,
  }) =>
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 3.5),
        child: fonts.text(value, size: size, isBold: isBold),
      );

  final tableRows = <pw.TableRow>[
    pw.TableRow(
      decoration: const pw.BoxDecoration(color: _costHeaderColor),
      children: rtlTableColumns(<pw.Widget>[
        cell('التصنيف', size: 9.5, isBold: true),
        cell('البيان والتفاصيل', size: 9.5, isBold: true),
        cell('التكلفة', size: 9.5, isBold: true),
      ]),
    ),
  ];

  for (final schema in CostLineSchema.ordered) {
    final category = ProjectCosts.categories.firstWhere(
      (entry) => entry.key == schema.kind.categoryKey,
    );
    tableRows.add(pw.TableRow(
      decoration: const pw.BoxDecoration(color: _costSummaryColor),
      children: rtlTableColumns(<pw.Widget>[
        cell(category.shortLabel, size: 9, isBold: true),
        cell('إجمالي التصنيف', size: 9, isBold: true),
        cell(
          ProjectCosts.formatMoney(breakdown[category.key] ?? 0),
          size: 9,
          isBold: true,
        ),
      ]),
    ));

    for (final line in actualLines[schema.kind]) {
      if (line[CostLineSchema.excludedKey] == true) continue;
      final details = schema.fields
          .where((field) => field.key != schema.titleKey)
          .map((field) => _costDetailEntry(field, line[field.key]))
          .where((entry) => entry.isNotEmpty)
          .join('، ');
      final description = cleanArabicPdfText(
        [schema.describe(line), if (details.isNotEmpty) details].join(' — '),
      );
      tableRows.add(pw.TableRow(
        children: rtlTableColumns(<pw.Widget>[
          cell(category.shortLabel, size: 8.5),
          cell(description, size: 8.5),
          cell(ProjectCosts.formatMoney(schema.costOf(line)), size: 8.5),
        ]),
      ));
    }
  }

  return pw.Table(
    border: pw.TableBorder.all(color: _costBorderColor, width: .55),
    // pw.Table يرسم الفهرس 0 يساراً؛ rtlTableColumns يجعل «التصنيف» في اليمين.
    columnWidths: rtlTableColumnWidths(const <pw.TableColumnWidth>[
      pw.FlexColumnWidth(20),
      pw.FlexColumnWidth(56),
      pw.FlexColumnWidth(24),
    ]),
    defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
    children: tableRows,
  );
}

String _costDetailEntry(CostLineField field, dynamic raw) {
  if (raw == null) return '';
  final value = raw is num
      ? ProjectCosts.formatNumber(raw.toDouble())
      : cleanArabicPdfText(raw);
  if (value.isEmpty) return '';
  final label = cleanArabicPdfText(field.label.replaceAll('*', ''));
  return '$label: $value';
}

String _itemName(Map<String, dynamic> item) {
  final name = cleanArabicPdfText(
    item['itemDefinitionName'] ?? item['name'],
  );
  return name.isEmpty ? 'بند بدون اسم' : name;
}
