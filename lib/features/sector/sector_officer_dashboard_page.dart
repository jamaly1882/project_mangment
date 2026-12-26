import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/constants/roles.dart';
import '../../core/services/governorate_scope.dart';
import '../../core/services/project_access.dart';
import '../../core/services/sector_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/project_execution_progress.dart';
import '../../core/widgets/app_widgets.dart';
import '../admin/daily_reports_page.dart';
import '../admin/department_users_page.dart';
import '../project_manager/items_page.dart';

// =============================================================
// لوحة ضابط القطاع
// =============================================================
// ضابط القطاع يُنشئه مدير إدارة المشاريع ويُحدِّد له قطاعًا واحدًا
// من جدول القطاعات. هذه اللوحة تعرض — كما طُلب — ما يلي:
//
//   1) مشاريع القطاع: كل مشروع يتبع قطاعه فقط (محافظة + قطاع)،
//      ولا يظهر أي مشروع من قطاع آخر ولو كان في المحافظة نفسها.
//   2) إنشاء مشرف مشروع: الحساب يُنشأ داخل قطاعه ويُربط بمشاريع
//      القطاع فقط (المشرف لا يرى غيرها).
//   3) التنفيذ التابع للقطاع: بنود المشاريع وكمياتها المنفذة
//      (قراءة فقط) وتقارير الصرف والإنجاز لمشاريع القطاع.
//
// كل ما هنا مقيَّد بـ ProjectAccess المحسوب من وثيقة المستخدم
// (`governorateId` + `sectorId`)، وقواعد Firestore تفرض القيد نفسه.
// =============================================================

class SectorOfficerDashboardPage extends StatefulWidget {
  const SectorOfficerDashboardPage({super.key});

  @override
  State<SectorOfficerDashboardPage> createState() =>
      _SectorOfficerDashboardPageState();
}

class _SectorOfficerDashboardPageState extends State<SectorOfficerDashboardPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  GovernorateScope _scope = GovernorateScope.unresolved;
  ProjectAccess _access = ProjectAccess.pending;
  ProjectSector? _sector;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final GovernorateScope scope = await GovernorateScope.current();
    final ProjectAccess access = await ProjectAccess.resolve();

    ProjectSector? sector;
    if (scope.sectorId.isNotEmpty) {
      sector = await ProjectSectors.byId(scope.sectorId);
    }

    if (!mounted) return;
    setState(() {
      _scope = scope;
      _access = access;
      _sector = sector;
      _error = null;
    });
  }

  CollectionReference<Map<String, dynamic>> get _projects =>
      _firestore.collection('projects');

  void _push(Widget page) {
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));
  }

  Future<void> _logout() async {
    await FirebaseAuth.instance.signOut();
    if (!mounted) return;
    Navigator.of(context).pushNamedAndRemoveUntil('/', (route) => false);
  }

  String _text(dynamic value, {String fallback = ''}) {
    final String text = (value ?? '').toString().trim();
    return text.isEmpty ? fallback : text;
  }

  List<String> get _sectorProjectIds =>
      _access.projectIds.toList(growable: false);

  DepartmentUsersPage _supervisorsPage({bool openAdd = false}) =>
      DepartmentUsersPage(
        title: 'مشرفو قطاع ${_sector?.name ?? _scope.sectorLabel}',
        subtitle:
            'ينشئ ضابط القطاع حساب مشرف المشروع ويُربطه بمشاريع القطاع فقط. '
            'كل مشرف يُنشأ هنا يأخذ محافظة القطاع وقطاعه تلقائيًا.',
        roles: const <String>[AppRoles.projectSupervisor],
        sectorId: _scope.sectorId,
        sectorName: _scope.sectorName,
        initialRole: AppRoles.projectSupervisor,
        openAddOnStart: openAdd,
      );

  void _openProjectItems(String projectId, String projectName) {
    _push(
      ItemsPage(
        projectId: projectId,
        projectName: projectName,
        readOnly: true,
      ),
    );
  }

  void _openSectorReports({List<String> projectIds = const <String>[]}) {
    _push(
      DailyReportsPage(
        projectIds: projectIds.isEmpty ? _sectorProjectIds : projectIds,
        showSupervisorCosts: true,
      ),
    );
  }

  void _openExecutionProgress({List<String> projectIds = const <String>[]}) {
    final List<String> ids =
        projectIds.isEmpty ? _sectorProjectIds : projectIds;
    if (ids.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('لا توجد مشاريع في القطاع بعد.'),
        ),
      );
      return;
    }

    _push(
      ProjectProgressReportPage(
        projectIds: ids,
        initialAllPeriods: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_scope.isResolved || !_access.isResolved) {
      return const AppScaffold(
        title: 'ضابط القطاع',
        child: AppLoading(message: 'جاري التحقق من قطاع الحساب...'),
      );
    }

    if (!_scope.isValid ||
        _scope.role != AppRoles.sectorOfficer ||
        !_scope.isScoped ||
        !_scope.isSectorScoped ||
        (_access.isRestricted && _access.scope.sectorId.isEmpty)) {
      return AppScaffold(
        title: 'ضابط القطاع',
        child: AppError(
          message: _error ??
              'تعذر التحقق من قطاع هذا الحساب. تأكد أن مدير إدارة المشاريع '
                  'حدد لك القطاع (المحافظة والمديرية والقطاع) ثم أعد تسجيل الدخول.',
          onRetry: _load,
        ),
      );
    }

    return AppScaffold(
      title: 'ضابط القطاع',
      actions: <Widget>[
        IconButton(
          tooltip: 'تسجيل الخروج',
          onPressed: _logout,
          icon: const Icon(Icons.logout),
        ),
      ],
      child: AppPage(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            AppDashboardHero(
              eyebrow: 'إدارة المشاريع — ضابط القطاع',
              title: _sector?.name ?? _scope.sectorLabel,
              subtitle:
                  '${_scope.label}${_sector?.districtName.isNotEmpty == true ? ' — ${_sector!.districtName}' : (_scope.districtName.isNotEmpty ? ' — ${_scope.districtName}' : '')}'
                  '\nمشاريع قطاعك فقط، وإنشاء مشرف المشروع، ومتابعة التنفيذ.',
              icon: Icons.map_outlined,
              badgeText: _scope.label,
              badgeIcon: Icons.location_on_outlined,
              badgeColor: AppColors.primary,
            ),
            AppSpacing.verticalLg,

            // ==================================================
            // إحصاءات سريعة من مشاريع القطاع
            // ==================================================
            StreamBuilder<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
              stream: _access.projectsStream(_projects),
              builder: (context, snapshot) {
                final docs = snapshot.data ??
                    const <QueryDocumentSnapshot<Map<String, dynamic>>>[];
                final int total = docs.length;
                final int active = docs
                    .where((doc) => (doc.data()['status'] ?? 'active') == 'active')
                    .length;
                // أُلغي مهندس المشروع، فلا يُقاس المشروع بوجوده.
                final int inactive = docs
                    .where((doc) => (doc.data()['status'] ?? 'active') != 'active')
                    .length;

                return AppResponsiveGrid(
                  minItemWidth: 220,
                  spacing: 12,
                  children: <Widget>[
                    AppStatCard(
                      title: 'مشاريع القطاع',
                      value: '$total',
                      icon: Icons.folder_copy_outlined,
                      color: AppColors.primary,
                    ),
                    AppStatCard(
                      title: 'مشاريع نشطة',
                      value: '$active',
                      icon: Icons.check_circle_outline,
                      color: AppColors.success,
                    ),
                    AppStatCard(
                      title: 'مشاريع معطلة',
                      value: '$inactive',
                      icon: Icons.pause_circle_outline,
                      color: AppColors.warning,
                    ),
                  ],
                );
              },
            ),
            AppSpacing.verticalLg,

            // ==================================================
            // مشاريع القطاع
            // ==================================================
            AppSectionTitle(
              title: 'مشاريع القطاع',
              subtitle:
                  'كل مشروع اختر له مدير إدارة المشاريع قطاع «${_sector?.name ?? _scope.sectorLabel}»',
              icon: Icons.folder_special_outlined,
            ),
            StreamBuilder<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
              stream: _access.projectsStream(_projects),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return AppCard(
                    child: Text(
                      'تعذر تحميل مشاريع القطاع. تحقق من الاتصال والصلاحيات.',
                      style: AppTextStyles.bodySecondary,
                    ),
                  );
                }
                if (!snapshot.hasData) {
                  return const Padding(
                    padding: EdgeInsets.all(20),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }

                final docs = snapshot.data!.toList()
                  ..sort((a, b) => _text(a.data()['name'])
                      .compareTo(_text(b.data()['name'])));

                if (docs.isEmpty) {
                  return AppCard(
                    child: AppEmpty(
                      message:
                          'لا توجد مشاريع لهذا القطاع بعد. يضيف مدير إدارة '
                          'المشاريع المشروع ويختار له قطاع «${_sector?.name ?? _scope.sectorLabel}».',
                      icon: Icons.folder_open_outlined,
                    ),
                  );
                }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: docs.map(_projectCard).toList(growable: false),
                );
              },
            ),
            AppSpacing.verticalLg,

            // ==================================================
            // التنفيذ التابع للقطاع
            // ==================================================
            AppSectionTitle(
              title: 'متابعة تنفيذ مشاريع القطاع',
              subtitle:
                  'مستوى تنفيذ كل مشروع وبنوده من الكميات المسجلة، للقراءة فقط '
                  'دون تعديل الكميات أو قيمة العقد.',
              icon: Icons.insights_outlined,
            ),
            AppResponsiveGrid(
              minItemWidth: 280,
              spacing: 12,
              children: <Widget>[
                AppManagementCard(
                  title: 'تقارير الصرف والإنجاز',
                  subtitle:
                      'كم صرف وكم أنجز لمشاريع قطاعك، وتكاليف التنفيذ التي '
                      'سجّلها مشرفو المشروع.',
                  icon: Icons.assessment_outlined,
                  color: AppColors.info,
                  onTap: () => _openSectorReports(),
                ),
                AppManagementCard(
                  title: 'مستوى تنفيذ مشاريع القطاع',
                  subtitle:
                      'افتح متابعة التنفيذ لعرض نسبة كل مشروع وبنوده، '
                      'والكميات المنفذة والمكتملة (قراءة فقط).',
                  icon: Icons.stacked_line_chart_outlined,
                  color: AppColors.qualityCostManager,
                  onTap: () => _openExecutionProgress(),
                ),
              ],
            ),
            AppSpacing.verticalLg,

            // ==================================================
            // مشرفو المشروع
            // ==================================================
            AppSectionTitle(
              title: 'مشرفو المشروع',
              subtitle:
                  'ضابط القطاع ينشئ حساب مشرف المشروع ويربطه بمشاريع القطاع',
              icon: Icons.supervisor_account_outlined,
              trailing: TextButton.icon(
                onPressed: () => _push(_supervisorsPage(openAdd: true)),
                icon: const Icon(Icons.person_add_alt_1),
                label: const Text('إنشاء مشرف مشروع'),
              ),
            ),
            AppCard(
              onTap: () => _push(_supervisorsPage()),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: AppColors.projectSupervisor.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.supervisor_account,
                      color: AppColors.projectSupervisor,
                    ),
                  ),
                  AppSpacing.horizontalMd,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text('إدارة مشرفي القطاع',
                            style: AppTextStyles.cardTitle),
                        const SizedBox(height: 4),
                        Text(
                          'قائمة مشرفي مشاريع القطاع، وإنشاء حساب جديد '
                          '(اسم المستخدم وكلمة السر)، وربطه بمشاريع القطاع.',
                          style: AppTextStyles.bodySecondary,
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_left, color: AppColors.textLight),
                ],
              ),
            ),
            AppSpacing.verticalXl,
          ],
        ),
      ),
    );
  }

  Widget _projectExecutionStream(String projectId) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _firestore
          .collection('items')
          .where('projectId', isEqualTo: projectId)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Text(
            'تعذر تحميل بيانات تنفيذ المشروع.',
            style: AppTextStyles.small.copyWith(color: AppColors.danger),
          );
        }
        if (!snapshot.hasData) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Center(child: CircularProgressIndicator()),
          );
        }

        final ProjectExecutionProgress progress =
            ProjectExecutionProgress.fromItems(
          snapshot.data!.docs.map((doc) => doc.data()),
        );

        if (!progress.hasProgressData) {
          return Text(
            progress.itemCount == 0
                ? 'لا توجد بنود مستوردة لهذا المشروع بعد.'
                : 'لم تُسجل كميات تعاقدية للبنود بعد.',
            style: AppTextStyles.small.copyWith(
              color: AppColors.textSecondary,
            ),
          );
        }

        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.primary.withValues(alpha: 0.045),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              AppProgress(
                value: progress.progress,
                label: 'مستوى التنفيذ (متوسط نسب البنود)',
                progressColor: progress.progress >= 1
                    ? AppColors.success
                    : AppColors.primary,
              ),
              AppSpacing.verticalXs,
              Text(
                '${progress.completedItemCount} من ${progress.itemCount} '
                'بند مكتمل${progress.itemsWithoutContractQuantity > 0 ? '  |  '
                '${progress.itemsWithoutContractQuantity} بلا كمية تعاقدية' : ''}',
                style: AppTextStyles.small,
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _projectCard(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final Map<String, dynamic> data = doc.data();
    // defense in depth: لا تُبنى البطاقة إذا كان المشروع خارج نطاق
    // المحافظة والقطاع حتى لو ظهرت في نتيجة استعلام قديمة.
    if (!_access.allowsProjectData(doc.id, data)) {
      return const SizedBox.shrink();
    }
    final String name = _text(data['name'], fallback: 'مشروع بدون اسم');
    final String code = _text(data['code']);
    final String district = _text(data['districtName'], fallback: '—');
    final String sector = _text(data['sectorName'], fallback: _scope.sectorLabel);
    final bool active = (data['status'] ?? 'active') == 'active';

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.09),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.folder_special_outlined,
                      color: AppColors.primary),
                ),
                AppSpacing.horizontalSm,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        code.isEmpty ? name : '$code — $name',
                        style: AppTextStyles.cardTitle,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'المديرية: $district  |  القطاع: $sector',
                        style: AppTextStyles.bodySecondary,
                      ),
                    ],
                  ),
                ),
                AppStatusBadge(
                  text: active ? 'نشط' : 'معطّل',
                  color: active ? AppColors.success : AppColors.textLight,
                ),
              ],
            ),
            const Divider(height: 22),
            _projectExecutionStream(doc.id),
            AppSpacing.verticalMd,
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                OutlinedButton.icon(
                  onPressed: () => _openProjectItems(doc.id, name),
                  icon: const Icon(Icons.list_alt_outlined, size: 18),
                  label: const Text('بنود التنفيذ والكميات'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _openExecutionProgress(
                    projectIds: <String>[doc.id],
                  ),
                  icon: const Icon(Icons.trending_up_outlined, size: 18),
                  label: const Text('متابعة مستوى التنفيذ'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _openSectorReports(projectIds: <String>[doc.id]),
                  icon: const Icon(Icons.assessment_outlined, size: 18),
                  label: const Text('تقارير الصرف والإنجاز'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
