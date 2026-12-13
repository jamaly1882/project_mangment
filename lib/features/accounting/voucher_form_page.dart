import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/widgets/app_widgets.dart';
import 'accounting_format.dart';
import 'accounting_models.dart';
import 'accounting_project_field.dart';
import 'accounting_service.dart';
import 'accounting_widgets.dart';

// ============================================================
// نموذج إنشاء/تعديل سند القبض أو الصرف
// ============================================================
//
// الحفظ يُرحّل السند تلقائيًا إلى قيد يومية متوازن:
//   • سند قبض:  من ح/ الصندوق أو البنك   مدين
//                إلى ح/ الحساب المختار  دائن
//   • سند صرف:  من ح/ الحساب المختار      مدين
//                إلى ح/ الصندوق أو البنك دائن
//
// التعديل يعدّل القيد نفسه، والحذف (من قائمة السندات) يحذف
// القيد معه — فلا تبقى قيود معلّقة بلا مستند.
// ============================================================

class VoucherFormPage extends StatefulWidget {
  const VoucherFormPage({
    super.key,
    required this.kind,
    this.voucher,
    this.scope = AccountingScope.none,
  });

  final VoucherKind kind;

  /// null = سند جديد، وإلا سند قائم للتعديل.
  final Voucher? voucher;

  /// مشروع المحاسب: يُثبَّت على السند ولا يمكن تغييره.
  final AccountingScope scope;

  @override
  State<VoucherFormPage> createState() => _VoucherFormPageState();
}

class _VoucherFormPageState extends State<VoucherFormPage> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final AccountingService _service = AccountingService();

  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _partyController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();
  final TextEditingController _checkController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();

  DateTime _date = DateTime.now();
  PaymentMethod _method = PaymentMethod.cash;
  String? _accountCode;
  String _projectId = '';
  String _projectCode = '';
  String _projectName = '';
  bool _saving = false;

  bool _loadingContext = false;
  bool _loadingItemTaxRate = false;
  double _projectTaxRate = 0;
  double _taxRate = 0;
  bool _hasItemTaxOverride = false;
  String? _itemTaxRateError;
  bool _applyTax = true;
  List<ProjectCashAccount> _projectCashAccounts = const <ProjectCashAccount>[];
  String _selectedCashAccountCode = '';
  ProjectPricingSummary? _pricingSummary;
  String _selectedPricingItemId = '';
  String _selectedPricingCategory = '';
  int _contextRequest = 0;
  int _itemTaxRequest = 0;

  bool get _isEditing => widget.voucher != null;

  @override
  void initState() {
    super.initState();

    final Voucher? voucher = widget.voucher;

    if (voucher == null && widget.scope.isScoped) {
      // المحاسب المربوط بمشروع: يُملأ المشروع تلقائيًا ويُقفل.
      _projectId = widget.scope.projectId;
      _projectCode = widget.scope.projectCode;
      _projectName = widget.scope.projectName;
    }

    if (voucher != null) {
      _date = voucher.date;
      _method = voucher.method;
      _accountCode =
          voucher.accountCode.isEmpty ? null : voucher.accountCode;
      _projectId = voucher.projectId;
      _projectCode = voucher.projectCode;
      _projectName = voucher.projectName;
      _amountController.text = _amountText(voucher.effectiveBaseAmount);
      _partyController.text = voucher.partyName;
      _descriptionController.text = voucher.description;
      _checkController.text = voucher.checkNumber;
      _notesController.text = voucher.notes;
      _taxRate = voucher.taxRate;
      _applyTax = voucher.taxRate > 0;
      _selectedCashAccountCode = voucher.cashAccountCode;
      _selectedPricingItemId = voucher.pricingItemId;
      if (ProjectPricingSummary.materialCategories.containsKey(voucher.pricingCategoryKey)) {
        _selectedPricingCategory = voucher.pricingCategoryKey;
      }
    }

    if (_projectId.isNotEmpty) {
      _loadProjectFinanceContext(_projectId);
    }
  }

  Future<void> _loadProjectFinanceContext(String projectId) async {
    final request = ++_contextRequest;
    ++_itemTaxRequest;
    final pid = projectId.trim();
    if (pid.isEmpty) {
      setState(() {
        _loadingContext = false;
        _loadingItemTaxRate = false;
        _projectTaxRate = 0;
        _taxRate = 0;
        _hasItemTaxOverride = false;
        _itemTaxRateError = null;
        _projectCashAccounts = const <ProjectCashAccount>[];
        _pricingSummary = null;
        _selectedCashAccountCode = '';
        _selectedPricingItemId = '';
      });
      return;
    }

    final isPayment = widget.kind == VoucherKind.payment;
    setState(() {
      _loadingContext = true;
      _loadingItemTaxRate = isPayment && _selectedPricingItemId.isNotEmpty;
      _itemTaxRateError = null;
      if (isPayment) {
        _taxRate = 0;
        _hasItemTaxOverride = false;
      }
      _pricingSummary = null;
      _projectCashAccounts = const [];
    });
    try {
      final projectTaxRate = await _service.loadProjectTaxRate(pid);
      final cashAccs = isPayment
          ? [await _service.ensureProjectCashBox(pid)]
          : await _service.loadProjectCashAccounts(projectId: pid);
      final pricing = isPayment
          ? await _service.loadProjectPricingSummary(
              pid,
              excludeVoucherId: widget.voucher?.id ?? '',
            )
          : null;

      var pricingItemId = _selectedPricingItemId;
      var pricingCategory = _selectedPricingCategory;
      if (pricing != null &&
          pricingItemId.isNotEmpty &&
          !pricing.lines.any((line) => line.id == pricingItemId)) {
        pricingItemId = '';
        pricingCategory = '';
      }

      double? itemTaxRate;
      String? itemTaxRateError;
      if (isPayment && pricingItemId.isNotEmpty) {
        try {
          itemTaxRate = await _service.loadProjectItemTaxRateOverride(
            projectId: pid,
            itemId: pricingItemId,
          );
        } catch (error) {
          itemTaxRateError = _itemTaxRateErrorFor(error);
        }
      }
      final preserveSavedRate = widget.voucher != null &&
          widget.voucher!.projectId == pid &&
          widget.voucher!.pricingItemId == pricingItemId;
      final fallbackRate = projectTaxRate > 0
          ? projectTaxRate
          : (preserveSavedRate ? widget.voucher!.taxRate : 0.0);
      final effectiveRate = itemTaxRateError != null ||
              (isPayment && pricingItemId.isEmpty && widget.voucher == null)
          ? 0.0
          : effectiveItemTaxRate(
              itemTaxRateOverride: itemTaxRate,
              projectDefaultRate: fallbackRate,
            );

      if (!mounted || request != _contextRequest) return;
      setState(() {
        _projectTaxRate = projectTaxRate;
        _taxRate = effectiveRate;
        _hasItemTaxOverride = itemTaxRate != null;
        _itemTaxRateError = itemTaxRateError;
        _loadingItemTaxRate = false;
        if (widget.voucher == null) {
          _applyTax = _taxRate > 0;
        }
        _projectCashAccounts = cashAccs;
        if (isPayment) {
          _selectedCashAccountCode = cashAccs.single.accountCode;
        } else if (_selectedCashAccountCode.isNotEmpty &&
            !cashAccs.any((account) =>
                account.accountCode == _selectedCashAccountCode)) {
          _selectedCashAccountCode = '';
        }
        _pricingSummary = pricing;
        _selectedPricingItemId = pricingItemId;
        _selectedPricingCategory = pricingCategory;
        _loadingContext = false;
      });
    } catch (_) {
      if (mounted && request == _contextRequest) {
        setState(() {
          _loadingContext = false;
          _loadingItemTaxRate = false;
        });
      }
    }
  }

  Future<void> _loadSelectedPricingItemTaxRate({
    bool resetTaxChoice = true,
  }) async {
    final request = ++_itemTaxRequest;
    final projectId = _projectId.trim();
    final itemId = _selectedPricingItemId.trim();
    if (widget.kind != VoucherKind.payment ||
        projectId.isEmpty ||
        itemId.isEmpty) {
      if (!mounted) return;
      setState(() {
        _loadingItemTaxRate = false;
        _hasItemTaxOverride = false;
        _itemTaxRateError = null;
        _taxRate = widget.kind == VoucherKind.payment ? 0 : _projectTaxRate;
        if (resetTaxChoice) _applyTax = _taxRate > 0;
      });
      return;
    }

    setState(() {
      _loadingItemTaxRate = true;
      _itemTaxRateError = null;
    });
    double? itemTaxRate;
    try {
      itemTaxRate = await _service.loadProjectItemTaxRateOverride(
        projectId: projectId,
        itemId: itemId,
      );
    } catch (error) {
      if (!mounted || request != _itemTaxRequest) return;
      setState(() {
        _loadingItemTaxRate = false;
        _hasItemTaxOverride = false;
        _itemTaxRateError = _itemTaxRateErrorFor(error);
        _taxRate = 0;
        if (resetTaxChoice) _applyTax = false;
      });
      return;
    }
    if (!mounted || request != _itemTaxRequest) return;

    final preserveSavedRate = widget.voucher != null &&
        widget.voucher!.projectId == projectId &&
        widget.voucher!.pricingItemId == itemId;
    final fallbackRate = _projectTaxRate > 0
        ? _projectTaxRate
        : (preserveSavedRate ? widget.voucher!.taxRate : 0.0);
    setState(() {
      _hasItemTaxOverride = itemTaxRate != null;
      _taxRate = effectiveItemTaxRate(
        itemTaxRateOverride: itemTaxRate,
        projectDefaultRate: fallbackRate,
      );
      _itemTaxRateError = null;
      _loadingItemTaxRate = false;
      if (resetTaxChoice) _applyTax = _taxRate > 0;
    });
  }

  @override
  void dispose() {
    _amountController.dispose();
    _partyController.dispose();
    _descriptionController.dispose();
    _checkController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  String _amountText(double value) {
    if (value == value.roundToDouble()) return value.toStringAsFixed(0);
    return value.toStringAsFixed(2);
  }

  TaxBreakdown get _taxBreakdown => computeTaxBreakdown(
        baseAmount: parseAmount(_amountController.text),
        taxRate: _taxRate,
        applyTax: _applyTax,
      );

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    final User? user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      AppWidgets.showError(context, 'انتهت جلسة الدخول، سجّل الدخول من جديد');
      return;
    }

    if (_loadingContext) {
      AppWidgets.showWarning(context, 'انتظر حتى يكتمل تحميل بيانات المشروع.');
      return;
    }
    if (widget.kind == VoucherKind.payment && _loadingItemTaxRate) {
      AppWidgets.showWarning(context, 'انتظر حتى يتم تحميل نسبة الضريبة للبند.');
      return;
    }
    if (widget.kind == VoucherKind.payment && _itemTaxRateError != null) {
      AppWidgets.showError(context, _itemTaxRateError!);
      return;
    }

    final TaxBreakdown breakdown = _taxBreakdown;

    if (widget.kind == VoucherKind.payment) {
      if (_projectId.trim().isEmpty) {
        AppWidgets.showWarning(
          context,
          'اختر المشروع للتحقق من مطابقة المصروف لتكاليف التسعيرة المعتمدة.',
        );
        return;
      }
      final String? pricingError = _pricingSummary?.validateExpense(
        amount: breakdown.totalAmount,
        lineId: _selectedPricingItemId,
        categoryKey: _selectedPricingCategory,
      ) ?? (_pricingSummary == null ? 'تعذر تحميل تكاليف المشروع. أعد المحاولة.' : null);
      if (pricingError != null) {
        AppWidgets.showWarning(context, pricingError);
        return;
      }
    }

    FocusScope.of(context).unfocus();
    setState(() => _saving = true);

    final FinanceAccount? account = financeAccountByCode(_accountCode);
    ProjectCashAccount? selectedVirtualCash;
    if (_method.isCash && _selectedCashAccountCode.isNotEmpty) {
      for (final ProjectCashAccount acc in _projectCashAccounts) {
        if (acc.accountCode == _selectedCashAccountCode) {
          selectedVirtualCash = acc;
          break;
        }
      }
    }
    ProjectPricingLine? selectedPricingLine;
    if (_selectedPricingItemId.isNotEmpty && _pricingSummary != null) {
      for (final ProjectPricingLine line in _pricingSummary!.lines) {
        if (line.id == _selectedPricingItemId &&
            line.categoryKey == _selectedPricingCategory) {
          selectedPricingLine = line;
          break;
        }
      }
    }

    final Voucher voucher = Voucher(
      id: widget.voucher?.id ?? '',
      kind: widget.kind,
      number: widget.voucher?.number ?? '',
      date: _date,
      amount: breakdown.totalAmount,
      method: _method,
      checkNumber: _checkController.text.trim(),
      partyName: _partyController.text.trim(),
      description: _descriptionController.text.trim(),
      accountCode: _accountCode ?? '',
      accountName: account?.name ?? '',
      projectId: _projectId,
      projectCode: _projectCode,
      projectName: _projectName,
      notes: _notesController.text.trim(),
      journalEntryId: widget.voucher?.journalEntryId ?? '',
      baseAmount: breakdown.baseAmount,
      taxRate: breakdown.taxRate,
      taxAmount: breakdown.taxAmount,
      cashAccountCode:
          selectedVirtualCash?.accountCode ?? (_method.isCash ? cashAccountCode : ''),
      cashAccountName:
          selectedVirtualCash?.accountName ?? (_method.isCash ? cashFinanceAccount.name : ''),
      pricingItemId: selectedPricingLine?.id ?? '',
      pricingItemName: selectedPricingLine?.name ?? '',
      pricingCategoryKey: selectedPricingLine?.categoryKey ?? '',
      pricingAllowedAmount: selectedPricingLine?.allowedAmount ??
          (_pricingSummary?.totalAllowed ?? 0),
    );

    try {
      final String userName = await currentAccountingUserName();

      if (_isEditing) {
        await _service.updateVoucher(
          voucher,
          userId: user.uid,
          userName: userName,
          projectId: widget.scope.projectId,
          projectCode: widget.scope.projectCode,
          projectName: widget.scope.projectName,
        );
        if (!mounted) return;
        AppWidgets.showSuccess(
          context,
          'تم تحديث ${widget.kind.title} وتحديث قيده في القيود اليومية',
        );
      } else {
        final String number = await _service.createVoucher(
          voucher,
          userId: user.uid,
          userName: userName,
          projectId: widget.scope.projectId,
          projectCode: widget.scope.projectCode,
          projectName: widget.scope.projectName,
        );
        if (!mounted) return;
        AppWidgets.showSuccess(
          context,
          'تم حفظ ${widget.kind.title} برقم $number وترحيله إلى القيود اليومية',
        );
      }

      Navigator.of(context).pop(true);
    } on AccountingException catch (error) {
      if (mounted) AppWidgets.showError(context, error.message);
    } catch (error) {
      if (mounted) {
        AppWidgets.showError(
          context,
          'تعذر حفظ السند: ${_friendlyError(error)}',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _itemTaxRateErrorFor(Object error) {
    if (error is AccountingException) return error.message;
    final String text = error.toString();
    if (text.contains('permission-denied')) {
      return 'لا توجد صلاحية لقراءة بيانات ضريبة البند.';
    }
    if (text.contains('unavailable')) {
      return 'تعذر الاتصال بالخدمة؛ تحقق من الشبكة وأعد المحاولة.';
    }
    return 'تعذر تحميل نسبة ضريبة البند. أعد المحاولة.';
  }

  String _friendlyError(Object error) {
    final String text = error.toString();
    if (text.contains('permission-denied')) {
      return 'لا توجد صلاحية للكتابة في قاعدة البيانات (firestore.rules)';
    }
    if (text.contains('unavailable')) {
      return 'تعذر الاتصال بالخدمة، تحقق من الشبكة وأعد المحاولة';
    }
    return text.replaceFirst('Exception: ', '');
  }

  @override
  Widget build(BuildContext context) {
    final String accountLabel = widget.kind == VoucherKind.receipt
        ? 'الحساب الدائن (مصدر المبلغ) *'
        : 'الحساب المدين (نوع المصروف) *';

    return AppScaffold(
      title: _isEditing
          ? 'تعديل ${widget.kind.title}'
          : '${widget.kind.title} جديد',
      child: AppPage(
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              AppPageHeader(
                title: _isEditing
                    ? 'تعديل ${widget.kind.title}'
                    : 'إضافة ${widget.kind.title}',
                subtitle: widget.scope.isScoped
                    ? 'سند يخصّ مشروع ${widget.scope.label}، ويُرحَّل '
                        'تلقائيًا إلى قيد يومية متوازن بمجرد الحفظ.'
                    : 'يُرقَّم السند تلقائيًا ويُرحَّل إلى قيد يومية متوازن '
                        'بمجرد الحفظ.',
                icon: voucherKindIcon(widget.kind),
              ),

              AppCard(
                color: voucherKindColor(widget.kind).withValues(alpha: 0.06),
                child: Row(
                  children: <Widget>[
                    Icon(
                      voucherKindIcon(widget.kind),
                      color: voucherKindColor(widget.kind),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _isEditing
                            ? 'رقم السند: ${widget.voucher!.number}'
                            : 'سيُحدَّد رقم ${widget.kind.title} تلقائيًا '
                                'عند الحفظ.',
                        style: AppTextStyles.body.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              AppSpacing.verticalLg,

              const AppSectionTitle(
                title: 'بيانات السند',
                icon: Icons.description_outlined,
              ),

              AppDateField(
                label: 'تاريخ السند *',
                value: _date,
                firstDate: DateTime(2000),
                lastDate: DateTime(DateTime.now().year + 2, 12, 31),
                onChanged: (value) {
                  if (value == null) return;
                  setState(() => _date = value);
                },
              ),

              AppSpacing.verticalMd,

              AppNumberField(
                controller: _amountController,
                label: _taxRate > 0 ? 'المبلغ الأساسي (قبل الضريبة) *' : 'المبلغ *',
                hint: '0.00',
                suffixText: 'ريال',
                prefixIcon: Icons.payments_outlined,
                onChanged: (_) => setState(() {}),
                validator: (value) {
                  if (parseAmount(value) <= 0) {
                    return 'أدخل مبلغًا أكبر من صفر';
                  }
                  return null;
                },
              ),

              if (_taxRate > 0 && !_loadingItemTaxRate) ...<Widget>[
                AppSpacing.verticalSm,
                AppCard(
                  color: AppColors.info.withValues(alpha: 0.06),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          _hasItemTaxOverride
                              ? 'تطبيق ضريبة البند (${_taxRate.toStringAsFixed(1)}%)'
                              : 'تطبيق ضريبة المشروع الافتراضية (${_taxRate.toStringAsFixed(1)}%)',
                          style: AppTextStyles.body
                              .copyWith(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          _hasItemTaxOverride
                              ? 'هذه النسبة خاصة بالبند المحدد من مدير التكلفة والإنتاج.'
                              : widget.kind == VoucherKind.payment
                                  ? 'لا توجد نسبة خاصة لهذا البند؛ تُستخدم نسبة المشروع الافتراضية.'
                                  : 'تُستخدم النسبة الافتراضية المحددة للمشروع.',
                        ),
                        value: _applyTax,
                        onChanged:
                            _saving || _loadingContext || _loadingItemTaxRate
                                ? null
                                : (v) => setState(() => _applyTax = v),
                      ),
                      if (_applyTax) ...<Widget>[
                        const Divider(height: 12),
                        AccountingInfoRow(
                          label: 'مبلغ الضريبة (${_taxRate.toStringAsFixed(1)}%)',
                          value: formatMoneyWithCurrency(
                              _taxBreakdown.taxAmount),
                          icon: Icons.percent,
                        ),
                        AccountingInfoRow(
                          label: 'الإجمالي شامل الضريبة',
                          value: formatMoneyWithCurrency(
                              _taxBreakdown.totalAmount),
                          icon: Icons.calculate_outlined,
                          valueColor: AppColors.primary,
                        ),
                      ],
                    ],
                  ),
                ),
              ],

              if (_loadingItemTaxRate) ...<Widget>[
                AppSpacing.verticalSm,
                const AppCard(
                  child: Row(
                    children: <Widget>[
                      SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      SizedBox(width: 10),
                      Text('جاري تحميل نسبة ضريبة البند...'),
                    ],
                  ),
                ),
              ] else if (widget.kind == VoucherKind.payment &&
                  _itemTaxRateError != null) ...<Widget>[
                AppSpacing.verticalSm,
                AppCard(
                  color: AppColors.danger.withValues(alpha: 0.08),
                  child: Row(
                    children: <Widget>[
                      const Icon(Icons.error_outline, color: AppColors.danger),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _itemTaxRateError!,
                          style: AppTextStyles.small
                              .copyWith(color: AppColors.danger),
                        ),
                      ),
                      TextButton(
                        onPressed: _saving || _loadingContext
                            ? null
                            : () => _loadSelectedPricingItemTaxRate(),
                        child: const Text('إعادة المحاولة'),
                      ),
                    ],
                  ),
                ),
              ] else if (widget.kind == VoucherKind.payment &&
                  _selectedPricingItemId.isNotEmpty &&
                  _hasItemTaxOverride &&
                  _taxRate == 0) ...<Widget>[
                AppSpacing.verticalSm,
                AppCard(
                  color: AppColors.info.withValues(alpha: 0.06),
                  child: const Text(
                    'نسبة ضريبة هذا البند 0%؛ لن تُضاف ضريبة على سند الصرف.',
                    style: AppTextStyles.bodySecondary,
                  ),
                ),
              ],

              AppSpacing.verticalMd,

              DropdownButtonFormField<PaymentMethod>(
                key: ValueKey<String>('voucher-method-${_method.key}'),
                initialValue: _method,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'طريقة الدفع *',
                  prefixIcon: Icon(Icons.account_balance_wallet_outlined),
                ),
                items: PaymentMethod.values.map((method) {
                  return DropdownMenuItem<PaymentMethod>(
                    value: method,
                    child: Text(method.label),
                  );
                }).toList(),
                onChanged: _saving
                    ? null
                    : (value) {
                        if (value == null) return;
                        setState(() => _method = value);
                      },
              ),

              if (_method == PaymentMethod.cash &&
                  _projectCashAccounts.isNotEmpty) ...<Widget>[
                AppSpacing.verticalMd,
                DropdownButtonFormField<String>(
                  key: ValueKey<String>(
                      'voucher-cash-acc-$_selectedCashAccountCode'),
                  initialValue: _selectedCashAccountCode,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'حساب الصندوق',
                    prefixIcon: Icon(Icons.savings_outlined),
                  ),
                  items: <DropdownMenuItem<String>>[
                    if (widget.kind == VoucherKind.receipt)
                      const DropdownMenuItem<String>(
                      value: '',
                      child: Text('1000 — الصندوق الرئيسي (النقدية)'),
                    ),
                    for (final ProjectCashAccount acc in _projectCashAccounts)
                      DropdownMenuItem<String>(
                        value: acc.accountCode,
                        child: Text(acc.label),
                      ),
                  ],
                  onChanged: _saving || widget.kind == VoucherKind.payment
                      ? null
                      : (v) => setState(
                          () => _selectedCashAccountCode = v ?? ''),
                ),
              ],

              if (_method == PaymentMethod.check) ...<Widget>[
                AppSpacing.verticalMd,
                AppTextField(
                  controller: _checkController,
                  label: 'رقم الشيك *',
                  prefixIcon: Icons.pin_outlined,
                  keyboardType: TextInputType.number,
                  validator: (value) {
                    if (_method != PaymentMethod.check) return null;
                    if ((value ?? '').trim().isEmpty) {
                      return 'أدخل رقم الشيك';
                    }
                    return null;
                  },
                ),
              ],

              AppSpacing.verticalMd,

              AppTextField(
                controller: _partyController,
                label: '${widget.kind.partyLabel} *',
                hint: widget.kind == VoucherKind.receipt
                    ? 'اسم الدافع أو الجهة'
                    : 'اسم المستفيد',
                prefixIcon: Icons.person_outline,
                validator: (value) {
                  if ((value ?? '').trim().isEmpty) {
                    return 'اسم الجهة مطلوب';
                  }
                  return null;
                },
              ),

              AppSpacing.verticalMd,

              AppTextField(
                controller: _descriptionController,
                label: 'البيان *',
                hint: 'وصف موجز للمبلغ',
                prefixIcon: Icons.notes_outlined,
                maxLines: 2,
                validator: (value) {
                  if ((value ?? '').trim().isEmpty) {
                    return 'بيان السند مطلوب';
                  }
                  return null;
                },
              ),

              AppSpacing.verticalMd,

              DropdownButtonFormField<String>(
                key: ValueKey<String>('voucher-account-${_accountCode ?? ''}'),
                initialValue: _accountCode,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: accountLabel,
                  prefixIcon: const Icon(Icons.account_tree_outlined),
                ),
                hint: const Text('اختر الحساب من دليل الحسابات'),
                items: voucherCounterAccounts.map((account) {
                  return DropdownMenuItem<String>(
                    value: account.code,
                    child: Text(
                      account.label,
                      overflow: TextOverflow.ellipsis,
                    ),
                  );
                }).toList(),
                onChanged: _saving
                    ? null
                    : (value) => setState(() => _accountCode = value),
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'اختر الحساب المقابل للسند';
                  }
                  return null;
                },
              ),

              AppSpacing.verticalMd,

              AccountingProjectField(
                projectId: _projectId,
                projectCode: _projectCode,
                projectName: _projectName,
                enabled: !_saving && !widget.scope.isScoped,
                allowNoProject:
                    !widget.scope.isScoped && widget.kind == VoucherKind.receipt,
                label: widget.scope.isScoped
                    ? 'المشروع (مثبت على مشروعك)'
                    : (widget.kind == VoucherKind.payment
                        ? 'المشروع * (مطلوب للتحقق من التسعيرة)'
                        : 'المشروع (اختياري)'),
                onChanged: (id, code, name) {
                  setState(() {
                    _projectId = id;
                    _projectCode = code;
                    _projectName = name;
                    _selectedCashAccountCode = '';
                    _selectedPricingItemId = '';
                    _selectedPricingCategory = '';
                    _projectTaxRate = 0;
                    _taxRate = 0;
                    _hasItemTaxOverride = false;
                    _itemTaxRateError = null;
                    _loadingItemTaxRate = false;
                  });
                  _loadProjectFinanceContext(id);
                },
              ),

              if (widget.kind == VoucherKind.payment &&
                  _projectId.isNotEmpty) ...<Widget>[
                AppSpacing.verticalMd,
                _pricingControlCard(),
              ],

              AppSpacing.verticalMd,

              AppTextField(
                controller: _notesController,
                label: 'ملاحظات (اختياري)',
                prefixIcon: Icons.edit_note_outlined,
                maxLines: 2,
              ),

              AppSpacing.verticalLg,

              _entryPreviewCard(),

              AppSpacing.verticalLg,

              AppButton(
                text: _isEditing
                    ? 'حفظ التعديلات'
                    : 'حفظ ${widget.kind.title}',
                icon: Icons.save_outlined,
                expanded: true,
                loading: _saving,
                onPressed: _saving || _loadingContext || _loadingItemTaxRate
                    ? null
                    : _save,
              ),

              AppSpacing.verticalMd,

              AppOutlinedButton(
                text: 'إلغاء',
                expanded: true,
                onPressed: _saving
                    ? null
                    : () => Navigator.of(context).maybePop(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _pricingControlCard() {
    if (_loadingContext) {
      return const AppCard(
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            SizedBox(width: 10),
            Text('جاري التحقق من تسعيرة المشروع...'),
          ],
        ),
      );
    }

    final summary = _pricingSummary;
    if (summary == null) {
      return TextButton(
        onPressed: () => _loadProjectFinanceContext(_projectId),
        child: const Text('تعذر تحميل التكاليف — إعادة المحاولة'),
      );
    }
    final itemNames = {for (final line in summary.lines) line.id: line.name};
    final selectedLines = summary.lines.where((line) => line.id == _selectedPricingItemId);

    if (!summary.hasPricing) {
      return AppCard(
        color: AppColors.danger.withValues(alpha: 0.08),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Icon(Icons.error_outline, color: AppColors.danger),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'لا توجد تسعيرة معتمدة لهذا المشروع بعد. يجب أن تكون المصروفات '
                'بموجب التكاليف في التسعيرة قبل صرف أي مبلغ.',
                style: AppTextStyles.small.copyWith(color: AppColors.danger),
              ),
            ),
          ],
        ),
      );
    }

    return AppCard(
      color: AppColors.qualityCostManager.withValues(alpha: 0.05),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const Row(
            children: <Widget>[
              Icon(Icons.price_check_outlined,
                  color: AppColors.qualityCostManager),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'مطابقة المصروف لتسعيرة المشروع',
                  style: AppTextStyles.cardTitle,
                ),
              ),
            ],
          ),
          AppSpacing.verticalSm,
          DropdownButtonFormField<String>(
            key: ValueKey('pricing-item-$_selectedPricingItemId'),
            initialValue: _selectedPricingItemId.isEmpty ? null : _selectedPricingItemId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'بند المشروع *'),
            items: [
              for (final item in itemNames.entries)
                DropdownMenuItem(value: item.key, child: Text(item.value, overflow: TextOverflow.ellipsis)),
            ],
            validator: (value) => value == null ? 'اختر بند المشروع' : null,
            onChanged: _saving || _loadingContext
                ? null
                : (value) {
                    setState(() {
                      _selectedPricingItemId = value ?? '';
                      _selectedPricingCategory = '';
                      _taxRate = value?.isNotEmpty == true ? _projectTaxRate : 0;
                      _hasItemTaxOverride = false;
                      _itemTaxRateError = null;
                      _loadingItemTaxRate = value?.isNotEmpty == true;
                      _applyTax = _taxRate > 0;
                    });
                    _loadSelectedPricingItemTaxRate();
                  },
          ),
          AppSpacing.verticalSm,
          DropdownButtonFormField<String>(
            key: ValueKey('pricing-category-$_selectedPricingItemId-$_selectedPricingCategory'),
            initialValue: _selectedPricingCategory.isEmpty ? null : _selectedPricingCategory,
            decoration: const InputDecoration(labelText: 'نوع الصرف *'),
            items: [
              for (final entry in ProjectPricingSummary.materialCategories.entries)
                DropdownMenuItem(value: entry.key, child: Text(entry.value)),
            ],
            validator: (value) => value == null ? 'حدد نوع الصرف' : null,
            onChanged: _saving || _selectedPricingItemId.isEmpty ? null :
                (value) => setState(() => _selectedPricingCategory = value ?? ''),
          ),
          for (final line in selectedLines)
            if (line.categoryKey == _selectedPricingCategory)
              AccountingInfoRow(
                label: 'المتبقي المسموح للبند والنوع',
                value: formatMoneyWithCurrency(line.remainingAmount),
                icon: Icons.verified_outlined,
              ),
        ],
      ),
    );
  }

  Widget _entryPreviewCard() {
    final FinanceAccount? selected = financeAccountByCode(_accountCode);
    ProjectCashAccount? selectedVirtualCash;
    if (_method.isCash && _selectedCashAccountCode.isNotEmpty) {
      for (final ProjectCashAccount acc in _projectCashAccounts) {
        if (acc.accountCode == _selectedCashAccountCode) {
          selectedVirtualCash = acc;
          break;
        }
      }
    }
    final FinanceAccount cashOrBank = _method.isCash
        ? (selectedVirtualCash != null
            ? FinanceAccount(
                code: selectedVirtualCash.accountCode,
                name: selectedVirtualCash.accountName,
                kind: FinanceAccountKind.asset,
              )
            : cashFinanceAccount)
        : bankFinanceAccount;
    final String counterName = selected?.name ?? 'الحساب المختار';
    final double amount = _taxBreakdown.totalAmount;

    final bool receipt = widget.kind == VoucherKind.receipt;

    return AppCard(
      color: AppColors.background,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(
                Icons.account_tree_outlined,
                size: 20,
                color: AppColors.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'القيد المحاسبي المتوقع',
                  style: AppTextStyles.cardTitle.copyWith(fontSize: 14),
                ),
              ),
              AccountingBadge(
                label: 'متوازن',
                color: AppColors.success,
                icon: Icons.check_circle_outline,
              ),
            ],
          ),
          const SizedBox(height: 10),
          AccountingInfoRow(
            label: 'مدين',
            value: receipt ? cashOrBank.name : counterName,
            icon: Icons.arrow_downward,
            valueColor: AppColors.success,
          ),
          AccountingInfoRow(
            label: 'دائن',
            value: receipt ? counterName : cashOrBank.name,
            icon: Icons.arrow_upward,
            valueColor: AppColors.danger,
          ),
          const Divider(height: 18),
          Row(
            children: <Widget>[
              Text(
                'المبلغ',
                style: AppTextStyles.bodySecondary,
              ),
              const Spacer(),
              Text(
                formatMoneyWithCurrency(amount),
                style: AppTextStyles.cardTitle.copyWith(
                  color: AppColors.primary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
