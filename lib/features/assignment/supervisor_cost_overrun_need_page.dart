import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/services/need_requests_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/costs.dart';
import '../../core/widgets/app_widgets.dart';

// =============================================================
// طلب الاحتياج — مشرف المشروع
// =============================================================
// حين يحاول المشرف حفظ تكاليف تجاوزت المخططة:
//   • يتوقف الحفظ (لا تُكتب أي تكلفة)،
//   • يصل إشعار إلى مدير التكلفة والإنتاج في أيقونة «تجاوزت التكاليف»،
//   • ويظهر هذا الطلب عند المشرف في أيقونة «طلب الاحتياج» مع حالته:
//       بانتظار مدير التكلفة → معتمد ولدى المشتريات → مرفوض.
// =============================================================

class SupervisorCostOverrunNeedPage extends StatefulWidget {
  const SupervisorCostOverrunNeedPage({
    super.key,
    this.projectIds = const <String>[],
  });

  /// مشاريع المشرف (فارغة = طلباته هو فقط).
  final List<String> projectIds;

  @override
  State<SupervisorCostOverrunNeedPage> createState() =>
      _SupervisorCostOverrunNeedPageState();
}

class _SupervisorCostOverrunNeedPageState
    extends State<SupervisorCostOverrunNeedPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  String _text(dynamic value, {String fallback = ''}) {
    final text = (value ?? '').toString().trim();
    return text.isEmpty ? fallback : text;
  }

  double _num(dynamic value) => ProjectCosts.nonNegative(value);

  @override
  Widget build(BuildContext context) {
    final String uid = FirebaseAuth.instance.currentUser?.uid ?? '';

    return AppScaffold(
      title: 'طلب الاحتياج',
      showBackButton: true,
      // القائمة تستخدم Expanded فلا بد من تمرير scrollable: false.
      child: AppPage(
        scrollable: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            AppPageHeader(
              title: 'طلب الاحتياج',
              subtitle:
                  'طلبات تجاوز التكاليف التي أُنشئت تلقائيًا عند محاولتك حفظ '
                  'تكاليف تتجاوز المخططة. تابع هنا قرار مدير التكلفة والإنتاج '
                  'دون مغادرة صفحتك.',
              icon: Icons.assignment_outlined,
            ),
            AppSpacing.verticalLg,
            Expanded(
              child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: _firestore.collection('need_requests').snapshots(),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const AppLoading(
                      message: 'جاري تحميل طلبات الاحتياج...',
                    );
                  }
                  if (snapshot.hasError) {
                    return AppError(
                      message: 'تعذر تحميل الطلبات:\n${snapshot.error}',
                      onRetry: () => setState(() {}),
                    );
                  }

                  final docs = (snapshot.data?.docs ?? const [])
                      .where((doc) {
                        final data = doc.data();
                        final status = _text(data['status']);
                        if (!NeedRequestStatus.isCostOverrun(status)) {
                          return false;
                        }

                        // مالك الطلب، أو مشروع من مشاريع المشرف.
                        final createdBy = _text(data['createdBy']);
                        if (createdBy == uid) return true;
                        if (widget.projectIds.isEmpty) return false;
                        return widget.projectIds.contains(
                          _text(data['projectId']),
                        );
                      })
                      .toList()
                    ..sort((a, b) {
                      final da = a.data()['createdAt'];
                      final db = b.data()['createdAt'];
                      final ta = da is Timestamp ? da.toDate() : DateTime(2000);
                      final tb = db is Timestamp ? db.toDate() : DateTime(2000);
                      return tb.compareTo(ta);
                    });

                  if (docs.isEmpty) {
                    return const AppEmpty(
                      message:
                          'لا توجد طلبات احتياج بعد. تُنشأ تلقائيًا عند محاولة '
                          'حفظ تكاليف تتجاوز المخططة.',
                      icon: Icons.assignment_outlined,
                    );
                  }

                  return ListView.separated(
                    padding: const EdgeInsets.only(bottom: 24),
                    itemCount: docs.length,
                    separatorBuilder: (_, __) => AppSpacing.verticalSm,
                    itemBuilder: (context, index) =>
                        _buildCard(docs[index].data()),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCard(Map<String, dynamic> data) {
    final String status = _text(data['status']);
    final bool waiting =
        NeedRequestStatus.isWaitingForCostManager(status);
    final bool approved = status == NeedRequestStatus.costOverrunPurchasing;
    final bool rejected = status == NeedRequestStatus.rejected;

    final Color color = waiting
        ? AppColors.warning
        : (approved ? AppColors.success : AppColors.danger);

    final double planned = _num(data['plannedCost'] ?? data['plannedUnitPrice']);
    final double entered = _num(data['enteredCost']);
    final double excess = NeedRequestsService.excessOf(data);

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.assignment_outlined, color: color),
              AppSpacing.horizontalSm,
              Expanded(
                child: Text(
                  _text(data['title'], fallback: 'طلب احتياج'),
                  style: AppTextStyles.cardTitle,
                ),
              ),
              AppStatusBadge(
                text: NeedRequestStatus.label(status),
                color: color,
              ),
            ],
          ),
          const Divider(height: 20),
          AppInfoRow(
            label: 'المشروع / البند',
            value: <String>[
              _text(data['projectName'], fallback: '—'),
              if (_text(data['itemName']).isNotEmpty) _text(data['itemName']),
            ].join(' • '),
            icon: Icons.business_outlined,
          ),
          AppSpacing.verticalXs,
          AppInfoRow(
            label: 'التكلفة المخططة للبند',
            value: ProjectCosts.formatMoney(planned),
            icon: Icons.assignment_outlined,
          ),
          if (entered > 0) ...<Widget>[
            AppSpacing.verticalXs,
            AppInfoRow(
              label: 'إجمالي التكاليف الذي أدخلته',
              value: ProjectCosts.formatMoney(entered),
              icon: Icons.payments_outlined,
            ),
          ],
          if (excess > 0) ...<Widget>[
            AppSpacing.verticalXs,
            AppInfoRow(
              label: 'مقدار التجاوز المطلوب',
              value: ProjectCosts.formatMoney(excess),
              icon: Icons.trending_up,
            ),
          ],
          if (_text(data['note']).isNotEmpty) ...<Widget>[
            AppSpacing.verticalXs,
            Text(_text(data['note']), style: AppTextStyles.small),
          ],
          AppSpacing.verticalSm,
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(
                  waiting
                      ? Icons.hourglass_top
                      : (approved
                          ? Icons.check_circle_outline
                          : Icons.cancel_outlined),
                  color: color,
                  size: 20,
                ),
                AppSpacing.horizontalSm,
                Expanded(
                  child: Text(
                    waiting
                        ? 'بانتظار قرار مدير التكلفة والإنتاج. لا يمكن حفظ '
                            'تكاليف هذا البند حتى تتم الموافقة.'
                        : approved
                            ? 'اعتمد مدير التكلفة والإنتاج التجاوز، وحُوّل الطلب '
                                'إلى المشتريات المركزية. يمكنك الآن حفظ تكاليف '
                                'البند ضمن السقف الجديد.'
                            : 'رُفض طلب التجاوز. راجع تكاليف البند حتى لا تتجاوز '
                                'المخططة، ثم أعد الحفظ.',
                    style: AppTextStyles.small.copyWith(color: color),
                  ),
                ),
              ],
            ),
          ),
          if (_text(data['decisionNote']).isNotEmpty) ...<Widget>[
            AppSpacing.verticalXs,
            Text(
              'ملاحظة القرار: ${_text(data['decisionNote'])}',
              style: AppTextStyles.small,
            ),
          ],
        ],
      ),
    );
  }
}
