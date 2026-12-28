import 'dart:async';

import 'package:azal/core/utils/stream_combine.dart';
import 'package:flutter_test/flutter_test.dart';

// اختبارات أداة دمج البثوث: هي أساس «البث المباشر» في الشاشات التي
// تجمع عدة مجموعات (المحاسبة والتقارير)، فتُحرَس سلوكيتها هنا
// ببثوث تجريبية دون Firestore.

Future<void> _flush() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

void main() {
  group('combineLatestAll', () {
    test('لا يصدر قبل اكتمال كل المصادر ثم يصدر أحدث قيمة من الكل', () async {
      final a = StreamController<int>();
      final b = StreamController<String>();
      addTearDown(() async {
        await a.close();
        await b.close();
      });

      final events = <List<Object?>>[];
      final sub = combineLatestAll<Object?>(<Stream<Object?>>[a.stream, b.stream])
          .listen(events.add);
      addTearDown(sub.cancel);

      a.add(1);
      await _flush();
      expect(events, isEmpty);

      b.add('x');
      await _flush();
      expect(events, hasLength(1));
      expect(events.single, <Object?>[1, 'x']);

      a.add(2);
      await _flush();
      expect(events, hasLength(2));
      expect(events.last, <Object?>[2, 'x']);

      b.add('y');
      await _flush();
      expect(events.last, <Object?>[2, 'y']);
    });

    test('بث فارغ المصادر يصدر قائمة فارغة مرة واحدة', () async {
      final events = await combineLatestAll<int>(const <Stream<int>>[]).toList();
      expect(events, hasLength(1));
      expect(events.single, isEmpty);
    });
  });

  group('combineLatest2 / combineLatest3', () {
    test('combineLatest2 يصدر سجلًا بأحدث قيمتين', () async {
      final a = StreamController<int>();
      final b = StreamController<String>();
      addTearDown(() async {
        await a.close();
        await b.close();
      });

      final events = <(int, String)>[];
      final sub = combineLatest2<int, String>(a.stream, b.stream).listen(events.add);
      addTearDown(sub.cancel);

      a.add(7);
      b.add('سند');
      await _flush();
      expect(events, hasLength(1));
      expect(events.single.$1, 7);
      expect(events.single.$2, 'سند');

      b.add('قيد');
      await _flush();
      expect(events.last, (7, 'قيد'));
    });

    test('combineLatest3 يصدر سجلًا ثلاثيًا بأحدث القيم', () async {
      final a = StreamController<int>();
      final b = StreamController<int>();
      final c = StreamController<int>();
      addTearDown(() async {
        await a.close();
        await b.close();
        await c.close();
      });

      final events = <(int, int, int)>[];
      final sub =
          combineLatest3<int, int, int>(a.stream, b.stream, c.stream).listen(events.add);
      addTearDown(sub.cancel);

      a.add(1);
      b.add(2);
      await _flush();
      expect(events, isEmpty);

      c.add(3);
      await _flush();
      expect(events.single, (1, 2, 3));
    });
  });
}
