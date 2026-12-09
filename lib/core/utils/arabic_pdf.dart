import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw';

/// محارف التحكم والعزل غير المرئية التي لا توجد لها رموز في خطوط PDF.
///
/// إبقاؤها يُظهر مربعات بدل النص، كما أن معالج الخطوط البديلة في `pdf`
/// يقسّم الجملة عند أي محرف غير مدعوم فينكسر تشكيل الكلمة العربية.
final RegExp _unsupportedPdfControls = RegExp(
  '[\\u0000-\\u0008\\u000B\\u000C\\u000E-\\u001F\\u007F'
  '\\u00AD\\u061C\\u200E\\u200F\\u202A-\\u202E\\u2066-\\u2069\\uFEFF]',
);

/// يجهّز النص العربي بترتيبه المنطقي الأصلي قبل تمريره إلى `pw.Text`.
///
/// لا تُشكِّل هذه الدالة الحروف يدوياً: مكتبة `pdf` (عبر `bidi.logicalToVisual`)
/// تتولى تشكيل الحروف وروابط لام-ألف وترتيب النص ثنائي الاتجاه مرة واحدة
/// عند استخدام [pw.TextDirection.rtl].
String cleanArabicPdfText(dynamic value, {String placeholder = ''}) {
  if (value == null) return placeholder;
  final text = value
      .toString()
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll('\t', ' ')
      .replaceAll('\u00A0', ' ')
      .replaceAll(_unsupportedPdfControls, '')
      .trim();
  return text.isEmpty ? placeholder : text;
}

/// تنسيق تاريخ/وقت موحّد داخل ملفات PDF دون محارف عزل غير مدعومة.
String formatPdfDateTime(DateTime value) {
  final date = formatPdfDate(value);
  final hour = value.hour.toString().padLeft(2, '0');
  final minute = value.minute.toString().padLeft(2, '0');
  return '$date $hour:$minute';
}

/// تنسيق تاريخ بصيغة `YYYY/MM/DD` كما في شاشات التقارير.
String formatPdfDate(DateTime value) {
  final month = value.month.toString().padLeft(2, '0');
  final day = value.day.toString().padLeft(2, '0');
  return '${value.year}/$month/$day';
}

/// يضع `pw.Table` العمود ذا الفهرس 0 في أقصى اليسار دائماً حتى داخل صفحة RTL.
///
/// تستقبل هذه الدالة الأعمدة بترتيبها العربي المنطقي (أول عمود في أقصى اليمين)
/// وتعيدها بترتيب الرسم الفعلي للجدول.
List<T> rtlTableColumns<T>(List<T> logicalRightToLeft) =>
    logicalRightToLeft.reversed.toList(growable: false);

/// مطابق لـ [rtlTableColumns] لخريطة عروض أعمدة `pw.Table`.
Map<int, pw.TableColumnWidth> rtlTableColumnWidths(
  List<pw.TableColumnWidth> logicalRightToLeft,
) =>
    <int, pw.TableColumnWidth>{
      for (var index = 0; index < logicalRightToLeft.length; index++)
        logicalRightToLeft.length - 1 - index: logicalRightToLeft[index],
    };

/// خطوط PDF العربية المضمّنة لجميع المنصات (الويب وسطح المكتب والهاتف).
///
/// خط `NotoKufiArabic` مناسب لواجهة Flutter لأن المحرك يطبّق جداول GSUB، لكنه
/// لا يحتوي في `cmap` على 201 من أصل 242 شكلاً تُخرجها `bidi` للحروف المتصلة
/// والروابط، فتُحسب عروضها بصفر وتتراكب الحروف فوق بعضها في PDF، كما تنقصه
/// الفاصلة اللاتينية والشرطة الطويلة «—». خط `Amiri` يتضمن جميع أشكال الحروف
/// العربية (FB50–FDFF وFE70–FEFF) وروابط لام-ألف والتشكيل والترقيم والأرقام
/// مباشرةً في `cmap` بعروضها الصحيحة، مع `Roboto` خطاً احتياطياً للرموز.
class ArabicPdfFonts {
  const ArabicPdfFonts._({
    required this.regular,
    required this.bold,
    required this.fallbackRegular,
    required this.fallbackBold,
  });

  final pw.Font regular;
  final pw.Font bold;
  final pw.Font fallbackRegular;
  final pw.Font fallbackBold;

  static const PdfColor mutedColor = PdfColor.fromInt(0xff596579);

  static Future<ArabicPdfFonts>? _cached;

  /// يحمّل الخطوط مرة واحدة ويعيد استخدامها عند إعادة بناء `PdfPreview`.
  static Future<ArabicPdfFonts> load() => _cached ??= _loadFromAssets();

  static Future<ArabicPdfFonts> _loadFromAssets() async {
    Future<pw.Font> loadFont(String path) async =>
        pw.Font.ttf(await rootBundle.load(path));

    final fonts = await Future.wait(<Future<pw.Font>>[
      loadFont('assets/fonts/Amiri-Regular.ttf'),
      loadFont('assets/fonts/Amiri-Bold.ttf'),
      loadFont('assets/fonts/Roboto-Regular.ttf'),
      loadFont('assets/fonts/Roboto-Bold.ttf'),
    ]);
    return ArabicPdfFonts._(
      regular: fonts[0],
      bold: fonts[1],
      fallbackRegular: fonts[2],
      fallbackBold: fonts[3],
    );
  }

  pw.ThemeData get theme => pw.ThemeData.withFont(
        base: regular,
        bold: bold,
        italic: regular,
        boldItalic: bold,
        fontFallback: <pw.Font>[fallbackRegular, fallbackBold],
      );

  pw.TextStyle textStyle({
    double size = 10,
    bool isBold = false,
    PdfColor? color,
    double lineSpacing = 1.5,
  }) =>
      pw.TextStyle(
        fontNormal: regular,
        fontBold: bold,
        fontItalic: regular,
        fontBoldItalic: bold,
        fontWeight: isBold ? pw.FontWeight.bold : pw.FontWeight.normal,
        fontFallback: isBold
            ? <pw.Font>[fallbackBold, fallbackRegular]
            : <pw.Font>[fallbackRegular, fallbackBold],
        fontSize: size,
        color: color,
        lineSpacing: lineSpacing,
      );

  /// نص عربي باتجاه RTL يستقبل النص المنطقي ويترك التشكيل لمكتبة `pdf`.
  pw.Text text(
    dynamic value, {
    double size = 10,
    bool isBold = false,
    String placeholder = '',
    pw.TextAlign align = pw.TextAlign.right,
    PdfColor? color,
    double lineSpacing = 1.5,
  }) =>
      pw.Text(
        cleanArabicPdfText(value, placeholder: placeholder),
        textDirection: pw.TextDirection.rtl,
        textAlign: align,
        style: textStyle(
          size: size,
          isBold: isBold,
          color: color,
          lineSpacing: lineSpacing,
        ),
      );

  /// تذييل ترقيم الصفحات في التقارير متعددة الصفحات.
  pw.Widget pageFooter(pw.Context context) => pw.Container(
        alignment: pw.Alignment.center,
        margin: const pw.EdgeInsets.only(top: 6),
        child: text(
          'صفحة ${context.pageNumber} من ${context.pagesCount}',
          size: 8,
          align: pw.TextAlign.center,
          color: mutedColor,
          lineSpacing: 0,
        ),
      );
}
