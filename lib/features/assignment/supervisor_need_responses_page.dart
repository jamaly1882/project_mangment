import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/services/project_access.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/costs.dart';
import '../../core/widgets/app_widgets.dart';

// =============================================================
// الرد على طلبات الاحتياج — مشرف المشروع
// =============================================================
// يعرض ردود المشتريات المركزية (عرض السعر والعينة) على طلبات الاحتياج،
// ويؤكد مشرف المشروع هل هي مطابقة للتكاليف المعتمدة أم لا، ثم يرسلها
// إلى المشرف الرئيسي.
// =============================================================

class SupervisorNeedResponsesPage extends StatefulWidget {
  const SupervisorNeedResponsesPage({
    super.key,
    this.projectIds = const <String>[],
  });

  final List<String> projectIds;

  @override
  State<SupervisorNeedResponsesPage> createState() =>
      _SupervisorNeedResponsesPageState();
}

class _SupervisorNeedResponsesPageState
    extends State<SupervisorNeedResponsesPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  String _filter = 'quoted'; // quoted | all
  bool _saving = false;
  ProjectAccess _access = ProjectAccess.pending;

  @override
  void initState() {
    super.initState();
    _loadAccess();
  }

  Future<void> _loadAccess() async {
    final ProjectAccess access = await ProjectAccess.resolve(
      userProjectIds: widget.projectIds,
    );
    if (!mounted) return;
    setState(() => _access = access);
  }

  String _text(dynamic v, {String fallback = ''}) {
    final s = (v ?? '').toString().trim();
    return s.isEmpty ? fallback : s;
  }

  double _num(dynamic v) => ProjectCosts.nonNegative(v);

  String _statusLabel(Map<String, dynamic> d) {
    final status = _text(d['status'], fallback: 'pending');
    switch (status) {
      case 'sent_to_purchasing':
      case 'pending':
        return 'في انتظار عرض السعر من المشتريات';
      case 'quoted_to_supervisor':
        return 'تم التسعير والعينة — بانتظار تأكيدك';
      case 'sent_to_admin':
        return d['supervisorMatch'] == false
            ? 'أُرسل للمشرف الرئيسي (غير مطابق)'
            : 'أُرسل للمشرف الرئيسي (مطابق)';
      case 'non_matching_cost_mgr':
        return 'محال لمدير التكلفة والإنتاج (غير مطابق)';
      case 'approved':
        return 'معتمد من المشرف الرئيسي';
      case 'fulfilled':
        return 'تم الصرف / التوريد';
      case 'rejected':
        return 'مرفوض';
      default:
        return status;
    }
  }

  Color _statusColor(Map<String, dynamic> d) {
    final status = _text(d['status'], fallback: 'pending');
    switch (status) {
      case 'quoted_to_supervisor':
        return AppColors.warning;
      case 'sent_to_admin':
        return d['supervisorMatch'] == false
            ? AppColors.danger
            : AppColors.info;
      case 'non_matching_cost_mgr':
        return AppColors.danger;
      case 'approved':
      case 'fulfilled':
        return AppColors.success;
      case 'rejected':
        return AppColors.danger;
      default:
        return AppColors.textSecondary;
    }
  }

  Future<void> _confirmAndSendToAdmin({
    required String docId,
    required Map<String, dynamic> data,
    required bool isMatching,
  }) async {
    final String projectId = _text(data['projectId']);
    if (!_access.isResolved ||
        !_access.scope.isValid ||
        !_access.allowsRecord(projectId, _text(data['governorateId'])) ||
        (widget.projectIds.isNotEmpty &&
            !widget.projectIds.contains(projectId))) {
      AppWidgets.showError(context, 'الطلب خارج نطاق المحافظة أو الإسناد.');
      return;
    }
    final noteCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          isMatching
              ? 'تأكيد المطابقة وإرسال للمشرف الرئيسي'
              : 'تسجيل عدم المطابقة وإرسال للمشرف الرئيسي',
        ),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                isMatching
                    ? 'بتأكيدك أن عرض السعر والعينة مطابقان للتكاليف، '
                        'سيُرسل الطلب للمشرف الرئيسي للاعتماد.'
                    : 'بتسجيل أن العرض غير مطابق للتكاليف، سيُرفع الطلب '
                        'للمشرف الرئيسي ليحيله إلى مدير التكلفة والإنتاج.',
                style: AppTextStyles.bodySecondary,
              ),
              AppSpacing.verticalMd,
              AppTextField(
                controller: noteCtrl,
                label: 'ملاحظة مشرف المشروع',
                maxLines: 2,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('إرسال للمشرف الرئيسي'),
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
          'status': 'sent_to_admin',
          'supervisorMatch': isMatching,
          'supervisorDecisionNote': noteCtrl.text.trim(),
          'supervisorConfirmedBy': _auth.currentUser?.uid ?? '',
          'supervisorConfirmedAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
      if (!mounted) return;
      AppWidgets.showSuccess(
        context,
        isMatching
            ? 'تم تأكيد المطابقة وإرسال الطلب للمشرف الرئيسي.'
            : 'تم تسجيل عدم المطابقة وإرسال الطلب للمشرف الرئيسي.',
      );
    } catch (e) {
      if (!mounted) return;
      AppWidgets.showError(context, 'تعذر إرسال القرار:\n$e');
    } finally {
      noteCtrl.dispose();
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_access.isResolved) {
      return const AppScaffold(
        title: 'الرد على طلبات الاحتياج',
        child: AppLoading(message: 'جاري التحقق من نطاق المشاريع...'),
      );
    }
    if (!_access.scope.isValid ||
        (!_access.unrestricted && !_access.projectIds.containsAll(
          widget.projectIds.map((id) => id.trim()).where((id) => id.isNotEmpty),
        ))) {
      return const AppScaffold(
        title: 'الرد على طلبات الاحتياج',
        child: AppError(message: 'تعذر التحقق من نطاق المحافظة أو الإسناد.'),
      );
    }

    return AppScaffold(
      title: 'الرد على طلبات الاحتياج',
      showBackButton: true,
      child: AppPage(
        scrollable: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AppPageHeader(
              title: 'الرد على طلبات الاحتياج',
              subtitle:
                  'عروض الأسعار والعينات الواردة من المشتريات: أكّد مطابقتها '
                  'للتكاليف وأرسلها للمشرف الرئيسي.',
              icon: Icons.assignment_return_outlined,
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  ChoiceChip(
                    label: const Text('بانتظار تأكيدك'),
                    selected: _filter == 'quoted',
                    onSelected: (_) => setState(() => _filter = 'quoted'),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: const Text('كل طلبات المشاريع'),
                    selected: _filter == 'all',
                    onSelected: (_) => setState(() => _filter = 'all'),
                  ),
                ],
              ),
            ),
            AppSpacing.verticalMd,
            Expanded(
              child: StreamBuilder<
                  List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
                stream: _access.recordsStream(
                  _firestore.collection('need_requests'),
                ),
                builder: (context, snap) {
                  if (snap.connectionState == ConnectionState.waiting) {
                    return const AppLoading(
                        message: 'جاري تحميل طلبات الاحتياج...');
                  }
                  if (snap.hasError) {
                    return AppError(message: 'تعذر التحميل:\n${snap.error}');
                  }

                  final Set<String> requested = widget.projectIds
                      .map((id) => id.trim())
                      .where((id) => id.isNotEmpty)
                      .toSet();
                  final docs = (snap.data ??
                          <QueryDocumentSnapshot<Map<String, dynamic>>>[])
                      .where((doc) {
                    final d = doc.data();
                    final String projectId = _text(d['projectId']);
                    final bool inScope = _access.unrestricted
                        ? requested.isEmpty || requested.contains(projectId)
                        : _access.allowsRecord(
                                projectId,
                                _text(d['governorateId']),
                              ) &&
                              (requested.isEmpty ||
                                  requested.contains(projectId));
                    if (!inScope) return false;
                    if (_filter == 'quoted') {
                      return _text(d['status']) == 'quoted_to_supervisor';
                    }
                    return true;
                  }).toList();

                  if (docs.isEmpty) {
                    return AppEmpty(
                      message: _filter == 'quoted'
                          ? 'لا توجد عروض أسعار من المشتريات بانتظار تأكيدك.'
                          : 'لا توجد طلبات احتياج حتى الآن.',
                      icon: Icons.mark_email_read_outlined,
                    );
                  }

                  return ListView.separated(
                    padding: const EdgeInsets.only(bottom: 24),
                    itemCount: docs.length,
                    separatorBuilder: (_, __) => AppSpacing.verticalSm,
                    itemBuilder: (context, index) {
                      final doc = docs[index];
                      final d = doc.data();
                      final status = _text(d['status'], fallback: 'pending');
                      final plannedUnit = _num(d['plannedUnitPrice']);
                      final quoteUnit = _num(d['quoteUnitPrice']);
                      final quoteTotal = _num(d['quoteTotalPrice']);
                      final qty = _num(d['quantity']);
                      final unit = _text(d['unit'], fallback: 'وحدة');

                      final priceMatches = plannedUnit <= 0 ||
                          quoteUnit <= 0 ||
                          quoteUnit <= plannedUnit;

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
                                  text: _statusLabel(d),
                                  color: _statusColor(d),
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
                              label: 'الكمية المطلوبة',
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
                            if (_text(d['quoteSupplier']).isNotEmpty ||
                                quoteUnit > 0) ...[
                              const Divider(height: 16),
                              Text(
                                'عرض المشتريات المركزية',
                                style: AppTextStyles.body.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.centralPurchasing,
                                ),
                              ),
                              AppSpacing.verticalXs,
                              if (_text(d['quoteSupplier']).isNotEmpty)
                                AppInfoRow(
                                  label: 'المورد',
                                  value: _text(d['quoteSupplier']),
                                  icon: Icons.storefront_outlined,
                                ),
                              AppInfoRow(
                                label: 'السعر المعروض للوحدة',
                                value: ProjectCosts.formatMoney(quoteUnit),
                                icon: Icons.payments_outlined,
                              ),
                              AppInfoRow(
                                label: 'إجمالي العرض',
                                value: ProjectCosts.formatMoney(quoteTotal),
                                icon: Icons.calculate_outlined,
                              ),
                              if (_text(d['sampleDetails']).isNotEmpty)
                                AppInfoRow(
                                  label: 'العينة والمواصفات',
                                  value: _text(d['sampleDetails']),
                                  icon: Icons.science_outlined,
                                ),
                              if (_text(d['quoteNotes']).isNotEmpty)
                                AppInfoRow(
                                  label: 'ملاحظات المشتريات',
                                  value: _text(d['quoteNotes']),
                                  icon: Icons.notes_outlined,
                                ),
                              if (plannedUnit > 0 && quoteUnit > 0) ...[
                                AppSpacing.verticalXs,
                                Text(
                                  priceMatches
                                      ? 'مقارنة السعر: ضمن حدود التسعيرة المعتمدة'
                                      : 'تنبيه: السعر المعروض يتجاوز سعر التسعيرة بمقدار ${ProjectCosts.formatMoney(quoteUnit - plannedUnit)} للوحدة',
                                  style: AppTextStyles.small.copyWith(
                                    color: priceMatches
                                        ? AppColors.success
                                        : AppColors.danger,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ],
                            if (status == 'quoted_to_supervisor') ...[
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
                                        : () => _confirmAndSendToAdmin(
                                              docId: doc.id,
                                              data: d,
                                              isMatching: true,
                                            ),
                                    icon: const Icon(Icons.verified_outlined,
                                        size: 18),
                                    label: const Text(
                                        'مطابق للتكاليف — إرسال للمشرف الرئيسي'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: _saving
                                        ? null
                                        : () => _confirmAndSendToAdmin(
                                              docId: doc.id,
                                              data: d,
                                              isMatching: false,
                                            ),
                                    icon: const Icon(
                                      Icons.warning_amber_outlined,
                                      size: 18,
                                      color: AppColors.danger,
                                    ),
                                    label: const Text(
                                      'غير مطابق للتكاليف — إرسال للمشرف الرئيسي',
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
  }
}
