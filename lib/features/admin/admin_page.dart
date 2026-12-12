import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/constants/roles.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/widgets/app_widgets.dart';
import 'daily_reports_page.dart';
import '../assignment/daily_cost_pdf_page.dart';
import 'department_users_page.dart';
import 'districts_page.dart';
import 'governorates_page.dart';
import 'issues_page.dart';
import 'need_requests_page.dart';
import '../assignment/project_site_photos_page.dart';
import 'org_chart_page.dart';

// ============================================================
// لوحة المشرف الرئيسي (المدير) — صفحة نظيفة
// ============================================================
//
// قاعدة النظام المعتمدة: المشرف الرئيسي ينشئ فقط
// • البيانات الجغرافية: المحافظات والمديريات.
// • حسابات رؤساء الإدارات الثلاثة: مدير إدارة المشاريع،
//   مدير إدارة الحركة، والمدير المالي
//   (AppRoles.creatableBy(generalManager) = أبناؤه المباشرون).
//
// وبقية المستخدمين تنشئهم إداراتهم من صفحاتها:
// • مدير إدارة المشاريع: المشروع ومهندسه ومدير التكلفة والإنتاج
//   ومشرف المشروع والبنود والمواد (ProjectsDeptDashboardPage).
// • مدير إدارة الحركة: المحروقات والورشة ومراقب الحركة
//   والمعدات (MovementDashboardPage).
// • المدير المالي: المحاسب، ثم السندات والصندوق والقيود
//   (AccountantPage / AccountingDashboardPage).
//
// لذلك لا توجد هنا أدوات مشاريع أو مستخدمين عامين أو بنود
// أو مواد أو معدات — تبقى فقط: المحافظات والمديريات،
// إدارة المديرين الثلاثة، والهيكل الإداري (عرض فقط حتى لا
// يكون بابًا خلفيًا لإنشاء الحسابات)، وإحصائيات عامة.
// ============================================================

class AdminPage extends StatefulWidget {
  const AdminPage({super.key});

  @override
  State<AdminPage> createState() => _AdminPageState();
}

class _AdminPageState extends State<AdminPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  late Map<String, Future<int>> _stats;

  @override
  void initState() {
    super.initState();
    _loadStats();
  }

  void _loadStats() {
    _stats = <String, Future<int>>{
      'governorates': _count('governorates'),
      'districts': _count('districts'),
      'projects': _count('projects'),
      'users': _count('users'),
    };
  }

  Future<int> _count(String collection) async {
    // لا نحمّل كل الوثائق لمجرد إظهار رقم على لوحة البداية؛
    // قراءة مجموعة كبيرة عند فشل العدّ المجمّع كانت تؤخر الصفحة كثيراً.
    final aggregate = await _firestore.collection(collection).count().get();
    return aggregate.count ?? 0;
  }

  Future<void> _refresh() async {
    setState(_loadStats);
    try {
      await Future.wait(_stats.values);
    } catch (_) {
      // تعرض كل بطاقة خطأها في مكانها.
    }
  }

  Future<void> _logout() async {
    await FirebaseAuth.instance.signOut();
    if (!mounted) return;
    Navigator.of(context).pushNamedAndRemoveUntil('/', (route) => false);
  }

  void _push(Widget page) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => page),
    );
  }

  // ==========================================================
  // عناصر الواجهة
  // ==========================================================

  Widget _section(String title) {
    final IconData icon = switch (title) {
      'إحصائيات عامة' => Icons.insights_rounded,
      'المتابعة والتقارير' => Icons.track_changes_rounded,
      'البيانات الجغرافية' => Icons.map_outlined,
      'مديرو الإدارات' => Icons.groups_2_outlined,
      'مسار الإدارة المالية' => Icons.account_balance_wallet_outlined,
      _ => Icons.account_tree_outlined,
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 24, 2, 12),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 19, color: AppColors.primary),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(title, style: AppTextStyles.sectionTitle),
          ),
        ],
      ),
    );
  }

  Widget _welcomeCard() {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [AppColors.primaryDark, AppColors.primary, Color(0xFF28629B)],
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.16),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(17),
              border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
            ),
            child: const Icon(
              Icons.admin_panel_settings_rounded,
              color: Colors.white,
              size: 29,
            ),
          ),
          const SizedBox(width: 16),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'مرحباً بك في لوحة الإدارة',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 21,
                    height: 1.4,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SizedBox(height: 7),
                Text(
                  'إدارة البيانات الجغرافية، متابعة المشاريع، والتقارير '
                  'التشغيلية من مساحة عمل واحدة.',
                  style: TextStyle(
                    color: Color(0xDFFFFFFF),
                    fontSize: 13,
                    height: 1.7,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _tile({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return AppCard(
      padding: EdgeInsets.zero,
      onTap: onTap,
      child: ListTile(
        contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 10, 16, 10),
        minLeadingWidth: 48,
        leading: Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            color: AppColors.primary.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(icon, color: AppColors.primary, size: 22),
        ),
        title: Text(title, style: AppTextStyles.cardTitle),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(subtitle, style: AppTextStyles.bodySecondary),
        ),
        trailing: Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: AppColors.surfaceSubtle,
            borderRadius: BorderRadius.circular(11),
          ),
          child: const Icon(
            Icons.chevron_left_rounded,
            size: 21,
            color: AppColors.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _tileGrid(List<Widget> tiles) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 760 ? 2 : 1;
        final width = columns == 2
            ? (constraints.maxWidth - 12) / 2
            : constraints.maxWidth;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final tile in tiles) SizedBox(width: width, child: tile),
          ],
        );
      },
    );
  }

  Widget _statCard({
    required IconData icon,
    required String label,
    required Future<int> future,
  }) {
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(icon, color: AppColors.accent, size: 21),
          ),
          const SizedBox(height: 14),
          FutureBuilder<int>(
            future: future,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const Text('—', style: AppTextStyles.statisticNumber);
              }
              return Text(
                snapshot.hasData ? '${snapshot.data}' : '…',
                style: AppTextStyles.statisticNumber,
              );
            },
          ),
          const SizedBox(height: 3),
          Text(label, style: AppTextStyles.bodySecondary),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final horizontalGutter = screenWidth > 1240
        ? (screenWidth - 1200) / 2
        : 20.0;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('المشرف الرئيسي'),
          centerTitle: true,
          actions: <Widget>[
            IconButton(
              tooltip: 'تحديث الإحصائيات',
              icon: const Icon(Icons.refresh),
              onPressed: _refresh,
            ),
            IconButton(
              tooltip: 'تسجيل الخروج',
              icon: const Icon(Icons.logout),
              onPressed: _logout,
            ),
          ],
        ),
        body: ListView(
          padding: EdgeInsets.fromLTRB(
            horizontalGutter,
            24,
            horizontalGutter,
            36,
          ),
          children: <Widget>[
            _welcomeCard(),
            const SizedBox(height: 12),
            AppCard(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.info_outline_rounded,
                    color: AppColors.info,
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'تنشئ من هنا المحافظات والمديريات وحسابات مديري '
                      'الإدارات الثلاثة. أما بقية المستخدمين والأعمال '
                      'فتُدار من صفحات إداراتهم.',
                      style: AppTextStyles.bodySecondary,
                    ),
                  ),
                ],
              ),
            ),
            _section('إحصائيات عامة'),
            LayoutBuilder(
              builder: (context, constraints) {
                final int columns =
                    (constraints.maxWidth / 160).floor().clamp(1, 4).toInt();
                const double spacing = 12;
                final double width =
                    (constraints.maxWidth - spacing * (columns - 1)) / columns;
                final List<Widget> cards = <Widget>[
                  _statCard(
                    icon: Icons.map_outlined,
                    label: 'المحافظات',
                    future: _stats['governorates']!,
                  ),
                  _statCard(
                    icon: Icons.location_city_outlined,
                    label: 'المديريات',
                    future: _stats['districts']!,
                  ),
                  _statCard(
                    icon: Icons.apartment_outlined,
                    label: 'المشاريع',
                    future: _stats['projects']!,
                  ),
                  _statCard(
                    icon: Icons.people_outline,
                    label: 'المستخدمون',
                    future: _stats['users']!,
                  ),
                ];
                return Wrap(
                  spacing: spacing,
                  runSpacing: spacing,
                  children: cards
                      .map((c) => SizedBox(width: width, child: c))
                      .toList(),
                );
              },
            ),
            _section('المتابعة والتقارير'),
            _tileGrid([
              _tile(
                icon: Icons.report_problem_outlined,
                title: 'الإشكاليات',
                subtitle: 'متابعة ومعالجة إشكاليات ومعوقات المشاريع',
                onTap: () => _push(const IssuesPage()),
              ),
              _tile(
                icon: Icons.assignment_turned_in_outlined,
                title: 'طلبات الاحتياج',
                subtitle: 'مراجعة واعتماد طلبات الاحتياج للمشاريع',
                onTap: () => _push(const NeedRequestsPage()),
              ),
              _tile(
                icon: Icons.assessment_outlined,
                title: 'تقارير يومية',
                subtitle: 'كم صرف المشروع • كم أنجز المشروع',
                onTap: () => _push(const DailyCostProjectPage()),
              ),
              _tile(
                icon: Icons.stacked_line_chart_outlined,
                title: 'التقرير التراكمي',
                subtitle: 'إجمالي الصرف والإنجاز لكل الفترات',
                onTap: () => _push(const DailyReportsPage(cumulative: true)),
              ),
              _tile(
                icon: Icons.photo_library_outlined,
                title: 'صور المشاريع اليومية',
                subtitle:
                    'استعراض صور المواقع المرفوعة بتاريخ اليوم أو حسب التاريخ',
                onTap: () => _push(
                  const ProjectSitePhotosPage(canUpload: false),
                ),
              ),
            ]),
            _section('البيانات الجغرافية'),
            _tileGrid([
              _tile(
                icon: Icons.map_outlined,
                title: 'المحافظات',
                subtitle: 'إنشاء المحافظات وإدارتها',
                onTap: () => _push(const GovernoratesPage()),
              ),
              _tile(
                icon: Icons.location_city_outlined,
                title: 'المديريات',
                subtitle: 'إنشاء المديريات وربطها بمحافظاتها',
                onTap: () => _push(const DistrictsPage()),
              ),
            ]),
            _section('مديرو الإدارات'),
            _tile(
              icon: Icons.supervisor_account_outlined,
              title: 'مديرو الإدارات الثلاثة',
              subtitle:
                  'مدير إدارة المشاريع • مدير إدارة الحركة • المدير المالي\n'
                  'المدير المالي ينشئ بدوره المحاسب ويحدد له مشروعه، '
                  'فيدير سندات ذلك المشروع وصندوقه وقيوده',
              onTap: () => _push(
                DepartmentUsersPage(
                  title: 'مديرو الإدارات',
                  subtitle:
                      'حسابات رؤساء الإدارات الثلاثة فقط. كل رئيس إدارة '
                      'بعدها ينشئ مستخدمي إدارته من صفحته.',
                  roles: AppRoles.creatableBy(AppRoles.generalManager),
                ),
              ),
            ),
            _section('مسار الإدارة المالية'),
            _financeChainCard(),
            _section('الهيكل والتنظيم'),
            _tile(
              icon: Icons.account_tree_outlined,
              title: 'الهيكل الإداري',
              subtitle:
                  'عرض المناصب وشاغليها (إنشاء الحسابات من صفحات الإدارات)',
              onTap: () => _push(const OrgChartPage(readOnly: true)),
            ),
          ],
        ),
      ),
    );
  }

  // ==========================================================
  // مسار الإدارة المالية: المشرف ← المدير المالي ← المحاسب
  // ==========================================================

  Widget _financeChainCard() {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 5),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: const <Widget>[
                Icon(Icons.account_balance, size: 20),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'الإدارة المالية: من ينشئ مَن، ومن يدخل ماذا',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _financeStep(
              number: '1',
              icon: Icons.admin_panel_settings,
              title: 'المشرف الرئيسي ينشئ المدير المالي',
              text: 'من قسم «مديرو الإدارات الثلاثة» أعلاه (الاسم + '
                  'الهاتف + اسم المستخدم + كلمة السر).',
            ),
            _financeStep(
              number: '2',
              icon: Icons.person_add_alt_1,
              title: 'المدير المالي ينشئ محاسبًا لكل مشروع وحسابات الإدارة المالية',
              text: 'يدخل بلوحته فينشئ محاسبًا لكل مشروع، ويدير حسابات: '
                  'مشتريات مركزية، المخازن، والحسابات والمراجعة.',
            ),
            _financeStep(
              number: '3',
              icon: Icons.receipt_long,
              title: 'المحاسب مسؤول عن أعمال مشروعه',
              text: 'سندات الصرف وسندات القبض، والصندوق ورصيده، '
                  'والقيود اليومية — كلها في حدود مشروعه — وكل سند '
                  'يُرحَّل تلقائيًا إلى قيد يومية متوازن.',
            ),
          ],
        ),
      ),
    );
  }

  Widget _financeStep({
    required String number,
    required IconData icon,
    required String title,
    required String text,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          CircleAvatar(
            radius: 13,
            child: Text(
              number,
              style: const TextStyle(fontSize: 12),
            ),
          ),
          const SizedBox(width: 10),
          Icon(icon, size: 18, color: Colors.black54),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  text,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Colors.black54,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
