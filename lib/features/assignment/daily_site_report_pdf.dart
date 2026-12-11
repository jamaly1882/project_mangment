import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/utils/arabic_pdf.dart';
import 'daily_report_template_data.dart';

const PdfColor _navy = PdfColor.fromInt(0xff173b68);
const PdfColor _borderColor = PdfColor.fromInt(0xff596579);
const PdfColor _gridColor = PdfColor.fromInt(0xff87919e);
const PdfColor _bannerBlue = PdfColor.fromInt(0xffd9e2f3);
const PdfColor _yellowBar = PdfColor.fromInt(0xfff8ecc2);
const PdfColor _beigeBar = PdfColor.fromInt(0xffefe9da);
const PdfColor _greenBar = PdfColor.fromInt(0xffddebd2);
const PdfColor _labelBg = PdfColor.fromInt(0xffededed);
const PdfColor _orange = PdfColor.fromInt(0xffe8871e);

/// يبني ملف PDF لـ«نموذج التقرير الفني اليومي» ببنية النموذج المرجعي:
///
/// 1. صفحة غلاف (اليوم/التاريخ/الموافق/العدد واسم المشروع والتوقيعات).
/// 2. التقرير الفني اليومي: كميات الأعمال ونسب الإنجاز والأعمال التفصيلية.
/// 3. التكاليف الفعلية التي سجّلها مشرف المشروع، مع ملخص يومي وتراكمي.
/// 4. بيان العمالة والمعدات والمواد الموردة والمحروقات.
/// 5. صور فوتوغرافية توضح الأعمال المنفذة في الموقع.
Future<Uint8List> buildDailySiteReportPdf(DailyReportTemplateData data) async {
  final fonts = await ArabicPdfFonts.load();
  final logo = await _loadLogo();
  final republicanEagle =
      await _loadBrandImage('assets/icon/yemen_republic_eagle.png');
  final executiveUnitLogo =
      await _loadBrandImage('assets/icon/executive_unit_logo.png');
  final builder = _TemplatePdf(
    fonts,
    data,
    logo,
    republicanEagle,
    executiveUnitLogo,
  );
  final photos = await _loadPhotos(data.photoUrls);

  final doc = pw.Document(
    title: 'التقرير الفني اليومي — ${data.projectName}',
  );

  // ------------------------------------------------------------
  // 1) صفحة الغلاف
  // ------------------------------------------------------------
  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat.a4,
    textDirection: pw.TextDirection.rtl,
    theme: fonts.theme,
    margin: const pw.EdgeInsets.all(28),
    build: (context) => builder.coverPage(),
  ));

  // ------------------------------------------------------------
  // 2) التقرير الفني اليومي (البنود ونسب الإنجاز والأعمال التفصيلية)
  // ------------------------------------------------------------
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    textDirection: pw.TextDirection.rtl,
    theme: fonts.theme,
    margin: const pw.EdgeInsets.fromLTRB(12, 10, 12, 10),
    maxPages: 60,
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    header: (_) => builder.pageHeader(
      'التقرير الفني اليومي و بيان العمالة والمعدات والمواد '
      'والتقييم العام للأعمال المنجزة والأنشطة المرافقة لسير تنفيذ المشروع',
      fullInfo: true,
    ),
    footer: builder.pageFooter,
    build: (_) => [
      builder.sectionBar(
        'أولاً : ملخص بكميات الأعمال المنفذة ونسب الإنجاز لبنود المشروع :',
        _yellowBar,
      ),
      builder.boqTable(),
      builder.boqTotals(),
      pw.SizedBox(height: 6),
      builder.sectionBar(
        'ثانياً : ملخص بالأعمال التفصيلية المنفذة لبنود المشروع :',
        _yellowBar,
      ),
      builder.worksTable(),
      if (data.notes.isNotEmpty) ...[
        pw.SizedBox(height: 6),
        builder.sectionBar('ملاحظات التقرير', _beigeBar),
        builder.textBox(data.notes),
      ],
    ],
  ));

  // ------------------------------------------------------------
  // 3) التكاليف الفعلية المحفوظة من مشرف المشروع
  // ------------------------------------------------------------
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    textDirection: pw.TextDirection.rtl,
    theme: fonts.theme,
    margin: const pw.EdgeInsets.fromLTRB(12, 10, 12, 10),
    maxPages: 60,
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    header: (_) => builder.pageHeader(
      'بيان التكاليف الفعلية المسجلة من مشرف المشروع',
      fullInfo: true,
    ),
    footer: builder.pageFooter,
    build: (_) => [
      if (!data.hasSupervisorCostSnapshot)
        builder.textBox(
          'لم تُحفظ لقطة تكاليف المشرف مع هذا التقرير. '
          'ستظهر التكاليف الفعلية في التقارير الجديدة المحفوظة من شاشة التقرير اليومي.',
        )
      else ...[
        builder.textBox(
          'يعرض هذا البيان التكاليف الفعلية التي سجلها مشرف المشروع من واقع التنفيذ. '
          'أعمدة التكاليف في جدول البنود السابق مأخوذة من هذه الإدخالات الفعلية، '
          'بينما بقيت الكميات التعاقدية وسعر الوحدة ونسبة الإنجاز مرجعاً تعاقدياً. '
          'تفاصيل البنود أدناه من واقع التكلفة الفعلية المسجلة، وأثر تحديث الأسعار '
          'معروض بشكل منفصل عن تغييرات المشرف.'
        ),
        pw.SizedBox(height: 6),
        builder.supervisorCostSummaryTable(),
        pw.SizedBox(height: 8),
        builder.sectionBar(
          'تفاصيل تكاليف البنود التي سجلها المشرف في يوم التقرير',
          _yellowBar,
        ),
        builder.supervisorCostLinesTable(),
        if (data.supervisorCostChanges.isNotEmpty) ...[
          pw.SizedBox(height: 8),
          builder.sectionBar(
            'صافي تغيّر تسجيلات المشرف في يوم التقرير حسب البند',
            _beigeBar,
          ),
          builder.supervisorCostChangesTable(),
        ],
      ],
    ],
  ));

  // ------------------------------------------------------------
  // 4) العمالة والمعدات والمواد والمحروقات
  // ------------------------------------------------------------
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    textDirection: pw.TextDirection.rtl,
    theme: fonts.theme,
    margin: const pw.EdgeInsets.fromLTRB(12, 10, 12, 10),
    maxPages: 60,
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    header: (_) => builder.pageHeader(
      'بيان العمالة والمعدات والمواد الموردة والمحروقات وأنشطة التنفيذ اليومية',
    ),
    footer: builder.pageFooter,
    build: (_) => [
      builder.sectionBar('العماله والمعدات', _beigeBar),
      builder.laborStatsTable(),
      builder.equipmentTable(),
      pw.SizedBox(height: 6),
      builder.sectionBar(
        'المواد الموردة مخزنياً ومصروفاتها (يومية - سابقة - تراكمية) والمتبقي',
        _yellowBar,
      ),
      builder.materialsTable(),
      pw.SizedBox(height: 6),
      builder.sectionBar(
        'بيان كميات المحروقات (الديزل - لتر): السابقة والحالية والتراكمية لجميع المعدات',
        _yellowBar,
      ),
      builder.fuelTable(),
      pw.SizedBox(height: 6),
      builder.sectionBar('اسماء العمالين في الموقع وساعات العمل', _greenBar),
      builder.workersTable(),
    ],
  ));

  // ------------------------------------------------------------
  // 5) الصور الفوتوغرافية
  // ------------------------------------------------------------
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    textDirection: pw.TextDirection.rtl,
    theme: fonts.theme,
    margin: const pw.EdgeInsets.fromLTRB(12, 10, 12, 10),
    maxPages: 60,
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    header: (_) => builder.pageHeader(
      'صور فوتوغرافية توضح الأعمال المنفذة في الموقع',
    ),
    footer: builder.pageFooter,
    build: (_) => [builder.photosPage(photos)],
  ));

  return doc.save();
}

// ============================================================
// بناء أجزاء النموذج
// ============================================================

class _TemplatePdf {
  _TemplatePdf(
    this.fonts,
    this.data,
    this.logo,
    this.republicanEagle,
    this.executiveUnitLogo,
  );

  final ArabicPdfFonts fonts;
  final DailyReportTemplateData data;

  /// الشعار الرسومي للطريق والترس المستخدم على الغلاف.
  final pw.MemoryImage? logo;
  final pw.MemoryImage? republicanEagle;
  final pw.MemoryImage? executiveUnitLogo;

  // ----------------------------------------------------------
  // عناصر عامة
  // ----------------------------------------------------------

  pw.Widget cell(
    dynamic value, {
    bool isBold = false,
    double size = 8,
    pw.TextAlign align = pw.TextAlign.center,
    PdfColor? background,
  }) =>
      pw.Container(
        color: background,
        padding: const pw.EdgeInsets.symmetric(horizontal: 2, vertical: 3),
        child: fonts.text(
          value,
          size: size,
          isBold: isBold,
          align: align,
          placeholder: '—',
          lineSpacing: 1.15,
        ),
      );

  pw.Widget sectionBar(String title, PdfColor color) => pw.Container(
        color: color,
        padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: fonts.text(title, size: 9.5, isBold: true),
      );

  pw.Widget textBox(String value) => pw.Container(
        width: double.infinity,
        padding: const pw.EdgeInsets.all(6),
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: _gridColor, width: .6),
        ),
        child: fonts.text(value, size: 9, lineSpacing: 1.35),
      );

  /// جدول بسيط بترتيب RTL: الأعمدة تُمرَّر من اليمين إلى اليسار.
  pw.Widget table(
    List<String> headers,
    List<List<String>> rows,
    List<pw.TableColumnWidth> widths, {
    PdfColor headerColor = _labelBg,
    bool boldRows = false,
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
      children: [
        pw.TableRow(
          decoration: pw.BoxDecoration(color: headerColor),
          children: rtlTableColumns(<pw.Widget>[
            for (final header in headers)
              cell(header, isBold: true, size: 8),
          ]),
        ),
        for (final row in effectiveRows)
          pw.TableRow(
            children: rtlTableColumns(<pw.Widget>[
              for (var i = 0; i < headers.length; i++)
                cell(
                  i < row.length ? row[i] : '—',
                  isBold: boldRows,
                  align: i == 1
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

  /// كتلة الجمهورية اليمنية في أعلى كل صفحة.
  pw.Widget stateBlock() => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.end,
        children: [
          fonts.text('الجمهورية اليمنية', size: 11, isBold: true, lineSpacing: 1.1),
          fonts.text('محافظة ${data.governorate}', size: 9.5, isBold: true, lineSpacing: 1.1),
          fonts.text(
            'الوحدة التنفيذية لصيانة الطرق والأماكن العامة',
            size: 8.5,
            lineSpacing: 1.1,
          ),
        ],
      );

  /// شعارا الجمهورية والوحدة التنفيذية كما وردا في ملف النموذج المرجعي.
  pw.Widget headerBrandMarks({double height = 40}) => pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.center,
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: [
          if (republicanEagle != null)
            pw.Image(
              republicanEagle!,
              width: height * 1.55,
              height: height,
              fit: pw.BoxFit.contain,
            ),
          if (republicanEagle != null && executiveUnitLogo != null)
            pw.SizedBox(width: 4),
          if (executiveUnitLogo != null)
            pw.Image(
              executiveUnitLogo!,
              width: height * 1.65,
              height: height,
              fit: pw.BoxFit.contain,
            ),
        ],
      );

  /// شريط المعلومات: اليوم والتاريخ والموافق والعدد واسم المشروع والمديرية وقيمة العقد.
  pw.Widget infoTable({bool fullInfo = false}) {
    pw.Widget infoLabel(String value) =>
        cell(value, isBold: true, size: 7.5, background: _labelBg);
    return pw.Column(
      children: [
        pw.Table(
          border: pw.TableBorder.all(color: _gridColor, width: .55),
          columnWidths: rtlTableColumnWidths(const <pw.TableColumnWidth>[
            pw.FlexColumnWidth(6),
            pw.FlexColumnWidth(11),
            pw.FlexColumnWidth(7),
            pw.FlexColumnWidth(12),
            pw.FlexColumnWidth(8),
            pw.FlexColumnWidth(12),
            pw.FlexColumnWidth(6),
            pw.FlexColumnWidth(10),
          ]),
          defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
          children: [
            pw.TableRow(children: rtlTableColumns(<pw.Widget>[
              infoLabel('اليوم :'),
              cell(data.weekday, size: 7.5),
              infoLabel('التاريخ :'),
              cell(data.dateText, size: 7.5),
              infoLabel('الموافق :'),
              cell(data.hijriText, size: 7.5),
              infoLabel('العدد :'),
              cell('( ${data.reportNumber} )', size: 7.5),
            ])),
          ],
        ),
        pw.Table(
          border: pw.TableBorder.all(color: _gridColor, width: .55),
          columnWidths: rtlTableColumnWidths(const <pw.TableColumnWidth>[
            pw.FlexColumnWidth(12),
            pw.FlexColumnWidth(130),
          ]),
          defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
          children: [
            pw.TableRow(children: rtlTableColumns(<pw.Widget>[
              infoLabel('اسم المشروع'),
              cell(data.projectName, size: 7.5, align: pw.TextAlign.right),
            ])),
          ],
        ),
        if (fullInfo)
          pw.Table(
          border: pw.TableBorder.all(color: _gridColor, width: .55),
          columnWidths: rtlTableColumnWidths(const <pw.TableColumnWidth>[
            pw.FlexColumnWidth(9),
            pw.FlexColumnWidth(26),
            pw.FlexColumnWidth(9),
            pw.FlexColumnWidth(22),
            pw.FlexColumnWidth(9),
            pw.FlexColumnWidth(13),
          ]),
          defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
          children: [
            pw.TableRow(children: rtlTableColumns(<pw.Widget>[
              infoLabel('المديرية :'),
              cell(data.district.isEmpty ? '—' : data.district, size: 7.5),
              infoLabel('قيمة العقد'),
              cell(
                data.contractValue > 0
                    ? '${templateMoney(data.contractValue)} ريال'
                    : '—',
                size: 7.5,
              ),
              infoLabel('مدة العقد'),
              cell(
                data.contractDuration > 0
                    ? '${data.contractDuration.round()} يوم'
                    : '—',
                size: 7.5,
              ),
            ])),
          ],
        ),
      ],
    );
  }

  /// ترويسة صفحات المحتوى: كتلة الدولة + الشريط الأزرق + معلومات التقرير.
  pw.Widget pageHeader(String banner, {bool fullInfo = false}) => pw.Container(
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: _borderColor, width: .8),
        ),
        padding: const pw.EdgeInsets.all(5),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(flex: 6, child: stateBlock()),
                pw.Expanded(
                  flex: 4,
                  child: pw.Align(
                    alignment: pw.Alignment.centerLeft,
                    child: headerBrandMarks(height: 38),
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 3),
            pw.Container(
              color: _bannerBlue,
              padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: fonts.text(
                banner,
                size: 9,
                isBold: true,
                align: pw.TextAlign.center,
              ),
            ),
            pw.SizedBox(height: 3),
            infoTable(fullInfo: fullInfo),
          ],
        ),
      );

  /// تذييل التوقيعات في أسفل كل صفحة.
  pw.Widget pageFooter(pw.Context context) => pw.Container(
        margin: const pw.EdgeInsets.only(top: 5),
        child: pw.Column(
          children: [
            pw.Row(
              children: [
                pw.Expanded(child: _footerSignature('المهندس المنفذ', data.engineerName)),
                pw.SizedBox(width: 8),
                pw.Expanded(child: _footerSignature('ضابط القطاع', data.sectorOfficer)),
              ],
            ),
            pw.SizedBox(height: 2),
            fonts.text(
              'صفحة ${context.pageNumber} من ${context.pagesCount}',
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
          children: [
            fonts.text(title, size: 8, isBold: true, lineSpacing: 0),
            fonts.text('م/ $name', size: 8, lineSpacing: 0),
          ],
        ),
      );

  // ----------------------------------------------------------
  // صفحة الغلاف
  // ----------------------------------------------------------

  pw.Widget coverPage() {
    pw.TableRow coverInfoRow(String label, String value) => pw.TableRow(
          children: rtlTableColumns(<pw.Widget>[
            cell(label, isBold: true, size: 9, background: _labelBg),
            cell(value, size: 9),
          ]),
        );

    pw.Widget signBox(String title) => pw.Container(
          height: 54,
          padding: const pw.EdgeInsets.all(8),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: _navy, width: .9),
            borderRadius: pw.BorderRadius.circular(3),
          ),
          child: fonts.text(
            title,
            size: 11,
            isBold: true,
            align: pw.TextAlign.center,
            color: _navy,
          ),
        );

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        // الترويسة العليا: الدولة + بيانات التقرير.
        pw.Container(
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: _borderColor, width: .9),
          ),
          padding: const pw.EdgeInsets.all(6),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              pw.Expanded(
                flex: 3,
                child: pw.Center(child: headerBrandMarks(height: 42)),
              ),
              pw.Expanded(flex: 3, child: stateBlock()),
              pw.Expanded(
                flex: 5,
                child: pw.Table(
                  border: pw.TableBorder.all(color: _gridColor, width: .55),
                  columnWidths: rtlTableColumnWidths(const <pw.TableColumnWidth>[
                    pw.FlexColumnWidth(9),
                    pw.FlexColumnWidth(14),
                  ]),
                  defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
                  children: [
                    coverInfoRow('اليوم :', data.weekday),
                    coverInfoRow('التاريخ :', data.dateText),
                    coverInfoRow('الموافق :', data.hijriText),
                    coverInfoRow('العدد :', '( ${data.reportNumber} )'),
                  ],
                ),
              ),
            ],
          ),
        ),
        pw.SizedBox(height: 42),

        // اسم المشروع.
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 16),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: _navy, width: 1.4),
            borderRadius: pw.BorderRadius.circular(6),
          ),
          child: pw.Column(
            children: [
              fonts.text(
                data.projectName,
                size: 13,
                isBold: true,
                align: pw.TextAlign.center,
                color: _navy,
                lineSpacing: 1.4,
              ),
              if (data.district.isNotEmpty) ...[
                pw.SizedBox(height: 6),
                fonts.text(
                  'مديرية ${data.district}',
                  size: 10.5,
                  isBold: true,
                  align: pw.TextAlign.center,
                  color: _navy,
                ),
              ],
            ],
          ),
        ),
        pw.SizedBox(height: 26),

        // عنوان التقرير.
        pw.Center(
          child: pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 30, vertical: 7),
            decoration: pw.BoxDecoration(
              color: _navy,
              borderRadius: pw.BorderRadius.circular(18),
            ),
            child: fonts.text(
              'التقرير اليومي',
              size: 14,
              isBold: true,
              color: PdfColors.white,
              lineSpacing: 0,
            ),
          ),
        ),
        pw.SizedBox(height: 18),

        // شعار الهيئة (الترس والطريق).
        if (logo != null) ...[
          pw.Center(
            child: pw.Image(
              logo!,
              width: 158,
              height: 110,
              fit: pw.BoxFit.contain,
            ),
          ),
          pw.SizedBox(height: 14),
        ],

        // اسم الوحدة والمحافظة.
        fonts.text(
          'الوحدة التنفيذية لصيانة الطرق والأماكن العامة',
          size: 15,
          isBold: true,
          align: pw.TextAlign.center,
          color: _navy,
          lineSpacing: 1.3,
        ),
        pw.SizedBox(height: 8),
        fonts.text(
          'محافظة ${data.governorate}',
          size: 13,
          isBold: true,
          align: pw.TextAlign.center,
          color: _orange,
        ),
        pw.Spacer(),

        // التوقيعات.
        pw.Row(
          children: [
            pw.Expanded(child: signBox('مهندس المشروع')),
            pw.SizedBox(width: 14),
            pw.Expanded(child: signBox('مدير المشروع')),
          ],
        ),
      ],
    );
  }

  // ----------------------------------------------------------
  // أولاً: جدول كميات الأعمال المنفذة
  // ----------------------------------------------------------

  List<String> get _boqHeaders => <String>[
        'م',
        'تفاصيل وبيانات البند',
        'الوحدة',
        'سعر الوحدة التعاقدي',
        'الكمية التعاقدية',
        'الكمية المنفذة سابقا',
        'الكمية المنفذة الحالية',
        data.hasSupervisorCostSnapshot
            ? 'صافي التكلفة الفعلية اليوم'
            : 'قيمة المنفذ حاليا حسب العقد',
        'الإجمالي الكلي للأعمال',
        data.hasSupervisorCostSnapshot
            ? 'إجمالي التكلفة الفعلية للبند'
            : 'قيمة المنفذ حسب العقد',
        'نسبة الإنجاز للبند',
        'ملاحظات',
      ];

  static const List<pw.TableColumnWidth> _boqWidths = <pw.TableColumnWidth>[
    pw.FlexColumnWidth(3.5),
    pw.FlexColumnWidth(38),
    pw.FlexColumnWidth(5.5),
    pw.FlexColumnWidth(9),
    pw.FlexColumnWidth(10.5),
    pw.FlexColumnWidth(10.5),
    pw.FlexColumnWidth(10.5),
    pw.FlexColumnWidth(9),
    pw.FlexColumnWidth(10),
    pw.FlexColumnWidth(11),
    pw.FlexColumnWidth(8.5),
    pw.FlexColumnWidth(12),
  ];

  TemplateSupervisorCostItem? _costItemFor(
    Iterable<TemplateSupervisorCostItem> items,
    String itemId,
  ) {
    if (itemId.isEmpty) return null;
    for (final item in items) {
      if (item.itemId == itemId) return item;
    }
    return null;
  }

  double? _dailyActualCostFor(String itemId) {
    for (final change in data.supervisorCostChanges) {
      if (change.itemId == itemId) return change.amount;
    }
    return _costItemFor(data.supervisorCostItems, itemId)?.actualTotal;
  }

  double? _totalActualCostFor(String itemId) =>
      _costItemFor(data.supervisorActualCostItems, itemId)?.actualTotal;

  String _costValue(double? value) =>
      value == null ? '—' : templateMoney(value);

  List<String> _boqRow(TemplateBoqRow row) => <String>[
        '${row.number}',
        row.description,
        row.unit,
        templateMoney(row.unitPrice),
        templateQty(row.contractQuantity),
        templateQty(row.previousQuantity),
        templateQty(row.currentQuantity),
        data.hasSupervisorCostSnapshot
            ? _costValue(_dailyActualCostFor(row.itemId))
            : templateMoney(row.currentValue),
        templateQty(row.totalQuantity),
        data.hasSupervisorCostSnapshot
            ? _costValue(_totalActualCostFor(row.itemId))
            : templateMoney(row.totalValue),
        templatePercent(row.achievement * 100),
        row.notes,
      ];

  pw.Widget boqTable() => table(
        _boqHeaders,
        [for (final row in data.boqRows) _boqRow(row)],
        _boqWidths,
      );

  /// صفّا الإجمالي ونسبة الإنجاز أسفل الجدول.
  pw.Widget boqTotals() {
    List<String> totalsRow(String label, List<String> tail) => <String>[
          '',
          label,
          '',
          '',
          '',
          '',
          '',
          ...tail,
          '',
          '',
        ];
    return pw.Table(
      border: pw.TableBorder.all(color: _gridColor, width: .55),
      columnWidths: rtlTableColumnWidths(_boqWidths),
      defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
      children: [
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: _beigeBar),
          children: rtlTableColumns(<pw.Widget>[
            for (var i = 0; i < _boqHeaders.length; i++)
              cell(
                totalsRow(
                  data.hasSupervisorCostSnapshot
                      ? 'إجمالي التكاليف الفعلية المسجلة'
                      : 'اجمالي قيمة الأعمال المنجزة في المشروع',
                  <String>[
                    data.hasSupervisorCostSnapshot
                        ? templateMoney(data.supervisorCostSummary.dailyChange)
                        : templateMoney(data.totalCurrentValue),
                    templateQty(data.totalExecutedQuantity),
                    data.hasSupervisorCostSnapshot
                        ? templateMoney(data.supervisorCostSummary.actualTotal)
                        : templateMoney(data.totalExecutedValue),
                  ],
                )[i],
                isBold: true,
                size: 8,
              ),
          ]),
        ),
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: _beigeBar),
          children: rtlTableColumns(<pw.Widget>[
            for (var i = 0; i < _boqHeaders.length; i++)
              cell(
                totalsRow('نسبة الإنجاز', <String>[
                  templatePercent(data.todayAchievementByValue * 100),
                  templatePercent(data.achievementByQuantity * 100),
                  templatePercent(data.achievementByValue * 100),
                ])[i],
                isBold: true,
                size: 8,
              ),
          ]),
        ),
      ],
    );
  }

  /// ملخص تكاليف المشرف: يفصل الفعلي المسجل عن قيمة الأعمال حسب العقد.
  pw.Widget supervisorCostSummaryTable() {
    final summary = data.supervisorCostSummary;
    final recordedCountLabel =
        '${summary.recordedCount} / ${summary.recordedCount + summary.pendingCount}';
    return table(
      const <String>['البيان', 'القيمة (ريال)'],
      <List<String>>[
        <String>[
          'صافي حركة المشرف في يوم التقرير',
          templateMoney(summary.dailyChange),
        ],
        <String>[
          'أثر تحديث الأسعار في اليوم (منفصل)',
          templateMoney(summary.priceChange),
        ],
        <String>[
          'إجمالي الفعلي المسجَّل تراكمياً',
          templateMoney(summary.actualTotal),
        ],
        <String>[
          'إجمالي المخطط المعتمد (للمقارنة)',
          templateMoney(summary.plannedTotal),
        ],
        <String>[
          'الفرق عن المخطط (الفعلي ناقص المخطط)',
          templateMoney(summary.variance),
        ],
        <String>[
          'البنود المسجَّلة / إجمالي البنود',
          recordedCountLabel,
        ],
        <String>[
          'البنود التي شهدت تسجيلاً في يوم التقرير',
          '${summary.dailyRecordedCount}',
        ],
        <String>[
          'بنود بلا تكاليف فعلية مسجلة',
          '${summary.pendingCount}',
        ],
        <String>['أسطر التكلفة الفعلية المسجَّلة', '${summary.lineCount}'],
      ],
      const <pw.TableColumnWidth>[
        pw.FlexColumnWidth(70),
        pw.FlexColumnWidth(30),
      ],
    );
  }

  /// تفاصيل التكاليف كما سجلها المشرف على البنود.
  pw.Widget supervisorCostLinesTable() {
    final rows = <List<String>>[];
    for (final item in data.supervisorCostItems) {
      final itemName = <String>[
        item.itemCode.isEmpty
            ? item.itemName
            : '${item.itemCode} — ${item.itemName}',
        if (item.executedQuantity > 0)
          'الكمية المنفذة: ${templateQty(item.executedQuantity)} ${item.unit}',
      ].join('\n');
      if (item.lines.isEmpty) {
        rows.add(<String>[
          itemName,
          'تكلفة فعلية محفوظة دون تفاصيل',
          '—',
          item.supervisorName,
          templateMoney(item.actualTotal),
        ]);
        continue;
      }
      for (final line in item.lines) {
        final quantity = <String>[
          if (line.quantityDescription.isNotEmpty) line.quantityDescription,
          if (line.unit.isNotEmpty) line.unit,
        ].join(' ');
        rows.add(<String>[
          itemName,
          '${line.category}\n${line.description}',
          quantity.isEmpty ? '—' : quantity,
          item.supervisorName,
          templateMoney(line.cost),
        ]);
      }
    }
    return table(
      const <String>[
        'البند',
        'القسم والتفاصيل',
        'الكمية / الوصف المسجل',
        'المشرف',
        'التكلفة الفعلية المسجلة (ريال)',
      ],
      rows,
      const <pw.TableColumnWidth>[
        pw.FlexColumnWidth(27),
        pw.FlexColumnWidth(38),
        pw.FlexColumnWidth(19),
        pw.FlexColumnWidth(16),
        pw.FlexColumnWidth(16),
      ],
      emptyText: 'لا توجد تفاصيل تكاليف فعلية مسجلة من المشرف لهذا التقرير',
    );
  }

  /// التغيير الصافي المسجل في هذا اليوم، دون خلط أثر تحديث الأسعار.
  pw.Widget supervisorCostChangesTable() => table(
        const <String>['البند', 'صافي التغيير اليومي (ريال)'],
        <List<String>>[
          for (final change in data.supervisorCostChanges)
            <String>[change.itemName, templateMoney(change.amount)],
        ],
        const <pw.TableColumnWidth>[
          pw.FlexColumnWidth(70),
          pw.FlexColumnWidth(30),
        ],
      );

  // ----------------------------------------------------------
  // ثانياً: الأعمال التفصيلية المنفذة
  // ----------------------------------------------------------

  pw.Widget worksTable() {
    final rows = data.workRows;
    final half = (rows.length + 1) ~/ 2;
    final right = rows.sublist(0, half);
    final left = rows.length > half ? rows.sublist(half) : <TemplateWorkRow>[];
    final length = half;
    final tableRows = <List<String>>[
      for (var i = 0; i < length; i++)
        <String>[
          '${i + 1}',
          right[i].description,
          right[i].itemNumber,
          i < left.length ? '${half + i + 1}' : '',
          i < left.length ? left[i].description : '',
          i < left.length ? left[i].itemNumber : '',
        ],
    ];
    return table(
      const <String>[
        'م',
        'وصف العمل',
        'رقم البند',
        'م',
        'وصف العمل',
        'رقم البند',
      ],
      tableRows,
      const <pw.TableColumnWidth>[
        pw.FlexColumnWidth(4),
        pw.FlexColumnWidth(44),
        pw.FlexColumnWidth(9),
        pw.FlexColumnWidth(4),
        pw.FlexColumnWidth(44),
        pw.FlexColumnWidth(9),
      ],
    );
  }

  // ----------------------------------------------------------
  // العمالة والمعدات
  // ----------------------------------------------------------

  /// ملخص «العماله والمعدات»: أعداد الكوادر والمعدات.
  pw.Widget laborStatsTable() => table(
        const <String>['البيان', 'العدد'],
        <List<String>>[
          <String>['عدد العمالة / الكادر التنفيذي', '${data.laborCount}'],
          <String>['عدد السائقين', '${data.driversCount}'],
          <String>['المعدات التي تم العمل بها', '${data.activeEquipmentCount}'],
          <String>['الكادر المشرف', '${data.supervisorsCount}'],
          <String>['مهندس مساح', '${data.surveyorsCount}'],
        ],
        const <pw.TableColumnWidth>[
          pw.FlexColumnWidth(70),
          pw.FlexColumnWidth(30),
        ],
      );

  /// المعدات التي تم العمل بها وساعات التشغيل/الاستهلاك.
  pw.Widget equipmentTable() => pw.Column(
        children: [
          pw.SizedBox(height: 5),
          table(
            const <String>[
              'م',
              'المعدة',
              'الوصف',
              'ساعات العمل / الاستهلاك',
              'الحضور',
            ],
            <List<String>>[
              for (var i = 0; i < data.equipment.length; i++)
                <String>[
                  '${i + 1}',
                  data.equipment[i].name,
                  data.equipment[i].detail,
                  data.equipment[i].hours,
                  data.equipment[i].present ? 'نعم' : 'لا',
                ],
            ],
            const <pw.TableColumnWidth>[
              pw.FlexColumnWidth(6),
              pw.FlexColumnWidth(34),
              pw.FlexColumnWidth(28),
              pw.FlexColumnWidth(22),
              pw.FlexColumnWidth(10),
            ],
            emptyText: 'لا توجد معدات مسجلة',
          ),
        ],
      );

  /// اسماء العمالين في الموقع وساعات العمل.
  pw.Widget workersTable() => table(
        const <String>[
          'م',
          'الاسم',
          'المهنة',
          'الحضور',
          'المعدة',
          'ساعات العمل',
        ],
        <List<String>>[
          for (var i = 0; i < data.workers.length; i++)
            <String>[
              '${i + 1}',
              data.workers[i].name,
              data.workers[i].profession,
              data.workers[i].present ? 'TRUE' : 'FALSE',
              data.workers[i].equipment,
              data.workers[i].hours,
            ],
        ],
        const <pw.TableColumnWidth>[
          pw.FlexColumnWidth(5),
          pw.FlexColumnWidth(30),
          pw.FlexColumnWidth(22),
          pw.FlexColumnWidth(11),
          pw.FlexColumnWidth(22),
          pw.FlexColumnWidth(12),
        ],
        headerColor: _greenBar,
        emptyText: 'لا توجد بيانات عمالة مسجلة',
      );

  // ----------------------------------------------------------
  // المواد والمحروقات
  // ----------------------------------------------------------

  /// المواد الموردة مخزنياً ومصروفاتها: المواد أعمدة والحالات صفوف.
  pw.Widget materialsTable() {
    final materials = data.materials;
    if (materials.isEmpty) {
      return table(
        const <String>['البيان', 'الوحدة'],
        const <List<String>>[],
        const <pw.TableColumnWidth>[
          pw.FlexColumnWidth(60),
          pw.FlexColumnWidth(40),
        ],
        emptyText: 'لا توجد مواد مسجلة',
      );
    }
    final headers = <String>[
      'البيان',
      for (final material in materials) material.name,
    ];
    final widths = <pw.TableColumnWidth>[
      const pw.FlexColumnWidth(24),
      for (var i = 0; i < materials.length; i++) const pw.FlexColumnWidth(10),
    ];
    return table(
          headers,
          <List<String>>[
            <String>['الوحدة', for (final material in materials) material.unit],
            <String>[
              'كميات موردة مخزنياً',
              for (final material in materials) templateQty(material.supplied),
            ],
            <String>[
              'مصروفات سابقة',
              for (final material in materials) templateQty(material.previous),
            ],
            <String>[
              'مصروفات يومية',
              for (final material in materials) templateQty(material.daily),
            ],
            <String>[
              'مصروفات تراكمية',
              for (final material in materials) templateQty(material.cumulative),
            ],
            <String>[
              'المتبقي بالمخزن',
              for (final material in materials) templateQty(material.remaining),
            ],
          ],
          widths,
          emptyText: 'لا توجد مواد مسجلة',
        );
  }

  /// بيان كميات المحروقات (الديزل – لتر) لكل المعدات.
  pw.Widget fuelTable() => table(
        const <String>[
          'المعدة',
          'السابقة (لتر)',
          'الحالية (لتر)',
          'التراكمية (لتر)',
        ],
        <List<String>>[
          for (final row in data.fuelRows)
            <String>[
              row.equipment,
              templateQty(row.previous),
              templateQty(row.current),
              templateQty(row.cumulative),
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

  // ----------------------------------------------------------
  // الصور
  // ----------------------------------------------------------

  pw.Widget photosPage(List<Uint8List> photos) {
    if (photos.isEmpty) {
      return pw.Container(
        padding: const pw.EdgeInsets.all(20),
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: _gridColor, width: .6),
        ),
        child: fonts.text(
          'لا توجد صور مرفقة بهذا التقرير.',
          size: 10,
          align: pw.TextAlign.center,
        ),
      );
    }
    return pw.Wrap(
      spacing: 8,
      runSpacing: 8,
      alignment: pw.WrapAlignment.center,
      children: [
        for (final bytes in photos)
          pw.Container(
            width: 250,
            height: 165,
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: _borderColor, width: .6),
            ),
            child: pw.Image(pw.MemoryImage(bytes), fit: pw.BoxFit.cover),
          ),
      ],
    );
  }
}

/// يحمّل شعار الهيئة من الأصول؛ غيابه لا يمنع إصدار التقرير.
Future<pw.MemoryImage?> _loadLogo() async {
  try {
    final data = await rootBundle.load('assets/icon/roads_authority_logo.png');
    final bytes =
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    return bytes.isEmpty ? null : pw.MemoryImage(bytes);
  } catch (_) {
    return null;
  }
}

Future<pw.MemoryImage?> _loadBrandImage(String assetPath) async {
  try {
    final data = await rootBundle.load(assetPath);
    final bytes =
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    return bytes.isEmpty ? null : pw.MemoryImage(bytes);
  } catch (_) {
    return null;
  }
}

Future<List<Uint8List>> _loadPhotos(List<String> urls) async {
  final result = <Uint8List>[];
  for (final url in urls) {
    try {
      final uri = Uri.tryParse(url);
      if (uri == null || !uri.hasScheme) continue;
      final bytes = await NetworkAssetBundle(uri).load(url);
      if (bytes.lengthInBytes > 0) {
        result.add(
          bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        );
      }
    } catch (_) {
      // صورة مفقودة لا تمنع إصدار التقرير.
    }
  }
  return result;
}
