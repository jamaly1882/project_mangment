import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_widgets.dart';
import 'daily_report_form_page.dart';
import 'daily_report_preview_page.dart';

/// خطوة «التقرير اليومي» لمشرف المشروع: يختار المشروع أولًا.
///
/// بعد الاختيار يُفتح **نموذج التقرير اليومي** مباشرةً بكل صفحاته
/// (الغلاف، جدول الكميات ونسب الإنجاز، الأعمال التفصيلية، العمالة والمعدات
/// والمواد، المحروقات والعاملون والصور) بدل الاكتفاء بتقرير الصرف.
///
/// تُفتح الصفحة نفسها من أيقونة «تقارير يومية» في لوحة المشرف الرئيسي
/// (المدير) مع [allProjects] لأن حسابه غير مسجَّل في إسنادات البنود، فيظهر
/// له كل المشاريع بنفس النموذج الذي يراه مشرف المشروع.
class DailyReportLauncherPage extends StatefulWidget {
  const DailyReportLauncherPage({
    super.key,
    this.projectIds = const <String>[],
    this.allProjects = false,
  });

  final List<String> projectIds;

  /// وضع المشرف الرئيسي: تُعرض كل المشاريع بدل مشاريع إسناد الحساب.
  final bool allProjects;

  @override
  State<DailyReportLauncherPage> createState() =>
      _DailyReportLauncherPageState();
}

class _DailyReportLauncherPageState extends State<DailyReportLauncherPage> {
  late Future<List<_ReportProject>> _future;
  late DateTime _date;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _date = DateTime(now.year, now.month, now.day);
    _future = _load();
  }

  /// اختيار تاريخ التقرير اليومي قبل فتح معاينة المشروع.
  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      helpText: 'تاريخ التقرير',
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child!,
      ),
    );
    if (picked == null) return;
    setState(() => _date = DateTime(picked.year, picked.month, picked.day));
  }

  Future<List<_ReportProject>> _load() async {
    final db = FirebaseFirestore.instance;
    final ids = widget.projectIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet();

    // المشرف الرئيسي: كل المشاريع، لأن حسابه غير مرتبط بإسنادات البنود.
    if (widget.allProjects && ids.isEmpty) {
      final snapshot = await db.collection('projects').get();
      final all = <_ReportProject>[];
      for (final doc in snapshot.docs) {
        final data = doc.data();
        all.add(_ReportProject(
          id: doc.id,
          name: _name(data),
          code: (data['code'] ?? '').toString().trim(),
          district: (data['districtName'] ?? '').toString().trim(),
          governorate: (data['governorateName'] ?? '').toString().trim(),
        ));
      }
      all.sort((a, b) => a.name.compareTo(b.name));
      return all;
    }

    // حسابات المشرفين: نستخرج المشاريع من إسنادات البنود إن لم تُمرَّر.
    if (ids.isEmpty) {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return const <_ReportProject>[];
      for (final collection in const <String>[
        'item_supervisors',
        'item_drivers',
      ]) {
        final field = collection == 'item_supervisors' ? 'supervisorId' : 'driverId';
        try {
          final snapshot = await db
              .collection(collection)
              .where(field, isEqualTo: uid)
              .get();
          ids.addAll(snapshot.docs
              .map((d) => d.data())
              .where((d) => d['active'] != false)
              .map((d) => (d['projectId'] ?? '').toString().trim())
              .where((id) => id.isNotEmpty));
        } catch (_) {
          // تجاهل: بعض الحسابات لا تملك إسنادات في هذا السجل.
        }
      }
    }

    if (ids.isEmpty) return const <_ReportProject>[];

    final projects = <_ReportProject>[];
    for (final id in ids) {
      try {
        final doc = await db.collection('projects').doc(id).get();
        if (!doc.exists) continue;
        final data = doc.data() ?? <String, dynamic>{};
        projects.add(_ReportProject(
          id: doc.id,
          name: _name(data),
          code: (data['code'] ?? '').toString().trim(),
          district: (data['districtName'] ?? '').toString().trim(),
          governorate: (data['governorateName'] ?? '').toString().trim(),
        ));
      } catch (_) {
        // مشروع محذوف أو غير متاح.
      }
    }
    projects.sort((a, b) => a.name.compareTo(b.name));
    return projects;
  }

  static String _name(Map<String, dynamic> data) {
    final name = (data['name'] ?? data['projectName'] ?? '').toString().trim();
    return name.isEmpty ? 'مشروع بدون اسم' : name;
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xfff3f5f8),
        appBar: AppBar(
          title: const AppBarBrandTitle('التقرير اليومي'),
          centerTitle: true,
          actions: <Widget>[
            IconButton(
              tooltip: 'تغيير تاريخ التقرير',
              icon: const Icon(Icons.event_outlined),
              onPressed: _pickDate,
            ),
          ],
        ),
        body: FutureBuilder<List<_ReportProject>>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('تعذر تحميل المشاريع:\n${snapshot.error}',
                          textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      TextButton(
                        onPressed: () => setState(() => _future = _load()),
                        child: const Text('إعادة المحاولة'),
                      ),
                    ],
                  ),
                ),
              );
            }
            final projects = snapshot.data ?? const <_ReportProject>[];
            if (projects.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    widget.allProjects
                        ? 'لا توجد مشاريع مسجَّلة لعرض تقاريرها.'
                        : 'لا توجد مشاريع مرتبطة بحسابك.\n'
                            'اطلب من مدير إدارة المشاريع إسناد بنود مشروع إليك أولًا.',
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }
            return ListView(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
              children: [
                AppPageHeader(
                  title: 'اختر المشروع',
                  subtitle:
                      'يُفتح نموذج التقرير اليومي كاملًا: الغلاف، جدول الكميات '
                      'ونسب الإنجاز، الأعمال التفصيلية، العمالة والمعدات '
                      'والمواد والمحروقات والصور، مع بيان التكاليف الفعلية '
                      'التي سجلها المشرف على البنود.',
                  icon: Icons.assessment_outlined,
                  trailing: OutlinedButton.icon(
                    onPressed: _pickDate,
                    icon: const Icon(Icons.event_outlined, size: 18),
                    label: Text(
                      _date.year.toString().padLeft(4, '0') +
                          '/' +
                          _date.month.toString().padLeft(2, '0') +
                          '/' +
                          _date.day.toString().padLeft(2, '0'),
                    ),
                  ),
                ),
                AppSpacing.verticalLg,
                for (final project in projects) ...[
                  _ProjectCard(
                    project: project,
                    onPreview: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => DailyReportPreviewPage(
                          projectId: project.id,
                          projectName: project.name,
                          date: _date,
                        ),
                      ),
                    ),
                    onCreate: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => DailyReportFormPage(
                          projectIds: <String>[project.id],
                          fixedProjectId: project.id,
                        ),
                      ),
                    ),
                  ),
                  AppSpacing.verticalMd,
                ],
                const SizedBox(height: 6),
                const Text(
                  '«معاينة النموذج» تعرض التقرير ببيانات المشروع الحالية مباشرةً '
                  'قبل تعبئته، و«تعبئة وحفظ» تفتح نموذج الإدخال اليومي.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ProjectCard extends StatelessWidget {
  const _ProjectCard({
    required this.project,
    required this.onPreview,
    required this.onCreate,
  });

  final _ReportProject project;
  final VoidCallback onPreview;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final subtitle = <String>[
      if (project.code.isNotEmpty) 'رقم المشروع: ${project.code}',
      if (project.district.isNotEmpty) 'مديرية ${project.district}',
      if (project.governorate.isNotEmpty) project.governorate,
    ].join(' • ');

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xffe2e8f0)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: const Color(0xffe8f0fb),
                  child: Icon(Icons.domain_outlined, color: AppColors.primary),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(project.name,
                          style: const TextStyle(
                              fontSize: 15, fontWeight: FontWeight.bold)),
                      if (subtitle.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(subtitle,
                            style: const TextStyle(
                                fontSize: 12, color: AppColors.textSecondary)),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onPreview,
                    icon: const Icon(Icons.preview_outlined, size: 18),
                    label: const Text('معاينة النموذج'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: onCreate,
                    icon: const Icon(Icons.edit_note_outlined, size: 18),
                    label: const Text('تعبئة وحفظ'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ReportProject {
  const _ReportProject({
    required this.id,
    required this.name,
    required this.code,
    required this.district,
    required this.governorate,
  });

  final String id;
  final String name;
  final String code;
  final String district;
  final String governorate;
}
