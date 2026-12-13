import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/services/project_access.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/costs.dart';
import '../../core/widgets/app_widgets.dart';

// =============================================================
// الطلبات غير المطابقة — مدير التكلفة والإنتاج
// =============================================================
// يستقبل مدير التكلفة والإنتاج طلبات الاحتياج المحالة من المشرف
// الرئيسي بسبب عدم مطابقة عرض السعر أو العينة للتكاليف المعتمدة،
// لاتخاذ قرار: اعتماد الاستثناء، أو إعادتها للمشتريات لإعادة التسعير،
// أو رفض الطلب.
// =============================================================

class NonMatchingRequestsPage extends StatefulWidget {
  const NonMatchingRequestsPage({
    super.key,
    this.projectIds = const <String>[],
    required this.access,
  });

  final List<String> projectIds;
  final ProjectAccess access;

  @override
  State<NonMatchingRequestsPage> createState() =>
      _NonMatchingRequestsPageState();
}

class _NonMatchingRequestsPageState extends State<NonMatchingRequestsPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  bool _saving = false;

  String _text(dynamic v, {String fallback = ''}) {
    final s = (v ?? '').toString().trim();
    return s.isEmpty ? fallback : s;
  }

  double _num(dynamic v) => ProjectCosts.nonNegative(v);

  Future<void> _decide({
    required String docId,
    required Map<String, dynamic> data,
    required String nextStatus,
    required String dialogTitle,
    required String successMessage,
  }) async {
    final String projectId = _text(data['projectId']);
    if (!widget.access.isResolved ||
        !widget.access.scope.isValid ||
        !widget.access.allowsRecord(
          projectId,
          _text(data['governorateId']),
        ) ||
        (!widget.access.unrestricted &&
            !widget.projectIds.contains(projectId))) {
      AppWidgets.showError(context, 'الطلب خارج نطاق المحافظة أو الإسناد.');
      return;
    }
    final noteCtrl = TextEditingController(
      text: _text(data['costManagerNote']),
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(dialogTitle),
        content: AppTextField(
          controller: noteCtrl,
          label: 'قرار وملاحظات مدير التكلفة والإنتاج',
          maxLines: 3,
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

    setState(() => _saving = true);
    try {
      await _firestore.collection('need_requests').doc(docId).set(
        <String, dynamic>{
          'status': nextStatus,
          'nonMatchingResolved': true,
          'costManagerNote': noteCtrl.text.trim(),
          'costManagerId': _auth.currentUser?.uid ?? '',
          'costManagerDecidedAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
      if (!mounted) return;
      AppWidgets.showSuccess(context, successMessage);
    } catch (e) {
      if (!mounted) return;
      AppWidgets.showError(context, 'تعذر حفظ القرار:\n$e');
    } finally {
      noteCtrl.dispose();
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.access.isResolved || !widget.access.scope.isValid) {
      return const AppScaffold(
        title: 'الطلبات غير المطابقة',
        child: AppError(message: 'تعذر التحقق من نطاق المحافظة والمشاريع.'),
      );
    }

    return AppScaffold(
      title: 'الطلبات غير المطابقة',
      showBackButton: true,
      child: AppPage(
        scrollable: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AppPageHeader(
              title: 'الطلبات غير المطابقة',
              subtitle:
                  'طلبات الاحتياج التي أُحيلت من المشرف الرئيسي لعدم مطابقة '
                  'عرض السعر أو العينة للتكاليف المعتمدة.',
              icon: Icons.rule_folder_outlined,
            ),
            AppSpacing.verticalMd,
            Expanded(
              child: StreamBuilder<
                  List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
                stream: widget.access.recordsStream(
                  _firestore.collection('need_requests'),
                ),
                builder: (context, snap) {
                  if (snap.connectionState == ConnectionState.waiting) {
                    return const AppLoading(
                        message: 'جاري تحميل الطلبات غير المطابقة...');
                  }
                  if (snap.hasError) {
                    return AppError(message: 'تعذر التحميل:\n${snap.error}');
                  }

                  final docs = (snap.data ??
                          <QueryDocumentSnapshot<Map<String, dynamic>>>[])
                      .where((doc) {
                    final d = doc.data();
                    final projectId = _text(d['projectId']);
                    if (!widget.access.unrestricted &&
                        !widget.projectIds.contains(projectId)) {
                      return false;
                    }
                    return _text(d['status']) == 'non_matching_cost_mgr' ||
                        d['nonMatchingResolved'] == true;
                  }).toList();

                  if (docs.isEmpty) {
                    return const AppEmpty(
                      message: 'لا توجد طلبات غير مطابقة محالة إليك حاليًا.',
                      icon: Icons.verified_outlined,
                    );
                  }

                  return ListView.separated(
                    padding: const EdgeInsets.only(bottom: 24),
                    itemCount: docs.length,
                    separatorBuilder: (_, __) => AppSpacing.verticalSm,
                    itemBuilder: (context, index) {
                      final doc = docs[index];
                      final d = doc.data();
                      final status = _text(d['status']);
                      final isPending = status == 'non_matching_cost_mgr';
                      final plannedUnit = _num(d['plannedUnitPrice']);
                      final quoteUnit = _num(d['quoteUnitPrice']);
                      final quoteTotal = _num(d['quoteTotalPrice']);
                      final qty = _num(d['quantity']);
                      final unit = _text(d['unit'], fallback: 'وحدة');

                      return AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    _text(d['title'], fallback: 'طلب احتياج'),
                                    style: AppTextStyles.cardTitle,
                                  ),
                                ),
                                AppStatusBadge(
                                  text: isPending
                                      ? 'بانتظار المعالجة'
                                      : status == 'approved'
                                          ? 'معتمد استثناءً'
                                          : status == 'sent_to_purchasing'
                                              ? 'أُعيد للتسعير'
                                              : 'مرفوض',
                                  color: isPending
                                      ? AppColors.danger
                                      : status == 'approved'
                                          ? AppColors.success
                                          : AppColors.info,
                                ),
                              ],
                            ),
                            const Divider(height: 16),
                            AppInfoRow(
                              label: 'المشروع / البند',
                              value: [
                                _text(d['projectName'], fallback: '—'),
                                if (_text(d['itemName']).isNotEmpty)
                                  _text(d['itemName']),
                              ].join(' • '),
                              icon: Icons.business_outlined,
                            ),
                            AppSpacing.verticalXs,
                            AppInfoRow(
                              label: 'الكمية',
                              value: '${ProjectCosts.formatNumber(qty)} $unit',
                              icon: Icons.numbers_outlined,
                            ),
                            if (plannedUnit > 0) ...[
                              AppSpacing.verticalXs,
                              AppInfoRow(
                                label: 'سعر التسعيرة المعتمد',
                                value: ProjectCosts.formatMoney(plannedUnit),
                                icon: Icons.price_check_outlined,
                              ),
                            ],
                            if (quoteUnit > 0) ...[
                              AppSpacing.verticalXs,
                              AppInfoRow(
                                label: 'عرض المشتريات (الوحدة / الإجمالي)',
                                value:
                                    '${ProjectCosts.formatMoney(quoteUnit)} / ${ProjectCosts.formatMoney(quoteTotal)}',
                                icon: Icons.payments_outlined,
                              ),
                            ],
                            if (_text(d['sampleDetails']).isNotEmpty) ...[
                              AppSpacing.verticalXs,
                              AppInfoRow(
                                label: 'العينة',
                                value: _text(d['sampleDetails']),
                                icon: Icons.science_outlined,
                              ),
                            ],
                            if (_text(d['supervisorDecisionNote']).isNotEmpty) ...[
                              AppSpacing.verticalXs,
                              Text(
                                'ملاحظة مشرف المشروع: ${_text(d['supervisorDecisionNote'])}',
                                style: AppTextStyles.small,
                              ),
                            ],
                            if (_text(d['decisionNote']).isNotEmpty) ...[
                              AppSpacing.verticalXs,
                              Text(
                                'توجيه المشرف الرئيسي: ${_text(d['decisionNote'])}',
                                style: AppTextStyles.small,
                              ),
                            ],
                            if (_text(d['costManagerNote']).isNotEmpty) ...[
                              AppSpacing.verticalXs,
                              Text(
                                'قرار مدير التكلفة والإنتاج: ${_text(d['costManagerNote'])}',
                                style: AppTextStyles.small.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                            if (isPending) ...[
                              AppSpacing.verticalMd,
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.success,
                                      foregroundColor: Colors.white,
                                    ),
                                    onPressed: _saving
                                        ? null
                                        : () => _decide(
                                              docId: doc.id,
                                              data: d,
                                              nextStatus: 'approved',
                                              dialogTitle: 'اعتماد الطلب',
                                              successMessage:
                                                  'تم اعتماد الطلب وتحويله للتوريد.',
                                            ),
                                    icon: const Icon(
                                        Icons.check_circle_outline,
                                        size: 18),
                                    label: const Text('اعتماد السعر والعينة'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: _saving
                                        ? null
                                        : () => _decide(
                                              docId: doc.id,
                                              data: d,
                                              nextStatus: 'sent_to_purchasing',
                                              dialogTitle:
                                                  'إعادة للمشتريات لإعادة التسعير',
                                              successMessage:
                                                  'تمت إعادة الطلب للمشتريات لإعادة التسعير.',
                                            ),
                                    icon: const Icon(Icons.replay_outlined,
                                        size: 18),
                                    label: const Text('إعادة للمشتريات'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: _saving
                                        ? null
                                        : () => _decide(
                                              docId: doc.id,
                                              data: d,
                                              nextStatus: 'rejected',
                                              dialogTitle: 'رفض الطلب',
                                              successMessage: 'تم رفض الطلب.',
                                            ),
                                    icon: const Icon(Icons.cancel_outlined,
                                        size: 18, color: AppColors.danger),
                                    label: const Text('رفض'),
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
  }
}
