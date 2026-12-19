// =============================================================
// الموقع الجغرافي (GPS) للمشروع — إحداثيات العرض والطول
// =============================================================
// دوال خالصة بلا اعتماديات: تُحلّل النصوص (مع دعم الأرقام
// العربية-الهندية واللصق المدمج «خط العرض، خط الطول»)، وتحقّق
// من النطاق، وتبني رابط فتح الموقع في الخرائط.
// =============================================================

class ProjectLocation {
  const ProjectLocation({
    required this.latitude,
    required this.longitude,
  });

  /// خط العرض: من -90 إلى 90.
  final double latitude;

  /// خط الطول: من -180 إلى 180.
  final double longitude;

  static const String latitudeField = 'latitude';
  static const String longitudeField = 'longitude';

  // -----------------------------------------------------------
  // التطبيع: أرقام عربية-هندية وفواصل عربية إلى صيغة قياسية
  // -----------------------------------------------------------

  static const String _arabicIndicDigits = '٠١٢٣٤٥٦٧٨٩';
  static const String _extendedArabicDigits = '۰۱۲۳۴۵۶۷۸۹';

  /// يحوّل الأرقام العربية-الهندية والفارسية إلى ASCII،
  /// و«٫» إلى نقطة، ويزيل علامة الدرجة «°» والمسافات حول القيمة.
  static String normalizeDigits(String input) {
    final buffer = StringBuffer();
    for (final rune in input.runes) {
      final String ch = String.fromCharCode(rune);
      final int? arabic = _arabicIndicDigits.indexOf(ch);
      if (arabic >= 0) {
        buffer.write(arabic);
        continue;
      }
      final int? extended = _extendedArabicDigits.indexOf(ch);
      if (extended >= 0) {
        buffer.write(extended);
        continue;
      }
      switch (ch) {
        case '٫': // الفاصلة العشرية العربية
          buffer.write('.');
          break;
        case '،': // الفاصلة العربية
        case ';':
          buffer.write(',');
          break;
        case '°':
        case 'ـ': // تطويل
          break;
        default:
          buffer.write(ch);
      }
    }
    return buffer.toString().trim();
  }

  // -----------------------------------------------------------
  // القراءة والتحقق
  // -----------------------------------------------------------

  /// يُرجع null إذا كان الحقلان فارغين (لا موقع مسجّل).
  ///
  /// يرمي [FormatException] إذا كان أحدهما فقط مكتوبًا، أو القيمة
  /// غير رقمية، أو خارج النطاق الجغرافي.
  ///
  /// يدعم لصق الإحداثيتين معًا في [latitude] بصيغة
  /// «خط العرض، خط الطول» عندما يبقى [longitude] فارغًا.
  static ProjectLocation? parse({
    String latitude = '',
    String longitude = '',
  }) {
    String lat = normalizeDigits(latitude);
    String lng = normalizeDigits(longitude);

    if (lat.isEmpty && lng.isEmpty) return null;

    // لصق مدمج: «15.3694, 44.1910» في حقل خط العرض وحده.
    if (lng.isEmpty) {
      final List<String> parts = lat
          .split(RegExp(r'[\s,]+'))
          .where((part) => part.isNotEmpty)
          .toList(growable: false);
      if (parts.length == 2) {
        lat = parts[0];
        lng = parts[1];
      }
    }

    if (lat.isEmpty || lng.isEmpty) {
      throw const FormatException(
        'أدخل خط العرض وخط الطول معًا، أو اتركهما فارغين.',
      );
    }

    final double? latValue = double.tryParse(lat);
    final double? lngValue = double.tryParse(lng);

    if (latValue == null || lngValue == null) {
      throw const FormatException(
        'قيمة الموقع يجب أن تكون رقمية (مثال: 15.3694).',
      );
    }

    if (latValue < -90 || latValue > 90) {
      throw const FormatException(
        'خط العرض يكون بين -90 و 90.',
      );
    }
    if (lngValue < -180 || lngValue > 180) {
      throw const FormatException(
        'خط الطول يكون بين -180 و 180.',
      );
    }

    return ProjectLocation(
      latitude: latValue,
      longitude: lngValue,
    );
  }

  /// يقرأ الموقع من وثيقة المشروع؛ يُرجع null إن لم يكن
  /// مسجّلًا أو كانت قيمه تالفة (لا يُسقط العرض).
  static ProjectLocation? fromProject(Map<String, dynamic>? data) {
    if (data == null) return null;
    final dynamic lat = data[latitudeField];
    final dynamic lng = data[longitudeField];
    if (lat is! num || lng is! num) return null;

    final double latValue = lat.toDouble();
    final double lngValue = lng.toDouble();
    if (latValue < -90 ||
        latValue > 90 ||
        lngValue < -180 ||
        lngValue > 180) {
      return null;
    }
    return ProjectLocation(latitude: latValue, longitude: lngValue);
  }

  // -----------------------------------------------------------
  // العرض والفتح في الخرائط
  // -----------------------------------------------------------

  /// تقليل الكسور الزائدة: 15.500000 ← «15.5».
  static String _trimNumber(double value) {
    String text = value.toStringAsFixed(6);
    if (text.contains('.')) {
      text = text.replaceAll(RegExp(r'0+$'), '');
      text = text.replaceAll(RegExp(r'\.$'), '');
    }
    return text;
  }

  /// نص خط العرض للإدخال المسبق في النموذج.
  String get latitudeText => _trimNumber(latitude);

  /// نص خط الطول للإدخال المسبق في النموذج.
  String get longitudeText => _trimNumber(longitude);

  /// نص الإحداثيات للعرض: «15.369444, 44.191».
  String get label =>
      '${_trimNumber(latitude)}, ${_trimNumber(longitude)}';

  /// رابط عالمي يفتح الموقع في تطبيق/ويب خرائط جوجل.
  String get mapsUrl =>
      'https://www.google.com/maps/search/?api=1&query='
      '$latitude,$longitude';
}
