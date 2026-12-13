import 'package:flutter/material.dart';

import '../constants/unit_analysis_prices.dart' show UnitAnalysisRow;
import '../services/unit_analysis_seed.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../utils/cost_lines.dart';
import '../utils/costs.dart';
import 'app_widgets.dart';
import 'cost_lines_editor.dart';

/// ============================================================
/// جدول اختيار أسطر التكلفة من جدول التحليل
/// ============================================================
///
/// بدل صفوف طويلة فيها كل سطر بحقوله، يعرض كل قسم **جدولًا**:
///   [✓] الاسم | الوحدة | السعر | الكمية/العدد والمدة | التكلفة
///
/// القواعد:
///   • ✓ يعني أن السطر داخل تكاليف البند، ووضعه كمية ابتدائية ١.
///   • إلغاء ✓ **يصفّر الكمية فقط** ويُبقي الاسم والسعر (لا حذف).
///   • السعر يُعدَّل من صفحة مدير التكلفة والإنتاج فقط؛ عند المشرف يُقرأ فقط.
///   • يمكن إضافة سطر مخصص غير موجود في جدول التحليل.
class CostTableEditor extends StatefulWidget {
  const CostTableEditor({
    super.key,
    required this.schema,
    required this.controller,
    this.accent,
    this.equipmentTaxRate = 0,
    this.priceEditable = false,
    this.trailingNote,
    this.onChanged,
    this.allowCustom = true,
    this.quantitySelection = true,
    this.searchFirst = false,
    this.autoQuantityOnAdd = false,
    this.allowedLabels,
    this.analysisRows,
    this.framed = true,
  });

  final CostLineSchema schema;
  final CostLinesEditorController controller;
  final Color? accent;

  /// نسبة ضريبة المعدات للمخطط فقط؛ لا تُمرر إلى محررات الفعلي.
  final double equipmentTaxRate;

  /// هل يمكن تعديل السعر من الجدول (مدير التكلفة والإنتاج)؟
  final bool priceEditable;

  final String? trailingNote;
  final VoidCallback? onChanged;
  final bool allowCustom;

  /// عند تحديدها يُعرض المخطط المختار فقط، بلا كتالوج أو أسطر مخصصة.
  final List<String>? allowedLabels;

  /// قائمة الأسعار المرجعية للقسم. null تعني جدول صنعاء المرجعي؛
  /// والقائمة الفارغة تعني عرض أسطر البند/المخصصة دون مرجع خارجي.
  final List<UnitAnalysisRow>? analysisRows;

  /// يعرض البطاقة بهيكلها الكامل (شريط لوني وعنوان). عند false يُعرض
  /// المحتوى فقط ليُدمج داخل لوحة قابلة للطي عنوانها خارج المحرر.
  final bool framed;

  /// عند الإضافة من البحث: يبدأ السطر بكمية ١ فتظهر تكلفته فورًا
  /// (صفحة المشرف). عند مدير التكلفة والإنتاج يبقى صفرًا حتى يُدخل المشرف كميته.
  final bool autoQuantityOnAdd;

  /// وضع «ابحث وأضف»: القسم يبدأ فارغًا، والبحث يكشف الأسطر،
  /// ولا يظهر في الجدول إلا ما أضافه المستخدم بنفسه.
  final bool searchFirst;

  /// معنى ✓:
  ///   true  → السطر مستخدم وله كمية (صفحة المشرف).
  ///   false → السطر مُدرج في البند بالاسم والسعر فقط (صفحة التكلفة والإنتاج).
  final bool quantitySelection;

  @override
  State<CostTableEditor> createState() => _CostTableEditorState();
}

class _CostTableEditorState extends State<CostTableEditor> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  /// عرض جدول التحليل كاملًا حتى في وضع «ابحث وأضف».
  bool _showAll = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_rebuilt);
    widget.controller.attachRows();
  }

  @override
  void didUpdateWidget(CostTableEditor oldWidget) {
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
    _searchController.dispose();
    super.dispose();
  }

  void _rebuilt() {
    if (!mounted) return;
    setState(() {});
    widget.onChanged?.call();
  }

  CostLineSchema get _schema => widget.schema;
  CostLinesEditorController get _controller => widget.controller;

  double _displayCost(Map<String, dynamic> line) {
    final base = _schema.costOf(line);
    if (_schema.kind != CostLineKind.equipment) return base;
    return ProjectCosts.equipmentCostWithTax(
      base,
      widget.equipmentTaxRate,
    );
  }

  List<UnitAnalysisRow> get _catalogRows =>
      widget.analysisRows ?? UnitAnalysisSeed.rowsOf(_schema.kind);

  String _normalize(String value) => value
      .trim()
      .replaceAll('أ', 'ا')
      .replaceAll('إ', 'ا')
      .replaceAll('آ', 'ا')
      .replaceAll('ى', 'ي')
      .replaceAll('ة', 'ه')
      .toLowerCase();

  bool _matchesQuery(String label) {
    if (_query.trim().isEmpty) return true;
    return _normalize(label).contains(_normalize(_query));
  }

  /// أسطر جدول التحليل مع فهرسها في البند إن وُجد.
  List<_AnalysisLine> get _analysisLines {
    final lines = _controller.lines;

    return <_AnalysisLine>[
      for (final row in _catalogRows)
        () {
          final index = _controller.indexOfLabel(row.name);
          final price = index >= 0
              ? CostLineSchema.number(lines[index], _schema.priceKey)
              : row.amount;

          return _AnalysisLine(
            label: row.name,
            price: price > 0 ? price : row.amount,
            index: index,
            selected: _isSelected(index),
            cost: index >= 0 ? _displayCost(lines[index]) : 0,
          );
        }(),
    ];
  }

  /// الحقول الإضافية التي يحتاجها السطر المخصص (الوحدة أو أساس الأجرة).
  List<CostLineField> get _customExtraFields => _schema.fields
      .where((field) => !field.isNumber && field.key != _schema.titleKey)
      .toList(growable: false);

  String get _customAddLabel {
    switch (_schema.kind) {
      case CostLineKind.rawMaterial:
        return 'إضافة مادة أولية مخصصة';
      case CostLineKind.nonRawMaterial:
        return 'إضافة مادة غير أولية مخصصة';
      case CostLineKind.equipment:
        return 'إضافة معدة مخصصة';
      case CostLineKind.labor:
        return 'إضافة تكلفة عمالة مخصصة';
      case CostLineKind.driversSupervisors:
        return 'إضافة تكلفة سائق/مشرف مخصصة';
      case CostLineKind.otherExpense:
        return 'إضافة مصروف مخصص';
    }
  }

  /// فهارس الأسطر غير الموجودة في جدول التحليل (مخصصة أو فارغة).
  List<int> get _customIndexes {
    final labels = _catalogRows
        .map((row) => row.name)
        .toList();

    final result = <int>[];

    for (var i = 0; i < _controller.count; i++) {
      final label = _controller.textOf(i, _schema.titleKey);

      if (label.trim().isEmpty) {
        result.add(i);
        continue;
      }

      if (!labels.any((name) => sameLineName(name, label))) {
        result.add(i);
      }
    }

    return result;
  }

  int get _selectedCount {
    var count = 0;
    final labels = _catalogRows
        .where((row) => _matchesQuery(row.name));

    for (final row in labels) {
      if (_isSelected(_controller.indexOfLabel(row.name))) count++;
    }

    return count;
  }

  // ============================================================
  // العرض
  // ============================================================

  @override
  Widget build(BuildContext context) {
    final accent = widget.accent ?? AppColors.primary;
    final lines = _controller.lines;

    final restricted = widget.allowedLabels != null;
    final searchMode = widget.searchFirst && !_showAll && !restricted;

    final allowedIndexes = restricted
        ? widget.allowedLabels!.map(_controller.indexOfLabel).where((i) => i >= 0).toSet()
        : <int>{};
    final analysis = restricted
        ? <_AnalysisLine>[
            for (var i = 0; i < lines.length; i++)
              if (allowedIndexes.contains(i) &&
                  _matchesQuery(CostLineSchema.text(lines[i], _schema.titleKey)))
                _AnalysisLine(
                  label: CostLineSchema.text(lines[i], _schema.titleKey),
                  price: CostLineSchema.number(lines[i], _schema.priceKey),
                  index: i,
                  selected: _isSelected(i),
                  cost: _displayCost(lines[i]),
                ),
          ]
        : _analysisLines.where((line) => _matchesQuery(line.label)).toList();
    final custom = restricted ? <int>[] : _customIndexes;

    // الأسطر المضافة بنفس المستخدم (وضع «ابحث وأضف»).
    final picked = <_AnalysisLine>[];

    if (widget.searchFirst) {
      for (var i = 0; i < _controller.count; i++) {
        if (!_controller.isPicked(i)) continue;

        final label = _controller.textOf(i, _schema.titleKey);
        if (label.trim().isEmpty) continue;

        picked.add(
          _AnalysisLine(
            label: label,
            price: CostLineSchema.number(lines[i], _schema.priceKey),
            index: i,
            selected: true,
            cost: _displayCost(lines[i]),
          ),
        );
      }
    }

    final shown = searchMode ? picked : analysis;

    final String linesCountLabel = _linesLabel(
      restricted
          ? widget.allowedLabels!.length
          : _catalogRows.length,
    );

    final String subtitle = <String>[
      if (_schema.note.isNotEmpty) _schema.note,
      restricted
          ? '$linesCountLabel من تكاليف البند'
          : '$linesCountLabel · المختار: $_selectedCount',
    ].join(' — ');

    final String chipLabel = restricted
        ? 'الأسطر: ${analysis.length}'
        : (searchMode
            ? 'المضافة: ${picked.length}'
            : 'المختار: $_selectedCount');

    final bool searching = searchMode && _query.trim().isNotEmpty;

    final Widget tableArea = searchMode && shown.isEmpty
        ? (searching ? const SizedBox.shrink() : _emptyHint())
        : LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 620;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!compact) _headerRow(accent),
                  if (!compact) const SizedBox(height: 4),

                  if (!searchMode && analysis.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        restricted ? 'لا توجد تكاليف مختارة لهذا القسم أو لا يوجد سطر مطابق للبحث.' : 'لا يوجد سطر مطابق لبحثك.',
                        style: AppTextStyles.small,
                      ),
                    ),

                  for (var i = 0; i < shown.length; i++)
                    compact
                        ? _compactRow(shown[i], lines, accent)
                        : _tableRow(shown[i], lines, accent, i),
                ],
              );
            },
          );

    final Widget content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.framed) ...[
          _cardHeader(accent, subtitle, chipLabel),
          AppSpacing.verticalMd,
        ],

        // ------- البحث -------
        _searchBar(accent),
        AppSpacing.verticalSm,

        // ------- نتائج البحث (وضع «ابحث وأضف») -------
        if (searching) ...[
          _searchResults(analysis, accent),
          AppSpacing.verticalMd,
        ],

        tableArea,

        if (widget.searchFirst && !restricted) ...[
          AppSpacing.verticalXs,
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => setState(() => _showAll = !_showAll),
              icon: Icon(
                _showAll ? Icons.visibility_off_outlined : Icons.table_rows_outlined,
                size: 18,
              ),
              label: Text(
                _showAll
                    ? 'إخفاء جدول التحليل'
                    : 'عرض كل الأسطر '
                        '(${_catalogRows.length})',
              ),
            ),
          ),
        ],

        if (custom.isNotEmpty) ...[
          AppSpacing.verticalMd,
          Text(
            'أسطر مخصصة',
            style: AppTextStyles.body.copyWith(fontWeight: FontWeight.bold),
          ),
          for (final index in custom) _customRow(index, lines, accent),
        ],

        if (widget.allowCustom && !restricted) ...[
          AppSpacing.verticalSm,
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => _controller.addRow(<String, dynamic>{
                CostLineSchema.pickedKey: true,
              }),
              icon: const Icon(Icons.add, size: 18),
              label: Text(_customAddLabel),
            ),
          ),
        ],

        AppSpacing.verticalMd,
        _totalBand(accent),

        if (widget.trailingNote != null) ...[
          AppSpacing.verticalSm,
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.info_outline,
                size: 15,
                color: AppColors.textLight,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  widget.trailingNote!,
                  style: AppTextStyles.small,
                ),
              ),
            ],
          ),
        ],
      ],
    );

    if (!widget.framed) return content;

    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // شريط لوني أعلى البطاقة يميّز القسم.
          Container(
            height: 4,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: AlignmentDirectional.centerStart,
                end: AlignmentDirectional.centerEnd,
                colors: <Color>[accent, accent.withValues(alpha: 0.35)],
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

  /// عنوان البطاقة: أيقونة القسم والعنوان والشرح وعدد الأسطر.
  Widget _cardHeader(Color accent, String subtitle, String chipLabel) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(13),
          ),
          child: Icon(_schema.icon, color: accent, size: 22),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _schema.title,
                style: AppTextStyles.sectionTitle,
              ),
              if (subtitle.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: AppTextStyles.bodySecondary,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: accent.withValues(alpha: 0.22)),
          ),
          child: Text(
            chipLabel,
            style: AppTextStyles.small.copyWith(
              color: accent,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }

  Widget _searchBar(Color accent) {
    return SizedBox(
      height: 44,
      child: TextField(
        controller: _searchController,
        textAlign: TextAlign.right,
        style: AppTextStyles.body,
        onChanged: (value) => setState(() => _query = value),
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: AppColors.surfaceSubtle,
          hintText: 'ابحث في ${_schema.rowTitle}…',
          hintStyle: const TextStyle(color: AppColors.textLight, fontSize: 13),
          prefixIcon: const Icon(Icons.search, size: 20),
          suffixIcon: _query.trim().isEmpty
              ? null
              : IconButton(
                  tooltip: 'مسح البحث',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () {
                    _searchController.clear();
                    setState(() => _query = '');
                  },
                ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 12,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: AppColors.border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: AppColors.border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: accent, width: 1.6),
          ),
        ),
      ),
    );
  }

  Widget _emptyHint() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.manage_search,
            size: 20,
            color: AppColors.textSecondary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'لا توجد أسطر بعد. ابحث بالاسم أعلاه ثم اضغط ＋ '
              'لإضافة ${_schema.rowTitle} إلى البند.',
              style: AppTextStyles.bodySecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _headerRow(Color accent) {
    final cells = <Widget>[
      const SizedBox(width: 40),
      Expanded(flex: 4, child: _header('الاسم')),
      if (_showsUnit) Expanded(flex: 2, child: _header('الوحدة')),
      Expanded(flex: 2, child: _header(_priceLabel)),
      ..._quantityCells.map(
        (cell) => Expanded(flex: 2, child: _header(cell.label)),
      ),
      Expanded(flex: 2, child: _header('التكلفة')),
    ];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(children: _withSpacing(cells)),
    );
  }

  Widget _header(String text) => Text(
        text,
        style: AppTextStyles.small.copyWith(
          fontWeight: FontWeight.w700,
          color: AppColors.textSecondary,
        ),
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
      );

  Widget _tableRow(
    _AnalysisLine line,
    List<Map<String, dynamic>> lines,
    Color accent,
    int rowIndex,
  ) {
    final index = line.index;
    final highlighted = line.selected;

    final cells = <Widget>[
      SizedBox(
        width: 40,
        child: Checkbox(
          value: line.selected,
          activeColor: accent,
          onChanged: (value) => _toggle(line, value == true),
        ),
      ),
      Expanded(
        flex: 4,
        child: Text(
          line.label,
          style: AppTextStyles.body.copyWith(
            fontWeight: highlighted ? FontWeight.w700 : FontWeight.w500,
            color: highlighted
                ? AppColors.textPrimary
                : AppColors.textSecondary,
          ),
          overflow: TextOverflow.ellipsis,
        ),
      ),
      if (_showsUnit)
        Expanded(
          flex: 2,
          child: Text(
            index >= 0
                ? CostLineSchema.text(lines[index], _unitKey)
                : MaterialUnits.forName(line.label).first,
            style: AppTextStyles.small,
            textAlign: TextAlign.center,
          ),
        ),
      Expanded(
        flex: 2,
        child: _priceCell(line, lines, accent),
      ),
      for (final cell in _quantityCells)
        Expanded(
          flex: 2,
          child: index >= 0
              ? _numberField(
                  _controller.numberController(index, cell.key),
                  accent,
                )
              : _addCell(line, accent),
        ),
      Expanded(
        flex: 2,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.center,
          child: Text(
            line.cost > 0 ? ProjectCosts.formatNumber(line.cost) : '0',
            maxLines: 1,
            softWrap: false,
            style: AppTextStyles.body.copyWith(
              fontWeight: FontWeight.bold,
              color: line.cost > 0 ? accent : AppColors.textLight,
            ),
          ),
        ),
      ),
    ];

    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: highlighted
            ? accent.withValues(alpha: 0.05)
            : (rowIndex.isOdd ? AppColors.surfaceSubtle : Colors.transparent),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: highlighted
              ? accent.withValues(alpha: 0.22)
              : Colors.transparent,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: _withSpacing(cells),
      ),
    );
  }

  Widget _compactRow(
    _AnalysisLine line,
    List<Map<String, dynamic>> lines,
    Color accent,
  ) {
    final index = line.index;

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: line.selected
            ? accent.withValues(alpha: 0.05)
            : AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: line.selected
              ? accent.withValues(alpha: 0.30)
              : AppColors.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SizedBox(
                width: 40,
                child: Checkbox(
                  value: line.selected,
                  activeColor: accent,
                  onChanged: (value) => _toggle(line, value == true),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      line.label,
                      style: AppTextStyles.body.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$_priceLabel: ${ProjectCosts.formatMoney(line.price)}'
                      '${_showsUnit ? ' · ${MaterialUnits.forName(line.label).first}' : ''}',
                      style: AppTextStyles.small,
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (index >= 0) ...[
            AppSpacing.verticalSm,
            Row(
              children: [
                for (final cell in _quantityCells) ...[
                  Expanded(
                    child: _labeledField(
                      cell.label,
                      _controller.numberController(index, cell.key),
                      accent,
                    ),
                  ),
                  AppSpacing.horizontalSm,
                ],
                if (widget.priceEditable)
                  Expanded(
                    child: _labeledField(
                      _priceLabel,
                      _controller.numberController(index, _schema.priceKey),
                      accent,
                    ),
                  ),
              ],
            ),
          ],
          AppSpacing.verticalSm,
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text('التكلفة', style: AppTextStyles.small),
                ),
                Text(
                  ProjectCosts.formatMoney(line.cost),
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.bold,
                    color: line.cost > 0 ? accent : AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// خلية سطر غير مُعلَّم: زر إضافة يعلّمه ويُظهر حقول الكمية.
  Widget _addCell(_AnalysisLine line, Color accent) {
    return Center(
      child: IconButton(
        tooltip: 'إضافة السطر',
        iconSize: 18,
        visualDensity: VisualDensity.compact,
        padding: EdgeInsets.zero,
        icon: Icon(Icons.add_circle_outline, color: accent),
        onPressed: () => _toggle(line, true),
      ),
    );
  }

  Widget _priceCell(
    _AnalysisLine line,
    List<Map<String, dynamic>> lines,
    Color accent,
  ) {
    final index = line.index;
    final price = index >= 0
        ? CostLineSchema.number(lines[index], _schema.priceKey)
        : line.price;

    if (widget.priceEditable && index >= 0) {
      return _numberField(
        _controller.numberController(index, _schema.priceKey),
        accent,
      );
    }

    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.center,
      child: Text(
        ProjectCosts.formatNumber(price),
        maxLines: 1,
        softWrap: false,
        style: AppTextStyles.body.copyWith(
          fontWeight: FontWeight.w600,
          color: AppColors.textSecondary,
        ),
      ),
    );
  }

  void _suggestCustomMaterialUnit(int index, String fieldKey, String value) {
    final isMaterial = _schema.kind == CostLineKind.rawMaterial ||
        _schema.kind == CostLineKind.nonRawMaterial;
    if (!isMaterial ||
        fieldKey != 'materialName' ||
        value.trim().isEmpty ||
        _controller.textOf(index, 'unit').isNotEmpty) {
      return;
    }

    final suggestions = MaterialUnits.forName(value);
    // forName returns the complete list when no name-specific match exists;
    // do not lock in its first option while the user is still typing.
    if (suggestions.length < MaterialUnits.all.length) {
      _controller.textController(index, 'unit').text = suggestions.first;
    }
  }

  Widget _customExtraField(int index, CostLineField field) {
    if (field.kind == CostFieldKind.choice) {
      final current = _controller.textOf(index, field.key);
      final choices = <String>{
        ...field.choices,
        if (current.isNotEmpty) current,
      }.toList(growable: false);

      return AppDropdown<String>(
        key: ValueKey<String>('custom-$index-${field.key}-$current'),
        label: field.label,
        value: current.isEmpty ? null : current,
        items: <DropdownMenuItem<String>>[
          for (final choice in choices)
            DropdownMenuItem<String>(value: choice, child: Text(choice)),
        ],
        onChanged: (value) {
          if (value != null) _controller.setText(index, field.key, value);
        },
      );
    }

    return SizedBox(
      height: 42,
      child: TextField(
        controller: _controller.textController(index, field.key),
        style: AppTextStyles.small,
        decoration: InputDecoration(
          isDense: true,
          labelText: field.label,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 10,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
        onChanged: (value) =>
            _suggestCustomMaterialUnit(index, field.key, value),
      ),
    );
  }

  Widget _customRow(
    int index,
    List<Map<String, dynamic>> lines,
    Color accent,
  ) {
    final schema = _schema;
    final cost = _displayCost(lines[index]);

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                flex: 3,
                child: SizedBox(
                  height: 42,
                  child: TextField(
                    controller:
                        _controller.textController(index, schema.titleKey),
                    style: AppTextStyles.body,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'اسم ${schema.rowTitle}',
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 10,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onChanged: (value) => _suggestCustomMaterialUnit(
                      index,
                      schema.titleKey,
                      value,
                    ),
                  ),
                ),
              ),
              AppSpacing.horizontalSm,
              Expanded(
                flex: 2,
                child: widget.priceEditable
                    ? _numberField(
                        _controller.numberController(index, schema.priceKey),
                        accent,
                      )
                    : Text(
                        ProjectCosts.formatNumber(
                          CostLineSchema.number(lines[index], schema.priceKey),
                        ),
                        style: AppTextStyles.small,
                        textAlign: TextAlign.center,
                      ),
              ),
              IconButton(
                tooltip: 'حذف السطر',
                icon: const Icon(Icons.delete_outline, size: 20),
                onPressed: () => _controller.removeAt(index),
              ),
            ],
          ),
          AppSpacing.verticalXs,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final field in _customExtraFields)
                SizedBox(
                  width: field.kind == CostFieldKind.choice ? 165 : 140,
                  child: _customExtraField(index, field),
                ),
              for (final cell in _quantityCells)
                SizedBox(
                  width: 90,
                  child: _labeledField(
                    cell.label,
                    _controller.numberController(index, cell.key),
                    accent,
                  ),
                ),
              SizedBox(
                width: 135,
                child: Text(
                  'التكلفة: ${ProjectCosts.formatNumber(cost)}',
                  style: AppTextStyles.small.copyWith(
                    fontWeight: FontWeight.bold,
                    color: accent,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _numberField(TextEditingController controller, Color accent) {
    return SizedBox(
      height: 40,
      child: TextField(
        controller: controller,
        textAlign: TextAlign.center,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600),
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: AppColors.surface,
          hintText: '0',
          hintStyle: const TextStyle(color: AppColors.textLight, fontSize: 13),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 6,
            vertical: 10,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: AppColors.border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: AppColors.border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: accent, width: 1.6),
          ),
        ),
      ),
    );
  }

  Widget _labeledField(
    String label,
    TextEditingController controller,
    Color accent,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: AppTextStyles.small, textAlign: TextAlign.center),
        const SizedBox(height: 2),
        _numberField(controller, accent),
      ],
    );
  }

  /// نتائج البحث: أسماء مطابقة من جدول التحليل مع زر إضافة.
  Widget _searchResults(List<_AnalysisLine> matches, Color accent) {
    final results = matches.take(8).toList();

    if (results.isEmpty) {
      return Text(
        'لا يوجد اسم مطابق في جدول التحليل. '
        'يمكنك إضافته كسطر مخصص أدناه.',
        style: AppTextStyles.small,
      );
    }

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'نتائج البحث (${matches.length})',
            style: AppTextStyles.small.copyWith(
              fontWeight: FontWeight.bold,
              color: accent,
            ),
          ),
          const SizedBox(height: 4),
          for (final line in results)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      line.label,
                      style: AppTextStyles.body,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    ProjectCosts.formatMoney(line.price),
                    style: AppTextStyles.small,
                  ),
                  AppSpacing.horizontalSm,
                  IconButton(
                    tooltip: _controller.isPicked(line.index)
                        ? 'مضاف'
                        : 'إضافة إلى البند',
                    iconSize: 20,
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      _controller.isPicked(line.index)
                          ? Icons.check_circle
                          : Icons.add_circle_outline,
                      color: accent,
                    ),
                    onPressed: _controller.isPicked(line.index)
                        ? null
                        : () {
                            _addFromSearch(line);
                          },
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// شريط الإجمالي: يبرز مجموع القسم بلون القسم نفسه.
  Widget _totalBand(Color accent) {
    final isEquipment = _schema.kind == CostLineKind.equipment;
    final baseTotal = _controller.total;
    final taxAmount = isEquipment
        ? _controller.lines.fold<double>(
            0,
            (sum, line) =>
                sum +
                ProjectCosts.equipmentTaxAmount(
                  _schema.costOf(line),
                  widget.equipmentTaxRate,
                ),
          )
        : 0.0;
    final total = isEquipment ? baseTotal + taxAmount : baseTotal;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.centerStart,
          end: AlignmentDirectional.centerEnd,
          colors: <Color>[
            accent.withValues(alpha: 0.14),
            accent.withValues(alpha: 0.05),
          ],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(Icons.receipt_long_outlined, color: accent, size: 19),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'إجمالي ${_shortName(_schema.kind)}',
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerEnd,
                  child: Text(
                    ProjectCosts.formatMoney(total),
                    maxLines: 1,
                    softWrap: false,
                    style: AppTextStyles.body.copyWith(
                      fontWeight: FontWeight.w800,
                      fontSize: 18,
                      color: accent,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (isEquipment && widget.equipmentTaxRate > 0) ...[
            const SizedBox(height: 6),
            Text(
              'الأساس ${ProjectCosts.formatMoney(baseTotal)} '
              '+ ضريبة المعدات ${ProjectCosts.formatNumber(widget.equipmentTaxRate)}% '
              '(${ProjectCosts.formatMoney(taxAmount)})',
              style: AppTextStyles.small.copyWith(color: AppColors.textSecondary),
            ),
          ],
        ],
      ),
    );
  }

  /// Adds a line from the search results and marks it visible.
  void _addFromSearch(_AnalysisLine line) {
    if (widget.autoQuantityOnAdd) {
      _controller.selectLabel(line.label, line.price);
    } else {
      final index = _controller.ensureLabel(line.label, line.price);
      _controller.markPicked(index, true);
    }

    setState(() => _query = '');
    _searchController.clear();

    widget.onChanged?.call();
  }

  /// هل السطر «مختار» حسب وضع الصفحة؟
  bool _isSelected(int index) {
    if (index < 0) return false;
    if (!widget.quantitySelection) return true;

    return _controller.hasQuantity(index);
  }

  void _toggle(_AnalysisLine line, bool selected) {
    if (!selected && widget.searchFirst) {
      // إخفاء السطر مع بقائه محفوظًا (لا حذف للأسعار المعبّأة).
      final index = _controller.indexOfLabel(line.label);
      if (index >= 0) {
        if (widget.autoQuantityOnAdd) _controller.zeroQuantities(index);
        _controller.markPicked(index, false);
      }

      widget.onChanged?.call();
      return;
    }

    if (selected) {
      if (widget.quantitySelection) {
        // المشرف: السطر يبدأ بكمية ١ فتظهر تكلفته.
        _controller.selectLabel(line.label, line.price);
      } else if (widget.autoQuantityOnAdd) {
        _controller.selectLabel(line.label, line.price);
      } else {
        // سطر بالسعر فقط، بلا كميات، ويُعلَّم ظاهرًا.
        final index = _controller.ensureLabel(line.label, line.price);
        _controller.markPicked(index, true);
      }
    } else if (widget.quantitySelection) {
      // إلغاء ✓ يصفّر الكمية ويُبقي الاسم والسعر.
      _controller.deselectLabel(line.label);
    } else {
      final index = _controller.indexOfLabel(line.label);
      if (index >= 0) _controller.removeAt(index);
    }

    widget.onChanged?.call();
  }

  // ============================================================
  // تفاصيل الأعمدة حسب القسم
  // ============================================================

  bool get _showsUnit =>
      _schema.kind == CostLineKind.rawMaterial ||
      _schema.kind == CostLineKind.nonRawMaterial ||
      _schema.kind == CostLineKind.otherExpense;

  String get _unitKey => 'unit';

  String get _priceLabel {
    switch (_schema.kind) {
      case CostLineKind.rawMaterial:
      case CostLineKind.nonRawMaterial:
      case CostLineKind.otherExpense:
        return 'السعر';
      case CostLineKind.labor:
      case CostLineKind.driversSupervisors:
        return 'الأجرة';
      case CostLineKind.equipment:
        return 'الإهلاك';
    }
  }

  List<_QuantityCell> get _quantityCells {
    switch (_schema.kind) {
      case CostLineKind.rawMaterial:
      case CostLineKind.nonRawMaterial:
      case CostLineKind.otherExpense:
        return const <_QuantityCell>[
          _QuantityCell(key: 'quantity', label: 'الكمية'),
        ];
      case CostLineKind.equipment:
        return const <_QuantityCell>[
          _QuantityCell(key: 'count', label: 'العدد'),
          _QuantityCell(key: 'quantity', label: 'الساعات'),
        ];
      case CostLineKind.labor:
      case CostLineKind.driversSupervisors:
        return const <_QuantityCell>[
          _QuantityCell(key: 'count', label: 'العدد'),
          _QuantityCell(key: 'duration', label: 'المدة'),
        ];
    }
  }

  List<Widget> _withSpacing(List<Widget> cells) {
    final result = <Widget>[];

    for (var i = 0; i < cells.length; i++) {
      result.add(cells[i]);
      if (i != cells.length - 1) result.add(AppSpacing.horizontalSm);
    }

    return result;
  }

  /// عدد الأسطر بصياغة عربية سليمة.
  static String _linesLabel(int count) {
    if (count == 1) return 'سطر واحد';
    if (count == 2) return 'سطران';
    if (count >= 3 && count <= 10) return '$count أسطر';
    return '$count سطرًا';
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
}

class _AnalysisLine {
  const _AnalysisLine({
    required this.label,
    required this.price,
    required this.index,
    required this.selected,
    required this.cost,
  });

  final String label;
  final double price;
  final int index;
  final bool selected;
  final double cost;
}

class _QuantityCell {
  const _QuantityCell({required this.key, required this.label});

  final String key;
  final String label;
}
