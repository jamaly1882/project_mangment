import 'dart:async';

import 'package:flutter/material.dart';

import 'core/services/supabase_storage_service.dart' deferred as supabase_storage;
import 'core/theme/app_theme.dart';
import 'features/auth/login_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // Render the sign-in screen first; nonessential storage initialization starts
  // after the first frame so the app feels immediate on slower devices.
  runApp(const MyApp());
  WidgetsBinding.instance.addPostFrameCallback((_) {
    Timer(const Duration(seconds: 2), () {
      unawaited(
        supabase_storage
            .loadLibrary()
            .then<void>((_) => supabase_storage.SupabaseStorageService.initialize())
            .catchError((Object error) {
          debugPrint('SUPABASE INITIALIZATION ERROR: $error');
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
      title: 'الوحدة التنفيذية لصيانة الطرق',
      locale: const Locale('ar'),
      theme: AppTheme.lightTheme,
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
      home: const LoginPage(),
    );
  }
}
