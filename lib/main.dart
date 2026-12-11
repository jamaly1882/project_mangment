import 'dart:async';

import 'package:flutter/material.dart';

import 'core/services/supabase_storage_service.dart' deferred as supabase_storage;
import 'features/auth/login_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // ارسم واجهة الدخول أولاً. تحميل الخدمات الثقيلة يبدأ بعد أول إطار حتى لا
  // تبقى شاشة البدء ظاهرة أثناء تهيئة Firebase أو Supabase.
  runApp(const MyApp());
  WidgetsBinding.instance.addPostFrameCallback((_) {
    // لا تبدأ تحميل Supabase أثناء أول رسم للواجهة؛ فهو لا يلزم لتسجيل الدخول.
    Timer(const Duration(seconds: 2), () {
      unawaited(
        supabase_storage
            .loadLibrary()
            .then<void>((_) => supabase_storage.SupabaseStorageService.initialize())
            .catchError((Object e) {
          debugPrint('SUPABASE INITIALIZATION ERROR: $e');
        }),
      );
    });
  });
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,

      // =====================================================
      // معلومات التطبيق وعنوان الرابط
      // =====================================================

      title: 'نظام ادارة مشاريع',

      // =====================================================
      // اللغة العربية
      // =====================================================

      locale: const Locale('ar'),

      // =====================================================
      // الاتجاه العربي
      // =====================================================

      builder: (context, child) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        );
      },

      // =====================================================
      // Theme — استخدام الخط العربي المحلي لمنع تأخير جلب خطوط خارجية
      // =====================================================

      theme: ThemeData(
        useMaterial3: true,
        fontFamily: 'NotoKufiArabic',
        fontFamilyFallback: const <String>['Roboto'],

        // الاتجاه الافتراضي للنصوص
        textTheme: const TextTheme(
          bodyLarge: TextStyle(
            fontSize: 16,
          ),
          bodyMedium: TextStyle(
            fontSize: 14,
          ),
          bodySmall: TextStyle(
            fontSize: 12,
          ),
          titleLarge: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.bold,
          ),
          titleMedium: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
          titleSmall: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),

        // ===================================================
        // AppBar
        // ===================================================

        appBarTheme: const AppBarTheme(
          centerTitle: true,
          elevation: 0,
        ),

        // ===================================================
        // Input
        // ===================================================

        inputDecorationTheme: const InputDecorationTheme(
          filled: true,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.all(
              Radius.circular(12),
            ),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.all(
              Radius.circular(12),
            ),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.all(
              Radius.circular(12),
            ),
            borderSide: BorderSide(
              width: 2,
            ),
          ),
        ),

        // ===================================================
        // Elevated Button
        // ===================================================

        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            minimumSize: const Size(
              double.infinity,
              50,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),

        // ===================================================
        // Card
        // ===================================================

        cardTheme: CardThemeData(
          elevation: 1,
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),

      // =====================================================
      // الصفحة الأولى
      // =====================================================

      home: const LoginPage(),
    );
  }
}
