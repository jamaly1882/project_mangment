import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/widgets/app_widgets.dart';
import '../../core/services/item_approvals.dart';
import '../../core/services/project_access.dart';
import '../../core/utils/costs.dart';
import 'approvals_page.dart';
import 'non_matching_requests_page.dart';
import 'project_items_page.dart';
import 'project_workspace_page.dart';

// =============================================================
// لوحة مدير التكلفة والإنتاج
// =============================================================
// الهيكل: أربع أيقونات علوية:
//   • المشاريع: اختيار المشروع أولًا، ثم مساحة عمله (استيراد
//     التكاليف، بنود المشروع والفترة الزمنية، الضريبة لكل بند،
//     التكاليف المحملة على المشروع).
//   • البنود: بنود المشاريع ومدة العقد — اختيار المشروع ثم البند
//     ثم إضافة المدة الزمنية للعقد.
//   • طلبات الاحتياج: الطلبات المحالة لعدم مطابقة التكاليف.
//   • التجاوزات: الكميات الإضافية وتمديد الوقت وتجاوز التكاليف.
// =============================================================

class QualityCostDashboardPage extends StatefulWidget {
  /// المشاريع المرتبطة بالمدير (فارغة = كل المشاريع).
  final List<String> projectIds;

  const QualityCostDashboardPage({
    super.key,
    this.projectIds = const <String>[],
  });

  @override
  State<QualityCostDashboardPage> createState() =>
      _QualityCostDashboardPageState();
}

class _QualityCostDashboardPageState extends State<QualityCostDashboardPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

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

  List<String> get _visibleProjectIds {
    final Set<String> requested = widget.projectIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet();
    if (_access.unrestricted) {
      return requested.toList(growable: false);
    }
    final Set<String> visible = requested.isEmpty
        ? _access.projectIds
        : _access.projectIds.intersection(requested);
    return visible.toList(growable: false);
  }

  String _text(dynamic value, {String fallback = ''}) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? fallback : text;
  }

  Future<void> _logout() async {
    final confirmed = await AppWidgets.showConfirmDialog(
      context: context,
      title: 'تسجيل الخروج',
      message: 'هل تريد تسجيل الخروج من الحساب؟',
      confirmText: 'خروج',
      danger: true,
    );

    if (!confirmed) return;

    await _auth.signOut();
  }

  /// اختيار مشروع واحد قبل فتح مساحة عمله.
  ///
  /// كل جدول تكاليف صار لكل مشروع على حدة: لا تُعدَّل أسعار مشروع من
  /// شاشة تجمع مشاريع متعددة، ولا يتأثر مشروع آخر بأي تعديل.
  Future<void> _chooseProject({
    required String title,
    required Future<void> Function(String projectId, String projectName)
        onSelected,
  }) async {
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs;
    try {
      docs = await _access
          .projectsStream(_firestore.collection('projects'))
          .first;
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر تحميل المشاريع: $error')),
      );
      return;
    }

    final Set<String> visible = _visibleProjectIds.toSet();
    final List<QueryDocumentSnapshot<Map<String, dynamic>>> projects = docs
        .where((doc) =>
            _access.unrestricted || visible.contains(doc.id))
        .toList()
      ..sort((a, b) => _text(a.data()['name'])
          .compareTo(_text(b.data()['name'])));

    if (!mounted) return;
    if (projects.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('لا توجد مشاريع متاحة لحسابك.')),
      );
      return;
    }

    final QueryDocumentSnapshot<Map<String, dynamic>>? selected =
        await showDialog<QueryDocumentSnapshot<Map<String, dynamic>>>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: 460,
            height: 420,
            child: ListView.separated(
              itemCount: projects.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final doc = projects[index];
                final Map<String, dynamic> data = doc.data();
                final String name = _text(data['name'], fallback: 'مشروع');
                final String code = _text(data['code']);
                final double total =
                    ProjectCosts.nonNegative(data[ProjectCosts.totalField]);
                return ListTile(
                  title: Text(name),
                  subtitle: Text(
                    '${code.isEmpty ? '' : 'رقم: $code  |  '}'
                    'تكلفة هذا المشروع: ${ProjectCosts.formatMoney(total)}',
                  ),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => Navigator.pop(dialogContext, doc),
                );
              },
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
          ],
        ),
      ),
    );

    if (selected == null) return;
    final String name = _text(selected.data()['name'], fallback: 'مشروع');
    await onSelected(selected.id, name);
  }

  void _openWorkspace(String projectId, String projectName) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ProjectWorkspacePage(
          projectId: projectId,
          projectName: projectName,
          access: _access,
        ),
      ),
    );
  }

  void _openNeedRequests(List<String> projectIds) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => NonMatchingRequestsPage(
          projectIds: projectIds,
          access: _access,
        ),
      ),
    );
  }

  void _openOverruns(List<String> projectIds) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => _OverrunsPage(
          projectIds: projectIds,
          access: _access,
        ),
      ),
    );
  }

  /// أيقونة رئيسية كبيرة في أعلى اللوحة، مع شارة عدد اختياري.
  Widget _mainTile({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    Widget? badge,
  }) {
    return AppCard(
      padding: EdgeInsets.zero,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: color, size: 26),
            ),
            AppSpacing.horizontalMd,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: AppTextStyles.cardTitle,
                        ),
                      ),
                      if (badge != null) badge,
                    ],
                  ),
                  AppSpacing.verticalXs,
                  Text(subtitle, style: AppTextStyles.bodySecondary),
                ],
              ),
            ),
            AppSpacing.horizontalSm,
            const Icon(
              Icons.arrow_forward_ios,
              size: 16,
              color: AppColors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }

  /// شارة عدد طلبات الاحتياج غير المطابقة المعلّقة.
  Widget _needRequestsBadge(List<String> projectIds) {
    return StreamBuilder<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
      stream: _access.recordsStream(
        _firestore.collection('need_requests'),
      ),
      builder: (context, snapshot) {
        final count = (snapshot.data ?? const []).where((doc) {
          final data = doc.data();
          if ((data['status'] ?? '').toString().trim() !=
              'non_matching_cost_mgr') {
            return false;
          }
          final projectId = (data['projectId'] ?? '').toString().trim();
          return _access.unrestricted || projectIds.contains(projectId);
        }).length;

        if (count == 0) return const SizedBox.shrink();
        return AppStatusBadge(text: '$count', color: AppColors.danger);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_access.isResolved) {
      return const AppScaffold(
        title: 'التكلفة والإنتاج',
        child: AppLoading(message: 'جاري التحقق من نطاق المحافظة والمشاريع...'),
      );
    }
    if (!_access.scope.isValid ||
        (!_access.unrestricted && !_access.scope.isScoped)) {
      return const AppScaffold(
        title: 'التكلفة والإنتاج',
        child: AppError(message: 'تعذر التحقق من صلاحية المحافظة والمشاريع.'),
      );
    }

    final List<String> projectIds = _visibleProjectIds;
    final bool linkedOnly = widget.projectIds.isNotEmpty;

    return AppScaffold(
      title: 'التكلفة والإنتاج',
      actions: <Widget>[
        IconButton(
          tooltip: 'تسجيل الخروج',
          onPressed: _logout,
          icon: const Icon(Icons.logout_outlined),
        ),
      ],
      child: AppPage(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            AppDashboardHero(
              eyebrow: 'إدارة التكلفة والإنتاج',
              title: 'لوحة مدير التكلفة والإنتاج',
              subtitle:
                  'اختر المشروع لاستيراد تكاليفه وتحديد بنوده وفترتها الزمنية '
                  'وضريبتها وتكاليفه المحملة، وتابع طلبات الاحتياج والتجاوزات.',
              icon: Icons.fact_check_outlined,
              badgeText: linkedOnly ? 'المشاريع المرتبطة' : 'كل المشاريع',
              badgeIcon: Icons.filter_alt_outlined,
              badgeColor: AppColors.qualityCostManager,
            ),
            AppSpacing.verticalMd,

            // 1) المشاريع: اختيار المشروع ثم مساحة عمله.
            _mainTile(
              icon: Icons.business_outlined,
              color: AppColors.qualityCostManager,
              title: 'المشاريع',
              subtitle:
                  'اختر المشروع ثم استورد تكاليفه وحدد بنوده والفترة الزمنية '
                  'لكل بند واحسب ضريبته وتكاليفه المحملة.',
              onTap: () => _chooseProject(
                title: 'اختر المشروع',
                onSelected: (projectId, projectName) async =>
                    _openWorkspace(projectId, projectName),
              ),
            ),
            AppSpacing.verticalSm,

            // 2) بنود المشاريع ومدة العقد: اختيار المشروع ثم البند ثم المدة.
            _mainTile(
              icon: Icons.assignment_outlined,
              color: AppColors.info,
              title: 'البنود',
              subtitle:
                  'بنود المشاريع ومدة العقد — اختر المشروع ثم البند وأضف المدة '
                  'الزمنية للعقد.',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => ProjectItemsPage(
                    projectIds: projectIds,
                    access: _access,
                  ),
                ),
              ),
            ),
            AppSpacing.verticalSm,

            // 3) طلبات الاحتياج غير المطابقة للتكاليف.
            _mainTile(
              icon: Icons.rule_folder_outlined,
              color: AppColors.danger,
              title: 'طلبات الاحتياج',
              subtitle:
                  'طلبات الاحتياج المحالة من المشرف الرئيسي لعدم مطابقتها للتكاليف.',
              badge: _needRequestsBadge(projectIds),
              onTap: () => _openNeedRequests(projectIds),
            ),
            AppSpacing.verticalSm,

            // 4) التجاوزات: كميات إضافية وتمديد وقت وتجاوز تكاليف.
            _mainTile(
              icon: Icons.trending_up,
              color: AppColors.warning,
              title: 'التجاوزات',
              subtitle:
                  'الكميات الإضافية وتمديد الوقت وتجاوز التكاليف بانتظار قرارك.',
              badge: _OverrunsTotalBadge(
                access: _access,
                projectIds: projectIds,
              ),
              onTap: () => _openOverruns(projectIds),
            ),
          ],
        ),
      ),
    );
  }
}

// =============================================================
// صفحة التجاوزات: الكميات الإضافية وتمديد الوقت وتجاوز التكاليف
// =============================================================

class _OverrunsPage extends StatelessWidget {
  final List<String> projectIds;
  final ProjectAccess access;

  const _OverrunsPage({
    required this.projectIds,
    required this.access,
  });

  @override
  Widget build(BuildContext context) {
    void openApprovals(String kind) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ApprovalsPage(
            kind: kind,
            projectIds: projectIds,
            access: access,
          ),
        ),
      );
    }

    return AppScaffold(
      title: 'التجاوزات',
      showBackButton: true,
      child: AppPage(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const AppPageHeader(
              title: 'التجاوزات',
              subtitle:
                  'طلبات الكميات الإضافية وتمديد الوقت وتجاوز التكاليف '
                  'بانتظار قرارك.',
              icon: Icons.trending_up,
            ),
            AppSpacing.verticalMd,
            _ApprovalTile(
              title: 'الكميات الإضافية',
              icon: Icons.add_chart_outlined,
              color: AppColors.warning,
              stream: ItemApprovals.stream(
                access: access,
                kind: ApprovalKind.extraQuantity,
                status: ApprovalStatus.pending,
              ),
              projectIds: projectIds,
              unrestricted: access.unrestricted,
              onTap: () => openApprovals(ApprovalKind.extraQuantity),
            ),
            AppSpacing.verticalSm,
            _ApprovalTile(
              title: 'تمديد الوقت',
              icon: Icons.more_time_outlined,
              color: AppColors.info,
              stream: ItemApprovals.stream(
                access: access,
                kind: ApprovalKind.timeExtension,
                status: ApprovalStatus.pending,
              ),
              projectIds: projectIds,
              unrestricted: access.unrestricted,
              onTap: () => openApprovals(ApprovalKind.timeExtension),
            ),
            AppSpacing.verticalSm,
            _ApprovalTile(
              title: 'تجاوزت التكاليف',
              icon: Icons.trending_up,
              color: AppColors.danger,
              stream: ItemApprovals.stream(
                access: access,
                kind: ApprovalKind.costOverrun,
                status: ApprovalStatus.pending,
              ),
              projectIds: projectIds,
              unrestricted: access.unrestricted,
              onTap: () => openApprovals(ApprovalKind.costOverrun),
            ),
          ],
        ),
      ),
    );
  }
}

/// شارة مجموع طلبات التجاوز المعلّقة (الأنواع الثلاثة).
class _OverrunsTotalBadge extends StatelessWidget {
  final ProjectAccess access;
  final List<String> projectIds;

  const _OverrunsTotalBadge({
    required this.access,
    required this.projectIds,
  });

  int _count(List<ItemApproval>? approvals) {
    return (approvals ?? <ItemApproval>[])
        .where(
          (approval) =>
              access.unrestricted || projectIds.contains(approval.projectId),
        )
        .length;
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<ItemApproval>>(
      stream: ItemApprovals.stream(
        access: access,
        kind: ApprovalKind.extraQuantity,
        status: ApprovalStatus.pending,
      ),
      builder: (context, extraSnapshot) {
        return StreamBuilder<List<ItemApproval>>(
          stream: ItemApprovals.stream(
            access: access,
            kind: ApprovalKind.timeExtension,
            status: ApprovalStatus.pending,
          ),
          builder: (context, timeSnapshot) {
            return StreamBuilder<List<ItemApproval>>(
              stream: ItemApprovals.stream(
                access: access,
                kind: ApprovalKind.costOverrun,
                status: ApprovalStatus.pending,
              ),
              builder: (context, costSnapshot) {
                final total = _count(extraSnapshot.data) +
                    _count(timeSnapshot.data) +
                    _count(costSnapshot.data);
                if (total == 0) return const SizedBox.shrink();
                return AppStatusBadge(
                  text: '$total',
                  color: AppColors.warning,
                );
              },
            );
          },
        );
      },
    );
  }
}

// =============================================================
// بطاقة اختصار لطلبات الموافقة (كمية إضافية / تمديد وقت / تكاليف)
// =============================================================

class _ApprovalTile extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color color;
  final Stream<List<ItemApproval>> stream;
  final List<String> projectIds;
  final bool unrestricted;
  final VoidCallback onTap;

  const _ApprovalTile({
    required this.title,
    required this.icon,
    required this.color,
    required this.stream,
    required this.projectIds,
    required this.unrestricted,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: color),
              ),
              const Spacer(),
              StreamBuilder<List<ItemApproval>>(
                stream: stream,
                builder: (context, snapshot) {
                  final count = (snapshot.data ?? <ItemApproval>[])
                      .where(
                        (approval) => unrestricted ||
                            projectIds.contains(approval.projectId),
                      )
                      .length;

                  if (count == 0) return const SizedBox.shrink();

                  return AppStatusBadge(
                    text: '$count',
                    color: color,
                  );
                },
              ),
            ],
          ),
          AppSpacing.verticalSm,
          Text(
            title,
            style: AppTextStyles.body.copyWith(fontWeight: FontWeight.bold),
          ),
          AppSpacing.verticalXs,
          Text(
            'طلبات بانتظار قرارك',
            style: AppTextStyles.small,
          ),
        ],
      ),
    );
  }
}
