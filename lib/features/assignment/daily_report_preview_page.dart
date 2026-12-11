import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/costs.dart';
import '../../core/widgets/app_widgets.dart';
import 'daily_report_draft.dart';
import 'daily_report_template_data.dart';
import 'daily_site_report_pdf.dart';

/// معاينة «نموذج التقرير اليومي» مباشرةً من بيانات المشروع — قبل الحفظ.
///
/// تفتح من لوحة مشرف المشروع عند اختياره المشروع من أيقونة «التقرير اليومي»،
/// فتُعرض خمس صفحات مطابقة للملف المطبوع: الغلاف، جدول الكميات ونسب الإنجاز،
/// الأعمال التفصيلية والملاحظات، العمالة والمعدات والمواد، والمحروقات
/// وأسماء العاملين والصور.
class DailyReportPreviewPage extends StatefulWidget {
  const DailyReportPreviewPage({
    super.key,
    required this.projectId,
    required this.projectName,
    this.date,
    this.draft = const <String, dynamic>{},
  });

  final String projectId;
  final String projectName;
  final DateTime? date;

  /// ما كتبه المشرف في نموذج الإدخال الآن (أعمال، عمالة، معدات، مواد، محروقات).
  final Map<String, dynamic> draft;

  @override
  State<DailyReportPreviewPage> createState() => _DailyReportPreviewPageState();
}

class _DailyReportPreviewPageState extends State<DailyReportPreviewPage> {
  late DateTime _date;
  late Future<DailyReportDraft> _future;

  @override
  void initState() {
    super.initState();
    _date = widget.date ?? DateTime.now();
    _future = _load();
  }

  Future<DailyReportDraft> _load() =>
      DailyReportDraft.load(
        projectId: widget.projectId,
        date: _date,
        draft: widget.draft,
      );

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 30)),
      helpText: 'تاريخ التقرير',
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child!,
      ),
    );
    if (picked == null) return;
    setState(() {
      _date = picked;
      _future = _load();
    });
  }

  /// يحوّل المسودة إلى بيانات نموذج الطباعة (نفس مولد PDF المستعمل في التطبيق).
  static DailyReportTemplateData toTemplateData(DailyReportDraft draft) {
    final boqRows = <TemplateBoqRow>[
      for (final row in draft.boqRows)
        TemplateBoqRow(
          number: row.number,
          description: row.description,
          notes: row.notes,
          unit: row.unit,
          unitPrice: row.unitPrice,
          contractQuantity: row.contractQuantity,
          previousQuantity: row.previousQuantity,
          currentQuantity: row.currentQuantity,
          itemId: row.itemId,
        ),
    ];
    final costSnapshot = draft.supervisorCostSnapshot;
    final rawCostSummary = costSnapshot['supervisorCostSummary'];
    final costSummary = rawCostSummary is Map
        ? Map<String, dynamic>.from(rawCostSummary)
        : const <String, dynamic>{};
    final costItems = _templateCostItems(costSnapshot['supervisorCostItems']);
    final actualCostItems =
        _templateCostItems(costSnapshot['supervisorActualCostItems']);
    final costChanges = <TemplateSupervisorCostChange>[
      for (final row in _snapshotRows(costSnapshot['supervisorCostChanges']))
        TemplateSupervisorCostChange(
          itemId: _snapshotText(row['itemId']),
          itemName: _snapshotText(row['itemName'], fallback: 'بند بدون اسم'),
          amount: _snapshotNumber(row['amount']),
        ),
    ];
    final workRows = <TemplateWorkRow>[
      for (var i = 0; i < draft.boqRows.length; i++)
        if (draft.boqRows[i].currentQuantity > 0)
          TemplateWorkRow(
            itemNumber: '${draft.boqRows[i].number}',
            description: draft.boqRows[i].description,
          ),
      for (final line in draft.workDescription.split('\n'))
        if (line.trim().isNotEmpty)
          TemplateWorkRow(itemNumber: '—', description: line.trim()),
    ];
    return DailyReportTemplateData(
      reportId: 'preview_${draft.projectId}_${draft.date.millisecondsSinceEpoch}',
      projectName: draft.projectName,
      district: draft.district,
      governorate: draft.governorate,
      contractValue: draft.contractValue,
      contractDuration: draft.contractDuration,
      reportNumber: draft.reportNumber,
      date: draft.date,
      dateText: draft.dateText,
      hijriText: draft.hijriText,
      weekday: draft.weekday,
      engineerName: draft.engineerName,
      sectorOfficer: draft.sectorOfficer,
      workDescription: draft.workDescription,
      notes: draft.notes,
      boqRows: boqRows,
      workRows: workRows,
      materials: <TemplateMaterialColumn>[
        for (final row in draft.materials)
          TemplateMaterialColumn(
            name: row.name,
            unit: row.unit,
            supplied: row.supplied,
            previous: row.previous,
            daily: row.daily,
            cumulative: row.cumulative,
            remaining: row.remaining,
          ),
      ],
      fuelRows: <TemplateFuelRow>[
        for (final row in draft.fuel)
          TemplateFuelRow(
            equipment: row.equipment,
            previous: row.previous,
            current: row.current,
          ),
      ],
      workers: <TemplateWorkerRow>[
        for (final row in draft.workers)
          TemplateWorkerRow(
            name: row.name,
            profession: row.profession,
            equipment: row.equipment,
            hours: row.hours,
            present: row.present,
          ),
      ],
      equipment: <TemplateEquipmentRow>[
        for (final row in draft.equipment)
          TemplateEquipmentRow(
            name: row.name,
            detail: row.detail,
            hours: row.hours,
            present: row.present,
          ),
      ],
      photoUrls: draft.photoUrls,
      laborCount: draft.laborCount,
      driversCount: draft.driversCount,
      activeEquipmentCount: draft.activeEquipmentCount,
      supervisorsCount: draft.supervisorsCount,
      surveyorsCount: draft.surveyorsCount,
      hasProjectData: true,
      supervisorCostItems: costItems,
      supervisorActualCostItems: actualCostItems.isEmpty ? costItems : actualCostItems,
      supervisorCostChanges: costChanges,
      supervisorCostSummary: TemplateSupervisorCostSummary(
        dailyChange: _snapshotNumber(costSummary['dailyChange']),
        priceChange: _snapshotNumber(costSummary['priceChange']),
        actualTotal: _snapshotNumber(costSummary['actualTotal']),
        plannedTotal: _snapshotNumber(costSummary['plannedTotal']),
        recordedCount: _snapshotNumber(costSummary['recordedCount']).round(),
        dailyRecordedCount:
            _snapshotNumber(costSummary['dailyRecordedCount']).round(),
        pendingCount: _snapshotNumber(costSummary['pendingCount']).round(),
        lineCount: _snapshotNumber(costSummary['lineCount']).round(),
      ),
      hasSupervisorCostSnapshot: rawCostSummary is Map ||
          costSnapshot.containsKey('supervisorCostItems') ||
          costSnapshot.containsKey('supervisorCostChanges'),
    );
  }

  static List<TemplateSupervisorCostItem> _templateCostItems(dynamic value) =>
      <TemplateSupervisorCostItem>[
        for (final row in _snapshotRows(value))
          TemplateSupervisorCostItem(
            itemId: _snapshotText(row['itemId']),
            itemName: _snapshotText(row['itemName'], fallback: 'بند بدون اسم'),
            itemCode: _snapshotText(row['itemCode']),
            unit: _snapshotText(row['unit']),
            executedQuantity: _snapshotNumber(row['executedQuantity']),
            actualTotal: _snapshotNumber(row['actualTotal']),
            supervisorName: _snapshotText(row['supervisorName'], fallback: '—'),
            lines: <TemplateSupervisorCostLine>[
              for (final line in _snapshotRows(row['lines']))
                TemplateSupervisorCostLine(
                  category: _snapshotText(line['category'], fallback: 'تكاليف أخرى'),
                  description: _snapshotText(line['description'], fallback: 'تكلفة مسجلة'),
                  unit: _snapshotText(line['unit']),
                  quantityDescription: _snapshotText(line['quantityDescription']),
                  cost: _snapshotNumber(line['cost']),
                ),
            ],
          ),
      ];

  static List<Map<String, dynamic>> _snapshotRows(dynamic value) {
    if (value is! List) return const <Map<String, dynamic>>[];
    return <Map<String, dynamic>>[
      for (final row in value)
        if (row is Map) Map<String, dynamic>.from(row),
    ];
  }

  static String _snapshotText(dynamic value, {String fallback = ''}) {
    final text = (value ?? '').toString().trim();
    return text.isEmpty ? fallback : text;
  }

  static double _snapshotNumber(dynamic value) => ProjectCosts.toDouble(value);

  Future<void> _print(DailyReportDraft draft) async {
    try {
      final bytes = await buildDailySiteReportPdf(toTemplateData(draft));
      await Printing.layoutPdf(
        name: 'التقرير اليومي - ${draft.projectName}.pdf',
        onLayout: (_) async => bytes,
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('تعذر إخراج التقرير: $error',
            textDirection: TextDirection.rtl),
        backgroundColor: AppColors.danger,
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
          title: Text('التقرير اليومي — ${widget.projectName}',
              overflow: TextOverflow.ellipsis),
          centerTitle: true,
          bottom: const PreferredSize(
            preferredSize: Size.fromHeight(38),
            child: Padding(
              padding: EdgeInsets.only(bottom: 5),
              child: ReportIdentityMarks(height: 31),
            ),
          ),
          actions: [
            IconButton(
              tooltip: 'تغيير تاريخ التقرير',
              onPressed: _pickDate,
              icon: const Icon(Icons.event_outlined),
            ),
          ],
        ),
        body: FutureBuilder<DailyReportDraft>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(),
                    SizedBox(height: 12),
                    Text('جاري تجهيز نموذج التقرير اليومي...'),
                  ],
                ),
              );
            }
            if (snapshot.hasError || !snapshot.hasData) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.error_outline,
                          color: AppColors.danger, size: 42),
                      const SizedBox(height: 12),
                      Text('تعذر تحميل بيانات التقرير:\n${snapshot.error}',
                          textAlign: TextAlign.center),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: () => setState(() => _future = _load()),
                        icon: const Icon(Icons.refresh),
                        label: const Text('إعادة المحاولة'),
                      ),
                    ],
                  ),
                ),
              );
            }
            final draft = snapshot.data!;
            return _PreviewBody(draft: draft, onPrint: () => _print(draft));
          },
        ),
      ),
    );
  }
}

// ============================================================
// الألوان والأنماط — مطابقة لمخرجات الطباعة
// ============================================================

const Color _navy = Color(0xff173b68);
const Color _border = Color(0xff596579);
const Color _grid = Color(0xff87919e);
const Color _bannerBg = Color(0xffd9e2f3);
const Color _yellowBar = Color(0xfff7ecc2);
const Color _beigeBar = Color(0xffefe9da);
const Color _greenBar = Color(0xffddebd2);
const Color _labelBg = Color(0xffededed);

class _PreviewBody extends StatelessWidget {
  const _PreviewBody({required this.draft, required this.onPrint});

  final DailyReportDraft draft;
  final VoidCallback onPrint;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(10, 12, 10, 24),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 940),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1) الغلاف
                _coverPage(),
                const SizedBox(height: 16),

                // 2) التقرير الفني: الكميات والأعمال التفصيلية
                _contentPage(
                  banner: 'التقرير الفني اليومي و بيان العمالة والمعدات والمواد '
                      'والتقييم العام للأعمال المنجزة والأنشطة المرافقة لسير تنفيذ المشروع',
                  fullInfo: true,
                  body: <Widget>[
                    _sectionBar(
                        'أولاً : ملخص بكميات الأعمال المنفذة ونسب الإنجاز لبنود المشروع :',
                        _yellowBar),
                    _boqTable(),
                    _totalsTable(),
                    const SizedBox(height: 6),
                    _sectionBar(
                      'التكاليف الفعلية التي سجلها مشرف المشروع على بنود التنفيذ',
                      _yellowBar,
                    ),
                    _supervisorCostLinesTable(),
                    const SizedBox(height: 6),
                    _sectionBar(
                        'ثانياً : ملخص بالأعمال التفصيلية المنفذة لبنود المشروع :',
                        _yellowBar),
                    _worksTable(),
                    if (draft.notes.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 6),
                      _sectionBar('ملاحظات التقرير', _beigeBar),
                      _textBox(draft.notes),
                    ],
                  ],
                ),
                const SizedBox(height: 16),

                // 3) العمالة والمعدات والمواد
                _contentPage(
                  banner:
                      'بيان العمالة والمعدات والمواد الموردة والمحروقات وأنشطة التنفيذ اليومية',
                  body: <Widget>[
                    _sectionBar('العماله والمعدات', _beigeBar),
                    _laborStatsTable(),
                    _equipmentTable(),
                    const SizedBox(height: 6),
                    _sectionBar(
                        'المواد الموردة مخزنياً ومصروفاتها (يومية - سابقة - تراكمية) والمتبقي',
                        _yellowBar),
                    _materialsTable(),
                  ],
                ),
                const SizedBox(height: 16),

                // 4) المحروقات والعاملون والصور
                _contentPage(
                  banner:
                      'بيان العمالة والمعدات والمواد الموردة والمحروقات وأنشطة التنفيذ اليومية',
                  body: <Widget>[
                    _sectionBar(
                        'بيان كميات المحروقات (الديزل - لتر): السابقة والحالية والتراكمية لجميع المعدات',
                        _yellowBar),
                    _fuelTable(),
                    const SizedBox(height: 6),
                    _sectionBar('اسماء العمالين في الموقع وساعات العمل',
                        _greenBar),
                    _workersTable(),
                    const SizedBox(height: 6),
                    if (draft.photoUrls.isNotEmpty) ...<Widget>[
                      _sectionBar('صور فوتوغرافية توضح الأعمال المنفذة في الموقع',
                          _yellowBar),
                      _photosGrid(),
                    ],
                  ],
                ),
                const SizedBox(height: 14),
                Center(
                  child: FilledButton.icon(
                    onPressed: onPrint,
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    label: const Text('طباعة / حفظ PDF'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ----------------------------------------------------------
  // 1) الغلاف
  // ----------------------------------------------------------

  Widget _coverPage() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
          color: Colors.white, border: Border.all(color: _border)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _brandMarks(height: 42),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                flex: 4,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('الجمهورية اليمنية',
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: _navy)),
                    const SizedBox(height: 4),
                    Text('محافظة ${draft.governorate}',
                        style: const TextStyle(fontSize: 11, color: _navy)),
                  ],
                ),
              ),
              Expanded(flex: 5, child: _coverInfoTable()),
            ],
          ),
          const SizedBox(height: 26),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
            decoration: BoxDecoration(
                border: Border.all(color: _navy, width: 1.4),
                borderRadius: BorderRadius.circular(6)),
            child: Column(children: [
              Text(draft.projectName,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: _navy)),
              if (draft.district.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text('مديرية ${draft.district}',
                    style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: _navy)),
              ],
            ]),
          ),
          const SizedBox(height: 18),
          Center(
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 30, vertical: 7),
              decoration: BoxDecoration(
                  color: _navy, borderRadius: BorderRadius.circular(18)),
              child: const Text('التقرير اليومي',
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Colors.white)),
            ),
          ),
          const SizedBox(height: 14),
          Center(
            child: Image.asset('assets/icon/roads_authority_logo.png',
                width: 150, height: 105, fit: BoxFit.contain),
          ),
          const SizedBox(height: 10),
          const Text('الوحدة التنفيذية لصيانة الطرق والأماكن العامة',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 15, fontWeight: FontWeight.bold, color: _navy)),
          const SizedBox(height: 4),
          Text('محافظة ${draft.governorate}',
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: Color(0xffe8871e))),
          const SizedBox(height: 22),
          Row(children: [
            Expanded(child: _signBox('مهندس المشروع', draft.engineerName)),
            const SizedBox(width: 12),
            Expanded(child: _signBox('مدير المشروع', draft.sectorOfficer)),
          ]),
        ],
      ),
    );
  }

  Widget _brandMarks({double height = 34}) => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Image.asset(
            'assets/icon/yemen_republic_eagle.png',
            width: height * 1.65,
            height: height,
            fit: BoxFit.contain,
          ),
          const SizedBox(width: 6),
          Image.asset(
            'assets/icon/executive_unit_logo.png',
            width: height * 1.65,
            height: height,
            fit: BoxFit.contain,
          ),
        ],
      );

  Widget _coverInfoTable() {
    TableRow row(String label, String value) => TableRow(children: [
          _cell(label, bold: true, bg: _labelBg),
          _cell(value),
        ]);
    return Table(
      border: TableBorder.all(color: _grid, width: 0.6),
      columnWidths: const {0: FlexColumnWidth(9), 1: FlexColumnWidth(14)},
      children: [
        row('اليوم :', draft.weekday),
        row('التاريخ :', draft.dateText),
        row('الموافق :', draft.hijriText),
        row('العدد :', '( ${draft.reportNumber} )'),
      ],
    );
  }

  Widget _signBox(String title, String name) => Container(
        height: 64,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
            border: Border.all(color: _navy, width: 0.9),
            borderRadius: BorderRadius.circular(3)),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(title,
                style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: _navy)),
            const SizedBox(height: 6),
            Text(name.isEmpty ? '—' : name,
                style: const TextStyle(fontSize: 11)),
          ],
        ),
      );

  // ----------------------------------------------------------
  // 2) هيكل صفحة محتوى
  // ----------------------------------------------------------

  Widget _contentPage({
    required String banner,
    required List<Widget> body,
    bool fullInfo = false,
  }) {
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
          color: Colors.white, border: Border.all(color: _border, width: 0.8)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Expanded(
                flex: 7,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('الجمهورية اليمنية',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: _navy)),
                    Text('الوحدة التنفيذية لصيانة الطرق والأماكن العامة',
                        style: TextStyle(fontSize: 9)),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 6),
                child: _brandMarks(height: 30),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Container(
            color: _bannerBg,
            padding:
                const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
            child: Text(banner,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 9.5, fontWeight: FontWeight.bold)),
          ),
          const SizedBox(height: 4),
          _infoStrip(fullInfo: fullInfo),
          const SizedBox(height: 6),
          ...body,
          const SizedBox(height: 8),
          _footerSignatures(),
        ],
      ),
    );
  }

  Widget _infoStrip({required bool fullInfo}) {
    Widget cell(String value, {bool bold = false, Color? bg}) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          color: bg,
          child: Text(value,
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 8,
                  fontWeight: bold ? FontWeight.bold : FontWeight.normal)),
        );
    return Column(children: [
      Table(
        border: TableBorder.all(color: _grid, width: 0.55),
        children: [
          TableRow(children: [
            cell('اليوم :', bold: true, bg: _labelBg),
            cell(draft.weekday),
            cell('التاريخ :', bold: true, bg: _labelBg),
            cell(draft.dateText),
            cell('الموافق :', bold: true, bg: _labelBg),
            cell(draft.hijriText),
            cell('العدد :', bold: true, bg: _labelBg),
            cell('( ${draft.reportNumber} )'),
          ]),
        ],
      ),
      Table(
        border: TableBorder.all(color: _grid, width: 0.55),
        columnWidths: const {0: FlexColumnWidth(12), 1: FlexColumnWidth(130)},
        children: [
          TableRow(children: [
            cell('اسم المشروع', bold: true, bg: _labelBg),
            cell(draft.projectName),
          ]),
        ],
      ),
      if (fullInfo)
        Table(
          border: TableBorder.all(color: _grid, width: 0.55),
          children: [
            TableRow(children: [
              cell('المديرية :', bold: true, bg: _labelBg),
              cell(draft.district.isEmpty ? '—' : draft.district),
              cell('قيمة العقد', bold: true, bg: _labelBg),
              cell(draft.contractValue > 0
                  ? '${_money(draft.contractValue)} ريال'
                  : '—'),
              cell('مدة العقد', bold: true, bg: _labelBg),
              cell(draft.contractDuration > 0
                  ? '${draft.contractDuration.round()} يوم'
                  : '—'),
            ]),
          ],
        ),
    ]);
  }

  Widget _footerSignatures() => Row(children: [
        Expanded(child: _footerSign('المهندس المنفذ', draft.engineerName)),
        const SizedBox(width: 8),
        Expanded(child: _footerSign('ضابط القطاع', draft.sectorOfficer)),
      ]);

  Widget _footerSign(String title, String name) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: BoxDecoration(border: Border.all(color: _grid, width: 0.55)),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(title,
                style:
                    const TextStyle(fontSize: 9, fontWeight: FontWeight.bold)),
            Text('م/ ${name.isEmpty ? '—' : name}',
                style: const TextStyle(fontSize: 9)),
          ],
        ),
      );

  // ----------------------------------------------------------
  // 3) الجداول
  // ----------------------------------------------------------

  Widget _cell(String text,
          {bool bold = false, Color? bg, TextAlign align = TextAlign.center}) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
        color: bg,
        child: Text(text,
            textAlign: align,
            style: TextStyle(
                fontSize: 8,
                fontWeight: bold ? FontWeight.bold : FontWeight.normal)),
      );

  Widget _sectionBar(String text, Color color) => Container(
        width: double.infinity,
        color: color,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        child: Text(text,
            textAlign: TextAlign.center,
            style:
                const TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold)),
      );

  Widget _textBox(String text) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(border: Border.all(color: _grid, width: 0.55)),
        child: Text(text, style: const TextStyle(fontSize: 9, height: 1.5)),
      );

  DataColumn _column(String label) => DataColumn(
        label: Expanded(
          child: Container(
            color: _navy,
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Text(label,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 8,
                    fontWeight: FontWeight.bold,
                    color: Colors.white)),
          ),
        ),
      );

  DataCell _data(String text, {bool bold = false}) => DataCell(Container(
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
        child: Text(text,
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: 8,
                fontWeight: bold ? FontWeight.bold : FontWeight.normal)),
      ));

  List<Map<String, dynamic>> _snapshotRows(dynamic value) {
    if (value is! List) return const <Map<String, dynamic>>[];
    return <Map<String, dynamic>>[
      for (final row in value)
        if (row is Map) Map<String, dynamic>.from(row),
    ];
  }

  double? _dailyActualCostFor(String itemId) {
    if (itemId.isEmpty) return null;
    for (final change
        in _snapshotRows(draft.supervisorCostSnapshot['supervisorCostChanges'])) {
      if ((change['itemId'] ?? '').toString().trim() == itemId) {
        return ProjectCosts.toDouble(change['amount']);
      }
    }
    for (final item
        in _snapshotRows(draft.supervisorCostSnapshot['supervisorCostItems'])) {
      if ((item['itemId'] ?? '').toString().trim() == itemId) {
        return ProjectCosts.toDouble(item['actualTotal']);
      }
    }
    return null;
  }

  double? _totalActualCostFor(String itemId) {
    if (itemId.isEmpty) return null;
    final actualItems = _snapshotRows(
      draft.supervisorCostSnapshot['supervisorActualCostItems'],
    );
    for (final item in actualItems) {
      if ((item['itemId'] ?? '').toString().trim() == itemId) {
        return ProjectCosts.toDouble(item['actualTotal']);
      }
    }
    // Old saved snapshots contain only the daily item rows.
    for (final item
        in _snapshotRows(draft.supervisorCostSnapshot['supervisorCostItems'])) {
      if ((item['itemId'] ?? '').toString().trim() == itemId) {
        return ProjectCosts.toDouble(item['actualTotal']);
      }
    }
    return null;
  }

  String _costValue(double? value) => value == null ? '—' : _money(value);

  Widget _boqTable() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        columnSpacing: 10,
        horizontalMargin: 6,
        border: TableBorder.all(color: _grid, width: 0.55),
        dataRowMinHeight: 26,
        dataRowMaxHeight: 40,
        columns: [
          _column('م'),
          _column('تفاصيل وبيانات البند'),
          _column('الوحدة'),
          _column('سعر الوحدة التعاقدي'),
          _column('الكمية التعاقدية'),
          _column('المنفذ سابقًا'),
          _column('المنفذ حاليًا'),
          _column(draft.supervisorCostSnapshot.isNotEmpty
              ? 'صافي التكلفة الفعلية اليوم'
              : 'قيمة المنفذ حاليًا حسب العقد'),
          _column('الإجمالي الكلي'),
          _column(draft.supervisorCostSnapshot.isNotEmpty
              ? 'إجمالي التكلفة الفعلية للبند'
              : 'قيمة المنفذ حسب العقد'),
          _column('نسبة الإنجاز'),
          _column('ملاحظات'),
        ],
        rows: [
          for (final row in draft.boqRows)
            DataRow(cells: [
              _data('${row.number}'),
              _data(row.description),
              _data(row.unit),
              _data(_money(row.unitPrice)),
              _data(_qty(row.contractQuantity)),
              _data(_qty(row.previousQuantity)),
              _data(_qty(row.currentQuantity)),
              _data(draft.supervisorCostSnapshot.isNotEmpty
                  ? _costValue(_dailyActualCostFor(row.itemId))
                  : _money(row.currentValue)),
              _data(_qty(row.totalQuantity)),
              _data(draft.supervisorCostSnapshot.isNotEmpty
                  ? _costValue(_totalActualCostFor(row.itemId))
                  : _money(row.totalValue)),

              _data(_percent(row.achievement * 100)),
              _data(row.notes),
            ]),
        ],
      ),
    );
  }

  Widget _supervisorCostLinesTable() {
    List<Map<String, dynamic>> rowsOf(dynamic value) {
      if (value is! List) return const <Map<String, dynamic>>[];
      return <Map<String, dynamic>>[
        for (final row in value)
          if (row is Map) Map<String, dynamic>.from(row),
      ];
    }

    final rows = <DataRow>[];
    for (final item in rowsOf(draft.supervisorCostSnapshot['supervisorCostItems'])) {
      final itemName = (item['itemName'] ?? 'بند بدون اسم').toString();
      final supervisor = (item['supervisorName'] ?? '—').toString();
      final lines = rowsOf(item['lines']);
      if (lines.isEmpty) {
        rows.add(DataRow(cells: [
          _data(itemName),
          _data('تكلفة فعلية محفوظة دون تفاصيل'),
          _data('—'),
          _data(supervisor),
          _data(_money(ProjectCosts.toDouble(item['actualTotal']))),
        ]));
        continue;
      }
      for (final line in lines) {
        final quantity = <String>[
          if ((line['quantityDescription'] ?? '').toString().trim().isNotEmpty)
            line['quantityDescription'].toString().trim(),
          if ((line['unit'] ?? '').toString().trim().isNotEmpty)
            line['unit'].toString().trim(),
        ].join(' ');
        rows.add(DataRow(cells: [
          _data(itemName),
          _data('${line['category'] ?? 'تكاليف أخرى'}: '
              '${line['description'] ?? 'تكلفة مسجلة'}'),
          _data(quantity.isEmpty ? '—' : quantity),
          _data(supervisor),
          _data(_money(ProjectCosts.toDouble(line['cost']))),
        ]));
      }
    }
    if (rows.isEmpty) {
      rows.add(DataRow(cells: [
        _data('—'),
        _data('لا توجد تكاليف فعلية مسجلة لهذا التاريخ'),
        _data('—'),
        _data('—'),
        _data('—'),
      ]));
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        columnSpacing: 12,
        horizontalMargin: 6,
        border: TableBorder.all(color: _grid, width: 0.55),
        columns: [
          _column('البند'),
          _column('القسم والتفاصيل المسجلة'),
          _column('الكمية / الوحدة'),
          _column('المشرف'),
          _column('التكلفة الفعلية (ريال)'),
        ],
        rows: rows,
      ),
    );
  }

  Widget _totalsTable() {
    final rawSummary = draft.supervisorCostSnapshot['supervisorCostSummary'];
    final costSummary = rawSummary is Map
        ? Map<String, dynamic>.from(rawSummary)
        : const <String, dynamic>{};
    final hasActualCosts = draft.supervisorCostSnapshot.isNotEmpty;
    final cells = <String>[
      hasActualCosts
          ? 'تكاليف المشرف الفعلية المسجلة'
          : 'اجمالي قيمة الأعمال المنجزة في المشروع',
      hasActualCosts
          ? _money(ProjectCosts.toDouble(costSummary['dailyChange']))
          : _money(draft.todayValue),
      _qty(draft.totalQuantity),
      hasActualCosts
          ? _money(ProjectCosts.toDouble(costSummary['actualTotal']))
          : _money(draft.totalValue),
    ];
    final percents = <String>[
      'نسبة الإنجاز',
      _percent(draft.todayAchievementByValue * 100),
      _percent(draft.achievementByQuantity * 100),
      _percent(draft.achievementByValue * 100),
    ];
    Widget row(List<String> values) => Container(
          color: _beigeBar,
          child: Table(
            border: TableBorder.all(color: _grid, width: 0.55),
            children: [
              TableRow(children: [
                _cell('', bold: true),
                _cell(values[0], bold: true, align: TextAlign.right),
                _cell('', bold: true),
                _cell(values[1], bold: true),
                _cell(values[2], bold: true),
                _cell(values[3], bold: true),
              ]),
            ],
          ),
        );
    return Column(children: [row(cells), row(percents)]);
  }

  Widget _worksTable() {
    final rows = <_WorkPair>[];
    for (var i = 0; i < draft.boqRows.length; i++) {
      final row = draft.boqRows[i];
      if (row.currentQuantity <= 0) continue;
      rows.add(_WorkPair('${row.number}', row.description));
    }
    for (final line in draft.workDescription.split('\n')) {
      if (line.trim().isEmpty) continue;
      rows.add(_WorkPair('—', line.trim()));
    }
    final half = (rows.length / 2).ceil();
    return Table(
      border: TableBorder.all(color: _grid, width: 0.55),
      columnWidths: const {
        0: FlexColumnWidth(3),
        1: FlexColumnWidth(20),
        2: FlexColumnWidth(9),
        3: FlexColumnWidth(3),
        4: FlexColumnWidth(20),
        5: FlexColumnWidth(9),
      },
      children: [
        TableRow(
          decoration: const BoxDecoration(color: _navy),
          children: [
            _cell('م', bold: true),
            _cell('وصف العمل', bold: true),
            _cell('رقم البند', bold: true),
            _cell('م', bold: true),
            _cell('وصف العمل', bold: true),
            _cell('رقم البند', bold: true),
          ],
        ),
        for (var i = 0; i < half; i++)
          TableRow(children: [
            _cell('${i + 1}'),
            _cell(i < rows.length ? rows[i].description : '',
                align: TextAlign.right),
            _cell(i < rows.length ? rows[i].itemNumber : ''),
            _cell(i + half < rows.length ? '${i + half + 1}' : ''),
            _cell(i + half < rows.length ? rows[i + half].description : '',
                align: TextAlign.right),
            _cell(i + half < rows.length ? rows[i + half].itemNumber : ''),
          ]),
      ],
    );
  }

  Widget _laborStatsTable() {
    TableRow row(String l1, String v1, String l2, String v2) =>
        TableRow(children: [
          _cell(l1, bold: true, bg: _labelBg),
          _cell(v1),
          _cell(l2, bold: true, bg: _labelBg),
          _cell(v2),
        ]);
    return Table(
      border: TableBorder.all(color: _grid, width: 0.55),
      children: [
        row('عدد العمالة / الكادر التنفيذي', '${draft.laborCount}',
            'عدد السائقين', '${draft.driversCount}'),
        row('المعدات التي تم العمل بها', '${draft.activeEquipmentCount} معدات',
            'الكادر المشرف', '${draft.supervisorsCount}'),
        row('مهندس مساح', '${draft.surveyorsCount}',
            'ساعات العمل الفعلية', _hoursSummary()),
      ],
    );
  }

  String _hoursSummary() {
    final values = <double>[
      for (final row in draft.workers)
        if (row.present) double.tryParse(row.hours) ?? 0,
    ]..sort();
    if (values.isEmpty) return '—';
    return '${_qty(values.first)} - ${_qty(values.last)} ساعة';
  }

  Widget _equipmentTable() {
    return Table(
      border: TableBorder.all(color: _grid, width: 0.55),
      columnWidths: const {
        0: FlexColumnWidth(9),
        1: FlexColumnWidth(26),
        2: FlexColumnWidth(10),
        3: FlexColumnWidth(19),
        4: FlexColumnWidth(21),
        5: FlexColumnWidth(10),
      },
      children: [
        TableRow(decoration: const BoxDecoration(color: _navy), children: [
          _cell('كود المعدة', bold: true),
          _cell('اسم المعدة', bold: true),
          _cell('ساعات العمل', bold: true),
          _cell('الديزل الحالي (لتر)', bold: true),
          _cell('الديزل التراكمي (لتر)', bold: true),
          _cell('الحالة', bold: true),
        ]),
        if (draft.equipment.isEmpty)
          TableRow(children: [
            _cell('—'),
            _cell('لا توجد معدات مسجلة'),
            _cell('—'),
            _cell('—'),
            _cell('—'),
            _cell('—'),
          ])
        else
          for (final row in draft.equipment)
            TableRow(children: [
              _cell(row.code.isEmpty ? '—' : row.code),
              _cell('${row.name} ${row.detail == '—' ? '' : '(${row.detail})'}'),
              _cell(row.hours),
              _cell(_qty(row.currentDiesel)),
              _cell(_qty(row.cumulativeDiesel)),
              _cell(row.status),
            ]),
      ],
    );
  }

  Widget _materialsTable() {
    return Table(
      border: TableBorder.all(color: _grid, width: 0.55),
      columnWidths: const {
        0: FlexColumnWidth(22),
        1: FlexColumnWidth(9),
        2: FlexColumnWidth(13),
        3: FlexColumnWidth(13),
        4: FlexColumnWidth(13),
        5: FlexColumnWidth(15),
        6: FlexColumnWidth(15),
      },
      children: [
        TableRow(decoration: const BoxDecoration(color: _navy), children: [
          _cell('اسم المادة', bold: true),
          _cell('الوحدة', bold: true),
          _cell('المورد اليومي', bold: true),
          _cell('المصروف اليومي', bold: true),
          _cell('المصروف السابق', bold: true),
          _cell('المصروف التراكمي', bold: true),
          _cell('المتبقي بالمخزن', bold: true),
        ]),
        if (draft.materials.isEmpty)
          TableRow(children: [
            _cell('لا توجد مواد مسجلة'),
            _cell('—'),
            _cell('—'),
            _cell('—'),
            _cell('—'),
            _cell('—'),
            _cell('—'),
          ])
        else
          for (final row in draft.materials)
            TableRow(children: [
              _cell(row.name),
              _cell(row.unit),
              _cell(_qty(row.supplied)),
              _cell(_qty(row.daily)),
              _cell(_qty(row.previous)),
              _cell(_qty(row.cumulative)),
              _cell(_qty(row.remaining)),
            ]),
      ],
    );
  }

  Widget _fuelTable() {
    final totalPrevious =
        draft.fuel.fold<double>(0, (sum, row) => sum + row.previous);
    final totalCurrent =
        draft.fuel.fold<double>(0, (sum, row) => sum + row.current);
    return Table(
      border: TableBorder.all(color: _grid, width: 0.55),
      columnWidths: const {
        0: FlexColumnWidth(40),
        1: FlexColumnWidth(16),
        2: FlexColumnWidth(16),
        3: FlexColumnWidth(16),
      },
      children: [
        TableRow(decoration: const BoxDecoration(color: _navy), children: [
          _cell('اسم المعدة', bold: true),
          _cell('السابقة', bold: true),
          _cell('الحالية', bold: true),
          _cell('التراكمية', bold: true),
        ]),
        if (draft.fuel.isEmpty)
          TableRow(children: [
            _cell('لا توجد بيانات محروقات'),
            _cell('—'),
            _cell('—'),
            _cell('—'),
          ])
        else ...[
          for (final row in draft.fuel)
            TableRow(children: [
              _cell(row.equipment),
              _cell(_qty(row.previous)),
              _cell(_qty(row.current)),
              _cell(_qty(row.cumulative)),
            ]),
          TableRow(decoration: const BoxDecoration(color: _beigeBar), children: [
            _cell('الإجمالي', bold: true),
            _cell(_qty(totalPrevious), bold: true),
            _cell(_qty(totalCurrent), bold: true),
            _cell(_qty(totalPrevious + totalCurrent), bold: true),
          ]),
        ],
      ],
    );
  }

  Widget _workersTable() {
    return Table(
      border: TableBorder.all(color: _grid, width: 0.55),
      columnWidths: const {
        0: FlexColumnWidth(5),
        1: FlexColumnWidth(28),
        2: FlexColumnWidth(24),
        3: FlexColumnWidth(18),
        4: FlexColumnWidth(14),
      },
      children: [
        TableRow(decoration: const BoxDecoration(color: _navy), children: [
          _cell('م', bold: true),
          _cell('اسم العامل', bold: true),
          _cell('المهنة', bold: true),
          _cell('المعدة المسندة', bold: true),
          _cell('ساعات العمل', bold: true),
        ]),
        if (draft.workers.isEmpty)
          TableRow(children: [
            _cell('—'),
            _cell('لا توجد أسماء مسجلة'),
            _cell('—'),
            _cell('—'),
            _cell('—'),
          ])
        else
          for (var i = 0; i < draft.workers.length; i++)
            TableRow(children: [
              _cell('${i + 1}'),
              _cell(draft.workers[i].name),
              _cell(draft.workers[i].profession),
              _cell(draft.workers[i].equipment),
              _cell(draft.workers[i].hours),
            ]),
      ],
    );
  }

  Widget _photosGrid() {
    final urls = draft.photoUrls.take(6).toList();
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 6,
      crossAxisSpacing: 6,
      childAspectRatio: 1.5,
      children: [
        for (var i = 0; i < urls.length; i++)
          Container(
            decoration:
                BoxDecoration(border: Border.all(color: _grid, width: 0.55)),
            child: Column(children: [
              Expanded(
                child: Image.network(urls[i],
                    fit: BoxFit.cover,
                    width: double.infinity,
                    errorBuilder: (_, __, ___) => const Center(
                        child: Icon(Icons.broken_image_outlined))),
              ),
              Container(
                color: const Color(0xfff7f8fa),
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Text('صورة (${i + 1})',
                    style: const TextStyle(fontSize: 8)),
              ),
            ]),
          ),
      ],
    );
  }

  // ----------------------------------------------------------
  // أدوات التنسيق
  // ----------------------------------------------------------

  String _money(double value) {
    final rounded = (value * 100).roundToDouble() / 100;
    final text = rounded == rounded.roundToDouble()
        ? '${rounded.round()}'
        : rounded.toStringAsFixed(2);
    return _group(text);
  }

  String _qty(double value) => _group(value.toStringAsFixed(2));

  String _percent(double value) => '${value.toStringAsFixed(2)}%';

  String _group(String value) {
    final parts = value.split('.');
    final digits = parts[0];
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      final fromEnd = digits.length - i;
      buffer.write(digits[i]);
      if (fromEnd > 1 && fromEnd % 3 == 1) buffer.write(',');
    }
    return parts.length > 1 ? '$buffer.${parts[1]}' : '$buffer';
  }
}

class _WorkPair {
  const _WorkPair(this.itemNumber, this.description);
  final String itemNumber;
  final String description;
}
