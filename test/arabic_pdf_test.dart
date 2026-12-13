import 'package:azal/core/utils/arabic_pdf.dart';
import 'package:azal/core/utils/hijri_date.dart';
import 'package:azal/features/assignment/daily_report_template_data.dart';
import 'package:azal/features/assignment/daily_site_report_pdf.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('cleanArabicPdfText', () {
    test('يزيل محارف العزل والتحكم غير المدعومة مع إبقاء النص العربي', () {
      final cleaned = cleanArabicPdfText(
        'تاريخ إنشاء التقرير: \u20662024/12/25 08:49\u2069\u200f',
      );
      expect(cleaned, 'تاريخ إنشاء التقرير: 2024/12/25 08:49');
      expect(cleaned.contains('\u2066'), isFalse);
      expect(cleaned.contains('\u2069'), isFalse);
      expect(cleaned.contains('\u200f'), isFalse);
    });

    test('يوحّد فواصل الأسطر والمسافات غير المنكسرة وعلامات الجدولة', () {
      expect(
        cleanArabicPdfText('  سطر أول\r\nسطر\tثانٍ\u00a0جيد\ufeff  '),
        'سطر أول\nسطر ثانٍ جيد',
      );
    });

    test('لا يشكّل الحروف مسبقاً حتى لا يتضاعف التشكيل داخل pdf', () {
      final cleaned = cleanArabicPdfText('المواد الأولية');
      expect(cleaned, 'المواد الأولية');
      expect(
        cleaned.runes.any((rune) => rune >= 0xFB50 && rune <= 0xFEFF),
        isFalse,
      );
    });

    test('يعيد البديل عند القيمة الفارغة أو null', () {
      expect(cleanArabicPdfText(null, placeholder: '—'), '—');
      expect(cleanArabicPdfText('\u2066 \u2069', placeholder: '—'), '—');
    });
  });

  test('تنسيق التاريخ والوقت لا يضيف محارف تحكم', () {
    final at = DateTime(2024, 12, 25, 8, 9);
    expect(formatPdfDate(at), '2024/12/25');
    expect(formatPdfDateTime(at), '2024/12/25 08:09');
  });

  group('ترتيب أعمدة pw.Table من اليمين إلى اليسار', () {
    test('يعكس الخلايا ليبقى العمود الأول منطقياً في أقصى اليمين', () {
      expect(
        rtlTableColumns(const ['التصنيف', 'البيان والتفاصيل', 'التكلفة']),
        const ['التكلفة', 'البيان والتفاصيل', 'التصنيف'],
      );
    });

    test('يعكس فهارس عروض الأعمدة بنفس ترتيب الخلايا', () {
      final widths = rtlTableColumnWidths(const <pw.TableColumnWidth>[
        pw.FlexColumnWidth(20),
        pw.FlexColumnWidth(56),
        pw.FlexColumnWidth(24),
      ]);
      expect((widths[0]! as pw.FlexColumnWidth).flex, 24);
      expect((widths[1]! as pw.FlexColumnWidth).flex, 56);
      expect((widths[2]! as pw.FlexColumnWidth).flex, 20);
    });
  });

  test('يحمّل خطوط PDF العربية مرة واحدة مع إعادة الاستخدام', () async {
    final first = await ArabicPdfFonts.load();
    final second = await ArabicPdfFonts.load();
    expect(identical(first, second), isTrue);
  });

  group('buildDailySiteReportPdf', () {
    test('ينشئ التقرير الفني اليومي بجداول النموذج كاملة', () async {
      final bytes = await buildDailySiteReportPdf(_sampleData());
      final pdf = String.fromCharCodes(bytes);
      expect(pdf, startsWith('%PDF-'));
      expect(pdf, contains('/FontFile2'));
      expect(pdf, contains('/Amiri-Regular'));
      expect(pdf, contains('/Amiri-Bold'));
      expect(pdf, contains('/XObject')); // شعار الهيئة مضمّن كصورة
    });

    test('ينشئ التقرير عند خلو الجداول والصفوف', () async {
      final base = _sampleData();
      final empty = DailyReportTemplateData(
        reportId: base.reportId,
        projectId: base.projectId,
        projectName: base.projectName,
        district: base.district,
        governorate: base.governorate,
        contractValue: 0,
        contractDuration: 0,
        reportNumber: 1,
        date: base.date,
        dateText: base.dateText,
        hijriText: base.hijriText,
        weekday: base.weekday,
        engineerName: '—',
        sectorOfficer: '—',
        workDescription: '',
        notes: '',
        boqRows: const [],
        workRows: const [],
        materials: const [],
        fuelRows: const [],
        workers: const [],
        equipment: const [],
        photoUrls: const [],
        laborCount: 0,
        driversCount: 0,
        activeEquipmentCount: 0,
        supervisorsCount: 0,
        surveyorsCount: 0,
        hasProjectData: false,
      );
      final bytes = await buildDailySiteReportPdf(empty);
      final pdf = String.fromCharCodes(bytes);
      expect(pdf, startsWith('%PDF-'));
      expect(pdf, contains('/Amiri-Regular'));
    });
  });

  group('HijriDate (أم القرى)', () {
    test('يطابق تاريخ النموذج المرجعي 07/05/1448', () {
      expect(HijriDate.formatDate(DateTime(2026, 10, 18)), '07/05/1448');
    });

    test('أسماء أيام الأسبوع بالعربية', () {
      expect(HijriDate.weekdayName(DateTime(2026, 10, 18)), 'الأحد');
      expect(HijriDate.weekdayName(DateTime(2026, 12, 10)), 'الخميس');
    });

    test('يحوّل إلى null خارج نطاق الجدول', () {
      expect(HijriDate.fromGregorian(DateTime(1800, 1, 1)), isNull);
    });
  });

  group('تنسيق أرقام النموذج', () {
    test('الكميات بخانتين عشريتين مع فواصل الآلاف', () {
      expect(templateQty(2359), '2,359.00');
      expect(templateQty(8259.5), '8,259.50');
    });

    test('المبالغ بأرقام مجمعة وبكسور عند اللزوم', () {
      expect(templateMoney(169800), '169,800');
      expect(templateMoney(5660), '5,660');
      expect(templateMoney(194490990), '194,490,990');
      expect(templateMoney(8259.5), '8,259.5');
    });

    test('النسب بخانتين عشريتين', () {
      expect(templatePercent(1.2724), '1.27%');
      expect(templatePercent(0), '0.00%');
    });
  });
}

/// بيانات نموذج تقرير جاهزة لاختبارات البناء (بنود وتنفيذ وعمالة ومواد).
DailyReportTemplateData _sampleData() => DailyReportTemplateData(
      reportId: 'report-123456789',
      projectId: 'project-123',
      projectName: 'تاهيل وترميم وصيانة الجزيرة الوسطية — المرحلة الأولى',
      district: 'سنحان وبني بهلول',
      governorate: 'صنعاء',
      contractValue: 194490990,
      contractDuration: 2800,
      reportNumber: 9,
      date: DateTime(2026, 10, 18),
      dateText: '2026/10/18',
      hijriText: '07/05/1448',
      weekday: 'الأحد',
      engineerName: 'محمد الشامي',
      sectorOfficer: 'بندر الحكيم',
      workDescription: 'أعمال قشط وتجميع المخلفات من الجزيرة الوسطية وترحيلها.',
      notes: 'استمرار العمل وفق الخطة المعتمدة.',
      boqRows: const [
        TemplateBoqRow(
          number: 1,
          description: 'توريد وتركيب أنابيب PVC مع الحفر والدفن',
          notes: '',
          unit: 'ط.م',
          unitPrice: 5660,
          contractQuantity: 2359,
          previousQuantity: 30,
          currentQuantity: 0,
          itemId: 'item-1',
        ),
        TemplateBoqRow(
          number: 2,
          description: 'توريد وتنفيذ قواعد إنارة خرسانية مسلحة',
          notes: '',
          unit: 'عدد',
          unitPrice: 123000,
          contractQuantity: 68,
          previousQuantity: 0,
          currentQuantity: 0,
          itemId: 'item-2',
        ),
      ],
      workRows: const [
        TemplateWorkRow(itemNumber: '1', description: 'قلع البردورات التالفه'),
        TemplateWorkRow(itemNumber: '2', description: 'الحفر أحواض بعمق 80 سم'),
      ],
      materials: const [
        TemplateMaterialColumn(
          name: 'ديزل',
          unit: 'لتر',
          supplied: 18700,
          previous: 1504,
          daily: 165,
          cumulative: 1669,
          remaining: 17031,
        ),
      ],
      fuelRows: const [
        TemplateFuelRow(equipment: 'شيول', previous: 91, current: 16.1),
      ],
      workers: const [
        TemplateWorkerRow(
          name: 'محمد الشامي',
          profession: 'مهندس المشروع',
          equipment: 'شيول',
          hours: '7',
          present: true,
        ),
        TemplateWorkerRow(
          name: 'عبدالرحمن القاضي',
          profession: 'عامل',
          equipment: 'قلاب كبير',
          hours: '0',
          present: false,
        ),
      ],
      equipment: const [
        TemplateEquipmentRow(
          name: 'شيول',
          detail: '1',
          hours: '16.1',
          present: true,
        ),
      ],
      photoUrls: const [],
      laborCount: 2,
      driversCount: 0,
      activeEquipmentCount: 1,
      supervisorsCount: 1,
      surveyorsCount: 0,
      hasProjectData: true,
      supervisorCostItems: const <TemplateSupervisorCostItem>[
        TemplateSupervisorCostItem(
          itemId: 'item-1',
          itemName: 'أنابيب PVC',
          itemCode: '1',
          unit: 'ط.م',
          executedQuantity: 30,
          actualTotal: 125000,
          supervisorName: 'محمد الشامي',
          lines: <TemplateSupervisorCostLine>[
            TemplateSupervisorCostLine(
              category: 'تكاليف المواد الأولية',
              description: 'أنابيب PVC',
              unit: 'ط.م',
              quantityDescription: '30',
              cost: 125000,
            ),
          ],
        ),
      ],
      supervisorCostChanges: const <TemplateSupervisorCostChange>[
        TemplateSupervisorCostChange(
          itemId: 'item-1',
          itemName: 'أنابيب PVC',
          amount: 125000,
        ),
      ],
      supervisorCostSummary: const TemplateSupervisorCostSummary(
        dailyChange: 125000,
        actualTotal: 125000,
        plannedTotal: 120000,
        recordedCount: 1,
        dailyRecordedCount: 1,
        pendingCount: 1,
        lineCount: 1,
      ),
      hasSupervisorCostSnapshot: true,
    );
