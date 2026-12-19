import 'package:flutter_test/flutter_test.dart';

import 'package:azal/core/utils/project_location.dart';

// ============================================================
// الموقع الجغرافي (GPS) للمشروع: تحليل النصوص (أرقام عربية
// ولصق مدمج)، التحقق من النطاق، والعرض وروابط الخرائط.
// ============================================================

void main() {
  group('ProjectLocation.parse', () {
    test('إحداثيان صالحان بالصيغة العشرية', () {
      final location = ProjectLocation.parse(
        latitude: ' 15.3694 ',
        longitude: '44.191',
      );

      expect(location, isNotNull);
      expect(location!.latitude, closeTo(15.3694, 0.000001));
      expect(location.longitude, closeTo(44.191, 0.000001));
    });

    test('الأرقام العربية-الهندية والفاصلة العشرية العربية', () {
      final location = ProjectLocation.parse(
        latitude: '١٥٫٣٦٩٤',
        longitude: '٤٤٫١٩١',
      );

      expect(location, isNotNull);
      expect(location!.latitude, closeTo(15.3694, 0.000001));
      expect(location.longitude, closeTo(44.191, 0.000001));
    });

    test('لصق «خط العرض، خط الطول» معًا في الحقل الأول', () {
      final location = ProjectLocation.parse(
        latitude: '15.5, 44.25',
      );

      expect(location, isNotNull);
      expect(location!.latitude, closeTo(15.5, 0.000001));
      expect(location.longitude, closeTo(44.25, 0.000001));
    });

    test('الحقلان فارغان يعنيان عدم توفر موقع', () {
      expect(ProjectLocation.parse(), isNull);
      expect(
        ProjectLocation.parse(latitude: '   ', longitude: ''),
        isNull,
      );
    });

    test('حقل واحد فقط مكتوب → FormatException', () {
      expect(
        () => ProjectLocation.parse(latitude: '15.5'),
        throwsFormatException,
      );
      expect(
        () => ProjectLocation.parse(longitude: '44.2'),
        throwsFormatException,
      );
    });

    test('قيمة غير رقمية → FormatException', () {
      expect(
        () => ProjectLocation.parse(
          latitude: 'شرق',
          longitude: '44.2',
        ),
        throwsFormatException,
      );
    });

    test('خارج النطاق الجغرافي → FormatException', () {
      expect(
        () => ProjectLocation.parse(
          latitude: '91',
          longitude: '44',
        ),
        throwsFormatException,
      );
      expect(
        () => ProjectLocation.parse(
          latitude: '15',
          longitude: '181',
        ),
        throwsFormatException,
      );
    });

    test('حدود النطاق مقبولة', () {
      final location = ProjectLocation.parse(
        latitude: '-90',
        longitude: '180',
      );
      expect(location, isNotNull);
      expect(location!.latitude, -90);
      expect(location.longitude, 180);
    });
  });

  group('ProjectLocation.fromProject', () {
    test('قراءة قيم num من وثيقة المشروع', () {
      final location = ProjectLocation.fromProject(<String, dynamic>{
        'latitude': 15,
        'longitude': 44.25,
        'name': 'مشروع',
      });

      expect(location, isNotNull);
      expect(location!.latitude, 15.0);
      expect(location.longitude, 44.25);
    });

    test('وثيقة بلا موقع أو بحقل ناقص → null', () {
      expect(ProjectLocation.fromProject(null), isNull);
      expect(ProjectLocation.fromProject(<String, dynamic>{}), isNull);
      expect(
        ProjectLocation.fromProject(<String, dynamic>{'latitude': 15}),
        isNull,
      );
    });

    test('قيم تالفة أو خارج النطاق → null بدون سقوط', () {
      expect(
        ProjectLocation.fromProject(<String, dynamic>{
          'latitude': 'not-a-number',
          'longitude': 44,
        }),
        isNull,
      );
      expect(
        ProjectLocation.fromProject(<String, dynamic>{
          'latitude': 999,
          'longitude': 44,
        }),
        isNull,
      );
    });
  });

  group('العرض وروابط الخرائط', () {
    test('label يقلل الأصفار الزائدة', () {
      const location = ProjectLocation(
        latitude: 15.500000,
        longitude: 44.250000,
      );

      expect(location.label, '15.5, 44.25');
      expect(location.latitudeText, '15.5');
      expect(location.longitudeText, '44.25');
    });

    test('mapsUrl يحمل الإحداثيات في رابط خرائط جوجل', () {
      const location = ProjectLocation(
        latitude: 15.5,
        longitude: 44.25,
      );

      expect(
        location.mapsUrl,
        'https://www.google.com/maps/search/?api=1&query=15.5,44.25',
      );
    });

    test('normalizeDigits تمحو علامة الدرجة وتحول الفاصلة العربية', () {
      expect(
        ProjectLocation.normalizeDigits(' ١٥°، ٤٤ '),
        '15, 44',
      );
    });
  });
}
