import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../core/services/project_access.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/admin_daily_summary.dart';
import '../../core/widgets/app_widgets.dart';
import 'admin_totals_report_page.dart';

// =============================================================
// اختيار مشروع ثم فتح تقرير الصرف أو الإنجاز
// =============================================================
// تُفتح من:
//   • «التقرير اليومي»  بلوحة المشرف الرئيسي  → مع اختيار تاريخ
//   • «التقرير التراكمي» بلوحة المشرف الرئيسي  → بلا تاريخ (كل الفترات)
//
// الخطوات كما طُلب:
//   1) تظهر المشاريع ويُختار المشروع.
//   2) تظهر أيقونتان: «كم صرف المشروع» و«كم أنجز المشروع».
//   3) في التقرير اليومي يُختار التاريخ كذلك قبل فتح التقرير.
//
// التقريران يفتحان [AdminTotalsReportPage] بنوعه المناسب، فيرث كل تقرير
// نموذج التقرير اليومي وطباعته المستقلة، ومعه التصفية على المشروع المختار.
// =============================================================

/// هل هذا التقرير تراكمي (كل الفترات) أم يومي (بتاريخ محدد)؟
enum AdminProjectReportScope { daily, cumulative }

class AdminProjectReportPickerPage extends StatefulWidget {
  const AdminProjectReportPickerPage({
    super.key,
    this.scope = AdminProjectReportScope.daily,
    this.initialProjectId,
  });

  final AdminProjectReportScope scope;

  /// اختيار مبدئي (اختياري) لمشروع محدد.
  final String? initialProjectId;

  @override
  State<AdminProjectReportPickerPage> createState() =>
      _AdminProjectReportPickerPageState();
}

class _AdminProjectReportPickerPageState
    extends State<AdminProjectReportPickerPage> {
  late DateTime _date;
  late Stream<List<_ReportProject>> _stream;
  String? _projectId;

  bool get _cumulative => widget.scope == AdminProjectReportScope.cumulative;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _date = DateTime(now.year, now.month, now.day);
    _projectId = widget.initialProjectId;
    _stream = _watch();
  }

  /// بثّ مباشر لنفس قائمة المشاريع المسموحة: أي مشروع يُضاف أو
  /// يُسمّى يظهر هنا فورًا دون إعادة فتح الصفحة.
  Stream<List<_ReportProject>> _watch() async* {
    // تقارير المحافظة فقط: نحسب المشاريع المسموحة أولًا ثم نقيّد القائمة.
    // المشرف الرئيسي العام يرى كل المشاريع.
    final access = await ProjectAccess.resolve();
    if (!access.isResolved || !access.scope.isValid) {
      throw StateError('تعذر التحقق من نطاق المحافظة والمشاريع.');
    }

    try {
      yield* access
          .projectsStream(FirebaseFirestore.instance.collection('projects'))
          .map((documents) {
        // projectsStream نفسه يستخدم governorateId أو projectIds في
        // Firestore ويعيد المستندات المصرّح بها فقط.
        final projects = <_ReportProject>[
          for (final doc in documents)
            _ReportProject(
              id: doc.id,
              name: _text(doc.data()['name'] ?? doc.data()['projectName'],
                  'مشروع بدون اسم'),
              code: _text(doc.data()['code']),
              district: _text(doc.data()['districtName']),
              governorate: _text(doc.data()['governorateName']),
            ),
        ];
        projects.sort((a, b) {
          final byCode = a.code.compareTo(b.code);
          return byCode != 0 ? byCode : a.name.compareTo(b.name);
        });
        return projects;
      }).handleError((Object error) {
        throw StateError('تعذر تحميل المشاريع: $error');
      });
    } catch (error) {
      if (error is StateError) rethrow;
      throw StateError('تعذر تحميل المشاريع: $error');
    }
  }

  static String _text(dynamic value, [String fallback = '']) {
    final text = (value ?? '').toString().trim();
    return text.isEmpty ? fallback : text;
  }

  void _reload() => setState(() => _stream = _watch());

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

  void _open(AdminTotalsReportKind kind) {
    final projectId = _projectId;
    if (projectId == null) return;
    Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => AdminTotalsReportPage(
          projectIds: <String>[projectId],
          // التقرير التراكمي يفتح كل الفترات؛ اليومي يفتح تاريخًا محددًا.
          initialDate: _cumulative ? null : _date,
          kind: kind,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = _cumulative ? 'التقارير التراكمية' : 'التقارير اليومية';
    return AppScaffold(
      title: title,
      showBackButton: true,
      actions: <Widget>[
        if (!_cumulative)
          IconButton(
            tooltip: 'تغيير تاريخ التقرير',
            icon: const Icon(Icons.event_outlined),
            onPressed: _pickDate,
          ),
        IconButton(
          tooltip: 'تحديث',
          icon: const Icon(Icons.refresh),
          onPressed: _reload,
        ),
      ],
      child: StreamBuilder<List<_ReportProject>>(
        stream: _stream,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return AppError(
              message: '${snapshot.error}',
              onRetry: _reload,
            );
          }
          if (!snapshot.hasData) {
            return const AppLoading(message: 'جاري تحميل المشاريع...');
          }
          final projects = snapshot.data!;
          if (projects.isEmpty) {
            return const AppEmpty(
              message: 'لا توجد مشاريع مسجَّلة لعرض تقاريرها.',
            );
          }
          return _buildBody(context, projects);
        },
      ),
    );
  }

  Widget _buildBody(BuildContext context, List<_ReportProject> projects) {
    // مشروع محدد مسبقًا وغير موجود في القائمة: تعامل معه كلا اختيار.
    final matches = projects.where((project) => project.id == _projectId);
    final _ReportProject? selected = matches.isEmpty ? null : matches.first;

    return AppPage(
      maxWidth: 980,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AppPageHeader(
            title: _cumulative ? 'اختر المشروع والتقرير' : 'اختر المشروع والتاريخ',
            subtitle: _cumulative
                ? 'اختر المشروع ثم اختر تقرير «كم صرف» أو «كم أنجز» لإجمالي '
                    'كل الفترات، بنموذج التقرير اليومي مع معاينة وطباعة PDF.'
                : 'اختر المشروع وتاريخ التقرير ثم اختر «كم صرف المشروع» أو '
                    '«كم أنجز المشروع»، بنموذج التقرير اليومي مع معاينة '
                    'وطباعة PDF.',
            icon: Icons.assessment_outlined,
          ),
          AppSpacing.verticalLg,

          // 1) اختيار المشروع
          _PickerCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text('المشروع', style: AppTextStyles.cardTitle),
                AppSpacing.verticalSm,
                DropdownButtonFormField<String>(
                  initialValue: selected?.id,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'اختر المشروع',
                    prefixIcon: Icon(Icons.domain_outlined),
                  ),
                  hint: const Text('لم يُختر مشروع بعد'),
                  items: <DropdownMenuItem<String>>[
                    for (final project in projects)
                      DropdownMenuItem<String>(
                        value: project.id,
                        child: Text(
                          _label(project),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (value) => setState(() => _projectId = value),
                ),
                if (selected != null && _meta(selected).isNotEmpty) ...<Widget>[
                  AppSpacing.verticalXs,
                  Text(_meta(selected), style: AppTextStyles.small),
                ],
              ],
            ),
          ),

          // 2) اختيار التاريخ (التقرير اليومي فقط)
          if (!_cumulative) ...<Widget>[
            AppSpacing.verticalMd,
            _PickerCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text('تاريخ التقرير', style: AppTextStyles.cardTitle),
                  AppSpacing.verticalSm,
                  OutlinedButton.icon(
                    onPressed: _pickDate,
                    icon: const Icon(Icons.event_outlined, size: 18),
                    label: Text(_dateText),
                  ),
                  AppSpacing.verticalXs,
                  Text(
                    'يُطبَّق التاريخ على تقريري الصرف والإنجاز معًا، ويمكن '
                    'تغييره لاحقًا من داخل التقرير.',
                    style: AppTextStyles.small,
                  ),
                ],
              ),
            ),
          ],

          // 3) التقريران المستقلان
          AppSpacing.verticalLg,
          AppResponsiveGrid(
            minItemWidth: 260,
            spacing: 12,
            children: <Widget>[
              _ReportActionCard(
                title: _cumulative ? 'كم صرف — تراكمي' : 'كم صرف المشروع',
                subtitle: _cumulative
                    ? 'حركة الصرف والرصيد التراكمي والمقارنة بالمخطط لكل '
                        'الفترات، والأقسام الستة ومصادر الصرف، مع طباعة PDF'
                    : 'حركة صرف يوم ${_dateText} والرصيد التراكمي والمقارنة '
                        'بالمخطط، والأقسام الستة ومصادر الصرف، مع طباعة PDF',
                icon: Icons.payments_outlined,
                color: AppColors.danger,
                onTap: selected == null
                    ? null
                    : () => _open(AdminTotalsReportKind.spend),
              ),
              _ReportActionCard(
                title: _cumulative ? 'كم أنجز — تراكمي' : 'كم أنجز المشروع',
                subtitle: _cumulative
                    ? 'الكميات المنفذة ونسب الإنجاز التراكمية لكل بند '
                        'ومشروع، والأعمال والعمالة والمعدات والمواد'
                    : 'الكميات المنفذة يوم ${_dateText} ونسب الإنجاز لكل بند، '
                        'والأعمال والعمالة والمعدات والمواد',
                icon: Icons.trending_up_outlined,
                color: AppColors.success,
                onTap: selected == null
                    ? null
                    : () => _open(AdminTotalsReportKind.progress),
              ),
            ],
          ),

          if (selected == null) ...<Widget>[
            AppSpacing.verticalMd,
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.info.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: AppColors.info.withValues(alpha: 0.25),
                ),
              ),
              child: Row(
                children: <Widget>[
                  const Icon(Icons.info_outline, size: 18,
                      color: AppColors.info),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'اختر المشروع أولًا لتُفتح تقارير «كم صرف» و«كم أنجز» '
                      'لهذا المشروع.',
                      style: AppTextStyles.small,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// نفس تنسيق بقية التقارير: 2026/12/13.
  String get _dateText => AdminDailySummary.formatDate(_date);

  String _label(_ReportProject project) =>
      project.code.isEmpty ? project.name : '${project.code} — ${project.name}';

  String _meta(_ReportProject project) => <String>[
        if (project.district.isNotEmpty) 'مديرية ${project.district}',
        if (project.governorate.isNotEmpty) project.governorate,
      ].join(' • ');
}

/// بطاقة تغلّف اختيارًا (مشروع أو تاريخ) بنفس شكل بقية الصفحات.
class _PickerCard extends StatelessWidget {
  const _PickerCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => AppCard(
        padding: const EdgeInsets.all(16),
        child: child,
      );
}

/// بطاقة تقرير قابلة للنقر، وتُعطَّل بتعتيم واضح حتى يختار المستخدم مشروعًا.
class _ReportActionCard extends StatelessWidget {
  const _ReportActionCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final bool enabled = onTap != null;
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: AppCard(
        onTap: onTap,
        padding: const EdgeInsets.all(18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(icon, size: 30, color: color),
            ),
            AppSpacing.verticalMd,
            Text(
              title,
              textAlign: TextAlign.center,
              style: AppTextStyles.cardTitle,
            ),
            AppSpacing.verticalXs,
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: AppTextStyles.bodySecondary,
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
