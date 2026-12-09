import 'package:azal/core/utils/arabic_pdf.dart';
import 'package:azal/features/assignment/daily_site_report_pdf.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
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
    test('ينشئ تقرير موقع عربياً بجداول العمالة والمعدات والمواد', () async {
      final bytes = await buildDailySiteReportPdf({
        'projectName': 'مشروع الخمسين',
        'reportDate': Timestamp.fromDate(DateTime(2026, 12, 8)),
        'workDescription': 'صبّ خرسانة الأساسات وتركيب حديد التسليح — الدفعة (A-2).',
        'workers': [
          {'name': 'أحمد علي', 'detail': 'نجار مسلّح', 'amount': 8},
          {'name': 'محمد صالح', 'detail': 'عامل', 'amount': 6, 'present': false},
        ],
        'equipment': [
          {'name': 'خلاطة خرسانة', 'detail': '2', 'amount': 5.5},
        ],
        'materials': [
          {'name': 'أسمنت', 'detail': 'كيس', 'amount': 120},
          {'name': 'رمل', 'detail': 'م³', 'amount': '15.5'},
        ],
        'notes': 'مطابقة الأعمال للمواصفات، مع متابعة معالجة الخرسانة.',
        'photoUrls': const <String>[],
      }, 'report-123456789');
      final pdf = String.fromCharCodes(bytes);
      expect(pdf, startsWith('%PDF-'));
      expect(pdf, contains('/FontFile2'));
      expect(pdf, contains('/Amiri-Regular'));
      expect(pdf, contains('/Amiri-Bold'));
    });

    test('ينشئ التقرير عند خلو الجداول وغياب التاريخ', () async {
      final bytes = await buildDailySiteReportPdf(const {}, 'r1');
      final pdf = String.fromCharCodes(bytes);
      expect(pdf, startsWith('%PDF-'));
      expect(pdf, contains('/Amiri-Regular'));
    });
  });
}
