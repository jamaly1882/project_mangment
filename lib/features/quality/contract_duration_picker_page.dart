import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/costs.dart';
import '../../core/widgets/app_widgets.dart';
import 'set_item_contract_duration_page.dart';

// ============================================================
// صفحة «إضافة المدة الزمنية» — اختيار بند من بنود المشروع
// ============================================================
// تُفتح من أيقونة «إضافة المدة الزمنية» في صفحة بنود المشروع
// (مدير التكلفة والإنتاج)، وتعرض بنود المشروع لاختيار بند واحد،
// ثم تُفتح صفحة المدة الزمنية للعقد لهذا البند وحده.
// ============================================================

class ContractDurationPickerPage extends StatefulWidget {
  const ContractDurationPickerPage({
    super.key,
    required this.projectId,
    this.projectName = '',
    this.showCostsAfterSave = false,
  });

  final String projectId;
  final String projectName;

  /// عند الحفظ يُفتح محرّر تكاليف البند مباشرة (مسار تحديد المدة ثم التكلفة).
  final bool showCostsAfterSave;

  @override
  State<ContractDurationPickerPage> createState() =>
      _ContractDurationPickerPageState();
}

class _ContractDurationPickerPageState
    extends State<ContractDurationPickerPage> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _listScrollController = ScrollController();

  String _search = '';
  String _filter = 'all'; // all | pending | set

  @override
  void dispose() {
    _searchController.dispose();
    _listScrollController.dispose();
    super.dispose();
  }

  double _toDouble(dynamic value) => ProjectCosts.nonNegative(value);
  String _fmt(double value) => ProjectCosts.formatNumber(value);

  String _text(dynamic value, {String fallback = ''}) {
    final String text = value?.toString().trim() ?? '';
    return text.isEmpty ? fallback : text;
  }

  /// فتح صفحة المدة الزمنية للبند المختار.
  Future<void> _openItemDuration(
    String itemId,
    String itemName,
    bool hasDuration,
  ) async {
    final bool? saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute<bool>(
        builder: (_) => SetItemContractDurationPage(
          projectId: widget.projectId,
          itemId: itemId,
          projectName: widget.projectName,
          openCostsAfterSave: widget.showCostsAfterSave,
          openDetailsAfterSave: true,
        ),
      ),
    );

    if (!mounted || saved != true) return;

    AppWidgets.showSuccess(
      context,
      hasDuration
          ? 'تم تحديث المدة الزمنية للبند: $itemName'
          : 'تمت إضافة المدة الزمنية للبند: $itemName',
    );
  }

  static int? _serialOf(Map<String, dynamic> data) {
    final dynamic serial = data['serialNumber'];
    if (serial is num && serial > 0) return serial.toInt();
    return int.tryParse(_staticText(data['code']));
  }

  static String _staticText(dynamic value) => value?.toString().trim() ?? '';

  static DateTime _createdAt(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return DateTime(2000);
  }

  static int _compare(
    QueryDocumentSnapshot<Map<String, dynamic>> a,
    QueryDocumentSnapshot<Map<String, dynamic>> b,
  ) {
    final int? sa = _serialOf(a.data());
    final int? sb = _serialOf(b.data());
    if (sa != null && sb != null && sa != sb) return sa.compareTo(sb);
    if (sa != null && sb == null) return -1;
    if (sa == null && sb != null) return 1;
    return _createdAt(a.data()['createdAt']).compareTo(
          _createdAt(b.data()['createdAt']),
        );
  }

  @override
  Widget build(BuildContext context) {
    final String displayProject = widget.projectName.trim();

    return AppScaffold(
      title: 'إضافة المدة الزمنية',
      showBackButton: true,
      child: AppPage(
        // القائمة تستخدم Expanded وListView داخل Column؛ تحتاج ارتفاعًا
        // مقيدًا بدل SingleChildScrollView حتى تظهر البنود دون خطأ تخطيط.
        scrollable: false,
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('items')
              .where('projectId', isEqualTo: widget.projectId)
              .snapshots(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData) {
              return const AppLoading(message: 'جاري تحميل بنود المشروع...');
            }

            if (snapshot.hasError) {
              return AppError(
                message: 'تعذر تحميل بنود المشروع:\n${snapshot.error}',
              );
            }

            final List<QueryDocumentSnapshot<Map<String, dynamic>>> allDocs =
                List<QueryDocumentSnapshot<Map<String, dynamic>>>.from(
              snapshot.data?.docs ??
                  <QueryDocumentSnapshot<Map<String, dynamic>>>[],
            )..sort(_compare);

            final Widget header = AppPageHeader(
              title: 'إضافة المدة الزمنية — اختر البند',
              subtitle: displayProject.isEmpty
                  ? 'اختر البند من بنود المشروع لتظهر صفحة المدة الزمنية '
                      'فتُدخل عدد الأيام وتُحفظ للعقد.'
                  : 'المشروع: $displayProject — اختر البند لتظهر صفحة المدة '
                      'الزمنية وتُدخل عدد أيام العقد.',
              icon: Icons.timelapse_outlined,
            );

            if (allDocs.isEmpty) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  header,
                  const SizedBox(height: 24),
                  const Expanded(
                    child: AppEmpty(
                      icon: Icons.upload_file_outlined,
                      title: 'لا توجد بنود لهذا المشروع بعد',
                      message:
                          'يستورد مدير إدارة المشاريع بنود المشروع، ثم تظهر '
                          'هنا لاختيار البند وإضافة المدة الزمنية للعقد.',
                    ),
                  ),
                ],
              );
            }

            final int setCount = allDocs
                .where(
                  (QueryDocumentSnapshot<Map<String, dynamic>> doc) =>
                      _toDouble(doc.data()['durationDays']) > 0,
                )
                .length;
            final int pendingCount = allDocs.length - setCount;

            final String query = _search.trim().toLowerCase();
            final List<QueryDocumentSnapshot<Map<String, dynamic>>> filtered =
                allDocs.where((doc) {
              final Map<String, dynamic> data = doc.data();
              final bool hasDuration = _toDouble(data['durationDays']) > 0;

              if (_filter == 'pending' && hasDuration) return false;
              if (_filter == 'set' && !hasDuration) return false;
              if (query.isEmpty) return true;

              return _text(data['name']).toLowerCase().contains(query) ||
                  _text(data['code']).toLowerCase().contains(query) ||
                  _text(data['unit']).toLowerCase().contains(query);
            }).toList();

            // سطح تمرير واحد: الرأس والبحث والمرشحات ثم قائمة البنود،
            // حتى لا تحجز الأجزاء الثابتة ارتفاعَ الشاشة على الهاتف
            // (كعند فتح لوحة مفاتيح البحث) فتنكمش القائمة أو تختفي.
            return Scrollbar(
              controller: _listScrollController,
              thumbVisibility: true,
              trackVisibility: true,
              thickness: 8,
              child: CustomScrollView(
                controller: _listScrollController,
                slivers: <Widget>[
                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        header,
                        AppSpacing.verticalMd,
                        AppTextField(
                          controller: _searchController,
                          label: 'البحث عن بند',
                          hint: 'ابحث باسم البند أو رقمه أو الوحدة',
                          prefixIcon: Icons.search,
                          onChanged: (String value) =>
                              setState(() => _search = value),
                        ),
                        AppSpacing.verticalSm,
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: <Widget>[
                            ChoiceChip(
                              label: Text('الكل (${allDocs.length})'),
                              selected: _filter == 'all',
                              onSelected: (_) => setState(() => _filter = 'all'),
                            ),
                            ChoiceChip(
                              label: Text('بانتظار المدة ($pendingCount)'),
                              selected: _filter == 'pending',
                              onSelected: (_) => setState(() => _filter = 'pending'),
                            ),
                            ChoiceChip(
                              label: Text('محددة المدة ($setCount)'),
                              selected: _filter == 'set',
                              onSelected: (_) => setState(() => _filter = 'set'),
                            ),
                          ],
                        ),
                        AppSpacing.verticalMd,
                      ],
                    ),
                  ),
                  if (filtered.isEmpty)
                    const SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.only(top: 24),
                        child: AppEmpty(
                          icon: Icons.search_off,
                          message: 'لا توجد بنود مطابقة.',
                        ),
                      ),
                    )
                  else
                    SliverList.separated(
                            itemCount: filtered.length,
                            separatorBuilder: (_, __) => AppSpacing.verticalSm,
                            itemBuilder: (context, index) {
                              final doc = filtered[index];
                              final Map<String, dynamic> data = doc.data();

                              final String name = _text(
                                data['name'],
                                fallback: 'بند بدون اسم',
                              );
                              final String code = _text(
                                data['code'],
                                fallback: '${index + 1}',
                              );
                              final String unit = _text(data['unit']);
                              final double quantity =
                                  _toDouble(data['contractQuantity']);
                              final int durationDays =
                                  _toDouble(data['durationDays']).round();
                              final bool hasDuration = durationDays > 0;

                              return _DurationItemTile(
                                code: code,
                                name: name,
                                unit: unit,
                                quantity: quantity,
                                durationDays: durationDays,
                                hasDuration: hasDuration,
                                formatNumber: _fmt,
                                onTap: () => _openItemDuration(
                                  doc.id,
                                  name,
                                  hasDuration,
                                ),
                              );
                            },
                          ),
                    ],
                  ),
                );
          },
        ),
      ),
    );
  }
}

// =============================================================
// بطاقة بند قابلة للاختيار لإضافة المدة الزمنية
// =============================================================

class _DurationItemTile extends StatelessWidget {
  const _DurationItemTile({
    required this.code,
    required this.name,
    required this.unit,
    required this.quantity,
    required this.durationDays,
    required this.hasDuration,
    required this.formatNumber,
    required this.onTap,
  });

  final String code;
  final String name;
  final String unit;
  final double quantity;
  final int durationDays;
  final bool hasDuration;
  final String Function(double) formatNumber;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                constraints: const BoxConstraints(minWidth: 38),
                height: 38,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color:
                      AppColors.qualityCostManager.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  code,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: AppColors.qualityCostManager,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  name,
                  style: AppTextStyles.cardTitle.copyWith(fontSize: 15.5),
                ),
              ),
              AppStatusBadge(
                text: hasDuration ? 'المدة: $durationDays يوم' : 'بدون مدة',
                color: hasDuration ? AppColors.success : AppColors.warning,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border),
            ),
            child: Wrap(
              spacing: 18,
              runSpacing: 8,
              children: <Widget>[
                _pill(
                  icon: Icons.straighten_outlined,
                  label: 'الوحدة',
                  value: unit.isEmpty ? '—' : unit,
                ),
                _pill(
                  icon: Icons.numbers_outlined,
                  label: 'الكمية',
                  value: quantity > 0
                      ? (unit.isEmpty
                          ? formatNumber(quantity)
                          : '${formatNumber(quantity)} $unit')
                      : '—',
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          AppButton(
            text: hasDuration
                ? 'اختيار البند لتعديل المدة'
                : 'اختيار البند وإضافة المدة',
            icon: Icons.timelapse_outlined,
            expanded: true,
            onPressed: onTap,
          ),
        ],
      ),
    );
  }

  Widget _pill({
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon, size: 15, color: AppColors.textSecondary),
        const SizedBox(width: 4),
        Text('$label: ', style: AppTextStyles.small),
        Text(
          value,
          style: AppTextStyles.small.copyWith(
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
      ],
    );
  }
}
