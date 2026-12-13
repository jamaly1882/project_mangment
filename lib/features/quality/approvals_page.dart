import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/services/item_approvals.dart';
import '../../core/services/need_requests_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/costs.dart';
import '../../core/widgets/app_widgets.dart';

// =============================================================
// طلبات البنود: الكميات الإضافية وتمديد الوقت وتجاوز التكاليف
// =============================================================
// مدير التكلفة والإنتاج يوافق أو يرفض:
//   • كمية إضافية: بحد أقصى 20% من الكمية التعاقدية.
//   • تمديد وقت: عدد أيام يُضاف إلى تاريخ انتهاء البند.
//   • تجاوز تكاليف: رفع سقف التكلفة الفعلية إلى المخططة × (1 + النسبة)،
//     بحد أقصى 20% من المخططة.
//
// الموافقة تُنسخ إلى وثيقة البند (items/{itemId}) ليقرأها المشرف
// في صفحته مباشرة دون استعلام إضافي.
// =============================================================

class ApprovalsPage extends StatefulWidget {
  /// نوع الطلب: extra_quantity أو time_extension.
  final String kind;

  /// المشاريع المرتبطة بالمدير (فارغة = الكل).
  final List<String> projectIds;

  const ApprovalsPage({
    super.key,
    required this.kind,
    this.projectIds = const <String>[],
  });

  @override
  State<ApprovalsPage> createState() => _ApprovalsPageState();
}

class _ApprovalsPageState extends State<ApprovalsPage> {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  bool get _isExtra => widget.kind == ApprovalKind.extraQuantity;

  bool get _isCost => widget.kind == ApprovalKind.costOverrun;

  String get _title => _isExtra
      ? 'الكميات الإضافية'
      : (_isCost ? 'تجاوزت التكاليف' : 'تمديد الوقت');

  IconData get _icon => _isExtra
      ? Icons.add_chart_outlined
      : (_isCost ? Icons.trending_up : Icons.more_time_outlined);

  @override
  Widget build(BuildContext context) {
    final linkedOnly = widget.projectIds.isNotEmpty;

    return AppScaffold(
      title: _title,
      showBackButton: true,
      // القائمة تستخدم Expanded فلا بد من تمرير scrollable: false.
      child: AppPage(
        scrollable: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppPageHeader(
              title: _title,
              subtitle: _isExtra
                  ? 'طلبات تجاوز الكمية التعاقدية. الموافقة تسمح للمشرف '
                      'بإدخال كمية إضافية بحد أقصى '
                      '${maxExtraQuantityPercent.toStringAsFixed(0)}% من التعاقدية.'
                  : _isCost
                      ? 'طلبات تكاليف فعلية تجاوزت التكلفة المخططة للبند. '
                          'الموافقة ترفع السقف المسموح للمشرف '
                          'بحد أقصى ${maxCostOverrunPercent.toStringAsFixed(0)}% '
                          'من المخططة.'
                      : 'طلبات تمديد زمن البند بعد انتهاء مدة العقد. '
                          'الموافقة تفتح لواجهة المشرف إدخال الكميات لمدة محددة.',
              icon: _icon,
            ),
            AppSpacing.verticalLg,
            Expanded(
              // الخدمة تُرجع نماذج الطلبات جاهزة (مُفلترة في الذاكرة)،
              // فلا استعلام مركّب يحتاج فهرسًا.
              child: StreamBuilder<List<ItemApproval>>(
                stream: ItemApprovals.stream(kind: widget.kind),
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return AppError(
                      message: 'تعذر تحميل الطلبات:\n${snapshot.error}',
                      onRetry: () => setState(() {}),
                    );
                  }

                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const AppLoading(message: 'جاري تحميل الطلبات...');
                  }

                  final approvals = (snapshot.data ?? <ItemApproval>[])
                      .where(
                        (a) => linkedOnly
                            ? widget.projectIds.contains(a.projectId)
                            : true,
                      )
                      .toList();

                  if (approvals.isEmpty) {
                    return AppEmpty(
                      message: 'لا توجد طلبات $_title حتى الآن.',
                      icon: _icon,
                    );
                  }

                  return ListView.separated(
                    itemCount: approvals.length,
                    separatorBuilder: (_, __) => AppSpacing.verticalSm,
                    itemBuilder: (context, index) =>
                        _buildCard(approvals[index]),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCard(ItemApproval approval) {
    final statusColor = approval.status == ApprovalStatus.approved
        ? AppColors.success
        : (approval.status == ApprovalStatus.rejected
            ? AppColors.danger
            : AppColors.warning);

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(_icon, color: statusColor),
              AppSpacing.horizontalSm,
              Expanded(
                child: Text(
                  approval.itemName.isEmpty ? 'بند' : approval.itemName,
                  style: AppTextStyles.cardTitle,
                ),
              ),
              AppStatusBadge(
                text: approval.statusLabel,
                color: statusColor,
              ),
            ],
          ),
          if (approval.typeName.isNotEmpty) ...[
            AppSpacing.verticalXs,
            Text(approval.typeName, style: AppTextStyles.bodySecondary),
          ],
          const Divider(height: 20),
          if (_isCost) ...<Widget>[
            AppInfoRow(
              label: 'التكلفة المخططة (حد مدير التكلفة)',
              value: ProjectCosts.formatMoney(approval.plannedCost),
              icon: Icons.assignment_outlined,
            ),
            AppSpacing.verticalXs,
            AppInfoRow(
              label: 'التكاليف الفعلية المسجّلة',
              value: ProjectCosts.formatMoney(approval.actualCost),
              icon: Icons.done_all,
            ),
            AppSpacing.verticalXs,
            AppInfoRow(
              label: 'إجمالي التكاليف المطلوب اعتماده',
              value: ProjectCosts.formatMoney(approval.enteredCost),
              icon: Icons.trending_up,
            ),
            AppSpacing.verticalXs,
            AppInfoRow(
              label: 'مقدار التجاوز المطلوب',
              value:
                  '${ProjectCosts.formatMoney(approval.excessCost)} '
                  '(${ProjectCosts.formatNumber(
                    approval.plannedCost > 0
                        ? approval.excessCost / approval.plannedCost * 100
                        : 0,
                  )}%)',
              icon: Icons.warning_amber_outlined,
            ),
            AppSpacing.verticalXs,
            AppInfoRow(
              label: 'طلب الاحتياج المرتبط',
              value: 'أُنشئ تلقائيًا عند التجاوز — أُوقف الحفظ',
              icon: Icons.assignment_turned_in_outlined,
            ),
            AppSpacing.verticalXs,
            AppInfoRow(
              label: 'أقصى تجاوز مسموح',
              value: '${ProjectCosts.formatMoney(
                approval.plannedCost * maxCostOverrunPercent / 100,
              )} (${ProjectCosts.formatNumber(maxCostOverrunPercent)}%)',
              icon: Icons.speed_outlined,
            ),
          ] else ...<Widget>[
            AppInfoRow(
              label: 'الكمية التعاقدية',
              value: '${ProjectCosts.formatNumber(approval.contractQuantity)} '
                  '${approval.unit}',
              icon: Icons.assignment_outlined,
            ),
            AppSpacing.verticalXs,
            AppInfoRow(
              label: 'الكمية المنفذة عند الطلب',
              value: '${ProjectCosts.formatNumber(approval.executedQuantity)} '
                  '${approval.unit}',
              icon: Icons.done_all,
            ),
            if (_isExtra) ...[
              AppSpacing.verticalXs,
              AppInfoRow(
                label: 'الكمية الإضافية المطلوبة',
                value: '+${ProjectCosts.formatNumber(approval.effectiveQuantity)} '
                    '${approval.unit} '
                    '(${ProjectCosts.formatNumber(approval.effectivePercent)}%)',
                icon: Icons.add_chart,
              ),
              AppSpacing.verticalXs,
              AppInfoRow(
                label: 'أقصى كمية إضافية مسموحة',
                value:
                    '${ProjectCosts.formatNumber(approval.contractQuantity * maxExtraQuantityPercent / 100)} '
                    '${approval.unit}'
                    ' (${ProjectCosts.formatNumber(maxExtraQuantityPercent)}%)',
                icon: Icons.speed_outlined,
              ),
              AppSpacing.verticalXs,
              AppInfoRow(
                label: 'إجمالي المنفذ بعد الموافقة',
                value:
                    '${ProjectCosts.formatNumber(approval.contractQuantity + approval.effectiveQuantity)} '
                    '${approval.unit}',
                icon: Icons.stacked_line_chart,
              ),
            ] else ...[
              AppSpacing.verticalXs,
              AppInfoRow(
                label: 'الأيام المعتمدة',
                value: approval.approvedDays > 0
                    ? '${ProjectCosts.formatNumber(approval.approvedDays)} يوم'
                    : 'لم تُعتمد بعد',
                icon: Icons.event_available_outlined,
              ),
            ],
          ],
          if (approval.note.isNotEmpty) ...[
            AppSpacing.verticalXs,
            Text(approval.note, style: AppTextStyles.small),
          ],
          if (approval.isPending) ...[
            AppSpacing.verticalMd,
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                AppButton(
                  label: 'موافقة',
                  icon: Icons.check_circle_outline,
                  onPressed: () => _isExtra
                      ? _approveExtra(approval)
                      : (_isCost
                          ? _approveCost(approval)
                          : _approveTime(approval)),
                ),
                AppOutlinedButton(
                  label: 'رفض',
                  icon: Icons.cancel_outlined,
                  onPressed: () => _reject(approval),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _approveExtra(ItemApproval approval) async {
    final String unit = approval.unit;
    final double contract = approval.contractQuantity;

    // يُدخل مدير التكلفة والإنتاج الكمية بالوحدات (لغة الميدان)، وتُحوَّل إلى
    // نسبة لأن حساب المباحات في البند مبني على النسبة.
    final double maxExtra = contract > 0
        ? contract * maxExtraQuantityPercent / 100
        : approval.effectiveQuantity;

    final String unitLabel = unit.isEmpty ? '' : ' ($unit)';

    final quantity = await _askNumber(
      title: 'الموافقة على كمية إضافية',
      label: 'الكمية الإضافية الموافق عليها$unitLabel',
      max: maxExtra <= 0 ? 1 : maxExtra,
      initial: approval.requestedQuantity > 0
          ? approval.requestedQuantity
          : maxExtra,
      hint: 'الحد الأقصى ${ProjectCosts.formatNumber(maxExtra)} $unit',
    );

    if (quantity == null || quantity <= 0) return;

    final double percent = contract > 0
        ? (quantity / contract * 100)
            .clamp(0, maxExtraQuantityPercent)
            .toDouble()
        : 0;

    final user = _auth.currentUser;

    try {
      await ItemApprovals.approveExtraQuantity(
        approval: approval,
        percent: percent,
        decidedBy: user?.uid ?? '',
      );

      if (!mounted) return;
      AppWidgets.showSuccess(
        context,
        'تمت الموافقة على ${ProjectCosts.formatNumber(quantity)} $unit '
        'كمية إضافية '
        '(${ProjectCosts.formatNumber(percent)}%)، وستظهر للمشرف.',
      );
      setState(() {});
    } catch (e) {
      if (!mounted) return;
      AppWidgets.showError(context, 'تعذر اعتماد الكمية الإضافية:\n$e');
    }
  }

  /// موافقة على تجاوز التكاليف: ترفع سقف الفعلية إلى المخططة × (1 + النسبة).
  ///
  /// يعتمد المبلغ المطلوب افتراضيًا، ويمكن للمدير تقليله (لا زيادته) بحد
  /// أقصى [maxCostOverrunPercent] من التكلفة المخططة.
  Future<void> _approveCost(ItemApproval approval) async {
    final double planned = approval.plannedCost;
    final double maxExcess = planned * maxCostOverrunPercent / 100;

    final double initialExcess =
        approval.excessCost > 0 ? approval.excessCost : maxExcess;

    final amount = await _askNumber(
      title: 'الموافقة على تجاوز التكاليف',
      label: 'مبلغ التجاوز الموافق عليه (${ProjectCosts.currency})',
      max: maxExcess <= 0 ? approval.excessCost : maxExcess,
      initial: initialExcess,
      hint: 'المطلوب ${ProjectCosts.formatMoney(approval.excessCost)}',
    );

    if (amount == null || amount <= 0) return;

    final double percent =
        planned > 0 ? (amount / planned * 100).clamp(0, maxCostOverrunPercent).toDouble() : 0;

    final user = _auth.currentUser;

    try {
      await ItemApprovals.approveCostOverrun(
        approval: approval,
        percent: percent,
        decidedBy: user?.uid ?? '',
      );
    } catch (e) {
      if (!mounted) return;
      AppWidgets.showError(context, 'تعذر اعتماد تجاوز التكاليف:\n$e');
      return;
    }

    // تحويل طلب الاحتياج المرتبط إلى المشتريات المركزية حتى يكتمل مساره:
    // السقف رُفع في البند، والطلب يصبح طلب احتياج عادي لدى المشتريات.
    // تعذّر ذلك لا يُبطل الموافقة على السقف، لكنه يُذكر صراحةً.
    bool needTransferred = false;
    try {
      final linked = await _firestore
          .collection('need_requests')
          .where('itemId', isEqualTo: approval.itemId)
          .get();

      for (final doc in linked.docs) {
        final data = doc.data();
        final status = (data['status'] ?? '').toString().trim();
        if (status != NeedRequestStatus.costOverrunCostMgr) continue;
        if ((data['requestKind'] ?? '').toString() != 'cost_overrun') {
          continue;
        }

        await NeedRequestsService.approveCostOverrunToPurchasing(
          requestId: doc.id,
          decidedBy: user?.uid ?? '',
          approvedExcess: amount,
        );
        needTransferred = true;
        break;
      }
    } catch (e) {
      debugPrint('تعذر تحويل طلب الاحتياج إلى المشتريات: $e');
    }

    if (!mounted) return;
    AppWidgets.showSuccess(
      context,
      'تمت الموافقة: يرتفع السقف المسموح للبند إلى '
      '${ProjectCosts.formatMoney(planned + amount)} '
      '(${ProjectCosts.formatNumber(percent)}%)، '
      'ويستطيع المشرف حفظ تكاليفه.'
      '${needTransferred ? ' وحُوّل طلب الاحتياج إلى المشتريات المركزية.' : ''}',
    );
    setState(() {});
  }

  Future<void> _approveTime(ItemApproval approval) async {
    final days = await _askNumber(
      title: 'تمديد زمن البند',
      label: 'عدد الأيام',
      max: 365,
      initial: 30,
      hint: 'مثال: 15',
    );

    if (days == null || days <= 0) return;

    final user = _auth.currentUser;

    try {
      await ItemApprovals.approveTimeExtension(
        approval: approval,
        days: days,
        decidedBy: user?.uid ?? '',
      );

      if (!mounted) return;
      AppWidgets.showSuccess(
        context,
        'تم تمديد زمن البند ${ProjectCosts.formatNumber(days)} يومًا، '
        'وسيتمكن المشرف من إدخال الكميات.',
      );
      setState(() {});
    } catch (e) {
      if (!mounted) return;
      AppWidgets.showError(context, 'تعذر اعتماد التمديد:\n$e');
    }
  }

  Future<void> _reject(ItemApproval approval) async {
    final confirmed = await AppWidgets.showConfirmDialog(
      context: context,
      title: 'رفض الطلب',
      message: 'هل تريد رفض طلب ${approval.kindLabel} للبند '
          '"${approval.itemName}"؟',
      confirmText: 'رفض',
      danger: true,
    );

    if (!confirmed) return;

    final user = _auth.currentUser;

    try {
      await ItemApprovals.reject(
        approval: approval,
        decidedBy: user?.uid ?? '',
      );

      if (!mounted) return;
      AppWidgets.showSuccess(context, 'تم رفض الطلب.');
      setState(() {});
    } catch (e) {
      if (!mounted) return;
      AppWidgets.showError(context, 'تعذر رفض الطلب:\n$e');
    }
  }

  /// نافذة إدخال رقم بحد أقصى.
  Future<double?> _askNumber({
    required String title,
    required String label,
    required double max,
    required double initial,
    String? hint,
  }) async {
    final controller = TextEditingController(
      text: ProjectCosts.toEditText(initial),
    );

    final result = await showDialog<double>(
      context: context,
      builder: (dialogContext) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text(title),
            content: SizedBox(
              width: 380,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppNumberField(
                    controller: controller,
                    label: label,
                    hint: hint,
                    prefixIcon: Icons.numbers,
                  ),
                  AppSpacing.verticalXs,
                  Text(
                    'الحد الأقصى: ${ProjectCosts.formatNumber(max)}',
                    style: AppTextStyles.small,
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('إلغاء'),
              ),
              ElevatedButton(
                onPressed: () {
                  var value = ProjectCosts.parseOptional(controller.text) ?? 0;
                  if (value > max) value = max;
                  if (value <= 0) return;

                  Navigator.pop(dialogContext, value);
                },
                child: const Text('موافقة'),
              ),
            ],
          ),
        );
      },
    );

    controller.dispose();

    return result;
  }
}
