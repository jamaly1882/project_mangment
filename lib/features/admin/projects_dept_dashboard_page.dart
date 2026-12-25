import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/constants/roles.dart';
import '../../core/services/governorate_scope.dart';
import '../../core/services/item_approvals.dart';
import '../../core/services/project_access.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/costs.dart';
import '../../core/utils/project_statistics.dart';
import '../../core/widgets/app_widgets.dart';
import '../quality/approvals_page.dart';
import 'department_users_page.dart';
import 'material_page.dart' as materials;
import 'project_boq_import_page.dart';
import 'project_managers_page.dart';
import 'projects_page.dart';
import 'sectors_page.dart';

/// لوحة مدير إدارة المشاريع، وتعرض البيانات المباشرة من Firestore.
///
/// إن كان الحساب تابعًا لمحافظة (ينشئه مشرف المحافظة) فلا يرى إلا مشاريع
/// محافظته ومستخدميها؛ وإن كان من المشرف الرئيسي العام يرى الكل.
class ProjectsDeptDashboardPage extends StatefulWidget {
  const ProjectsDeptDashboardPage({super.key});

  @override
  State<ProjectsDeptDashboardPage> createState() =>
      _ProjectsDeptDashboardPageState();
}

class _ProjectsDeptDashboardPageState
    extends State<ProjectsDeptDashboardPage> {
  static const _ink = AppColors.textPrimary;
  static const _blue = AppColors.primary;

  /// نطاق المحافظة (فارغ = كل المحافظات).
  GovernorateScope _scope = GovernorateScope.unresolved;

  /// نطاق الوصول لمشاريع المحافظة (لعرض طلبات البنود وفتحها).
  ProjectAccess _access = ProjectAccess.pending;

  @override
  void initState() {
    super.initState();
    _loadScope();
  }

  Future<void> _loadScope() async {
    final scope = await GovernorateScope.current();
    final access = await ProjectAccess.resolve();
    if (!mounted) return;
    setState(() {
      _scope = scope;
      _access = access;
    });
  }

  /// استعلام المشاريع المقيّد بالمحافظة (حقل واحد، بلا فهرس مركّب).
  Stream<QuerySnapshot<Map<String, dynamic>>> get _projectsStream =>
      _scope
          .projectsQuery(FirebaseFirestore.instance.collection('projects'))
          .snapshots();

  void _push(BuildContext context, Widget page) {
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));
  }

  /// صفحة المشاريع مقيّدة بمحافظة الحساب مع خيار استيراد إكسل لكل مشروع.
  ProjectsPage _projectsPage() => ProjectsPage(
        governorateId: _scope.isScoped ? _scope.governorateId : null,
        governorateName: _scope.isScoped ? _scope.governorateName : null,
        showExcelImport: true,
      );

  void _openBoqImport(
    BuildContext context, {
    required String projectId,
    required String projectName,
    String projectCode = '',
  }) {
    _push(
      context,
      ProjectBoqImportPage(
        projectId: projectId,
        projectName: projectName,
        projectCode: projectCode,
      ),
    );
  }

  DepartmentUsersPage _usersPage() => DepartmentUsersPage(
        title: 'مستخدمو إدارة المشاريع',
        subtitle: 'حسابات إدارتك فقط وربط المهندسين والمشرفين بمشاريعهم.',
        roles: AppRoles.creatableBy(AppRoles.projectsDeptManager),
      );

  Future<void> _logout(BuildContext context) async {
    await FirebaseAuth.instance.signOut();
    if (!context.mounted) return;
    Navigator.of(context).pushNamedAndRemoveUntil('/', (route) => false);
  }

  @override
  Widget build(BuildContext context) {
    if (!_scope.isResolved) {
      return const AppScaffold(
        title: 'إدارة المشاريع',
        child: AppLoading(message: 'جاري التحقق من نطاق المحافظة...'),
      );
    }
    if (!_scope.isValid || !_scope.isScoped) {
      return AppScaffold(
        title: 'إدارة المشاريع',
        child: AppError(
          message: 'تعذر التحقق من محافظة الحساب. أعد تسجيل الدخول أو راجع المسؤول.',
        ),
      );
    }
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: const AppBarBrandTitle('إدارة المشاريع'),
          actions: [
            IconButton(
              tooltip: 'تسجيل الخروج',
              onPressed: () => _logout(context),
              icon: const Icon(Icons.logout),
            ),
          ],
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 40),
              children: [
                _header(),
                const SizedBox(height: 28),
                // ======================================================
                // أيقونتا طلبات تجاوز الكمية والوقت (قرار هذا الدور)
                // ======================================================
                const Text(
                  'طلبات تحتاج مراجعتك',
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                    color: _ink,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'يظهر عدد الطلبات المعلّقة لكل أيقونة؛ الموافقة على الكمية '
                  'لا تتجاوز 20% من كمية البند، والوقت يوم أو يومين.',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 12),
                if (!_access.isResolved)
                  _loading()
                else
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      _approvalCard(
                        context,
                        title: 'تجاوز كمية البند',
                        subtitle: 'الكميات المنفذة الزائدة — بموافقة حتى 20%',
                        icon: Icons.add_chart_outlined,
                        color: AppColors.warning,
                        kind: ApprovalKind.extraQuantity,
                      ),
                      _approvalCard(
                        context,
                        title: 'تجاوز الوقت للبند',
                        subtitle: 'تمديد مدة البند — يوم أو يومان',
                        icon: Icons.more_time_outlined,
                        color: AppColors.info,
                        kind: ApprovalKind.timeExtension,
                      ),
                    ],
                  ),
                const SizedBox(height: 28),
                _sectionHeader(
                  context,
                  title: 'المشاريع',
                  subtitle:
                      'اختر أي مشروع لاستيراد أي ملف بنود (Excel / PDF / Word / CSV / أي ملف)',
                  button: 'إدارة المشاريع',
                  onPressed: () => _push(context, _projectsPage()),
                ),
                const SizedBox(height: 14),
                StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                  // الترتيب حسب المعرّف يشمل الوثائق القديمة التي تفتقد createdAt.
                  stream: _scope
                      .projectsQuery(
                        FirebaseFirestore.instance.collection('projects'),
                      )
                      .orderBy(FieldPath.documentId)
                      .limit(5)
                      .snapshots(),
                  builder: (context, snapshot) {
                    if (snapshot.hasError) return _notice('تعذر تحميل المشاريع. تحقق من الاتصال والصلاحيات.', Icons.error_outline);
                    if (!snapshot.hasData) return _loading();
                    final projects = snapshot.data!.docs;
                    if (projects.isEmpty) {
                      return _notice('لا توجد مشاريع حتى الآن. أضف مشروعاً من صفحة إدارة المشاريع.', Icons.folder_open_outlined);
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ...projects.map((doc) => _projectCard(context, doc)),
                        if (projects.length == 5)
                          TextButton(
                            onPressed: () => _push(context, _projectsPage()),
                            child: const Text('عرض جميع المشاريع'),
                          ),
                      ],
                    );
                  },
                ),
                _DeferredStatistics(
                  label: 'عرض إحصاءات المشاريع',
                  builder: (context) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                    stream: _projectsStream,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) return _notice('تعذر تحميل إحصاءات المشاريع.', Icons.error_outline);
                      if (!snapshot.hasData) return _loading();
                      final stats = ProjectStatistics.fromProjects(snapshot.data!.docs.map((doc) => doc.data()));
                      return _stats(context, [
                        _Stat('إجمالي المشاريع', '${stats.total}', Icons.folder_copy_outlined, _blue),
                        _Stat('مشاريع نشطة', '${stats.active}', Icons.check_circle_outline, AppColors.success),
                        _Stat('بدون مدير', '${stats.withoutManager}', Icons.person_search_outlined, AppColors.warning),
                      ]);
                    },
                  ),
                ),
                const SizedBox(height: 28),
                _sectionHeader(
                  context,
                  title: 'مستخدمو الإدارة',
                  subtitle: 'معاينة حتى 5 حسابات؛ القائمة الكاملة في إدارة المستخدمين',
                  button: 'إدارة المستخدمين',
                  onPressed: () => _push(context, _usersPage()),
                ),
                const SizedBox(height: 14),
                StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                  // مفاتيح الأدوار الحالية والقديمة الشائعة؛ القائمة الكاملة
                  // في صفحة المستخدمين تشمل أيضًا أي مفاتيح قديمة غير قياسية.
                  // نفلتر بالمحافظة وحدها (حقل واحد) ثم نستبعد الأدوار
                  // الأخرى في الذاكرة: الجمع بين `governorateId` و`role`
                  // في استعلام واحد يحتاج فهرسًا مركّبًا، وغيابه يمنع تحميل
                  // الصفحة. الترتيب نفسه المعتمد في بقية الشاشات.
                  stream: _scope
                      .usersQuery(
                        FirebaseFirestore.instance.collection('users'),
                      )
                      .snapshots(),
                  builder: (context, snapshot) {
                    if (snapshot.hasError) return _notice('تعذر تحميل المستخدمين. تحقق من الاتصال والصلاحيات.', Icons.error_outline);
                    if (!snapshot.hasData) return _loading();

                    const List<String> visibleRoles = <String>[
                      AppRoles.qualityCostManager,
                      AppRoles.sectorOfficer,
                      AppRoles.projectEngineer,
                      AppRoles.projectSupervisor,
                      AppRoles.projectManager,
                      AppRoles.engineer,
                      AppRoles.supervisor,
                      AppRoles.driver,
                    ];

                    final users = snapshot.data!.docs
                        .where(
                          (doc) => visibleRoles.contains(
                            AppRoles.normalize(doc.data()['role']?.toString()),
                          ),
                        )
                        .take(5)
                        .toList();

                    if (users.isEmpty) {
                      return _notice('لا توجد حسابات في المعاينة. راجع إدارة المستخدمين للقائمة الكاملة.', Icons.group_outlined);
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ...users.map((doc) => _userCard(doc.data())),
                        TextButton(
                          onPressed: () => _push(context, _usersPage()),
                          child: const Text('عرض جميع المستخدمين'),
                        ),
                      ],
                    );
                  },
                ),
                _DeferredStatistics(
                  label: 'عرض إحصاءات المستخدمين',
                  builder: (context) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                    stream: _scope.usersQuery(FirebaseFirestore.instance.collection('users')).snapshots(),
                    builder: (context, snapshot) {
                      if (snapshot.hasError) return _notice('تعذر تحميل إحصاءات المستخدمين.', Icons.error_outline);
                      if (!snapshot.hasData) return _loading();
                      final roles = AppRoles.creatableBy(AppRoles.projectsDeptManager);
                      final users = snapshot.data!.docs.where((doc) => roles.contains(AppRoles.normalize(doc.data()['role']?.toString()))).toList();
                      return _stats(context, [
                        _Stat('مستخدمو الإدارة', '${users.length}', Icons.people_outline, _blue),
                        _Stat('حسابات نشطة', '${users.where((doc) => doc.data()['active'] != false).length}', Icons.verified_user_outlined, AppColors.success),
                        _Stat('حسابات معطلة', '${users.where((doc) => doc.data()['active'] == false).length}', Icons.person_off_outlined, AppColors.warning),
                      ]);
                    },
                  ),
                ),
                const SizedBox(height: 28),
                _sectionHeader(
                  context,
                  title: 'القطاعات',
                  subtitle:
                      'جدول القطاعات: المحافظة والمديرية والقطاع. يُستدعى عند بناء '
                      'المشروع وعند إنشاء ضابط القطاع، فيرى الضابط مشاريع قطاعه فقط.',
                  button: 'إدارة القطاعات',
                  onPressed: () => _push(context, const SectorsPage()),
                ),
                const SizedBox(height: 14),
                StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                  stream: (_scope.isScoped
                          ? FirebaseFirestore.instance
                              .collection('sectors')
                              .where(
                                'governorateId',
                                isEqualTo: _scope.governorateId,
                              )
                          : FirebaseFirestore.instance.collection('sectors'))
                      .snapshots(),
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return _notice(
                        'تعذر تحميل القطاعات. تحقق من الاتصال والصلاحيات.',
                        Icons.error_outline,
                      );
                    }
                    if (!snapshot.hasData) return _loading();
                    final docs = snapshot.data!.docs
                        .where((doc) => doc.data()['active'] != false)
                        .toList()
                      ..sort((a, b) => (a.data()['name'] ?? '')
                          .toString()
                          .compareTo((b.data()['name'] ?? '').toString()));
                    if (docs.isEmpty) {
                      return _notice(
                        'لا توجد قطاعات بعد. أضف القطاعات (المحافظة والمديرية '
                        'والاسم) قبل بناء المشاريع وإنشاء ضباط القطاعات.',
                        Icons.map_outlined,
                      );
                    }
                    return Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: docs
                          .map(
                            (doc) => Chip(
                              avatar: const Icon(Icons.map_outlined, size: 16),
                              label: Text(
                                '${(doc.data()['name'] ?? '').toString()}'
                                '${(doc.data()['districtName'] ?? '').toString().isEmpty ? '' : ' — ${doc.data()['districtName']}'}',
                              ),
                            ),
                          )
                          .toList(),
                    );
                  },
                ),
                const SizedBox(height: 28),
                const Text('أدوات الإدارة', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold, color: _ink)),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    _tool(context, Icons.folder_copy_outlined, 'إدارة المشاريع واستيراد إكسل', () => _push(context, _projectsPage())),
                    _tool(context, Icons.map_outlined, 'القطاعات وضباط القطاعات', () => _push(context, const SectorsPage())),
                    _tool(context, Icons.engineering_outlined, 'مديرو المشاريع', () => _push(context, const ProjectManagersPage())),
                    _tool(context, Icons.inventory_2_outlined, 'المواد', () => _push(context, const materials.MaterialPage())),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _header() => const AppDashboardHero(
        eyebrow: 'إدارة المشاريع',
        title: 'لوحة مدير إدارة المشاريع',
        subtitle:
            'أنشئ المشاريع، واستورد ملف إكسل لبنود كل مشروع (اسم البند والوحدة والسعر والإجمالي)، وأدر فريق العمل في مكان واحد.',
        icon: Icons.account_tree_outlined,
        badgeText: 'إدارة المشاريع',
        badgeIcon: Icons.badge_outlined,
        badgeColor: AppColors.projectsDeptManager,
      );

  Widget _sectionHeader(BuildContext context, {required String title, required String subtitle, required String button, required VoidCallback onPressed}) => Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 8,
        children: [
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: _ink)),
            const SizedBox(height: 4),
            Text(subtitle, style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
          ]),
          TextButton.icon(onPressed: onPressed, icon: const Icon(Icons.arrow_back, size: 18), label: Text(button)),
        ],
      );

  Widget _stats(BuildContext context, List<_Stat> stats) => LayoutBuilder(
        builder: (context, constraints) {
          final columns = constraints.maxWidth < 500 ? 1 : 3;
          final width = (constraints.maxWidth - (columns - 1) * 12) / columns;
          return Wrap(spacing: 12, runSpacing: 12, children: stats.map((stat) => SizedBox(
            width: width,
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: _cardDecoration(),
              child: Row(children: [
                Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: stat.color.withValues(alpha: 0.09), borderRadius: BorderRadius.circular(12)), child: Icon(stat.icon, color: stat.color)),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(stat.label, style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
                  Text(stat.value, style: const TextStyle(color: _ink, fontWeight: FontWeight.bold, fontSize: 22)),
                ])),
              ]),
            ),
          )).toList());
        },
      );

  Widget _projectCard(BuildContext context, QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data();
    final name = (data['name'] ?? 'مشروع بدون اسم').toString();
    final code = (data['code'] ?? '').toString();
    final active = (data['status'] ?? 'active') == 'active';
    final location = [data['governorateName'], data['districtName']]
        .where((v) => v != null && v.toString().trim().isNotEmpty)
        .join(' • ');
    final int boqCount = ProjectCosts.nonNegative(data['boqItemsCount']).round();
    final double boqTotal = ProjectCosts.nonNegative(data['boqGrandTotal']) > 0
        ? ProjectCosts.nonNegative(data['boqGrandTotal'])
        : ProjectCosts.nonNegative(data['boqTotal']);
    final String boqFile = (data['boqFileName'] ?? '').toString().trim();

    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => _openBoqImport(
          context,
          projectId: doc.id,
          projectName: name,
          projectCode: code,
        ),
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(16),
          decoration: _cardDecoration(),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const CircleAvatar(
                backgroundColor: AppColors.surfaceSubtle,
                child: Icon(Icons.business_outlined, color: _blue),
              ),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, style: const TextStyle(fontWeight: FontWeight.bold, color: _ink)),
                const SizedBox(height: 4),
                Text('رقم المشروع: ${code.trim().isEmpty ? '—' : code}', style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
              ])),
              _badge(active ? 'نشط' : 'غير نشط', active),
            ]),
            const SizedBox(height: 12),
            Text('المدير: ${(data['managerName'] ?? '').toString().trim().isEmpty ? 'غير معين' : data['managerName']}', style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
            if (location.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(location, style: const TextStyle(color: AppColors.textSecondary, fontSize: 12))),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: boqCount > 0
                    ? AppColors.success.withValues(alpha: 0.08)
                    : AppColors.primary.withValues(alpha: 0.07),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Icon(
                    boqCount > 0 ? Icons.table_chart_outlined : Icons.upload_file_outlined,
                    size: 16,
                    color: boqCount > 0 ? AppColors.success : _blue,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      boqCount > 0
                          ? 'البنود المستوردة: $boqCount بند'
                              '${boqTotal > 0 ? ' • الإجمالي: ${ProjectCosts.formatNumber(boqTotal)}' : ''}'
                              '${boqFile.isNotEmpty ? ' ($boqFile)' : ''}'
                          : 'لم يُستورد ملف إكسل للبنود بعد — اضغط لاستيراد البنود',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: boqCount > 0 ? AppColors.success : _blue,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 22),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ElevatedButton.icon(
                  onPressed: () => _openBoqImport(
                    context,
                    projectId: doc.id,
                    projectName: name,
                    projectCode: code,
                  ),
                  icon: const Icon(Icons.upload_file_outlined, size: 18),
                  label: Text(
                    boqCount > 0
                        ? 'بنود المشروع واستيراد ملف ($boqCount بند)'
                        : 'استيراد ملف بنود المشروع (أي ملف)',
                  ),
                ),
                TextButton.icon(
                  onPressed: () => showDialog<void>(
                    context: context,
                    barrierDismissible: false,
                    builder: (_) => ProjectFormDialog(projectId: doc.id, existingData: data),
                  ),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('تعديل'),
                ),
                TextButton.icon(
                  onPressed: () => confirmDeleteProject(context, doc.id, data),
                  style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text('حذف'),
                ),
              ],
            ),
          ]),
        ),
      ),
    );
  }

  Widget _userCard(Map<String, dynamic> data) {
    final active = data['active'] != false;
    final role = AppRoles.label(data['role']?.toString());
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration(),
      child: Row(children: [
        const CircleAvatar(
          backgroundColor: AppColors.surfaceSubtle,
          child: Icon(Icons.person_outline, color: _blue),
        ),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text((data['name'] ?? data['username'] ?? 'مستخدم بدون اسم').toString(), style: const TextStyle(fontWeight: FontWeight.bold, color: _ink)),
          const SizedBox(height: 4),
          Text(role, style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
        ])),
        _badge(active ? 'نشط' : 'معطل', active),
      ]),
    );
  }

  Widget _badge(String label, bool active) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: active ? AppColors.success.withValues(alpha: 0.10) : AppColors.surfaceSubtle, borderRadius: BorderRadius.circular(20)),
        child: Text(label, style: TextStyle(color: active ? AppColors.success : AppColors.textSecondary, fontSize: 11, fontWeight: FontWeight.bold)),
      );

  Widget _tool(BuildContext context, IconData icon, String title, VoidCallback onPressed) => OutlinedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 19),
        label: Text(title),
        style: OutlinedButton.styleFrom(backgroundColor: AppColors.surface, padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16)),
      );

  /// أيقونة طلب تجاوز (كمية/وقت): تُظهر عدد الطلبات المعلّقة في
  /// مشاريع محافظتك، وتفتح صفحة البت فيها.
  Widget _approvalCard(
    BuildContext context, {
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    required String kind,
  }) =>
      StreamBuilder<List<ItemApproval>>(
        stream: ItemApprovals.stream(
          access: _access,
          kind: kind,
          status: ApprovalStatus.pending,
        ),
        builder: (context, snapshot) {
          final bool loading = !snapshot.hasData;
          final int pending = snapshot.data?.length ?? 0;
          final Widget badge = loading
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: pending > 0
                        ? color.withValues(alpha: 0.14)
                        : AppColors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '$pending',
                    style: TextStyle(
                      color: pending > 0 ? color : AppColors.textSecondary,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                );
          return Material(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(20),
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => _push(
                context,
                ApprovalsPage(
                  kind: kind,
                  projectIds: _access.projectIds.toList(),
                  access: _access,
                ),
              ),
              child: Container(
                width: 320,
                padding: const EdgeInsets.all(16),
                decoration: _cardDecoration(),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.09),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(icon, color: color),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              color: _ink,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            subtitle,
                            style: const TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    badge,
                    const SizedBox(width: 4),
                    const Icon(Icons.chevron_left, color: AppColors.textLight),
                  ],
                ),
              ),
            ),
          );
        },
      );

  Widget _loading() => const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));

  Widget _notice(String text, IconData icon) => Container(
        padding: const EdgeInsets.all(20), decoration: _cardDecoration(),
        child: Row(children: [Icon(icon, color: AppColors.textLight), const SizedBox(width: 12), Expanded(child: Text(text, style: const TextStyle(color: AppColors.textSecondary)))]),
      );

  BoxDecoration _cardDecoration() => BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
      );
}

class _Stat {
  const _Stat(this.label, this.value, this.icon, this.color);
  final String label;
  final String value;
  final IconData icon;
  final Color color;
}

/// لا تقرأ المجموعة كاملة لحساب الإحصاءات إلا بطلب المستخدم.
class _DeferredStatistics extends StatefulWidget {
  const _DeferredStatistics({required this.label, required this.builder});

  final String label;
  final WidgetBuilder builder;

  @override
  State<_DeferredStatistics> createState() => _DeferredStatisticsState();
}

class _DeferredStatisticsState extends State<_DeferredStatistics>
    with AutomaticKeepAliveClientMixin {
  bool _show = false;

  @override
  bool get wantKeepAlive => _show;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_show) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: widget.builder(context),
      );
    }
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
        onPressed: () {
          setState(() => _show = true);
          updateKeepAlive();
        },
        icon: const Icon(Icons.bar_chart),
        label: Text(widget.label),
      ),
    );
  }
}
