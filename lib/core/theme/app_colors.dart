import 'package:flutter/material.dart';

/// Design tokens derived from the Executive Unit for Roads logo.
/// Navy carries authority and trust; orange is reserved for emphasis and action.
class AppColors {
  AppColors._();

  // Brand palette (road + gear mark).
  static const Color primary = Color(0xFF173F7A);
  static const Color primaryDark = Color(0xFF102B55);
  static const Color primaryLight = Color(0xFF557BB8);
  static const Color secondary = Color(0xFFF58220);
  static const Color secondaryDark = Color(0xFFD96708);
  static const Color accent = Color(0xFF008B83);

  // Status colors: intentionally distinct from the brand accent.
  static const Color success = Color(0xFF21835A);
  static const Color warning = Color(0xFFB7791F);
  static const Color danger = Color(0xFFC34242);
  static const Color info = Color(0xFF2876A8);

  // Surfaces and typography.
  static const Color background = Color(0xFFF5F7FB);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceSubtle = Color(0xFFF8FAFD);
  static const Color border = Color(0xFFE3E9F1);
  static const Color textPrimary = Color(0xFF17263A);
  static const Color textSecondary = Color(0xFF65758B);
  static const Color textLight = Color(0xFF8B98A9);

  // Semantic roles and data visualization.
  static const Color quantity = primary;
  static const Color time = Color(0xFF7756A8);
  static const Color engineer = accent;
  static const Color driver = secondaryDark;
  static const Color supervisor = Color(0xFF7756A8);
  static const Color accountant = success;
  static const Color admin = Color(0xFF4D4B91);

  /// المشرف الرئيسي.
  static const Color generalManager = admin;

  /// مدير إدارة المشاريع.
  static const Color projectsDeptManager = primary;

  /// مدير التكلفة والإنتاج.
  static const Color qualityCostManager = Color(0xFF177E89);

  /// مهندس المشروع (= مدير المشروع).
  static const Color projectEngineer = accent;

  /// مشرف المشروع.
  static const Color projectSupervisor = supervisor;

  /// مدير إدارة الحركة.
  static const Color movementDeptManager = secondaryDark;

  /// مدير المحروقات.
  static const Color fuelManager = Color(0xFFB84C2E);

  /// مراقب الحركة.
  static const Color movementMonitor = Color(0xFFD96A36);

  /// مدير الورشة والصيانة.
  static const Color workshopManager = Color(0xFF78594A);

  /// المدير المالي.
  static const Color financialManager = success;

  /// إدارة الحسابات.
  static const Color accountsManager = Color(0xFF3F7A36);

  /// محاسب المشروع.
  static const Color projectAccountant = Color(0xFF5B8C3B);

  /// مشتريات مركزية.
  static const Color centralPurchasing = info;

  /// المخازن.
  static const Color warehouses = Color(0xFF765A45);

  /// الحسابات والمراجعة.
  static const Color accountsAudit = Color(0xFF27704C);
}
