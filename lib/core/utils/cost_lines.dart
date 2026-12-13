import 'package:flutter/material.dart';

import 'costs.dart';

// ============================================================
// بنود التكلفة المفصّلة (أسطر لكل قسم — 6 أقسام على البنود)
// ============================================================
//
// 1. تكاليف المواد الأولية          : نوع المادة · الوحدة · سعر الوحدة · الكمية · التكلفة
// 2. تكاليف المواد غير الأولية       : نوع المادة · الوحدة · سعر الوحدة · الكمية · التكلفة
// 3. مصروفات المعدات                : نوع المعدة · العدد · الوحدة · سعر الوحدة · الكمية · التكلفة
// 4. تكلفة أجور العمالة              : المهنة · أساس الأجرة · العدد · الأجرة · المدة · التكلفة
// 5. تكاليف أجور السائقين والمشرفين  : المهنة · أساس الأجرة · العدد · الأجرة · المدة · التكلفة
// 6. مصروفات أخرى غير المواد والأجور : البيان · الوحدة · سعر الوحدة · الكمية · التكلفة
//
// التكلفة تُحسب تلقائيًا من معادلة القسم، ويمكن كتابة التكلفة يدويًا
// فيُعلَّم السطر manual=true فلا تُعاد حسبته.
//
// مجاميع الأقسام تُكتب في حقول ProjectCosts الستة في وثيقة البند.

/// وحدات المواد المقترحة، مستقلة عن وحدة البند التعاقدية.
class MaterialUnits {
  static const all = [
    'كيس',
    'م³',
    'لتر',
    'طن',
    'كجم',
    'متر طولي',
    'قطعة',
    'م²',
    'كرتون',
    'جالون',
    'متر',
    'علبة',
  ];

  static List<String> forName(String name) {
    final normalized = name.trim().replaceAll('أ', 'ا').replaceAll('إ', 'ا');
    const groups = <String, List<String>>{
      'اسمنت': ['كيس'],
      'رمل': ['م³'],
      'نيسة': ['م³'],
      'حصى': ['م³'],
      'بحص': ['م³'],
      'ديزل': ['لتر'],
      'بترول': ['لتر'],
      'بنزين': ['لتر'],
      'قاز': ['لتر'],
      'غاز': ['لتر'],
      'زيت': ['لتر'],
      'ماء': ['لتر', 'م³'],
      'الواح': ['قطعة'],
      'زوايا': ['متر', 'قطعة'],
      'حديد': ['طن', 'كجم'],
      'خشب': ['م³', 'متر طولي'],
      'طوب': ['قطعة'],
      'بلك': ['قطعة'],
      'بلاط': ['م²', 'كرتون'],
      'دهان': ['لتر', 'جالون'],
      'انابيب': ['متر طولي', 'قطعة'],
      'اسلاك': ['متر'],
      'كابل': ['متر'],
      'كابلات': ['متر'],
      'مسامير': ['كجم', 'علبة'],
      'حجر': ['م³', 'م²'],
      'خرسانة': ['م³'],
    };
    for (final entry in groups.entries) {
      if (normalized.contains(entry.key)) return entry.value;
    }
    return all;
  }
}

/// أقسام جداول التكلفة الستة على البنود.
enum CostLineKind {
  rawMaterial,
  nonRawMaterial,
  equipment,
  labor,
  driversSupervisors,
  otherExpense,
}

/// ربط قسم أسطر التكلفة بأقسام [ProjectCosts] الستة (المفاتيح والألوان).
///
/// كل صفحة كانت تعيد كتابة خريطة الربط يدويًا (`_categoryKeyOf`)؛
/// الآن المفتاح واللون يُقرآن مباشرة من القسم نفسه:
/// `CostLineKind.labor.categoryKey` و `CostLineKind.labor.categoryColor`.
extension CostLineKindCategory on CostLineKind {
  /// مفتاح القسم في [ProjectCosts.categories]،
  /// مثل: raw_materials · non_raw_materials · drivers_supervisors.
  String get categoryKey {
    switch (this) {
      case CostLineKind.rawMaterial:
        return 'raw_materials';
      case CostLineKind.nonRawMaterial:
        return 'non_raw_materials';
      case CostLineKind.equipment:
        return 'equipment';
      case CostLineKind.labor:
        return 'labor';
      case CostLineKind.driversSupervisors:
        return 'drivers_supervisors';
      case CostLineKind.otherExpense:
        return 'other_expenses';
    }
  }

  /// لون القسم في الواجهة، مأخوذ من بطاقات التكاليف الموحدة.
  Color get categoryColor =>
      ProjectCosts.categoryByKey(categoryKey)?.color ??
      ProjectCosts.categories.first.color;

  /// اسم القسم الكامل، مثل: «تكلفة أجور العمالة».
  String get categoryLabel =>
      ProjectCosts.categoryByKey(categoryKey)?.label ??
      CostLineSchema.of(this).title;

  /// الاسم المختصر للقسم، مثل: «أجور العمالة».
  String get categoryShortLabel =>
      ProjectCosts.categoryByKey(categoryKey)?.shortLabel ??
      CostLineSchema.of(this).title;

  /// أيقونة القسم الموحدة.
  IconData get categoryIcon =>
      ProjectCosts.categoryByKey(categoryKey)?.icon ??
      CostLineSchema.of(this).icon;
}

/// توحيد مفاتيح أقسام التكلفة القديمة إلى مفاتيح الأقسام الستة
/// (materials -> raw_materials، fuel -> non_raw_materials).
String normalizeCostCategoryKey(String key) {
  switch (key.trim()) {
    case 'materials':
      return 'raw_materials';
    case 'fuel':
      return 'non_raw_materials';
    default:
      return key.trim();
  }
}

/// القسم المقابل لمفتاح [ProjectCosts] (مع دعم المفتاحين القديمين).
/// يعيد null إذا كان المفتاح غير معروف.
CostLineKind? costLineKindOfCategoryKey(String categoryKey) {
  final normalized = normalizeCostCategoryKey(categoryKey);

  for (final kind in CostLineKind.values) {
    if (kind.categoryKey == normalized) return kind;
  }

  return null;
}

/// نوع حقل السطر في الواجهة.
enum CostFieldKind { text, number, choice }

/// وصف حقل واحد داخل سطر التكلفة.
class CostLineField {
  const CostLineField({
    required this.key,
    required this.label,
    required this.kind,
    this.required = false,
    this.suffix,
    this.hint,
    this.choices = const <String>[],
    this.defaultValue,
    this.flex = 1,
  });

  final String key;
  final String label;
  final CostFieldKind kind;
  final bool required;
  final String? suffix;
  final String? hint;
  final List<String> choices;

  /// قيمة تُكتب عند إنشاء سطر جديد.
  final String? defaultValue;

  /// وزن الحقل في صف الإدخال.
  final int flex;

  bool get isNumber => kind == CostFieldKind.number;
}

/// مخطط قسم تكلفة: حقوله، معادلته، وحقول الحفظ الخاصة به.
class CostLineSchema {
  const CostLineSchema({
    required this.kind,
    required this.title,
    required this.rowTitle,
    required this.fields,
    required this.linesField,
    required this.actualLinesField,
    required this.totalField,
    required this.unitField,
    required this.actualField,
    required this.actualUnitField,
    required this.icon,
    this.pickerLabel,
    this.pickerIdKey,
    this.pickerNameKey,
    this.note = '',
  });

  final CostLineKind kind;

  /// عنوان البطاقة، مثل: «تكاليف المواد الأولية».
  final String title;

  /// عنوان السطر، مثل: «مادة أولية».
  final String rowTitle;

  final List<CostLineField> fields;

  /// اسم حقل المصفوفة في Firestore (مخطط).
  final String linesField;

  /// اسم حقل المصفوفة في Firestore (فعلي).
  final String actualLinesField;

  // حقول المجاميع (المخطط والفعلي) في وثيقة البند.
  final String totalField;
  final String unitField;
  final String actualField;
  final String actualUnitField;

  final IconData icon;

  /// اختيار من بيانات النظام (المواد أو حصر المعدات) — اختياري.
  final String? pickerLabel;
  final String? pickerIdKey;
  final String? pickerNameKey;

  /// شرح قصير أسفل البطاقة.
  final String note;

  static const String manualKey = 'manual';

  /// علامة السطر المستبعد: يختفي إدخاله ولا يدخل في إجمالي القسم.
  static const String excludedKey = 'excluded';
  static const String costKey = 'cost';
  static const String legacyKey = 'legacy';

  /// سطر أضافه المستخدم بنفسه من جدول التحليل (ظاهر في الجداول).
  static const String pickedKey = 'picked';

  /// مخططات الأقسام الستة.
  static const Map<CostLineKind, CostLineSchema> all = {
    CostLineKind.rawMaterial: CostLineSchema(
      kind: CostLineKind.rawMaterial,
      title: 'تكاليف المواد الأولية',
      rowTitle: 'مادة أولية',
      linesField: 'rawMaterialLines',
      actualLinesField: 'rawMaterialActualLines',
      totalField: 'rawMaterialsCost',
      unitField: 'rawMaterialsUnitCost',
      actualField: 'rawMaterialsActualCost',
      actualUnitField: 'rawMaterialsActualUnitCost',
      icon: Icons.inventory_2_outlined,
      pickerLabel: 'اختيار المادة من صفحة المواد (اختياري)',
      pickerIdKey: 'materialId',
      pickerNameKey: 'materialName',
      note: 'التكلفة = سعر الوحدة × الكمية. '
          'تشمل المواد الأساسية مثل الأسمنت والحديد والبيتومين والأحجار.',
      fields: [
        CostLineField(
          key: 'materialName',
          label: 'نوع المادة الأولية *',
          kind: CostFieldKind.text,
          required: true,
          flex: 3,
        ),
        CostLineField(
          key: 'unit',
          label: 'الوحدة *',
          kind: CostFieldKind.choice,
          choices: MaterialUnits.all,
          required: true,
          flex: 1,
        ),
        CostLineField(
          key: 'unitPrice',
          label: 'سعر الوحدة',
          kind: CostFieldKind.number,
          suffix: 'ريال',
          flex: 2,
        ),
        CostLineField(
          key: 'quantity',
          label: 'الكمية / العدد',
          kind: CostFieldKind.number,
          flex: 1,
        ),
      ],
    ),
    CostLineKind.nonRawMaterial: CostLineSchema(
      kind: CostLineKind.nonRawMaterial,
      title: 'تكاليف المواد غير الأولية',
      rowTitle: 'مادة غير أولية',
      linesField: 'nonRawMaterialLines',
      actualLinesField: 'nonRawMaterialActualLines',
      totalField: 'nonRawMaterialsCost',
      unitField: 'nonRawMaterialsUnitCost',
      actualField: 'nonRawMaterialsActualCost',
      actualUnitField: 'nonRawMaterialsActualUnitCost',
      icon: Icons.category_outlined,
      pickerLabel: 'اختيار مادة غير أولية (اختياري)',
      pickerIdKey: 'materialId',
      pickerNameKey: 'materialName',
      note: 'التكلفة = سعر الوحدة × الكمية. '
          'تشمل المحروقات والمياه والمستلزمات المساعدة والتشغيلية.',
      fields: [
        CostLineField(
          key: 'materialName',
          label: 'نوع المادة غير الأولية *',
          kind: CostFieldKind.text,
          required: true,
          flex: 3,
        ),
        CostLineField(
          key: 'unit',
          label: 'الوحدة *',
          kind: CostFieldKind.choice,
          choices: MaterialUnits.all,
          required: true,
          flex: 1,
        ),
        CostLineField(
          key: 'unitPrice',
          label: 'سعر الوحدة',
          kind: CostFieldKind.number,
          suffix: 'ريال',
          flex: 2,
        ),
        CostLineField(
          key: 'quantity',
          label: 'الكمية / العدد',
          kind: CostFieldKind.number,
          flex: 1,
        ),
      ],
    ),
    CostLineKind.equipment: CostLineSchema(
      kind: CostLineKind.equipment,
      title: 'مصروفات المعدات',
      rowTitle: 'معدة',
      linesField: 'equipmentLines',
      actualLinesField: 'equipmentActualLines',
      totalField: 'equipmentCost',
      unitField: 'equipmentUnitCost',
      actualField: 'equipmentActualCost',
      actualUnitField: 'equipmentActualUnitCost',
      icon: Icons.precision_manufacturing_outlined,
      pickerLabel: 'اختيار المعدة من حصر المعدات (اختياري)',
      pickerIdKey: 'equipmentId',
      pickerNameKey: 'equipmentType',
      note: 'التكلفة = العدد × سعر الوحدة × الكمية، '
          'وسعر الوحدة يُدخل في كل سطر.',
      fields: [
        CostLineField(
          key: 'equipmentType',
          label: 'نوع المعدة *',
          kind: CostFieldKind.text,
          required: true,
          flex: 3,
        ),
        CostLineField(
          key: 'count',
          label: 'العدد',
          kind: CostFieldKind.number,
          flex: 1,
        ),
        CostLineField(
          key: 'unit',
          label: 'الوحدة *',
          kind: CostFieldKind.text,
          required: true,
          defaultValue: 'ساعة',
          flex: 1,
        ),
        CostLineField(
          key: 'unitPrice',
          label: 'سعر الوحدة',
          kind: CostFieldKind.number,
          suffix: 'ريال',
          flex: 2,
        ),
        CostLineField(
          key: 'quantity',
          label: 'الكمية',
          kind: CostFieldKind.number,
          flex: 1,
        ),
      ],
    ),
    CostLineKind.labor: CostLineSchema(
      kind: CostLineKind.labor,
      title: 'تكلفة أجور العمالة',
      rowTitle: 'عامل / فني',
      linesField: 'laborLines',
      actualLinesField: 'laborActualLines',
      totalField: 'laborCost',
      unitField: 'laborUnitCost',
      actualField: 'laborActualCost',
      actualUnitField: 'laborActualUnitCost',
      icon: Icons.engineering_outlined,
      note: 'التكلفة = العدد × الأجرة × المدة. '
          'أساس الأجرة يغيّر معنى الأجرة والمدة فقط.',
      fields: [
        CostLineField(
          key: 'job',
          label: 'المهنة *',
          kind: CostFieldKind.text,
          required: true,
          flex: 3,
        ),
        CostLineField(
          key: 'wageBasis',
          label: 'أساس الأجرة',
          kind: CostFieldKind.choice,
          choices: ['يومي', 'ساعي', 'للوحدة'],
          defaultValue: 'يومي',
          flex: 2,
        ),
        CostLineField(
          key: 'count',
          label: 'العدد',
          kind: CostFieldKind.number,
          flex: 1,
        ),
        CostLineField(
          key: 'wage',
          label: 'الأجرة',
          kind: CostFieldKind.number,
          suffix: 'ريال',
          flex: 2,
        ),
        CostLineField(
          key: 'duration',
          label: 'المدة (أيام/ساعات/كمية)',
          kind: CostFieldKind.number,
          flex: 2,
        ),
      ],
    ),
    CostLineKind.driversSupervisors: CostLineSchema(
      kind: CostLineKind.driversSupervisors,
      title: 'تكاليف أجور السائقين والمشرفين',
      rowTitle: 'سائق / مشرف',
      linesField: 'driversSupervisorsLines',
      actualLinesField: 'driversSupervisorsActualLines',
      totalField: 'driversSupervisorsCost',
      unitField: 'driversSupervisorsUnitCost',
      actualField: 'driversSupervisorsActualCost',
      actualUnitField: 'driversSupervisorsActualUnitCost',
      icon: Icons.supervisor_account_outlined,
      note: 'التكلفة = العدد × الأجرة × المدة. '
          'تشمل أجور السائقين والمشرفين الميدانيين على البند.',
      fields: [
        CostLineField(
          key: 'job',
          label: 'السائق / المشرف *',
          kind: CostFieldKind.text,
          required: true,
          flex: 3,
        ),
        CostLineField(
          key: 'wageBasis',
          label: 'أساس الأجرة',
          kind: CostFieldKind.choice,
          choices: ['يومي', 'ساعي', 'للوحدة'],
          defaultValue: 'يومي',
          flex: 2,
        ),
        CostLineField(
          key: 'count',
          label: 'العدد',
          kind: CostFieldKind.number,
          flex: 1,
        ),
        CostLineField(
          key: 'wage',
          label: 'الأجرة',
          kind: CostFieldKind.number,
          suffix: 'ريال',
          flex: 2,
        ),
        CostLineField(
          key: 'duration',
          label: 'المدة (أيام/ساعات/كمية)',
          kind: CostFieldKind.number,
          flex: 2,
        ),
      ],
    ),
    CostLineKind.otherExpense: CostLineSchema(
      kind: CostLineKind.otherExpense,
      title: 'مصروفات أخرى غير المواد والأجور',
      rowTitle: 'مصروف',
      linesField: 'otherExpenseLines',
      actualLinesField: 'otherExpenseActualLines',
      totalField: 'otherExpensesCost',
      unitField: 'otherExpensesUnitCost',
      actualField: 'otherExpensesActualCost',
      actualUnitField: 'otherExpensesActualUnitCost',
      icon: Icons.receipt_long_outlined,
      note: 'التكلفة = سعر الوحدة × الكمية. '
          'تشمل النقل والخدمات والفحوصات وأي مصروفات غير المواد والأجور.',
      fields: [
        CostLineField(
          key: 'expenseName',
          label: 'بيان المصروف *',
          kind: CostFieldKind.text,
          required: true,
          flex: 3,
        ),
        CostLineField(
          key: 'unit',
          label: 'الوحدة *',
          kind: CostFieldKind.text,
          required: true,
          defaultValue: 'مقطوعية',
          flex: 1,
        ),
        CostLineField(
          key: 'unitPrice',
          label: 'سعر الوحدة',
          kind: CostFieldKind.number,
          suffix: 'ريال',
          flex: 2,
        ),
        CostLineField(
          key: 'quantity',
          label: 'الكمية / العدد',
          kind: CostFieldKind.number,
          flex: 1,
        ),
      ],
    ),
  };

  static CostLineSchema of(CostLineKind kind) => all[kind]!;

  static List<CostLineSchema> get ordered => [
        all[CostLineKind.rawMaterial]!,
        all[CostLineKind.nonRawMaterial]!,
        all[CostLineKind.equipment]!,
        all[CostLineKind.labor]!,
        all[CostLineKind.driversSupervisors]!,
        all[CostLineKind.otherExpense]!,
      ];

  /// مفتاح القسم في [ProjectCosts.categories] (raw_materials ...).
  String get categoryKey => kind.categoryKey;

  /// لون القسم الموحد في الواجهة.
  Color get categoryColor => kind.categoryColor;

  /// اسم القسم كما في بطاقات التكاليف.
  String get categoryLabel => kind.categoryLabel;

  /// أيقونة القسم الموحدة.
  IconData get categoryIcon => kind.categoryIcon;

  /// مفتاح السعر في هذا القسم (سعر الوحدة / الأجرة).
  String get priceKey {
    switch (kind) {
      case CostLineKind.rawMaterial:
      case CostLineKind.nonRawMaterial:
      case CostLineKind.equipment:
      case CostLineKind.otherExpense:
        return 'unitPrice';
      case CostLineKind.labor:
      case CostLineKind.driversSupervisors:
        return 'wage';
    }
  }

  String linesFieldFor({required bool actual}) =>
      actual ? actualLinesField : linesField;

  String totalFieldFor({required bool actual}) =>
      actual ? actualField : totalField;

  String unitFieldFor({required bool actual}) =>
      actual ? actualUnitField : unitField;

  /// قراءة حقل رقمي من سطر.
  static double number(Map<String, dynamic> line, String key) {
    final value = line[key];

    if (value is num) return value.toDouble();
    if (value is String) return ProjectCosts.parseNumber(value);

    return 0;
  }

  static String text(Map<String, dynamic> line, String key) {
    final value = line[key];
    if (value == null) return '';
    return value.toString().trim();
  }

  /// مفاتيح الكميات التي تُحسب منها تكلفة السطر.
  List<String> get quantityKeys {
    switch (kind) {
      case CostLineKind.rawMaterial:
      case CostLineKind.nonRawMaterial:
      case CostLineKind.otherExpense:
        return const <String>['quantity'];
      case CostLineKind.equipment:
        return const <String>['count', 'quantity'];
      case CostLineKind.labor:
      case CostLineKind.driversSupervisors:
        return const <String>['count', 'duration'];
    }
  }

  double computedCost(Map<String, dynamic> line) {
    switch (kind) {
      case CostLineKind.rawMaterial:
      case CostLineKind.nonRawMaterial:
      case CostLineKind.otherExpense:
        return number(line, 'unitPrice') * number(line, 'quantity');
      case CostLineKind.labor:
      case CostLineKind.driversSupervisors:
        return number(line, 'count') *
            number(line, 'wage') *
            number(line, 'duration');
      case CostLineKind.equipment:
        return number(line, 'count') *
            number(line, 'unitPrice') *
            number(line, 'quantity');
    }
  }

  /// التكلفة المعتمدة للسطر: اليدوية إن وُجدت، وإلا المحسوبة.
  double costOf(Map<String, dynamic> line) {
    if (line[excludedKey] == true) return 0;

    final isManual = line[manualKey] == true;
    final manual = line[costKey];

    if (isManual && manual != null) {
      return ProjectCosts.nonNegative(manual);
    }

    return ProjectCosts.nonNegative(computedCost(line));
  }

  /// هل أُدخلت كمية استهلاك كاملة للسطر؟
  ///
  /// كل عوامل الكمية يجب أن تكون موجبة: فسطر العمالة المزروع من جدول التحليل
  /// يبدأ بعدد ١ ومدة ٠، والمعدة بعدد ١ وكمية ٠؛ وهذه أسعار جاهزة بانتظار
  /// إدخال المشرف وليست استهلاكاً فعلياً، كما أن إلغاء التعليم يصفّرها كلها.
  bool hasConsumedQuantity(Map<String, dynamic> line) {
    if (line[excludedKey] == true) return false;
    final keys = quantityKeys;
    if (keys.isEmpty) return false;
    for (final key in keys) {
      if (number(line, key) <= 0) return false;
    }
    return true;
  }

  /// سطر سُجّل فعلياً: كمية مستهلكة كاملة أو تكلفة يدوية/مرحّلة موجبة.
  /// يستبعد أسطر جدول الأسعار المنسوخة بالسعر فقط وكمياتها صفر.
  bool isRecordedActual(Map<String, dynamic> line) {
    if (line[excludedKey] == true) return false;
    return hasConsumedQuantity(line) || costOf(line) > 0;
  }

  /// وصف الكمية التي سجّلها المشرف مع تنبيه واضح إن لم يُعتمد سعر للسطر.
  String describeRecordedQuantity(Map<String, dynamic> line) {
    String n(String key) => ProjectCosts.formatNumber(number(line, key));
    final price = number(line, priceKey);
    final consumed = hasConsumedQuantity(line);
    final isManual = line[manualKey] == true && line[costKey] != null;

    final String formula;
    switch (kind) {
      case CostLineKind.rawMaterial:
      case CostLineKind.nonRawMaterial:
      case CostLineKind.otherExpense:
        final unit = text(line, 'unit');
        final qty = n('quantity') + (unit.isEmpty ? '' : ' $unit');
        formula = isManual && !consumed
            ? 'تكلفة مسجّلة مباشرة'
            : 'الكمية المسجّلة: $qty';
        break;
      case CostLineKind.equipment:
        final unit = text(line, 'unit');
        final qty = n('quantity') + (unit.isEmpty ? '' : ' $unit');
        formula = isManual && !consumed
            ? 'تكلفة مسجّلة مباشرة'
            : 'العدد: ${n('count')} × الكمية: $qty';
        break;
      case CostLineKind.labor:
      case CostLineKind.driversSupervisors:
        final basis = text(line, 'wageBasis');
        formula = isManual && !consumed
            ? 'تكلفة مسجّلة مباشرة'
            : 'العدد: ${n('count')} × المدة: ${n('duration')}'
                '${basis.isEmpty ? '' : ' ($basis)'}';
        break;
    }

    if (consumed && price <= 0 && costOf(line) <= 0) {
      return '$formula — بانتظار اعتماد السعر';
    }
    return formula;
  }

  /// الحقل الذي يسمّي السطر.
  String get titleKey {
    for (final field in fields) {
      if (field.kind != CostFieldKind.number) return field.key;
    }

    return fields.isEmpty ? '' : fields.first.key;
  }

  /// نص مختصر للسطر يُستخدم في المقارنات والتقارير.
  String describe(Map<String, dynamic> line) {
    final name = text(line, titleKey).trim();

    final unitKey = (kind == CostLineKind.labor ||
            kind == CostLineKind.driversSupervisors)
        ? 'wageBasis'
        : 'unit';
    final unit = text(line, unitKey).trim();

    if (name.isEmpty && unit.isEmpty) return '$rowTitle بدون اسم';
    if (unit.isEmpty) return name;

    return '$name ($unit)';
  }

  /// تحقق من سطر واحد؛ يعيد قائمة رسائل (فارغة = سليم).
  List<String> validateLine(Map<String, dynamic> line, int index) {
    final errors = <String>[];

    // السطر المستبعد لا يُدقَّق ولا يدخل في الإجمالي.
    if (line[excludedKey] == true) return errors;

    final label = 'السطر ${index + 1} ($rowTitle)';

    for (final field in fields) {
      if (!field.required) continue;

      if (field.isNumber) {
        if (number(line, field.key) <= 0) {
          errors.add('$label: ${field.label} مطلوب أن يكون أكبر من صفر');
        }
      } else if (text(line, field.key).isEmpty) {
        errors.add('$label: ${field.label} مطلوب');
      }
    }

    for (final field in fields.where((f) => f.isNumber)) {
      final value = number(line, field.key);

      if (value < 0) {
        errors.add('$label: ${field.label} لا يكون سالبًا');
      }
    }

    // سطر مستورد بسعر فقط وبلا كميات: مسموح، فالكمية يدخلها المشرف.
    final pricedOnly = number(line, priceKey) > 0;

    if (costOf(line) <= 0 && !pricedOnly) {
      errors.add('$label: أدخل الكميات والسعر أو تكلفة يدوية');
    }

    return errors;
  }
}

// ============================================================
// حزمة أسطر لأقسام البند الستة
// ============================================================

class CostLines {
  CostLines([Map<CostLineKind, List<Map<String, dynamic>>>? lines])
      : byKind = <CostLineKind, List<Map<String, dynamic>>>{
          for (final schema in CostLineSchema.ordered)
            schema.kind: List<Map<String, dynamic>>.from(
              lines?[schema.kind] ?? const <Map<String, dynamic>>[],
            ),
        };

  final Map<CostLineKind, List<Map<String, dynamic>>> byKind;

  List<Map<String, dynamic>> operator [](CostLineKind kind) =>
      byKind[kind] ?? const <Map<String, dynamic>>[];

  bool get isEmpty =>
      CostLineSchema.ordered.every((s) => this[s.kind].isEmpty);

  bool get isNotEmpty => !isEmpty;

  int get lineCount => CostLineSchema.ordered
      .map((s) => this[s.kind].length)
      .fold<int>(0, (sum, n) => sum + n);

  /// وصف مختصر: «3 مواد أولية، 2 مهن...»
  String summaryLabel() {
    final parts = <String>[
      for (final schema in CostLineSchema.ordered)
        if (this[schema.kind].isNotEmpty)
          '${this[schema.kind].length} ${_countNoun(schema.kind)}',
    ];

    return parts.isEmpty ? 'بدون بنود' : parts.join('، ');
  }

  static String _countNoun(CostLineKind kind) {
    switch (kind) {
      case CostLineKind.rawMaterial:
        return 'مواد أولية';
      case CostLineKind.nonRawMaterial:
        return 'مواد غير أولية';
      case CostLineKind.equipment:
        return 'معدات';
      case CostLineKind.labor:
        return 'عمالة';
      case CostLineKind.driversSupervisors:
        return 'سائقين ومشرفين';
      case CostLineKind.otherExpense:
        return 'مصروفات أخرى';
    }
  }

  double totalOf(
    CostLineKind kind, {
    double equipmentTaxRate = 0,
  }) {
    final schema = CostLineSchema.of(kind);

    double sum = 0;

    for (final line in this[kind]) {
      final baseAmount = schema.costOf(line);
      sum += kind == CostLineKind.equipment
          ? ProjectCosts.equipmentCostWithTax(baseAmount, equipmentTaxRate)
          : baseAmount;
    }

    return sum;
  }

  /// قيمة ضريبة المعدات وحدها، بجمع ضريبة كل سطر بعد التقريب النقدي.
  double equipmentTaxAmount(double equipmentTaxRate) =>
      totalOf(
        CostLineKind.equipment,
        equipmentTaxRate: equipmentTaxRate,
      ) -
      totalOf(CostLineKind.equipment);

  /// مجاميع الأقسام بمفاتيح ProjectCosts الستة.
  Map<String, double> categoryTotals({double equipmentTaxRate = 0}) {
    // المفتاح من القسم نفسه حتى لا ينفصل الاسم عن قسمه عند أي تعديل.
    return <String, double>{
      for (final kind in CostLineKind.values)
        kind.categoryKey: totalOf(kind, equipmentTaxRate: equipmentTaxRate),
    };
  }

  double get grandTotal {
    double sum = 0;

    for (final schema in CostLineSchema.ordered) {
      sum += totalOf(schema.kind);
    }

    return sum;
  }

  /// الإجمالي المخطط، شامل ضريبة المعدات على البند إن حُددت.
  double grandTotalWithEquipmentTax(double equipmentTaxRate) {
    double sum = 0;

    for (final schema in CostLineSchema.ordered) {
      sum += totalOf(
        schema.kind,
        equipmentTaxRate: equipmentTaxRate,
      );
    }

    return sum;
  }

  /// يُبقي فقط الأسطر التي سجّل فيها المشرف كمية أو تكلفة فعلية،
  /// ويستبعد أسطر جدول الأسعار المعبأة مسبقاً بكميات صفرية.
  CostLines recordedActualOnly() {
    return CostLines(<CostLineKind, List<Map<String, dynamic>>>{
      for (final schema in CostLineSchema.ordered)
        schema.kind: <Map<String, dynamic>>[
          for (final line in this[schema.kind])
            if (schema.isRecordedActual(line)) line,
        ],
    });
  }

  /// كل أخطاء التحقق.
  List<String> validate() {
    final errors = <String>[];

    for (final schema in CostLineSchema.ordered) {
      final lines = this[schema.kind];

      for (var i = 0; i < lines.length; i++) {
        errors.addAll(schema.validateLine(lines[i], i));
      }
    }

    return errors;
  }

  /// مقارنة سطرًا بسطر مع حزمة أخرى (المخطط مقابل الفعلي).
  CostLinesDiff diff(
    CostLines? other, {
    double equipmentTaxRate = 0,
  }) {
    final counterpart = other ?? CostLines();

    final rows = <CostDiffRow>[];

    final plannedByKind = <CostLineKind, double>{};
    final actualByKind = <CostLineKind, double>{};

    for (final schema in CostLineSchema.ordered) {
      final plannedLines = this[schema.kind];
      final actualLines = counterpart[schema.kind];

      if (plannedLines.isEmpty && actualLines.isEmpty) continue;

      final plannedTotal = totalOf(
        schema.kind,
        equipmentTaxRate: equipmentTaxRate,
      );
      final actualTotal = counterpart.totalOf(schema.kind);

      plannedByKind[schema.kind] = plannedTotal;
      actualByKind[schema.kind] = actualTotal;

      rows.add(
        CostDiffRow(
          kind: schema.kind,
          index: -1,
          label: schema.title,
          planned: plannedTotal,
          actual: actualTotal,
          isSummary: true,
        ),
      );

      final count = plannedLines.length > actualLines.length
          ? plannedLines.length
          : actualLines.length;

      for (int i = 0; i < count; i++) {
        final plannedLine = i < plannedLines.length ? plannedLines[i] : null;
        final actualLine = i < actualLines.length ? actualLines[i] : null;

        rows.add(
          CostDiffRow(
            kind: schema.kind,
            index: i,
            label: schema.describe(plannedLine ?? actualLine!),
            planned: plannedLine == null
                ? 0
                : schema.kind == CostLineKind.equipment
                    ? ProjectCosts.equipmentCostWithTax(
                        schema.costOf(plannedLine),
                        equipmentTaxRate,
                      )
                    : schema.costOf(plannedLine),
            actual: actualLine == null ? 0 : schema.costOf(actualLine),
          ),
        );
      }
    }

    return CostLinesDiff(
      rows: rows,
      plannedTotal: grandTotalWithEquipmentTax(equipmentTaxRate),
      actualTotal: counterpart.grandTotal,
      plannedByKind: plannedByKind,
      actualByKind: actualByKind,
    );
  }

  Map<String, dynamic> toSaveData({
    bool actual = false,
    double contractQuantity = 0,
    double equipmentTaxRate = 0,
  }) {
    final data = <String, dynamic>{};

    double grand = 0;

    for (final schema in CostLineSchema.ordered) {
      final lines = this[schema.kind];

      data[schema.linesFieldFor(actual: actual)] = lines;

      final baseTotal = totalOf(schema.kind);
      final taxAmount = !actual && schema.kind == CostLineKind.equipment
          ? equipmentTaxAmount(equipmentTaxRate)
          : 0.0;
      final total = schema.kind == CostLineKind.equipment && !actual
          ? totalOf(schema.kind, equipmentTaxRate: equipmentTaxRate)
          : baseTotal;

      data[schema.totalFieldFor(actual: actual)] = total;
      if (!actual && schema.kind == CostLineKind.equipment) {
        // وجود الحقل حتى بقيمة صفر يمنع إعادة تطبيق الضريبة على إجمالي مخطط
        // حُفظ بالفعل شاملًا لها عند قراءته لاحقًا.
        data[ProjectCosts.equipmentTaxAmountField] = taxAmount;
      }

      // تكلفة الوحدة الأساسية بلا ضريبة؛ تُستخدم أيضًا لحساب تكلفة التنفيذ،
      // ولا يجوز نقل ضريبة المخطط إلى مبالغ التنفيذ أو الفعلي.
      data[schema.unitFieldFor(actual: actual)] =
          contractQuantity > 0 ? baseTotal / contractQuantity : baseTotal;

      grand += total;
    }

    data[actual ? ProjectCosts.actualTotalField : ProjectCosts.totalField] =
        grand;

    data[actual ? 'actualCostsModel' : 'costsModel'] = 'lines';
    data[actual ? 'actualCostsLineCount' : 'costsLineCount'] = lineCount;

    return data;
  }

  /// قراءة الأسطر المحفوظة، مع ترحيل الإدخال القديم (4 أقسام أو رقم واحد).
  static CostLines fromData(
    Map<String, dynamic>? data, {
    bool actual = false,
    double contractQuantity = 0,
    String unit = '',
  }) {
    final lines = <CostLineKind, List<Map<String, dynamic>>>{};

    for (final schema in CostLineSchema.ordered) {
      final stored = data?[schema.linesFieldFor(actual: actual)];

      if (stored is List) {
        lines[schema.kind] = stored
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        continue;
      }

      // التوافق مع البيانات القديمة قبل التحديث (materialLines / fuelLines):
      if (data != null &&
          schema.kind == CostLineKind.rawMaterial &&
          data['nonRawMaterialLines'] == null &&
          data['nonRawMaterialActualLines'] == null) {
        final legacyMat =
            data[actual ? 'materialActualLines' : 'materialLines'];
        if (legacyMat is List) {
          lines[schema.kind] = legacyMat
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
          continue;
        }
      }

      if (data != null &&
          schema.kind == CostLineKind.nonRawMaterial &&
          data['otherExpenseLines'] == null &&
          data['otherExpenseActualLines'] == null) {
        final legacyFuel = data[actual ? 'fuelActualLines' : 'fuelLines'];
        if (legacyFuel is List) {
          lines[schema.kind] = legacyFuel.whereType<Map>().map((e) {
            final m = Map<String, dynamic>.from(e);
            return <String, dynamic>{
              'materialName': m['materialName'] ?? m['fuelType'] ?? 'ديزل',
              'unit': m['unit'] ?? 'لتر',
              'unitPrice': m['unitPrice'] ?? m['pricePerLiter'] ?? 0,
              'quantity': m['quantity'] ?? 0,
              if (m[CostLineSchema.costKey] != null)
                CostLineSchema.costKey: m[CostLineSchema.costKey],
              if (m[CostLineSchema.manualKey] != null)
                CostLineSchema.manualKey: m[CostLineSchema.manualKey],
              if (m[CostLineSchema.excludedKey] != null)
                CostLineSchema.excludedKey: m[CostLineSchema.excludedKey],
              if (m[CostLineSchema.pickedKey] != null)
                CostLineSchema.pickedKey: m[CostLineSchema.pickedKey],
            };
          }).toList();
          continue;
        }
      }

      // لا أسطر محفوظة: نحوّل الإجمالي القديم إلى سطر واحد إن وُجد.
      double legacyTotal = 0.0;
      if (data != null) {
        legacyTotal = ProjectCosts.nonNegative(
          data[schema.totalFieldFor(actual: actual)],
        );
        if (!actual &&
            schema.kind == CostLineKind.equipment &&
            data[ProjectCosts.equipmentTaxAmountField] != null) {
          // الإجمالي المحفوظ حديثًا شامل الضريبة؛ حوّله إلى أساس غير شامل
          // كيلا تُطبق النسبة مرة ثانية على السطر التوافقي المُنشأ هنا.
          legacyTotal = (legacyTotal -
                  ProjectCosts.nonNegative(
                    data[ProjectCosts.equipmentTaxAmountField],
                  ))
              .clamp(0.0, double.infinity)
              .toDouble();
        }
        if (legacyTotal <= 0 &&
            schema.kind == CostLineKind.rawMaterial &&
            data['nonRawMaterialsCost'] == null &&
            data['nonRawMaterialsActualCost'] == null) {
          legacyTotal = ProjectCosts.nonNegative(
            data[actual ? 'materialsActualCost' : 'materialsCost'],
          );
        }
        if (legacyTotal <= 0 &&
            schema.kind == CostLineKind.nonRawMaterial &&
            data['otherExpensesCost'] == null &&
            data['otherExpensesActualCost'] == null) {
          legacyTotal = ProjectCosts.nonNegative(
            data[actual ? 'fuelActualCost' : 'fuelCost'],
          );
        }
      }

      if (legacyTotal <= 0) {
        lines[schema.kind] = <Map<String, dynamic>>[];
        continue;
      }

      lines[schema.kind] = <Map<String, dynamic>>[
        _legacyLine(
          schema: schema,
          data: data!,
          total: legacyTotal,
          contractQuantity: contractQuantity,
          unit: unit,
        ),
      ];
    }

    return CostLines(lines);
  }

  static Map<String, dynamic> _legacyLine({
    required CostLineSchema schema,
    required Map<String, dynamic> data,
    required double total,
    required double contractQuantity,
    required String unit,
  }) {
    final quantity = contractQuantity > 0 ? contractQuantity : 1.0;

    switch (schema.kind) {
      case CostLineKind.rawMaterial:
        return <String, dynamic>{
          'materialName': 'تكلفة مواد أولية محفوظة مسبقًا',
          'unit': unit.isEmpty ? 'وحدة' : unit,
          'unitPrice': total / quantity,
          'quantity': quantity,
          CostLineSchema.costKey: total,
          CostLineSchema.manualKey: true,
          CostLineSchema.legacyKey: true,
        };
      case CostLineKind.nonRawMaterial:
        return <String, dynamic>{
          'materialName': 'مواد غير أولية محفوظة مسبقًا',
          'unit': unit.isEmpty ? 'لتر' : unit,
          'unitPrice': total / quantity,
          'quantity': quantity,
          CostLineSchema.costKey: total,
          CostLineSchema.manualKey: true,
          CostLineSchema.legacyKey: true,
        };
      case CostLineKind.labor:
        return <String, dynamic>{
          'job': 'عمالة محفوظة مسبقًا',
          'wageBasis': 'يومي',
          'count': 1,
          'wage': total / quantity,
          'duration': quantity,
          CostLineSchema.costKey: total,
          CostLineSchema.manualKey: true,
          CostLineSchema.legacyKey: true,
        };
      case CostLineKind.driversSupervisors:
        return <String, dynamic>{
          'job': 'سائق / مشرف محفوظ مسبقًا',
          'wageBasis': 'يومي',
          'count': 1,
          'wage': total / quantity,
          'duration': quantity,
          CostLineSchema.costKey: total,
          CostLineSchema.manualKey: true,
          CostLineSchema.legacyKey: true,
        };
      case CostLineKind.equipment:
        return <String, dynamic>{
          'equipmentType': 'معدة محفوظة مسبقًا',
          'count': 1,
          'unit': unit.isEmpty ? 'ساعة' : unit,
          'unitPrice': total / quantity,
          'quantity': quantity,
          CostLineSchema.costKey: total,
          CostLineSchema.manualKey: true,
          CostLineSchema.legacyKey: true,
        };
      case CostLineKind.otherExpense:
        return <String, dynamic>{
          'expenseName': 'مصروفات أخرى محفوظة مسبقًا',
          'unit': unit.isEmpty ? 'مقطوعية' : unit,
          'unitPrice': total / quantity,
          'quantity': quantity,
          CostLineSchema.costKey: total,
          CostLineSchema.manualKey: true,
          CostLineSchema.legacyKey: true,
        };
    }
  }
}

// ============================================================
// فرق سطر بسطر بين حزمتي أسطر (مخطط / فعلي)
// ============================================================

/// صف واحد في جدول المقارنة.
class CostDiffRow {
  const CostDiffRow({
    required this.kind,
    required this.index,
    required this.label,
    required this.planned,
    required this.actual,
    this.isSummary = false,
  });

  final CostLineKind kind;

  /// رقم السطر في قسمه، أو -1 لسطر ملخّص القسم.
  final int index;

  final String label;
  final double planned;
  final double actual;
  final bool isSummary;

  bool get isCategorySummary => isSummary;

  /// موجب = تجاوز المخطط، سالب = أقل منه.
  double get delta => actual - planned;

  bool get hasDelta => delta.abs() > 0.0001;

  bool get overBudget => hasDelta && delta > 0;

  /// سطر لم يُدخل في المخطط لكنه سُجّل فعليًا.
  bool get onlyActual => planned <= 0 && actual > 0;

  /// سطر مخطط لم يسجل المشرف شيئًا له.
  bool get notConsumed => actual <= 0 && planned > 0;

  String get note {
    if (onlyActual) return 'غير مخطط';
    if (notConsumed) return 'لم يُستهلك';
    if (overBudget) return 'تجاوز';
    if (hasDelta) return 'أقل من المخطط';

    return 'مطابق';
  }
}

/// نتيجة مقارنة حزمتي أسطر.
class CostLinesDiff {
  const CostLinesDiff({
    required this.rows,
    required this.plannedTotal,
    required this.actualTotal,
    required this.plannedByKind,
    required this.actualByKind,
  });

  final List<CostDiffRow> rows;

  final double plannedTotal;
  final double actualTotal;

  final Map<CostLineKind, double> plannedByKind;
  final Map<CostLineKind, double> actualByKind;

  bool get hasAny => rows.isNotEmpty;

  double get delta => actualTotal - plannedTotal;

  bool get hasDifference => delta.abs() > 0.0001;

  /// الفعلي تجاوز الإجمالي المخطط.
  bool get overBudget => delta > 0.0001;

  /// مقدار الزيادة فقط (لتفادي إطفاء النقصان للزيادة).
  double get overrun {
    double sum = 0;

    for (final row in rows) {
      if (row.isCategorySummary) continue;
      if (row.delta > 0) sum += row.delta;
    }

    return sum;
  }

  /// نسبة الاستهلاك من المخطط (0..1 وما فوق عند التجاوز).
  double get ratio =>
      plannedTotal > 0 ? actualTotal / plannedTotal : (actualTotal > 0 ? 1 : 0);

  List<CostDiffRow> linesOf(CostLineKind kind) {
    return rows
        .where((r) => r.kind == kind && !r.isCategorySummary)
        .toList();
  }

  /// نص مختصر للعناوين: «الفعلي أقل بـ ...» ونحوها.
  String summaryLabel() {
    if (!hasAny) return 'لا توجد أسطر للمقارنة';

    if (!hasDifference) {
      return actualTotal > 0
          ? 'مطابق للمخطط'
          : 'لم تُسجّل تكلفة فعلية بعد';
    }

    final text = ProjectCosts.formatMoney(delta.abs());

    return delta > 0 ? 'تجاوز المخطط بمقدار $text' : 'أقل من المخطط بمقدار $text';
  }
}

// ============================================================
// بناء سطر تكلفة جديد + مطابقة أسماء الأسطر
// ============================================================

/// يبني سطر تكلفة لقسم معيّن: الاسم والسعر وبلا كميات.
Map<String, dynamic> buildCostLine({
  required CostLineKind kind,
  required String label,
  required double price,
  bool picked = false,
}) {
  final map = <String, dynamic>{
    CostLineSchema.excludedKey: false,
    if (picked) CostLineSchema.pickedKey: true,
  };

  switch (kind) {
    case CostLineKind.rawMaterial:
    case CostLineKind.nonRawMaterial:
      map.addAll(<String, dynamic>{
        'materialName': label,
        'unit': MaterialUnits.forName(label).first,
        'unitPrice': price,
        'quantity': 0,
      });
      break;
    case CostLineKind.labor:
    case CostLineKind.driversSupervisors:
      map.addAll(<String, dynamic>{
        'job': label,
        'wageBasis': 'للوحدة',
        'count': 1,
        'wage': price,
        'duration': 0,
      });
      break;
    case CostLineKind.equipment:
      map.addAll(<String, dynamic>{
        'equipmentType': label,
        'count': 1,
        'unit': 'ساعة',
        'unitPrice': price,
        'quantity': 0,
      });
      break;
    case CostLineKind.otherExpense:
      map.addAll(<String, dynamic>{
        'expenseName': label,
        'unit': 'مقطوعية',
        'unitPrice': price,
        'quantity': 0,
      });
      break;
  }

  return map;
}

/// اسم السطر بعد التوحيد: بلا تشكيل، وهمزات موحّدة، وبلا «ال» التعريف.
String normalizedLineName(String value) {
  var text = value.toLowerCase();

  const diacritics = <String>[
    '\u064B',
    '\u064C',
    '\u064D',
    '\u064E',
    '\u064F',
    '\u0650',
    '\u0651',
    '\u0652',
    '\u0653',
    '\u0654',
    '\u0655',
    '\u0640',
  ];

  for (final mark in diacritics) {
    text = text.replaceAll(mark, '');
  }

  text = text
      .replaceAll(RegExp('[أإآٱ]'), 'ا')
      .replaceAll('ى', 'ي')
      .replaceAll('ة', 'ه')
      .replaceAll('ؤ', 'و')
      .replaceAll('ئ', 'ي')
      .trim();

  // «الإسمنت» و«أسمنت» اسم واحد.
  if (text.startsWith('ال') && text.length > 3) {
    text = text.substring(2);
  }

  return text;
}

/// مطابقة اسمي سطر: توحيد الحروف ثم التساوي أو البدء بنفس الكلمة.
bool sameLineName(String a, String b) {
  final left = normalizedLineName(a);
  final right = normalizedLineName(b);

  if (left.isEmpty || right.isEmpty) return false;
  if (left == right) return true;

  return left.startsWith(right) || right.startsWith(left);
}
