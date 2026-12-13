import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/services/need_requests_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/costs.dart';
import '../../core/widgets/app_widgets.dart';

// =============================================================
// طلبات الاحتياج — متابعة واعتماد طلبات احتياج المشاريع
// =============================================================

class NeedRequestsPage extends StatefulWidget {
  const NeedRequestsPage({
    super.key,
    this.projectIds = const <String>[],
    this.canApprove = true,
  });

  final List<String> projectIds;
  final bool canApprove;

  @override
  State<NeedRequestsPage> createState() => _NeedRequestsPageState();
}

class _NeedRequestsPageState extends State<NeedRequestsPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  String _projectFilter = 'all';
  String _statusFilter = 'all';
  bool _saving = false;

  static const Map<String, String> _statusLabels = <String, String>{
    NeedRequestStatus.sentToPurchasing: 'لدى المشتريات',
    NeedRequestStatus.quotedToSupervisor: 'مسعّر لدى المشرف',
    NeedRequestStatus.sentToAdmin: 'بانتظار قرار المشرف الرئيسي',
    NeedRequestStatus.nonMatchingCostMgr: 'محال لمدير التكلفة والإنتاج',
    // حالتا بوابة تجاوز التكاليف: الأولى تنتظر قرار مدير التكلفة،
    // والثانية تظهر هنا بعد الموافقة كطلب احتياج عادي لدى المشتريات.
    NeedRequestStatus.costOverrunCostMgr: 'تجاوز تكاليف — بانتظار المدير',
    NeedRequestStatus.costOverrunPurchasing: 'تجاوز معتمد — لدى المشتريات',
    NeedRequestStatus.pending: 'قيد الانتظار',
    NeedRequestStatus.approved: 'معتمد',
    NeedRequestStatus.fulfilled: 'تم الصرف / التوريد',
    NeedRequestStatus.rejected: 'مرفوض',
  };

  String _text(dynamic v, {String fallback = ''}) {
    final s = (v ?? '').toString().trim();
    return s.isEmpty ? fallback : s;
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'approved':
        return AppColors.info;
      case 'fulfilled':
        return AppColors.success;
      case 'rejected':
      case 'non_matching_cost_mgr':
      case 'cost_overrun_mgr':
        return AppColors.danger;
      case 'cost_overrun_purchasing':
        return AppColors.success;
      case 'sent_to_admin':
      case 'quoted_to_supervisor':
        return AppColors.primary;
      case 'sent_to_purchasing':
      case 'pending':
      default:
        return AppColors.warning;
    }
  }

  Future<void> _openCreateDialog(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> projects,
  ) async {
    if (projects.isEmpty) {
      AppWidgets.showWarning(context, 'لا توجد مشاريع لإضافة طلب احتياج لها.');
      return;
    }

    String selectedProjectId = _projectFilter != 'all' &&
            projects.any((p) => p.id == _projectFilter)
        ? _projectFilter
        : projects.first.id;
    String categoryKey = ProjectCosts.categories.first.key;
    final titleCtrl = TextEditingController();
    final qtyCtrl = TextEditingController(text: '1');
    final unitCtrl = TextEditingController(text: 'وحدة');
    final noteCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('إضافة طلب احتياج'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppDropdown<String>(
                    label: 'المشروع *',
                    value: selectedProjectId,
                    items: [
                      for (final doc in projects)
                        DropdownMenuItem<String>(
                          value: doc.id,
                          child: Text(
                            _text(doc.data()['code']).isNotEmpty
                                ? '${_text(doc.data()['code'])} — ${_text(doc.data()['name'])}'
                                : _text(doc.data()['name'], fallback: 'مشروع'),
                          ),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) setDialogState(() => selectedProjectId = v);
                    },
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
                  AppTextField(
                    controller: titleCtrl,
                    label: 'الصنف / الاحتياج المطلوب *',
                    hint: 'مثال: إسمنت، ديزل، قطع غيار، معدة...',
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
                  AppTextField(
                    controller: noteCtrl,
                    label: 'ملاحظات ومبرر الاحتياج',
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
                if (titleCtrl.text.trim().isEmpty) {
                  AppWidgets.showWarning(context, 'أدخل الصنف المطلوب.');
                  return;
                }
                Navigator.pop(dialogContext, true);
              },
              child: const Text('إرسال الطلب'),
            ),
          ],
        ),
      ),
    );

    if (ok != true) {
      titleCtrl.dispose();
      qtyCtrl.dispose();
      unitCtrl.dispose();
      noteCtrl.dispose();
      return;
    }

    setState(() => _saving = true);
    try {
      final projectDoc =
          projects.firstWhere((p) => p.id == selectedProjectId);
      final categoryLabel =
          ProjectCosts.categoryByKey(categoryKey)?.label ?? '';
      await _firestore.collection('need_requests').add(<String, dynamic>{
        'projectId': selectedProjectId,
        'projectCode': _text(projectDoc.data()['code']),
        'projectName': _text(projectDoc.data()['name']),
        'categoryKey': categoryKey,
        'categoryLabel': categoryLabel,
        'title': titleCtrl.text.trim(),
        'quantity': ProjectCosts.parseNumber(qtyCtrl.text),
        'unit': unitCtrl.text.trim().isEmpty ? 'وحدة' : unitCtrl.text.trim(),
        'note': noteCtrl.text.trim(),
        'status': 'pending',
        'decisionNote': '',
        'createdBy': _auth.currentUser?.uid ?? '',
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      if (!mounted) return;
      AppWidgets.showSuccess(context, 'تم تسجيل طلب الاحتياج بنجاح.');
    } catch (e) {
      if (!mounted) return;
      AppWidgets.showError(context, 'تعذر حفظ الطلب:\n$e');
    } finally {
      titleCtrl.dispose();
      qtyCtrl.dispose();
      unitCtrl.dispose();
      noteCtrl.dispose();
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _updateDecision(
    String docId,
    Map<String, dynamic> data,
    String nextStatus,
  ) async {
    final noteCtrl = TextEditingController(text: _text(data['decisionNote']));
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('تغيير الحالة إلى: ${_statusLabels[nextStatus] ?? nextStatus}'),
        content: AppTextField(
          controller: noteCtrl,
          label: 'ملاحظة / توجيه',
          maxLines: 2,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('تأكيد'),
          ),
        ],
      ),
    );

    if (ok != true) {
      noteCtrl.dispose();
      return;
    }

    try {
      await _firestore.collection('need_requests').doc(docId).set(
        <String, dynamic>{
          'status': nextStatus,
          'decisionNote': noteCtrl.text.trim(),
          'decidedBy': _auth.currentUser?.uid ?? '',
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
      if (!mounted) return;
      AppWidgets.showSuccess(context, 'تم تحديث حالة طلب الاحتياج.');
    } catch (e) {
      if (!mounted) return;
      AppWidgets.showError(context, 'تعذر التحديث:\n$e');
    } finally {
      noteCtrl.dispose();
    }
  }

  Future<void> _deleteRequest(String docId) async {
    final confirmed = await AppWidgets.showConfirmDialog(
      context: context,
      title: 'حذف طلب الاحتياج',
      message: 'هل تريد حذف هذا الطلب؟',
      confirmText: 'حذف',
      danger: true,
    );
    if (!confirmed) return;

    try {
      await _firestore.collection('need_requests').doc(docId).delete();
      if (!mounted) return;
      AppWidgets.showSuccess(context, 'تم حذف الطلب.');
    } catch (e) {
      if (!mounted) return;
      AppWidgets.showError(context, 'تعذر الحذف:\n$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _firestore.collection('projects').snapshots(),
      builder: (context, projSnap) {
        final projects = (projSnap.data?.docs ?? const [])
            .where((d) {
              if (widget.projectIds.isNotEmpty) {
                return widget.projectIds.contains(d.id);
              }
              return true;
            })
            .toList()
          ..sort((a, b) =>
              _text(a.data()['name']).compareTo(_text(b.data()['name'])));

        return AppScaffold(
          title: 'طلبات الاحتياج',
          showBackButton: true,
          floatingActionButton: FloatingActionButton.extended(
            onPressed: _saving ? null : () => _openCreateDialog(projects),
            icon: const Icon(Icons.add_shopping_cart_outlined),
            label: const Text('طلب احتياج جديد'),
          ),
          child: AppPage(
            scrollable: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const AppPageHeader(
                  title: 'طلبات الاحتياج',
                  subtitle:
                      'متابعة واعتماد طلبات الاحتياج من المواد والمعدات والخدمات للمشاريع.',
                  icon: Icons.assignment_turned_in_outlined,
                ),
                AppSpacing.verticalMd,
                Row(
                  children: [
                    Expanded(
                      child: AppDropdown<String>(
                        label: 'المشروع',
                        value: _projectFilter,
                        items: [
                          const DropdownMenuItem<String>(
                            value: 'all',
                            child: Text('كل المشاريع'),
                          ),
                          for (final p in projects)
                            DropdownMenuItem<String>(
                              value: p.id,
                              child: Text(
                                _text(p.data()['name'], fallback: 'مشروع'),
                              ),
                            ),
                        ],
                        onChanged: (v) {
                          if (v != null) setState(() => _projectFilter = v);
                        },
                      ),
                    ),
                    AppSpacing.horizontalSm,
                    Expanded(
                      child: AppDropdown<String>(
                        label: 'الحالة',
                        value: _statusFilter,
                        items: [
                          const DropdownMenuItem<String>(
                            value: 'all',
                            child: Text('كل الحالات'),
                          ),
                          for (final e in _statusLabels.entries)
                            DropdownMenuItem<String>(
                              value: e.key,
                              child: Text(e.value),
                            ),
                        ],
                        onChanged: (v) {
                          if (v != null) setState(() => _statusFilter = v);
                        },
                      ),
                    ),
                  ],
                ),
                AppSpacing.verticalMd,
                Expanded(
                  child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                    stream:
                        _firestore.collection('need_requests').snapshots(),
                    builder: (context, snap) {
                      if (snap.connectionState == ConnectionState.waiting) {
                        return const AppLoading(
                            message: 'جاري تحميل طلبات الاحتياج...');
                      }
                      if (snap.hasError) {
                        return AppError(
                            message: 'تعذر التحميل:\n${snap.error}');
                      }

                      final docs = (snap.data?.docs ?? const []).where((doc) {
                        final data = doc.data();
                        if (widget.projectIds.isNotEmpty &&
                            !widget.projectIds.contains(data['projectId'])) {
                          return false;
                        }
                        if (_projectFilter != 'all' &&
                            data['projectId'] != _projectFilter) {
                          return false;
                        }
                        if (_statusFilter != 'all' &&
                            (data['status'] ?? 'pending') != _statusFilter) {
                          return false;
                        }
                        return true;
                      }).toList()
                        ..sort((a, b) {
                          final ta = a.data()['createdAt'];
                          final tb = b.data()['createdAt'];
                          if (ta is Timestamp && tb is Timestamp) {
                            return tb.compareTo(ta);
                          }
                          return 0;
                        });

                      if (docs.isEmpty) {
                        return const AppEmpty(
                          message: 'لا توجد طلبات احتياج مطابقة.',
                          icon: Icons.inbox_outlined,
                        );
                      }

                      return ListView.separated(
                        padding: const EdgeInsets.only(bottom: 84),
                        itemCount: docs.length,
                        separatorBuilder: (_, __) => AppSpacing.verticalSm,
                        itemBuilder: (context, index) {
                          final doc = docs[index];
                          final data = doc.data();
                          final status =
                              _text(data['status'], fallback: 'pending');
                          final qty = ProjectCosts.nonNegative(data['quantity']);

                          return AppCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      Icons.inventory_outlined,
                                      color: _statusColor(status),
                                    ),
                                    AppSpacing.horizontalSm,
                                    Expanded(
                                      child: Text(
                                        _text(data['title'], fallback: 'طلب احتياج'),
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
                                  label: 'المشروع',
                                  value: _text(data['projectName'],
                                      fallback: 'غير محدد'),
                                  icon: Icons.apartment_outlined,
                                ),
                                AppSpacing.verticalXs,
                                AppInfoRow(
                                  label: 'الكمية المطلوبة',
                                  value:
                                      '${ProjectCosts.formatNumber(qty)} ${_text(data['unit'], fallback: 'وحدة')}',
                                  icon: Icons.numbers_outlined,
                                ),
                                if (_text(data['categoryLabel']).isNotEmpty) ...[
                                  AppSpacing.verticalXs,
                                  AppInfoRow(
                                    label: 'التصنيف',
                                    value: _text(data['categoryLabel']),
                                    icon: Icons.category_outlined,
                                  ),
                                ],
                                if (ProjectCosts.nonNegative(
                                        data['quoteUnitPrice']) >
                                    0) ...[
                                  AppSpacing.verticalXs,
                                  AppInfoRow(
                                    label: 'عرض المشتريات',
                                    value:
                                        '${_text(data['quoteSupplier'], fallback: 'مورد')} • '
                                        '${ProjectCosts.formatMoney(ProjectCosts.nonNegative(data['quoteUnitPrice']))} للوحدة',
                                    icon: Icons.request_quote_outlined,
                                  ),
                                ],
                                if (_text(data['sampleDetails']).isNotEmpty) ...[
                                  AppSpacing.verticalXs,
                                  AppInfoRow(
                                    label: 'العينة',
                                    value: _text(data['sampleDetails']),
                                    icon: Icons.science_outlined,
                                  ),
                                ],
                                if (data.containsKey('supervisorMatch')) ...[
                                  AppSpacing.verticalXs,
                                  AppInfoRow(
                                    label: 'تأكيد مشرف المشروع',
                                    value: data['supervisorMatch'] == true
                                        ? 'مطابق للتكاليف'
                                        : 'غير مطابق للتكاليف',
                                    icon: data['supervisorMatch'] == true
                                        ? Icons.verified_outlined
                                        : Icons.warning_amber_outlined,
                                  ),
                                ],
                                if (_text(data['supervisorDecisionNote'])
                                    .isNotEmpty) ...[
                                  AppSpacing.verticalXs,
                                  Text(
                                    'ملاحظة المشرف: ${_text(data['supervisorDecisionNote'])}',
                                    style: AppTextStyles.small,
                                  ),
                                ],
                                if (_text(data['note']).isNotEmpty) ...[
                                  AppSpacing.verticalXs,
                                  Text(_text(data['note']),
                                      style: AppTextStyles.small),
                                ],
                                if (_text(data['decisionNote']).isNotEmpty) ...[
                                  AppSpacing.verticalXs,
                                  Text(
                                    'التوجيه: ${_text(data['decisionNote'])}',
                                    style: AppTextStyles.small.copyWith(
                                      color: AppColors.primary,
                                    ),
                                  ),
                                ],
                                if (widget.canApprove) ...[
                                  AppSpacing.verticalSm,
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    children: [
                                      if (status == 'pending' ||
                                          status == 'sent_to_admin')
                                        OutlinedButton.icon(
                                          onPressed: () => _updateDecision(
                                              doc.id, data, 'approved'),
                                          icon: const Icon(Icons.check,
                                              size: 16, color: AppColors.info),
                                          label: const Text('اعتماد'),
                                        ),
                                      if (status == 'sent_to_admin' ||
                                          status == 'pending' ||
                                          status == 'quoted_to_supervisor')
                                        OutlinedButton.icon(
                                          onPressed: () => _updateDecision(
                                            doc.id,
                                            data,
                                            'non_matching_cost_mgr',
                                          ),
                                          icon: const Icon(
                                            Icons.rule_folder_outlined,
                                            size: 16,
                                            color: AppColors.danger,
                                          ),
                                          label: const Text(
                                            'إرسال لمدير التكلفة والإنتاج (غير مطابق)',
                                          ),
                                        ),
                                      if (status != 'fulfilled' &&
                                          status != 'rejected')
                                        OutlinedButton.icon(
                                          onPressed: () => _updateDecision(
                                              doc.id, data, 'fulfilled'),
                                          icon: const Icon(
                                            Icons.local_shipping_outlined,
                                            size: 16,
                                            color: AppColors.success,
                                          ),
                                          label: const Text('تم الصرف'),
                                        ),
                                      if (status == 'pending' ||
                                          status == 'sent_to_admin')
                                        OutlinedButton.icon(
                                          onPressed: () => _updateDecision(
                                              doc.id, data, 'rejected'),
                                          icon: const Icon(Icons.close,
                                              size: 16, color: AppColors.danger),
                                          label: const Text('رفض'),
                                        ),
                                      TextButton.icon(
                                        onPressed: () => _deleteRequest(doc.id),
                                        icon: const Icon(Icons.delete_outline,
                                            size: 16, color: AppColors.danger),
                                        label: const Text(
                                          'حذف',
                                          style: TextStyle(color: AppColors.danger),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
