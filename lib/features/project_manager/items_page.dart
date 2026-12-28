import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../core/services/project_cost_sync.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/app_tap_feedback.dart';
import '../../core/utils/costs.dart';
import '../../core/widgets/app_widgets.dart';
import '../quality/contract_duration_picker_page.dart';
import '../quality/set_item_contract_duration_page.dart';

import 'item_details_page.dart';
import 'item_overview_page.dart';

class ItemsPage extends StatelessWidget {
  final String projectId;

  /// اسم المشروع للعرض (اختياري).
  final String projectName;

  /// عرض فقط: بلا إضافة بنود، بلا إدخال كميات، وبطاقة إحصاءات للبند.
  /// يُستخدم لمدير إدارة المشاريع في «عرض المشاريع» ويبقى للقراءة فقط؛
  /// إدخال المدة والتكاليف اختصاص مدير التكلفة والإنتاج.
  final bool readOnly;

  /// وضع مدير التكلفة والإنتاج: يختار البند من البنود المستوردة (فتظهر
  /// الوحدة والكمية تلقائيًا للقراءة فقط) ويضيف فقط المدة الزمنية للعقد.
  final bool contractDurationOnly;

  const ItemsPage({
    super.key,
    required this.projectId,
    this.projectName = '',
    this.readOnly = false,
    this.contractDurationOnly = false,
  });

  // =========================================================
  // Firestore
  // =========================================================

  CollectionReference<Map<String, dynamic>> get itemsCollection =>
      FirebaseFirestore.instance.collection('items');

  // =========================================================
  // تحويل القيمة إلى double
  // =========================================================

  double _toDouble(dynamic value) {
    if (value is int) {
      return value.toDouble();
    }

    if (value is double) {
      return value;
    }

    if (value is num) {
      return value.toDouble();
    }

    return double.tryParse(
          value?.toString() ?? '',
        ) ??
        0;
  }

  // =========================================================
  // تنسيق الرقم
  // =========================================================

  String _formatNumber(double value) {
    if (value == value.roundToDouble()) {
      return value.toInt().toString();
    }

    return value.toStringAsFixed(2);
  }

  // =========================================================
  // التكاليف
  // =========================================================

  /// إجمالي تكلفة وحدة لهذا البند.
  double _itemUnitCostTotal(
    Map<String, dynamic> data,
  ) {
    return ProjectCosts.totalUnitCost(data);
  }

  // =========================================================
  // تنسيق التاريخ
  // =========================================================

  String _formatDate(dynamic value) {
    if (value == null) {
      return 'غير محدد';
    }

    if (value is Timestamp) {
      final date = value.toDate();

      return '${date.day.toString().padLeft(2, '0')}/'
          '${date.month.toString().padLeft(2, '0')}/'
          '${date.year}';
    }

    return 'غير محدد';
  }

  // =========================================================
  // فتح صفحة التفاصيل أو المدة الزمنية للعقد
  // =========================================================

  void _openDetails(
    BuildContext context,
    String itemId,
  ) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => contractDurationOnly
            ? SetItemContractDurationPage(
                projectId: projectId,
                itemId: itemId,
                projectName: projectName,
                openDetailsAfterSave: true,
              )
            : readOnly
                ? ItemOverviewPage(
                    projectId: projectId,
                    itemId: itemId,
                  )
                : ItemDetailsPage(
                    projectId: projectId,
                    itemId: itemId,
                  ),
      ),
    );
  }

  // =========================================================
  // فتح قائمة اختيار البند لإضافة المدة الزمنية للعقد
  // =========================================================

  void _openContractDurationPicker(BuildContext context) {
    Navigator.push<bool>(
      context,
      MaterialPageRoute<bool>(
        builder: (_) => ContractDurationPickerPage(
          projectId: projectId,
          projectName: projectName,
        ),
      ),
    );
  }

  // =========================================================
  // إضافة كمية منفذة
  // =========================================================

  Future<void> _showAddQuantityDialog(
    BuildContext context,
    String itemId,
    Map<String, dynamic> data,
  ) async {
    final contractQuantity = _toDouble(
      data['contractQuantity'],
    );

    final executedQuantity = _toDouble(
      data['executedQuantity'],
    );

    final unit = data['unit']?.toString() ?? '';

    final remaining = contractQuantity - executedQuantity;

    if (remaining <= 0) {
      AppWidgets.showWarning(
        context,
        'تم تنفيذ كامل الكمية التعاقدية لهذا البند',
      );

      return;
    }

    final controller = TextEditingController();

    // تكلفة الوحدة الإجمالية لهذا البند (مواد + أجور + معدات + محروقات).
    final unitCost = _itemUnitCostTotal(data);

    // قيمة قابلة للتحديث لعرض أثر الكمية على التكلفة.
    double previewQuantity = 0;

    final quantity = await showDialog<double>(
      context: context,
      builder: (dialogContext) {
        String? errorText;

        return StatefulBuilder(
          builder: (
            context,
            setState,
          ) {
            return AlertDialog(
              title: const Row(
                children: [
                  Icon(
                    Icons.add_chart,
                    color: AppColors.primary,
                  ),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'إضافة كمية منفذة',
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 420,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // ===========================================
                    // اسم البند
                    // ===========================================

                    Text(
                      data['name']?.toString() ?? 'بدون اسم',
                      style: AppTextStyles.cardTitle,
                    ),

                    AppSpacing.verticalMd,

                    // ===========================================
                    // الكمية التعاقدية
                    // ===========================================

                    AppInfoRow(
                      icon: Icons.assignment,
                      label: 'الكمية التعاقدية',
                      value:
                          '${_formatNumber(contractQuantity)} $unit',
                    ),

                    AppSpacing.verticalSm,

                    // ===========================================
                    // الكمية المنفذة
                    // ===========================================

                    AppInfoRow(
                      icon: Icons.done_all,
                      label: 'الكمية المنفذة',
                      value:
                          '${_formatNumber(executedQuantity)} $unit',
                    ),

                    AppSpacing.verticalSm,

                    // ===========================================
                    // المتبقي
                    // ===========================================

                    AppInfoRow(
                      icon: Icons.pending_actions,
                      label: 'المتبقي',
                      value:
                          '${_formatNumber(remaining)} $unit',
                    ),

                    AppSpacing.verticalLg,

                    // ===========================================
                    // إدخال الكمية
                    // ===========================================

                    TextField(
                      controller: controller,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      autofocus: true,
                      decoration: InputDecoration(
                        labelText: 'الكمية الجديدة',
                        hintText: 'أدخل الكمية المنفذة',
                        suffixText: unit.isEmpty ? null : unit,
                        prefixIcon: const Icon(
                          Icons.add,
                        ),
                        errorText: errorText,
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (value) {
                        final entered = double.tryParse(
                          value.trim(),
                        );

                        setState(() {
                          previewQuantity = entered ?? 0;
                        });

                        if (entered == null) {
                          setState(() {
                            errorText = null;
                          });

                          return;
                        }

                        if (entered <= 0) {
                          setState(() {
                            errorText =
                                'يجب أن تكون الكمية أكبر من صفر';
                          });

                          return;
                        }

                        if (entered > remaining) {
                          setState(() {
                            errorText =
                                'الكمية أكبر من المتبقي '
                                '(${_formatNumber(remaining)} $unit)';
                          });

                          return;
                        }

                        setState(() {
                          errorText = null;
                        });
                      },
                    ),

                    AppSpacing.verticalSm,

                    Text(
                      'الكمية المدخلة ستضاف إلى الكمية المنفذة الحالية.',
                      style: AppTextStyles.bodySecondary,
                    ),

                    // ===========================================
                    // أثر الكمية على التكلفة
                    // ===========================================

                    if (unitCost > 0) ...[
                      AppSpacing.verticalMd,
                      AppCard(
                        color: AppColors.background,
                        child: Column(
                          crossAxisAlignment:
                              CrossAxisAlignment.stretch,
                          children: [
                            AppInfoRow(
                              icon: Icons.payments_outlined,
                              label: 'تكلفة الوحدة لهذا البند',
                              value: ProjectCosts.formatMoney(unitCost),
                            ),
                            AppSpacing.verticalXs,
                            AppInfoRow(
                              icon: Icons.add_chart,
                              label: 'تكلفة هذه الكمية',
                              value: ProjectCosts.formatMoney(
                                unitCost * previewQuantity,
                              ),
                            ),
                            AppSpacing.verticalXs,
                            AppInfoRow(
                              icon: Icons.attach_money,
                              label: 'تكلفة التنفيذ الإجمالية',
                              value: ProjectCosts.formatMoney(
                                unitCost *
                                    (executedQuantity + previewQuantity),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    Navigator.pop(dialogContext);
                  },
                  child: const Text('إلغاء'),
                ),
                ElevatedButton.icon(
                  onPressed: () {
                    final value = double.tryParse(
                      controller.text.trim(),
                    );

                    if (value == null || value <= 0) {
                      setState(() {
                        errorText =
                            'أدخل كمية صحيحة أكبر من صفر';
                      });

                      return;
                    }

                    if (value > remaining) {
                      setState(() {
                        errorText =
                            'الكمية أكبر من المتبقي '
                            '(${_formatNumber(remaining)} $unit)';
                      });

                      return;
                    }

                    Navigator.pop(
                      dialogContext,
                      value,
                    );
                  },
                  icon: const Icon(
                    Icons.save,
                  ),
                  label: const Text(
                    'إضافة الكمية',
                  ),
                ),
              ],
            );
          },
        );
      },
    );

    controller.dispose();

    if (quantity == null || quantity <= 0) {
      return;
    }

    await _saveExecutedQuantity(
      context,
      itemId,
      quantity,
    );
  }

  // =========================================================
  // حفظ الكمية المنفذة
  // =========================================================

  Future<void> _saveExecutedQuantity(
    BuildContext context,
    String itemId,
    double addedQuantity,
  ) async {
    try {
      await FirebaseFirestore.instance.runTransaction(
        (transaction) async {
          final ref = itemsCollection.doc(itemId);

          final snapshot = await transaction.get(ref);

          if (!snapshot.exists) {
            throw Exception(
              'البند غير موجود',
            );
          }

          final data = snapshot.data() ?? {};

          final contractQuantity = _toDouble(
            data['contractQuantity'],
          );

          final currentExecutedQuantity = _toDouble(
            data['executedQuantity'],
          );

          final newExecutedQuantity =
              currentExecutedQuantity + addedQuantity;

          if (newExecutedQuantity > contractQuantity) {
            throw Exception(
              'لا يمكن تجاوز الكمية التعاقدية',
            );
          }

          final updates = <String, dynamic>{
            'executedQuantity': newExecutedQuantity,
            'updatedAt': FieldValue.serverTimestamp(),
          };

          // حفظ تكلفة التنفيذ محسوبة من تكلفة الوحدة × الكمية المنفذة.
          final unitCostTotal =
              ProjectCosts.totalUnitCost(snapshot.data() ?? {});

          if (unitCostTotal > 0) {
            updates[ProjectCosts.executedCostField] =
                unitCostTotal * newExecutedQuantity;
          }

          transaction.update(ref, updates);
        },
      );

      // تحديث تكاليف المشروع (تكلفة المنفذ تعتمد على الكميات).
      try {
        await ProjectCostSync.applyTotals(projectId);
      } catch (e) {
        debugPrint('تعذرت مزامنة تكاليف المشروع: $e');
      }

      if (!context.mounted) {
        return;
      }

      AppWidgets.showSuccess(
        context,
        'تمت إضافة الكمية بنجاح',
      );
    } catch (e) {
      if (!context.mounted) {
        return;
      }

      AppWidgets.showError(
        context,
        e.toString().replaceFirst(
              'Exception: ',
              '',
            ),
      );
    }
  }

  // =========================================================
  // Build
  // =========================================================

  @override
  Widget build(BuildContext context) {
    if (contractDurationOnly) {
      return _ContractDurationItemsView(
        projectId: projectId,
        projectName: projectName,
      );
    }

    return AppScaffold(
      title: 'بنود المشروع',
      floatingActionButton: readOnly
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _openContractDurationPicker(context),
              icon: const Icon(
                Icons.more_time,
              ),
              label: const Text(
                'إضافة المدة الزمنية',
              ),
            ),
      child: AppPage(
        // تمرير واحد للصفحة كلها (انظر القائمة أدناه): الرأس والبنود
        // في CustomScrollView واحد، والمسافة السفلية لزر الإضافة
        // العائم داخل القائمة نفسها حتى لا تأكلها الهوامش الثابتة.
        scrollable: false,
        padding: const EdgeInsets.fromLTRB(
          16,
          16,
          16,
          16,
        ),
        child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: itemsCollection
              .where(
                'projectId',
                isEqualTo: projectId,
              )
              .snapshots(),
          builder: (
            context,
            snapshot,
          ) {
            // ===================================================
            // تحميل
            // ===================================================

            if (snapshot.connectionState ==
                ConnectionState.waiting) {
              return const AppLoading(
                message: 'جاري تحميل البنود...',
              );
            }

            // ===================================================
            // خطأ
            // ===================================================

            if (snapshot.hasError) {
              return const AppError(
                message: 'حدث خطأ أثناء تحميل البنود',
              );
            }

            final documents =
                List<QueryDocumentSnapshot<Map<String, dynamic>>>.from(
              snapshot.data?.docs ??
                  <QueryDocumentSnapshot<Map<String, dynamic>>>[],
            )..sort(_compareItemDocs);

            // ===================================================
            // لا توجد بنود
            // ===================================================

            if (documents.isEmpty) {
              return AppEmpty(
                icon: Icons.upload_file_outlined,
                title: 'لا توجد بنود مستوردة لهذا المشروع',
                message: readOnly
                    ? 'لم يستورد مدير إدارة المشاريع ملف إكسل لبنود هذا المشروع بعد.'
                    : 'يقوم مدير إدارة المشاريع باستيراد أي ملف لبنود المشروع (Excel / PDF / Word / CSV)، ثم تظهر هنا تلقائيًا.',
              );
            }

            // ===================================================
            // عنوان الصفحة والقائمة
            // ===================================================

            // سطح تمرير واحد: الرأس ثم البنود في CustomScrollView،
            // حتى لا يأكل الرأس الثابت ارتفاعَ قائمة البنود على
            // الشاشات القصيرة (هواتف صغيرة/أفقي/شريط المتصفح) فتختفي
            // البنود أو تنكمش إلى شريط ضيق. المسافة السفلية لزر الإضافة
            // العائم داخل القائمة نفسها (SliverPadding أدناه).
            return _ListWithVisibleScrollbar(
              builder: (context, scrollController) =>
                  CustomScrollView(
                controller: scrollController,
                slivers: <Widget>[
                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment:
                          CrossAxisAlignment.stretch,
                      children: <Widget>[
                        AppPageHeader(
                          title: 'بنود المشروع',
                          subtitle:
                              'عرض البنود والوحدات والكميات التعاقدية والمنفذة ومدة العقد',
                          icon: Icons.assignment,
                          trailing: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.primary.withValues(
                                alpha: 0.10,
                              ),
                              borderRadius:
                                  BorderRadius.circular(20),
                            ),
                            child: Text(
                              '${documents.length} بند',
                              style: const TextStyle(
                                color: AppColors.primary,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                        AppSpacing.verticalMd,
                      ],
                    ),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.only(
                      bottom: readOnly ? 20 : 100,
                    ),
                    sliver: SliverList.builder(
                      itemCount: documents.length,
                      itemBuilder: (
                        context,
                        index,
                      ) {
                        final doc = documents[index];

                        final data = doc.data();

                        return Padding(
                          padding:
                              const EdgeInsets.only(
                            bottom: 14,
                          ),
                          child: _ItemCard(
                            itemId: doc.id,
                            data: data,
                            formatDate: _formatDate,
                            toDouble: _toDouble,
                            formatNumber: _formatNumber,
                            onDetails: () {
                              _openDetails(
                                context,
                                doc.id,
                              );
                            },
                            onAddQuantity: () {
                              _showAddQuantityDialog(
                                context,
                                doc.id,
                                data,
                              );
                            },
                            readOnly: readOnly,
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  static int _compareItemDocs(
    QueryDocumentSnapshot<Map<String, dynamic>> a,
    QueryDocumentSnapshot<Map<String, dynamic>> b,
  ) {
    final Map<String, dynamic> da = a.data();
    final Map<String, dynamic> db = b.data();
    final int? sa = _serialOf(da);
    final int? sb = _serialOf(db);
    if (sa != null && sb != null && sa != sb) return sa.compareTo(sb);
    if (sa != null && sb == null) return -1;
    if (sa == null && sb != null) return 1;
    final DateTime ta = _createdAt(da['createdAt']);
    final DateTime tb = _createdAt(db['createdAt']);
    return ta.compareTo(tb);
  }

  static int? _serialOf(Map<String, dynamic> data) {
    final dynamic s = data['serialNumber'];
    if (s is int && s > 0) return s;
    if (s is num && s > 0) return s.toInt();
    final String code = (data['code'] ?? '').toString().trim();
    return int.tryParse(code);
  }

  static DateTime _createdAt(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return DateTime(2000);
  }
}

// =============================================================
// قائمة بنود المشروع لمدير التكلفة والإنتاج (اختيار البند ← المدة فقط)
// =============================================================

/// غلاف يوفّر وحدة تحكم تمرير وشريط تمرير واضحًا دائمًا لقائمة بنود.
/// يُستخدم لأن [ItemsPage] بلا حالة ولا تحتفظ بوحدة تحكم بنفسها.
class _ListWithVisibleScrollbar extends StatefulWidget {
  final Widget Function(BuildContext context, ScrollController controller)
      builder;

  const _ListWithVisibleScrollbar({required this.builder});

  @override
  State<_ListWithVisibleScrollbar> createState() =>
      _ListWithVisibleScrollbarState();
}

class _ListWithVisibleScrollbarState
    extends State<_ListWithVisibleScrollbar> {
  final ScrollController _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scrollbar(
      controller: _controller,
      thumbVisibility: true,
      trackVisibility: true,
      thickness: 8,
      child: widget.builder(context, _controller),
    );
  }
}

class _ContractDurationItemsView extends StatefulWidget {
  const _ContractDurationItemsView({
    required this.projectId,
    required this.projectName,
  });

  final String projectId;
  final String projectName;

  @override
  State<_ContractDurationItemsView> createState() =>
      _ContractDurationItemsViewState();
}

class _ContractDurationItemsViewState
    extends State<_ContractDurationItemsView> {
  final TextEditingController _searchController = TextEditingController();

  /// وحدة تحكم تمرير قائمة البنود لعرض شريط تمرير واضح دائمًا.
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

  /// فتح صفحة «إضافة المدة الزمنية» لاختيار البند من بنود المشروع.
  void _openDurationPicker() {
    Navigator.push<bool>(
      context,
      MaterialPageRoute<bool>(
        builder: (_) => ContractDurationPickerPage(
          projectId: widget.projectId,
          projectName: widget.projectName,
        ),
      ),
    );
  }

  /// أيقونة/بطاقة «إضافة المدة الزمنية» أعلى صفحة البنود.
  Widget _addDurationIcon() {
    return AppCard(
      onTap: _openDurationPicker,
      padding: const EdgeInsets.all(16),
      color: AppColors.qualityCostManager.withValues(alpha: 0.06),
      child: Row(
        children: <Widget>[
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: AppColors.qualityCostManager.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.more_time,
              color: AppColors.qualityCostManager,
              size: 28,
            ),
          ),
          AppSpacing.horizontalMd,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'إضافة المدة الزمنية',
                  style: AppTextStyles.cardTitle,
                ),
                AppSpacing.verticalXs,
                Text(
                  'افتح صفحة المدة الزمنية واختر البند لإدخال عدد أيام العقد.',
                  style: AppTextStyles.bodySecondary,
                ),
              ],
            ),
          ),
          AppSpacing.horizontalSm,
          const Icon(
            Icons.chevron_left,
            color: AppColors.qualityCostManager,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final String displayProject = widget.projectName.trim();

    return AppScaffold(
      title: 'بنود المشروع — مدة العقد',
      showBackButton: true,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openDurationPicker,
        icon: const Icon(Icons.more_time),
        label: const Text('إضافة المدة الزمنية'),
      ),
      child: AppPage(
        // قائمة المدة تستخدم Expanded وListView؛ تحتاج ارتفاعًا مقيدًا.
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
            )..sort(ItemsPage._compareItemDocs);

            if (allDocs.isEmpty) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  AppPageHeader(
                    title: 'بنود المشروع ومدة العقد',
                    subtitle: displayProject.isEmpty
                        ? 'اختر البند لعرض الوحدة والكمية وإضافة المدة الزمنية للعقد فقط.'
                        : 'المشروع: $displayProject — اختر البند لعرض الوحدة والكمية وإضافة المدة الزمنية للعقد فقط.',
                    icon: Icons.timelapse_outlined,
                  ),
                  AppSpacing.verticalMd,
                  _addDurationIcon(),
                  const SizedBox(height: 24),
                  const Expanded(
                    child: AppEmpty(
                      icon: Icons.upload_file_outlined,
                      title: 'لم تُستورد بنود لهذا المشروع بعد',
                      message:
                          'يقوم مدير إدارة المشاريع باستيراد أي ملف لبنود المشروع، '
                          'ثم تظهر البنود هنا تلقائيًا لتختار البند وتضيف المدة الزمنية للعقد فقط.',
                    ),
                  ),
                ],
              );
            }

            final int setCount = allDocs
                .where((QueryDocumentSnapshot<Map<String, dynamic>> d) =>
                    _toDouble(d.data()['durationDays']) > 0)
                .length;
            final int pendingCount = allDocs.length - setCount;

            final String q = _search.trim().toLowerCase();
            final List<QueryDocumentSnapshot<Map<String, dynamic>>> filtered =
                allDocs.where((QueryDocumentSnapshot<Map<String, dynamic>> doc) {
              final Map<String, dynamic> data = doc.data();
              final bool hasDuration = _toDouble(data['durationDays']) > 0;
              if (_filter == 'pending' && hasDuration) return false;
              if (_filter == 'set' && !hasDuration) return false;

              if (q.isEmpty) return true;
              final String name =
                  (data['name'] ?? data['typeName'] ?? '').toString().toLowerCase();
              final String code = (data['code'] ?? '').toString().toLowerCase();
              final String unit = (data['unit'] ?? '').toString().toLowerCase();
              return name.contains(q) || code.contains(q) || unit.contains(q);
            }).toList();

            // سطح تمرير واحد: الرأس والبحث والمرشحات ثم قائمة البنود،
            // حتى لا تحجز الأجزاء الثابتة ارتفاعَ الشاشة على الهاتف
            // (كعند فتح لوحة مفاتيح البحث) فتنكمش القائمة أو تختفي.
            // المسافة السفلية لزر الإضافة العائم داخل القائمة نفسها.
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
                        AppPageHeader(
                          title: 'اختر البند لإضافة المدة الزمنية للعقد',
                          subtitle: displayProject.isEmpty
                              ? 'تظهر الوحدة والكمية تلقائيًا عند اختيار البند — أضف فقط المدة الزمنية للعقد.'
                              : 'المشروع: $displayProject — اختر البند فتظهر الوحدة والكمية تلقائيًا وتضيف فقط المدة الزمنية للعقد.',
                          icon: Icons.timelapse_outlined,
                          trailing: AppStatusBadge(
                            text: 'تم تحديد المدة: $setCount / ${allDocs.length}',
                            color: pendingCount == 0 ? AppColors.success : AppColors.warning,
                          ),
                        ),
                        AppSpacing.verticalSm,
                        _addDurationIcon(),
                        AppSpacing.verticalMd,
                        AppTextField(
                          controller: _searchController,
                          label: 'البحث عن بند',
                          hint: 'ابحث باسم البند أو رقمه أو الوحدة',
                          prefixIcon: Icons.search,
                          onChanged: (String v) => setState(() => _search = v),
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
                    SliverPadding(
                      padding: const EdgeInsets.only(bottom: 90),
                      sliver: SliverList.separated(
                          itemCount: filtered.length,
                          separatorBuilder: (_, __) => AppSpacing.verticalSm,
                          itemBuilder: (context, index) {
                            final QueryDocumentSnapshot<Map<String, dynamic>> doc =
                                filtered[index];
                            final Map<String, dynamic> data = doc.data();

                            final String name =
                                (data['name'] ?? data['typeName'] ?? 'بند بدون اسم')
                                    .toString()
                                    .trim();
                            final String code =
                                (data['code'] ?? '${index + 1}').toString().trim();
                            final String unit = (data['unit'] ?? '').toString().trim();
                            final double qty = _toDouble(data['contractQuantity']);
                            final double unitPrice =
                                _toDouble(data['unitPrice']) > 0
                                    ? _toDouble(data['unitPrice'])
                                    : _toDouble(data['boqUnitPrice']);
                            final double boqTotal =
                                _toDouble(data['boqTotal']) > 0
                                    ? _toDouble(data['boqTotal'])
                                    : _toDouble(data['totalPrice']) > 0
                                        ? _toDouble(data['totalPrice'])
                                        : (qty > 0 && unitPrice > 0
                                            ? qty * unitPrice
                                            : 0.0);
                            final int durationDays =
                                _toDouble(data['durationDays']).round();
                            final bool hasDuration = durationDays > 0;

                            void openDurationPage() {
                              Navigator.push<bool>(
                                context,
                                MaterialPageRoute<bool>(
                                  builder: (_) => SetItemContractDurationPage(
                                    projectId: widget.projectId,
                                    itemId: doc.id,
                                    projectName: widget.projectName,
                                    openDetailsAfterSave: true,
                                  ),
                                ),
                              );
                            }

                            return AppCard(
                              onTap: openDurationPage,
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
                                          color: AppColors.qualityCostManager
                                              .withValues(alpha: 0.12),
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                        child: Text(
                                          code.isEmpty ? '${index + 1}' : code,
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
                                          style: AppTextStyles.cardTitle
                                              .copyWith(fontSize: 15.5),
                                        ),
                                      ),
                                      AppStatusBadge(
                                        text: hasDuration
                                            ? 'المدة: $durationDays يوم'
                                            : 'بدون مدة',
                                        color: hasDuration
                                            ? AppColors.success
                                            : AppColors.warning,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 10,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.background,
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: AppColors.border),
                                    ),
                                    child: Wrap(
                                      spacing: 18,
                                      runSpacing: 8,
                                      children: <Widget>[
                                        _readOnlyPill(
                                          icon: Icons.straighten_outlined,
                                          label: 'الوحدة',
                                          value: unit.isEmpty ? '—' : unit,
                                        ),
                                        _readOnlyPill(
                                          icon: Icons.numbers_outlined,
                                          label: 'الكمية',
                                          value: qty > 0
                                              ? (unit.isEmpty
                                                  ? _fmt(qty)
                                                  : '${_fmt(qty)} $unit')
                                              : '—',
                                        ),
                                        if (unitPrice > 0)
                                          _readOnlyPill(
                                            icon: Icons.sell_outlined,
                                            label: 'سعر الوحدة',
                                            value: _fmt(unitPrice),
                                          ),
                                        if (boqTotal > 0)
                                          _readOnlyPill(
                                            icon: Icons.receipt_long_outlined,
                                            label: 'الإجمالي',
                                            value: _fmt(boqTotal),
                                          ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  AppButton(
                                    text: hasDuration
                                        ? 'تعديل المدة الزمنية للبند'
                                        : 'إضافة المدة الزمنية للبند',
                                    icon: Icons.timelapse_outlined,
                                    expanded: true,
                                    onPressed: openDurationPage,
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                );
          },
        ),
      ),
    );
  }

  Widget _readOnlyPill({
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

// =============================================================
// بطاقة البند
// =============================================================

class _ItemCard extends StatelessWidget {
  final String itemId;

  final Map<String, dynamic> data;

  final String Function(dynamic) formatDate;

  final double Function(dynamic) toDouble;

  final String Function(double) formatNumber;

  final VoidCallback onDetails;

  final VoidCallback onAddQuantity;

  /// عرض فقط: بطاقة إحصاءات بدل أزرار الإدخال.
  final bool readOnly;

  const _ItemCard({
    required this.itemId,
    required this.data,
    required this.formatDate,
    required this.toDouble,
    required this.formatNumber,
    required this.onDetails,
    required this.onAddQuantity,
    this.readOnly = false,
  });

  @override
  Widget build(BuildContext context) {
    // =========================================================
    // البيانات
    // =========================================================

    final name =
        data['name']?.toString() ?? 'بدون اسم';

    final code =
        data['code']?.toString() ?? '-';

    // أُلغي مهندس المشروع؛ يُعرض مشرف البند إن وُجد.
    final supervisorName =
        data['supervisorName']?.toString();

    // =========================================================
    // الكمية التعاقدية
    // =========================================================

    final contractQuantity = toDouble(
      data['contractQuantity'],
    );

    // =========================================================
    // الكمية المنفذة
    // =========================================================

    final actualQuantity = toDouble(
      data['executedQuantity'],
    );

    // =========================================================
    // الوحدة
    // =========================================================

    final unit =
        data['unit']?.toString() ?? '';

    // =========================================================
    // المتبقي
    // =========================================================

    final calculatedRemaining =
        contractQuantity - actualQuantity;

    final remaining =
        calculatedRemaining < 0
            ? 0.0
            : calculatedRemaining;

    // =========================================================
    // نسبة الإنجاز
    // =========================================================

    final progress = contractQuantity <= 0
        ? 0.0
        : (actualQuantity / contractQuantity)
            .clamp(
              0.0,
              1.0,
            )
            .toDouble();

    // =========================================================
    // مدة العقد
    // =========================================================

    final durationDays =
        data['durationDays'];

    // =========================================================
    // هل اكتملت الكمية؟
    // =========================================================

    final isCompleted =
        contractQuantity > 0 &&
        actualQuantity >= contractQuantity;

    // =========================================================
    // تفاصيل البند
    // =========================================================

    final hasDetails =
        data['detailsAdded'] == true;

    // =========================================================
    // هل حفظ البند أي بيانات تكلفة؟
    // =========================================================

    final hasCostData = ProjectCosts.hasCostData(data);

    // =========================================================
    // البطاقة
    // =========================================================

    return AppCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment:
            CrossAxisAlignment.stretch,
        children: [
          // =====================================================
          // رأس البند
          // =====================================================

          Row(
            crossAxisAlignment:
                CrossAxisAlignment.start,
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color:
                      AppColors.primary.withValues(
                    alpha: 0.10,
                  ),
                  borderRadius:
                      BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.construction,
                  color: AppColors.primary,
                  size: 28,
                ),
              ),

              AppSpacingHorizontal.md,

              Expanded(
                child: Column(
                  crossAxisAlignment:
                      CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 2,
                      overflow:
                          TextOverflow.ellipsis,
                      style: AppTextStyles.cardTitle
                          .copyWith(
                        fontSize: 18,
                      ),
                    ),

                    AppSpacing.verticalXs,

                    Text(
                      'الكود: $code',
                      style:
                          AppTextStyles.bodySecondary,
                    ),
                  ],
                ),
              ),

              // =================================================
              // حالة التنفيذ
              // =================================================

              if (isCompleted)
                Container(
                  padding:
                      const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color:
                        AppColors.success.withValues(
                      alpha: 0.10,
                    ),
                    borderRadius:
                        BorderRadius.circular(20),
                  ),
                  child: const Row(
                    mainAxisSize:
                        MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.check_circle,
                        color:
                            AppColors.success,
                        size: 18,
                      ),
                      SizedBox(width: 4),
                      Text(
                        'مكتمل',
                        style: TextStyle(
                          color:
                              AppColors.success,
                          fontWeight:
                              FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                )
              else if (hasDetails)
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color:
                        AppColors.success.withValues(
                      alpha: 0.10,
                    ),
                    shape: BoxShape.circle,
                  ),
                  child: const Tooltip(
                    message:
                        'تمت إضافة التفاصيل',
                    child: Icon(
                      Icons.check_circle,
                      color:
                          AppColors.success,
                      size: 22,
                    ),
                  ),
                ),
              if (!hasCostData && !readOnly) ...[
                AppSpacing.horizontalSm,
                _OpenCostsBadge(
                  onTap: onDetails,
                ),
              ],
            ],
          ),

          AppSpacing.verticalMd,

          const Divider(),

          AppSpacing.verticalMd,

          // =====================================================
          // المعلومات الأساسية
          // =====================================================

          Row(
            crossAxisAlignment:
                CrossAxisAlignment.start,
            children: [
              Expanded(
                child: AppInfoRow(
                  icon: Icons.supervisor_account_outlined,
                  label: 'المشرف',
                  value:
                      supervisorName ?? '-',
                ),
              ),

              AppSpacingHorizontal.md,

              Expanded(
                child: AppInfoRow(
                  icon: Icons.assignment,
                  label: 'الكمية التعاقدية',
                  value:
                      '${formatNumber(contractQuantity)} $unit',
                ),
              ),
            ],
          ),

          AppSpacing.verticalMd,

          // =====================================================
          // التنفيذ والمتبقي
          // =====================================================

          Row(
            crossAxisAlignment:
                CrossAxisAlignment.start,
            children: [
              Expanded(
                child: AppInfoRow(
                  icon: Icons.done_all,
                  label: 'المنفذ',
                  value:
                      '${formatNumber(actualQuantity)} $unit',
                ),
              ),

              AppSpacingHorizontal.md,

              Expanded(
                child: AppInfoRow(
                  icon:
                      Icons.pending_actions,
                  label: 'المتبقي',
                  value:
                      '${formatNumber(remaining)} $unit',
                ),
              ),
            ],
          ),

          AppSpacing.verticalMd,

          // =====================================================
          // التكاليف ومشرف البند
          // =====================================================

          Builder(
            builder: (context) {
              final categoryTotal = ProjectCosts.totalOf(data);
              final storedTotal =
                  ProjectCosts.nonNegative(
                data[ProjectCosts.totalField],
              );
              final totalCost =
                  categoryTotal > 0 ? categoryTotal : storedTotal;
              final unitCost = ProjectCosts.totalUnitCost(data);
              final executedCost =
                  ProjectCosts.nonNegative(
                data[ProjectCosts.executedCostField],
              );
              final actualCost =
                  ProjectCosts.actualTotalOf(data);
              final costLines = data['costsLineCount'];
              final lineCount =
                  costLines is num ? costLines.toInt() : 0;
              final supervisorName =
                  data['supervisorName']?.toString() ??
                      '';
              final boqUnitPrice =
                  ProjectCosts.nonNegative(data['unitPrice']) > 0
                      ? ProjectCosts.nonNegative(data['unitPrice'])
                      : ProjectCosts.nonNegative(data['boqUnitPrice']);
              final boqTotal =
                  ProjectCosts.nonNegative(data['boqTotal']) > 0
                      ? ProjectCosts.nonNegative(data['boqTotal'])
                      : ProjectCosts.nonNegative(data['totalPrice']);

              return Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppColors.border,
                  ),
                ),
                child: Column(
                  children: [
                    if (boqUnitPrice > 0) ...[
                      AppInfoRow(
                        icon: Icons.sell_outlined,
                        label: 'سعر الوحدة (جدول الكميات)',
                        value: ProjectCosts.formatMoney(boqUnitPrice),
                      ),
                      AppSpacing.verticalXs,
                    ],
                    if (boqTotal > 0) ...[
                      AppInfoRow(
                        icon: Icons.receipt_long_outlined,
                        label: 'الإجمالي (جدول الكميات)',
                        value: ProjectCosts.formatMoney(boqTotal),
                      ),
                      AppSpacing.verticalXs,
                    ],
                    AppInfoRow(
                      icon: Icons.payments_outlined,
                      label: 'إجمالي تكلفة البند',
                      value: totalCost > 0
                          ? ProjectCosts.formatMoney(totalCost)
                          : 'لم تُحدد بعد',
                    ),
                    if (unitCost > 0) ...[
                      AppSpacing.verticalXs,
                      AppInfoRow(
                        icon: Icons.sell_outlined,
                        label: 'تكلفة الوحدة',
                        value: ProjectCosts.formatMoney(unitCost),
                      ),
                    ],
                    if (lineCount > 0) ...[
                      AppSpacing.verticalXs,
                      AppInfoRow(
                        icon: Icons.list_alt,
                        label: 'بنود التكلفة المفصّلة',
                        value: '$lineCount سطر (مواد/عمالة/معدات/محروقات)',
                      ),
                    ],
                    if (executedCost > 0) ...[
                      AppSpacing.verticalXs,
                      AppInfoRow(
                        icon: Icons.trending_up_outlined,
                        label: 'تكلفة المنفذ',
                        value:
                            ProjectCosts.formatMoney(executedCost),
                      ),
                    ],
                    if (actualCost > 0) ...[
                      AppSpacing.verticalXs,
                      AppInfoRow(
                        icon: Icons.check_circle_outline,
                        label: 'التكلفة الفعلية للمشرف',
                        value:
                            ProjectCosts.formatMoney(actualCost),
                      ),
                    ],
                    if (supervisorName.isNotEmpty) ...[
                      AppSpacing.verticalXs,
                      AppInfoRow(
                        icon: Icons.supervisor_account_outlined,
                        label: 'مشرف البند',
                        value: supervisorName,
                      ),
                    ],
                  ],
                ),
              );
            },
          ),

          AppSpacing.verticalLg,

          // =====================================================
          // نسبة الإنجاز
          // =====================================================

          Row(
            mainAxisAlignment:
                MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'نسبة الإنجاز',
                style:
                    AppTextStyles.body.copyWith(
                  fontWeight:
                      FontWeight.bold,
                ),
              ),
              Text(
                '${(progress * 100).toStringAsFixed(1)}%',
                style:
                    AppTextStyles.body.copyWith(
                  fontWeight:
                      FontWeight.bold,
                  color:
                      AppColors.primary,
                ),
              ),
            ],
          ),

          AppSpacing.verticalSm,

          AppProgress(
            value: progress,
          ),

          AppSpacing.verticalMd,

          // =====================================================
          // تواريخ العقد
          // =====================================================

          Container(
            padding:
                const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius:
                  BorderRadius.circular(12),
              border: Border.all(
                color: AppColors.border,
              ),
            ),
            child: Column(
              children: [
                AppInfoRow(
                  icon:
                      Icons.calendar_month,
                  label: 'بداية العقد',
                  value: formatDate(
                    data[
                        'contractStartDate'],
                  ),
                ),

                AppSpacing.verticalMd,

                AppInfoRow(
                  icon: Icons.event,
                  label: 'نهاية العقد',
                  value: formatDate(
                    data[
                        'contractEndDate'],
                  ),
                ),

                AppSpacing.verticalMd,

                AppInfoRow(
                  icon: Icons.timelapse,
                  label: 'مدة العقد',
                  value: durationDays ==
                          null
                      ? 'غير محددة'
                      : '$durationDays يوم',
                ),
              ],
            ),
          ),

          AppSpacing.verticalMd,

          // =====================================================
          // أزرار الكميات والتفاصيل
          // =====================================================

          if (readOnly)
            AppOutlinedButton(
              text: 'عرض الإحصاءات',
              icon: Icons.insights_outlined,
              expanded: true,
              onPressed: onDetails,
            )
          else
            Row(
              children: [
                // =================================================
                // إضافة كمية
                // =================================================

                Expanded(
                  child: AppButton(
                    text: isCompleted
                        ? 'تم التنفيذ'
                        : 'إضافة كمية',
                    icon: isCompleted
                        ? Icons.check_circle
                        : Icons.add_chart,
                    expanded: true,
                    onPressed: isCompleted
                        ? null
                        : onAddQuantity,
                  ),
                ),

                AppSpacingHorizontal.sm,

                // =================================================
                // التفاصيل
                // =================================================

                Expanded(
                  child: AppOutlinedButton(
                    text: hasDetails
                        ? 'التفاصيل'
                        : 'إضافة التفاصيل',
                    icon: hasDetails
                        ? Icons.edit_note
                        : Icons.playlist_add,
                    expanded: true,
                    onPressed: onDetails,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

// =============================================================
// ملصق «بنود مفتوحة» لبند لم تُدخل تكلفته
// =============================================================
// يظهر في رأس بطاقة البند، ويفتح صفحة التفاصيل والتكاليف
// عند الضغط عليه.

class _OpenCostsBadge extends StatelessWidget {
  final VoidCallback onTap;

  const _OpenCostsBadge({
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message:
          'لم تُدخل تكاليف هذا البند — اضغط لفتح صفحة التفاصيل '
          'وإدخال التكاليف',
      child: Material(
        color: AppColors.warning.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          onTap: AppTapFeedback.withTap(onTap),
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 5,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  Icons.receipt_long_outlined,
                  size: 14,
                  color: AppColors.warning,
                ),
                const SizedBox(width: 4),
                Text(
                  'بنود مفتوحة',
                  style: TextStyle(
                    color: AppColors.warning,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// =============================================================
// خيار مصدر الكمية التعاقدية
// =============================================================

class _SourceOptionCard extends StatelessWidget {
  const _SourceOptionCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(icon, color: color),
          ),
          AppSpacing.horizontalSm,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppTextStyles.cardTitle),
                AppSpacing.verticalXs,
                Text(subtitle, style: AppTextStyles.small),
              ],
            ),
          ),
          const Icon(
            Icons.chevron_left,
            size: 18,
            color: AppColors.textSecondary,
          ),
        ],
      ),
    );
  }
}

// =============================================================
// البنود المدخلة يدويًا — إدخال الكمية التعاقدية
// =============================================================
// يعرض بنود المشروع التي أُدخلت يدويًا (customItem) فقط، ويدخل
// مدير التكلفة والإنتاج كميتها التعاقدية أو يعدّلها. إنشاء البند
// المخصص صلاحية مدير إدارة المشاريع.

class _ManualItemsQuantityPage extends StatefulWidget {
  final String projectId;

  const _ManualItemsQuantityPage({required this.projectId});

  @override
  State<_ManualItemsQuantityPage> createState() =>
      _ManualItemsQuantityPageState();
}

class _ManualItemsQuantityPageState extends State<_ManualItemsQuantityPage> {
  CollectionReference<Map<String, dynamic>> get _items =>
      FirebaseFirestore.instance.collection('items');

  String _text(dynamic value, {String fallback = ''}) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? fallback : text;
  }

  double _toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '') ?? 0;
  }

  String _formatNumber(double value) {
    if (value == value.roundToDouble()) return value.toInt().toString();
    return value.toStringAsFixed(2);
  }

  double? _parseNumber(String value) {
    final normalized = value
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
        .replaceAll(',', '.')
        .trim();

    return double.tryParse(normalized);
  }

  /// حوار إدخال الكمية التعاقدية للبند المخصص المختار.
  Future<void> _showContractQuantityDialog(
    String itemId,
    Map<String, dynamic> data,
  ) async {
    final contractQuantity = _toDouble(data['contractQuantity']);
    final executedQuantity = _toDouble(data['executedQuantity']);
    final unit = _text(data['unit']);
    final name = _text(data['name'], fallback: 'بند مخصص');

    final controller = TextEditingController(
      text: contractQuantity == contractQuantity.roundToDouble()
          ? contractQuantity.toInt().toString()
          : contractQuantity.toString(),
    );

    final double? newContract = await showDialog<double>(
      context: context,
      builder: (dialogContext) {
        String? errorText;

        return StatefulBuilder(
          builder: (context, setState) {
            return Directionality(
              textDirection: TextDirection.rtl,
              child: AlertDialog(
                title: const Row(
                  children: [
                    Icon(
                      Icons.assignment_outlined,
                      color: AppColors.primary,
                    ),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text('الكمية التعاقدية'),
                    ),
                  ],
                ),
                content: SizedBox(
                  width: 420,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(name, style: AppTextStyles.cardTitle),
                      AppSpacing.verticalMd,
                      AppInfoRow(
                        icon: Icons.assignment,
                        label: 'الكمية التعاقدية الحالية',
                        value: '${_formatNumber(contractQuantity)} $unit',
                      ),
                      AppSpacing.verticalSm,
                      AppInfoRow(
                        icon: Icons.done_all,
                        label: 'الكمية المنفذة',
                        value: '${_formatNumber(executedQuantity)} $unit',
                      ),
                      AppSpacing.verticalLg,
                      TextField(
                        controller: controller,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        autofocus: true,
                        decoration: InputDecoration(
                          labelText: 'الكمية التعاقدية',
                          hintText: 'أدخل الكمية التعاقدية',
                          suffixText: unit.isEmpty ? null : unit,
                          prefixIcon: const Icon(Icons.numbers_outlined),
                          errorText: errorText,
                          border: const OutlineInputBorder(),
                        ),
                        onChanged: (value) {
                          final entered = _parseNumber(value);

                          setState(() {
                            if (entered == null) {
                              errorText = 'أدخل كمية صحيحة';
                            } else if (entered <= 0) {
                              errorText = 'يجب أن تكون الكمية أكبر من صفر';
                            } else if (entered < executedQuantity) {
                              errorText = 'لا تقل عن الكمية المنفذة '
                                  '(${_formatNumber(executedQuantity)} $unit)';
                            } else {
                              errorText = null;
                            }
                          });
                        },
                      ),
                      AppSpacing.verticalSm,
                      Text(
                        'لا يمكن أن تقل الكمية التعاقدية عن الكمية المنفذة '
                        '(${_formatNumber(executedQuantity)} $unit).',
                        style: AppTextStyles.bodySecondary,
                      ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: const Text('إلغاء'),
                  ),
                  ElevatedButton.icon(
                    onPressed: () {
                      final entered = _parseNumber(controller.text);

                      if (entered == null || entered <= 0) {
                        setState(() {
                          errorText = 'أدخل كمية صحيحة أكبر من صفر';
                        });
                        return;
                      }

                      if (entered < executedQuantity) {
                        setState(() {
                          errorText = 'لا تقل عن الكمية المنفذة '
                              '(${_formatNumber(executedQuantity)} $unit)';
                        });
                        return;
                      }

                      Navigator.pop(dialogContext, entered);
                    },
                    icon: const Icon(Icons.save),
                    label: const Text('حفظ الكمية'),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    controller.dispose();

    if (newContract == null) return;

    await _saveContractQuantity(itemId, newContract);
  }

  /// حفظ الكمية التعاقدية بعد التحقق منها داخل معاملة.
  Future<void> _saveContractQuantity(
    String itemId,
    double quantity,
  ) async {
    try {
      await FirebaseFirestore.instance.runTransaction((transaction) async {
        final ref = _items.doc(itemId);
        final snapshot = await transaction.get(ref);

        if (!snapshot.exists) {
          throw Exception('البند غير موجود');
        }

        final data = snapshot.data() ?? <String, dynamic>{};
        final executed = _toDouble(data['executedQuantity']);

        if (quantity < executed) {
          throw Exception(
            'لا يمكن أن تقل الكمية التعاقدية عن الكمية المنفذة',
          );
        }

        transaction.update(ref, <String, dynamic>{
          'contractQuantity': quantity,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      });

      try {
        await ProjectCostSync.applyTotals(widget.projectId);
      } catch (e) {
        debugPrint('تعذرت مزامنة تكاليف المشروع: $e');
      }

      if (!mounted) return;

      AppWidgets.showSuccess(context, 'تم حفظ الكمية التعاقدية بنجاح');
    } catch (e) {
      if (!mounted) return;

      AppWidgets.showError(
        context,
        e.toString().replaceFirst('Exception: ', ''),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: 'البنود المدخلة يدويًا',
      showBackButton: true,
      child: AppPage(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _items
              .where('projectId', isEqualTo: widget.projectId)
              .snapshots(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const AppLoading(message: 'جاري تحميل البنود...');
            }

            if (snapshot.hasError) {
              return const AppError(message: 'حدث خطأ أثناء تحميل البنود');
            }

            final docs = (snapshot.data?.docs ??
                    <QueryDocumentSnapshot<Map<String, dynamic>>>[])
                .where((doc) => doc.data()['customItem'] == true)
                .toList();

            docs.sort(
              (a, b) => _text(a.data()['name'])
                  .compareTo(_text(b.data()['name'])),
            );

            if (docs.isEmpty) {
              return const AppEmpty(
                icon: Icons.edit_note_outlined,
                title: 'لا توجد بنود مدخلة يدويًا',
                message:
                    'يُضاف البند المخصص من إدارة المشاريع، ثم تُدخل '
                    'الكمية التعاقدية هنا.',
              );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const AppPageHeader(
                  title: 'البنود المدخلة يدويًا',
                  subtitle: 'اختر بندًا لإدخال كميته التعاقدية أو تعديلها.',
                  icon: Icons.edit_note_outlined,
                ),
                AppSpacing.verticalMd,
                for (final doc in docs) ...[
                  _ManualItemCard(
                    data: doc.data(),
                    onTap: () =>
                        _showContractQuantityDialog(doc.id, doc.data()),
                  ),
                  AppSpacing.verticalSm,
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

// =============================================================
// بطاقة بند مدخل يدويًا مع الكمية التعاقدية
// =============================================================

class _ManualItemCard extends StatelessWidget {
  const _ManualItemCard({
    required this.data,
    required this.onTap,
  });

  final Map<String, dynamic> data;
  final VoidCallback onTap;

  double _toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '') ?? 0;
  }

  String _formatNumber(double value) {
    if (value == value.roundToDouble()) return value.toInt().toString();
    return value.toStringAsFixed(2);
  }

  String _text(dynamic value, {String fallback = ''}) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? fallback : text;
  }

  @override
  Widget build(BuildContext context) {
    final name = _text(data['name'], fallback: 'بند مخصص');
    final code = _text(data['code']);
    final unit = _text(data['unit']);
    final contract = _toDouble(data['contractQuantity']);
    final executed = _toDouble(data['executedQuantity']);
    final remaining = contract - executed;

    return AppCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: AppColors.qualityCostManager.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.edit_note_outlined,
                  color: AppColors.qualityCostManager,
                ),
              ),
              AppSpacing.horizontalMd,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      code.isEmpty ? name : '$name — $code',
                      style: AppTextStyles.cardTitle,
                    ),
                    AppSpacing.verticalXs,
                    const Text(
                      'بند مدخل يدويًا داخل هذا المشروع',
                      style: AppTextStyles.bodySecondary,
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_left,
                size: 18,
                color: AppColors.textSecondary,
              ),
            ],
          ),
          AppSpacing.verticalMd,
          AppInfoRow(
            icon: Icons.assignment,
            label: 'الكمية التعاقدية',
            value: '${_formatNumber(contract)} $unit',
          ),
          AppSpacing.verticalXs,
          AppInfoRow(
            icon: Icons.done_all,
            label: 'الكمية المنفذة',
            value: '${_formatNumber(executed)} $unit',
          ),
          AppSpacing.verticalXs,
          AppInfoRow(
            icon: Icons.pending_actions,
            label: 'المتبقي',
            value: '${_formatNumber(remaining)} $unit',
          ),
          AppSpacing.verticalSm,
          AppOutlinedButton(
            label: 'الكمية التعاقدية',
            icon: Icons.add_chart_outlined,
            expanded: true,
            onPressed: onTap,
          ),
        ],
      ),
    );
  }
}