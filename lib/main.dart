import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/services/supabase_storage_service.dart' deferred as supabase_storage;
import 'core/theme/app_colors.dart';
import 'core/theme/app_theme.dart';
import 'core/utils/app_tap_feedback.dart';
import 'features/auth/login_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Render immediately; optional local preferences and storage initialize
  // only after the first frame so neither blocks the startup screen.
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
      home: const _StartupSplashPage(),
    );
  }
}

/// شاشة ترحيب خفيفة تظهر قبل صفحة تسجيل الدخول.
class _StartupSplashPage extends StatefulWidget {
  const _StartupSplashPage();

  @override
  State<_StartupSplashPage> createState() => _StartupSplashPageState();
}

class _StartupSplashPageState extends State<_StartupSplashPage> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: 500), _openLogin);
  }

  void _openLogin() {
    if (!mounted) return;
    Navigator.of(context).pushReplacement<void, void>(
      MaterialPageRoute<void>(builder: (_) => const LoginPage()),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.primaryDark,
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: <Color>[
              AppColors.primaryDark,
              AppColors.primary,
              Color(0xFF1E5AA8),
            ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Container(
                    width: 156,
                    height: 156,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(28),
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.16),
                          blurRadius: 28,
                          offset: const Offset(0, 12),
                        ),
                      ],
                    ),
                    child: Image.asset(
                      'assets/icon/executive_unit_logo.png',
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => const Icon(
                        Icons.account_balance,
                        color: AppColors.primary,
                        size: 76,
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    'نظام إدارة المشاريع',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 23,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'الوحدة التنفيذية لإنشاء وصيانة الطرق والأماكن العامة',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Color(0xFFE3ECF8),
                      fontSize: 13,
                      height: 1.8,
                    ),
                  ),
                  const SizedBox(height: 28),
                  const SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: AppColors.secondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'جاري تهيئة النظام...',
                    style: TextStyle(
                      color: Color(0xFFE3ECF8),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
