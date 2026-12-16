import '../../core/widgets/report_photo.dart';
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../../core/services/project_access.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_widgets.dart';
import 'daily_report_template_data.dart';
import 'daily_site_report_pdf.dart';

/// سجل التقارير اليومية المحفوظة؛ يفتح التقرير بصيغة عرض منظمة قابلة للطباعة.
class DailyReportArchivePage extends StatefulWidget {
  const DailyReportArchivePage({super.key, this.projectIds = const <String>[]});

  final List<String> projectIds;

  @override
  State<DailyReportArchivePage> createState() => _DailyReportArchivePageState();
}

class _DailyReportArchivePageState extends State<DailyReportArchivePage> {
  late Future<ProjectAccess> _accessFuture;

  @override
  void initState() {
    super.initState();
    _accessFuture = ProjectAccess.resolve(userProjectIds: widget.projectIds);
  }

  void _reloadAccess() {
    setState(() {
      _accessFuture = ProjectAccess.resolve(userProjectIds: widget.projectIds);
    });
  }

  DateTime? _date(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  String _dateText(DateTime? date) => date == null
      ? 'تاريخ غير محدد'
      : '${date.year}/${date.month.toString().padLeft(2, '0')}/${date.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ProjectAccess>(
      future: _accessFuture,
      builder: (context, accessSnapshot) {
        if (accessSnapshot.hasError) {
          return const AppScaffold(
            title: 'تقارير الموقع المحفوظة',
            child: AppError(message: 'تعذر التحقق من نطاق التقارير.'),
          );
        }
        if (!accessSnapshot.hasData) {
          return const AppScaffold(
            title: 'تقارير الموقع المحفوظة',
            child: AppLoading(message: 'جاري التحقق من نطاق المحافظة...'),
          );
        }
        final access = accessSnapshot.data!;
        final requested = widget.projectIds
            .map((id) => id.trim())
            .where((id) => id.isNotEmpty)
            .toSet();
        if (!access.isResolved ||
            !access.scope.isValid ||
            (!access.unrestricted && !access.projectIds.containsAll(requested))) {
          return AppScaffold(
            title: 'تقارير الموقع المحفوظة',
            child: AppError(
              message: 'تعذر التحقق من صلاحية عرض تقارير المشاريع.',
              onRetry: _reloadAccess,
            ),
          );
        }
        final Set<String>? allowed = requested.isNotEmpty
            ? requested
            : (access.unrestricted ? null : access.projectIds);

        return Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            appBar: AppBar(
              title: const AppBarBrandTitle('تقارير الموقع المحفوظة'),
              centerTitle: true,
              actions: <Widget>[
                IconButton(
                  tooltip: 'تحديث',
                  onPressed: _reloadAccess,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            body: StreamBuilder<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
              stream: access.recordsStream(
                FirebaseFirestore.instance.collection('daily_site_reports'),
              ),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting &&
                    !snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(
                    child: Text(
                      'تعذر تحميل التقارير:\n${snapshot.error}',
                      textAlign: TextAlign.center,
                    ),
                  );
                }
                final docs = (snapshot.data ??
                        <QueryDocumentSnapshot<Map<String, dynamic>>>[])
                    .where((doc) {
                      final projectId =
                          (doc.data()['projectId'] ?? '').toString().trim();
                      return projectId.isNotEmpty &&
                          (allowed == null || allowed.contains(projectId));
                    })
                    .toList()
                  ..sort((a, b) {
                    final ad = _date(a.data()['reportDate']) ?? DateTime(1970);
                    final bd = _date(b.data()['reportDate']) ?? DateTime(1970);
                    return bd.compareTo(ad);
                  });
                if (docs.isEmpty) {
                  return const Center(
                    child: Text('لا توجد تقارير موقع محفوظة بعد.'),
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.all(14),
                  itemCount: docs.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 9),
                  itemBuilder: (context, index) {
                    final doc = docs[index];
                    final data = doc.data();
                    return Card(
                      child: ListTile(
                        leading: const CircleAvatar(
                          backgroundColor: Color(0xffe8f0fb),
                          child: Icon(
                            Icons.description_outlined,
                            color: AppColors.primary,
                          ),
                        ),
                        title: Text(
                          (data['projectName'] ?? 'مشروع بدون اسم').toString(),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Text(
                          '${_dateText(_date(data['reportDate']))}  •  '
                          '${(data['photoUrls'] as List<dynamic>? ?? const []).length} صور',
                        ),
                        trailing: const Icon(Icons.chevron_left),
                        onTap: () => Navigator.push<void>(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => DailyReportOutputPage(
                              reportId: doc.id,
                              access: access,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        );
      },
    );
  }
}

/// عرض «نموذج التقرير الفني اليومي» بنفس جداول الملف المطبوع.
class DailyReportOutputPage extends StatefulWidget {
  const DailyReportOutputPage({
    super.key,
    required this.reportId,
    this.access,
  });

  final String reportId;
  final ProjectAccess? access;

  @override
  State<DailyReportOutputPage> createState() => _DailyReportOutputPageState();
}

class _DailyReportOutputPageState extends State<DailyReportOutputPage> {
  static const Duration _loadTimeout = Duration(seconds: 60);

  late Future<DailyReportTemplateData> _reportFuture;
  late Future<ProjectAccess> _accessFuture;

  @override
  void initState() {
    super.initState();
    _accessFuture = widget.access == null
        ? ProjectAccess.resolve()
        : Future<ProjectAccess>.value(widget.access!);
    _reportFuture = _loadWithTimeout();
  }

  @override
  void didUpdateWidget(covariant DailyReportOutputPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reportId != widget.reportId) {
      _reportFuture = _loadWithTimeout();
    }
  }

  Future<DailyReportTemplateData> _loadWithTimeout() =>
      _load().timeout(_loadTimeout);

  Future<DailyReportTemplateData> _load() async {
    final access = await _accessFuture;
    if (!access.isResolved || !access.scope.isValid) {
      throw StateError('تعذر التحقق من صلاحية التقرير');
    }
    final snapshot = await FirebaseFirestore.instance
        .collection('daily_site_reports')
        .doc(widget.reportId)
        .get();
    if (!snapshot.exists) throw StateError('التقرير غير موجود');
    final data = snapshot.data() ?? <String, dynamic>{};
    if (!access.allowsRecord(
      data['projectId']?.toString(),
      data['governorateId']?.toString(),
    )) {
      throw StateError('التقرير خارج نطاق المحافظة أو الإسناد');
    }
    return DailyReportTemplateData.load(data, widget.reportId);
  }

  void _retryLoad() {
    setState(() {
      _reportFuture = _loadWithTimeout();
    });
  }

  String _loadErrorMessage(Object? error) {
    if (error is TimeoutException) {
      return 'انتهت مهلة تحميل التقرير بعد دقيقة. تحقق من اتصال الإنترنت ثم أعد المحاولة.';
    }
    if (error is StateError && error.message == 'التقرير غير موجود') {
      return 'لم يتم العثور على التقرير المطلوب.';
    }
    if (error is StateError && error.message.contains('خارج نطاق')) {
      return 'هذا التقرير خارج نطاق المحافظة أو المشاريع المسندة لحسابك.';
    }
    if (error is StateError && error.message.contains('صلاحية')) {
      return 'تعذر التحقق من صلاحية التقرير؛ أعد المحاولة أو راجع المسؤول.';
    }
    return 'تعذر تحميل بيانات التقرير. تحقق من اتصال الإنترنت وصلاحية الوصول، ثم أعد المحاولة.';
  }

  Widget _loadError(Object? error) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: AppColors.danger, size: 42),
            const SizedBox(height: 12),
            const Text(
              'تعذر تحميل التقرير الفني اليومي',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(_loadErrorMessage(error), textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _retryLoad,
              icon: const Icon(Icons.refresh),
              label: const Text('إعادة المحاولة'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _printPdf(BuildContext context, DailyReportTemplateData data) async {
    try {
      final bytes = await buildDailySiteReportPdf(data);
      await Printing.layoutPdf(
        name: 'التقرير الفني اليومي.pdf',
        onLayout: (_) async => bytes,
      );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('تعذر إنشاء ملف PDF: $error', textDirection: TextDirection.rtl),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xffeef1f5),
        appBar: AppBar(
          title: const Text('التقرير الفني اليومي'),
          centerTitle: true,
          bottom: const PreferredSize(
            preferredSize: Size.fromHeight(38),
            child: Padding(
              padding: EdgeInsets.only(bottom: 5),
              child: ReportIdentityMarks(height: 31),
            ),
          ),
          actions: [
            Builder(
              builder: (context) => IconButton(
                tooltip: 'طباعة أو حفظ PDF',
                icon: const Icon(Icons.picture_as_pdf_outlined),
                onPressed: () async {
                  try {
                    final data = await _reportFuture;
                    if (!context.mounted) return;
                    await _printPdf(context, data);
                  } catch (error) {
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text(
                        _loadErrorMessage(error),
                        textDirection: TextDirection.rtl,
                      ),
                    ));
                  }
                },
              ),
            ),
          ],
        ),
        body: FutureBuilder<DailyReportTemplateData>(
          future: _reportFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(),
                    SizedBox(height: 12),
                    Text('جاري تحميل التقرير الفني اليومي...'),
                  ],
                ),
              );
            }
            if (snapshot.hasError || !snapshot.hasData) {
              return _loadError(snapshot.error);
            }
            return _TemplatePreview(data: snapshot.data!);
          },
        ),
      ),
    );
  }
}

// ============================================================
// معاينة النموذج على الشاشة — بنفس مظهر الصفحات المطبوعة
// ============================================================

const Color _navy = Color(0xff173b68);
const Color _orange = Color(0xffe8871e);
const Color _border = Color(0xff596579);
const Color _grid = Color(0xff87919e);
const Color _bannerBg = Color(0xffd9e2f3);
const Color _yellowBar = Color(0xfff7ecc2);
const Color _beigeBar = Color(0xffefe9da);
const Color _greenBar = Color(0xffddebd2);
const Color _labelBg = Color(0xffededed);

/// معاينة «نموذج التقرير الفني اليومي» كصفحات مطابقة للملف المطبوع:
/// غلاف، تقرير فني، تكاليف المشرف الفعلية، العمالة والمواد، ثم الصور —
/// بنفس الترويسات والأشرطة والجداول وتوقيعات أسفل كل صفحة.
class _TemplatePreview extends StatelessWidget {
  const _TemplatePreview({required this.data});

  final DailyReportTemplateData data;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(10, 12, 10, 24),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 920),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _coverPage(),
                const SizedBox(height: 18),
                _contentPage(
                  banner: 'التقرير الفني اليومي و بيان العمالة والمعدات والمواد '
                      'والتقييم العام للأعمال المنجزة والأنشطة المرافقة لسير تنفيذ المشروع',
                  fullInfo: true,
                  body: <Widget>[
                    _sectionBar('أولاً : ملخص بكميات الأعمال المنفذة ونسب الإنجاز لبنود المشروع :', _yellowBar),
                    _boqTable(),
                    _sectionBar('ثانياً : ملخص بالأعمال التفصيلية المنفذة لبنود المشروع :', _yellowBar),
                    _worksTable(),
                    if (data.notes.isNotEmpty) ...<Widget>[
                      _sectionBar('ملاحظات التقرير', _beigeBar),
                      _textBox(data.notes),
                    ],
                  ],
                ),
                const SizedBox(height: 18),
                _contentPage(
                  banner: 'بيان التكاليف الفعلية المسجلة من مشرف المشروع',
                  fullInfo: true,
                  body: <Widget>[
                    if (!data.hasSupervisorCostSnapshot)
                      _textBox(
                        'لم تُحفظ لقطة تكاليف المشرف مع هذا التقرير. '
                        'ستظهر التكاليف الفعلية في التقارير الجديدة المحفوظة من شاشة التقرير اليومي.',
                      )
                    else ...<Widget>[
                      _textBox(
                        'يعرض هذا البيان تكاليف التنفيذ الفعلية التي سجلها مشرف المشروع. '
                        'خانات التكلفة في جدول البنود السابق مأخوذة من هذه الإدخالات، '
                        'بينما بقيت الكميات وسعر الوحدة ونسبة الإنجاز مرجعاً تعاقدياً. '
                        'تفاصيل التكلفة أدناه مرتبطة بالبند والمشرف، وأثر تحديث الأسعار '
                        'معروض بشكل منفصل عن تغييرات المشرف.'
                      ),
                      _sectionBar('ملخص تكاليف المشرف', _beigeBar),
                      _supervisorCostSummaryTable(),
                      _sectionBar(
                        'تفاصيل تكاليف البنود التي سجلها المشرف في يوم التقرير',
                        _yellowBar,
                      ),
                      _supervisorCostLinesTable(),
                      if (data.supervisorCostChanges.isNotEmpty) ...<Widget>[
                        _sectionBar(
                          'صافي تغيّر تسجيلات المشرف في يوم التقرير حسب البند',
                          _beigeBar,
                        ),
                        _supervisorCostChangesTable(),
                      ],
                    ],
                  ],
                ),
                const SizedBox(height: 18),
                _contentPage(
                  banner: 'بيان العمالة والمعدات والمواد الموردة والمحروقات وأنشطة التنفيذ اليومية',
                  body: <Widget>[
                    _sectionBar('العماله والمعدات', _beigeBar),
                    _laborStatsTable(),
                    const SizedBox(height: 5),
                    _equipmentTable(),
                    _sectionBar('المواد الموردة مخزنياً ومصروفاتها (يومية - سابقة - تراكمية) والمتبقي', _yellowBar),
                    _materialsTable(),
                    _sectionBar('بيان كميات المحروقات (الديزل - لتر): السابقة والحالية والتراكمية لجميع المعدات', _yellowBar),
                    _fuelTable(),
                    _sectionBar('اسماء العمالين في الموقع وساعات العمل', _greenBar),
                    _workersTable(),
                  ],
                ),
                const SizedBox(height: 18),
                _contentPage(
                  banner: 'صور فوتوغرافية توضح الأعمال المنفذة في الموقع',
                  body: <Widget>[_photos()],
                ),
                const SizedBox(height: 8),
                Text(
                  'تم إنشاء المعاينة بتاريخ ${DateTime.now().year}/${DateTime.now().month.toString().padLeft(2, '0')}/${DateTime.now().day.toString().padLeft(2, '0')}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.textSecondary, fontSize: 10),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ----------------------------------------------------------
  // الصفحات والترويسات
  // ----------------------------------------------------------

  /// إطار صفحة بيضاء بنفس حدود صفحات النموذج.
  Widget _page({required List<Widget> children}) => Container(
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: _border, width: 1.2),
        ),
        padding: const EdgeInsets.all(9),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );

  /// صفحة محتوى كاملة: الترويسة + الأقسام + التوقيعات.
  Widget _contentPage({
    required String banner,
    bool fullInfo = false,
    required List<Widget> body,
  }) =>
      _page(children: [
        _pageHeader(banner: banner, fullInfo: fullInfo),
        const SizedBox(height: 8),
        ...body,
        _pageFooter(),
      ]);

  /// ترويسة الصفحة: الدولة + الشعار + الشريط الأزرق + معلومات التقرير.
  Widget _pageHeader({required String banner, bool fullInfo = false}) =>
      Container(
        decoration: BoxDecoration(border: Border.all(color: _border, width: .9)),
        padding: const EdgeInsets.all(5),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ReportPageMasthead(
            governorate: data.governorate,
            weekday: data.weekday,
            dateText: data.dateText,
            hijriText: data.hijriText,
            reportNumber: data.reportNumber,
            height: 96,
          ),
          const SizedBox(height: 3),
          _blueBanner(banner),
          const SizedBox(height: 3),
          if (fullInfo) _fullInfoTable() else _compactInfoTable(),
        ]),
      );

  /// تذييل التوقيعات أسفل كل صفحة كما في النموذج.
  Widget _pageFooter() => Padding(
        padding: const EdgeInsets.only(top: 9),
        child: Row(children: [
          Expanded(child: _footerSignature('المهندس المنفذ', data.engineerName)),
          const SizedBox(width: 8),
          Expanded(child: _footerSignature('ضابط القطاع', data.sectorOfficer)),
        ]),
      );

  Widget _footerSignature(String title, String name) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(border: Border.all(color: _grid, width: .7)),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(title, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
          Text('م/ $name', style: const TextStyle(fontSize: 10)),
        ]),
      );

  /// صفحة الغلاف: الترويسة واسم المشروع والتقرير اليومي والشعار والتوقيعات.
  Widget _coverPage() => _page(children: [
        Container(
          decoration: BoxDecoration(border: Border.all(color: _border, width: .9)),
          padding: const EdgeInsets.all(6),
          child: Column(children: [
            ReportPageMasthead(
              governorate: data.governorate,
              weekday: data.weekday,
              dateText: data.dateText,
              hijriText: data.hijriText,
              reportNumber: data.reportNumber,
              height: 104,
            ),
          ]),
        ),
        const SizedBox(height: 26),
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            border: Border.all(color: _navy, width: 1.6),
            borderRadius: BorderRadius.circular(7),
          ),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
            decoration: BoxDecoration(
              border: Border.all(color: _orange, width: 1),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Column(children: [
              Text(
                data.projectName,
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: _navy, height: 1.55),
              ),
              if (data.district.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text('مديرية ${data.district}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: _navy)),
              ],
            ]),
          ),
        ),
        const SizedBox(height: 18),
        Row(children: [
          Expanded(child: Container(height: 2.6, color: _navy)),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 7),
            decoration: BoxDecoration(color: _navy, borderRadius: BorderRadius.circular(18)),
            child: const Text('التقرير اليومي', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.white)),
          ),
          const SizedBox(width: 10),
          Expanded(child: Container(height: 2.6, color: _navy)),
        ]),
        const SizedBox(height: 14),
        Center(child: _logoImage(width: 170, height: 118)),
        const SizedBox(height: 12),
        const Text(
          'الجمهورية اليمنية',
          textAlign: TextAlign.center,
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: _navy),
        ),
        const SizedBox(height: 4),
        Text(
          'محافظة ${data.governorate}',
          textAlign: TextAlign.center,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: _orange),
        ),
        const SizedBox(height: 8),
        const Text(
          'الوحدة التنفيذية لصيانة الطرق\nوالأماكن العامة',
          textAlign: TextAlign.center,
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: _navy),
        ),
        const SizedBox(height: 30),
        Row(children: [
          Expanded(child: _coverSignBox('مهندس المشروع\n${data.engineerName}')),
          const SizedBox(width: 14),
          Expanded(child: _coverSignBox('مدير المشروع')),
        ]),
      ]);

  Widget _coverSignBox(String title) => Container(
        height: 56,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          border: Border.all(color: _navy, width: 1),
          borderRadius: BorderRadius.circular(3),
        ),
        child: Text(title, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: _navy)),
      );

  Widget _logoImage({double width = 58, double height = 42}) => Image.asset(
        'assets/icon/roads_authority_logo.png',
        width: width,
        height: height,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      );

  Widget _blueBanner(String text) => Container(
        color: _bannerBg,
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5, color: _navy),
        ),
      );

  Widget _sectionBar(String title, Color color) => Container(
        color: color,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        child: Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5, color: Color(0xff22303f))),
      );

  Widget _textBox(String value) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(border: Border.all(color: _grid, width: .7)),
        child: Text(value, style: const TextStyle(fontSize: 10, height: 1.5)),
      );

  // ----------------------------------------------------------
  // جداول المعلومات
  // ----------------------------------------------------------

  String _moneyOrDash(double? value) =>
      value == null ? '—' : templateMoney(value);

  Widget _cell(String value, {bool bold = false, Color? background, double size = 9.5}) =>
      Container(
        color: background,
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 6),
        child: Text(
          value.isEmpty ? '—' : value,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: size, fontWeight: bold ? FontWeight.bold : FontWeight.normal),
        ),
      );

  TableRow _tableRow(List<String> values, {bool bold = false, Color? bg}) =>
      TableRow(
        decoration: bg == null ? null : BoxDecoration(color: bg),
        children: [for (final value in values) _cell(value, bold: bold, size: 9)],
      );

  /// جدول بعرض أعمدة نسبية مع تمرير أفقي على الشاشات الضيقة.
  Widget _gridTable({
    required Map<int, int> columnWidths,
    required List<TableRow> rows,
    double minWidth = 860,
  }) {
    final total = columnWidths.values.fold<int>(0, (a, b) => a + b);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: minWidth),
        child: Table(
          border: TableBorder.all(color: _grid, width: .7),
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          columnWidths: {
            for (final entry in columnWidths.entries)
              entry.key: FlexColumnWidth(entry.value / total * 10),
          },
          children: rows,
        ),
      ),
    );
  }

  TableRow _infoRow(List<String> labelsAndValues) => TableRow(children: [
        for (var i = 0; i < labelsAndValues.length; i++)
          _cell(labelsAndValues[i], bold: i.isEven, background: i.isEven ? _labelBg : null),
      ]);

  Widget _infoNameRow() => _gridTable(
        columnWidths: const {0: 12, 1: 88},
        rows: [_infoRow(<String>['اسم المشروع', data.projectName])],
        minWidth: 880,
      );

  Widget _fullInfoTable() => Column(children: [
        _infoNameRow(),
        _gridTable(
          columnWidths: const {0: 9, 1: 26, 2: 9, 3: 22, 4: 9, 5: 13},
          rows: [
            _infoRow(<String>[
              'المديرية :', data.district.isEmpty ? '—' : data.district,
              'قيمة العقد', data.contractValue > 0 ? '${templateMoney(data.contractValue)} ريال' : '—',
              'مدة العقد', data.contractDuration > 0 ? '${data.contractDuration.round()} يوم' : '—',
            ]),
          ],
          minWidth: 880,
        ),
      ]);

  Widget _compactInfoTable() => Column(children: [
        _infoNameRow(),
      ]);

  // ----------------------------------------------------------
  // جداول النموذج
  // ----------------------------------------------------------

  Widget _boqTable() {
    final headers = <String>[
      'م',
      'تفاصيل وبيانات البند',
      'الوحدة',
      'سعر الوحدة التعاقدي',
      'الكمية التعاقدية',
      'الكمية المنفذة سابقا',
      'الكمية المنفذة الحالية',
      data.hasSupervisorCostSnapshot
          ? 'صافي التكلفة الفعلية اليوم'
          : 'قيمة المنفذ حاليا حسب العقد',
      'الإجمالي الكلي للأعمال',
      data.hasSupervisorCostSnapshot
          ? 'إجمالي التكلفة الفعلية للبند'
          : 'قيمة المنفذ حسب العقد',
      'نسبة الإنجاز للبند',
      'ملاحظات',
    ];
    List<String> totalsRow(String label, List<String> tail) => <String>[
          '',
          label,
          '',
          '',
          '',
          '',
          '',
          ...tail,
          '',
          '',
        ];
    return _gridTable(
      columnWidths: const {
        0: 35, 1: 380, 2: 55, 3: 90, 4: 105, 5: 105,
        6: 105, 7: 90, 8: 100, 9: 110, 10: 85, 11: 120,
      },
      rows: [
        _tableRow(headers, bold: true, bg: _labelBg),
        for (final row in data.boqRows)
          _tableRow(<String>[
            '${row.number}',
            row.description,
            row.unit,
            templateMoney(row.unitPrice),
            templateQty(row.contractQuantity),
            templateQty(row.previousQuantity),
            templateQty(row.currentQuantity),
            data.hasSupervisorCostSnapshot
                ? _moneyOrDash(data.dailySupervisorCostForItem(row.itemId))
                : templateMoney(row.currentValue),
            templateQty(row.totalQuantity),
            data.hasSupervisorCostSnapshot
                ? _moneyOrDash(data.supervisorActualCostForItem(row.itemId))
                : templateMoney(row.totalValue),
            templatePercent(row.achievement * 100),
            row.notes,
          ]),
        _tableRow(
          totalsRow(
            data.hasSupervisorCostSnapshot
                ? 'إجمالي التكاليف الفعلية المسجلة'
                : 'اجمالي قيمة الأعمال المنجزة في المشروع',
            <String>[
              data.hasSupervisorCostSnapshot
                  ? templateMoney(data.supervisorCostSummary.dailyChange)
                  : templateMoney(data.totalCurrentValue),
              templateQty(data.totalExecutedQuantity),
              data.hasSupervisorCostSnapshot
                  ? templateMoney(data.supervisorCostSummary.actualTotal)
                  : templateMoney(data.totalExecutedValue),
            ],
          ),
          bold: true,
          bg: _beigeBar,
        ),
        _tableRow(
          totalsRow('نسبة الإنجاز', <String>[
            templatePercent(data.todayAchievementByValue * 100),
            templatePercent(data.achievementByQuantity * 100),
            templatePercent(data.achievementByValue * 100),
          ]),
          bold: true,
          bg: _beigeBar,
        ),
      ],
      minWidth: 1380,
    );
  }

  Widget _worksTable() {
    final works = data.workRows;
    final half = (works.length + 1) ~/ 2;
    return _gridTable(
      columnWidths: const {0: 40, 1: 400, 2: 80, 3: 40, 4: 400, 5: 80},
      rows: [
        _tableRow(const <String>['م', 'وصف العمل', 'رقم البند', 'م', 'وصف العمل', 'رقم البند'], bold: true, bg: _labelBg),
        if (works.isEmpty)
          _tableRow(const <String>['—', 'لا توجد أعمال مسجلة', '—', '—', '—', '—'])
        else
          for (var i = 0; i < half; i++)
            _tableRow(<String>[
              '${i + 1}',
              works[i].description,
              works[i].itemNumber,
              i + half < works.length ? '${i + half + 1}' : '',
              i + half < works.length ? works[i + half].description : '',
              i + half < works.length ? works[i + half].itemNumber : '',
            ]),
      ],
      minWidth: 1040,
    );
  }

  Widget _supervisorCostSummaryTable() {
    final summary = data.supervisorCostSummary;
    final recordedCountLabel =
        '${summary.recordedCount} / ${summary.recordedCount + summary.pendingCount}';
    return _gridTable(
      columnWidths: const {0: 70, 1: 30},
      rows: [
        _tableRow(const <String>['البيان', 'القيمة (ريال)'], bold: true, bg: _labelBg),
        _tableRow(<String>[
          'صافي حركة المشرف في يوم التقرير',
          templateMoney(summary.dailyChange),
        ]),
        _tableRow(<String>[
          'أثر تحديث الأسعار في اليوم (منفصل)',
          templateMoney(summary.priceChange),
        ]),
        _tableRow(<String>[
          'إجمالي الفعلي المسجَّل تراكمياً',
          templateMoney(summary.actualTotal),
        ]),
        _tableRow(<String>[
          'إجمالي المخطط المعتمد (للمقارنة)',
          templateMoney(summary.plannedTotal),
        ]),
        _tableRow(<String>[
          'الفرق عن المخطط (الفعلي ناقص المخطط)',
          templateMoney(summary.variance),
        ]),
        _tableRow(<String>[
          'البنود المسجَّلة / إجمالي البنود',
          recordedCountLabel,
        ]),
        _tableRow(<String>[
          'البنود التي شهدت تسجيلاً في يوم التقرير',
          '${summary.dailyRecordedCount}',
        ]),
        _tableRow(<String>[
          'بنود بلا تكاليف فعلية مسجلة',
          '${summary.pendingCount}',
        ]),
        _tableRow(<String>['أسطر التكلفة الفعلية المسجَّلة', '${summary.lineCount}']),
      ],
      minWidth: 880,
    );
  }

  Widget _supervisorCostLinesTable() {
    final rows = <TableRow>[
      _tableRow(
        const <String>[
          'البند',
          'القسم والتفاصيل',
          'الكمية / الوصف المسجل',
          'المشرف',
          'التكلفة الفعلية المسجلة (ريال)',
        ],
        bold: true,
        bg: _labelBg,
      ),
    ];
    if (data.supervisorCostItems.isEmpty) {
      rows.add(_tableRow(const <String>[
        '—',
        'لا توجد تكاليف فعلية مسجلة من المشرف لهذا التقرير',
        '—',
        '—',
        '—',
      ]));
    } else {
      for (final item in data.supervisorCostItems) {
        final itemName = <String>[
          item.itemCode.isEmpty
              ? item.itemName
              : '${item.itemCode} — ${item.itemName}',
          if (item.executedQuantity > 0)
            'الكمية المنفذة: ${templateQty(item.executedQuantity)} ${item.unit}',
        ].join('\n');
        if (item.lines.isEmpty) {
          rows.add(_tableRow(<String>[
            itemName,
            'تكلفة فعلية محفوظة دون تفاصيل',
            '—',
            item.supervisorName,
            templateMoney(item.actualTotal),
          ]));
          continue;
        }
        for (final line in item.lines) {
          final quantity = <String>[
            if (line.quantityDescription.isNotEmpty) line.quantityDescription,
            if (line.unit.isNotEmpty) line.unit,
          ].join(' ');
          rows.add(_tableRow(<String>[
            itemName,
            '${line.category}: ${line.description}',
            quantity.isEmpty ? '—' : quantity,
            item.supervisorName,
            templateMoney(line.cost),
          ]));
        }
      }
    }
    return _gridTable(
      columnWidths: const {0: 230, 1: 340, 2: 180, 3: 150, 4: 150},
      rows: rows,
      minWidth: 1050,
    );
  }

  Widget _supervisorCostChangesTable() => _gridTable(
        columnWidths: const {0: 70, 1: 30},
        rows: [
          _tableRow(const <String>['البند', 'صافي التغيير اليومي (ريال)'], bold: true, bg: _labelBg),
          for (final change in data.supervisorCostChanges)
            _tableRow(<String>[change.itemName, templateMoney(change.amount)]),
        ],
        minWidth: 880,
      );

  Widget _laborStatsTable() => _gridTable(
        columnWidths: const {0: 70, 1: 30},
        rows: [
          _tableRow(const <String>['البيان', 'العدد'], bold: true, bg: _labelBg),
          _tableRow(<String>['عدد العمالة / الكادر التنفيذي', '${data.laborCount}']),
          _tableRow(<String>['عدد السائقين', '${data.driversCount}']),
          _tableRow(<String>['المعدات التي تم العمل بها', '${data.activeEquipmentCount}']),
          _tableRow(<String>['الكادر المشرف', '${data.supervisorsCount}']),
          _tableRow(<String>['مهندس مساح', '${data.surveyorsCount}']),
        ],
      );

  Widget _equipmentTable() => _gridTable(
        columnWidths: const {0: 60, 1: 300, 2: 240, 3: 200, 4: 100},
        rows: [
          _tableRow(const <String>['م', 'المعدة', 'الوصف', 'ساعات العمل / الاستهلاك', 'الحضور'], bold: true, bg: _labelBg),
          if (data.equipment.isEmpty)
            _tableRow(const <String>['—', 'لا توجد معدات مسجلة', '—', '—', '—'])
          else
            for (var i = 0; i < data.equipment.length; i++)
              _tableRow(<String>[
                '${i + 1}',
                data.equipment[i].name,
                data.equipment[i].detail,
                data.equipment[i].hours,
                data.equipment[i].present ? 'نعم' : 'لا',
              ]),
        ],
      );

  Widget _workersTable() => _gridTable(
        columnWidths: const {0: 50, 1: 280, 2: 200, 3: 110, 4: 200, 5: 120},
        rows: [
          _tableRow(const <String>['م', 'الاسم', 'المهنة', 'الحضور', 'المعدة', 'ساعات العمل'], bold: true, bg: _greenBar),
          if (data.workers.isEmpty)
            _tableRow(const <String>['—', 'لا توجد بيانات عمالة مسجلة', '—', '—', '—', '—'])
          else
            for (var i = 0; i < data.workers.length; i++)
              _tableRow(<String>[
                '${i + 1}',
                data.workers[i].name,
                data.workers[i].profession,
                data.workers[i].present ? 'TRUE' : 'FALSE',
                data.workers[i].equipment,
                data.workers[i].hours,
              ]),
        ],
      );

  Widget _materialsTable() {
    final materials = data.materials;
    if (materials.isEmpty) {
      return _gridTable(
        columnWidths: const {0: 60, 1: 40},
        rows: [
          _tableRow(const <String>['البيان', 'الوحدة'], bold: true, bg: _labelBg),
          _tableRow(const <String>['لا توجد مواد مسجلة', '—']),
        ],
      );
    }
    List<String> valuesOf(String label, double Function(TemplateMaterialColumn) pick) =>
        <String>[label, for (final material in materials) templateQty(pick(material))];
    return _gridTable(
      columnWidths: <int, int>{0: 160, for (var i = 0; i < materials.length; i++) i + 1: 90},
      rows: [
        _tableRow(<String>['البيان', for (final material in materials) material.name], bold: true, bg: _labelBg),
        _tableRow(<String>['الوحدة', for (final material in materials) material.unit], bold: true, bg: _labelBg),
        _tableRow(valuesOf('كميات موردة مخزنياً', (m) => m.supplied)),
        _tableRow(valuesOf('مصروفات سابقة', (m) => m.previous)),
        _tableRow(valuesOf('مصروفات يومية', (m) => m.daily)),
        _tableRow(valuesOf('مصروفات تراكمية', (m) => m.cumulative)),
        _tableRow(valuesOf('المتبقي بالمخزن', (m) => m.remaining)),
      ],
      minWidth: 160.0 + 90.0 * materials.length,
    );
  }

  Widget _fuelTable() => _gridTable(
        columnWidths: const {0: 400, 1: 200, 2: 200, 3: 200},
        rows: [
          _tableRow(const <String>['المعدة', 'السابقة (لتر)', 'الحالية (لتر)', 'التراكمية (لتر)'], bold: true, bg: _labelBg),
          if (data.fuelRows.isEmpty)
            _tableRow(const <String>['لا توجد كميات محروقات مسجلة', '—', '—', '—'])
          else
            for (final row in data.fuelRows)
              _tableRow(<String>[
                row.equipment,
                templateQty(row.previous),
                templateQty(row.current),
                templateQty(row.cumulative),
              ]),
        ],
      );

  Widget _photos() {
    final urls = data.photoUrls;
    if (urls.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(18),
        child: const Text('لا توجد صور مرفقة بهذا التقرير.', textAlign: TextAlign.center),
      );
    }
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: urls.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
        childAspectRatio: 1.5,
      ),
      itemBuilder: (context, index) => Container(
        decoration: BoxDecoration(border: Border.all(color: _border, width: .8)),
        child: ReportPhoto(
          urls[index],
          projectId: data.projectId,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => const Center(child: Icon(Icons.broken_image_outlined)),
        ),
      ),
    );
  }
}
