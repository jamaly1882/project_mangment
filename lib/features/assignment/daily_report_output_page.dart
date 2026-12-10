import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../../core/theme/app_colors.dart';
import 'daily_report_template_data.dart';
import 'daily_site_report_pdf.dart';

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

/// عرض «نموذج التقرير الفني اليومي» بنفس جداول الملف المطبوع.
class DailyReportOutputPage extends StatelessWidget {
  const DailyReportOutputPage({super.key, required this.reportId});

  final String reportId;

  Future<DailyReportTemplateData> _load() async {
    final snapshot = await FirebaseFirestore.instance
        .collection('daily_site_reports')
        .doc(reportId)
        .get();
    if (!snapshot.exists) throw StateError('التقرير غير موجود');
    return DailyReportTemplateData.load(snapshot.data() ?? <String, dynamic>{}, reportId);
  }

  Future<void> _printPdf(BuildContext context, DailyReportTemplateData data) async {
    try {
      final bytes = await buildDailySiteReportPdf(data);
      await Printing.layoutPdf(
        name: 'التقرير الفني اليومي.pdf',
        onLayout: (_) async => bytes,
      );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('تعذر إنشاء ملف PDF: $error', textDirection: TextDirection.rtl),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xffeef1f5),
        appBar: AppBar(
          title: const Text('التقرير الفني اليومي'),
          centerTitle: true,
          actions: [
            Builder(
              builder: (context) => IconButton(
                tooltip: 'طباعة أو حفظ PDF',
                icon: const Icon(Icons.picture_as_pdf_outlined),
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  try {
                    final data = await _load();
                    if (!context.mounted) return;
                    await _printPdf(context, data);
                  } catch (error) {
                    messenger.showSnackBar(SnackBar(
                      content: Text('تعذر فتح التقرير: $error', textDirection: TextDirection.rtl),
                    ));
                  }
                },
              ),
            ),
          ],
        ),
        body: FutureBuilder<DailyReportTemplateData>(
          future: _load(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError || !snapshot.hasData) {
              return const Center(child: Text('تعذر فتح التقرير المطلوب.'));
            }
            return _TemplatePreview(data: snapshot.data!);
          },
        ),
      ),
    );
  }
}

// ============================================================
// معاينة النموذج على الشاشة
// ============================================================

class _TemplatePreview extends StatelessWidget {
  const _TemplatePreview({required this.data});

  final DailyReportTemplateData data;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(10, 12, 10, 24),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 980),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _coverBlock(),
                const SizedBox(height: 12),
                _paper(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _stateBlock(),
                      const SizedBox(height: 8),
                      _blueBanner(
                        'التقرير الفني اليومي و بيان العمالة والمعدات والمواد '
                        'والتقييم العام للأعمال المنجزة والأنشطة المرافقة لسير تنفيذ المشروع',
                      ),
                      const SizedBox(height: 8),
                      _infoTable(),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                _paperSection(
                  title: 'أولاً : ملخص بكميات الأعمال المنفذة ونسب الإنجاز لبنود المشروع :',
                  color: const Color(0xfff8ecc2),
                  child: _boqTable(),
                ),
                const SizedBox(height: 12),
                _paperSection(
                  title: 'ثانياً : ملخص بالأعمال التفصيلية المنفذة لبنود المشروع :',
                  color: const Color(0xfff8ecc2),
                  child: _worksTable(),
                ),
                if (data.notes.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _paperSection(
                    title: 'ملاحظات التقرير',
                    color: const Color(0xffefe9da),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      child: Text(data.notes, style: const TextStyle(height: 1.6, fontSize: 12)),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                _paper(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _stateBlock(),
                      const SizedBox(height: 8),
                      _blueBanner(
                        'بيان العمالة والمعدات والمواد الموردة والمحروقات وأنشطة التنفيذ اليومية',
                      ),
                      const SizedBox(height: 8),
                      _compactInfoRow(),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                _paperSection(
                  title: 'العماله والمعدات',
                  color: const Color(0xffefe9da),
                  child: Column(children: [
                    _laborStatsTable(),
                    const SizedBox(height: 8),
                    _equipmentTable(),
                  ]),
                ),
                const SizedBox(height: 12),
                _paperSection(
                  title: 'المواد الموردة مخزنياً ومصروفاتها (يومية - سابقة - تراكمية) والمتبقي',
                  color: const Color(0xfff8ecc2),
                  child: _materialsTable(),
                ),
                const SizedBox(height: 12),
                _paperSection(
                  title: 'بيان كميات المحروقات (الديزل - لتر): السابقة والحالية والتراكمية لجميع المعدات',
                  color: const Color(0xfff8ecc2),
                  child: _fuelTable(),
                ),
                const SizedBox(height: 12),
                _paperSection(
                  title: 'اسماء العمالين في الموقع وساعات العمل',
                  color: const Color(0xffddebd2),
                  child: _workersTable(),
                ),
                const SizedBox(height: 12),
                _paper(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _stateBlock(),
                      const SizedBox(height: 8),
                      _blueBanner('صور فوتوغرافية توضح الأعمال المنفذة في الموقع'),
                      const SizedBox(height: 8),
                      _photos(),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                _signaturesRow(),
                const SizedBox(height: 8),
                Text(
                  'تم إنشاء المعاينة بتاريخ ${DateTime.now().year}/${DateTime.now().month.toString().padLeft(2, '0')}/${DateTime.now().day.toString().padLeft(2, '0')}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.textSecondary, fontSize: 10),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ----------------------------------------------------------
  // عناصر مشتركة
  // ----------------------------------------------------------

  Widget _paper({required Widget child}) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: const Color(0xff596579), width: 1.1),
        ),
        child: child,
      );

  Widget _paperSection({required String title, required Color color, required Widget child}) =>
      Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: const Color(0xff596579), width: 1.1),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            color: color,
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
            child: Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
          ),
          const SizedBox(height: 6),
          child,
        ]),
      );

  Widget _blueBanner(String text) => Container(
        color: const Color(0xffd9e2f3),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xff173b68)),
        ),
      );

  Widget _logoImage({double width = 56, double height = 40}) => Image.asset(
        'assets/icon/roads_authority_logo.png',
        width: width,
        height: height,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      );

  Widget _stateBlock() => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('الجمهورية اليمنية', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xff173b68))),
                Text('محافظة ${data.governorate}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xff173b68))),
                const Text('الوحدة التنفيذية لصيانة الطرق والأماكن العامة', style: TextStyle(fontSize: 11, color: Color(0xff173b68))),
              ],
            ),
          ),
          _logoImage(),
        ],
      );

  /// صفحة الغلاف كما في النموذج: اسم المشروع والتقرير اليومي والشعار.
  Widget _coverBlock() => _paper(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _stateBlock(),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              decoration: BoxDecoration(
                border: Border.all(color: const Color(0xff173b68), width: 1.4),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Column(children: [
                Text(
                  data.projectName,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xff173b68), height: 1.5),
                ),
                if (data.district.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    'مديرية ${data.district}',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: Color(0xff173b68)),
                  ),
                ],
              ]),
            ),
            const SizedBox(height: 16),
            Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 7),
                decoration: BoxDecoration(
                  color: const Color(0xff173b68),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: const Text('التقرير اليومي', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.white)),
              ),
            ),
            const SizedBox(height: 14),
            Center(child: _logoImage(width: 150, height: 104)),
            const SizedBox(height: 12),
            const Text(
              'الوحدة التنفيذية لصيانة الطرق والأماكن العامة',
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xff173b68)),
            ),
            const SizedBox(height: 6),
            Text(
              'محافظة ${data.governorate}',
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xffe8871e)),
            ),
          ],
        ),
      );

  Widget _cell(String value, {bool bold = false, Color? background, double size = 10}) =>
      Container(
        color: background,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
        child: Text(
          value.isEmpty ? '—' : value,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: size, fontWeight: bold ? FontWeight.bold : FontWeight.normal),
        ),
      );

  Widget _label(String value) => _cell(value, bold: true, background: const Color(0xffe7edf8), size: 10);

  Widget _infoTable() => Column(children: [
        _gridTable(
          columnWidths: const {0: 6, 1: 11, 2: 7, 3: 12, 4: 8, 5: 12, 6: 6, 7: 10},
          rows: [
            TableRow(children: [
              _label('اليوم :'),
              _cell(data.weekday),
              _label('التاريخ :'),
              _cell(data.dateText),
              _label('الموافق :'),
              _cell(data.hijriText),
              _label('العدد :'),
              _cell('( ${data.reportNumber} )'),
            ]),
          ],
        ),
        _gridTable(
          columnWidths: const {0: 12, 1: 88},
          rows: [
            TableRow(children: [
              _label('اسم المشروع'),
              _cell(data.projectName, size: 10),
            ]),
          ],
        ),
        _gridTable(
          columnWidths: const {0: 9, 1: 26, 2: 9, 3: 22, 4: 9, 5: 13},
          rows: [
            TableRow(children: [
              _label('المديرية :'),
              _cell(data.district.isEmpty ? '—' : data.district),
              _label('قيمة العقد'),
              _cell(data.contractValue > 0 ? '${templateMoney(data.contractValue)} ريال' : '—'),
              _label('مدة العقد'),
              _cell(data.contractDuration > 0 ? '${data.contractDuration.round()} يوم' : '—'),
            ]),
          ],
        ),
      ]);

  Widget _compactInfoRow() => _gridTable(
        columnWidths: const {0: 6, 1: 11, 2: 7, 3: 12, 4: 6, 5: 10, 6: 12, 7: 36},
        rows: [
          TableRow(children: [
            _label('اليوم :'),
            _cell(data.weekday),
            _label('التاريخ :'),
            _cell(data.dateText),
            _label('العدد :'),
            _cell('( ${data.reportNumber} )'),
            _label('اسم المشروع'),
            _cell(data.projectName, size: 9),
          ]),
        ],
      );

  /// جدول بعرض أعمدة نسبية (بالنسبة للمئة) مع تمرير أفقي على الشاشات الضيقة.
  Widget _gridTable({
    required Map<int, int> columnWidths,
    required List<TableRow> rows,
    double minWidth = 860,
  }) {
    final total = columnWidths.values.fold<int>(0, (a, b) => a + b);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: minWidth),
        child: Table(
          border: TableBorder.all(color: const Color(0xff87919e), width: .7),
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          columnWidths: {
            for (final entry in columnWidths.entries)
              entry.key: FlexColumnWidth(entry.value / total * 10),
          },
          children: rows,
        ),
      ),
    );
  }

  List<TableRow> _tableRows(List<String> headers, List<List<String>> rows) => [
        TableRow(
          decoration: const BoxDecoration(color: Color(0xffedf1f7)),
          children: [for (final header in headers) _cell(header, bold: true, size: 9)],
        ),
        if (rows.isEmpty)
          TableRow(children: [
            _cell('لا توجد بيانات مسجلة', size: 9),
            for (var i = 1; i < headers.length; i++) _cell('—', size: 9),
          ])
        else
          for (final row in rows)
            TableRow(children: [
              for (var i = 0; i < headers.length; i++)
                _cell(i < row.length ? row[i] : '—', size: 9),
            ]),
      ];

  // ----------------------------------------------------------
  // جداول النموذج
  // ----------------------------------------------------------

  Widget _boqTable() {
    const headers = <String>[
      'م',
      'تفاصيل وبيانات البند',
      'الوحدة',
      'سعر الوحدة',
      'الكمية التعاقدية',
      'الكمية المنفذة سابقا',
      'الكمية المنفذة الحالية',
      'قيمة المنفذ حاليا',
      'الإجمالي الكلي للاعمال',
      'أجمالي قيمة الأعمال المنفذة',
      'نسبة الإنجاز للبند',
      'ملاحظات',
    ];
    final rows = <List<String>>[
      for (final row in data.boqRows)
        <String>[
          '${row.number}',
          row.description,
          row.unit,
          templateMoney(row.unitPrice),
          templateQty(row.contractQuantity),
          templateQty(row.previousQuantity),
          templateQty(row.currentQuantity),
          templateMoney(row.currentValue),
          templateQty(row.totalQuantity),
          templateMoney(row.totalValue),
          templatePercent(row.achievement * 100),
          row.notes,
        ],
      <String>[
        '',
        'اجمالي قيمة الأعمال المنجزة في المشروع',
        '',
        '',
        '',
        '',
        '',
        templateMoney(data.totalCurrentValue),
        templateQty(data.totalExecutedQuantity),
        templateMoney(data.totalExecutedValue),
        '',
        '',
      ],
      <String>[
        '',
        'نسبة الإنجاز',
        '',
        '',
        '',
        '',
        '',
        templatePercent(data.todayAchievementByValue * 100),
        templatePercent(data.achievementByQuantity * 100),
        templatePercent(data.achievementByValue * 100),
        '',
        '',
      ],
    ];
    return _gridTable(
      columnWidths: const {
        0: 35, 1: 380, 2: 55, 3: 90, 4: 105, 5: 105,
        6: 105, 7: 90, 8: 100, 9: 110, 10: 85, 11: 120,
      },
      rows: _tableRows(headers, rows),
      minWidth: 1380,
    );
  }

  Widget _worksTable() {
    final works = data.workRows;
    final half = (works.length + 1) ~/ 2;
    final rows = <List<String>>[
      for (var i = 0; i < half; i++)
        <String>[
          '${i + 1}',
          works[i].description,
          works[i].itemNumber,
          i + half < works.length ? '${i + half + 1}' : '',
          i + half < works.length ? works[i + half].description : '',
          i + half < works.length ? works[i + half].itemNumber : '',
        ],
    ];
    return _gridTable(
      columnWidths: const {0: 40, 1: 400, 2: 80, 3: 40, 4: 400, 5: 80},
      rows: _tableRows(
        const ['م', 'وصف العمل', 'رقم البند', 'م', 'وصف العمل', 'رقم البند'],
        rows,
      ),
      minWidth: 1040,
    );
  }

  Widget _laborStatsTable() => _gridTable(
        columnWidths: const {0: 70, 1: 30},
        rows: _tableRows(
          const ['البيان', 'العدد'],
          [
            ['عدد العمالة / الكادر التنفيذي', '${data.laborCount}'],
            ['عدد السائقين', '${data.driversCount}'],
            ['المعدات التي تم العمل بها', '${data.activeEquipmentCount}'],
            ['الكادر المشرف', '${data.supervisorsCount}'],
            ['مهندس مساح', '${data.surveyorsCount}'],
          ],
        ),
      );

  Widget _equipmentTable() => _gridTable(
        columnWidths: const {0: 60, 1: 300, 2: 240, 3: 200, 4: 100},
        rows: _tableRows(
          const ['م', 'المعدة', 'الوصف', 'ساعات العمل / الاستهلاك', 'الحضور'],
          [
            for (var i = 0; i < data.equipment.length; i++)
              [
                '${i + 1}',
                data.equipment[i].name,
                data.equipment[i].detail,
                data.equipment[i].hours,
                data.equipment[i].present ? 'نعم' : 'لا',
              ],
          ],
        ),
      );

  Widget _workersTable() => _gridTable(
        columnWidths: const {0: 50, 1: 280, 2: 200, 3: 110, 4: 200, 5: 120},
        rows: _tableRows(
          const ['م', 'الاسم', 'المهنة', 'الحضور', 'المعدة', 'ساعات العمل'],
          [
            for (var i = 0; i < data.workers.length; i++)
              [
                '${i + 1}',
                data.workers[i].name,
                data.workers[i].profession,
                data.workers[i].present ? 'TRUE' : 'FALSE',
                data.workers[i].equipment,
                data.workers[i].hours,
              ],
          ],
        ),
      );

  Widget _materialsTable() {
    final materials = data.materials;
    if (materials.isEmpty) {
      return _gridTable(
        columnWidths: const {0: 60, 1: 40},
        rows: _tableRows(const ['البيان', 'الوحدة'], const []),
      );
    }
    final headers = <String>['البيان', for (final material in materials) material.name];
    final widths = <int, int>{0: 160, for (var i = 0; i < materials.length; i++) i + 1: 90};
    List<String> valuesOf(String label, double Function(TemplateMaterialColumn) pick) =>
        <String>[label, for (final material in materials) templateQty(pick(material))];
    return _gridTable(
      columnWidths: widths,
      rows: _tableRows(
        headers,
        [
          <String>['الوحدة', for (final material in materials) material.unit],
          valuesOf('كميات موردة مخزنياً', (m) => m.supplied),
          valuesOf('مصروفات سابقة', (m) => m.previous),
          valuesOf('مصروفات يومية', (m) => m.daily),
          valuesOf('مصروفات تراكمية', (m) => m.cumulative),
          valuesOf('المتبقي بالمخزن', (m) => m.remaining),
        ],
      ),
      minWidth: 160.0 + 90.0 * materials.length,
    );
  }

  Widget _fuelTable() => _gridTable(
        columnWidths: const {0: 400, 1: 200, 2: 200, 3: 200},
        rows: _tableRows(
          const ['المعدة', 'السابقة (لتر)', 'الحالية (لتر)', 'التراكمية (لتر)'],
          [
            for (final row in data.fuelRows)
              [
                row.equipment,
                templateQty(row.previous),
                templateQty(row.current),
                templateQty(row.cumulative),
              ],
          ],
        ),
      );

  Widget _photos() {
    final urls = data.photoUrls;
    if (urls.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(18),
        child: const Text('لا توجد صور مرفقة بهذا التقرير.', textAlign: TextAlign.center),
      );
    }
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: urls.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 6,
        mainAxisSpacing: 6,
        childAspectRatio: 1.5,
      ),
      itemBuilder: (context, index) => Image.network(
        urls[index],
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => const Center(child: Icon(Icons.broken_image_outlined)),
      ),
    );
  }

  Widget _signaturesRow() => Row(children: [
        Expanded(child: _signatureCell('المهندس المنفذ', data.engineerName)),
        const SizedBox(width: 10),
        Expanded(child: _signatureCell('ضابط القطاع', data.sectorOfficer)),
      ]);

  Widget _signatureCell(String title, String name) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: const Color(0xff87919e)),
        ),
        child: Column(children: [
          Text(title, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Text('م/ $name', style: const TextStyle(fontSize: 11)),
          const Divider(height: 16),
          const Text('الاسم والتوقيع', style: TextStyle(fontSize: 9, color: AppColors.textSecondary)),
        ]),
      );
}
