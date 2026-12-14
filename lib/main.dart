import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/services/supabase_storage_service.dart' deferred as supabase_storage;
import 'core/theme/app_theme.dart';
import 'core/utils/app_tap_feedback.dart';
import 'features/auth/login_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Render the login page immediately; optional preferences and storage
  // initialize after the first frame so neither delays the visible page.
  runApp(const MyApp());
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(AppTapFeedback.loadPreference());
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
      supportedLocales: const <Locale>[Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: AppTheme.lightTheme,
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
      home: const LoginPage(),
    );
  }
}
