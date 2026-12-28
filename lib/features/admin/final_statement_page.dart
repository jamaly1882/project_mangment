import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/costs.dart';
import '../../core/utils/hijri_date.dart';
import '../../core/widgets/app_widgets.dart';
import 'final_statement_pdf.dart';

// =============================================================
// المستخلص النهائي (مخالصة ختامية) — مدير إدارة المشاريع
// =============================================================
// تُفتح بعد اختيار المشروع من أيقونة «مستخلص نهائي» في لوحة مدير
// إدارة المشاريع: تقرأ بنود المشروع (الكمية التعاقدية والسعر
// والمنفذ حتى تاريخه) وتُظهر ملفًا مشابهًا للنموذج الورقي
// (جدول البنود + بيان البدلات والخصميات + التواقيع) مع طباعته PDF.
// لا يُعدّل أي بيانات: المستخلص عرض وطباعة فقط.
// =============================================================

class FinalStatementPage extends StatefulWidget {
  const FinalStatementPage({
    super.key,
    required this.projectId,
    required this.projectName,
    required this.projectCode,
    required this.governorateName,
  });

  final String projectId;
  final String projectName;
  final String projectCode;
  final String governorateName;

  @override
  State<FinalStatementPage> createState() => _FinalStatementPageState();
}

class _FinalStatementPageState extends State<FinalStatementPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  bool _loading = true;
  String? _error;

  final TextEditingController _doneDateController = TextEditingController();
  final TextEditingController _supervisionController =
      TextEditingController(text: '3');
  final TextEditingController _maintenanceController =
      TextEditingController(text: '5');
  final TextEditingController _advanceController =
      TextEditingController(text: '20');
  final TextEditingController _previousFromController =
      TextEditingController(text: '0');
  final TextEditingController _previousToController =
      TextEditingController(text: '0');
  final TextEditingController _otherDeductionsController =
      TextEditingController(text: '0');

  List<FinalStatementItem> _items = <FinalStatementItem>[];

  @override
  void initState() {
    super.initState();
    _doneDateController.text = HijriDate.formatDate(DateTime.now());
    _load();
  }

  @override
  void dispose() {
    _doneDateController.dispose();
    _supervisionController.dispose();
    _maintenanceController.dispose();
    _advanceController.dispose();
    _previousFromController.dispose();
    _previousToController.dispose();
    _otherDeductionsController.dispose();
    super.dispose();
  }

  double _toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse((value ?? '').toString().trim()) ?? 0;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs =
          await _firestore
              .collection('items')
              .where('projectId', isEqualTo: widget.projectId)
              .get()
              .then((snapshot) => snapshot.docs);

      final List<Map<String, dynamic>> records = docs
          .map((doc) => doc.data())
          .where((data) => ((data['status'] ?? 'active').toString() != 'deleted'))
          .toList()
        ..sort((a, b) {
          final String codeA = (a['code'] ?? '').toString().trim();
          final String codeB = (b['code'] ?? '').toString().trim();
          final int? numA = int.tryParse(codeA);
          final int? numB = int.tryParse(codeB);
          if (numA != null && numB != null) return numA.compareTo(numB);
          if (codeA.isEmpty && codeB.isEmpty) {
            return (a['name'] ?? '')
                .toString()
                .compareTo((b['name'] ?? '').toString());
          }
          if (numA != null) return -1;
          if (numB != null) return 1;
          return codeA.compareTo(codeB);
        });

      if (!mounted) return;
      setState(() {
        _items = <FinalStatementItem>[
          for (var i = 0; i < records.length; i++)
            FinalStatementItem(
              index: i + 1,
              name: (records[i]['name'] ?? '').toString().trim(),
              unit: (records[i]['unit'] ?? '').toString().trim(),
              contractQuantity: _toDouble(records[i]['contractQuantity']),
              unitPrice: _toDouble(records[i]['unitPrice']),
              executedQuantity: _toDouble(records[i]['executedQuantity']),
            ),
        ];
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = 'تعذر تحميل بنود المشروع: $error';
        _loading = false;
      });
    }
  }

  // ============================================================
  // قراءة المعايير وحساب المستخلص
  // ============================================================

  double _num(TextEditingController controller, double fallback) {
    final double? value =
        double.tryParse(controller.text.trim().replaceAll('٫', '.'));
    return value == null || value < 0 ? fallback : value;
  }

  int _int(TextEditingController controller) {
    final int? value = int.tryParse(controller.text.trim());
    return value == null || value < 0 ? 0 : value;
  }

  FinalStatementData _buildData() {
    return FinalStatementData(
      projectName: widget.projectName,
      projectCode: widget.projectCode,
      governorateName: widget.governorateName,
      doneDateText: _doneDateController.text.trim().isEmpty
          ? HijriDate.formatDate(DateTime.now())
          : _doneDateController.text.trim(),
      supervisionPercent: _num(_supervisionController, 3),
      maintenancePercent: _num(_maintenanceController, 5),
      advancePercent: _num(_advanceController, 20),
      otherDeductions: _num(_otherDeductionsController, 0),
      previousFrom: _int(_previousFromController),
      previousTo: _int(_previousToController),
      items: _items,
    );
  }

  Future<void> _openPdfPreview() async {
    final FinalStatementData data = _buildData();
    try {
      await Navigator.push<void>(
        context,
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            appBar: AppBar(
              title: AppBarBrandTitle('معاينة المستخلص النهائي'),
            ),
            body: PdfPreview(
              pdfFileName:
                  'final_statement_${widget.projectCode.isEmpty ? widget.projectId : widget.projectCode}.pdf',
              canChangeOrientation: false,
              canChangePageFormat: false,
              initialPageFormat: PdfPageFormat.a4.landscape,
              build: (_) => buildFinalStatementPdf(data),
            ),
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('تعذر فتح معاينة المستخلص: $error',
            textDirection: TextDirection.rtl),
        backgroundColor: AppColors.danger,
      ));
    }
  }

  // ============================================================
  // الواجهة
  // ============================================================

  @override
  Widget build(BuildContext context) {
    final FinalStatementData data = _buildData();

    return AppScaffold(
      title: 'مستخلص نهائي',
      showBackButton: true,
      child: AppPage(
        child: _loading
            ? const AppLoading(message: 'جاري تحميل بنود المشروع...')
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  AppPageHeader(
                    title: widget.projectName.trim().isEmpty
                        ? 'المستخلص النهائي'
                        : 'المستخلص النهائي — ${widget.projectName}',
                    subtitle:
                        'ملف مشابه للنموذج الختامي: بنود العقد بأسعارها '
                        'والمنفذ حتى تاريخه، وبيان البدلات والخصميات '
                        'والمبلغ المستحق — عرض وطباعة فقط دون تعديل البيانات.',
                    icon: Icons.request_quote_outlined,
                  ),
                  AppSpacing.verticalMd,

                  // معايير المستخلص (النسب قابلة للتعديل قبل الطباعة).
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text('معايير المستخلص', style: AppTextStyles.sectionTitle),
                        AppSpacing.verticalSm,
                        _buildFields(),
                      ],
                    ),
                  ),
                  AppSpacing.verticalMd,

                  // بيان المبالغ كما ستظهر في الملف.
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text('بيان المستحق', style: AppTextStyles.sectionTitle),
                        AppSpacing.verticalSm,
                        _buildSummaryRow(
                          'عدد بنود العقد في المستخلص',
                          '${_items.length} بندًا',
                        ),
                        _buildSummaryRow(
                          'الأعمال المنجزة حتى التاريخ المحدد',
                          ProjectCosts.formatMoney(data.doneTotal),
                        ),
                        _buildSummaryRow(
                          'بدل الإشراف (${_percentText(data.supervisionPercent)})',
                          ProjectCosts.formatMoney(data.supervisionAmount),
                        ),
                        _buildSummaryRow(
                          'الإجمالي قبل الخصميات',
                          ProjectCosts.formatMoney(data.grossTotal),
                        ),
                        _buildSummaryRow(
                          'إجمالي الخصميات (ضمان الصيانة والدفعة المقدمة '
                              'والمستخلصات السابقة وأخرى)',
                          ProjectCosts.formatMoney(data.totalDeductions),
                        ),
                        _buildSummaryRow(
                          'إجمالي المبلغ المستحق للمقاول',
                          ProjectCosts.formatMoney(data.netPayable),
                          highlight: true,
                        ),
                        if (widget.projectCode.trim().isNotEmpty)
                          _buildSummaryRow(
                            'رقم المشروع',
                            widget.projectCode.trim(),
                          ),
                      ],
                    ),
                  ),
                  AppSpacing.verticalMd,

                  AppButton(
                    label: 'عرض الملف وطباعته (PDF)',
                    icon: Icons.picture_as_pdf_outlined,
                    expanded: true,
                    onPressed: _items.isEmpty ? null : _openPdfPreview,
                  ),
                  AppSpacing.verticalSm,
                  Text(
                    'المستخلص عرض وطباعة فقط: لا يعدّل بنود المشروع ولا '
                    'كمياته المنفذة ولا أي بيانات محفوظة. المستخلصات السابقة '
                    'وأسعار أوامر التغيير تظهر صفرًا و«—» حتى توفر سجلاتها.',
                    style: AppTextStyles.small,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildFields() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _buildField(
          controller: _doneDateController,
          label: 'تاريخ الأعمال المنجزة (هجري)',
          hint: 'مثال: ${HijriDate.formatDate(DateTime.now())}',
        ),
        AppSpacing.verticalSm,
        Row(
          children: <Widget>[
            Expanded(
              child: _buildField(
                controller: _supervisionController,
                label: 'بدل الإشراف %',
                hint: '3',
                keyboardType: const TextInputType.numberWithOptions(
                    decimal: true),
              ),
            ),
            AppSpacing.horizontalSm,
            Expanded(
              child: _buildField(
                controller: _maintenanceController,
                label: 'ضمان الصيانة %',
                hint: '5',
                keyboardType: const TextInputType.numberWithOptions(
                    decimal: true),
              ),
            ),
            AppSpacing.horizontalSm,
            Expanded(
              child: _buildField(
                controller: _advanceController,
                label: 'الدفعة المقدمة %',
                hint: '20',
                keyboardType: const TextInputType.numberWithOptions(
                    decimal: true),
              ),
            ),
          ],
        ),
        AppSpacing.verticalSm,
        Row(
          children: <Widget>[
            Expanded(
              child: _buildField(
                controller: _previousFromController,
                label: 'المستخلصات السابقة من',
                hint: '0',
                keyboardType: TextInputType.number,
              ),
            ),
            AppSpacing.horizontalSm,
            Expanded(
              child: _buildField(
                controller: _previousToController,
                label: 'إلى',
                hint: '0',
                keyboardType: TextInputType.number,
              ),
            ),
            AppSpacing.horizontalSm,
            Expanded(
              child: _buildField(
                controller: _otherDeductionsController,
                label: 'خصميات أخرى',
                hint: '0',
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildField({
    required TextEditingController controller,
    required String label,
    required String hint,
    TextInputType? keyboardType,
  }) {
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
    );
  }

  Widget _buildSummaryRow(
    String label,
    String value, {
    bool highlight = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: Text(
              label,
              style: highlight
                  ? AppTextStyles.body.copyWith(fontWeight: FontWeight.bold)
                  : AppTextStyles.bodySecondary,
            ),
          ),
          Text(
            value,
            style: highlight
                ? AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.bold,
                    color: AppColors.success,
                  )
                : AppTextStyles.body,
          ),
        ],
      ),
    );
  }
}

String _percentText(double percent) {
  final String text = percent == percent.roundToDouble()
      ? percent.round().toString()
      : ProjectCosts.formatNumber(percent);
  return '$text%';
}
