import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/services/project_access.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/costs.dart';
import '../../core/widgets/app_widgets.dart';

// =============================================================
// مشتريات مركزية — أوامر الشراء وطلبات الاحتياج المعتمدة
// =============================================================

class CentralPurchasingPage extends StatefulWidget {
  const CentralPurchasingPage({
    super.key,
    this.isHome = false,
    this.readOnly = false,
  });

  final bool isHome;
  final bool readOnly;

  @override
  State<CentralPurchasingPage> createState() => _CentralPurchasingPageState();
}

class _CentralPurchasingPageState extends State<CentralPurchasingPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  ProjectAccess _access = ProjectAccess.pending;

  @override
  void initState() {
    super.initState();
    _loadAccess();
  }

  Future<void> _loadAccess() async {
    final access = await ProjectAccess.resolve();
    if (!mounted) return;
    setState(() => _access = access);
  }

  String _statusFilter = 'all';
  bool _saving = false;

  static const Map<String, String> _statusLabels = <String, String>{
    'pending': 'قيد الشراء',
    'approved': 'معتمد',
    'delivered': 'تم التوريد',
    'cancelled': 'ملغي',
  };

  String _text(dynamic v, {String fallback = ''}) {
    final s = (v ?? '').toString().trim();
    return s.isEmpty ? fallback : s;
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'delivered':
        return AppColors.success;
      case 'approved':
        return AppColors.info;
      case 'cancelled':
        return AppColors.danger;
      case 'pending':
      default:
        return AppColors.warning;
    }
  }

  Future<void> _logout() async {
    await FirebaseAuth.instance.signOut();
    if (!mounted) return;
    Navigator.of(context).pushNamedAndRemoveUntil('/', (route) => false);
  }

  Future<void> _openCreateOrder({
    List<QueryDocumentSnapshot<Map<String, dynamic>>>? projectsList,
    Map<String, dynamic>? fromNeedRequest,
    String? needRequestId,
  }) async {
    if (!_access.isResolved || !_access.scope.isValid) {
      AppWidgets.showError(context, 'تعذر التحقق من نطاق المحافظة.');
      return;
    }
    final projects = projectsList ?? await _access
        .projectsStream(_firestore.collection('projects'))
        .first;
    if (fromNeedRequest != null &&
        !_access.allowsRecord(
          fromNeedRequest['projectId']?.toString(),
          fromNeedRequest['governorateId']?.toString(),
        )) {
      AppWidgets.showError(context, 'طلب الاحتياج خارج نطاق محافظتك.');
      return;
    }

    String selectedProjectId =
        _text(fromNeedRequest?['projectId']).isNotEmpty
            ? _text(fromNeedRequest?['projectId'])
            : (projects.isNotEmpty ? projects.first.id : '');
    String categoryKey = _text(
      fromNeedRequest?['categoryKey'],
      fallback: ProjectCosts.categories.first.key,
    );
    if (ProjectCosts.categoryByKey(categoryKey) == null) {
      categoryKey = ProjectCosts.categories.first.key;
    }

    final itemCtrl = TextEditingController(
      text: _text(fromNeedRequest?['title']),
    );
    final supplierCtrl = TextEditingController();
    final qtyCtrl = TextEditingController(
      text: fromNeedRequest != null
          ? ProjectCosts.toEditText(
              ProjectCosts.nonNegative(fromNeedRequest['quantity']),
            )
          : '1',
    );
    final unitCtrl = TextEditingController(
      text: _text(fromNeedRequest?['unit'], fallback: 'وحدة'),
    );
    final unitPriceCtrl = TextEditingController();
    final noteCtrl = TextEditingController(
      text: _text(fromNeedRequest?['note']),
    );

    if (!mounted) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('أمر شراء مركزي جديد'),
          content: SizedBox(
            width: 500,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (projects.isNotEmpty) ...[
                    AppDropdown<String>(
                      label: 'المشروع',
                      value: projects.any((p) => p.id == selectedProjectId)
                          ? selectedProjectId
                          : '',
                      items: [
                        const DropdownMenuItem<String>(
                          value: '',
                          child: Text('شراء مركزي عام (للمخازن)'),
                        ),
                        for (final doc in projects)
                          DropdownMenuItem<String>(
                            value: doc.id,
                            child: Text(
                              _text(doc.data()['name'], fallback: 'مشروع'),
                            ),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setDialogState(() => selectedProjectId = v);
                        }
                      },
                    ),
                    AppSpacing.verticalSm,
                  ],
                  AppDropdown<String>(
                    label: 'تصنيف التكلفة',
                    value: categoryKey,
                    items: [
                      for (final c in ProjectCosts.categories)
                        DropdownMenuItem<String>(
                          value: c.key,
                          child: Text(c.label),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) setDialogState(() => categoryKey = v);
                    },
                  ),
                  AppSpacing.verticalSm,
                  AppTextField(
                    controller: itemCtrl,
                    label: 'الصنف / البيان *',
                  ),
                  AppSpacing.verticalSm,
                  AppTextField(
                    controller: supplierCtrl,
                    label: 'المورد / الجهة',
                  ),
                  AppSpacing.verticalSm,
                  Row(
                    children: [
                      Expanded(
                        child: AppNumberField(
                          controller: qtyCtrl,
                          label: 'الكمية',
                        ),
                      ),
                      AppSpacing.horizontalSm,
                      Expanded(
                        child: AppTextField(
                          controller: unitCtrl,
                          label: 'الوحدة',
                        ),
                      ),
                    ],
                  ),
                  AppSpacing.verticalSm,
                  AppNumberField(
                    controller: unitPriceCtrl,
                    label: 'سعر الوحدة التقديري',
                    suffixText: ProjectCosts.currency,
                  ),
                  AppSpacing.verticalSm,
                  AppTextField(
                    controller: noteCtrl,
                    label: 'ملاحظات',
                    maxLines: 2,
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('إلغاء'),
            ),
            TextButton(
              onPressed: () {
                if (itemCtrl.text.trim().isEmpty) {
                  AppWidgets.showWarning(context, 'أدخل اسم الصنف المطلوب.');
                  return;
                }
                Navigator.pop(dialogContext, true);
              },
              child: const Text('حفظ أمر الشراء'),
            ),
          ],
        ),
      ),
    );

    if (ok != true) {
      itemCtrl.dispose();
      supplierCtrl.dispose();
      qtyCtrl.dispose();
      unitCtrl.dispose();
      unitPriceCtrl.dispose();
      noteCtrl.dispose();
      return;
    }
    if (selectedProjectId.isNotEmpty &&
        (projects.every((project) => project.id != selectedProjectId) ||
            (_access.assignmentRestricted &&
                !_access.allows(selectedProjectId)))) {
      itemCtrl.dispose();
      supplierCtrl.dispose();
      qtyCtrl.dispose();
      unitCtrl.dispose();
      unitPriceCtrl.dispose();
      noteCtrl.dispose();
      AppWidgets.showError(context, 'المشروع خارج نطاق محافظتك.');
      return;
    }

    setState(() => _saving = true);
    try {
      String projectName = 'المخازن المركزية';
      if (selectedProjectId.isNotEmpty) {
        final match = projects.where((p) => p.id == selectedProjectId);
        if (match.isNotEmpty) {
          projectName = _text(match.first.data()['name'], fallback: 'مشروع');
        }
      }

      final qty = ProjectCosts.parseNumber(qtyCtrl.text);
      final unitPrice = ProjectCosts.parseNumber(unitPriceCtrl.text);
      final totalAmount = qty * unitPrice;

      await _firestore.collection('purchase_orders').add(<String, dynamic>{
        'projectId': selectedProjectId,
        'projectName': projectName,
        if (_access.scope.isScoped) ...<String, dynamic>{
          'governorateId': _access.scope.governorateId,
          'governorateName': _access.scope.governorateName,
        },
        'categoryKey': categoryKey,
        'categoryLabel': ProjectCosts.categoryByKey(categoryKey)?.label ?? '',
        'itemName': itemCtrl.text.trim(),
        'supplierName': supplierCtrl.text.trim(),
        'quantity': qty,
        'unit': unitCtrl.text.trim().isEmpty ? 'وحدة' : unitCtrl.text.trim(),
        'unitPrice': unitPrice,
        'totalAmount': totalAmount,
        'note': noteCtrl.text.trim(),
        'needRequestId': needRequestId ?? '',
        'status': 'pending',
        'createdBy': _auth.currentUser?.uid ?? '',
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      if (needRequestId != null && needRequestId.isNotEmpty) {
        await _firestore.collection('need_requests').doc(needRequestId).set(
          <String, dynamic>{
            'purchaseOrderCreated': true,
            'updatedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );
      }

      if (!mounted) return;
      AppWidgets.showSuccess(context, 'تم إنشاء أمر الشراء المركزي.');
    } catch (e) {
      if (!mounted) return;
      AppWidgets.showError(context, 'تعذر حفظ أمر الشراء:\n$e');
    } finally {
      itemCtrl.dispose();
      supplierCtrl.dispose();
      qtyCtrl.dispose();
      unitCtrl.dispose();
      unitPriceCtrl.dispose();
      noteCtrl.dispose();
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _updateStatus(String docId, String status) async {
    try {
      final ref = _firestore.collection('purchase_orders').doc(docId);
      final existing = await ref.get();
      if (!_access.allowsRecord(
        existing.data()?['projectId']?.toString(),
        existing.data()?['governorateId']?.toString(),
      )) {
        AppWidgets.showError(context, 'أمر الشراء خارج نطاق محافظتك.');
        return;
      }
      await ref.set(
        <String, dynamic>{
          'status': status,
          'updatedBy': _auth.currentUser?.uid ?? '',
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
      if (!mounted) return;
      AppWidgets.showSuccess(context, 'تم تحديث حالة أمر الشراء.');
    } catch (e) {
      if (!mounted) return;
      AppWidgets.showError(context, 'تعذر التحديث:\n$e');
    }
  }

  Future<void> _openQuoteAndSampleDialog(
    String docId,
    Map<String, dynamic> data,
  ) async {
    if (!_access.allowsRecord(
      data['projectId']?.toString(),
      data['governorateId']?.toString(),
    )) {
      AppWidgets.showError(context, 'طلب الاحتياج خارج نطاق محافظتك.');
      return;
    }
    final qty = ProjectCosts.nonNegative(data['quantity']);
    final supplierCtrl = TextEditingController(
      text: _text(data['quoteSupplier']),
    );
    final unitPriceCtrl = TextEditingController(
      text: ProjectCosts.nonNegative(data['quoteUnitPrice']) > 0
          ? ProjectCosts.toEditText(
              ProjectCosts.nonNegative(data['quoteUnitPrice']),
            )
          : '',
    );
    final sampleCtrl = TextEditingController(
      text: _text(data['sampleDetails']),
    );
    final noteCtrl = TextEditingController(
      text: _text(data['quoteNotes']),
    );

    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final up = ProjectCosts.parseNumber(unitPriceCtrl.text);
          final total = up * qty;

          return AlertDialog(
            title: Text('عرض سعر وعينة — ${_text(data['title'])}'),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AppInfoRow(
                      label: 'المشروع / البند',
                      value: [
                        _text(data['projectName'], fallback: '—'),
                        if (_text(data['itemName']).isNotEmpty)
                          _text(data['itemName']),
                      ].join(' • '),
                      icon: Icons.business_outlined,
                    ),
                    AppSpacing.verticalXs,
                    AppInfoRow(
                      label: 'الكمية المطلوبة',
                      value:
                          '${ProjectCosts.formatNumber(qty)} ${_text(data['unit'])}',
                      icon: Icons.numbers_outlined,
                    ),
                    if (ProjectCosts.nonNegative(data['plannedUnitPrice']) >
                        0) ...[
                      AppSpacing.verticalXs,
                      AppInfoRow(
                        label: 'السعر المرجعي بالتسعيرة',
                        value: ProjectCosts.formatMoney(
                          ProjectCosts.nonNegative(data['plannedUnitPrice']),
                        ),
                        icon: Icons.price_check_outlined,
                      ),
                    ],
                    AppSpacing.verticalMd,
                    AppTextField(
                      controller: supplierCtrl,
                      label: 'اسم المورد *',
                    ),
                    AppSpacing.verticalSm,
                    AppNumberField(
                      controller: unitPriceCtrl,
                      label: 'سعر الوحدة المعروض *',
                      suffixText: ProjectCosts.currency,
                      onChanged: (_) => setDialogState(() {}),
                    ),
                    if (total > 0) ...[
                      AppSpacing.verticalXs,
                      Text(
                        'إجمالي العرض: ${ProjectCosts.formatMoney(total)}',
                        style: AppTextStyles.small.copyWith(
                          fontWeight: FontWeight.bold,
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                    AppSpacing.verticalSm,
                    AppTextField(
                      controller: sampleCtrl,
                      label: 'وصف / بيانات العينة *',
                      hint: 'مثال: عينة مطابقة للمواصفات — رقم العينة...',
                      maxLines: 2,
                    ),
                    AppSpacing.verticalSm,
                    AppTextField(
                      controller: noteCtrl,
                      label: 'ملاحظات المشتريات',
                      maxLines: 2,
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('إلغاء'),
              ),
              TextButton(
                onPressed: () {
                  if (supplierCtrl.text.trim().isEmpty ||
                      ProjectCosts.parseNumber(unitPriceCtrl.text) <= 0 ||
                      sampleCtrl.text.trim().isEmpty) {
                    AppWidgets.showWarning(
                      context,
                      'أدخل اسم المورد وسعر الوحدة وبيانات العينة.',
                    );
                    return;
                  }
                  Navigator.pop(dialogContext, true);
                },
                child: const Text('إرسال لمشرف المشروع'),
              ),
            ],
          );
        },
      ),
    );

    if (ok != true) {
      supplierCtrl.dispose();
      unitPriceCtrl.dispose();
      sampleCtrl.dispose();
      noteCtrl.dispose();
      return;
    }

    final unitPrice = ProjectCosts.parseNumber(unitPriceCtrl.text);
    final total = unitPrice * qty;

    setState(() => _saving = true);
    try {
      await _firestore.collection('need_requests').doc(docId).set(
        <String, dynamic>{
          'quoteSupplier': supplierCtrl.text.trim(),
          'quoteUnitPrice': unitPrice,
          'quoteTotalPrice': total,
          'sampleDetails': sampleCtrl.text.trim(),
          'quoteNotes': noteCtrl.text.trim(),
          'quotedBy': _auth.currentUser?.uid ?? '',
          'quotedAt': FieldValue.serverTimestamp(),
          'status': 'quoted_to_supervisor',
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
      if (!mounted) return;
      AppWidgets.showSuccess(
        context,
        'تم إرسال عرض السعر والعينة إلى مشرف المشروع.',
      );
    } catch (e) {
      if (!mounted) return;
      AppWidgets.showError(context, 'تعذر حفظ عرض السعر:\n$e');
    } finally {
      supplierCtrl.dispose();
      unitPriceCtrl.dispose();
      sampleCtrl.dispose();
      noteCtrl.dispose();
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_access.isResolved) {
      return AppScaffold(
        title: 'مشتريات مركزية',
        showBackButton: !widget.isHome,
        child: const AppLoading(message: 'جاري التحقق من نطاق المحافظة...'),
      );
    }
    if (!_access.scope.isValid) {
      return AppScaffold(
        title: 'مشتريات مركزية',
        showBackButton: !widget.isHome,
        child: const AppError(message: 'تعذر التحقق من محافظة الحساب.'),
      );
    }
    return AppScaffold(
      title: 'مشتريات مركزية',
      showBackButton: !widget.isHome,
      actions: [
        if (widget.isHome)
          IconButton(
            tooltip: 'تسجيل الخروج',
            icon: const Icon(Icons.logout),
            onPressed: _logout,
          ),
      ],
      floatingActionButton: widget.readOnly
          ? null
          : FloatingActionButton.extended(
              onPressed: _saving ? null : () => _openCreateOrder(),
              icon: const Icon(Icons.add_shopping_cart),
              label: const Text('أمر شراء مركزي'),
            ),
      child: AppPage(
        scrollable: false,
        child: StreamBuilder<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
          stream: _access.recordsStream(
            _firestore.collection('purchase_orders'),
          ),
          builder: (context, snap) {
            if (snap.connectionState == ConnectionState.waiting) {
              return const AppLoading(message: 'جاري تحميل المشتريات المركزية...');
            }
            if (snap.hasError) {
              return AppError(message: 'تعذر التحميل:\n${snap.error}');
            }

            final allOrders = snap.data ??
                <QueryDocumentSnapshot<Map<String, dynamic>>>[];
            final filteredOrders = allOrders.where((doc) {
              if (_statusFilter == 'all') return true;
              return _text(doc.data()['status'], fallback: 'pending') ==
                  _statusFilter;
            }).toList()
              ..sort((a, b) {
                final ta = a.data()['createdAt'];
                final tb = b.data()['createdAt'];
                if (ta is Timestamp && tb is Timestamp) return tb.compareTo(ta);
                return 0;
              });

            double totalAmount = 0;
            for (final doc in allOrders) {
              if (_text(doc.data()['status']) != 'cancelled') {
                totalAmount +=
                    ProjectCosts.nonNegative(doc.data()['totalAmount']);
              }
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const AppPageHeader(
                  title: 'مشتريات مركزية',
                  subtitle:
                      'إدارة أوامر الشراء المركزية للمشاريع والمخازن ومتابعة التوريد.',
                  icon: Icons.shopping_cart_outlined,
                ),
                AppSpacing.verticalSm,
                AppCard(
                  color: AppColors.centralPurchasing.withValues(alpha: 0.06),
                  child: Column(
                    children: [
                      AppInfoRow(
                        label: 'عدد أوامر الشراء',
                        value: '${allOrders.length} أمر',
                        icon: Icons.receipt_long_outlined,
                      ),
                      AppSpacing.verticalXs,
                      AppInfoRow(
                        label: 'إجمالي قيمة المشتريات الفعالة',
                        value: ProjectCosts.formatMoney(totalAmount),
                        icon: Icons.payments_outlined,
                      ),
                    ],
                  ),
                ),
                AppSpacing.verticalSm,
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      ChoiceChip(
                        label: const Text('الكل'),
                        selected: _statusFilter == 'all',
                        onSelected: (_) => setState(() => _statusFilter = 'all'),
                      ),
                      const SizedBox(width: 6),
                      for (final e in _statusLabels.entries) ...[
                        ChoiceChip(
                          label: Text(e.value),
                          selected: _statusFilter == e.key,
                          onSelected: (_) =>
                              setState(() => _statusFilter = e.key),
                        ),
                        const SizedBox(width: 6),
                      ],
                    ],
                  ),
                ),
                AppSpacing.verticalSm,
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.only(bottom: 84),
                    children: [
                      if (!widget.readOnly)
                        StreamBuilder<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
                          stream: _access.recordsStream(
                            _firestore.collection('need_requests'),
                          ),
                          builder: (context, reqSnap) {
                            final allReqs = reqSnap.data ??
                                <QueryDocumentSnapshot<Map<String, dynamic>>>[];
                            final incomingQuotes = allReqs.where((d) {
                              final st = _text(d.data()['status']);
                              return st == 'sent_to_purchasing' ||
                                  st == 'pending';
                            }).toList();
                            final approved = allReqs
                                .where((d) =>
                                    _text(d.data()['status']) == 'approved' &&
                                    d.data()['purchaseOrderCreated'] != true)
                                .toList();
                            if (incomingQuotes.isEmpty && approved.isEmpty) {
                              return const SizedBox.shrink();
                            }

                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (incomingQuotes.isNotEmpty) ...[
                                  AppSectionTitle(
                                    title:
                                        'طلبات احتياج بانتظار عرض السعر والعينة (${incomingQuotes.length})',
                                  ),
                                  for (final req in incomingQuotes) ...[
                                    AppCard(
                                      color: AppColors.warning
                                          .withValues(alpha: 0.06),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  _text(req.data()['title']),
                                                  style: AppTextStyles.cardTitle,
                                                ),
                                                Text(
                                                  '${_text(req.data()['projectName'])} • '
                                                  '${ProjectCosts.formatNumber(ProjectCosts.nonNegative(req.data()['quantity']))} '
                                                  '${_text(req.data()['unit'])}',
                                                  style: AppTextStyles
                                                      .bodySecondary,
                                                ),
                                                if (_text(req.data()['itemName'])
                                                    .isNotEmpty)
                                                  Text(
                                                    'البند: ${_text(req.data()['itemName'])}',
                                                    style: AppTextStyles.small,
                                                  ),
                                              ],
                                            ),
                                          ),
                                          ElevatedButton.icon(
                                            onPressed: () =>
                                                _openQuoteAndSampleDialog(
                                              req.id,
                                              req.data(),
                                            ),
                                            icon: const Icon(
                                                Icons.request_quote_outlined,
                                                size: 16),
                                            label: const Text('عرض سعر وعينة'),
                                          ),
                                        ],
                                      ),
                                    ),
                                    AppSpacing.verticalXs,
                                  ],
                                  AppSpacing.verticalMd,
                                ],
                                if (approved.isNotEmpty) ...[
                                  AppSectionTitle(
                                    title:
                                        'طلبات احتياج معتمدة جاهزة للشراء (${approved.length})',
                                  ),
                                  for (final req in approved) ...[
                                    AppCard(
                                      color: AppColors.info
                                          .withValues(alpha: 0.05),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  _text(req.data()['title']),
                                                  style: AppTextStyles.cardTitle,
                                                ),
                                                Text(
                                                  '${_text(req.data()['projectName'])} • '
                                                  '${ProjectCosts.formatNumber(ProjectCosts.nonNegative(req.data()['quantity']))} '
                                                  '${_text(req.data()['unit'])}',
                                                  style: AppTextStyles
                                                      .bodySecondary,
                                                ),
                                              ],
                                            ),
                                          ),
                                          ElevatedButton.icon(
                                            onPressed: () => _openCreateOrder(
                                              fromNeedRequest: req.data(),
                                              needRequestId: req.id,
                                            ),
                                            icon: const Icon(
                                                Icons.shopping_cart_checkout,
                                                size: 16),
                                            label: const Text('شراء'),
                                          ),
                                        ],
                                      ),
                                    ),
                                    AppSpacing.verticalXs,
                                  ],
                                  AppSpacing.verticalMd,
                                ],
                              ],
                            );
                          },
                        ),
                      if (filteredOrders.isEmpty)
                        const AppEmpty(
                          message: 'لا توجد أوامر شراء مطابقة.',
                          icon: Icons.shopping_bag_outlined,
                        )
                      else
                        for (final doc in filteredOrders) ...[
                          _buildOrderCard(doc.id, doc.data()),
                          AppSpacing.verticalSm,
                        ],
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildOrderCard(String docId, Map<String, dynamic> data) {
    final status = _text(data['status'], fallback: 'pending');
    final qty = ProjectCosts.nonNegative(data['quantity']);
    final unitPrice = ProjectCosts.nonNegative(data['unitPrice']);
    final total = ProjectCosts.nonNegative(data['totalAmount']);

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _text(data['itemName'], fallback: 'أمر شراء'),
                  style: AppTextStyles.cardTitle,
                ),
              ),
              AppStatusBadge(
                text: _statusLabels[status] ?? status,
                color: _statusColor(status),
              ),
            ],
          ),
          const Divider(height: 16),
          AppInfoRow(
            label: 'الجهة / المشروع',
            value: _text(data['projectName'], fallback: 'المخازن المركزية'),
            icon: Icons.apartment_outlined,
          ),
          if (_text(data['supplierName']).isNotEmpty) ...[
            AppSpacing.verticalXs,
            AppInfoRow(
              label: 'المورد',
              value: _text(data['supplierName']),
              icon: Icons.store_outlined,
            ),
          ],
          AppSpacing.verticalXs,
          AppInfoRow(
            label: 'الكمية × السعر',
            value:
                '${ProjectCosts.formatNumber(qty)} ${_text(data['unit'])} × ${ProjectCosts.formatMoney(unitPrice)}',
            icon: Icons.calculate_outlined,
          ),
          AppSpacing.verticalXs,
          AppInfoRow(
            label: 'الإجمالي',
            value: ProjectCosts.formatMoney(total),
            icon: Icons.payments_outlined,
          ),
          if (!widget.readOnly) ...[
            AppSpacing.verticalSm,
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (status == 'pending')
                  OutlinedButton.icon(
                    onPressed: () => _updateStatus(docId, 'approved'),
                    icon: const Icon(Icons.check, size: 16),
                    label: const Text('اعتماد'),
                  ),
                if (status != 'delivered' && status != 'cancelled')
                  OutlinedButton.icon(
                    onPressed: () => _updateStatus(docId, 'delivered'),
                    icon: const Icon(Icons.local_shipping_outlined,
                        size: 16, color: AppColors.success),
                    label: const Text('تم التوريد'),
                  ),
                if (status != 'cancelled' && status != 'delivered')
                  TextButton.icon(
                    onPressed: () => _updateStatus(docId, 'cancelled'),
                    icon: const Icon(Icons.cancel_outlined,
                        size: 16, color: AppColors.danger),
                    label: const Text('إلغاء',
                        style: TextStyle(color: AppColors.danger)),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
