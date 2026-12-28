import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

import '../../core/services/project_access.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/admin_daily_summary.dart';
import '../../core/utils/costs.dart';
import '../../core/utils/stream_combine.dart';
import '../../core/widgets/app_widgets.dart';
import 'admin_totals_report_pdf.dart';

// ============================================================
// «كم صرف وكم أنجز» — تقرير المشرف الرئيسي بنموذج التقرير اليومي
// ============================================================
//
// يفتح من لوحة المشرف الرئيسي، ويعرض لكل مشاريع الوحدة (أو المشروع
// المختار) نفس بنية «التقرير الفني اليومي»:
//
//   الغلاف        : اليوم والتاريخ والموافق والعدد والمحافظة والتوقيعات.
//   أولاً كم صرف : حركة الصرف اليوم، والرصيد التراكمي، والمخطط،
//                   والأقسام الستة، ومصادر الصرف المستقلة.
//   ثانياً كم أنجز: الكميات المنفذة ونسب الإنجاز لكل بند، والكوادر
//                   والمعدات والمواد والمحروقات المسجلة في تقرير اليوم،
//                   والأعمال التفصيلية المنفذة بعمودين.
//   ختاماً        : ملخص الصرف والإنجاز لكل مشروع + طباعة PDF.
//
// مصادر البيانات نفس مصادر شاشتي «كم صرف» و«كم أنجز» والتقرير اليومي،
// وقواعد الجمع موثّقة في `lib/core/utils/admin_daily_summary.dart`.

class AdminTotalsReportPage extends StatefulWidget {
  const AdminTotalsReportPage({
    super.key,
    this.projectIds = const <String>[],
    this.initialDate,
    this.kind = AdminTotalsReportKind.both,
  });

  /// تصفية اختيارية بمشاريع محددة؛ فارغة = كل المشاريع.
  final List<String> projectIds;

  final DateTime? initialDate;

  /// أي تقرير يُعرض: الصرف أو الإنجاز أو كلاهما.
  final AdminTotalsReportKind kind;

  @override
  State<AdminTotalsReportPage> createState() => _AdminTotalsReportPageState();
}

class _AdminTotalsReportPageState extends State<AdminTotalsReportPage> {
  late DateTime _date;
  late Stream<AdminSummaryInput> _stream;
  AdminSummaryInput? _latestInput;
  String _projectFilter = 'all';
  bool _showAllItems = false;
  bool _printing = false;

  static const int _collapsedItemRows = 25;

  @override
  void initState() {
    super.initState();
    final now = widget.initialDate ?? DateTime.now();
    _date = DateTime(now.year, now.month, now.day);
    _stream = _watch();
  }

  /// بيانات خام ببثّ مباشر من المجموعات السبع والمشاريع: أي
  /// تسجيل صرف أو إنجاز في أي متصفح يصل فورًا إلى التقرير.
  /// تغيير التصفية يعيد الحساب محليًا دون إعادة اشتراك.
  Stream<AdminSummaryInput> _watch() async* {
    final Set<String> requestedIds = widget.projectIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet();
    final access = await ProjectAccess.resolve(
      userProjectIds: requestedIds.toList(growable: false),
    );
    if (!access.isResolved || !access.scope.isValid) {
      throw StateError('تعذر التحقق من نطاق التقارير للمستخدم.');
    }
    if (!access.unrestricted &&
        !access.projectIds.containsAll(requestedIds)) {
      throw StateError('أحد المشاريع المطلوبة خارج نطاق المحافظة أو الإسناد.');
    }
    yield* watchAdminSummaryInput(
      date: _date,
      access: access,
      projectIds: requestedIds,
    );
  }

  AdminDailySummary _summaryFor(AdminSummaryInput input) =>
      input.build(
        justProjectId: _projectFilter == 'all' ? null : _projectFilter,
      );

  void _reload() {
    setState(() {
      _stream = _watch();
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      helpText: 'تاريخ التقرير',
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child!,
      ),
    );
    if (picked == null) return;
    setState(() {
      _date = DateTime(picked.year, picked.month, picked.day);
      _stream = _watch();
    });
  }

  /// يفتح نفس المعاينة التي يراها المشرف في صفحته قبل الطباعة.
  ///
  /// يُبنى PDF داخل المعاينة نفسها (دالة `build`) مرة واحدة عند كل
  /// إعادة بناء، فلا تُنشأ نسخة مكررة قبل الفتح.
  Future<void> _preview(AdminDailySummary summary) async {
    final String slug = switch (widget.kind) {
      AdminTotalsReportKind.spend => 'spend',
      AdminTotalsReportKind.progress => 'progress',
      AdminTotalsReportKind.both => 'totals',
    };
    final String fileName =
        'admin_${slug}_${summary.dateText.replaceAll('/', '-')}.pdf';
    try {
      await Navigator.push<void>(
        context,
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            appBar: AppBar(
              title: AppBarBrandTitle('معاينة تقرير $_title'),
            ),
            body: PdfPreview(
              pdfFileName: fileName,
              canChangeOrientation: false,
              canChangePageFormat: false,
              initialPageFormat: PdfPageFormat.a4,
              build: (_) =>
                  buildAdminTotalsReportPdf(summary, kind: widget.kind),
            ),
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('تعذر فتح المعاينة: $error',
            textDirection: TextDirection.rtl),
        backgroundColor: AppColors.danger,
      ));
    }
  }

  Future<void> _print(AdminDailySummary summary) async {
    if (_printing) return;
    setState(() => _printing = true);
    try {
      final Uint8List bytes = await buildAdminTotalsReportPdf(
        summary,
        kind: widget.kind,
      );
      await Printing.layoutPdf(
        name: 'تقرير $_title - ${summary.dateText}.pdf',
        onLayout: (_) async => bytes,
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('تعذر إخراج التقرير: $error',
            textDirection: TextDirection.rtl),
        backgroundColor: AppColors.danger,
      ));
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  bool get _showsBoth => widget.kind == AdminTotalsReportKind.both;

  bool get _showSpend => widget.kind != AdminTotalsReportKind.progress;

  bool get _showProgress => widget.kind != AdminTotalsReportKind.spend;

  /// عنوان التقرير حسب نوعه (يُستخدم في الشريط وعنوان المعاينة).
  String get _title => switch (widget.kind) {
        AdminTotalsReportKind.spend => 'كم صرف',
        AdminTotalsReportKind.progress => 'كم أنجز',
        AdminTotalsReportKind.both => 'كم صرف وكم أنجز',
      };

  /// الملخص المطلوب: يُقتطع من الملخص الكامل حسب نوع التقرير.
  AdminDailySummary _kindSummary(AdminDailySummary summary) =>
      switch (widget.kind) {
        AdminTotalsReportKind.spend => summary.spendOnly(),
        AdminTotalsReportKind.progress => summary.progressOnly(),
        AdminTotalsReportKind.both => summary,
      };

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: _title,
      showBackButton: true,
      actions: <Widget>[
        IconButton(
          tooltip: 'تغيير تاريخ التقرير',
          icon: const Icon(Icons.event_outlined),
          onPressed: _pickDate,
        ),
        IconButton(
          tooltip: 'تحديث',
          icon: const Icon(Icons.refresh),
          onPressed: _reload,
        ),
        IconButton(
          tooltip: 'طباعة / حفظ PDF',
          icon: const Icon(Icons.picture_as_pdf_outlined),
          onPressed: () async {
            final input = _latestInput ?? await _stream.first;
            if (!mounted) return;
            await _print(_kindSummary(_summaryFor(input)));
          },
        ),
      ],
      child: StreamBuilder<AdminSummaryInput>(
        stream: _stream,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return AppError(
              message: 'تعذر تحميل التقرير:\n${snapshot.error}',
              onRetry: _reload,
            );
          }
          if (!snapshot.hasData) {
            return const AppLoading(message: 'جاري حساب كم صرف وكم أنجز...');
          }
          final input = snapshot.data!;
          _latestInput = input;
          final summary = _kindSummary(_summaryFor(input));
          return _buildReport(context, summary, input.projects);
        },
      ),
    );
  }

  Widget _buildReport(
    BuildContext context,
    AdminDailySummary summary,
    List<Map<String, dynamic>> allProjects,
  ) {
    final items = summary.allItems;
    final visibleItems =
        _showAllItems ? items : items.take(_collapsedItemRows).toList();
    return AppPage(
      maxWidth: 980,
      padding: const EdgeInsets.fromLTRB(10, 14, 10, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // 1) الغلاف
          _CoverBlock(summary: summary, kind: widget.kind),
          AppSpacing.verticalMd,
          AppDropdown<String>(
            label: 'تصفية بالمشروع',
            value: _projectFilter,
            items: <DropdownMenuItem<String>>[
              const DropdownMenuItem<String>(
                value: 'all',
                child: Text('كل المشاريع'),
              ),
              for (final project in allProjects)
                DropdownMenuItem<String>(
                  value: (project['id'] ?? project['projectId']).toString(),
                  child: Text(_projectLabel(project)),
                ),
            ],
            onChanged: (value) {
              if (value == null || value == _projectFilter) return;
              setState(() => _projectFilter = value);
            },
          ),
          AppSpacing.verticalLg,

          // 2) أولاً: كم صرف (يظهر في تقرير الصرف فقط)
          if (_showSpend) ...<Widget>[
            _sectionBar(
              _showsBoth
                  ? 'أولاً : كم صرف المشروع — حركة الصرف اليومي والرصيد التراكمي'
                  : 'كم صرف المشروع — حركة الصرف اليومي والرصيد التراكمي',
              _yellowBar,
            ),
            AppSpacing.verticalSm,
            _spendSummaryTable(summary),
            AppSpacing.verticalMd,
            _spendCategoriesTable(summary),
            AppSpacing.verticalMd,
            _sourcesTable(summary),
            AppSpacing.verticalSm,
            const _ReportNote(
              'الصرف التراكمي = التكاليف الفعلية المسجلة على البنود + التكاليف '
              'المحملة. حركة اليوم من تسجيلات المشرف على البنود، وأثر تعديل '
              'الأسعار ليس صرفًا جديدًا. سندات الصرف والديزل والصيانة مصادر '
              'مستقلة تُعرض للمقارنة ولا تُجمع مع تكاليف البنود لتفادي الازدواج.',
            ),
          ],

          // 3) ثانياً: كم أنجز (يظهر في تقرير الإنجاز فقط)
          if (_showProgress) ...<Widget>[
            AppSpacing.verticalLg,
            _sectionBar(
              _showsBoth
                  ? 'ثانياً : كم أنجز المشروع — كمية الأعمال المنفذة ونسب '
                      'الإنجاز لبنود المشروع'
                  : 'كم أنجز المشروع — كمية الأعمال المنفذة ونسب الإنجاز '
                      'للبنود',
              _yellowBar,
            ),
            AppSpacing.verticalSm,
            _progressSummaryTable(summary),
            AppSpacing.verticalMd,
            _itemsTable(summary, visibleItems, items.length),
            AppSpacing.verticalSm,
            _itemsTotalsTable(summary),
            if (summary.dailyWorkRows.isNotEmpty) ...<Widget>[
              AppSpacing.verticalLg,
              _sectionBar('ملخص بالأعمال التفصيلية المنفذة اليوم', _yellowBar),
              AppSpacing.verticalSm,
              _worksTable(summary),
            ],

            // 4) العمالة والمعدات والمواد والمحروقات: شواهد الإنجاز
            AppSpacing.verticalLg,
            _sectionBar(
              'بيان العمالة والمعدات والمواد الموردة والمحروقات من التقارير '
              'اليومية',
              _beigeBar,
            ),
            AppSpacing.verticalSm,
            _laborStatsTable(summary),
            _equipmentDieselTable(summary),
            if (summary.equipment.isNotEmpty) ...<Widget>[
              AppSpacing.verticalMd,
              _resourcesTable(
                'المعدات التي تم العمل بها اليوم',
                summary.equipment,
              ),
            ],
            if (summary.workers.isNotEmpty) ...<Widget>[
              AppSpacing.verticalMd,
              _resourcesTable(
                'أسماء العمال في الموقع وساعات العمل',
                summary.workers,
              ),
            ],
            if (summary.materials.isNotEmpty) ...<Widget>[
              AppSpacing.verticalMd,
              _resourcesTable(
                'المواد الموردة والمصروفة والمتبقي',
                summary.materials,
              ),
            ],
            if (summary.workers.isEmpty &&
                summary.equipment.isEmpty &&
                summary.fuel.isEmpty &&
                summary.materials.isEmpty)
              const _ReportNote(
                'لم يحفظ مشرف الموقع تقريرًا لهذا اليوم؛ تظهر جداول العمالة '
                'والمعدات والمواد والمحروقات عند حفظ التقرير اليومي.',
              ),
          ],

          // 5) ملخص المشاريع
          AppSpacing.verticalLg,
          _sectionBar(
            _showsBoth
                ? 'ملخص الصرف والإنجاز لكل مشروع'
                : _showSpend
                    ? 'ملخص الصرف لكل مشروع'
                    : 'ملخص الإنجاز لكل مشروع',
            _greenBar,
          ),
          AppSpacing.verticalSm,
          _projectsTable(summary),

          if (summary.notes.isNotEmpty) ...<Widget>[
            AppSpacing.verticalLg,
            _sectionBar('ملاحظات تقارير الموقع اليوم', _beigeBar),
            AppSpacing.verticalSm,
            _textBox(summary.notes),
          ],

          AppSpacing.verticalLg,
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            runSpacing: 8,
            children: <Widget>[
              FilledButton.icon(
                onPressed: () => _preview(summary),
                icon: const Icon(Icons.preview_outlined),
                label: const Text('معاينة التقرير'),
              ),
              FilledButton.icon(
                onPressed: _printing ? null : () => _print(summary),
                icon: _printing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.picture_as_pdf_outlined),
                label: const Text('طباعة / حفظ PDF'),
              ),
            ],
          ),
          AppSpacing.verticalSm,
          Center(
            child: Text(
              'أُنشئ هذا التقرير آليًا بتوقيت '
              '${_two(summary.generatedAt.hour)}:${_two(summary.generatedAt.minute)} '
              '— ${_showProgress ? 'رقم التقرير ${summary.reportNumber}' : 'تقرير الصرف'}',
              style: AppTextStyles.small,
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }

  // ----------------------------------------------------------
  // جداول التقرير
  // ----------------------------------------------------------

  Widget _spendSummaryTable(AdminDailySummary summary) {
    final rows = <List<String>>[
      <String>[
        'صافي حركة تكلفة المشرف اليوم (${summary.dateText})',
        _money(summary.dailySpend),
      ],
      <String>[
        'التكاليف الفعلية المسجلة على البنود (تراكمي)',
        _money(summary.itemsActualTotal),
      ],
      <String>[
        'أثر تعديل الأسعار في اليوم (منفصل — ليس صرفًا)',
        _money(summary.priceChange),
      ],
      <String>[
        'قيمة المنفذ اليوم حسب أسعار العقد',
        _money(summary.dailyValueTotal),
      ],
      <String>[
        'قيمة الأعمال المنفذة حسب أسعار العقد (تراكمي)',
        _money(summary.executedValueTotal),
      ],
      <String>[
        'التكلفة التقديرية المخططة للبنود (للمقارنة)',
        _money(summary.plannedTotal),
      ],
      <String>[
        'نسبة الصرف من المخطط',
        _percent(summary.spendAgainstPlanned * 100),
      ],
    ];
    return _table(
      const <String>['البيان', 'القيمة (ريال)'],
      rows,
      const <int, TableColumnWidth>{
        0: FlexColumnWidth(68),
        1: FlexColumnWidth(32),
      },
    );
  }

  Widget _spendCategoriesTable(AdminDailySummary summary) {
    final rows = <List<String>>[
      for (final category in summary.categories)
        <String>[
          category.label,
          _money(category.actual),
          _money(category.planned),
          category.planned > 0
              ? _percent(category.actual / category.planned * 100)
              : '—',
        ],
      <String>[
        'الإجمالي',
        _money(summary.itemsActualTotal),
        _money(summary.plannedTotal),
        summary.plannedTotal > 0
            ? _percent(summary.spendAgainstPlanned * 100)
            : '—',
      ],
    ];
    return _table(
      const <String>['قسم التكلفة', 'الفعلي (ريال)', 'المخطط (ريال)', 'النسبة'],
      rows,
      const <int, TableColumnWidth>{
        0: FlexColumnWidth(46),
        1: FlexColumnWidth(20),
        2: FlexColumnWidth(20),
        3: FlexColumnWidth(14),
      },
      boldLastRow: true,
    );
  }

  Widget _sourcesTable(AdminDailySummary summary) {
    final rows = <List<String>>[
      for (final source in summary.sources)
        <String>[
          source.label,
          _money(source.dailyAmount),
          _money(source.cumulativeAmount),
          source.note,
        ],
    ];
    return _table(
      const <String>[
        'مصدر الصرف المستقل',
        'اليوم (ريال)',
        'التراكمي (ريال)',
        'ملاحظة',
      ],
      rows,
      const <int, TableColumnWidth>{
        0: FlexColumnWidth(30),
        1: FlexColumnWidth(16),
        2: FlexColumnWidth(18),
        3: FlexColumnWidth(36),
      },
    );
  }

  Widget _progressSummaryTable(AdminDailySummary summary) {
    final perUnit = summary.achievementByUnit.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final rows = <List<String>>[
      <String>['عدد المشاريع', '${summary.projects.length}'],
      <String>['عدد البنود / المكتملة',
        '${summary.totalItems} / ${summary.completedItems}'],
      <String>[
        'نسبة الإنجاز الإجمالية بالكميات (الوحدات المتماثلة)',
        _percent(summary.achievementByQuantity * 100),
      ],
      for (final entry in perUnit)
        <String>[
          'نسبة الإنجاز لوحدة «${entry.key}»',
          _percent(entry.value * 100),
        ],
      <String>[
        'نسبة الإنجاز بالقيمة حسب العقد',
        summary.contractValueTotal > 0
            ? _percent(summary.executedValueTotal /
                summary.contractValueTotal *
                100)
            : '—',
      ],
      <String>['تقارير الموقع المحفوظة في اليوم', '${summary.reportCount}'],
    ];
    return _table(
      const <String>['البيان', 'القيمة'],
      rows,
      const <int, TableColumnWidth>{
        0: FlexColumnWidth(70),
        1: FlexColumnWidth(30),
      },
    );
  }

  Widget _itemsTable(
    AdminDailySummary summary,
    List<AdminSummaryItemRow> rows,
    int totalRows,
  ) {
    final effectiveRows = rows.isEmpty
        ? <List<String>>[
            <String>[
              'لا توجد بنود مسجلة',
              ...List<String>.filled(11, '—'),
            ],
          ]
        : <List<String>>[
            for (final row in rows)
              <String>[
                '${row.number}',
                row.projectCode.isEmpty
                    ? row.projectName
                    : '${row.projectCode} — ${row.projectName}',
                row.name,
                row.unit,
                _money(row.unitPrice),
                _qty(row.contractQuantity),
                _qty(row.previousQuantity),
                _qty(row.currentQuantity),
                _qty(row.totalQuantity),
                row.dailyChange == 0 ? '—' : _money(row.dailyChange),
                row.actualCost == 0 ? '—' : _money(row.actualCost),
                _percent(row.achievement * 100),
              ],
          ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            columnSpacing: 10,
            horizontalMargin: 6,
            border: TableBorder.all(color: _grid, width: 0.55),
            headingRowColor: const WidgetStatePropertyAll<Color>(_bannerBg),
            dataRowMinHeight: 28,
            dataRowMaxHeight: 48,
            columns: <DataColumn>[
              for (final label in const <String>[
                'م',
                'المشروع',
                'تفاصيل وبيانات البند',
                'الوحدة',
                'سعر الوحدة التعاقدي',
                'الكمية التعاقدية',
                'المنفذ سابقًا',
                'المنفذ حاليًا',
                'الإجمالي الكلي',
                'صافي التكلفة الفعلية اليوم',
                'إجمالي التكلفة الفعلية للبند',
                'نسبة الإنجاز',
              ])
                DataColumn(
                  label: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
            ],
            rows: <DataRow>[
              for (final values in effectiveRows)
                DataRow(cells: <DataCell>[
                  for (final value in values)
                    DataCell(
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 170),
                        child: Text(
                          value,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 9),
                        ),
                      ),
                    ),
                ]),
            ],
          ),
        ),
        if (totalRows > rows.length)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => setState(() => _showAllItems = true),
              icon: const Icon(Icons.expand_more, size: 18),
              label: Text(
                'عرض كل البنود (${totalRows - rows.length} بندًا متبقيًا)',
              ),
            ),
          ),
        AppSpacing.verticalXs,
        Text(
          'إجمالي بنود التقرير: ${summary.totalItems} بند.',
          style: AppTextStyles.small,
        ),
      ],
    );
  }

  Widget _itemsTotalsTable(AdminDailySummary summary) {
    final totals = <List<String>>[
      <String>[
        'الإجمالي',
        _money(summary.dailySpend),
        _qty(summary.allItems
            .fold<double>(0, (sum, row) => sum + row.totalQuantity)),
        _money(summary.itemsActualTotal),
      ],
      <String>[
        'نسبة الإنجاز',
        summary.contractValueTotal > 0
            ? _percent(summary.dailyValueTotal / summary.contractValueTotal * 100)
            : '—',
        _percent(summary.achievementByQuantity * 100),
        summary.contractValueTotal > 0
            ? _percent(summary.executedValueTotal /
                summary.contractValueTotal *
                100)
            : '—',
      ],
    ];
    return _table(
      const <String>[
        'البيان',
        'صافي التكلفة الفعلية اليوم (ريال)',
        'إجمالي الكميات المنفذة',
        'إجمالي التكاليف الفعلية (ريال)',
      ],
      totals,
      const <int, TableColumnWidth>{
        0: FlexColumnWidth(34),
        1: FlexColumnWidth(22),
        2: FlexColumnWidth(20),
        3: FlexColumnWidth(24),
      },
      headerColor: _beigeBar,
      boldLastRow: true,
    );
  }

  Widget _worksTable(AdminDailySummary summary) {
    final rows = summary.dailyWorkRows;
    final half = (rows.length / 2).ceil();
    return _table(
      const <String>['م', 'وصف العمل', 'رقم البند', 'م', 'وصف العمل', 'رقم البند'],
      <List<String>>[
        for (var i = 0; i < half; i++)
          <String>[
            '${i + 1}',
            rows[i].description,
            rows[i].itemNumber,
            i + half < rows.length ? '${i + half + 1}' : '',
            i + half < rows.length ? rows[i + half].description : '',
            i + half < rows.length ? rows[i + half].itemNumber : '',
          ],
      ],
      const <int, TableColumnWidth>{
        0: FlexColumnWidth(4),
        1: FlexColumnWidth(40),
        2: FlexColumnWidth(9),
        3: FlexColumnWidth(4),
        4: FlexColumnWidth(40),
        5: FlexColumnWidth(9),
      },
      headerColor: _yellowBar,
    );
  }

  Widget _laborStatsTable(AdminDailySummary summary) {
    return _table(
      const <String>['البيان', 'العدد', 'البيان', 'العدد'],
      <List<String>>[
        <String>['عدد العمالة / الكادر التنفيذي', '${summary.laborCount}',
          'عدد السائقين', '${summary.driversCount}'],
        <String>['الكادر المشرف', '${summary.supervisorsCount}',
          'مهندس مساح', '${summary.surveyorsCount}'],
        <String>[
          'المعدات التي تم العمل بها',
          '${summary.equipment.isNotEmpty ? summary.equipment.length : summary.activeEquipmentCount}',
          'تقارير الموقع المحفوظة',
          '${summary.reportCount}',
        ],
      ],
      const <int, TableColumnWidth>{
        0: FlexColumnWidth(34),
        1: FlexColumnWidth(16),
        2: FlexColumnWidth(34),
        3: FlexColumnWidth(16),
      },
    );
  }

  /// بيان كميات المحروقات (الديزل – لتر) من تقارير اليوم المحفوظة.
  Widget _equipmentDieselTable(AdminDailySummary summary) {
    if (summary.fuel.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: _table(
        const <String>[
          'المعدة',
          'السابقة (لتر)',
          'الحالية (لتر)',
          'التراكمية (لتر)',
        ],
        <List<String>>[
          for (final row in summary.fuel)
            <String>[
              row.label,
              ProjectCosts.formatNumber(_numberIn(row.detail)),
              ProjectCosts.formatNumber(_numberIn(row.value)),
              ProjectCosts.formatNumber(
                _numberIn(row.detail) + _numberIn(row.value),
              ),
            ],
        ],
        const <int, TableColumnWidth>{
          0: FlexColumnWidth(40),
          1: FlexColumnWidth(20),
          2: FlexColumnWidth(20),
          3: FlexColumnWidth(20),
        },
      ),
    );
  }

  /// يستخرج أول رقم من نص عربي مثل «السابقة: 360 لتر».
  double _numberIn(String text) {
    final match = RegExp(r'-?\d+(?:\.\d+)?').firstMatch(text);
    return match == null ? 0 : (double.tryParse(match.group(0)!) ?? 0);
  }

  Widget _resourcesTable(
    String title,
    List<AdminSummaryResourceRow> rows,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(title, style: AppTextStyles.cardTitle),
        AppSpacing.verticalXs,
        _table(
          const <String>['الاسم', 'التفاصيل', 'القيمة'],
          <List<String>>[
            for (final row in rows)
              <String>[row.label, row.detail, row.value],
          ],
          const <int, TableColumnWidth>{
            0: FlexColumnWidth(36),
            1: FlexColumnWidth(34),
            2: FlexColumnWidth(30),
          },
        ),
      ],
    );
  }

  Widget _projectsTable(AdminDailySummary summary) {
    // أعمدة كل تقرير مستقلة: الصرف لا يعرض نسب الإنجاز، والإنجاز لا يعرض
    // أرقام الصرف، حتى يكون كل تقرير مكتفيًا بموضوعه.
    final bool spend = _showSpend;
    final bool progress = _showProgress;

    final headers = <String>[
      'المشروع',
      'قيمة العقد',
      if (spend) 'التكلفة الفعلية التراكمية',
      if (spend) 'حركة الصرف اليوم',
      if (progress) 'قيمة المنفذ اليوم',
      if (progress) 'نسبة الإنجاز',
    ];

    final rows = <List<String>>[
      for (final project in summary.projects)
        <String>[
          project.code.isEmpty ? project.name : '${project.code} — ${project.name}',
          project.contractValue > 0 ? _money(project.contractValue) : '—',
          if (spend) _money(project.itemsActual),
          if (spend) _money(project.dailyChange),
          if (progress) _money(project.dailyValue),
          if (progress) _percent(project.achievementByQuantity * 100),
        ],
    ];

    return _table(
      headers,
      rows,
      <int, TableColumnWidth>{
        0: const FlexColumnWidth(30),
        1: const FlexColumnWidth(16),
        for (var i = 2; i < headers.length; i++) i: const FlexColumnWidth(14),
      },
    );
  }

  // ----------------------------------------------------------
  // أدوات العرض
  // ----------------------------------------------------------

  Widget _sectionBar(String title, Color color) => Container(
    width: double.infinity,
    color: color,
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
    child: Text(
      title,
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
    ),
  );

  /// جدول بيانات: `Table` عند عدد أعمدة لا يزيد على أربعة، و`DataTable`
  /// قابل للتمرير أفقيًا عند الجداول العريضة حتى لا تنضغط خاناتها على
  /// الهاتف (نفس سلوك جداول التقرير اليومي).
  Widget _table(
    List<String> headers,
    List<List<String>> rows,
    Map<int, TableColumnWidth> widths, {
    Color headerColor = _labelBg,
    bool boldLastRow = false,
  }) {
    final effectiveRows = rows.isEmpty
        ? <List<String>>[
            <String>[
              'لا توجد بيانات مسجلة',
              ...List<String>.filled(headers.length - 1, '—'),
            ],
          ]
        : rows;

    if (headers.length <= 4) {
      return Table(
        border: TableBorder.all(color: _grid, width: 0.55),
        columnWidths: widths,
        children: <TableRow>[
          TableRow(
            decoration: BoxDecoration(color: headerColor),
            children: <Widget>[
              for (final header in headers) _cell(header, bold: true),
            ],
          ),
          for (var index = 0; index < effectiveRows.length; index++)
            TableRow(
              decoration: boldLastRow && index == effectiveRows.length - 1
                  ? const BoxDecoration(color: _beigeBar)
                  : null,
              children: <Widget>[
                for (final value in effectiveRows[index]) _cell(value),
              ],
            ),
        ],
      );
    }

    // جداول عريضة: تمرير أفقي بدل ضغط الخانات على الهاتف.
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        columnSpacing: 12,
        horizontalMargin: 6,
        border: TableBorder.all(color: _grid, width: 0.55),
        headingRowColor: WidgetStatePropertyAll<Color>(headerColor),
        dataRowMinHeight: 30,
        dataRowMaxHeight: 56,
        columns: <DataColumn>[
          for (final header in headers)
            DataColumn(
              label: Text(
                header,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold),
              ),
            ),
        ],
        rows: <DataRow>[
          for (var index = 0; index < effectiveRows.length; index++)
            DataRow(
              color: WidgetStatePropertyAll<Color?>(
                boldLastRow && index == effectiveRows.length - 1
                    ? _beigeBar
                    : null,
              ),
              cells: <DataCell>[
                for (final value in effectiveRows[index])
                  DataCell(
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 240),
                      child: Text(
                        value,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 9),
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _cell(String value, {bool bold = false}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
    alignment: Alignment.center,
    child: Text(
      value,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 10,
        fontWeight: bold ? FontWeight.bold : FontWeight.normal,
        color: AppColors.textPrimary,
      ),
    ),
  );

  Widget _textBox(String value) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      border: Border.all(color: _grid, width: 0.55),
      color: Colors.white,
    ),
    child: Text(value, style: AppTextStyles.body),
  );

  String _money(double value) => ProjectCosts.formatNumber(value);

  String _qty(double value) => ProjectCosts.formatNumber(value);

  String _percent(double value) => '${value.toStringAsFixed(2)}%';

  static String _two(int value) => value.toString().padLeft(2, '0');
}

// ============================================================
// غلاف التقرير — نفس ترويسة «التقرير اليومي»
// ============================================================

class _CoverBlock extends StatelessWidget {
  const _CoverBlock({required this.summary, required this.kind});

  final AdminDailySummary summary;
  final AdminTotalsReportKind kind;

  /// شارة عنوان الغلاف حسب نوع التقرير.
  String get _badge => switch (kind) {
        AdminTotalsReportKind.spend => 'تقرير كم صرف',
        AdminTotalsReportKind.progress => 'تقرير كم أنجز',
        AdminTotalsReportKind.both => 'تقرير كم صرف وكم أنجز',
      };

  /// عنوان نطاق التقرير: مشروع واحد عند التصفية، أو كل المشاريع.
  String get _scopeLabel {
    final projects = summary.projects;
    if (projects.length == 1) return projects.single.name;
    return 'كل المشاريع — ${projects.length} مشروع';
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: _border, width: 0.8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          ReportPageMasthead(
            governorate: summary.governorate,
            weekday: summary.weekday,
            dateText: summary.dateText,
            hijriText: summary.hijriText,
            reportNumber: summary.reportNumber,
            height: 100,
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: BoxDecoration(
              border: Border.all(color: _navy, width: 1.2),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Column(
              children: <Widget>[
                const Text(
                  'الوحدة التنفيذية لصيانة الطرق\nوالأماكن العامة',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: _navy,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _scopeLabel,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: _navy,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 6),
              decoration: BoxDecoration(
                color: _navy,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Text(
                _badge,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Center(
            child: Image.asset(
              'assets/icon/roads_authority_logo.png',
              width: 120,
              height: 84,
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Expanded(
                child: _SignValue(
                  title: 'إعداد — المشرف الرئيسي',
                  value: _stamp(summary.generatedAt),
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: _SignValue(
                  title: 'اعتماد — مدير إدارة المشاريع',
                  value: '',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// تاريخ ووقت الإصدار داخل خانة الإعداد.
  static String _stamp(DateTime at) =>
      '${at.year}/${at.month.toString().padLeft(2, '0')}/'
      '${at.day.toString().padLeft(2, '0')} — '
      '${at.hour.toString().padLeft(2, '0')}:'
      '${at.minute.toString().padLeft(2, '0')}';
}

/// خانة توقيع في غلاف التقرير (كما في غلاف التقرير اليومي).
class _SignValue extends StatelessWidget {
  const _SignValue({required this.title, required this.value});

  final String title;
  final String value;

  @override
  Widget build(BuildContext context) => Container(
    height: 58,
    padding: const EdgeInsets.all(8),
    decoration: BoxDecoration(
      border: Border.all(color: _navy, width: 0.9),
      borderRadius: BorderRadius.circular(3),
    ),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: _navy,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          value,
          style: const TextStyle(fontSize: 10),
        ),
      ],
    ),
  );
}

class _ReportNote extends StatelessWidget {
  const _ReportNote(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: <Widget>[
      const Icon(Icons.info_outline, size: 16, color: AppColors.info),
      const SizedBox(width: 6),
      Expanded(child: Text(text, style: AppTextStyles.small)),
    ],
  );
}

// ------------------------------------------------------------
// ألوان مطابقة لنموذج التقرير اليومي
// ------------------------------------------------------------

const Color _navy = Color(0xff173b68);
const Color _border = Color(0xff596579);
const Color _grid = Color(0xff87919e);
const Color _bannerBg = Color(0xffd9e2f3);
const Color _yellowBar = Color(0xfff7ecc2);
const Color _beigeBar = Color(0xffefe9da);
const Color _greenBar = Color(0xffddebd2);
const Color _labelBg = Color(0xffededed);

/// بيانات التقرير الخام كما تُقرأ من Firestore مرة واحدة.
///
/// التصفية بالمشروع تُعاد محليًا من [build] دون قراءة جديدة، لأن كل
/// الحساب في [AdminDailySummaryBuilder] ولا يحتاج شبكة.
class AdminSummaryInput {
  const AdminSummaryInput({
    required this.date,
    required this.projects,
    required this.items,
    required this.executions,
    required this.costChanges,
    required this.vouchers,
    required this.dieselLogs,
    required this.maintenanceLogs,
    required this.siteReports,
  });

  final DateTime date;
  final List<Map<String, dynamic>> projects;
  final List<Map<String, dynamic>> items;
  final List<Map<String, dynamic>> executions;
  final List<Map<String, dynamic>> costChanges;
  final List<Map<String, dynamic>> vouchers;
  final List<Map<String, dynamic>> dieselLogs;
  final List<Map<String, dynamic>> maintenanceLogs;
  final List<Map<String, dynamic>> siteReports;

  /// يبني الملخص، مع تصفية اختيارية بمشروع واحد (من القائمة المنسدلة).
  AdminDailySummary build({String? justProjectId}) {
    final Set<String> scope =
        justProjectId == null ? const <String>{} : <String>{justProjectId};
    final governorate = projects
        .where((project) =>
            scope.isEmpty ||
            scope.contains((project['id'] ?? '').toString()))
        .map((project) => (project['governorateName'] ?? '').toString().trim())
        .firstWhere((value) => value.isNotEmpty, orElse: () => '');
    return AdminDailySummaryBuilder.build(
      date: date,
      generatedAt: DateTime.now(),
      governorate: governorate.isEmpty ? 'صنعاء' : governorate,
      projectDocs: projects,
      itemDocs: items,
      executions: executions,
      costChanges: costChanges,
      vouchers: vouchers,
      dieselLogs: dieselLogs,
      maintenanceLogs: maintenanceLogs,
      siteReports: siteReports,
      projectIds: scope,
    );
  }
}

/// تحميل بيانات التقرير من الاستعلامات المقيّدة بنطاق المستخدم.
///
/// لا تعني [projectIds] الفارغة صلاحية عامة؛ النطاق العام يمنحه
/// ProjectAccess للمشرف الرئيسي وحده. بقية الحسابات تُحصر في projectIds
/// المسموحة المحسوبة من المحافظة والإسناد الصريح.
/// بثّ مباشر لبيانات التقرير بنفس قيود [loadAdminSummaryInput]
/// ونطاقها تمامًا (المشاريع والمجموعات السبع مدمجة بأحدث قيمة).
Stream<AdminSummaryInput> watchAdminSummaryInput({
  required DateTime date,
  required ProjectAccess access,
  Set<String> projectIds = const <String>{},
}) {
  if (!access.isResolved || !access.scope.isValid) {
    throw StateError('تعذر التحقق من نطاق التقارير.');
  }

  final Set<String> requested = projectIds
      .map((id) => id.trim())
      .where((id) => id.isNotEmpty)
      .toSet();
  if (!access.unrestricted && !access.projectIds.containsAll(requested)) {
    throw StateError('المشاريع المطلوبة خارج نطاق المحافظة أو الإسناد.');
  }
  final Set<String>? allowedIds = access.unrestricted && requested.isEmpty
      ? null
      : (requested.isNotEmpty ? requested : access.projectIds);

  final db = FirebaseFirestore.instance;
  final dayStart = DateTime(date.year, date.month, date.day);

  Map<String, dynamic> withId(
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
  ) =>
      <String, dynamic>{...doc.data(), 'id': doc.id};

  List<Map<String, dynamic>> projectRecords(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) =>
      docs
          .where((doc) {
            final String projectId =
                (doc.data()['projectId'] ?? '').toString().trim();
            return projectId.isNotEmpty &&
                (allowedIds == null || allowedIds.contains(projectId));
          })
          .map(withId)
          .toList(growable: false);

  return combineLatestAll<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
    <Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>>>[
      access.projectsStream(db.collection('projects')),
      access.recordsStream(db.collection('items')),
      access.recordsStream(db.collection('item_executions')),
      access.recordsStream(db.collection('item_cost_changes')),
      access.recordsStream(db.collection('vouchers')),
      access.recordsStream(db.collection('diesel_consumption_logs')),
      access.recordsStream(db.collection('maintenance_logs')),
      access.recordsStream(db.collection('daily_site_reports')),
    ],
  ).map(
    (values) => AdminSummaryInput(
      date: dayStart,
      projects: values[0]
          .where((doc) => allowedIds == null || allowedIds.contains(doc.id))
          .map(withId)
          .toList(growable: false),
      items: projectRecords(values[1]),
      executions: projectRecords(values[2]),
      costChanges: projectRecords(values[3]),
      vouchers: projectRecords(values[4]),
      dieselLogs: projectRecords(values[5]),
      maintenanceLogs: projectRecords(values[6]),
      siteReports: projectRecords(values[7]),
    ),
  );
}

Future<AdminSummaryInput> loadAdminSummaryInput({
  required DateTime date,
  required ProjectAccess access,
  Set<String> projectIds = const <String>{},
}) async {
  return watchAdminSummaryInput(
    date: date,
    access: access,
    projectIds: projectIds,
  ).first;
}

/// تسمية المشروع في القائمة المنسدلة.
String _projectLabel(Map<String, dynamic> project) {
  final code = (project['code'] ?? '').toString().trim();
  final name = (project['name'] ?? 'مشروع بدون اسم').toString().trim();
  return code.isEmpty ? name : '$code — $name';
}
