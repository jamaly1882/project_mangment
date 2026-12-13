
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../core/constants/previous_prices.dart';
import '../../core/utils/costs.dart';
import '../../core/services/governorate_scope.dart';
import '../../core/services/previous_prices_import.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/widgets/app_widgets.dart';

import 'item_types_page.dart';

// =============================================================
// صفحة البنود
// =============================================================

class ItemBandPage extends StatefulWidget {
  const ItemBandPage({
    super.key,
  });

  @override
  State<ItemBandPage> createState() => _ItemBandPageState();
}

class _ItemBandPageState extends State<ItemBandPage> {
  // ============================================================
  // Firestore
  // ============================================================

  final FirebaseFirestore firestore =
      FirebaseFirestore.instance;

  final CollectionReference<Map<String, dynamic>> items =
      FirebaseFirestore.instance.collection(
        'item_definitions',
      );

  GovernorateScope _scope = GovernorateScope.unresolved;
  bool _scopeLoading = true;
  bool _isSanaaScope = false;
  String _scopeGovernorateName = '';

  Query<Map<String, dynamic>> get _scopedItemsQuery => items.where(
        'governorateId',
        isEqualTo: _scope.governorateId,
      );

  @override
  void initState() {
    super.initState();
    _loadGovernorateScope();
  }

  Future<void> _loadGovernorateScope() async {
    final scope = await GovernorateScope.current();
    final governorateName = scope.isScoped
        ? await GovernorateNames.resolveById(scope.governorateId)
        : '';
    if (!mounted) return;
    setState(() {
      _scope = scope;
      _scopeGovernorateName = governorateName;
      _isSanaaScope = GovernorateNames.isSanaa(governorateName);
      _scopeLoading = false;
    });
  }

  // ============================================================
  // البحث
  // ============================================================

  final TextEditingController _searchController =
      TextEditingController();

  String _searchText = '';

  // ============================================================
  // Dispose
  // ============================================================

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  // ============================================================
  // فتح أنواع البند
  // ============================================================

  Future<void> openItemTypes(
    String itemDefinitionId,
    String itemDefinitionName,
  ) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ItemTypesPage(
          itemDefinitionId: itemDefinitionId,
          itemDefinitionName: itemDefinitionName,
        ),
      ),
    );
  }

  // ============================================================
  // إضافة / تعديل بند
  // ============================================================

  Future<void> showItemDialog({
    DocumentSnapshot<Map<String, dynamic>>? doc,
  }) async {
    if (!_scope.isValid || !_scope.isScoped || _scopeGovernorateName.isEmpty) {
      AppWidgets.showError(context, 'تعذر التحقق من محافظة الحساب.');
      return;
    }

    final controller = TextEditingController(
      text: doc?.data()?['name']?.toString() ?? '',
    );

    // كود البند في الترميز الهرمي: rd_01 / rd_02 / rd_03 …
    final codeController = TextEditingController(
      text: doc?.data()?['code']?.toString() ?? '',
    );

    final formKey = GlobalKey<FormState>();

    final bool isEditing = doc != null;

    // ==========================================================
    // بيانات البند الجديد
    // ==========================================================

    String? createdItemId;
    String? createdItemName;

    // ==========================================================
    // فتح Dialog
    // ==========================================================

    final bool? result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text(
              isEditing ? 'تعديل البند' : 'إضافة بند',
              style: AppTextStyles.sectionTitle,
            ),

            content: SizedBox(
              width: 480,
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextFormField(
                      controller: controller,
                      autofocus: true,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'اسم البند',
                        hintText: 'مثال: أعمال الحفر',
                        prefixIcon: Icon(
                          Icons.category_outlined,
                        ),
                      ),
                      validator: (value) {
                        if (value == null ||
                            value.trim().isEmpty) {
                          return 'أدخل اسم البند';
                        }

                        return null;
                      },
                    ),
                    AppSpacing.verticalSm,
                    TextFormField(
                      controller: codeController,
                      textDirection: TextDirection.ltr,
                      textInputAction: TextInputAction.done,
                      decoration: const InputDecoration(
                        labelText: 'كود البند',
                        hintText: 'rd_01',
                        prefixIcon: Icon(Icons.tag_outlined),
                        helperText:
                            'rd الطرق · bd المباني · dd السدود — ثم رقم البند',
                      ),
                      validator: (value) {
                        final text = (value ?? '').trim();
                        if (text.isEmpty) return null;
                        if (!bandCodePattern.hasMatch(text)) {
                          return 'الصيغة: rd_01';
                        }
                        return null;
                      },
                    ),
                  ],
                ),
              ),
            ),

            actions: [
              // ==================================================
              // إلغاء
              // ==================================================

              TextButton(
                onPressed: () {
                  Navigator.pop(
                    dialogContext,
                    false,
                  );
                },
                child: const Text(
                  'إلغاء',
                ),
              ),

              // ==================================================
              // إضافة / حفظ
              // ==================================================

              ElevatedButton.icon(
                onPressed: () async {
                  if (!formKey.currentState!.validate()) {
                    return;
                  }

                  final String name =
                      controller.text.trim();

                  final String code =
                      codeController.text.trim();

                  try {
                    // ==================================================
                    // التأكد من عدم التكرار
                    // ==================================================

                    final scopedSnapshot = await _scopedItemsQuery.get();
                    final duplicateName = scopedSnapshot.docs.any(
                      (item) =>
                          item.id != doc?.id &&
                          (item.data()['name'] ?? '').toString().trim() == name,
                    );

                    if (duplicateName) {
                      if (!dialogContext.mounted) {
                        return;
                      }

                      AppWidgets.showWarning(
                        dialogContext,
                        'هذا البند موجود مسبقاً',
                      );

                      return;
                    }

                    // منع تكرار كود البند.
                    if (code.isNotEmpty) {
                      final codeTaken = scopedSnapshot.docs.any(
                        (item) =>
                            item.id != doc?.id &&
                            (item.data()['code'] ?? '').toString().trim() == code,
                      );

                      if (codeTaken) {
                        if (!dialogContext.mounted) {
                          return;
                        }

                        AppWidgets.showWarning(
                          dialogContext,
                          'الكود $code مستخدم لبند آخر',
                        );

                        return;
                      }
                    }

                    // ==================================================
                    // إضافة بند جديد
                    // ==================================================

                    if (!isEditing) {
                      final DocumentReference<
                          Map<String, dynamic>> newDoc =
                          await items.add({
                        'name': name,
                        'code': code.isEmpty ? null : code,
                        'governorateId': _scope.governorateId,
                        'governorateName': _scopeGovernorateName,
                        'active': true,
                        'createdAt':
                            FieldValue.serverTimestamp(),
                        'updatedAt':
                            FieldValue.serverTimestamp(),
                      });

                      // حفظ بيانات البند الجديد
                      createdItemId = newDoc.id;
                      createdItemName = name;

                      if (!dialogContext.mounted) {
                        return;
                      }

                      Navigator.pop(
                        dialogContext,
                        true,
                      );

                      return;
                    }

                    // ==================================================
                    // تعديل البند
                    // ==================================================

                    await doc.reference.update({
                      'name': name,
                      'code': code.isEmpty ? null : code,
                      'updatedAt':
                          FieldValue.serverTimestamp(),
                    });

                    if (!dialogContext.mounted) {
                      return;
                    }

                    Navigator.pop(
                      dialogContext,
                      true,
                    );
                  } catch (e) {
                    if (!dialogContext.mounted) {
                      return;
                    }

                    AppWidgets.showError(
                      dialogContext,
                      'حدث خطأ: $e',
                    );
                  }
                },
                icon: const Icon(
                  Icons.save_outlined,
                ),
                label: Text(
                  isEditing ? 'حفظ' : 'إضافة',
                ),
              ),
            ],
          ),
        );
      },
    );

    // ==========================================================
    // التخلص من Controller
    // ==========================================================

    controller.dispose();
    codeController.dispose();

    // ==========================================================
    // إلغاء
    // ==========================================================

    if (!mounted || result != true) {
      return;
    }

    // ==========================================================
    // إضافة بند جديد
    // ==========================================================

    if (!isEditing &&
        createdItemId != null &&
        createdItemName != null) {
      AppWidgets.showSuccess(
        context,
        'تمت إضافة البند بنجاح',
      );

      // ========================================================
      // فتح صفحة إضافة النوع مباشرة
      // ========================================================

      await openItemTypes(
        createdItemId!,
        createdItemName!,
      );

      return;
    }

    // ==========================================================
    // تعديل بند
    // ==========================================================

    if (isEditing) {
      AppWidgets.showSuccess(
        context,
        'تم تعديل البند بنجاح',
      );
    }
  }

  // ============================================================
  // تفعيل / تعطيل البند
  // ============================================================

  Future<void> toggleItem(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) async {
    final data = doc.data();

    if (data == null) {
      return;
    }

    final bool isActive =
        data['active'] != false;

    final String name =
        data['name']?.toString() ?? 'هذا البند';

    // ==========================================================
    // تأكيد التعطيل
    // ==========================================================

    if (isActive) {
      final bool confirmed =
          await AppWidgets.showConfirmDialog(
        context: context,
        title: 'تعطيل البند',
        message:
            'هل تريد تعطيل البند "$name"؟',
        confirmText: 'تعطيل',
        cancelText: 'إلغاء',
        danger: true,
      );

      if (!confirmed) {
        return;
      }
    }

    // ==========================================================
    // تحديث الحالة
    // ==========================================================

    try {
      await doc.reference.update({
        'active': !isActive,
        'updatedAt':
            FieldValue.serverTimestamp(),
      });

      if (!mounted) {
        return;
      }

      AppWidgets.showSuccess(
        context,
        isActive
            ? 'تم تعطيل البند'
            : 'تم تفعيل البند',
      );
    } catch (e) {
      if (!mounted) {
        return;
      }

      AppWidgets.showError(
        context,
        'حدث خطأ أثناء تغيير حالة البند: $e',
      );
    }
  }

  // ============================================================
  // حذف البند
  // ============================================================

  Future<void> deleteItem(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) async {
    final data = doc.data();

    if (data == null) {
      return;
    }

    final String name =
        data['name']?.toString() ?? 'هذا البند';

    // ==========================================================
    // تأكيد الحذف
    // ==========================================================

    final bool confirmed =
        await AppWidgets.showConfirmDialog(
      context: context,
      title: 'حذف البند',
      message:
          'هل أنت متأكد من حذف "$name"؟\n\n'
          'سيتم حذف البند نهائياً.',
      confirmText: 'حذف',
      cancelText: 'إلغاء',
      danger: true,
    );

    if (!confirmed) {
      return;
    }

    // ==========================================================
    // الحذف
    // ==========================================================

    try {
      await doc.reference.delete();

      if (!mounted) {
        return;
      }

      AppWidgets.showSuccess(
        context,
        'تم حذف البند بنجاح',
      );
    } catch (e) {
      if (!mounted) {
        return;
      }

      AppWidgets.showError(
        context,
        'حدث خطأ أثناء حذف البند: $e',
      );
    }
  }

  // ============================================================
  // فلترة البنود
  // ============================================================

  List<QueryDocumentSnapshot<Map<String, dynamic>>>
      filterItems(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    final String search =
        _searchText.trim().toLowerCase();

    if (search.isEmpty) {
      return docs;
    }

    return docs.where(
      (doc) {
        final data = doc.data();

        final String name =
            data['name']
                    ?.toString()
                    .toLowerCase() ??
                '';

        final String code =
            (data['code'] ?? '').toString().toLowerCase();

        return name.contains(search) || code.contains(search);
      },
    ).toList();
  }

  // ============================================================
  // عدد البنود النشطة
  // ============================================================

  int countActive(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    return docs.where(
      (doc) {
        return doc.data()['active'] != false;
      },
    ).length;
  }

  // ============================================================
  // عدد البنود غير النشطة
  // ============================================================

  int countInactive(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    return docs.where(
      (doc) {
        return doc.data()['active'] == false;
      },
    ).length;
  }

  // ============================================================
  // استيراد أسعار 1447هـ (سعر سابق)
  // ============================================================

  /// يضيف أقسام الأعمال الثلاثة (ترابية / إسفلتية / إنشائية) وأنواعها
  /// المسعّرة من خلاصة أسعار 1447هـ، دون تكرار أو تعديل لما هو موجود.
  Future<void> importPreviousPrices() async {
    if (!_scope.isValid || !_scope.isScoped || !_isSanaaScope) {
      AppWidgets.showWarning(
        context,
        'قائمة أسعار 1447هـ المرجعية مخصصة لمحافظة صنعاء فقط.',
      );
      return;
    }

    final bool confirmed = await AppWidgets.showConfirmDialog(
      context: context,
      title: 'استيراد أسعار 1447هـ',
      message:
          'سيتم إضافة البنود والأنواع التالية من خلاصة أسعار 1447هـ:\n\n'
          '• ${PreviousPrices.bandsCount} بنود (أقسام أعمال).\n'
          '• ${PreviousPrices.typesCount} نوعًا، منها '
          '${PreviousPrices.pricedTypesCount} بسعر سابق محدد.\n\n'
          'الترميز: البند rd_01 / rd_02 / rd_03، '
          'والنوع rd_0101 … حسب ترتيبه في الملف.\n\n'
          'لا يتم حذف أي بند أو نوع، ولا تتكرر الأنواع، '
          'والأنواع القديمة بأكواد رقمية تُعاد ترميزها إلى الصيغة الجديدة '
          'مع الحفاظ على الاسم والوحدة والسعر.',
      confirmText: 'بدء الاستيراد',
    );

    if (!confirmed || !mounted) return;

    // نسبة التقدم (0..1) تُحدَّث أثناء الاستيراد.
    final progress = ValueNotifier<double>(0);

    var total = PreviousPrices.bandsCount;

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('جارٍ استيراد أسعار 1447هـ'),
            content: ValueListenableBuilder<double>(
              valueListenable: progress,
              builder: (context, value, child) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LinearProgressIndicator(value: value),
                    const SizedBox(height: 12),
                    Text(
                      'تمت معالجة ${(value * total).round()} من $total بنود',
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );

    PreviousPricesImportResult? result;
    String? failure;

    try {
      result = await PreviousPricesImporter.import(
        scope: _scope,
        onProgress: (processed, count) {
          total = count == 0 ? 1 : count;
          progress.value = (processed / total).clamp(0.0, 1.0);
        },
      );
    } catch (e) {
      failure = e.toString();
    } finally {
      progress.value = 1;
    }

    if (!mounted) {
      progress.dispose();
      return;
    }

    // إغلاق حوار التقدم.
    Navigator.of(context, rootNavigator: true).pop();
    progress.dispose();
    if (!mounted) return;

    if (failure != null) {
      AppWidgets.showError(context, 'تعذر الاستيراد:\n$failure');
      return;
    }

    final summary = result!;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('نتيجة استيراد أسعار 1447هـ'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppInfoRow(
                    label: 'بنود جديدة',
                    value: '${summary.bandsCreated}',
                    icon: Icons.category_outlined,
                  ),
                  AppInfoRow(
                    label: 'بنود موجودة مسبقًا',
                    value: '${summary.bandsExisting}',
                    icon: Icons.check_circle_outline,
                  ),
                  AppInfoRow(
                    label: 'أنواع جديدة',
                    value: '${summary.typesCreated}',
                    icon: Icons.list_alt_outlined,
                  ),
                  AppInfoRow(
                    label: 'أنواع موجودة مسبقًا',
                    value: '${summary.typesSkipped}',
                    icon: Icons.remove_circle_outline,
                  ),
                  if (summary.typesRenumbered > 0)
                    AppInfoRow(
                      label: 'أنواع أُعيد ترميزها',
                      value: '${summary.typesRenumbered}',
                      icon: Icons.tag_outlined,
                    ),
                  if (summary.failed > 0)
                    AppInfoRow(
                      label: 'عمليات فشلت',
                      value: '${summary.failed}',
                      icon: Icons.error_outline,
                    ),
                  if (summary.errors.isNotEmpty) ...[
                    AppSpacing.verticalSm,
                    Text(
                      summary.errors.take(3).join('\n'),
                      style: AppTextStyles.small,
                    ),
                  ],
                  AppSpacing.verticalSm,
                  Text(
                    'افتح «الأنواع» داخل أي بند لترى الكود والوحدة وسعر 1447هـ.',
                    style: AppTextStyles.bodySecondary,
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('تم'),
              ),
            ],
          ),
        );
      },
    );

    if (!mounted) return;
    setState(() {});
    AppWidgets.showSuccess(
      context,
      summary.typesCreated == 0 && summary.typesRenumbered == 0
          ? 'كل البنود والأنواع موجودة ومُرمَّزة بالفعل.'
          : 'تم الاستيراد: ${summary.typesCreated} جديد، '
              '${summary.typesRenumbered} أُعيد ترميزه.',
    );
  }

  // ============================================================
  // الصفحة
  // ============================================================

  @override
  Widget build(
    BuildContext context,
  ) {
    if (_scopeLoading) {
      return const AppScaffold(
        title: 'البنود',
        child: AppLoading(message: 'جاري التحقق من محافظة الحساب...'),
      );
    }
    if (!_scope.isValid || !_scope.isScoped || _scopeGovernorateName.isEmpty) {
      return AppScaffold(
        title: 'البنود',
        child: AppError(
          message: 'تعذر التحقق من محافظة الحساب. راجع المسؤول.',
          onRetry: _loadGovernorateScope,
        ),
      );
    }

    return AppScaffold(
      title: 'بنود $_scopeGovernorateName',

      // ========================================================
      // أزرار أعلى الصفحة
      // ========================================================

      actions: [
        // ======================================================
        // تحديث
        // ======================================================

        IconButton(
          tooltip: 'تحديث',
          onPressed: () {
            setState(() {});
          },
          icon: const Icon(
            Icons.refresh_outlined,
          ),
        ),

        // ======================================================
        // استيراد أسعار 1447هـ
        // ======================================================

        if (_isSanaaScope)
          IconButton(
            tooltip: 'استيراد أسعار 1447هـ لصنعاء',
            onPressed: importPreviousPrices,
            icon: const Icon(Icons.cloud_download_outlined),
          ),

        // ======================================================
        // إضافة
        // ======================================================

        IconButton(
          tooltip: 'إضافة بند',
          onPressed: () {
            showItemDialog();
          },
          icon: const Icon(
            Icons.add,
          ),
        ),

        const SizedBox(
          width: 8,
        ),
      ],

      // ========================================================
      // زر الإضافة العائم
      // ========================================================

      floatingActionButton:
          FloatingActionButton.extended(
        onPressed: () {
          showItemDialog();
        },
        icon: const Icon(
          Icons.add,
        ),
        label: const Text(
          'إضافة بند',
        ),
      ),

      // ========================================================
      // المحتوى
      // ========================================================

      child: Directionality(
        textDirection: TextDirection.rtl,

        child: StreamBuilder<
            QuerySnapshot<Map<String, dynamic>>>(
          stream: _scopedItemsQuery.snapshots(),

          builder: (
            context,
            snapshot,
          ) {
            // ==================================================
            // التحميل
            // ==================================================

            if (snapshot.connectionState ==
                ConnectionState.waiting) {
              return AppPage(
                child: AppLoading(
                  message:
                      'جاري تحميل البنود...',
                ),
              );
            }

            // ==================================================
            // الخطأ
            // ==================================================

            if (snapshot.hasError) {
              return AppPage(
                child: AppError(
                  message:
                      'حدث خطأ أثناء تحميل البنود',
                  onRetry: () {
                    setState(() {});
                  },
                ),
              );
            }

            // ==================================================
            // جميع البنود
            // ==================================================

            final allDocs =
                snapshot.data?.docs.toList() ?? [];

            // ==================================================
            // ترتيب البنود حسب الاسم
            // ==================================================

            allDocs.sort(
              (a, b) {
                final String nameA =
                    a.data()['name']?.toString() ??
                        '';

                final String nameB =
                    b.data()['name']?.toString() ??
                        '';

                return nameA.compareTo(nameB);
              },
            );

            // ==================================================
            // البنود بعد البحث
            // ==================================================

            final docs = filterItems(
              allDocs,
            );

            // ==================================================
            // الصفحة
            // ==================================================

            return AppPage(
              child: Column(
                crossAxisAlignment:
                    CrossAxisAlignment.stretch,
                children: [
                  // ==================================================
                  // رأس الصفحة
                  // ==================================================

                  AppPageHeader(
                    title: 'إدارة البنود',
                    subtitle:
                        'إضافة البنود وتعديلها وإدارة أنواع كل بند.',
                    icon:
                        Icons.category_outlined,
                    trailing: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (_isSanaaScope)
                          AppOutlinedButton(
                            text: 'استيراد أسعار 1447هـ لصنعاء',
                            icon: Icons.cloud_download_outlined,
                            onPressed: importPreviousPrices,
                          ),
                        AppButton(
                          text: 'إضافة بند',
                          icon: Icons.add,
                          onPressed: () {
                            showItemDialog();
                          },
                        ),
                      ],
                    ),
                  ),

                  AppSpacing.verticalLg,

                  // ==================================================
                  // البحث
                  // ==================================================

                  AppTextField(
                    controller:
                        _searchController,
                    label: 'البحث',
                    hint:
                        'ابحث باسم البند',
                    prefixIcon:
                        Icons.search,
                    onChanged: (value) {
                      setState(() {
                        _searchText = value;
                      });
                    },
                  ),

                  AppSpacing.verticalLg,

                  // ==================================================
                  // الإحصائيات
                  // ==================================================

                  AppSectionTitle(
                    title: 'نظرة عامة',
                    icon:
                        Icons.analytics_outlined,
                  ),

                  AppSpacing.verticalMd,

                  AppResponsiveGrid(
                    minItemWidth: 220,
                    spacing: 16,
                    children: [
                      // ================================================
                      // إجمالي البنود
                      // ================================================

                      AppStatCard(
                        title:
                            'إجمالي البنود',
                        value:
                            '${allDocs.length}',
                        icon:
                            Icons.category_outlined,
                        color:
                            AppColors.primary,
                      ),

                      // ================================================
                      // البنود النشطة
                      // ================================================

                      AppStatCard(
                        title:
                            'البنود النشطة',
                        value:
                            '${countActive(allDocs)}',
                        icon:
                            Icons.check_circle_outline,
                        color:
                            AppColors.success,
                      ),

                      // ================================================
                      // البنود المعطلة
                      // ================================================

                      AppStatCard(
                        title:
                            'البنود المعطلة',
                        value:
                            '${countInactive(allDocs)}',
                        icon:
                            Icons.cancel_outlined,
                        color:
                            AppColors.danger,
                      ),

                      // ================================================
                      // أسعار 1447هـ المرجعية
                      // ================================================

                      AppStatCard(
                        title:
                            'أنواع بسعر 1447هـ',
                        value:
                            '${_isSanaaScope ? PreviousPrices.pricedTypesCount : 0}',
                        icon:
                            Icons.price_change_outlined,
                        color:
                            AppColors.info,
                      ),
                    ],
                  ),

                  AppSpacing.verticalXl,

                  // ==================================================
                  // عنوان القائمة
                  // ==================================================

                  AppSectionTitle(
                    title:
                        'قائمة البنود',
                    icon:
                        Icons.list_alt_outlined,
                    trailing: Text(
                      '${docs.length} بند',
                      style:
                          AppTextStyles.bodySecondary,
                    ),
                  ),

                  AppSpacing.verticalMd,

                  // ==================================================
                  // لا توجد بيانات
                  // ==================================================

                  if (docs.isEmpty)
                    AppEmpty(
                      message:
                          _searchText
                                  .trim()
                                  .isEmpty
                              ? 'لا توجد بنود حتى الآن'
                              : 'لا توجد نتائج مطابقة للبحث',
                      icon:
                          Icons.category_outlined,
                    )

                  // ==================================================
                  // البنود
                  // ==================================================

                  else
                    ...docs.map(
                      (doc) {
                        final data =
                            doc.data();

                        final String name =
                            data['name']
                                    ?.toString() ??
                                'بدون اسم';

                        final bool active =
                            data['active'] !=
                                false;

                        // إن كان البند مستوردًا من خلاصة 1447هـ نعرض
                        // عدد أنواعه ونطاق أسعاره السابقة.
                        final String bandCode =
                            (data['code'] ?? '').toString().trim();

                        final String bandKey =
                            (data['previousPriceBandKey'] ??
                                    '')
                                .toString();
                        final importedBand = !_isSanaaScope || bandKey.isEmpty
                            ? null
                            : PreviousPrices.bandByKey(bandKey);
                        String? detailText;

                        if (importedBand != null) {
                          final parts = <String>[
                            '${importedBand.typesCount} نوعًا',
                            '${importedBand.pricedTypesCount} بسعر $previousPricesYear',
                          ];

                          final range = importedBand.priceRange;

                          if (range != null) {
                            parts.add(
                              'من ${ProjectCosts.formatMoney(range.$1)} '
                              'إلى ${ProjectCosts.formatMoney(range.$2)}',
                            );
                          }

                          detailText = parts.join(' — ');
                        }

                        return _ItemCard(
                          name: name,
                          active: active,
                          code: bandCode.isEmpty ? null : bandCode,
                          detailText: detailText,

                          // ==========================================
                          // الأنواع
                          // ==========================================

                          onTypes: () {
                            openItemTypes(
                              doc.id,
                              name,
                            );
                          },

                          // ==========================================
                          // تعديل
                          // ==========================================

                          onEdit: () {
                            showItemDialog(
                              doc: doc,
                            );
                          },

                          // ==========================================
                          // تفعيل / تعطيل
                          // ==========================================

                          onToggle: () {
                            toggleItem(
                              doc,
                            );
                          },

                          // ==========================================
                          // حذف
                          // ==========================================

                          onDelete: () {
                            deleteItem(
                              doc,
                            );
                          },
                        );
                      },
                    ),

                  AppSpacing.verticalXl,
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
// بطاقة البند
// =============================================================

class _ItemCard extends StatelessWidget {
  final String name;
  final bool active;

  /// كود البند في الترميز الهرمي (rd_01).
  final String? code;

  /// سطر معلومات إضافي (مثل عدد الأنواع المستوردة ونطاق أسعار 1447هـ).
  final String? detailText;

  final VoidCallback onTypes;
  final VoidCallback onEdit;
  final VoidCallback onToggle;
  final VoidCallback onDelete;

  const _ItemCard({
    required this.name,
    required this.active,
    this.code,
    this.detailText,
    required this.onTypes,
    required this.onEdit,
    required this.onToggle,
    required this.onDelete,
  });

  @override
  Widget build(
    BuildContext context,
  ) {
    return AppCard(
      margin: const EdgeInsets.only(
        bottom: 12,
      ),

      child: Padding(
        padding: const EdgeInsets.all(4),

        child: Column(
          children: [
            // ========================================================
            // معلومات البند
            // ========================================================

            Row(
              children: [
                Container(
                  width: 54,
                  height: 54,

                  decoration:
                      BoxDecoration(
                    color:
                        AppColors.primary.withValues(
                      alpha: 0.10,
                    ),
                    borderRadius:
                        BorderRadius.circular(
                      15,
                    ),
                  ),

                  child: const Icon(
                    Icons.category_outlined,
                    color:
                        AppColors.primary,
                    size: 28,
                  ),
                ),

                const SizedBox(
                  width: 14,
                ),

                Expanded(
                  child: Column(
                    crossAxisAlignment:
                        CrossAxisAlignment.start,

                    children: [
                      Text(
                        name,
                        style:
                            AppTextStyles.cardTitle,
                      ),

                      const SizedBox(
                        height: 7,
                      ),

                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          AppStatusBadge(
                            text: active
                                ? 'نشط'
                                : 'معطل',

                            color: active
                                ? AppColors.success
                                : AppColors.danger,
                          ),
                          if (code != null)
                            AppStatusBadge(
                              text: code!,
                              color: AppColors.info,
                            ),
                        ],
                      ),

                      if (detailText != null) ...[
                        const SizedBox(
                          height: 6,
                        ),
                        Text(
                          detailText!,
                          style:
                              AppTextStyles.bodySecondary,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),

            AppSpacing.verticalMd,

            // ========================================================
            // الإجراءات
            // ========================================================

            Wrap(
              spacing: 8,
              runSpacing: 8,

              children: [
                // ======================================================
                // الأنواع
                // ======================================================

                AppButton(
                  text: 'الأنواع',
                  icon:
                      Icons.list_alt_outlined,
                  onPressed: onTypes,
                ),

                // ======================================================
                // تعديل
                // ======================================================

                AppOutlinedButton(
                  text: 'تعديل',
                  icon:
                      Icons.edit_outlined,
                  onPressed: onEdit,
                ),

                // ======================================================
                // تفعيل / تعطيل
                // ======================================================

                AppOutlinedButton(
                  text: active
                      ? 'تعطيل'
                      : 'تفعيل',
                  icon: active
                      ? Icons
                          .visibility_off_outlined
                      : Icons
                          .visibility_outlined,
                  onPressed: onToggle,
                ),

                // ======================================================
                // حذف
                // ======================================================

                AppOutlinedButton(
                  text: 'حذف',
                  icon:
                      Icons.delete_outline,
                  onPressed: onDelete,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

