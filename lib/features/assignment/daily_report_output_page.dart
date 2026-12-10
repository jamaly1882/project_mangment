import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/costs.dart';
import 'daily_site_report_pdf.dart';
import '../../core/widgets/supervisor_cost_report_card.dart';

/// سجل التقارير اليومية المحفوظة؛ يفتح التقرير بصيغة عرض منظمة قابلة للطباعة.
class DailyReportArchivePage extends StatelessWidget {
  const DailyReportArchivePage({super.key, this.projectIds = const <String>[]});

  final List<String> projectIds;

  DateTime? _date(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  String _dateText(DateTime? date) => date == null
      ? 'تاريخ غير محدد'
      : '${date.year}/${date.month.toString().padLeft(2, '0')}/${date.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('تقارير الموقع المحفوظة'), centerTitle: true),
        body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance.collection('daily_site_reports').snapshots(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(child: Text('تعذر تحميل التقارير:\n${snapshot.error}', textAlign: TextAlign.center));
            }
            final allowed = projectIds.toSet();
            final docs = (snapshot.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[])
                .where((doc) => allowed.isEmpty || allowed.contains((doc.data()['projectId'] ?? '').toString()))
                .toList()
              ..sort((a, b) {
                final ad = _date(a.data()['reportDate']) ?? DateTime(1970);
                final bd = _date(b.data()['reportDate']) ?? DateTime(1970);
                return bd.compareTo(ad);
              });
            if (docs.isEmpty) return const Center(child: Text('لا توجد تقارير موقع محفوظة بعد.'));
            return ListView.separated(
              padding: const EdgeInsets.all(14),
              itemCount: docs.length,
              separatorBuilder: (_, __) => const SizedBox(height: 9),
              itemBuilder: (context, index) {
                final doc = docs[index];
                final data = doc.data();
                return Card(
                  child: ListTile(
                    leading: const CircleAvatar(backgroundColor: Color(0xffe8f0fb), child: Icon(Icons.description_outlined, color: AppColors.primary)),
                    title: Text((data['projectName'] ?? 'مشروع بدون اسم').toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text('${_dateText(_date(data['reportDate']))}  •  ${(data['photoUrls'] as List<dynamic>? ?? const []).length} صور'),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => DailyReportOutputPage(reportId: doc.id))),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

/// إخراج التقرير اليومي كتقرير ميداني متعدد الأقسام شبيه بالنموذج المرفق.
class DailyReportOutputPage extends StatelessWidget {
  const DailyReportOutputPage({super.key, required this.reportId});

  final String reportId;

  DateTime? _date(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  String _dateText(DateTime? date) => date == null
      ? '—'
      : '${date.year}/${date.month.toString().padLeft(2, '0')}/${date.day.toString().padLeft(2, '0')}';

  List<Map<String, dynamic>> _rows(dynamic value) => value is List
      ? value.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList()
      : <Map<String, dynamic>>[];

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xffeef1f5),
        appBar: AppBar(
          title: const Text('إخراج التقرير اليومي'),
          centerTitle: true,
          actions: [
            IconButton(
              tooltip: 'طباعة أو حفظ PDF',
              icon: const Icon(Icons.picture_as_pdf_outlined),
              onPressed: () => _printPdf(context),
            ),
          ],
        ),
        body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance.collection('daily_site_reports').doc(reportId).snapshots(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
            if (snapshot.hasError || !snapshot.hasData || !snapshot.data!.exists) {
              return const Center(child: Text('تعذر فتح التقرير المطلوب.'));
            }
            final data = snapshot.data!.data() ?? <String, dynamic>{};
            final reportDate = _date(data['reportDate']);
            final projectId = (data['projectId'] ?? '').toString().trim();
            final workers = _rows(data['workers']);
            final equipment = _rows(data['equipment']);
            final materials = _rows(data['materials']);
            final photos = (data['photoUrls'] as List<dynamic>? ?? const []).map((value) => value.toString()).toList();
            final supervisorCostItems = _rows(data['supervisorCostItems']);
            final costSummary = data['supervisorCostSummary'] is Map
                ? Map<String, dynamic>.from(data['supervisorCostSummary'] as Map)
                : <String, dynamic>{};
            final dailyCostChanges = _rows(data['supervisorCostChanges']);
            final dailyChangeRows = <List<String>>[
              for (final change in dailyCostChanges)
                [
                  _text(change['itemName']),
                  ProjectCosts.formatMoney(ProjectCosts.toDouble(change['amount'])),
                ],
            ];
            final costRows = <List<String>>[
              for (final item in supervisorCostItems)
                for (final line in _rows(item['lines']))
                  [
                    _text(item['itemName']),
                    _text(line['category']),
                    '${_text(line['description'])} • ${_text(line['quantityDescription'])}',
                    ProjectCosts.formatMoney(ProjectCosts.toDouble(line['cost'])),
                  ],
            ];
            return ListView(
              padding: const EdgeInsets.fromLTRB(10, 12, 10, 24),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 920),
                    child: Column(children: [
                      _paperHeader(data, _dateText(reportDate)),
                      const SizedBox(height: 12),
                      if (projectId.isNotEmpty && reportDate != null) ...[
                        SupervisorCostReportCard(
                          projectId: projectId,
                          start: DateTime(reportDate.year, reportDate.month, reportDate.day),
                          endExclusive: DateTime(reportDate.year, reportDate.month, reportDate.day + 1),
                          periodLabel: 'يوم التقرير',
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (data.containsKey('supervisorCostSummary')) ...[
                        _paperSection(
                        title: 'حركة تكاليف مشرف المشروع خلال يوم التقرير',
                        color: const Color(0xffdbe3f3),
                        child: Column(children: [
                          Padding(
                            padding: const EdgeInsets.all(10),
                            child: Text('إجمالي صافي التسجيل اليومي: ${ProjectCosts.formatMoney(ProjectCosts.toDouble(costSummary['dailyChange']))}', style: const TextStyle(fontWeight: FontWeight.bold)),
                          ),
                          _dataTable(
                            headers: const ['البند', 'صافي التغيير اليومي'],
                            rows: dailyChangeRows,
                            emptyText: 'لا توجد حركة تكلفة مسجلة في هذا اليوم',
                          ),
                        ]),
                      ),
                      const SizedBox(height: 10),
                      _paperSection(
                        title: 'تفاصيل التكاليف التي سجلها المشرف في يوم التقرير',
                        color: const Color(0xffc8dda8),
                        child: Column(children: [
                          Padding(
                            padding: const EdgeInsets.all(10),
                            child: Row(children: [
                              Expanded(child: Text('بنود التكاليف المسجلة: ${costSummary['dailyRecordedCount'] ?? 0}', style: const TextStyle(fontWeight: FontWeight.bold))),
                              Expanded(child: Text('الإجمالي التراكمي: ${ProjectCosts.formatMoney(ProjectCosts.toDouble(costSummary['actualTotal']))}', textAlign: TextAlign.left)),
                            ]),
                          ),
                          _dataTable(
                            headers: const ['البند', 'قسم التكلفة', 'التفاصيل والكمية', 'التكلفة'],
                            rows: costRows,
                            emptyText: 'لا توجد تكاليف فعلية مسجلة من مشرف المشروع',
                          ),
                        ]),
                      ),
                      const SizedBox(height: 10),
                      ],
                      _paperSection(
                        title: 'ملخص الأعمال المنفذة في الموقع',
                        color: const Color(0xffdbe3f3),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(13),
                          decoration: BoxDecoration(color: Colors.white, border: Border.all(color: const Color(0xff9ba6b6))),
                          child: Text((data['workDescription'] ?? '—').toString(), style: const TextStyle(height: 1.7, fontSize: 13)),
                        ),
                      ),
                      const SizedBox(height: 10),
                      _paperSection(
                        title: 'بيان العمالة وساعات العمل في الموقع',
                        color: const Color(0xffc8dda8),
                        child: _dataTable(
                          headers: const ['م', 'اسم العامل', 'المهنة / الصفة', 'ساعات العمل', 'الحضور'],
                          rows: [for (var i = 0; i < workers.length; i++) [
                            '${i + 1}', _text(workers[i]['name']), _text(workers[i]['detail']), _text(workers[i]['amount']), workers[i]['present'] == false ? 'غائب' : 'حاضر',
                          ]],
                          emptyText: 'لا توجد بيانات عمالة مسجلة',
                        ),
                      ),
                      const SizedBox(height: 10),
                      _paperSection(
                        title: 'بيان الآليات والمعدات',
                        color: const Color(0xffd9a36f),
                        child: _dataTable(
                          headers: const ['م', 'اسم المعدة', 'العدد', 'ساعات التشغيل'],
                          rows: [for (var i = 0; i < equipment.length; i++) ['${i + 1}', _text(equipment[i]['name']), _text(equipment[i]['detail']), _text(equipment[i]['amount'])]],
                          emptyText: 'لا توجد معدات مسجلة',
                        ),
                      ),
                      const SizedBox(height: 10),
                      _paperSection(
                        title: 'بيان المواد الواردة والمستخدمة',
                        color: const Color(0xffc8dda8),
                        child: _dataTable(
                          headers: const ['م', 'البيان', 'الوحدة', 'الكمية'],
                          rows: [for (var i = 0; i < materials.length; i++) ['${i + 1}', _text(materials[i]['name']), _text(materials[i]['detail']), _text(materials[i]['amount'])]],
                          emptyText: 'لا توجد مواد مسجلة',
                        ),
                      ),
                      const SizedBox(height: 10),
                      _paperSection(
                        title: 'ملاحظات واعتمادات',
                        color: const Color(0xffdbe3f3),
                        child: Column(children: [
                          Container(width: double.infinity, padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: Colors.white, border: Border.all(color: const Color(0xff9ba6b6))), child: Text((data['notes'] ?? 'لا توجد ملاحظات').toString(), style: const TextStyle(height: 1.6))),
                          const SizedBox(height: 10),
                          const Row(children: [Expanded(child: _SignatureCell(title: 'إعداد مشرف الموقع')), SizedBox(width: 10), Expanded(child: _SignatureCell(title: 'اعتماد مدير المشروع'))]),
                        ]),
                      ),
                      if (photos.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        _paperSection(
                          title: 'صور فوتوغرافية توضح الأعمال المنفذة في الموقع',
                          color: const Color(0xffdbe3f3),
                          child: GridView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: photos.length,
                            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, crossAxisSpacing: 6, mainAxisSpacing: 6, childAspectRatio: 1.35),
                            itemBuilder: (context, index) => Image.network(photos[index], fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Center(child: Icon(Icons.broken_image_outlined))),
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      Text('تم إنشاء التقرير بتاريخ ${DateTime.now().year}/${DateTime.now().month.toString().padLeft(2, '0')}/${DateTime.now().day.toString().padLeft(2, '0')}', textAlign: TextAlign.center, style: const TextStyle(color: AppColors.textSecondary, fontSize: 10)),
                    ]),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _printPdf(BuildContext context) async {
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('daily_site_reports')
          .doc(reportId)
          .get();
      if (!snapshot.exists) throw StateError('التقرير غير موجود');
      final bytes = await buildDailySiteReportPdf(snapshot.data() ?? {}, reportId);
      await Printing.layoutPdf(
        name: 'تقرير الموقع اليومي.pdf',
        onLayout: (_) async => bytes,
      );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('تعذر إنشاء ملف PDF: $error', textDirection: TextDirection.rtl),
      ));
    }
  }

  static String _text(dynamic value) {
    final text = (value ?? '').toString().trim();
    return text.isEmpty ? '—' : text;
  }

  Widget _paperHeader(Map<String, dynamic> data, String date) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white, border: Border.all(color: const Color(0xff596579), width: 1.2)),
      child: Column(children: [
        Row(children: [
          Container(width: 58, height: 58, decoration: BoxDecoration(color: const Color(0xffeef3fa), borderRadius: BorderRadius.circular(8)), child: const Icon(Icons.engineering_outlined, size: 36, color: AppColors.primary)),
          const SizedBox(width: 10),
          const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.center, children: [Text('التقرير الفني اليومي', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Color(0xff182b45))), SizedBox(height: 4), Text('بيان الأعمال والعمالة والمعدات والمواد والصور الميدانية', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: AppColors.textSecondary))])),
          const SizedBox(width: 10),
          Container(width: 58, height: 58, decoration: BoxDecoration(color: const Color(0xfff6f0e7), borderRadius: BorderRadius.circular(8)), child: const Icon(Icons.assignment_outlined, size: 32, color: Color(0xff9d6b2f))),
        ]),
        const SizedBox(height: 14),
        Table(
          border: TableBorder.all(color: const Color(0xff8b96a5)),
          columnWidths: const {0: FlexColumnWidth(1), 1: FlexColumnWidth(2), 2: FlexColumnWidth(1), 3: FlexColumnWidth(2)},
          children: [
            _infoRow('اسم المشروع', _text(data['projectName']), 'التاريخ', date),
            _infoRow('رقم التقرير', reportId.substring(0, reportId.length > 8 ? 8 : reportId.length), 'عدد الصور', '${(data['photoUrls'] as List<dynamic>? ?? const []).length}'),
          ],
        ),
      ]),
    );
  }

  TableRow _infoRow(String a, String b, String c, String d) => TableRow(children: [
        _infoCell(a, const Color(0xffe7edf8), bold: true),
        _infoCell(b, Colors.white),
        _infoCell(c, const Color(0xffe7edf8), bold: true),
        _infoCell(d, Colors.white),
      ]);

  Widget _infoCell(String value, Color color, {bool bold = false}) => Container(
        color: color,
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 9),
        child: Text(value, textAlign: TextAlign.center, style: TextStyle(fontSize: 11, fontWeight: bold ? FontWeight.bold : FontWeight.normal)),
      );

  Widget _paperSection({required String title, required Color color, required Widget child}) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: Colors.white, border: Border.all(color: const Color(0xff596579), width: 1.1)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(color: color, padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8), child: Text(title, textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
          child,
        ]),
      );

  Widget _dataTable({required List<String> headers, required List<List<String>> rows, required String emptyText}) {
    final dataRows = rows.isEmpty ? <List<String>>[[emptyText, ...List<String>.filled(headers.length - 1, '—')]] : rows;
    return Table(
      border: TableBorder.all(color: const Color(0xff87919e)),
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(decoration: const BoxDecoration(color: Color(0xffedf1f7)), children: headers.map((h) => _tableCell(h, bold: true)).toList()),
        ...dataRows.map((row) => TableRow(children: row.map((cell) => _tableCell(cell)).toList())),
      ],
    );
  }

  Widget _tableCell(String value, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 8),
        child: Text(value, textAlign: TextAlign.center, style: TextStyle(fontSize: 10, height: 1.3, fontWeight: bold ? FontWeight.bold : FontWeight.normal)),
      );
}

class _SignatureCell extends StatelessWidget {
  const _SignatureCell({required this.title});
  final String title;
  @override
  Widget build(BuildContext context) => Container(
        height: 76,
        padding: const EdgeInsets.all(9),
        decoration: BoxDecoration(color: Colors.white, border: Border.all(color: const Color(0xffa0a8b3))),
        child: Column(children: [Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold)), const Spacer(), const Divider(height: 1), const SizedBox(height: 5), const Text('الاسم والتوقيع', style: TextStyle(fontSize: 9, color: AppColors.textSecondary))]),
      );
}
