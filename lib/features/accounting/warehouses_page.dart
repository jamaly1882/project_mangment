import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/services/project_access.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/costs.dart';
import '../../core/widgets/app_widgets.dart';

// =============================================================
// المخازن — إدارة الأصناف والأرصدة والوارد والمنصرف للمشاريع
// =============================================================

class WarehousesPage extends StatefulWidget {
  const WarehousesPage({
    super.key,
    this.isHome = false,
    this.readOnly = false,
  });

  final bool isHome;
  final bool readOnly;

  @override
  State<WarehousesPage> createState() => _WarehousesPageState();
}

class _WarehousesPageState extends State<WarehousesPage> {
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

  String _search = '';
  bool _saving = false;

  String _text(dynamic v, {String fallback = ''}) {
    final s = (v ?? '').toString().trim();
    return s.isEmpty ? fallback : s;
  }

  Future<void> _logout() async {
    await FirebaseAuth.instance.signOut();
    if (!mounted) return;
    Navigator.of(context).pushNamedAndRemoveUntil('/', (route) => false);
  }

  Future<void> _openNewItemDialog() async {
    if (!_access.isResolved || !_access.scope.isValid) {
      AppWidgets.showError(context, 'تعذر التحقق من نطاق المحافظة.');
      return;
    }
    final nameCtrl = TextEditingController();
    final unitCtrl = TextEditingController(text: 'وحدة');
    final qtyCtrl = TextEditingController(text: '0');
    final minCtrl = TextEditingController(text: '0');
    final costCtrl = TextEditingController(text: '0');
    final locCtrl = TextEditingController(text: 'المخزن الرئيسي');
    String categoryKey = ProjectCosts.categories.first.key;

    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('إضافة صنف مخزني'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppTextField(
                    controller: nameCtrl,
                    label: 'اسم الصنف *',
                    hint: 'مثال: إسمنت، حديد، ديزل، قطع غيار...',
                  ),
                  AppSpacing.verticalSm,
                  AppDropdown<String>(
                    label: 'التصنيف',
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
                  Row(
                    children: [
                      Expanded(
                        child: AppTextField(
                          controller: unitCtrl,
                          label: 'الوحدة',
                        ),
                      ),
                      AppSpacing.horizontalSm,
                      Expanded(
                        child: AppNumberField(
                          controller: qtyCtrl,
                          label: 'الرصيد الافتتاحي',
                        ),
                      ),
                    ],
                  ),
                  AppSpacing.verticalSm,
                  Row(
                    children: [
                      Expanded(
                        child: AppNumberField(
                          controller: minCtrl,
                          label: 'الحد الأدنى للتنبيه',
                        ),
                      ),
                      AppSpacing.horizontalSm,
                      Expanded(
                        child: AppNumberField(
                          controller: costCtrl,
                          label: 'تكلفة الوحدة',
                          suffixText: ProjectCosts.currency,
                        ),
                      ),
                    ],
                  ),
                  AppSpacing.verticalSm,
                  AppTextField(
                    controller: locCtrl,
                    label: 'المخزن / الموقع',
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
                if (nameCtrl.text.trim().isEmpty) {
                  AppWidgets.showWarning(context, 'أدخل اسم الصنف.');
                  return;
                }
                Navigator.pop(dialogContext, true);
              },
              child: const Text('حفظ الصنف'),
            ),
          ],
        ),
      ),
    );

    if (ok != true) {
      nameCtrl.dispose();
      unitCtrl.dispose();
      qtyCtrl.dispose();
      minCtrl.dispose();
      costCtrl.dispose();
      locCtrl.dispose();
      return;
    }

    setState(() => _saving = true);
    try {
      await _firestore.collection('warehouse_items').add(<String, dynamic>{
        'name': nameCtrl.text.trim(),
        'categoryKey': categoryKey,
        'categoryLabel': ProjectCosts.categoryByKey(categoryKey)?.label ?? '',
        'unit': unitCtrl.text.trim().isEmpty ? 'وحدة' : unitCtrl.text.trim(),
        'currentQty': ProjectCosts.parseNumber(qtyCtrl.text),
        'minQty': ProjectCosts.parseNumber(minCtrl.text),
        'unitCost': ProjectCosts.parseNumber(costCtrl.text),
        'location': locCtrl.text.trim().isEmpty
            ? 'المخزن الرئيسي'
            : locCtrl.text.trim(),
        'createdBy': _auth.currentUser?.uid ?? '',
        if (_access.scope.isScoped) ...<String, dynamic>{
          'governorateId': _access.scope.governorateId,
          'governorateName': _access.scope.governorateName,
        },
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      if (!mounted) return;
      AppWidgets.showSuccess(context, 'تمت إضافة الصنف إلى المخزن.');
    } catch (e) {
      if (!mounted) return;
      AppWidgets.showError(context, 'تعذر الحفظ:\n$e');
    } finally {
      nameCtrl.dispose();
      unitCtrl.dispose();
      qtyCtrl.dispose();
      minCtrl.dispose();
      costCtrl.dispose();
      locCtrl.dispose();
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _recordMovement({
    required String itemId,
    required Map<String, dynamic> itemData,
    required bool isIncoming,
  }) async {
    if (!_access.isResolved || !_access.scope.isValid ||
        !_access.allowsRecord(
          itemData['projectId']?.toString(),
          itemData['governorateId']?.toString(),
        )) {
      AppWidgets.showError(context, 'الصنف المخزني خارج نطاق محافظتك.');
      return;
    }
    final projects = await _access
        .projectsStream(_firestore.collection('projects'))
        .first;

    String selectedProjectId =
        !isIncoming && projects.isNotEmpty ? projects.first.id : '';
    final qtyCtrl = TextEditingController();
    final noteCtrl = TextEditingController();

    if (!mounted) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(
            isIncoming
                ? 'سند وارد مخزني — ${_text(itemData['name'])}'
                : 'سند صرف لمشروع — ${_text(itemData['name'])}',
          ),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'الرصيد الحالي: ${ProjectCosts.formatNumber(ProjectCosts.nonNegative(itemData['currentQty']))} ${_text(itemData['unit'])}',
                    style: AppTextStyles.bodySecondary,
                  ),
                  AppSpacing.verticalSm,
                  if (!isIncoming && projects.isNotEmpty) ...[
                    AppDropdown<String>(
                      label: 'المشروع المستفيد *',
                      value: projects.any((p) => p.id == selectedProjectId)
                          ? selectedProjectId
                          : projects.first.id,
                      items: [
                        for (final p in projects)
                          DropdownMenuItem<String>(
                            value: p.id,
                            child: Text(
                              _text(p.data()['name'], fallback: 'مشروع'),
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
                  AppNumberField(
                    controller: qtyCtrl,
                    label: 'الكمية *',
                    suffixText: _text(itemData['unit']),
                  ),
                  AppSpacing.verticalSm,
                  AppTextField(
                    controller: noteCtrl,
                    label: 'البيان / الملاحظات',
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
                final q = ProjectCosts.parseNumber(qtyCtrl.text);
                if (q <= 0) {
                  AppWidgets.showWarning(context, 'أدخل كمية صحيحة أكبر من صفر.');
                  return;
                }
                Navigator.pop(dialogContext, true);
              },
              child: Text(isIncoming ? 'تسجيل الوارد' : 'تسجيل المنصرف'),
            ),
          ],
        ),
      ),
    );

    if (ok != true) {
      qtyCtrl.dispose();
      noteCtrl.dispose();
      return;
    }
    if (!isIncoming &&
        (selectedProjectId.isEmpty ||
            projects.every((project) => project.id != selectedProjectId) ||
            (_access.assignmentRestricted &&
                !_access.allows(selectedProjectId)))) {
      qtyCtrl.dispose();
      noteCtrl.dispose();
      AppWidgets.showError(context, 'المشروع خارج نطاق محافظتك أو غير مسند إليك.');
      return;
    }

    setState(() => _saving = true);
    try {
      final qty = ProjectCosts.parseNumber(qtyCtrl.text);
      String projectName = '';
      if (selectedProjectId.isNotEmpty) {
        final match = projects.where((p) => p.id == selectedProjectId);
        if (match.isNotEmpty) {
          projectName = _text(match.first.data()['name']);
        }
      }

      await _firestore.runTransaction((tx) async {
        final ref = _firestore.collection('warehouse_items').doc(itemId);
        final fresh = await tx.get(ref);
        final current =
            ProjectCosts.nonNegative(fresh.data()?['currentQty']);
        if (!isIncoming && qty > current) {
          throw Exception('الكمية المطلوب صرفها أكبر من الرصيد المتاح.');
        }

        final nextQty = isIncoming ? current + qty : current - qty;
        tx.set(
          ref,
          <String, dynamic>{
            'currentQty': nextQty,
            'updatedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );

        final movRef = _firestore.collection('warehouse_movements').doc();
        tx.set(movRef, <String, dynamic>{
          'itemId': itemId,
          'itemName': _text(itemData['name']),
          'unit': _text(itemData['unit']),
          'type': isIncoming ? 'in' : 'out',
          'quantity': qty,
          'unitCost': ProjectCosts.nonNegative(itemData['unitCost']),
          'projectId': selectedProjectId,
          'projectName': projectName,
          if (_access.scope.isScoped) ...<String, dynamic>{
            'governorateId': _access.scope.governorateId,
            'governorateName': _access.scope.governorateName,
          },
          'note': noteCtrl.text.trim(),
          'createdBy': _auth.currentUser?.uid ?? '',
          'createdAt': FieldValue.serverTimestamp(),
        });
      });

      if (!mounted) return;
      AppWidgets.showSuccess(
        context,
        isIncoming ? 'تم تسجيل الوارد وتحديث الرصيد.' : 'تم تسجيل الصرف للمشروع.',
      );
    } catch (e) {
      if (!mounted) return;
      AppWidgets.showError(context, 'تعذر تسجيل الحركة:\n$e');
    } finally {
      qtyCtrl.dispose();
      noteCtrl.dispose();
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_access.isResolved) {
      return AppScaffold(
        title: 'المخازن',
        showBackButton: !widget.isHome,
        child: const AppLoading(message: 'جاري التحقق من نطاق المحافظة...'),
      );
    }
    if (!_access.scope.isValid) {
      return AppScaffold(
        title: 'المخازن',
        showBackButton: !widget.isHome,
        child: const AppError(message: 'تعذر التحقق من محافظة الحساب.'),
      );
    }
    return AppScaffold(
      title: 'المخازن',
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
              onPressed: _saving ? null : _openNewItemDialog,
              icon: const Icon(Icons.add_box_outlined),
              label: const Text('صنف جديد'),
            ),
      child: AppPage(
        scrollable: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AppPageHeader(
              title: 'المخازن',
              subtitle:
                  'متابعة أرصدة المخازن وسندات الوارد والمنصرف إلى المشاريع.',
              icon: Icons.warehouse_outlined,
            ),
            AppSpacing.verticalSm,
            AppTextField(
              label: 'بحث في المخازن',
              hint: 'ابحث باسم الصنف أو المخزن...',
              prefixIcon: Icons.search,
              onChanged: (v) => setState(() => _search = v.trim().toLowerCase()),
            ),
            AppSpacing.verticalSm,
            Expanded(
              child: StreamBuilder<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
                stream: _access.recordsStream(
                  _firestore.collection('warehouse_items'),
                ),
                builder: (context, snap) {
                  if (snap.connectionState == ConnectionState.waiting) {
                    return const AppLoading(message: 'جاري تحميل المخازن...');
                  }
                  if (snap.hasError) {
                    return AppError(message: 'تعذر التحميل:\n${snap.error}');
                  }

                  final allItems = snap.data ??
                      <QueryDocumentSnapshot<Map<String, dynamic>>>[];
                  final filtered = allItems.where((doc) {
                    if (_search.isEmpty) return true;
                    final n = _text(doc.data()['name']).toLowerCase();
                    final l = _text(doc.data()['location']).toLowerCase();
                    return n.contains(_search) || l.contains(_search);
                  }).toList();

                  double totalValue = 0;
                  int lowStock = 0;
                  for (final doc in allItems) {
                    final q = ProjectCosts.nonNegative(doc.data()['currentQty']);
                    final m = ProjectCosts.nonNegative(doc.data()['minQty']);
                    final c = ProjectCosts.nonNegative(doc.data()['unitCost']);
                    totalValue += q * c;
                    if (m > 0 && q <= m) lowStock++;
                  }

                  return ListView(
                    padding: const EdgeInsets.only(bottom: 84),
                    children: [
                      AppCard(
                        color: AppColors.warehouses.withValues(alpha: 0.06),
                        child: Column(
                          children: [
                            AppInfoRow(
                              label: 'عدد الأصناف المخزنية',
                              value: '${allItems.length} صنف',
                              icon: Icons.inventory_2_outlined,
                            ),
                            AppSpacing.verticalXs,
                            AppInfoRow(
                              label: 'إجمالي قيمة المخزون',
                              value: ProjectCosts.formatMoney(totalValue),
                              icon: Icons.monetization_on_outlined,
                            ),
                            if (lowStock > 0) ...[
                              AppSpacing.verticalXs,
                              AppInfoRow(
                                label: 'أصناف تحت الحد الأدنى',
                                value: '$lowStock صنف',
                                icon: Icons.warning_amber_outlined,
                              ),
                            ],
                          ],
                        ),
                      ),
                      AppSpacing.verticalMd,
                      if (filtered.isEmpty)
                        const AppEmpty(
                          message: 'لا توجد أصناف مخزنية مسجلة.',
                          icon: Icons.warehouse_outlined,
                        )
                      else
                        for (final doc in filtered) ...[
                          _buildItemCard(doc.id, doc.data()),
                          AppSpacing.verticalSm,
                        ],
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildItemCard(String docId, Map<String, dynamic> data) {
    final qty = ProjectCosts.nonNegative(data['currentQty']);
    final minQty = ProjectCosts.nonNegative(data['minQty']);
    final unit = _text(data['unit'], fallback: 'وحدة');
    final unitCost = ProjectCosts.nonNegative(data['unitCost']);
    final isLow = minQty > 0 && qty <= minQty;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _text(data['name'], fallback: 'صنف'),
                  style: AppTextStyles.cardTitle,
                ),
              ),
              AppStatusBadge(
                text: '${ProjectCosts.formatNumber(qty)} $unit',
                color: isLow ? AppColors.danger : AppColors.success,
              ),
            ],
          ),
          const Divider(height: 14),
          AppInfoRow(
            label: 'المخزن / الموقع',
            value: _text(data['location'], fallback: 'المخزن الرئيسي'),
            icon: Icons.place_outlined,
          ),
          if (unitCost > 0) ...[
            AppSpacing.verticalXs,
            AppInfoRow(
              label: 'تكلفة الوحدة / الإجمالي',
              value:
                  '${ProjectCosts.formatMoney(unitCost)} • ${ProjectCosts.formatMoney(qty * unitCost)}',
              icon: Icons.payments_outlined,
            ),
          ],
          if (!widget.readOnly) ...[
            AppSpacing.verticalSm,
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _saving
                        ? null
                        : () => _recordMovement(
                              itemId: docId,
                              itemData: data,
                              isIncoming: true,
                            ),
                    icon: const Icon(Icons.south_west,
                        size: 16, color: AppColors.success),
                    label: const Text('وارد للمخزن'),
                  ),
                ),
                AppSpacing.horizontalSm,
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _saving
                        ? null
                        : () => _recordMovement(
                              itemId: docId,
                              itemData: data,
                              isIncoming: false,
                            ),
                    icon: const Icon(Icons.north_east,
                        size: 16, color: AppColors.danger),
                    label: const Text('صرف لمشروع'),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
