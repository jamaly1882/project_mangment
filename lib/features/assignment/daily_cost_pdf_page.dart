import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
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
  final kufi = pw.Font.ttf(
    await rootBundle.load('assets/fonts/NotoKufiArabic-Bold.ttf'),
  );
  // Amiri supplies joined forms and Latin characters absent from Noto Kufi.
  final fallback = pw.Font.ttf(
    await rootBundle.load('assets/fonts/Amiri-Bold.ttf'),
  );
  final doc = pw.Document(
    title: 'تقرير تكاليف بنود المشروع',
    theme: pw.ThemeData.withFont(
      base: kufi,
      bold: kufi,
      fontFallback: [fallback],
    ),
  );
  final sorted = [...items]..sort((a, b) => _itemName(a).compareTo(_itemName(b)));
  final date = '${generatedAt.year}/${generatedAt.month.toString().padLeft(2, '0')}/${generatedAt.day.toString().padLeft(2, '0')} ${generatedAt.hour.toString().padLeft(2, '0')}:${generatedAt.minute.toString().padLeft(2, '0')}';
  final total = sorted.fold<double>(0, (sum, item) => sum + ProjectCosts.actualTotalOf(item));
  doc.addPage(pw.MultiPage(
    pageFormat: format,
    maxPages: 1000,
    textDirection: pw.TextDirection.rtl,
    margin: const pw.EdgeInsets.all(30),
    build: (context) => [
      pw.Text('تقرير تكاليف بنود المشروع', style: pw.TextStyle(font: kufi, fontSize: 18)),
      pw.SizedBox(height: 8),
      pw.Text('المشروع: $projectName'),
      pw.Text('تاريخ إنشاء التقرير: $date'),
      pw.Text('التكاليف الفعلية الحالية وقت إنشاء التقرير، وليست حركة يوم محدد.', style: const pw.TextStyle(fontSize: 9)),
      pw.SizedBox(height: 12),
      if (sorted.isEmpty) pw.Text('لا توجد بنود لهذا المشروع.'),
      for (final item in sorted) ...[
        pw.Header(level: 2, text: _itemName(item)),
        for (final category in ProjectCosts.categories)
          ..._categoryWidgets(item, category),
        pw.Text('إجمالي البند: ${ProjectCosts.formatMoney(ProjectCosts.actualTotalOf(item))}', style: pw.TextStyle(font: kufi)),
        pw.Divider(),
      ],
      pw.SizedBox(height: 10),
      pw.Text('إجمالي تكاليف البنود الفعلية: ${ProjectCosts.formatMoney(total)}', style: pw.TextStyle(font: kufi, fontSize: 13)),
    ],
  ));
  return doc.save();
}

String _itemName(Map<String, dynamic> item) {
  final name = (item['itemDefinitionName'] ?? item['name'] ?? '').toString().trim();
  return name.isEmpty ? 'بند بدون اسم' : name;
}

List<pw.Widget> _categoryWidgets(Map<String, dynamic> item, CostCategory category) {
  final schema = CostLineSchema.ordered.firstWhere((s) => s.kind.categoryKey == category.key);
  final lines = CostLines.fromData(item, actual: true)[schema.kind];
  return [
    pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 3),
      child: pw.Row(children: [
        pw.Expanded(child: pw.Text(category.shortLabel)),
        pw.Text(ProjectCosts.formatMoney(ProjectCosts.actualBreakdownOf(item)[category.key] ?? 0)),
      ]),
    ),
    for (final line in lines.where((line) => line[CostLineSchema.excludedKey] != true))
      pw.Padding(
        padding: const pw.EdgeInsets.only(right: 12, bottom: 4),
        child: pw.Text(
          '${schema.describe(line)} — '
          '${schema.fields.where((field) => field.key != schema.titleKey && line[field.key] != null).map((field) => '${field.label.replaceAll('*', '').trim()}: ${line[field.key]}').join('، ')}'
          ' — التكلفة: ${ProjectCosts.formatMoney(schema.costOf(line))}',
          style: const pw.TextStyle(fontSize: 9),
        ),
      ),
  ];
}
