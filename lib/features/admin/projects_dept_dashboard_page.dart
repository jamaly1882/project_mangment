import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/constants/roles.dart';
import '../../core/services/governorate_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_widgets.dart';
import 'department_users_page.dart';
import 'final_statement_page.dart';
import 'interim_statement_page.dart';
import 'project_boq_import_page.dart';
import 'projects_page.dart';
import 'sectors_page.dart';

/// لوحة مدير إدارة المشاريع.
///
/// الهيكل الجديد: تبقى «القطاعات» كما هي، وتُستبدل بقية الأقسام
/// (طلبات التجاوز والإحصاءات والأدوات وقوائم المعاينة) بست أيقونات:
///   • إضافة مشروع: يفتح نموذج إنشاء مشروع جديد مباشرة.
///   • إضافة مستخدم: يفتح صفحة مستخدمي الإدارة على نموذج الإنشاء.
///   • إضافة بنود المشروع: اختيار المشروع ثم استيراد ملف إكسل بنوده.
///   • عرض المشاريع: قائمة مشاريع المحافظة، والضغط على مشروع يعرض بنوده فقط.
///   • مستخلص نهائي: اختيار المشروع ثم إظهار ملف المخالصة الختامية
///     (جدول البنود والبدلات والمستحق) مع طباعته PDF.
///   • مستخلص جاري: اختيار المشروع ثم إعداد جداول قياس الأعمال
///     المنفذة (المقاطع والأبعاد والإجمالي) وطباعتها PDF.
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

  @override
  void initState() {
    super.initState();
    _loadScope();
  }

  Future<void> _loadScope() async {
    final scope = await GovernorateScope.current();
    if (!mounted) return;
    setState(() => _scope = scope);
  }

  void _push(BuildContext context, Widget page) {
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));
  }

  /// صفحة «عرض المشاريع»: مقيّدة بمحافظة الحساب، والضغط على المشروع
  /// يعرض بنوده فقط (للقراءة) دون استيراد أو إضافة مشروع.
  ProjectsPage _projectsPage() => ProjectsPage(
        governorateId: _scope.isScoped ? _scope.governorateId : null,
        governorateName: _scope.isScoped ? _scope.governorateName : null,
        showExcelImport: false,
        viewItemsOnly: true,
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

  DepartmentUsersPage _usersPage({bool openAddOnStart = false}) =>
      DepartmentUsersPage(
        title: 'مستخدمو إدارة المشاريع',
        subtitle: 'حسابات إدارتك فقط وربط مشرفي المشاريع بمشاريعهم.',
        roles: AppRoles.creatableBy(AppRoles.projectsDeptManager),
        openAddOnStart: openAddOnStart,
      );

  /// إضافة مشروع جديد مباشرة من نموذج الإنشاء.
  Future<void> _addProject(BuildContext context) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ProjectFormDialog(
        governorateId: _scope.isScoped ? _scope.governorateId : null,
        governorateName: _scope.isScoped ? _scope.governorateName : null,
      ),
    );
  }

  /// اختيار مشروع ثم استيراد ملف إكسل لبنوده.
  Future<void> _chooseProjectForBoqImport(BuildContext context) async {
    List<QueryDocumentSnapshot<Map<String, dynamic>>> projects;
    try {
      projects = await _scope
          .projectsQuery(FirebaseFirestore.instance.collection('projects'))
          .get()
          .then((snapshot) => snapshot.docs);
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تعذر تحميل المشاريع. تحقق من الاتصال والصلاحيات.'),
        ),
      );
      return;
    }

    if (!context.mounted) return;
    if (projects.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('لا توجد مشاريع بعد. أضف مشروعًا أولًا.')),
      );
      return;
    }

    final QueryDocumentSnapshot<Map<String, dynamic>>? selected =
        await showDialog<QueryDocumentSnapshot<Map<String, dynamic>>>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('اختر المشروع لاستيراد بنوده'),
          content: SizedBox(
            width: 460,
            height: 420,
            child: ListView.separated(
              itemCount: projects.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final doc = projects[index];
                final data = doc.data();
                final name = (data['name'] ?? 'مشروع بدون اسم').toString();
                final code = (data['code'] ?? '').toString().trim();
                return ListTile(
                  title: Text(name),
                  subtitle: Text(
                    code.isEmpty ? 'اضغط لاستيراد ملف بنود المشروع' : 'رقم: $code — اضغط لاستيراد ملف بنود المشروع',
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

    if (selected == null || !context.mounted) return;
    final data = selected.data();
    _openBoqImport(
      context,
      projectId: selected.id,
      projectName: (data['name'] ?? 'مشروع بدون اسم').toString(),
      projectCode: (data['code'] ?? '').toString(),
    );
  }

  /// اختيار مشروع ثم إظهار ملف «المستخلص النهائي» (المخالصة الختامية).
  Future<void> _chooseProjectForFinalStatement(BuildContext context) async {
    List<QueryDocumentSnapshot<Map<String, dynamic>>> projects;
    try {
      projects = await _scope
          .projectsQuery(FirebaseFirestore.instance.collection('projects'))
          .get()
          .then((snapshot) => snapshot.docs);
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تعذر تحميل المشاريع. تحقق من الاتصال والصلاحيات.'),
        ),
      );
      return;
    }

    if (!context.mounted) return;
    if (projects.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('لا توجد مشاريع بعد. أضف مشروعًا أولًا.')),
      );
      return;
    }

    final List<QueryDocumentSnapshot<Map<String, dynamic>>> sorted =
        List<QueryDocumentSnapshot<Map<String, dynamic>>>.from(projects)
          ..sort((a, b) => (a.data()['name'] ?? '')
              .toString()
              .compareTo((b.data()['name'] ?? '').toString()));

    final QueryDocumentSnapshot<Map<String, dynamic>>? selected =
        await showDialog<QueryDocumentSnapshot<Map<String, dynamic>>>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('اختر المشروع للمستخلص النهائي'),
          content: SizedBox(
            width: 460,
            height: 420,
            child: ListView.separated(
              itemCount: sorted.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final doc = sorted[index];
                final data = doc.data();
                final name = (data['name'] ?? 'مشروع بدون اسم').toString();
                final code = (data['code'] ?? '').toString().trim();
                return ListTile(
                  title: Text(name),
                  subtitle: Text(
                    code.isEmpty
                        ? 'اضغط لإظهار ملف المستخلص النهائي'
                        : 'رقم: $code — اضغط لإظهار ملف المستخلص النهائي',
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

    if (selected == null || !context.mounted) return;
    final data = selected.data();
    _push(
      context,
      FinalStatementPage(
        projectId: selected.id,
        projectName: (data['name'] ?? 'مشروع بدون اسم').toString(),
        projectCode: (data['code'] ?? '').toString(),
        governorateName: (data['governorateName'] ?? '')
            .toString()
            .trim(),
      ),
    );
  }

  /// اختيار مشروع ثم فتح المستخلص الجاري (جداول قياس الأعمال المنفذة).
  Future<void> _chooseProjectForInterimStatement(BuildContext context) async {
    List<QueryDocumentSnapshot<Map<String, dynamic>>> projects;
    try {
      projects = await _scope
          .projectsQuery(FirebaseFirestore.instance.collection('projects'))
          .get()
          .then((snapshot) => snapshot.docs);
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تعذر تحميل المشاريع. تحقق من الاتصال والصلاحيات.'),
        ),
      );
      return;
    }

    if (!context.mounted) return;
    if (projects.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('لا توجد مشاريع بعد. أضف مشروعًا أولًا.')),
      );
      return;
    }

    final List<QueryDocumentSnapshot<Map<String, dynamic>>> sorted =
        List<QueryDocumentSnapshot<Map<String, dynamic>>>.from(projects)
          ..sort((a, b) => (a.data()['name'] ?? '')
              .toString()
              .compareTo((b.data()['name'] ?? '').toString()));

    final QueryDocumentSnapshot<Map<String, dynamic>>? selected =
        await showDialog<QueryDocumentSnapshot<Map<String, dynamic>>>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('اختر المشروع للمستخلص الجاري'),
          content: SizedBox(
            width: 460,
            height: 420,
            child: ListView.separated(
              itemCount: sorted.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final doc = sorted[index];
                final data = doc.data();
                final name = (data['name'] ?? 'مشروع بدون اسم').toString();
                final code = (data['code'] ?? '').toString().trim();
                return ListTile(
                  title: Text(name),
                  subtitle: Text(
                    code.isEmpty
                        ? 'اضغط لإعداد جداول قياس الأعمال المنفذة'
                        : 'رقم: $code — اضغط لإعداد جداول قياس الأعمال',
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

    if (selected == null || !context.mounted) return;
    final data = selected.data();
    _push(
      context,
      InterimStatementPage(
        projectId: selected.id,
        projectName: (data['name'] ?? 'مشروع بدون اسم').toString(),
        projectCode: (data['code'] ?? '').toString(),
        governorateName: (data['governorateName'] ?? '')
            .toString()
            .trim(),
      ),
    );
  }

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
                // الأيقونات الأربع الرئيسية
                // ======================================================
                const Text(
                  'مهامك الرئيسية',
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                    color: _ink,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'أضف المشاريع والمستخدمين وبنود المشاريع، واعرض مشاريعك وبنودها المستوردة.',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 12),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final columns = constraints.maxWidth < 560 ? 1 : 2;
                    final width =
                        (constraints.maxWidth - (columns - 1) * 12) / columns;
                    final tiles = <Widget>[
                      SizedBox(
                        width: width,
                        child: _actionTile(
                          context,
                          icon: Icons.post_add_outlined,
                          color: _blue,
                          title: 'إضافة مشروع',
                          subtitle: 'إنشاء مشروع جديد بمحافظته وقطاعه وموقعه',
                          onTap: () => _addProject(context),
                        ),
                      ),
                      SizedBox(
                        width: width,
                        child: _actionTile(
                          context,
                          icon: Icons.person_add_outlined,
                          color: AppColors.success,
                          title: 'إضافة مستخدم',
                          subtitle: 'إنشاء حساب جديد لأحد أعضاء إدارتك',
                          onTap: () =>
                              _push(context, _usersPage(openAddOnStart: true)),
                        ),
                      ),
                      SizedBox(
                        width: width,
                        child: _actionTile(
                          context,
                          icon: Icons.upload_file_outlined,
                          color: AppColors.warning,
                          title: 'إضافة بنود المشروع',
                          subtitle:
                              'اختر المشروع ثم استورد ملف إكسل بنوده (اسم البند والوحدة والسعر)',
                          onTap: () => _chooseProjectForBoqImport(context),
                        ),
                      ),
                      SizedBox(
                        width: width,
                        child: _actionTile(
                          context,
                          icon: Icons.folder_copy_outlined,
                          color: AppColors.info,
                          title: 'عرض المشاريع',
                          subtitle: 'اضغط على المشروع لعرض بنوده فقط',
                          onTap: () => _push(context, _projectsPage()),
                        ),
                      ),
                      SizedBox(
                        width: width,
                        child: _actionTile(
                          context,
                          icon: Icons.request_quote_outlined,
                          color: AppColors.accent,
                          title: 'مستخلص نهائي',
                          subtitle:
                              'اختر المشروع لإظهار ملف المخالصة الختامية '
                              '(البنود والبدلات والمستحق) وطباعته PDF',
                          onTap: () =>
                              _chooseProjectForFinalStatement(context),
                        ),
                      ),
                      SizedBox(
                        width: width,
                        child: _actionTile(
                          context,
                          icon: Icons.square_foot_outlined,
                          color: AppColors.secondary,
                          title: 'مستخلص جاري',
                          subtitle:
                              'اختر المشروع لإعداد جداول قياس الأعمال '
                              'المنفذة (الأبعاد والإجمالي) وطباعتها PDF',
                          onTap: () =>
                              _chooseProjectForInterimStatement(context),
                        ),
                      ),
                    ];
                    return Wrap(spacing: 12, runSpacing: 12, children: tiles);
                  },
                ),
                const SizedBox(height: 28),
                // ======================================================
                // القطاعات (تبقى كما هي)
                // ======================================================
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
            'أنشئ المشاريع والمستخدمين، واستورد ملف إكسل لبنود كل مشروع (اسم البند والوحدة والسعر والإجمالي)، وأدر فريق العمل في مكان واحد.',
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

  /// أيقونة رئيسية في شبكة المهام.
  Widget _actionTile(
    BuildContext context, {
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) =>
      Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Container(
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
                const Icon(Icons.chevron_left, color: AppColors.textLight),
              ],
            ),
          ),
        ),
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
