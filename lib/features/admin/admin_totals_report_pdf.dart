import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/utils/admin_daily_summary.dart';
import '../../core/utils/arabic_pdf.dart';
import '../../core/utils/costs.dart';

// ============================================================
// طباعة «تقرير كم صرف وكم أنجز» بنموذج التقرير اليومي
// ============================================================
//
// نفس بنية `daily_site_report_pdf.dart`: ترويسة رسمية (اليوم/التاريخ/
// الموافق/العدد + النسر الجمهوري)، شريط عنوان، معلومات المشاريع، جداول
// التقرير، وتذييل رقم الصفحة. الغلاف بنفس صفحة غلاف «التقرير اليومي».

const PdfColor _navy = PdfColor.fromInt(0xff173b68);
const PdfColor _borderColor = PdfColor.fromInt(0xff596579);
const PdfColor _gridColor = PdfColor.fromInt(0xff87919e);
const PdfColor _bannerBlue = PdfColor.fromInt(0xffd9e2f3);
const PdfColor _yellowBar = PdfColor.fromInt(0xfff8ecc2);
const PdfColor _beigeBar = PdfColor.fromInt(0xffefe9da);
const PdfColor _greenBar = PdfColor.fromInt(0xffddebd2);
const PdfColor _labelBg = PdfColor.fromInt(0xffededed);
const PdfColor _orange = PdfColor.fromInt(0xffe8871e);

/// يبني ملف PDF لتقرير «كم صرف وكم أنجز» من ملخص جاهز بلا قراءة إضافية.
Future<Uint8List> buildAdminTotalsReportPdf(
  AdminDailySummary summary, {
  AdminTotalsReportKind kind = AdminTotalsReportKind.both,
}) async {
  final fonts = await ArabicPdfFonts.load();
  final logo = await _loadAssetImage('assets/icon/roads_authority_logo.png');
  final eagle = await _loadAssetImage('assets/icon/yemen_republic_eagle.png');
  final builder = _AdminTotalsPdf(fonts, summary, logo, eagle, kind);

  final titles = switch (kind) {
    AdminTotalsReportKind.spend => 'تقرير كم صرف — ${summary.dateText}',
    AdminTotalsReportKind.progress => 'تقرير كم أنجز — ${summary.dateText}',
    AdminTotalsReportKind.both => 'تقرير كم صرف وكم أنجز — ${summary.dateText}',
  };
  final doc = pw.Document(title: titles);

  // 1) الغلاف
  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat.a4,
    textDirection: pw.TextDirection.rtl,
    theme: fonts.theme,
    margin: const pw.EdgeInsets.all(28),
    build: (_) => builder.coverPage(),
  ));

  // 2) كم صرف + كم أنجز + ملخص المشاريع
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    textDirection: pw.TextDirection.rtl,
    theme: fonts.theme,
    margin: const pw.EdgeInsets.fromLTRB(14, 12, 14, 12),
    maxPages: 60,
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    header: (_) => builder.pageHeader(
      switch (kind) {
        AdminTotalsReportKind.spend => 'تقرير المشرف الرئيسي : كم صرف '
            'المشاريع عن يوم ${summary.dateText} الموافق ${summary.hijriText}',
        AdminTotalsReportKind.progress => 'تقرير المشرف الرئيسي : كم أنجزت '
            'المشاريع عن يوم ${summary.dateText} الموافق ${summary.hijriText}',
        AdminTotalsReportKind.both => 'تقرير المشرف الرئيسي : كم صرف '
            'المشاريع وكم أنجزت عن يوم ${summary.dateText} '
            'الموافق ${summary.hijriText}',
      },
    ),
    footer: builder.pageFooter,
    build: (_) => <pw.Widget>[
      // أولاً: كم صرف — يظهر في تقرير الصرف فقط
      if (builder.showSpend) ...<pw.Widget>[
        builder.sectionBar(
          builder.showsBoth
              ? 'أولاً : كم صرف المشروع — حركة الصرف اليومي والرصيد '
                  'التراكمي والمقارنة بالمخطط'
              : 'كم صرف المشروع — حركة الصرف اليومي والرصيد التراكمي '
                  'والمقارنة بالمخطط',
          _yellowBar,
        ),
        builder.spendSummaryTable(),
        pw.SizedBox(height: 6),
        builder.spendCategoriesTable(),
        pw.SizedBox(height: 6),
        builder.sourcesTable(),
        pw.SizedBox(height: 4),
        builder.note(
          'الصرف التراكمي = التكاليف الفعلية المسجلة على البنود + التكاليف '
          'المحملة. حركة اليوم من تسجيلات مشرف المشروع، وأثر تعديل الأسعار '
          'ليس صرفًا جديدًا. سندات الصرف والديزل والصيانة مصادر مستقلة لا '
          'تُجمع مع تكاليف البنود.',
        ),
      ],

      // ثانياً: كم أنجز — يظهر في تقرير الإنجاز فقط
      if (builder.showProgress) ...<pw.Widget>[
        if (builder.showSpend) pw.SizedBox(height: 10),
        builder.sectionBar(
          builder.showsBoth
              ? 'ثانياً : كم أنجز المشروع — الكميات المنفذة ونسب الإنجاز '
                  'لبنود المشروع'
              : 'كم أنجز المشروع — الكميات المنفذة ونسب الإنجاز لبنود '
                  'المشروع',
          _yellowBar,
        ),
        builder.progressSummaryTable(),
        pw.SizedBox(height: 6),
        builder.itemsTable(),
        pw.SizedBox(height: 4),
        builder.itemsTotalsTable(),
        if (summary.dailyWorkRows.isNotEmpty) ...<pw.Widget>[
          pw.SizedBox(height: 10),
          builder.sectionBar(
            'ملخص بالأعمال التفصيلية المنفذة اليوم',
            _yellowBar,
          ),
          builder.worksTable(),
        ],
        pw.SizedBox(height: 10),
        builder.sectionBar(
          'بيان العمالة والمعدات والمواد الموردة والمحروقات من التقارير '
          'اليومية',
          _beigeBar,
        ),
        builder.laborStatsTable(),
        if (summary.fuel.isNotEmpty) ...<pw.Widget>[
          pw.SizedBox(height: 6),
          builder.fuelTable(),
        ],
        if (summary.equipment.isNotEmpty) ...<pw.Widget>[
          pw.SizedBox(height: 6),
          builder.resourcesTable(
            'المعدات التي تم العمل بها اليوم',
            summary.equipment,
          ),
        ],
        if (summary.workers.isNotEmpty) ...<pw.Widget>[
          pw.SizedBox(height: 6),
          builder.resourcesTable(
            'أسماء العمال في الموقع وساعات العمل',
            summary.workers,
          ),
        ],
        if (summary.materials.isNotEmpty) ...<pw.Widget>[
          pw.SizedBox(height: 6),
          builder.resourcesTable(
            'المواد الموردة والمصروفة والمتبقي',
            summary.materials,
          ),
        ],
        if (summary.workers.isEmpty &&
            summary.equipment.isEmpty &&
            summary.fuel.isEmpty &&
            summary.materials.isEmpty) ...<pw.Widget>[
          pw.SizedBox(height: 4),
          builder.note(
            'لم يُحفظ تقرير موقع لهذا اليوم؛ تظهر جداول العمالة والمعدات '
            'والمواد والمحروقات عند حفظ التقرير اليومي من مشرف الموقع.',
          ),
        ],
      ],

      // ملخص المشاريع + ملاحظات اليوم
      pw.SizedBox(height: 10),
      builder.sectionBar(
        builder.showsBoth
            ? 'ملخص الصرف والإنجاز لكل مشروع'
            : builder.showSpend
                ? 'ملخص الصرف لكل مشروع'
                : 'ملخص الإنجاز لكل مشروع',
        _greenBar,
      ),
      builder.projectsTable(),
      if (summary.notes.isNotEmpty) ...<pw.Widget>[
        pw.SizedBox(height: 8),
        builder.sectionBar('ملاحظات تقارير الموقع اليوم', _beigeBar),
        builder.textBox(summary.notes),
      ],
    ],
  ));

  return doc.save();
}

class _AdminTotalsPdf {
  _AdminTotalsPdf(
    this.fonts,
    this.summary,
    this.logo,
    this.eagle,
    this.kind,
  );

  final ArabicPdfFonts fonts;
  final AdminDailySummary summary;
  final pw.MemoryImage? logo;
  final pw.MemoryImage? eagle;
  final AdminTotalsReportKind kind;

  /// كل الأقسام (العرض الموحّد).
  bool get showsBoth => kind == AdminTotalsReportKind.both;

  bool get showSpend => kind != AdminTotalsReportKind.progress;

  bool get showProgress => kind != AdminTotalsReportKind.spend;

  /// شارة الغلاف حسب نوع التقرير.
  String get badge => switch (kind) {
        AdminTotalsReportKind.spend => 'تقرير كم صرف',
        AdminTotalsReportKind.progress => 'تقرير كم أنجز',
        AdminTotalsReportKind.both => 'تقرير كم صرف وكم أنجز',
      };

  /// هل القيمة نصية (تحتوي حروفًا) فتُحاذى لليمين بدل الوسط؟
  static bool _hasText(String value) =>
      RegExp(r'[A-Za-z\u0600-\u06FF]').hasMatch(value);

  pw.Widget cell(
    String value, {
    bool bold = false,
    double size = 8,
    pw.TextAlign align = pw.TextAlign.center,
    PdfColor? background,
  }) =>
      pw.Container(
        color: background,
        padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 4),
        child: fonts.text(
          value,
          size: size,
          isBold: bold,
          align: align,
          placeholder: '—',
          lineSpacing: 1.15,
        ),
      );

  pw.Widget sectionBar(String title, PdfColor color) => pw.Container(
        color: color,
        padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        child: fonts.text(title, size: 9.5, isBold: true),
      );

  pw.Widget note(String value) => pw.Container(
        padding: const pw.EdgeInsets.all(5),
        child: fonts.text(value, size: 7.5, color: ArabicPdfFonts.mutedColor),
      );

  pw.Widget textBox(String value) => pw.Container(
        width: double.infinity,
        padding: const pw.EdgeInsets.all(6),
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: _gridColor, width: .6),
        ),
        child: fonts.text(value, size: 9, lineSpacing: 1.35),
      );

  /// جدول RTL: الأعمدة تُمرَّر من اليمين إلى اليسار.
  pw.Widget table(
    List<String> headers,
    List<List<String>> rows,
    List<pw.TableColumnWidth> widths, {
    PdfColor headerColor = _labelBg,
    bool boldLastRow = false,
    String emptyText = 'لا توجد بيانات مسجلة',
  }) {
    final effectiveRows = rows.isEmpty
        ? <List<String>>[
            <String>[emptyText, ...List<String>.filled(headers.length - 1, '—')],
          ]
        : rows;
    return pw.Table(
      border: pw.TableBorder.all(color: _gridColor, width: .55),
      columnWidths: rtlTableColumnWidths(widths),
      defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
      children: <pw.TableRow>[
        pw.TableRow(
          decoration: pw.BoxDecoration(color: headerColor),
          children: rtlTableColumns(<pw.Widget>[
            for (final header in headers) cell(header, bold: true),
          ]),
        ),
        for (var index = 0; index < effectiveRows.length; index++)
          pw.TableRow(
            decoration: boldLastRow && index == effectiveRows.length - 1
                ? const pw.BoxDecoration(color: _beigeBar)
                : null,
            children: rtlTableColumns(<pw.Widget>[
              for (var i = 0; i < headers.length; i++)
                cell(
                  i < effectiveRows[index].length ? effectiveRows[index][i] : '—',
                  // النصوص (الوصف والملاحظات) تُحاذى لليمين لأنها عربية،
                  // والأرقام والنسب تبقى في وسط الخانة.
                  align: _hasText(
                    i < effectiveRows[index].length
                        ? effectiveRows[index][i]
                        : '',
                  )
                      ? pw.TextAlign.right
                      : pw.TextAlign.center,
                ),
            ]),
          ),
      ],
    );
  }

  // ----------------------------------------------------------
  // الترويسة والتذييل
  // ----------------------------------------------------------

  pw.Widget stateBlock() => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: <pw.Widget>[
          fonts.text('الجمهورية اليمنية', size: 11, isBold: true,
              align: pw.TextAlign.center, lineSpacing: 1.1),
          fonts.text('محافظة ${summary.governorate}', size: 9.5, isBold: true,
              align: pw.TextAlign.center, lineSpacing: 1.1),
          fonts.text('الوحدة التنفيذية لصيانة الطرق\nوالأماكن العامة', size: 8.5,
              align: pw.TextAlign.center, lineSpacing: 1.1),
        ],
      );

  pw.Widget dateInfoTable() {
    pw.Widget label(String value) =>
        cell(value, bold: true, size: 7.5, background: _labelBg);
    pw.TableRow row(String labelText, String valueText) => pw.TableRow(
          children: rtlTableColumns(<pw.Widget>[
            label(labelText),
            cell(valueText, bold: true, size: 7.5),
          ]),
        );
    return pw.Table(
      border: pw.TableBorder.all(color: _gridColor, width: .55),
      columnWidths: rtlTableColumnWidths(const <pw.TableColumnWidth>[
        pw.FlexColumnWidth(1),
        pw.FlexColumnWidth(1),
      ]),
      defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
      children: <pw.TableRow>[
        row('اليوم :', summary.weekday),
        row('التاريخ :', summary.dateText),
        row('الموافق :', summary.hijriText),
        row('العدد :', '( ${summary.reportNumber} )'),
      ],
    );
  }

  pw.Widget pageMasthead({double height = 88}) => pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: <pw.Widget>[
          pw.Expanded(flex: 3, child: stateBlock()),
          pw.Expanded(
            flex: 4,
            child: pw.Center(
              child: eagle == null
                  ? pw.SizedBox(height: height)
                  : pw.Image(
                      eagle!,
                      width: height * 1.65,
                      height: height,
                      fit: pw.BoxFit.contain,
                    ),
            ),
          ),
          pw.Expanded(flex: 3, child: dateInfoTable()),
        ],
      );

  /// نطاق التقرير: مشروع واحد عند التصفية، أو كل المشاريع.
  String get scopeLabel {
    final projects = summary.projects;
    if (projects.isEmpty) return 'لا توجد مشاريع مطابقة';
    if (projects.length == 1) return projects.single.name;
    return 'كل المشاريع (${projects.length} مشروع)';
  }

  pw.Widget infoTable() => pw.Table(
        border: pw.TableBorder.all(color: _gridColor, width: .55),
        columnWidths: rtlTableColumnWidths(const <pw.TableColumnWidth>[
          pw.FlexColumnWidth(10),
          pw.FlexColumnWidth(90),
        ]),
        defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
        children: <pw.TableRow>[
          pw.TableRow(children: rtlTableColumns(<pw.Widget>[
            cell('نطاق التقرير', bold: true, size: 7.5, background: _labelBg),
            cell(
              '$scopeLabel — عدد البنود ${summary.totalItems}',
              size: 7.5,
              align: pw.TextAlign.right,
            ),
          ])),
        ],
      );

  pw.Widget pageHeader(String banner) => pw.Container(
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: _borderColor, width: .8),
        ),
        padding: const pw.EdgeInsets.all(5),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: <pw.Widget>[
            pageMasthead(height: 78),
            pw.SizedBox(height: 3),
            pw.Container(
              color: _bannerBlue,
              padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: fonts.text(banner, size: 8.5, isBold: true,
                  align: pw.TextAlign.center),
            ),
            pw.SizedBox(height: 3),
            infoTable(),
          ],
        ),
      );

  pw.Widget pageFooter(pw.Context context) => pw.Container(
        margin: const pw.EdgeInsets.only(top: 5),
        child: pw.Column(
          children: <pw.Widget>[
            pw.Row(
              children: <pw.Widget>[
                pw.Expanded(
                    child: _footerSignature('المشرف الرئيسي', '................')),
                pw.SizedBox(width: 8),
                pw.Expanded(
                    child: _footerSignature('مدير إدارة المشاريع', '................')),
              ],
            ),
            pw.SizedBox(height: 2),
            fonts.text(
              'صفحة ${context.pageNumber} من ${context.pagesCount} — '
              'أُنشئ آليًا ${formatPdfDateTime(summary.generatedAt)}',
              size: 7,
              align: pw.TextAlign.center,
              color: ArabicPdfFonts.mutedColor,
              lineSpacing: 0,
            ),
          ],
        ),
      );

  pw.Widget _footerSignature(String title, String name) => pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: _gridColor, width: .55),
        ),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: <pw.Widget>[
            fonts.text(title, size: 8, isBold: true, lineSpacing: 0),
            fonts.text(name, size: 8, lineSpacing: 0),
          ],
        ),
      );

  // ----------------------------------------------------------
  // الغلاف
  // ----------------------------------------------------------

  pw.Widget coverPage() {
    pw.Widget signBox(String title, String value) => pw.Container(
          height: 58,
          padding: const pw.EdgeInsets.all(8),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: _navy, width: .9),
            borderRadius: pw.BorderRadius.circular(3),
          ),
          child: pw.Column(
            mainAxisAlignment: pw.MainAxisAlignment.center,
            children: <pw.Widget>[
              fonts.text(title, size: 11, isBold: true,
                  align: pw.TextAlign.center, color: _navy),
              pw.SizedBox(height: 5),
              fonts.text(value, size: 10, align: pw.TextAlign.center),
            ],
          ),
        );

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: <pw.Widget>[
        pw.Container(
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: _borderColor, width: .9),
          ),
          padding: const pw.EdgeInsets.all(6),
          child: pageMasthead(height: 88),
        ),
        pw.SizedBox(height: 34),
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 16),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: _navy, width: 1.4),
            borderRadius: pw.BorderRadius.circular(6),
          ),
          child: pw.Column(
            children: <pw.Widget>[
              fonts.text(
                'الوحدة التنفيذية لصيانة الطرق\nوالأماكن العامة',
                size: 13,
                isBold: true,
                align: pw.TextAlign.center,
                color: _navy,
                lineSpacing: 1.4,
              ),
              pw.SizedBox(height: 6),
              fonts.text(
                '$scopeLabel • ${summary.totalItems} بند',
                size: 11,
                isBold: true,
                align: pw.TextAlign.center,
                color: _navy,
              ),
            ],
          ),
        ),
        pw.SizedBox(height: 24),
        pw.Center(
          child: pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 30, vertical: 7),
            decoration: pw.BoxDecoration(
              color: _navy,
              borderRadius: pw.BorderRadius.circular(18),
            ),
            child: fonts.text(
              badge,
              size: 14,
              isBold: true,
              color: PdfColors.white,
              lineSpacing: 0,
            ),
          ),
        ),
        pw.SizedBox(height: 18),
        if (logo != null) ...<pw.Widget>[
          pw.Center(
            child: pw.Image(logo!, width: 150, height: 105, fit: pw.BoxFit.contain),
          ),
          pw.SizedBox(height: 12),
        ],
        fonts.text(
          'الجمهورية اليمنية',
          size: 12,
          isBold: true,
          align: pw.TextAlign.center,
          color: _navy,
        ),
        pw.SizedBox(height: 6),
        fonts.text(
          'محافظة ${summary.governorate}',
          size: 13,
          isBold: true,
          align: pw.TextAlign.center,
          color: _orange,
        ),
        pw.SizedBox(height: 10),
        fonts.text(
          'الوحدة التنفيذية لصيانة الطرق\nوالأماكن العامة',
          size: 15,
          isBold: true,
          align: pw.TextAlign.center,
          color: _navy,
          lineSpacing: 1.3,
        ),
        pw.Spacer(),
        pw.Row(
          children: <pw.Widget>[
            pw.Expanded(
              child: signBox(
                'إعداد — المشرف الرئيسي',
                formatPdfDateTime(summary.generatedAt),
              ),
            ),
            pw.SizedBox(width: 14),
            pw.Expanded(child: signBox('اعتماد — مدير إدارة المشاريع', '')),
          ],
        ),
      ],
    );
  }

  // ----------------------------------------------------------
  // أولاً: كم صرف
  // ----------------------------------------------------------

  pw.Widget spendSummaryTable() => table(
        const <String>['البيان', 'القيمة (ريال)'],
        <List<String>>[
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
        ],
        const <pw.TableColumnWidth>[
          pw.FlexColumnWidth(70),
          pw.FlexColumnWidth(30),
        ],
      );

  pw.Widget spendCategoriesTable() => table(
        const <String>['قسم التكلفة', 'الفعلي (ريال)', 'المخطط (ريال)', 'النسبة'],
        <List<String>>[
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
        ],
        const <pw.TableColumnWidth>[
          pw.FlexColumnWidth(46),
          pw.FlexColumnWidth(20),
          pw.FlexColumnWidth(20),
          pw.FlexColumnWidth(14),
        ],
        boldLastRow: true,
      );

  pw.Widget sourcesTable() => table(
        const <String>[
          'مصدر الصرف المستقل',
          'اليوم (ريال)',
          'التراكمي (ريال)',
          'ملاحظة',
        ],
        <List<String>>[
          for (final source in summary.sources)
            <String>[
              source.label,
              _money(source.dailyAmount),
              _money(source.cumulativeAmount),
              source.note,
            ],
        ],
        const <pw.TableColumnWidth>[
          pw.FlexColumnWidth(28),
          pw.FlexColumnWidth(15),
          pw.FlexColumnWidth(17),
          pw.FlexColumnWidth(40),
        ],
      );

  // ----------------------------------------------------------
  // ثانياً: كم أنجز
  // ----------------------------------------------------------

  pw.Widget progressSummaryTable() {
    final perUnit = summary.achievementByUnit.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    return table(
      const <String>['البيان', 'القيمة'],
      <List<String>>[
        <String>['عدد المشاريع', '${summary.projects.length}'],
        <String>[
          'عدد البنود / المكتملة',
          '${summary.totalItems} / ${summary.completedItems}',
        ],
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
              ? _percent(
                  summary.executedValueTotal / summary.contractValueTotal * 100)
              : '—',
        ],
        <String>[
          'تقارير الموقع المحفوظة في اليوم',
          '${summary.reportCount}',
        ],
      ],
      const <pw.TableColumnWidth>[
        pw.FlexColumnWidth(70),
        pw.FlexColumnWidth(30),
      ],
    );
  }

  pw.Widget itemsTable() => table(
        const <String>[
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
        ],
        <List<String>>[
          for (final row in summary.allItems)
            <String>[
              '${row.number}',
              row.projectCode.isEmpty
                  ? row.projectName
                  : '${row.projectCode} — ${row.projectName}',
              row.name,
              row.unit,
              _money(row.unitPrice),
              ProjectCosts.formatNumber(row.contractQuantity),
              ProjectCosts.formatNumber(row.previousQuantity),
              ProjectCosts.formatNumber(row.currentQuantity),
              ProjectCosts.formatNumber(row.totalQuantity),
              row.dailyChange == 0 ? '—' : _money(row.dailyChange),
              row.actualCost == 0 ? '—' : _money(row.actualCost),
              _percent(row.achievement * 100),
            ],
        ],
        const <pw.TableColumnWidth>[
          pw.FlexColumnWidth(3),
          pw.FlexColumnWidth(16),
          pw.FlexColumnWidth(26),
          pw.FlexColumnWidth(6),
          pw.FlexColumnWidth(9),
          pw.FlexColumnWidth(9),
          pw.FlexColumnWidth(8),
          pw.FlexColumnWidth(8),
          pw.FlexColumnWidth(8),
          pw.FlexColumnWidth(9),
          pw.FlexColumnWidth(10),
          pw.FlexColumnWidth(8),
        ],
        emptyText: 'لا توجد بنود مسجلة',
      );

  pw.Widget itemsTotalsTable() => table(
        const <String>[
          'البيان',
          'صافي التكلفة الفعلية اليوم (ريال)',
          'إجمالي الكميات المنفذة',
          'إجمالي التكاليف الفعلية (ريال)',
        ],
        <List<String>>[
          <String>[
            'الإجمالي',
            _money(summary.dailySpend),
            ProjectCosts.formatNumber(
              summary.allItems.fold<double>(
                0,
                (sum, row) => sum + row.totalQuantity,
              ),
            ),
            _money(summary.itemsActualTotal),
          ],
          <String>[
            'نسبة الإنجاز',
            summary.contractValueTotal > 0
                ? _percent(summary.dailyValueTotal / summary.contractValueTotal * 100)
                : '—',
            _percent(summary.achievementByQuantity * 100),
            summary.contractValueTotal > 0
                ? _percent(
                    summary.executedValueTotal / summary.contractValueTotal * 100)
                : '—',
          ],
        ],
        const <pw.TableColumnWidth>[
          pw.FlexColumnWidth(34),
          pw.FlexColumnWidth(22),
          pw.FlexColumnWidth(20),
          pw.FlexColumnWidth(24),
        ],
        headerColor: _beigeBar,
        boldLastRow: true,
      );

  pw.Widget worksTable() {
    final rows = summary.dailyWorkRows;
    final half = (rows.length / 2).ceil();
    return table(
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
      const <pw.TableColumnWidth>[
        pw.FlexColumnWidth(4),
        pw.FlexColumnWidth(40),
        pw.FlexColumnWidth(9),
        pw.FlexColumnWidth(4),
        pw.FlexColumnWidth(40),
        pw.FlexColumnWidth(9),
      ],
      headerColor: _yellowBar,
    );
  }

  pw.Widget laborStatsTable() => table(
        const <String>['البيان', 'العدد', 'البيان', 'العدد'],
        <List<String>>[
          <String>[
            'عدد العمالة / الكادر التنفيذي',
            '${summary.laborCount}',
            'عدد السائقين',
            '${summary.driversCount}',
          ],
          <String>[
            'الكادر المشرف',
            '${summary.supervisorsCount}',
            'مهندس مساح',
            '${summary.surveyorsCount}',
          ],
          <String>[
            'المعدات التي تم العمل بها',
            '${summary.activeEquipmentCount}',
            'تقارير الموقع المحفوظة',
            '${summary.reportCount}',
          ],
        ],
        const <pw.TableColumnWidth>[
          pw.FlexColumnWidth(34),
          pw.FlexColumnWidth(16),
          pw.FlexColumnWidth(34),
          pw.FlexColumnWidth(16),
        ],
        headerColor: _beigeBar,
      );

  /// بيان كميات المحروقات (الديزل – لتر): السابقة والحالية والتراكمية.
  pw.Widget fuelTable() => table(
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
        const <pw.TableColumnWidth>[
          pw.FlexColumnWidth(40),
          pw.FlexColumnWidth(20),
          pw.FlexColumnWidth(20),
          pw.FlexColumnWidth(20),
        ],
        emptyText: 'لا توجد كميات محروقات مسجلة',
      );

  double _numberIn(String text) {
    final match = RegExp(r'-?\d+(?:\.\d+)?').firstMatch(text);
    return match == null ? 0 : (double.tryParse(match.group(0)!) ?? 0);
  }

  pw.Widget resourcesTable(
    String title,
    List<AdminSummaryResourceRow> rows,
  ) =>
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: <pw.Widget>[
          pw.Container(
            color: _labelBg,
            padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 3),
            child: fonts.text(title, size: 8.5, isBold: true),
          ),
          table(
            const <String>['الاسم', 'التفاصيل', 'القيمة'],
            <List<String>>[
              for (final row in rows) <String>[row.label, row.detail, row.value],
            ],
            const <pw.TableColumnWidth>[
              pw.FlexColumnWidth(36),
              pw.FlexColumnWidth(34),
              pw.FlexColumnWidth(30),
            ],
          ),
        ],
      );

  // ----------------------------------------------------------
  // ملخص المشاريع
  // ----------------------------------------------------------

  pw.Widget projectsTable() {
    // أعمدة كل تقرير مستقلة: الصرف بلا نسب إنجاز، والإنجاز بلا أرقام صرف.
    final bool spendColumn = showSpend;
    final bool progressColumn = showProgress;

    final List<String> headers = <String>[
      'المشروع',
      'قيمة العقد',
      if (spendColumn) 'التكلفة الفعلية التراكمية',
      if (spendColumn) 'حركة الصرف اليوم',
      if (progressColumn) 'قيمة المنفذ اليوم',
      if (progressColumn) 'نسبة الإنجاز',
    ];

    final List<List<String>> rows = <List<String>>[
      for (final project in summary.projects)
        <String>[
          project.code.isEmpty
              ? project.name
              : '${project.code} — ${project.name}',
          project.contractValue > 0 ? _money(project.contractValue) : '—',
          if (spendColumn) _money(project.itemsActual),
          if (spendColumn) _money(project.dailyChange),
          if (progressColumn) _money(project.dailyValue),
          if (progressColumn) _percent(project.achievementByQuantity * 100),
        ],
    ];

    return table(
      headers,
      rows,
      <pw.TableColumnWidth>[
        const pw.FlexColumnWidth(30),
        const pw.FlexColumnWidth(16),
        for (var i = 2; i < headers.length; i++) const pw.FlexColumnWidth(14),
      ],
    );
  }

  String _money(double value) => ProjectCosts.formatNumber(value);

  String _percent(double value) => '${value.toStringAsFixed(2)}%';
}

Future<pw.MemoryImage?> _loadAssetImage(String assetPath) async {
  try {
    final data = await rootBundle.load(assetPath);
    final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    return bytes.isEmpty ? null : pw.MemoryImage(bytes);
  } catch (_) {
    return null;
  }
}
