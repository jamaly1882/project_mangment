import 'dart:async';

import 'package:azal/features/auth/deferred_load_error.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('isDeferredLoadFailure', () {
    test('يتعرف على DeferredLoadException', () {
      expect(
        isDeferredLoadFailure(
          DeferredLoadException('loading failed'),
        ),
        isTrue,
      );
    });

    test('يتعرف على رسالة جزء لم يُحمّل في نسخة release', () {
      expect(
        isDeferredLoadFailure(
          Exception(
            'Success callback invoked but part main.dart.js_19.part.js not loaded',
          ),
        ),
        isTrue,
      );
    });

    test('لا يخطئ بتصنيف أخطاء المصادقة', () {
      expect(isDeferredLoadFailure(Exception('invalid-credential')), isFalse);
    });
  });

  test('الرسالة العربية تحث المستخدم على إعادة تحميل الصفحة', () {
    expect(deferredLoadMessage, contains('أعد تحميل الصفحة'));
    expect(deferredLoadMessage, contains('ثم سجّل الدخول من جديد'));
  });
}
