import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../core/services/excel_boq_parser.dart';
import '../../core/services/project_boq_import.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/costs.dart';
import '../../core/widgets/app_widgets.dart';
import '../project_manager/item_details_page.dart';
import 'item_prices_page.dart';

// ============================================================
// صفحة إضافة / تعديل المدة الزمنية للعقد للبند — مدير التكلفة والإنتاج
// ============================================================
//
// عند اختيار مدير التكلفة والإنتاج للبند تظهر له بيانات البند المستوردة
// (اسم البند، الوحدة، الكمية، السعر، الإجمالي) للقراءة فقط، ويضيف فقط
// المدة الزمنية للعقد (بالأيام).
// ============================================================

class SetItemContractDurationPage extends StatefulWidget {
  const SetItemContractDurationPage({
    super.key,
    required this.projectId,
    required this.itemId,
    this.projectName = '',
    this.openCostsAfterSave = false,
    this.openDetailsAfterSave = false,
  });

  final String projectId;
  final String itemId;
  final String projectName;

  /// عند الحفظ الناجح يُفتح محرّر تكاليف هذا البند (مع الاستيراد) بدل
  /// الرجوع لقائمة البنود — مسار مدير التكلفة والإنتاج:
  /// المشروع ← بنوده ← اختيار البند ← الفترة الزمنية ← الحفظ ← التكاليف.
  final bool openCostsAfterSave;

  /// عند الحفظ الناجح يُفتح مباشرة **تفاصيل البند** (الوحدة والكمية
  /// والتكاليف) بدل الرجوع لقائمة البنود — مسار «إضافة المدة الزمنية»:
  /// اختيار البند ← إدخال المدة ← الحفظ ← تفاصيل البند.
  final bool openDetailsAfterSave;

  @override
  State<SetItemContractDurationPage> createState() =>
      _SetItemContractDurationPageState();
}

class _SetItemContractDurationPageState
    extends State<SetItemContractDurationPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final TextEditingController _durationController = TextEditingController();

  bool _initializedFromDoc = false;
  bool _saving = false;
  String? _errorText;
  int _lastSavedDuration = 0;

  static const List<int> _quickDayOptions = <int>[
    15,
    30,
    45,
    60,
    90,
    120,
    180,
    365,
  ];

  @override
  void dispose() {
    _durationController.dispose();
    super.dispose();
  }

  int get _previewDays =>
      ExcelBoqParser.parseArabicNumber(_durationController.text)?.round() ?? 0;

  String _formatDate(dynamic value) {
    DateTime? date;
    if (value is Timestamp) {
      date = value.toDate();
    } else if (value is DateTime) {
      date = value;
    }
    if (date == null) return 'غير محدد';
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year}';
  }

  String _formatNum(double value) => ProjectCosts.formatNumber(value);

  double _itemBoqTotal(Map<String, dynamic> data) {
    final double direct = ProjectCosts.nonNegative(data['boqTotal']);
    if (direct > 0) return direct;
    final double totalPrice = ProjectCosts.nonNegative(data['totalPrice']);
    if (totalPrice > 0) return totalPrice;
    final double qty = ProjectCosts.nonNegative(data['contractQuantity']);
    final double unitPrice = ProjectCosts.nonNegative(data['unitPrice']) > 0
        ? ProjectCosts.nonNegative(data['unitPrice'])
        : ProjectCosts.nonNegative(data['previousPrice']);
    if (qty > 0 && unitPrice > 0) {
      return ExcelBoqParser.cleanNumber(qty * unitPrice);
    }
    return 0;
  }

  Future<void> _saveDuration(Map<String, dynamic> data) async {
    final int? days =
        ExcelBoqParser.parseArabicNumber(_durationController.text)?.round();

    if (days == null || days <= 0) {
      setState(() {
        _errorText = 'أدخل المدة الزمنية للعقد بالأيام (عدد صحيح أكبر من صفر)';
      });
      return;
    }

    setState(() {
      _errorText = null;
      _saving = true;
    });

    try {
      await ProjectBoqImportService.saveItemContractDuration(
        itemId: widget.itemId,
        durationDays: days,
      );

      if (!mounted) return;
      setState(() {
        _lastSavedDuration = days;
        _saving = false;
      });

      AppWidgets.showSuccess(
        context,
        'تم حفظ المدة الزمنية للعقد ($days يوم) بنجاح',
      );

      if (widget.openDetailsAfterSave) {
        // بعد الحفظ تظهر صفحة تفاصيل البند (الوحدة والكمية وتكاليفه)
        // مكان صفحة المدة الزمنية، والرجوع منها يعود لقائمة البنود.
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => ItemDetailsPage(
              projectId: widget.projectId,
              itemId: widget.itemId,
            ),
          ),
        );
        return;
      }

      if (widget.openCostsAfterSave) {
        // بعد حفظ الفترة الزمنية تظهر صفحة تكاليف البند مباشرة،
        // ويُفتح فيها استيراد جدول التحليل (المشروع ← البند ← استيراد).
        final String itemName =
            (data['name'] ?? data['typeName'] ?? '').toString().trim();
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => ItemPriceEditorPage(
              itemId: widget.itemId,
              projectId: widget.projectId,
              itemName: itemName,
              openImportOnLoad: true,
            ),
          ),
        );
        return;
      }

      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      AppWidgets.showError(
        context,
        'تعذر حفظ المدة الزمنية: ${e.toString().replaceFirst('Exception: ', '')}',
      );
    }
  }

  Future<void> _clearDuration() async {
    final bool confirmed = await AppWidgets.showConfirmDialog(
      context: context,
      title: 'إزالة المدة الزمنية',
      message: 'هل تريد إزالة المدة الزمنية المحفوظة لهذا البند؟',
      confirmText: 'إزالة',
      danger: true,
    );
    if (!confirmed || !mounted) return;

    setState(() => _saving = true);
    try {
      await ProjectBoqImportService.clearItemContractDuration(
        itemId: widget.itemId,
      );
      if (!mounted) return;
      setState(() {
        _durationController.clear();
        _lastSavedDuration = 0;
        _saving = false;
      });
      AppWidgets.showSuccess(context, 'تمت إزالة المدة الزمنية');
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      AppWidgets.showError(context, 'تعذر إزالة المدة الزمنية: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: 'المدة الزمنية للعقد',
      showBackButton: true,
      child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _firestore.collection('items').doc(widget.itemId).snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return AppError(
              message: 'تعذر تحميل بيانات البند:\n${snapshot.error}',
            );
          }
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const AppLoading(message: 'جاري تحميل بيانات البند...');
          }

          final Map<String, dynamic>? data = snapshot.data?.data();
          if (data == null) {
            return const AppEmpty(
              icon: Icons.assignment_late_outlined,
              message: 'لم يتم العثور على بيانات هذا البند.',
            );
          }

          final int savedDuration =
              ProjectCosts.nonNegative(data['durationDays']).round();
          if (!_initializedFromDoc) {
            _initializedFromDoc = true;
            _lastSavedDuration = savedDuration;
            if (savedDuration > 0) {
              _durationController.text = '$savedDuration';
            }
          }

          final String itemName =
              (data['name'] ?? data['typeName'] ?? 'بند بدون اسم')
                  .toString()
                  .trim();
          final String code = (data['code'] ?? '—').toString().trim();
          final String unit = (data['unit'] ?? '').toString().trim();
          final double qty =
              ProjectCosts.nonNegative(data['contractQuantity']);
          final double unitPrice =
              ProjectCosts.nonNegative(data['unitPrice']) > 0
                  ? ProjectCosts.nonNegative(data['unitPrice'])
                  : ProjectCosts.nonNegative(data['boqUnitPrice']);
          final double boqTotal = _itemBoqTotal(data);
          final String notes =
              (data['notes'] ?? data['notesText'] ?? '').toString().trim();
          final bool importedFromExcel = data['importedFromExcel'] == true;

          final DateTime? execStart = _toDate(
            data['executionStartDate'] ?? data['contractStartDate'],
          );
          final int extensionDays =
              ProjectCosts.nonNegative(data['timeExtensionDays']).round();

          final int currentDays = _previewDays;
          final DateTime? expectedEnd = (execStart != null && currentDays > 0)
              ? DateTime(execStart.year, execStart.month, execStart.day)
                  .add(Duration(days: currentDays + extensionDays))
              : null;

          return AppPage(
            maxWidth: 860,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                AppPageHeader(
                  title: 'إضافة المدة الزمنية للعقد',
                  subtitle: widget.projectName.trim().isEmpty
                      ? 'تظهر الوحدة والكمية تلقائيًا من جدول الكميات — أضف فقط المدة الزمنية للعقد.'
                      : 'المشروع: ${widget.projectName} — تظهر الوحدة والكمية تلقائيًا، أضف فقط المدة الزمنية للعقد.',
                  icon: Icons.timelapse_outlined,
                ),
                AppSpacing.verticalMd,

                // ==================================================
                // 1) بطاقة بيانات البند المستوردة (للقراءة فقط)
                // ==================================================
                _buildReadOnlyItemCard(
                  itemName: itemName,
                  code: code,
                  unit: unit,
                  quantity: qty,
                  unitPrice: unitPrice,
                  boqTotal: boqTotal,
                  notes: notes,
                  importedFromExcel: importedFromExcel,
                ),
                AppSpacing.verticalMd,

                // ==================================================
                // 2) بطاقة إدخال المدة الزمنية للعقد (الحقل الوحيد)
                // ==================================================
                _buildDurationInputCard(
                  savedDuration: _lastSavedDuration > 0
                      ? _lastSavedDuration
                      : savedDuration,
                  execStart: execStart,
                  expectedEnd: expectedEnd,
                  extensionDays: extensionDays,
                  data: data,
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildReadOnlyItemCard({
    required String itemName,
    required String code,
    required String unit,
    required double quantity,
    required double unitPrice,
    required double boqTotal,
    required String notes,
    required bool importedFromExcel,
  }) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.lock_outline,
                  color: AppColors.primary,
                  size: 21,
                ),
              ),
              AppSpacingHorizontal.sm,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Text(
                      'بيانات البند (للقراءة فقط)',
                      style: AppTextStyles.cardTitle,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      importedFromExcel
                          ? 'مستورد من ملف إكسل لمدير إدارة المشاريع — غير قابل للتعديل هنا'
                          : 'بيانات البند التعاقدية ثابتة — غير قابلة للتعديل هنا',
                      style: AppTextStyles.small,
                    ),
                  ],
                ),
              ),
              const AppStatusBadge(
                text: 'للقراءة فقط',
                color: AppColors.info,
              ),
            ],
          ),
          const Divider(height: 22),

          // اسم البند
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const Text('اسم البند', style: AppTextStyles.small),
                    const Spacer(),
                    Text(
                      'رقم / كود: ${code.isEmpty ? '—' : code}',
                      style: AppTextStyles.small.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  itemName,
                  style: AppTextStyles.cardTitle.copyWith(fontSize: 16),
                ),
              ],
            ),
          ),
          AppSpacing.verticalMd,

          // الوحدة والكمية (تظهر تلقائيًا بشكل بارز وواضح!)
          Row(
            children: <Widget>[
              Expanded(
                child: _ReadOnlyHighlightBox(
                  label: 'الوحدة',
                  value: unit.isEmpty ? '—' : unit,
                  icon: Icons.straighten_outlined,
                  color: AppColors.primary,
                ),
              ),
              AppSpacingHorizontal.sm,
              Expanded(
                child: _ReadOnlyHighlightBox(
                  label: 'الكمية',
                  value: quantity > 0
                      ? (unit.isEmpty
                          ? _formatNum(quantity)
                          : '${_formatNum(quantity)} $unit')
                      : '—',
                  icon: Icons.numbers_outlined,
                  color: AppColors.qualityCostManager,
                ),
              ),
            ],
          ),

          if (unitPrice > 0 || boqTotal > 0) ...<Widget>[
            AppSpacing.verticalSm,
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                children: <Widget>[
                  if (unitPrice > 0)
                    AppInfoRow(
                      icon: Icons.sell_outlined,
                      label: 'سعر الوحدة',
                      value: _formatNum(unitPrice),
                    ),
                  if (boqTotal > 0) ...<Widget>[
                    if (unitPrice > 0) const Divider(height: 1),
                    AppInfoRow(
                      icon: Icons.receipt_long_outlined,
                      label: 'الإجمالي',
                      value: _formatNum(boqTotal),
                    ),
                  ],
                ],
              ),
            ),
          ],

          if (notes.isNotEmpty) ...<Widget>[
            AppSpacing.verticalSm,
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Icon(
                    Icons.notes_outlined,
                    size: 18,
                    color: AppColors.textSecondary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'ملاحظات: $notes',
                      style: AppTextStyles.bodySecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDurationInputCard({
    required int savedDuration,
    required DateTime? execStart,
    required DateTime? expectedEnd,
    required int extensionDays,
    required Map<String, dynamic> data,
  }) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.success.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.timelapse_outlined,
                  color: AppColors.success,
                  size: 22,
                ),
              ),
              AppSpacingHorizontal.sm,
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'المدة الزمنية للعقد',
                      style: AppTextStyles.cardTitle,
                    ),
                    SizedBox(height: 2),
                    Text(
                      'الحقل الوحيد المطلوب إدخاله من مدير التكلفة والإنتاج',
                      style: AppTextStyles.small,
                    ),
                  ],
                ),
              ),
              if (savedDuration > 0)
                AppStatusBadge(
                  text: 'محفوظ: $savedDuration يوم',
                  color: AppColors.success,
                ),
            ],
          ),
          const Divider(height: 22),

          AppNumberField(
            controller: _durationController,
            label: 'المدة الزمنية للعقد (بالأيام) *',
            hint: 'مثال: 60',
            suffixText: 'يوم',
            prefixIcon: Icons.calendar_today_outlined,
            onChanged: (_) {
              if (_errorText != null) {
                setState(() => _errorText = null);
              } else {
                setState(() {});
              }
            },
          ),
          if (_errorText != null) ...<Widget>[
            AppSpacing.verticalXs,
            Text(
              _errorText!,
              style: const TextStyle(
                color: AppColors.danger,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          AppSpacing.verticalSm,

          // خيارات سريعة للمدة بالأيام
          const Text(
            'اختيار سريع للمدة:',
            style: AppTextStyles.small,
          ),
          AppSpacing.verticalXs,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final int days in _quickDayOptions)
                ChoiceChip(
                  label: Text('$days يوم'),
                  selected: _previewDays == days,
                  onSelected: (_) {
                    setState(() {
                      _durationController.text = '$days';
                      _errorText = null;
                    });
                  },
                ),
            ],
          ),
          AppSpacing.verticalMd,

          // شريط توضيح احتساب تواريخ العقد
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: AppColors.primary.withValues(alpha: 0.16),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Icon(
                      Icons.info_outline,
                      size: 19,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        execStart == null
                            ? 'تُحتسب المدة الزمنية بالأيام؛ ويُسجّل تاريخ انتهاء البند تلقائيًا بإضافة هذه المدة إلى تاريخ أول يوم تنفيذ للبند.'
                            : 'تاريخ بدء التنفيذ: ${_formatDate(execStart)}'
                                '${expectedEnd != null ? '  ←  تاريخ الانتهاء المتوقع: ${_formatDate(expectedEnd)}' : ''}',
                        style: AppTextStyles.bodySecondary,
                      ),
                    ),
                  ],
                ),
                if (extensionDays > 0) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(
                    'تمديد معتمد سابقًا: $extensionDays يوم'
                    '${data['timeExtensionUntil'] != null ? ' (حتى ${_formatDate(data['timeExtensionUntil'])})' : ''}',
                    style: AppTextStyles.small.copyWith(color: AppColors.info),
                  ),
                ],
              ],
            ),
          ),
          AppSpacing.verticalLg,

          AppButton(
            text: _saving
                ? 'جارٍ الحفظ...'
                : (savedDuration > 0
                    ? 'تحديث المدة الزمنية للعقد'
                    : 'حفظ المدة الزمنية للعقد'),
            icon: Icons.save_outlined,
            loading: _saving,
            expanded: true,
            onPressed: _saving ? null : () => _saveDuration(data),
          ),

          if (savedDuration > 0) ...<Widget>[
            AppSpacing.verticalSm,
            TextButton.icon(
              onPressed: _saving ? null : _clearDuration,
              icon: const Icon(
                Icons.delete_outline,
                size: 18,
                color: AppColors.danger,
              ),
              label: const Text(
                'إزالة المدة الزمنية المحفوظة',
                style: TextStyle(color: AppColors.danger),
              ),
            ),
          ],
        ],
      ),
    );
  }

  DateTime? _toDate(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }
}

class _ReadOnlyHighlightBox extends StatelessWidget {
  const _ReadOnlyHighlightBox({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 6),
              Text(
                label,
                style: AppTextStyles.small.copyWith(
                  color: color,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              value,
              style: AppTextStyles.cardTitle.copyWith(
                fontSize: 18,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
