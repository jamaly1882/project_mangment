import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

// ============================================================
// وصف بند من بنود التكلفة
// ============================================================

/// يمثل قسمًا واحدًا من أقسام التكلفة الستة على البنود:
/// 1. تكاليف المواد الأولية
/// 2. تكاليف المواد غير الأولية
/// 3. مصروفات المعدات
/// 4. تكلفة أجور العمالة
/// 5. تكاليف أجور السائقين والمشرفين
/// 6. مصروفات أخرى غير المواد والأجور
///
/// - [totalField]: اسم حقل الإجمالي المخطط في Firestore.
/// - [unitField]: اسم حقل تكلفة الوحدة (يُستخدم في البنود).
/// - [actualField]: اسم حقل الإجمالي الفعلي الذي يسجله مشرف البند.
/// - [actualUnitField]: اسم حقل تكلفة الوحدة الفعلية.
class CostCategory {
  const CostCategory({
    required this.key,
    required this.totalField,
    required this.unitField,
    required this.actualField,
    required this.actualUnitField,
    required this.label,
    required this.shortLabel,
    required this.icon,
    required this.color,
  });

  final String key;

  /// مثال: materialsCost
  final String totalField;

  /// مثال: materialsUnitCost
  final String unitField;

  /// مثال: materialsActualCost (ما يسجله مشرف البند كتكلفة فعلية).
  final String actualField;

  /// مثال: materialsActualUnitCost
  final String actualUnitField;

  final String label;

  final String shortLabel;

  final IconData icon;

  final Color color;
}

// ============================================================
// أدوات التكلفة الموحدة
// ============================================================

/// نموذج موحد لتكاليف المشروع وتكاليف البند.
///
/// المشروع يحفظ الإجماليات فقط:
/// materialsCost / laborCost / equipmentCost / fuelCost / totalCost
///
/// البند يحفظ تكلفة الوحدة والإجمالي المتوقع لكل قسم:
/// materialsUnitCost + materialsCost ... إلخ،
/// ويُحسب الإجمالي تلقائيًا من (تكلفة الوحدة × الكمية التعاقدية)
/// ما لم يُدخل المستخدم إجماليًا يدويًا.
class ProjectCosts {
  ProjectCosts._();

  // ==========================================================
  // أسماء الحقول المشتركة
  // ==========================================================

  static const String totalField = 'totalCost';

  /// نسبة ضريبة المعدات الخاصة بالبند، مستقلة عن ضريبة السندات على المشروع.
  static const String equipmentTaxRateField = 'equipmentTaxRate';
  static const String equipmentTaxAmountField = 'equipmentTaxAmount';
  static const String equipmentTaxNoteField = 'equipmentTaxNote';
  static const String equipmentTaxUpdatedByField = 'equipmentTaxUpdatedBy';
  static const String equipmentTaxUpdatedAtField = 'equipmentTaxUpdatedAt';

  static const String executedCostField = 'executedCost';

  /// إجمالي التكاليف الفعلية التي سجلها مشرف البند.
  static const String actualTotalField = 'actualTotalCost';

  /// الإجمالي المعتمد: الفعلي إن وُجد، وإلا المخطط.
  static const String effectiveTotalField = 'effectiveTotalCost';

  /// التكاليف المحملة على المشروع (على مستوى المشروع لا البنود).
  static const String overheadPlannedField = 'projectOverheadPlannedCost';
  static const String overheadActualField = 'projectOverheadActualCost';
  static const String overheadEffectiveField = 'projectOverheadEffectiveCost';

  /// الإجمالي الشامل للمشروع (تكاليف البنود + التكاليف المحملة على المشروع).
  static const String grandTotalField = 'projectGrandPlannedCost';
  static const String grandActualField = 'projectGrandActualCost';
  static const String grandEffectiveField = 'projectGrandEffectiveCost';

  /// من أدخل التكاليف الفعلية ومتى.
  static const String actualByField = 'actualCostsBy';
  static const String actualAtField = 'actualCostsUpdatedAt';

  /// العملة المستخدمة في العرض.
  static const String currency = 'ريال';

  // ==========================================================
  // أقسام التكلفة الستة (على البنود)
  // ==========================================================

  static const List<CostCategory> categories = [
    CostCategory(
      key: 'raw_materials',
      totalField: 'rawMaterialsCost',
      unitField: 'rawMaterialsUnitCost',
      actualField: 'rawMaterialsActualCost',
      actualUnitField: 'rawMaterialsActualUnitCost',
      label: 'تكاليف المواد الأولية',
      shortLabel: 'المواد الأولية',
      icon: Icons.inventory_2_outlined,
      color: AppColors.primary,
    ),
    CostCategory(
      key: 'non_raw_materials',
      totalField: 'nonRawMaterialsCost',
      unitField: 'nonRawMaterialsUnitCost',
      actualField: 'nonRawMaterialsActualCost',
      actualUnitField: 'nonRawMaterialsActualUnitCost',
      label: 'تكاليف المواد غير الأولية',
      shortLabel: 'المواد غير الأولية',
      icon: Icons.category_outlined,
      color: AppColors.info,
    ),
    CostCategory(
      key: 'equipment',
      totalField: 'equipmentCost',
      unitField: 'equipmentUnitCost',
      actualField: 'equipmentActualCost',
      actualUnitField: 'equipmentActualUnitCost',
      label: 'مصروفات المعدات',
      shortLabel: 'المعدات',
      icon: Icons.precision_manufacturing_outlined,
      color: AppColors.time,
    ),
    CostCategory(
      key: 'labor',
      totalField: 'laborCost',
      unitField: 'laborUnitCost',
      actualField: 'laborActualCost',
      actualUnitField: 'laborActualUnitCost',
      label: 'تكلفة أجور العمالة',
      shortLabel: 'أجور العمالة',
      icon: Icons.engineering_outlined,
      color: AppColors.engineer,
    ),
    CostCategory(
      key: 'drivers_supervisors',
      totalField: 'driversSupervisorsCost',
      unitField: 'driversSupervisorsUnitCost',
      actualField: 'driversSupervisorsActualCost',
      actualUnitField: 'driversSupervisorsActualUnitCost',
      label: 'تكاليف أجور السائقين والمشرفين',
      shortLabel: 'السائقين والمشرفين',
      icon: Icons.supervisor_account_outlined,
      color: AppColors.driver,
    ),
    CostCategory(
      key: 'other_expenses',
      totalField: 'otherExpensesCost',
      unitField: 'otherExpensesUnitCost',
      actualField: 'otherExpensesActualCost',
      actualUnitField: 'otherExpensesActualUnitCost',
      label: 'مصروفات أخرى غير المواد والأجور',
      shortLabel: 'مصروفات أخرى',
      icon: Icons.receipt_long_outlined,
      color: AppColors.workshopManager,
    ),
  ];

  /// إرجاع قسم التكلفة بمفتاحه (مع دعم المفاتيح القديمة materials / fuel).
  static CostCategory? categoryByKey(String key) {
    final normalized = key == 'materials'
        ? 'raw_materials'
        : (key == 'fuel' ? 'non_raw_materials' : key);

    for (final category in categories) {
      if (category.key == normalized) return category;
    }

    return null;
  }

  // ==========================================================
  // قراءة الأرقام
  // ==========================================================

  /// يحول النص إلى رقم مع دعم الأرقام العربية والفواصل.
  /// يعيد 0 إذا كان النص فارغًا أو غير صالح.
  static double parseNumber(String value) {
    return parseOptional(value) ?? 0;
  }

  /// يحول النص إلى رقم، ويعيد null إذا كان فارغًا أو غير صالح.
  static double? parseOptional(String value) {
    String text = value
        .replaceAll('٠', '0')
        .replaceAll('١', '1')
        .replaceAll('٢', '2')
        .replaceAll('٣', '3')
        .replaceAll('٤', '4')
        .replaceAll('٥', '5')
        .replaceAll('٦', '6')
        .replaceAll('٧', '7')
        .replaceAll('٨', '8')
        .replaceAll('٩', '9')
        .replaceAll('٫', '.')
        .replaceAll(',', '')
        .replaceAll(' ', '')
        .replaceAll('ر.ي', '')
        .replaceAll('ريال', '')
        .trim();

    if (text.isEmpty || text == '.' || text == '-') {
      return null;
    }

    // الفاصلة العشرية الوحيدة تبقى كما هي.
    final int firstDot = text.indexOf('.');
    if (firstDot != -1) {
      final String head = text.substring(0, firstDot);
      final String tail =
          text.substring(firstDot + 1).replaceAll('.', '');
      text = '$head.$tail';
    }

    final double? parsed = double.tryParse(text);

    if (parsed == null || parsed.isNaN || parsed.isInfinite) {
      return null;
    }

    return parsed;
  }

  /// قراءة قيمة رقمية محفوظة في Firestore.
  static double toDouble(dynamic value) {
    if (value is num) {
      return value.toDouble();
    }

    if (value is String) {
      return parseNumber(value);
    }

    return 0;
  }

  /// قيمة موجبة أو 0 (لا نسمح بالتكاليف السالبة).
  static double nonNegative(dynamic value) {
    final number = toDouble(value);
    return number < 0 ? 0 : number;
  }

  /// هل تحتوي بيانات البند على نسبة ضريبة معدات (جديدة أو من الحقل القديم).
  static bool hasEquipmentTaxRate(Map<String, dynamic>? data) {
    if (data == null) return false;
    return data.containsKey(equipmentTaxRateField) ||
        (_looksLikeItem(data) && data.containsKey('taxRate'));
  }

  /// نسبة ضريبة المعدات الخاصة بالبند. لا تُقرأ taxRate على المشروع حتى
  /// تبقى ضريبة السندات مستقلة تمامًا عن ضريبة المعدات.
  static double equipmentTaxRateOf(Map<String, dynamic>? data) {
    if (data == null) return 0;
    final dynamic raw = data.containsKey(equipmentTaxRateField)
        ? data[equipmentTaxRateField]
        : (_looksLikeItem(data) ? data['taxRate'] : null);
    final rate = toDouble(raw);
    if (!rate.isFinite || rate < 0) return 0;
    return rate.clamp(0.0, 100.0).toDouble();
  }

  /// ضريبة المعدات على مبلغ السطر، مقربة إلى منزلتين عشريتين.
  static double equipmentTaxAmount(double baseAmount, double taxRate) {
    final base = toDouble(baseAmount);
    final rate = toDouble(taxRate);
    if (!base.isFinite || base <= 0 || !rate.isFinite || rate <= 0) return 0;
    final safeRate = rate.clamp(0.0, 100.0).toDouble();
    return ((base * safeRate / 100) * 100).roundToDouble() / 100;
  }

  /// إجمالي المعدات المخطط شامل ضريبة البند.
  static double equipmentCostWithTax(double baseAmount, double taxRate) {
    final base = toDouble(baseAmount);
    if (!base.isFinite || base <= 0) return 0;
    return base + equipmentTaxAmount(base, taxRate);
  }

  static bool _looksLikeItem(Map<String, dynamic> data) =>
      data.containsKey('itemId') ||
      data.containsKey('itemDefinitionId') ||
      data.containsKey('contractQuantity');

  // ==========================================================
  // حساب الإجماليات (مع التوافق مع الحقول القديمة materials/fuel)
  // ==========================================================

  static double _readPlannedCategory(
    Map<String, dynamic> data,
    CostCategory category,
  ) {
    final direct = data[category.totalField];
    if (direct != null) {
      final amount = nonNegative(direct);
      if (category.key == 'equipment' &&
          data[equipmentTaxAmountField] == null) {
        // الحقول القديمة تحمل إجمالي المعدات قبل الضريبة. أما القيم الجديدة
        // فتُحفظ معها equipmentTaxAmount حتى لا تُضاف الضريبة مرتين.
        return equipmentCostWithTax(amount, equipmentTaxRateOf(data));
      }
      return amount;
    }

    if (category.key == 'raw_materials' &&
        data['nonRawMaterialsCost'] == null &&
        data['materialsCost'] != null) {
      return nonNegative(data['materialsCost']);
    }

    if (category.key == 'non_raw_materials' &&
        data['otherExpensesCost'] == null &&
        data['fuelCost'] != null) {
      return nonNegative(data['fuelCost']);
    }

    return 0;
  }

  static double _readUnitCategory(
    Map<String, dynamic> data,
    CostCategory category,
  ) {
    final direct = data[category.unitField];
    // تكلفة الوحدة تُستخدم أيضًا لحساب تكلفة التنفيذ؛ تبقى قبل الضريبة حتى
    // لا تنتقل ضريبة المخطط إلى تكلفة التنفيذ أو إلى بيانات المشرف الفعلية.
    if (direct != null) return nonNegative(direct);

    if (category.key == 'raw_materials' &&
        data['nonRawMaterialsUnitCost'] == null &&
        data['materialsUnitCost'] != null) {
      return nonNegative(data['materialsUnitCost']);
    }

    if (category.key == 'non_raw_materials' &&
        data['otherExpensesUnitCost'] == null &&
        data['fuelUnitCost'] != null) {
      return nonNegative(data['fuelUnitCost']);
    }

    return 0;
  }

  static double _readActualCategory(
    Map<String, dynamic> data,
    CostCategory category,
  ) {
    final direct = data[category.actualField];
    if (direct != null) return nonNegative(direct);

    if (category.key == 'raw_materials' &&
        data['nonRawMaterialsActualCost'] == null &&
        data['materialsActualCost'] != null) {
      return nonNegative(data['materialsActualCost']);
    }

    if (category.key == 'non_raw_materials' &&
        data['otherExpensesActualCost'] == null &&
        data['fuelActualCost'] != null) {
      return nonNegative(data['fuelActualCost']);
    }

    return 0;
  }

  /// إجمالي محفوظ أو محسوب من أقسام التكلفة.
  static double totalOf(Map<String, dynamic>? data) {
    if (data == null) return 0;

    double sum = 0;

    for (final category in categories) {
      sum += _readPlannedCategory(data, category);
    }

    return sum;
  }

  /// خريطة أقسام التكلفة لمشروع أو بند.
  static Map<String, double> breakdownOf(Map<String, dynamic>? data) {
    final result = <String, double>{};

    for (final category in categories) {
      result[category.key] =
          data == null ? 0 : _readPlannedCategory(data, category);
    }

    return result;
  }

  /// خريطة تكلفة الوحدة لبند المشروع.
  static Map<String, double> unitBreakdownOf(Map<String, dynamic>? data) {
    final result = <String, double>{};

    for (final category in categories) {
      result[category.key] =
          data == null ? 0 : _readUnitCategory(data, category);
    }

    return result;
  }

  static double totalUnitCost(Map<String, dynamic>? data) {
    double sum = 0;

    for (final value in unitBreakdownOf(data).values) {
      sum += value;
    }

    return sum;
  }

  /// هل أدخل المستخدم أي تكلفة من أقسام التكلفة؟
  static bool hasAnyValue(
    Map<String, TextEditingController> totalControllers,
  ) {
    for (final category in categories) {
      final controller = totalControllers[category.key];

      if (controller == null) continue;

      if (controller.text.trim().isNotEmpty) {
        return true;
      }
    }

    return false;
  }

  /// بيانات الحفظ الصالحة لمجموعة Firestore.
  ///
  /// نرسل الحقول التي لها قيمة فقط حتى لا نكتب 0 فوق بيانات موجودة
  /// في حال ترك المستخدم الحقل فارغًا أثناء التعديل.
  static Map<String, dynamic> buildSaveData({
    required Map<String, String> totalTexts,
    Map<String, String>? unitTexts,
    double contractQuantity = 0,
    bool includeZeros = false,
  }) {
    final data = <String, dynamic>{};

    double total = 0;

    for (final category in categories) {
      double? unitValue;

      if (unitTexts != null) {
        final parsed =
            parseOptional(unitTexts[category.key] ?? '');
        unitValue = parsed == null ? null : (parsed < 0 ? 0 : parsed);
      }

      double? value = parseOptional(totalTexts[category.key] ?? '');

      // الإجمالي المتوقع = تكلفة الوحدة × الكمية التعاقدية
      // عندما لا يدخل المستخدم إجماليًا يدويًا.
      if (value == null && unitValue != null) {
        value = contractQuantity > 0
            ? unitValue * contractQuantity
            : 0;
      }

      if (value == null) {
        if (includeZeros) {
          data[category.totalField] = 0;

          if (unitTexts != null) {
            data[category.unitField] = 0;
          }
        }

        continue;
      }

      final double stored = value < 0 ? 0 : value;

      data[category.totalField] = stored;
      total += stored;

      if (unitTexts != null) {
        data[category.unitField] = unitValue ?? 0;
      }
    }

    data[totalField] = total < 0 ? 0 : total;

    return data;
  }

  // ==========================================================
  // التكاليف الفعلية (يسجلها مشرف البند)
  // ==========================================================

  /// خريطة الأقسام الفعلية لبند أو مشروع.
  static Map<String, double> actualBreakdownOf(
    Map<String, dynamic>? data,
  ) {
    final result = <String, double>{};

    for (final category in categories) {
      result[category.key] =
          data == null ? 0 : _readActualCategory(data, category);
    }

    return result;
  }

  /// إجمالي التكلفة الفعلية المسجلة (مجموع أقسامها).
  static double actualTotalOf(Map<String, dynamic>? data) {
    if (data == null) return 0;

    double sum = 0;

    for (final category in categories) {
      sum += _readActualCategory(data, category);
    }

    return sum;
  }

  /// هل سجل المشرف أي تكلفة فعلية لهذا البند؟
  static bool hasActualValues(Map<String, dynamic>? data) {
    if (data == null) return false;

    for (final category in categories) {
      if (_readActualCategory(data, category) > 0) {
        return true;
      }
    }

    return false;
  }

  /// لكل قسم: القيمة الفعلية إن وُجدت، وإلا القيمة المخططة.
  static Map<String, double> effectiveBreakdownOf(
    Map<String, dynamic>? data,
  ) {
    final result = <String, double>{};

    if (data == null) {
      for (final category in categories) {
        result[category.key] = 0;
      }

      return result;
    }

    for (final category in categories) {
      final actual = _readActualCategory(data, category);

      result[category.key] =
          actual > 0 ? actual : _readPlannedCategory(data, category);
    }

    return result;
  }

  /// إجمالي التكاليف المحملة على المشروع (المخططة).
  static double overheadPlannedOf(Map<String, dynamic>? data) {
    if (data == null) return 0;
    return nonNegative(data[overheadPlannedField]);
  }

  /// إجمالي التكاليف المحملة على المشروع (الفعلية).
  static double overheadActualOf(Map<String, dynamic>? data) {
    if (data == null) return 0;
    return nonNegative(data[overheadActualField]);
  }

  /// إجمالي التكاليف المحملة المعتمدة (الفعلية إن وُجدت، وإلا المخططة).
  static double overheadEffectiveOf(Map<String, dynamic>? data) {
    if (data == null) return 0;
    final actual = overheadActualOf(data);
    return actual > 0 ? actual : overheadPlannedOf(data);
  }

  /// الإجمالي المعتمد (الفعلي عند توفره، وإلا المخطط).
  static double effectiveTotalOf(Map<String, dynamic>? data) {
    double sum = 0;

    for (final value in effectiveBreakdownOf(data).values) {
      sum += value;
    }

    return sum;
  }

  /// بيانات حفظ التكاليف الفعلية، بنفس منطق [buildSaveData]:
  /// الإجمالي = تكلفة الوحدة × الكمية، ما لم يُدخل المشرف إجماليًا يدويًا.
  static Map<String, dynamic> buildActualSaveData({
    required Map<String, String> totalTexts,
    Map<String, String>? unitTexts,
    double quantity = 0,
    bool includeZeros = false,
  }) {
    final data = <String, dynamic>{};

    double total = 0;

    for (final category in categories) {
      double? unitValue;

      if (unitTexts != null) {
        final parsed =
            parseOptional(unitTexts[category.key] ?? '');
        unitValue = parsed == null ? null : (parsed < 0 ? 0 : parsed);
      }

      double? value =
          parseOptional(totalTexts[category.key] ?? '');

      if (value == null && unitValue != null) {
        value = quantity > 0 ? unitValue * quantity : 0;
      }

      if (value == null) {
        if (includeZeros) {
          data[category.actualField] = 0;

          if (unitTexts != null) {
            data[category.actualUnitField] = 0;
          }
        }

        continue;
      }

      final double stored = value < 0 ? 0 : value;

      data[category.actualField] = stored;
      total += stored;

      if (unitTexts != null) {
        data[category.actualUnitField] = unitValue ?? 0;
      }
    }

    data[actualTotalField] = total < 0 ? 0 : total;

    return data;
  }

  // ==========================================================
  // العرض
  // ==========================================================

  /// تنسيق رقم بدون كسور زائدة.
  static String formatNumber(double value) {
    final rounded = (value * 100).roundToDouble() / 100;

    final String sign = rounded < 0 ? '-' : '';

    final double abs = rounded.abs();

    if (rounded == rounded.roundToDouble()) {
      return '$sign${_groupDigits(abs.round().toString())}';
    }

    final int whole = abs.truncate();
    final int fraction =
        ((abs - whole) * 100).round();

    final String text = fraction == 0
        ? _groupDigits(whole.toString())
        : '${_groupDigits(whole.toString())}.'
            '${fraction.toString().padLeft(2, '0')}';

    return rounded < 0 ? '-$text' : text;
  }

  /// نص جاهز لوضعه في TextEditingController عند التعديل.
  static String toEditText(double value) {
    if (value <= 0) return '';

    if (value == value.roundToDouble()) {
      return value.round().toString();
    }

    return value.toStringAsFixed(2);
  }

  /// تنسيق مبلغ مع اسم العملة.
  static String formatMoney(double value, {bool withCurrency = true}) {
    final text = formatNumber(value);

    if (!withCurrency) return text;

    return '$text $currency';
  }

  /// نص مختصر للأرقام الكبيرة (استخدام بطاقات العرض).
  static String formatCompactMoney(double value) {
    final double abs = value.abs();

    if (abs >= 1000000000) {
      return '${formatNumber(value / 1000000000)} مليار $currency';
    }

    if (abs >= 1000000) {
      return '${formatNumber(value / 1000000)} مليون $currency';
    }

    return formatMoney(value);
  }

  static String _groupDigits(String digits) {
    final buffer = StringBuffer();

    for (int i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) {
        buffer.write(',');
      }

      buffer.write(digits[i]);
    }

    return buffer.toString();
  }
}
