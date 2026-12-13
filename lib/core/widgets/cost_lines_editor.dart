import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../utils/cost_lines.dart';
import '../utils/costs.dart';
import 'app_widgets.dart';

// ============================================================
// خيار من بيانات النظام (المواد أو حصر المعدات)
// ============================================================

class CostPickerOption {
  const CostPickerOption({required this.id, required this.label});

  final String id;
  final String label;
}

// ============================================================
// حالة سطر واحد
// ============================================================

class _CostLineRow {
  _CostLineRow({
    required CostLineSchema schema,
    Map<String, dynamic>? data,
  })  : controllers = <String, TextEditingController>{
          for (final field in schema.fields)
            field.key: TextEditingController(
              text: _initialText(schema, field, data),
            ),
        },
        costController = TextEditingController(
          text: _costText(data),
        ),
        manual = data?[CostLineSchema.manualKey] == true,
        legacy = data?[CostLineSchema.legacyKey] == true,
        excluded = data?[CostLineSchema.excludedKey] == true,
        picked = data?[CostLineSchema.pickedKey] == true,
        pickedWasSet = data?.containsKey(CostLineSchema.pickedKey) == true,
        id = data == null ? null : _idOf(schema, data);

  final Map<String, TextEditingController> controllers;
  final TextEditingController costController;

  bool manual;
  bool legacy;

  /// سطر أضافه المستخدم من جدول التحليل (يظهر في الجداول).
  bool picked;
  bool pickedWasSet;

  /// سطر مستبعد: يختفي إدخاله ولا يدخل في الإجمالي، دون أن يمسح
  /// المستخدم ما كتبه بنفسه.
  bool excluded;

  String? id;

  static String _costText(Map<String, dynamic>? data) {
    final cost = data?[CostLineSchema.costKey];

    if (cost == null) return '';

    final number = ProjectCosts.nonNegative(cost);

    return number > 0 ? ProjectCosts.toEditText(number) : '';
  }

  static String? _idOf(CostLineSchema schema, Map<String, dynamic> data) {
    final key = schema.pickerIdKey;
    if (key == null) return null;

    final value = data[key];
    if (value == null) return null;

    final text = value.toString().trim();
    return text.isEmpty ? null : text;
  }

  static String _initialText(
    CostLineSchema schema,
    CostLineField field,
    Map<String, dynamic>? data,
  ) {
    final raw = data?[field.key];

    if (raw != null) {
      if (field.isNumber) {
        final number = ProjectCosts.nonNegative(raw);
        return number > 0 ? ProjectCosts.toEditText(number) : '';
      }

      return raw.toString().trim();
    }

    return field.defaultValue ?? '';
  }

  VoidCallback? _costListener;

  void attach(void Function() onChange) {
    for (final controller in controllers.values) {
      controller.addListener(onChange);
    }

    _costListener = () {
      manual = true;
      onChange();
    };
    costController.addListener(_costListener!);
  }

  void detach(void Function() onChange) {
    for (final controller in controllers.values) {
      controller.removeListener(onChange);
    }

    if (_costListener != null) costController.removeListener(_costListener!);
    _costListener = null;
  }

  void dispose() {
    for (final controller in controllers.values) {
      controller.dispose();
    }

    costController.dispose();
  }

  double computed(CostLineSchema schema) =>
      schema.computedCost(toMap(schema));

  bool get hasInput {
    if (controllers.values
        .any((c) => c.text.trim().isNotEmpty)) {
      return true;
    }

    return costController.text.trim().isNotEmpty;
  }

  Map<String, dynamic> toMap(CostLineSchema schema) {
    final map = <String, dynamic>{};

    for (final field in schema.fields) {
      final text = excluded ? '' : controllers[field.key]!.text.trim();

      if (field.isNumber) {
        map[field.key] = ProjectCosts.parseNumber(text);
      } else {
        map[field.key] = text;
      }
    }

    map[CostLineSchema.excludedKey] = excluded;

    if (picked || pickedWasSet) map[CostLineSchema.pickedKey] = picked;

    // السطر المستبعد لا يحمل تكلفة.
    if (excluded) {
      map[CostLineSchema.costKey] = 0.0;
      map[CostLineSchema.manualKey] = false;
      return map;
    }

    final typed = ProjectCosts.parseOptional(
      costController.text.trim(),
    );

    final auto = schema.computedCost(map);

    final isManual = manual &&
        typed != null &&
        (typed - auto).abs() >= 0.01;

    map[CostLineSchema.costKey] =
        isManual ? ProjectCosts.nonNegative(typed) : auto;
    map[CostLineSchema.manualKey] = isManual;

    if (legacy) map[CostLineSchema.legacyKey] = true;

    final idKey = schema.pickerIdKey;

    if (idKey != null) map[idKey] = id;

    return map;
  }

  /// يحدّث خانة التكلفة من المحسوب ما لم يثبّتها المستخدم يدويًا.
  void syncCost(CostLineSchema schema) {
    final auto = computed(schema);
    if (manual) return;

    final wanted = ProjectCosts.toEditText(auto);

    if (costController.text != wanted) {
      if (_costListener != null) costController.removeListener(_costListener!);
      costController.value = TextEditingValue(
        text: wanted,
        selection: TextSelection.collapsed(offset: wanted.length),
      );
      if (_costListener != null) costController.addListener(_costListener!);
    }
  }
}

// ============================================================
// متحكم المحرر: يملك الأسطر ويطلع المنادى عليها عند التغيير
// ============================================================

class CostLinesEditorController extends ChangeNotifier {
  CostLinesEditorController(this.schema);

  final CostLineSchema schema;

  final List<_CostLineRow> _rows = <_CostLineRow>[];

  List<Map<String, dynamic>> get lines =>
      _rows.map((row) => row.toMap(schema)).toList();

  double get total {
    double sum = 0;

    for (final line in lines) {
      if (line[CostLineSchema.excludedKey] == true) continue;
      sum += schema.costOf(line);
    }

    return sum;
  }

  int get count => _rows.length;

  bool get hasInput => _rows.any((row) => row.hasInput);

  List<String> validate() =>
      CostLines(<CostLineKind, List<Map<String, dynamic>>>{
        schema.kind: lines,
      }).validate();

  void addRow([Map<String, dynamic>? data]) {
    final row = _CostLineRow(schema: schema, data: data);

    row.syncCost(schema);
    _rows.add(row);

    if (_attached) row.attach(_onChange);

    notifyListeners();
  }

  void removeAt(int index) {
    if (index < 0 || index >= _rows.length) return;

    final row = _rows.removeAt(index);

    if (_attached) {
      row.detach(_onChange);
    }

    row.dispose();
    notifyListeners();
  }

  void duplicate(int index) {
    if (index < 0 || index >= _rows.length) return;

    _rows.insert(index + 1, _CostLineRow(
      schema: schema,
      data: _rows[index].toMap(schema),
    ));

    if (_attached) _rows[index + 1].attach(_onChange);

    notifyListeners();
  }

  /// يستبدل الأسطر الحالية بأخرى محفوظة (عند تحميل البند).
  void applyLines(Iterable<Map<String, dynamic>>? data) {
    _clearRows();

    for (final line in data ?? const <Map<String, dynamic>>[]) {
      _rows.add(_CostLineRow(
        schema: schema,
        data: Map<String, dynamic>.from(line),
      ));
    }

    if (_attached) {
      for (final row in _rows) {
        row.attach(_onChange);
      }
    }

    notifyListeners();
  }

  // ==========================================================
  // وصول الواجهة إلى خانات السطر
  // ==========================================================

  _CostLineRow? _row(int index) {
    if (index < 0 || index >= _rows.length) return null;
    return _rows[index];
  }

  String textOf(int index, String key) =>
      _row(index)?.controllers[key]?.text.trim() ?? '';

  void setText(int index, String key, String value) {
    final row = _row(index);
    if (row == null) return;

    row.controllers[key]?.text = value;
    if ((schema.kind == CostLineKind.rawMaterial ||
            schema.kind == CostLineKind.nonRawMaterial) &&
        key == 'materialName') {
      row.controllers['unit']?.text = MaterialUnits.forName(value).first;
    }
    _onChange();
  }

  TextEditingController numberController(int index, String key) =>
      _row(index)!.controllers[key]!;

  TextEditingController textController(int index, String key) =>
      _row(index)!.controllers[key]!;

  TextEditingController costControllerOf(int index) =>
      _row(index)!.costController;

  // ==========================================================
  // جداول الاختيار: مطابقة أسماء الجدول بالأسطر المحفوظة
  // ==========================================================

  /// فهرس السطر المطابق لاسم في جدول التحليل، أو -1.
  ///
  /// نفضّل التساوي التام أولًا، ثم المطابقة المرنة، حتى لا يُطابق
  /// «أسمنت» سطر «خالطة أسمنتية» عند وجودهما معًا.
  int indexOfLabel(String label) {
    final titleKey = schema.titleKey;
    final wanted = normalizedLineName(label);

    for (var i = 0; i < _rows.length; i++) {
      if (normalizedLineName(textOf(i, titleKey)) == wanted) return i;
    }

    for (var i = 0; i < _rows.length; i++) {
      if (sameLineName(textOf(i, titleKey), label)) return i;
    }

    return -1;
  }

  bool hasLabel(String label) => indexOfLabel(label) >= 0;

  /// يضمن وجود سطر باسم من الجدول: يُضاف بالسعر إن لم يكن، ويُعاد فهرسه.
  int ensureLabel(String label, double price) {
    final existing = indexOfLabel(label);

    if (existing >= 0) return existing;

    addRow(buildCostLine(kind: schema.kind, label: label, price: price));

    return _rows.length - 1;
  }

  /// مفاتيح الكميات في القسم (التي منها تُحسب التكلفة).
  static List<String> quantityKeysOf(CostLineKind kind) =>
      CostLineSchema.of(kind).quantityKeys;

  bool hasQuantity(int index) {
    if (index < 0 || index >= _rows.length) return false;

    for (final key in quantityKeysOf(schema.kind)) {
      if (ProjectCosts.parseNumber(textOf(index, key)) > 0) return true;
    }

    return false;
  }

  /// تصفير كميات السطر مع بقاء الاسم والسعر (إلغاء ✓ في الجدول).
  void zeroQuantities(int index) {
    final row = _row(index);
    if (row == null) return;

    for (final key in quantityKeysOf(schema.kind)) {
      row.controllers[key]?.text = '0';
    }

    _onChange();
  }

  /// تعليم سطر في الجدول: يضمن وجوده ويضع كمية ابتدائية ١.
  int selectLabel(String label, double price) {
    final index = ensureLabel(label, price);

    _rows[index].picked = true;

    for (final key in quantityKeysOf(schema.kind)) {
      if (ProjectCosts.parseNumber(textOf(index, key)) <= 0) {
        setText(index, key, '1');
      }
    }

    return index;
  }

  /// إلغاء تعليم سطر: يبقى السطر ويُصفَّر (لا يُحذف).
  void deselectLabel(String label) {
    final index = indexOfLabel(label);
    if (index < 0) return;

    zeroQuantities(index);
  }

  String? idOf(int index) => _row(index)?.id;

  bool isManual(int index) => _row(index)?.manual ?? false;

  /// هل السطر مستبعد (إدخاله مخفي ولا يدخل في الإجمالي)؟
  bool isExcluded(int index) => _row(index)?.excluded ?? false;

  /// استبعاد/إرجاع السطر: يخفي الإدخال بدل أن يمسحه المستخدم.
  void toggleExcluded(int index) {
    final row = _row(index);
    if (row == null) return;

    row.excluded = !row.excluded;

    if (!row.excluded) row.syncCost(schema);

    _onChange();
  }

  bool isLegacy(int index) => _row(index)?.legacy ?? false;

  /// هل السطر أضافه المستخدم بنفسه (ظاهر في الجداول)؟
  bool isPicked(int index) => _row(index)?.picked ?? false;

  void markPicked(int index, bool value) {
    final row = _row(index);
    if (row == null) return;

    row.picked = value;
    row.pickedWasSet = true;
    notifyListeners();
  }

  /// تثبيت التكلفة المكتوبة يدويًا أو إعادة حسابها تلقائيًا.
  void toggleManual(int index) {
    final row = _row(index);
    if (row == null) return;

    if (row.manual) {
      row.manual = false;
      row.syncCost(schema);
    } else {
      final typed = ProjectCosts.parseOptional(
        row.costController.text.trim(),
      );

      if (typed == null) {
        row.costController.text =
            ProjectCosts.toEditText(row.computed(schema));
      }

      row.manual = true;
    }

    notifyListeners();
  }

  /// اختيار مادة/معدة من بيانات النظام: يعبّئ الاسم ويحفظ المعرّف.
  void pickOption(
    int index, {
    required String? id,
    required String? nameKey,
    required String name,
  }) {
    final row = _row(index);
    if (row == null) return;

    row.id = id;

    if (nameKey != null) {
      setText(index, nameKey, name);
    }

    _onChange();
  }

  void _clearRows() {
    for (final row in _rows) {
      if (_attached) row.detach(_onChange);
      row.dispose();
    }

    _rows.clear();
  }

  bool _attached = false;
  bool _syncing = false;

  void _onChange() {
    if (_syncing) return;

    _syncing = true;

    for (final row in _rows) {
      row.syncCost(schema);
    }

    _syncing = false;

    notifyListeners();
  }

  void attachRows() {
    _attached = true;

    for (final row in _rows) {
      row.attach(_onChange);
    }
  }

  void detachRows() {
    _attached = false;

    for (final row in _rows) {
      row.detach(_onChange);
    }
  }

  @override
  void dispose() {
    _clearRows();
    super.dispose();
  }
}

// ============================================================
// بطاقة محرر أسطر قسم تكلفة
// ============================================================

class CostLinesEditor extends StatefulWidget {
  const CostLinesEditor({
    super.key,
    required this.schema,
    required this.controller,
    this.options = const <CostPickerOption>[],
    this.accent,
    this.onChanged,
    this.trailingNote,
    this.hiddenKeys = const <String>{},
    this.readOnlyKeys = const <String>{},
  });

  final CostLineSchema schema;

  /// حقول تُخفى من الإدخال مع بقاء قيمها محفوظة عند الحفظ.
  /// تُستخدم لإخفاء الأسعار عن المشرف؛ السعر يحدّده مدير التكلفة والإنتاج فقط.
  final Set<String> hiddenKeys;

  /// حقول تظهر للقراءة فقط: قيمتها منقولة من التكلفة والإنتاج ولا تُعدَّل هنا.
  final Set<String> readOnlyKeys;
  final CostLinesEditorController controller;
  final List<CostPickerOption> options;
  final Color? accent;
  final VoidCallback? onChanged;

  /// سطر إرشادي داخل البطاقة (مثل تلميح الكمية المحسوب عليها).
  final String? trailingNote;

  @override
  State<CostLinesEditor> createState() => _CostLinesEditorState();
}

class _CostLinesEditorState extends State<CostLinesEditor> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_rebuilt);
    widget.controller.attachRows();
  }

  @override
  void didUpdateWidget(CostLinesEditor oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_rebuilt);
      oldWidget.controller.detachRows();

      widget.controller.addListener(_rebuilt);
      widget.controller.attachRows();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_rebuilt);
    widget.controller.detachRows();
    super.dispose();
  }

  void _rebuilt() {
    if (!mounted) return;

    setState(() {});
    widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final schema = widget.schema;
    final accent = widget.accent ?? AppColors.primary;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSectionTitle(
            title: schema.title,
            subtitle: schema.note.isEmpty ? null : schema.note,
            icon: schema.icon,
          ),
          AppSpacing.verticalSm,

          if (controller.count == 0)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Text(
                'لا توجد بنود في هذا القسم بعد. '
                'اضغط «إضافة سطر» لإدخال بند واحد لكل مادة أو مهنة أو معدة.',
                style: AppTextStyles.bodySecondary,
              ),
            )
          else
            for (var i = 0; i < controller.count; i++) ...[
              _buildRow(context, controller, schema, i, accent),
              AppSpacing.verticalSm,
            ],

          AppSpacing.verticalSm,

          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => controller.addRow(),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('إضافة سطر'),
            ),
          ),

          AppSpacing.verticalMd,

          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: accent.withValues(alpha: 0.25)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'إجمالي ${_shortName(schema.kind)}',
                    style: AppTextStyles.body.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  ProjectCosts.formatMoney(controller.total),
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.bold,
                    color: accent,
                  ),
                ),
              ],
            ),
          ),

          if (widget.trailingNote != null) ...[
            AppSpacing.verticalXs,
            Text(
              widget.trailingNote!,
              style: AppTextStyles.small,
            ),
          ],
        ],
      ),
    );
  }

  static String _shortName(CostLineKind kind) {
    switch (kind) {
      case CostLineKind.rawMaterial:
        return 'المواد الأولية';
      case CostLineKind.nonRawMaterial:
        return 'المواد غير الأولية';
      case CostLineKind.equipment:
        return 'المعدات';
      case CostLineKind.labor:
        return 'أجور العمالة';
      case CostLineKind.driversSupervisors:
        return 'السائقين والمشرفين';
      case CostLineKind.otherExpense:
        return 'مصروفات أخرى';
    }
  }

  Widget _buildRow(
    BuildContext context,
    CostLinesEditorController controller,
    CostLineSchema schema,
    int index,
    Color accent,
  ) {
    final rows = _fieldRowsFor(_visibleFields(schema));

    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accent.withValues(alpha: 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(schema.icon, size: 18, color: accent),
              const SizedBox(width: 6),
              Text(
                '${schema.rowTitle} ${index + 1}',
                style: AppTextStyles.body.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              if (controller.isExcluded(index))
                _chip('مستبعد', AppColors.danger),
              if (controller.isLegacy(index))
                _chip('إدخال قديم', AppColors.info),
              if (controller.isManual(index))
                _chip('يدوي', AppColors.warning),
              // استبعاد السطر: عند التأشير يختفي الإدخال ولا يدخل في
              // الإجمالي، بدل أن يمسح المستخدم ما كتبه بيده.
              Checkbox(
                visualDensity: VisualDensity.compact,
                materialTapTargetSize:
                    MaterialTapTargetSize.shrinkWrap,
                value: controller.isExcluded(index),
                onChanged: (_) => controller.toggleExcluded(index),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'تكرار السطر',
                onPressed: () => controller.duplicate(index),
                icon: const Icon(Icons.copy_all_outlined, size: 18),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'حذف السطر',
                onPressed: () => controller.removeAt(index),
                icon: const Icon(
                  Icons.delete_outline,
                  size: 18,
                  color: AppColors.danger,
                ),
              ),
            ],
          ),

          if (controller.isExcluded(index)) ...[
            const SizedBox(height: 4),
            Text(
              'السطر مستبعد: لا يظهر إدخاله ولا يدخل في إجمالي القسم. '
              'أزل التأشير لإرجاعه كما كان (البيانات لم تُمحَ).',
              style: AppTextStyles.small.copyWith(
                color: AppColors.danger,
              ),
            ),
          ] else ...[
          if (widget.options.isNotEmpty && schema.pickerIdKey != null) ...[
            const SizedBox(height: 4),
            _buildPicker(controller, schema, index),
          ],

          const SizedBox(height: 6),

          for (final row in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final field in row) ...[
                    Expanded(
                      flex: field.flex,
                      child: _buildField(
                        controller,
                        schema,
                        index,
                        field,
                      ),
                    ),
                    if (field != row.last) AppSpacing.horizontalMd,
                  ],
                ],
              ),
            ),

          _buildCostField(controller, schema, index, accent),
          ],
        ],
      ),
    );
  }

  /// الحقول الظاهرة: نستثني الأسعار المخفية، والقيم تبقى في المتحكم.
  List<CostLineField> _visibleFields(CostLineSchema schema) => [
        for (final field in schema.fields)
          if (!widget.hiddenKeys.contains(field.key)) field,
      ];

  /// تقسيم الحقول إلى صفوف حتى لا تتزاحم على الشاشة.
  static List<List<CostLineField>> _fieldRowsFor(
    List<CostLineField> fields,
  ) {
    final rows = <List<CostLineField>>[];
    var current = <CostLineField>[];
    var flex = 0;

    for (final field in fields) {
      if (flex + field.flex > 4 && current.isNotEmpty) {
        rows.add(current);
        current = <CostLineField>[];
        flex = 0;
      }

      current.add(field);
      flex += field.flex;
    }

    if (current.isNotEmpty) rows.add(current);

    return rows;
  }

  Widget _buildField(
    CostLinesEditorController controller,
    CostLineSchema schema,
    int index,
    CostLineField field,
  ) {
    final locked = widget.readOnlyKeys.contains(field.key);

    if (field.kind == CostFieldKind.choice) {
      final current = controller.textOf(index, field.key);
      final isMat = schema.kind == CostLineKind.rawMaterial ||
          schema.kind == CostLineKind.nonRawMaterial;
      final suggested = isMat && field.key == 'unit'
          ? MaterialUnits.forName(controller.textOf(index, 'materialName'))
          : field.choices;
      // نعرض الوحدة القديمة كما هي دون تحويل كمياتها ضمنيًا.
      final choices = <String>{...suggested, if (current.isNotEmpty) current}.toList();
      return AppDropdown<String>(
        label: field.label,
        value: current.isEmpty ? null : current,
        items: [
          for (final choice in choices)
            DropdownMenuItem<String>(
              value: choice,
              child: Text(choice),
            ),
        ],
        onChanged: (value) =>
            controller.setText(index, field.key, value ?? ''),
      );
    }

    if (field.isNumber) {
      return AppNumberField(
        controller: controller.numberController(index, field.key),
        label: field.label,
        hint: field.hint ?? '0',
        suffixText: field.suffix,
        // سعر منقول من مدير التكلفة والإنتاج: يُقرأ ولا يُعدَّل، ويُحفظ كما هو.
        readOnly: locked,
        prefixIcon: locked ? Icons.lock_outline : null,
        onChanged: (_) {},
      );
    }

    return AppTextField(
      controller: controller.textController(index, field.key),
      label: field.label,
      hint: field.hint,
      readOnly: locked,
      onChanged: (value) {
        if ((schema.kind == CostLineKind.rawMaterial ||
                schema.kind == CostLineKind.nonRawMaterial) &&
            field.key == 'materialName') {
          controller.setText(index, 'unit', MaterialUnits.forName(value).first);
        }
      },
    );
  }

  Widget _buildCostField(
    CostLinesEditorController controller,
    CostLineSchema schema,
    int index,
    Color accent,
  ) {

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          flex: 3,
          child: AppNumberField(
            controller: controller.costControllerOf(index),
            label: 'التكلفة (محسوبة تلقائيًا)',
            hint: 'يمكنك تثبيتها يدويًا',
            suffixText: ProjectCosts.currency,
            onChanged: (_) {},
          ),
        ),
        AppSpacing.horizontalSm,
        Expanded(
          child: Text(
            controller.isManual(index) ? 'مثبّتة' : 'تلقائية',
            textAlign: TextAlign.center,
            style: AppTextStyles.small.copyWith(
              color: controller.isManual(index)
                  ? AppColors.warning
                  : AppColors.textSecondary,
            ),
          ),
        ),
        AppSpacing.horizontalSm,
        Expanded(
          child: TextButton.icon(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              visualDensity: VisualDensity.compact,
            ),
            onPressed: () => controller.toggleManual(index),
            icon: Icon(
              controller.isManual(index)
                  ? Icons.autorenew
                  : Icons.push_pin_outlined,
              size: 16,
            ),
            label: Text(
              controller.isManual(index)
                  ? 'إلغاء'
                  : 'تثبيت يدوي',
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPicker(
    CostLinesEditorController controller,
    CostLineSchema schema,
    int index,
  ) {
    final selected = controller.idOf(index);

    return AppDropdown<String>(
      label: schema.pickerLabel!,
      value: selected != null &&
              widget.options.any((o) => o.id == selected)
          ? selected
          : null,
      hint: 'بدون اختيار (إدخال يدوي)',
      items: [
        for (final option in widget.options)
          DropdownMenuItem<String>(
            value: option.id,
            child: Text(
              option.label,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: (value) {
        if (value == null) return;

        final option = widget.options.firstWhere((o) => o.id == value);

        controller.pickOption(
          index,
          id: option.id,
          nameKey: schema.pickerNameKey,
          name: option.label,
        );
      },
    );
  }

  static Widget _chip(String label, Color color) {
    return Container(
      margin: const EdgeInsets.only(left: 6),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: AppTextStyles.small.copyWith(color: color),
      ),
    );
  }
}

// ============================================================
// بطاقة مقارنة سطر بسطر: المخطط مقابل الفعلي
// ============================================================

class CostLinesComparison extends StatelessWidget {
  const CostLinesComparison({
    super.key,
    required this.planned,
    required this.actual,
    this.title = 'مقارنة الأسطر: المخطط مقابل المسجّل فعليًا',
    this.plannedLabel = 'المخطط',
    this.actualLabel = 'الفعلي',
    this.equipmentTaxRate = 0,
    this.accent,
    this.hideEmptyRows = false,
    this.framed = true,
  });

  final CostLines planned;
  final CostLines actual;

  final String title;
  final String plannedLabel;
  final String actualLabel;

  /// ضريبة المعدات التي تدخل ضمن المخطط فقط.
  final double equipmentTaxRate;

  final Color? accent;

  /// يُخفي الأسطر التي لا قيمة لها في المخطط ولا في الفعلي، مع أقسامها
  /// الفارغة، فلا يبقى في الجدول إلا ما يستحق القراءة.
  final bool hideEmptyRows;

  /// يعرض البطاقة بهيكلها الكامل (شريط لوني وعنوان). عند false يُعرض
  /// المحتوى فقط ليُدمج داخل لوحة قابلة للطي عنوانها خارج البطاقة.
  final bool framed;

  @override
  Widget build(BuildContext context) {
    final diff = planned.diff(
      actual,
      equipmentTaxRate: equipmentTaxRate,
    );

    if (!diff.hasAny) {
      return const SizedBox.shrink();
    }

    final rows = hideEmptyRows ? _valuedRows(diff) : diff.rows;

    if (rows.isEmpty) {
      return const SizedBox.shrink();
    }

    final tone = accent ?? AppColors.primary;

    final Widget content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (framed) ...[
          AppSectionTitle(
            title: title,
            subtitle: diff.summaryLabel(),
            icon: Icons.compare_arrows,
          ),
          AppSpacing.verticalSm,
        ],
        _summary(diff, tone),
        AppSpacing.verticalMd,
        Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 980),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final compact = constraints.maxWidth < 640;

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!compact) _headRow(),
                    for (final row in rows)
                      compact ? _compactRow(row) : _wideRow(row),
                    if (compact) _compactTotal(diff, tone) else _totalRow(diff, tone),
                  ],
                );
              },
            ),
          ),
        ),
        AppSpacing.verticalSm,
        Text(
          'الفروق على مستوى السطر تقريبية: كل سطر يُقارن بالسطر '
          'الذي بنفس ترتيبه لدى الطرف الآخر داخل القسم، '
          'والاعتبار الأول لمجموع القسم.',
          style: AppTextStyles.small.copyWith(
            color: AppColors.textLight,
            height: 1.4,
          ),
        ),
      ],
    );

    if (!framed) return content;

    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // شريط لوني أعلى البطاقة يميّز المقارنة.
          Container(
            height: 4,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: AlignmentDirectional.centerStart,
                end: AlignmentDirectional.centerEnd,
                colors: <Color>[tone, tone.withValues(alpha: 0.35)],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: content,
          ),
        ],
      ),
    );
  }

  /// الأسطر التي لها قيمة في المخطط أو في الفعلي، مع ملخّص أقسامها فقط.
  ///
  /// الترتيب يبقى كما هو حتى يظل كل سطر مقترنًا بنظيره في الطرف الآخر،
  /// ثم تُحذف الصفوف التي لا قيمة لها في كلا الطرفين.
  List<CostDiffRow> _valuedRows(CostLinesDiff diff) {
    final result = <CostDiffRow>[];

    for (var i = 0; i < diff.rows.length; i++) {
      final row = diff.rows[i];
      if (!row.isCategorySummary) continue;

      final lines = <CostDiffRow>[];

      for (var j = i + 1; j < diff.rows.length; j++) {
        final line = diff.rows[j];
        if (line.isCategorySummary) break;
        if (line.planned > 0 || line.actual > 0) lines.add(line);
      }

      if (lines.isEmpty) continue;

      result.add(row);
      result.addAll(lines);
    }

    return result;
  }

  // ============================================================
  // ملخص الأرقام الثلاثة أعلى الجدول
  // ============================================================

  Widget _summary(CostLinesDiff diff, Color tone) {
    final Color deltaColor = diff.overBudget
        ? AppColors.danger
        : (diff.hasDifference ? AppColors.success : tone);

    return LayoutBuilder(
      builder: (context, constraints) {
        final bool narrow = constraints.maxWidth < 480;

        final List<Widget> tiles = <Widget>[
          _summaryTile(
            label: plannedLabel,
            value: ProjectCosts.formatMoney(diff.plannedTotal),
            icon: Icons.flag_outlined,
            color: tone,
            narrow: narrow,
          ),
          _summaryTile(
            label: actualLabel,
            value: ProjectCosts.formatMoney(diff.actualTotal),
            icon: Icons.fact_check_outlined,
            color: tone,
            narrow: narrow,
          ),
          _summaryTile(
            label: 'الفرق',
            value: _signed(diff.delta),
            icon: diff.overBudget
                ? Icons.trending_up
                : Icons.trending_down,
            color: deltaColor,
            narrow: narrow,
          ),
        ];

        if (narrow) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < tiles.length; i++) ...[
                if (i > 0) const SizedBox(height: 8),
                tiles[i],
              ],
            ],
          );
        }

        return Row(
          children: [
            for (var i = 0; i < tiles.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(child: tiles[i]),
            ],
          ],
        );
      },
    );
  }

  Widget _summaryTile({
    required String label,
    required String value,
    required IconData icon,
    required Color color,
    required bool narrow,
  }) {
    final BoxDecoration decoration = BoxDecoration(
      color: color.withValues(alpha: 0.06),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: color.withValues(alpha: 0.16)),
    );

    final Widget valueText = Text(
      value,
      maxLines: 1,
      softWrap: false,
      style: AppTextStyles.body.copyWith(
        fontWeight: FontWeight.w800,
        color: color,
      ),
    );

    if (narrow) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: decoration,
        child: Row(
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 8),
            Expanded(child: Text(label, style: AppTextStyles.small)),
            const SizedBox(width: 8),
            Flexible(child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerEnd,
              child: valueText,
            )),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: decoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 15, color: color),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  label,
                  style: AppTextStyles.small,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: valueText,
          ),
        ],
      ),
    );
  }

  // ============================================================
  // الجدول على الشاشات المتوسطة والعريضة
  // ============================================================

  Widget _headRow() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Expanded(flex: 5, child: _headCell('البيان')),
          Expanded(flex: 2, child: _headCell(plannedLabel, end: true)),
          Expanded(flex: 2, child: _headCell(actualLabel, end: true)),
          Expanded(flex: 2, child: _headCell('الفرق', end: true)),
        ],
      ),
    );
  }

  Widget _headCell(String text, {bool end = false}) => Text(
        text,
        textAlign: end ? TextAlign.end : TextAlign.start,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppTextStyles.small.copyWith(
          fontWeight: FontWeight.w700,
          color: AppColors.textSecondary,
        ),
      );

  Widget _wideRow(CostDiffRow row) {
    final Color deltaColor = _deltaColor(row);

    if (row.isCategorySummary) {
      final Color color = row.kind.categoryColor;

      return Container(
        margin: const EdgeInsets.only(top: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Expanded(
              flex: 5,
              child: Row(
                children: [
                  Icon(row.kind.categoryIcon, size: 17, color: color),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      row.label,
                      style: AppTextStyles.body.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(flex: 2, child: _money(row.planned, bold: true)),
            Expanded(flex: 2, child: _money(row.actual, bold: true)),
            Expanded(
              flex: 2,
              child: _moneyText(
                _signed(row.delta),
                color: deltaColor,
                bold: true,
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: AppColors.border.withValues(alpha: 0.7)),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 5,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _indexBadge(row.index + 1),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        row.label,
                        style: AppTextStyles.body.copyWith(fontSize: 13),
                      ),
                      if (row.note != 'مطابق') ...[
                        const SizedBox(height: 3),
                        _noteChip(row.note, deltaColor),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(flex: 2, child: _money(row.planned)),
          Expanded(flex: 2, child: _money(row.actual)),
          Expanded(
            flex: 2,
            child: _moneyText(_signed(row.delta), color: deltaColor),
          ),
        ],
      ),
    );
  }

  Widget _totalRow(CostLinesDiff diff, Color tone) {
    final Color deltaColor = diff.overBudget
        ? AppColors.danger
        : (diff.hasDifference ? AppColors.success : tone);

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.centerStart,
          end: AlignmentDirectional.centerEnd,
          colors: <Color>[
            tone.withValues(alpha: 0.14),
            tone.withValues(alpha: 0.05),
          ],
        ),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 5,
            child: Text(
              'الإجمالي',
              style: AppTextStyles.body.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Expanded(flex: 2, child: _money(diff.plannedTotal, bold: true)),
          Expanded(flex: 2, child: _money(diff.actualTotal, bold: true)),
          Expanded(
            flex: 2,
            child: _moneyText(
              _signed(diff.delta),
              color: deltaColor,
              bold: true,
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // العرض المدمج على الهاتف
  // ============================================================

  Widget _compactRow(CostDiffRow row) {
    final Color deltaColor = _deltaColor(row);

    if (row.isCategorySummary) {
      final Color color = row.kind.categoryColor;

      return Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.20)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(row.kind.categoryIcon, size: 18, color: color),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    row.label,
                    style: AppTextStyles.body.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _compactValues(
              row.planned,
              row.actual,
              _signed(row.delta),
              deltaColor,
            ),
          ],
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _indexBadge(row.index + 1),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  row.label,
                  style: AppTextStyles.body.copyWith(fontSize: 13),
                ),
              ),
              if (row.note != 'مطابق') ...[
                const SizedBox(width: 6),
                _noteChip(row.note, deltaColor),
              ],
            ],
          ),
          const SizedBox(height: 8),
          _compactValues(
            row.planned,
            row.actual,
            _signed(row.delta),
            deltaColor,
          ),
        ],
      ),
    );
  }

  Widget _compactTotal(CostLinesDiff diff, Color tone) {
    final Color deltaColor = diff.overBudget
        ? AppColors.danger
        : (diff.hasDifference ? AppColors.success : tone);

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.centerStart,
          end: AlignmentDirectional.centerEnd,
          colors: <Color>[
            tone.withValues(alpha: 0.14),
            tone.withValues(alpha: 0.05),
          ],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tone.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'الإجمالي',
            style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          _compactValues(
            diff.plannedTotal,
            diff.actualTotal,
            _signed(diff.delta),
            deltaColor,
          ),
        ],
      ),
    );
  }

  Widget _compactValues(
    double plannedValue,
    double actualValue,
    String deltaText,
    Color deltaColor,
  ) {
    return Row(
      children: [
        Expanded(
          child: _miniStat(
            plannedLabel,
            ProjectCosts.formatMoney(plannedValue),
            AppColors.textSecondary,
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: _miniStat(
            actualLabel,
            ProjectCosts.formatMoney(actualValue),
            AppColors.textPrimary,
          ),
        ),
        const SizedBox(width: 6),
        Expanded(child: _miniStat('الفرق', deltaText, deltaColor)),
      ],
    );
  }

  Widget _miniStat(String label, String value, Color color) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: AppTextStyles.small.copyWith(fontSize: 10.5),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              value,
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
        ],
      );

  // ============================================================
  // خلايا مشتركة
  // ============================================================

  Color _deltaColor(CostDiffRow row) {
    if (row.overBudget) return AppColors.danger;
    if (row.hasDelta) return AppColors.success;
    return AppColors.textLight;
  }

  Widget _money(double value, {bool bold = false}) => _moneyText(
        ProjectCosts.formatMoney(value),
        bold: bold,
      );

  Widget _moneyText(String text, {Color? color, bool bold = false}) =>
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerEnd,
        child: Text(
          text,
          maxLines: 1,
          softWrap: false,
          style: TextStyle(
            fontSize: 13,
            height: 1.5,
            fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
            color: color ?? AppColors.textSecondary,
          ),
        ),
      );

  Widget _indexBadge(int number) => Container(
        width: 22,
        height: 22,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: AppColors.surfaceSubtle,
          shape: BoxShape.circle,
          border: Border.all(color: AppColors.border),
        ),
        child: Text(
          '$number',
          style: const TextStyle(
            fontSize: 11,
            height: 1.1,
            fontWeight: FontWeight.w700,
            color: AppColors.textSecondary,
          ),
        ),
      );

  Widget _noteChip(String note, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          note,
          style: TextStyle(
            fontSize: 10.5,
            height: 1.4,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      );

  static String _signed(double value) {
    if (value.abs() < 0.0001) return '—';

    final text = ProjectCosts.formatMoney(value.abs());

    return value > 0 ? '+$text' : '-$text';
  }
}
