import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../core/utils/arabic_pdf.dart';
import '../../core/utils/cost_lines.dart';
import '../../core/utils/costs.dart';
import '../../core/utils/hijri_date.dart';
import '../../core/utils/supervisor_cost_report.dart';
import '../admin/daily_reports_page.dart';

/// اختيار المشروع قبل عرض تقرير تكاليف البنود، دون إنشاء تقرير موقع يدوي.
class DailyCostProjectPage extends StatefulWidget {
  const DailyCostProjectPage({
    super.key,
    this.projectIds = const [],
    this.supervisorMode = false,
  });

  final List<String> projectIds;
  final bool supervisorMode;

  @override
  State<DailyCostProjectPage> createState() => _DailyCostProjectPageState();
}

class _DailyCostProjectPageState extends State<DailyCostProjectPage> {
  late Future<List<_Project>> _projects;

  @override
  void initState() {
    super.initState();
    _projects = _loadProjects();
  }

  Future<List<_Project>> _loadProjects() async {
    final db = FirebaseFirestore.instance;
    final ids = widget.projectIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet();
    if (widget.supervisorMode && ids.isEmpty) {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) throw StateError('يجب تسجيل الدخول أولاً');
      final assignments = await db
          .collection('item_supervisors')
          .where('supervisorId', isEqualTo: uid)
          .get();
      ids.addAll(
        assignments.docs
            .map((d) => d.data())
            .where((d) => d['active'] != false)
            .map((d) => (d['projectId'] ?? '').toString().trim())
            .where((id) => id.isNotEmpty),
      );
      // دعم الحسابات التي أُسندت قديماً عبر سجل السائقين ثم حُوّلت إلى مشرفين.
      if (ids.isEmpty) {
        final legacy = await db
            .collection('item_drivers')
            .where('driverId', isEqualTo: uid)
            .get();
        ids.addAll(
          legacy.docs
              .map((d) => d.data())
              .where((d) => d['active'] != false)
              .map((d) => (d['projectId'] ?? '').toString().trim())
              .where((id) => id.isNotEmpty),
        );
      }
      if (ids.isEmpty) return [];
    }
    final docs = ids.isEmpty
        ? (await db.collection('projects').get()).docs
            .map((d) => _Project(
                  d.id,
                  _name(d.data()),
                  governorate: _governorate(d.data()),
                ))
            .toList()
        : (await Future.wait(
            ids.map((id) => db.collection('projects').doc(id).get()),
          ))
            .where((d) => d.exists)
            .map((d) => _Project(
                  d.id,
                  _name(d.data()!),
                  governorate: _governorate(d.data()!),
                ))
            .toList();
    docs.sort((a, b) => a.name.compareTo(b.name));
    return docs;
  }

  static String _name(Map<String, dynamic> data) {
    final name = (data['name'] ?? data['projectName'] ?? '').toString().trim();
    return name.isEmpty ? 'مشروع بدون اسم' : name;
  }

  static String _governorate(Map<String, dynamic> data) =>
      (data['governorateName'] ?? data['governorate'] ?? '').toString().trim();

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: const Text('تقرير تكاليف المشرف')),
          body: FutureBuilder<List<_Project>>(
            future: _projects,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'تعذر تحميل المشاريع: ${snapshot.error}',
                        textAlign: TextAlign.center,
                      ),
                      TextButton(
                        onPressed: () =>
                            setState(() => _projects = _loadProjects()),
                        child: const Text('إعادة المحاولة'),
                      ),
                    ],
                  ),
                );
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final projects = snapshot.data!;
              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const Text(
                    'اختر المشروع لعرض التكاليف الفعلية التي سجّلها مشرف المشروع بصيغة PDF.',
                    style: TextStyle(fontSize: 16),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'يعتمد التقرير على الكميات التي حفظها المشرف مضروبة في الأسعار المعتمدة، '
                    'ولا يطبع أسطر جدول الأسعار الجاهزة ذات الكميات الصفرية. '
                    'يعرض صافي تسجيلات المشرف ليوم التقرير بجانب الرصيد التراكمي الحالي.',
                  ),
                  const SizedBox(height: 12),
                  if (projects.isEmpty) const Text('لا توجد مشاريع متاحة.'),
                  for (final project in projects)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.picture_as_pdf_outlined),
                        title: Text(project.name),
                        subtitle: const Text('تقرير من واقع تسجيلات مشرف المشروع'),
                        trailing: const Icon(Icons.chevron_left),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => DailyCostPdfPage(
                              projectId: project.id,
                              projectName: project.name,
                              governorate: project.governorate,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (!widget.supervisorMode || projects.isNotEmpty) ...[
                    const Divider(),
                    ListTile(
                      leading: const Icon(Icons.article_outlined),
                      title: const Text('تقارير الموقع والخيارات الأخرى'),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => DailyReportsPage(
                            projectIds: widget.supervisorMode
                                ? projects.map((p) => p.id).toList()
                                : widget.projectIds,
                            showSupervisorCosts: widget.supervisorMode,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      );
}

class _Project {
  const _Project(this.id, this.name, {this.governorate = ''});
  final String id;
  final String name;
  final String governorate;
}

class DailyCostPdfPage extends StatefulWidget {
  const DailyCostPdfPage({
    super.key,
    required this.projectId,
    required this.projectName,
    this.governorate = '',
  });

  final String projectId;
  final String projectName;
  final String governorate;

  @override
  State<DailyCostPdfPage> createState() => _DailyCostPdfPageState();
}

class _DailyCostReportData {
  const _DailyCostReportData({
    required this.items,
    required this.itemDetails,
    required this.assignments,
    required this.changes,
    required this.userNames,
    required this.warnings,
  });

  final List<Map<String, dynamic>> items;
  final Map<String, Map<String, dynamic>> itemDetails;
  final Map<String, Map<String, dynamic>> assignments;
  final List<Map<String, dynamic>> changes;
  final Map<String, String> userNames;
  final List<String> warnings;
}

class _DailyCostPhotoData {
  const _DailyCostPhotoData({
    required this.photos,
    required this.warnings,
  });

  final List<Uint8List> photos;
  final List<String> warnings;
}

class _DailyCostPdfPageState extends State<DailyCostPdfPage> {
  late Future<_DailyCostReportData> _data;
  late Future<_DailyCostPhotoData> _photoData;
  late DateTime _generatedAt;
  late DateTime _reportDate;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _reportDate = DateTime(now.year, now.month, now.day);
    _reload();
  }

  void _reload() {
    _generatedAt = DateTime.now();
    _data = _loadReportData();
    _photoData = _loadProjectPhotos(_reportDate);
  }

  Future<_DailyCostReportData> _loadReportData() async {
    final db = FirebaseFirestore.instance;
    final snapshot = await db
        .collection('items')
        .where('projectId', isEqualTo: widget.projectId)
        .get();
    final items = <Map<String, dynamic>>[
      for (final doc in snapshot.docs)
        <String, dynamic>{...doc.data(), 'id': doc.id},
    ];
    final itemIds = items
        .map((item) => (item['id'] ?? '').toString().trim())
        .where((id) => id.isNotEmpty)
        .toList();

    final warnings = <String>[];
    final itemDetails = <String, Map<String, dynamic>>{};
    final assignments = <String, Map<String, dynamic>>{};
    var changes = <Map<String, dynamic>>[];

    // البيانات المساندة لا تمنع إصدار التقرير من وثائق البنود إن تعذّر جزء منها.
    try {
      final detailDocs = await _docsByIds(db, 'item_details', itemIds);
      for (final doc in detailDocs) {
        final data = doc.data();
        final key = (data['itemId'] ?? doc.id).toString().trim();
        if (key.isNotEmpty) itemDetails[key] = data;
      }
    } catch (_) {
      warnings.add('تعذّرت مطابقة نسخة item_details؛ اعتُمدت وثيقة البند.');
    }

    try {
      final standard = await _docsByIds(db, 'item_supervisors', itemIds);
      for (final doc in standard) {
        final data = doc.data();
        final key = (data['itemId'] ?? doc.id).toString().trim();
        if (key.isNotEmpty) assignments[key] = data;
      }
      final byProject = await db
          .collection('item_supervisors')
          .where('projectId', isEqualTo: widget.projectId)
          .get();
      for (final doc in byProject.docs) {
        final data = doc.data();
        final key = (data['itemId'] ?? doc.id).toString().trim();
        if (key.isNotEmpty && !assignments.containsKey(key)) {
          assignments[key] = data;
        }
      }
    } catch (_) {
      warnings.add('تعذّر تحميل إسناد المشرفين لبعض البنود.');
    }

    try {
      // التصفية بالمشروع فقط ثم بالتاريخ محلياً تفادياً لطلب فهرس مركّب.
      final changeDocs = await db
          .collection('item_cost_changes')
          .where('projectId', isEqualTo: widget.projectId)
          .get();
      changes = changeDocs.docs.map((doc) => doc.data()).toList();
    } catch (_) {
      warnings.add('تعذّر تحميل حركة يوم التقرير؛ الرصيد التراكمي متاح.');
    }

    final uids = <String>{};
    void collect(dynamic value) {
      final id = value?.toString().trim() ?? '';
      if (id.isNotEmpty) uids.add(id);
    }

    for (final item in items) {
      collect(item[ProjectCosts.actualByField]);
      collect(item['supervisorId']);
      collect(item['driverId']);
    }
    for (final details in itemDetails.values) {
      collect(details[ProjectCosts.actualByField]);
      collect(details['supervisorId']);
      collect(details['driverId']);
    }
    for (final assignment in assignments.values) {
      collect(assignment['supervisorId']);
    }
    for (final change in changes) {
      collect(change['createdBy']);
    }

    final userNames = <String, String>{};
    if (uids.isNotEmpty) {
      try {
        final userDocs = await _docsByIds(db, 'users', uids);
        for (final doc in userDocs) {
          final data = doc.data();
          final name = (data['name'] ?? '').toString().trim();
          final username = (data['username'] ?? '').toString().trim();
          final jobNumber = (data['jobNumber'] ?? '').toString().trim();
          final base = name.isNotEmpty ? name : username;
          if (base.isEmpty) continue;
          userNames[doc.id] =
              jobNumber.isEmpty ? base : '$base - $jobNumber';
        }
      } catch (_) {
        warnings.add('تعذّر جلب أسماء بعض حسابات المشرفين؛ استُخدم الاسم المحفوظ.');
      }
    }

    return _DailyCostReportData(
      items: items,
      itemDetails: itemDetails,
      assignments: assignments,
      changes: changes,
      userNames: userNames,
      warnings: warnings,
    );
  }

  Future<_DailyCostPhotoData> _loadProjectPhotos(DateTime reportDate) async {
    final urls = <String>{};
    final warnings = <String>[];

    bool isForReportDay(dynamic value) {
      final date = _photoDate(value)?.toLocal();
      return date != null &&
          date.year == reportDate.year &&
          date.month == reportDate.month &&
          date.day == reportDate.day;
    }

    void addUrls(dynamic value) {
      if (value is! Iterable) return;
      for (final rawUrl in value) {
        final url = rawUrl?.toString().trim() ?? '';
        if (url.isNotEmpty) urls.add(url);
      }
    }

    final db = FirebaseFirestore.instance;
    try {
      final reports = await db
          .collection('daily_site_reports')
          .where('projectId', isEqualTo: widget.projectId)
          .get();
      for (final document in reports.docs) {
        final report = document.data();
        if (isForReportDay(report['reportDate'])) {
          addUrls(report['photoUrls']);
        }
      }
    } catch (_) {
      warnings.add('تعذّر تحميل صور التقارير اليومية لهذا المشروع.');
    }

    try {
      final gallery = await db
          .collection('daily_project_photos')
          .where('projectId', isEqualTo: widget.projectId)
          .get();
      for (final document in gallery.docs) {
        final photo = document.data();
        if (isForReportDay(photo['reportDate'])) {
          final url = (photo['photoUrl'] ?? '').toString().trim();
          if (url.isNotEmpty) urls.add(url);
        }
      }
    } catch (_) {
      warnings.add('تعذّر تحميل صور معرض الموقع لهذا المشروع.');
    }

    final photos = <Uint8List>[];
    var failedPhotoCount = 0;
    for (final url in urls) {
      final uri = Uri.tryParse(url);
      if (uri == null ||
          (uri.scheme.toLowerCase() != 'http' &&
              uri.scheme.toLowerCase() != 'https')) {
        failedPhotoCount++;
        continue;
      }
      try {
        final data = await NetworkAssetBundle(uri).load(url);
        final bytes =
            data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
        if (!_isPdfSupportedPhoto(bytes)) {
          failedPhotoCount++;
          continue;
        }
        photos.add(bytes);
      } catch (_) {
        failedPhotoCount++;
      }
    }
    if (failedPhotoCount > 0) {
      warnings.add(
        'تعذّر تضمين $failedPhotoCount من صور الموقع؛ أُدرجت الصور المتاحة فقط.',
      );
    }

    return _DailyCostPhotoData(photos: photos, warnings: warnings);
  }

  static DateTime? _photoDate(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  static bool _isPdfSupportedPhoto(Uint8List bytes) {
    final isPng = bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4e &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0d &&
        bytes[5] == 0x0a &&
        bytes[6] == 0x1a &&
        bytes[7] == 0x0a;
    final isJpeg = bytes.length >= 3 &&
        bytes[0] == 0xff &&
        bytes[1] == 0xd8 &&
        bytes[2] == 0xff;
    return isPng || isJpeg;
  }

  static Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> _docsByIds(
    FirebaseFirestore db,
    String collection,
    Iterable<String> ids,
  ) async {
    final unique = ids
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();
    final result = <QueryDocumentSnapshot<Map<String, dynamic>>>[];
    for (var start = 0; start < unique.length; start += 10) {
      final end = start + 10 > unique.length ? unique.length : start + 10;
      final chunk = unique.sublist(start, end);
      final snap = await db
          .collection(collection)
          .where(FieldPath.documentId, whereIn: chunk)
          .get();
      result.addAll(snap.docs);
    }
    return result;
  }

  Future<void> _pickReportDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _reportDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
      helpText: 'اختر يوم حركة تسجيلات المشرف',
      cancelText: 'إلغاء',
      confirmText: 'اعتماد اليوم',
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child!,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _reportDate = DateTime(picked.year, picked.month, picked.day);
      _generatedAt = DateTime.now();
      _photoData = _loadProjectPhotos(_reportDate);
    });
  }

  SupervisorRecordedCosts _buildReport(_DailyCostReportData data) {
    final start = DateTime(
      _reportDate.year,
      _reportDate.month,
      _reportDate.day,
    );
    return SupervisorRecordedCosts.build(
      items: data.items,
      itemDetails: data.itemDetails,
      assignments: data.assignments,
      changes: data.changes,
      userNames: data.userNames,
      projectId: widget.projectId,
      start: start,
      endExclusive: DateTime(start.year, start.month, start.day + 1),
    );
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(
            title: Text('تكاليف المشرف — ${widget.projectName}'),
            actions: [
              IconButton(
                tooltip: 'تحديث البيانات',
                icon: const Icon(Icons.refresh),
                onPressed: () => setState(_reload),
              ),
            ],
          ),
          body: FutureBuilder<_DailyCostReportData>(
            future: _data,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'تعذر تحميل تكاليف البنود: ${snapshot.error}',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        FilledButton.icon(
                          onPressed: () => setState(_reload),
                          icon: const Icon(Icons.refresh),
                          label: const Text('إعادة المحاولة'),
                        ),
                      ],
                    ),
                  ),
                );
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final data = snapshot.data!;
              final report = _buildReport(data);
              return FutureBuilder<_DailyCostPhotoData>(
                future: _photoData,
                builder: (context, photoSnapshot) {
                  final photoData = photoSnapshot.data;
                  final photosReady = photoData != null || photoSnapshot.hasError;
                  return Column(
                    children: [
                      Material(
                        color: Theme.of(context).colorScheme.surface,
                        elevation: 1,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: _pickReportDate,
                                    icon: const Icon(Icons.event_outlined, size: 18),
                                    label: Text(
                                      'يوم الحركة: ${formatPdfDate(_reportDate)}',
                                    ),
                                  ),
                                  _summaryChip(
                                    context,
                                    label: 'تسجيلات المشرف لليوم',
                                    value: ProjectCosts.formatMoney(
                                      report.supervisorChange,
                                    ),
                                  ),
                                  _summaryChip(
                                    context,
                                    label: 'الفعلي المسجَّل (تراكمي)',
                                    value: ProjectCosts.formatMoney(
                                      report.actualTotal,
                                    ),
                                  ),
                                  _summaryChip(
                                    context,
                                    label: 'البنود المسجَّلة',
                                    value:
                                        '${report.recorded.length} من ${report.items.length}',
                                  ),
                                  _summaryChip(
                                    context,
                                    label: 'الأسطر المسجَّلة',
                                    value: '${report.recordedLineCount}',
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'المصدر: الكميات التي حفظها مشرف المشروع × الأسعار المعتمدة. '
                                'لا تُعرض أسطر جدول الأسعار الصفرية كتكاليف مسجَّلة.',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              if (report.unpricedItemCount > 0)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(
                                    'تنبيه: ${report.unpricedItemCount} بند فيه كميات سجّلها المشرف بانتظار اعتماد السعر.',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Colors.orange.shade800,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              if (photoData != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(
                                    'صور الموقع المرفقة لهذا اليوم: ${photoData.photos.length}',
                                    style: Theme.of(context).textTheme.bodySmall,
                                  ),
                                ),
                              if (photoSnapshot.hasError)
                                Padding(
                                  padding: const EdgeInsets.only(top: 3),
                                  child: Text(
                                    'تعذّر تحميل صور الموقع؛ سيصدر التقرير دونها.',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Colors.orange.shade800,
                                    ),
                                  ),
                                ),
                              for (final warning in <String>[
                                ...data.warnings,
                                if (photoData != null) ...photoData.warnings,
                              ])
                                Padding(
                                  padding: const EdgeInsets.only(top: 3),
                                  child: Text(
                                    warning,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Colors.orange.shade800,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      Expanded(
                        child: !photosReady
                            ? const Center(child: CircularProgressIndicator())
                            : PdfPreview(
                                key: ValueKey(
                                  '$_generatedAt-$_reportDate-${photoData?.photos.length ?? 0}',
                                ),
                                initialPageFormat: PdfPageFormat.a4,
                                canChangePageFormat: false,
                                canChangeOrientation: false,
                                canDebug: false,
                                pdfFileName:
                                    'تقرير تكاليف المشرف - ${widget.projectName}.pdf',
                                build: (format) => buildDailyCostPdf(
                                  projectName: widget.projectName,
                                  governorate: widget.governorate,
                                  items: data.items,
                                  generatedAt: _generatedAt,
                                  format: format,
                                  reportDate: _reportDate,
                                  projectId: widget.projectId,
                                  itemDetails: data.itemDetails,
                                  assignments: data.assignments,
                                  costChanges: data.changes,
                                  userNames: data.userNames,
                                  sitePhotos:
                                      photoData?.photos ?? const <Uint8List>[],
                                ),
                              ),
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ),
      );

  Widget _summaryChip(
    BuildContext context, {
    required String label,
    required String value,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: .45),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: const TextStyle(fontSize: 11)),
          Text(
            value,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }
}

/// تقرير من واقع التكاليف الفعلية التي سجّلها مشرف المشروع.
///
/// [reportDate] يحدّد يوم حركة التسجيل (`item_cost_changes`)، بينما تفاصيل
/// الأسطر تعرض الرصيد التراكمي الحالي الذي حفظه المشرف بأسعاره المعتمدة. تُضاف
/// صور الموقع المتاحة لذلك اليوم في صفحات مستقلة في نهاية التقرير.
Future<Uint8List> buildDailyCostPdf({
  required String projectName,
  String governorate = '',
  String reportNumber = '—',
  required List<Map<String, dynamic>> items,
  required DateTime generatedAt,
  PdfPageFormat format = PdfPageFormat.a4,
  DateTime? reportDate,
  String? projectId,
  Map<String, Map<String, dynamic>> itemDetails = const {},
  Map<String, Map<String, dynamic>> assignments = const {},
  List<Map<String, dynamic>> costChanges = const [],
  Map<String, String> userNames = const {},
  List<Uint8List> sitePhotos = const <Uint8List>[],
}) async {
  // نص متجهي مضمّن بخط Amiri على الويب وبقية المنصات؛ لا حاجة لتحويل السطور
  // إلى صور أو لتشكيل الحروف يدوياً لأن pdf/bidi تتولى ذلك مع TextDirection.rtl.
  final fonts = await ArabicPdfFonts.load();
  final republicanEagle =
      await _loadDailyReportBrandMark('assets/icon/yemen_republic_eagle.png');
  final name = cleanArabicPdfText(projectName, placeholder: 'مشروع بدون اسم');
  final day = reportDate ?? generatedAt;
  final start = DateTime(day.year, day.month, day.day);
  final reportWeekday = HijriDate.weekdayName(start);
  final reportHijriDate = HijriDate.formatDate(start);
  final endExclusive = DateTime(day.year, day.month, day.day + 1);
  final report = SupervisorRecordedCosts.build(
    items: items,
    itemDetails: itemDetails,
    assignments: assignments,
    changes: costChanges,
    userNames: userNames,
    projectId: projectId,
    start: start,
    endExclusive: endExclusive,
  );

  const margin = 26.0;
  final doc = pw.Document(title: 'تقرير تكاليف المشروع من تسجيلات المشرف');

  doc.addPage(
    pw.MultiPage(
      pageFormat: format,
      textDirection: pw.TextDirection.rtl,
      theme: fonts.theme,
      maxPages: 1000,
      margin: const pw.EdgeInsets.all(margin),
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      header: (_) => _dailyCostPageHeader(
        fonts: fonts,
        governorate: governorate,
        weekday: reportWeekday,
        dateText: formatPdfDate(start),
        hijriText: reportHijriDate,
        reportNumber: reportNumber,
        republicanEagle: republicanEagle,
      ),
      footer: fonts.pageFooter,
      build: (_) => [
        fonts.text(
          'تقرير تكاليف المشروع من تسجيلات المشرف',
          size: 16,
          isBold: true,
        ),
        pw.SizedBox(height: 4),
        fonts.text('المشروع: $name', size: 11.5, isBold: true),
        fonts.text(
          'يوم الحركة: ${formatPdfDate(start)}    —    وقت إصدار التقرير: ${formatPdfDateTime(generatedAt)}',
          size: 9.5,
        ),
        pw.SizedBox(height: 4),
        fonts.text(
          'المصدر: ما سجّله مشرف المشروع فعلاً (كميات المشرف × الأسعار المعتمدة). '
          'أسطر جدول الأسعار الجاهزة بكميات صفرية ليست تكاليف مسجَّلة ولا تُطبع ضمن التفاصيل. '
          'الرصيد التراكمي يعكس الوضع الحالي وقت الإصدار، وصافي اليوم يُحسب من حركة حفظ المشرف.',
          size: 8.5,
          color: ArabicPdfFonts.mutedColor,
        ),
        pw.SizedBox(height: 8),
        _buildReportSummaryTable(fonts, report),
        if (report.unpricedItemCount > 0) ...[
          pw.SizedBox(height: 4),
          fonts.text(
            'تنبيه: ${report.unpricedItemCount} بند يتضمن كميات سجّلها المشرف ولم يُعتمد سعرها بعد؛ '
            'تظهر أسطرها بوصف «بانتظار اعتماد السعر» ولا تُقدَّر قيمتها من المخطط.',
            size: 8.5,
            isBold: true,
            color: const PdfColor.fromInt(0xff8a4b00),
          ),
        ],
        pw.SizedBox(height: 8),
        ..._buildCategoryComparison(fonts, report),
        pw.SizedBox(height: 10),
        fonts.text(
          'أولاً: تفاصيل التكاليف الفعلية المسجَّلة من المشرف',
          size: 12,
          isBold: true,
        ),
        pw.SizedBox(height: 5),
        if (items.isEmpty)
          _emptyBox(fonts, 'لا توجد بنود لهذا المشروع.')
        else if (report.recorded.isEmpty)
          _emptyBox(
            fonts,
            'لم يسجّل مشرف المشروع تكاليف فعلية على بنود هذا المشروع حتى وقت الإصدار.\n'
            'الأسعار المعبأة مسبقاً من جدول التحليل بانتظار إدخال الكميات لا تُعد صرفاً مسجَّلاً.',
          )
        else ...[
          for (final record in report.recorded) ...[
            _buildRecordedItemSection(fonts, record),
            pw.SizedBox(height: 9),
          ],
          pw.Container(
            color: const PdfColor.fromInt(0xffe3ebf8),
            padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: fonts.text(
              'الإجمالي العام للتكاليف الفعلية المسجَّلة: '
              '${ProjectCosts.formatMoney(report.actualTotal)}',
              size: 11.5,
              isBold: true,
            ),
          ),
        ],
        if (report.pending.isNotEmpty) ...[
          pw.SizedBox(height: 12),
          fonts.text(
            'ثانياً: بنود لم تُسجَّل لها تكاليف فعلية بعد (${report.pending.length})',
            size: 11,
            isBold: true,
          ),
          pw.SizedBox(height: 4),
          _buildPendingItemsTable(fonts, report.pending),
        ],
      ],
    ),
  );
  _appendSitePhotoPages(
    doc: doc,
    fonts: fonts,
    projectName: name,
    governorate: governorate,
    reportDate: start,
    weekday: reportWeekday,
    dateText: formatPdfDate(start),
    hijriText: reportHijriDate,
    reportNumber: reportNumber,
    format: format,
    photos: sitePhotos,
    republicanEagle: republicanEagle,
  );
  return doc.save();
}

pw.Widget _dailyCostPageHeader({
  required ArabicPdfFonts fonts,
  required String governorate,
  required String weekday,
  required String dateText,
  required String hijriText,
  required String reportNumber,
  required pw.MemoryImage? republicanEagle,
}) =>
    pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 8),
      padding: const pw.EdgeInsets.all(5),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: _costBorderColor, width: .6),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: [
          // RTL order: government at right, eagle centered, metadata at left.
          pw.Expanded(flex: 3, child: _dailyCostStateBlock(fonts, governorate)),
          pw.Expanded(
            flex: 4,
            child: pw.Center(
              child: republicanEagle == null
                  ? pw.SizedBox(height: 82)
                  : pw.Image(
                      republicanEagle,
                      width: 135,
                      height: 82,
                      fit: pw.BoxFit.contain,
                    ),
            ),
          ),
          pw.Expanded(
            flex: 3,
            child: _dailyCostDateTable(
              fonts: fonts,
              weekday: weekday,
              dateText: dateText,
              hijriText: hijriText,
              reportNumber: reportNumber,
            ),
          ),
        ],
      ),
    );

pw.Widget _dailyCostDateTable({
  required ArabicPdfFonts fonts,
  required String weekday,
  required String dateText,
  required String hijriText,
  required String reportNumber,
}) {
  pw.Widget label(String value) => pw.Container(
        color: _costHeaderColor,
        padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 3),
        child: fonts.text(value, size: 7.5, isBold: true, align: pw.TextAlign.center),
      );
  pw.Widget value(String text) => pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 3),
        child: fonts.text(text, size: 7.5, isBold: true, align: pw.TextAlign.center),
      );
  pw.TableRow row(String labelText, String valueText) => pw.TableRow(
        children: rtlTableColumns(<pw.Widget>[
          label('$labelText :'),
          value(valueText),
        ]),
      );

  return pw.Table(
    border: pw.TableBorder.all(color: _costBorderColor, width: .55),
    columnWidths: rtlTableColumnWidths(const <pw.TableColumnWidth>[
      pw.FlexColumnWidth(1),
      pw.FlexColumnWidth(1),
    ]),
    defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
    children: [
      row('اليوم', weekday),
      row('التاريخ', dateText),
      row('الموافق', hijriText),
      row('العدد', reportNumber == '—' ? '—' : '( $reportNumber )'),
    ],
  );
}

pw.Widget _dailyCostStateBlock(ArabicPdfFonts fonts, String governorate) =>
    pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.end,
      children: [
        fonts.text('الجمهورية اليمنية', size: 9.5, isBold: true, align: pw.TextAlign.right),
        if (governorate.trim().isNotEmpty)
          fonts.text('محافظة ${governorate.trim()}', size: 8.5, align: pw.TextAlign.right),
        fonts.text(
          'الوحدة التنفيذية لصيانة الطرق والأماكن العامة',
          size: 7.5,
          align: pw.TextAlign.right,
        ),
      ],
    );

Future<pw.MemoryImage?> _loadDailyReportBrandMark(String assetPath) async {
  try {
    final data = await rootBundle.load(assetPath);
    final bytes =
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    return bytes.isEmpty ? null : pw.MemoryImage(bytes);
  } catch (_) {
    return null;
  }
}

const _costBorderColor = PdfColor.fromInt(0xff87919e);
const _costHeaderColor = PdfColor.fromInt(0xffdbe3f3);
const _costSummaryColor = PdfColor.fromInt(0xfff2f4f8);
const _costNoteColor = PdfColor.fromInt(0xfffdf4e7);

void _appendSitePhotoPages({
  required pw.Document doc,
  required ArabicPdfFonts fonts,
  required String projectName,
  required String governorate,
  required DateTime reportDate,
  required String weekday,
  required String dateText,
  required String hijriText,
  required String reportNumber,
  required PdfPageFormat format,
  required List<Uint8List> photos,
  required pw.MemoryImage? republicanEagle,
}) {
  if (photos.isEmpty) return;

  const photosPerPage = 4;
  final pageCount = (photos.length + photosPerPage - 1) ~/ photosPerPage;

  for (var pageIndex = 0; pageIndex < pageCount; pageIndex++) {
    final start = pageIndex * photosPerPage;
    final end = start + photosPerPage < photos.length
        ? start + photosPerPage
        : photos.length;
    final pageChildren = <pw.Widget>[
      _dailyCostPageHeader(
        fonts: fonts,
        governorate: governorate,
        weekday: weekday,
        dateText: dateText,
        hijriText: hijriText,
        reportNumber: reportNumber,
        republicanEagle: republicanEagle,
      ),
      pw.Container(
        color: _costHeaderColor,
        padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            fonts.text(
              'صور فوتوغرافية للأعمال المنفذة في الموقع',
              size: 11,
              isBold: true,
            ),
            fonts.text(
              'المشروع: $projectName    —    يوم التقرير: ${formatPdfDate(reportDate)}',
              size: 8,
            ),
            fonts.text(
              'صفحة الصور ${pageIndex + 1} من $pageCount',
              size: 8,
              color: ArabicPdfFonts.mutedColor,
            ),
          ],
        ),
      ),
      pw.SizedBox(height: 8),
    ];

    for (var photoIndex = start; photoIndex < end; photoIndex += 2) {
      final hasSecondPhoto = photoIndex + 1 < end;
      pageChildren.add(
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 8),
          // pw.Row يرتب العناصر مادياً من اليسار؛ نعكسها لتبدأ الصورة من اليمين.
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                child: hasSecondPhoto
                    ? _sitePhotoTile(
                        fonts,
                        photos[photoIndex + 1],
                        photoIndex + 2,
                      )
                    : pw.SizedBox(height: 190),
              ),
              pw.SizedBox(width: 8),
              pw.Expanded(
                child: _sitePhotoTile(
                  fonts,
                  photos[photoIndex],
                  photoIndex + 1,
                ),
              ),
            ],
          ),
        ),
      );
    }

    doc.addPage(
      pw.Page(
        pageFormat: format,
        textDirection: pw.TextDirection.rtl,
        theme: fonts.theme,
        margin: const pw.EdgeInsets.all(26),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: pageChildren,
        ),
      ),
    );
  }
}

pw.Widget _sitePhotoTile(ArabicPdfFonts fonts, Uint8List bytes, int number) =>
    pw.Container(
      height: 190,
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: _costBorderColor, width: .6),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Expanded(
            child: pw.Image(pw.MemoryImage(bytes), fit: pw.BoxFit.cover),
          ),
          pw.Container(
            width: double.infinity,
            color: _costSummaryColor,
            padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            child: fonts.text('صورة موقع $number', size: 8),
          ),
        ],
      ),
    );

pw.Widget _emptyBox(ArabicPdfFonts fonts, String message) => pw.Container(
      padding: const pw.EdgeInsets.all(12),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: _costBorderColor, width: .6),
      ),
      child: fonts.text(message, size: 10, align: pw.TextAlign.center),
    );

pw.Widget _summaryCell(
  ArabicPdfFonts fonts,
  String value, {
  bool isLabel = false,
  bool highlight = false,
}) {
  return pw.Container(
    color: isLabel
        ? _costSummaryColor
        : (highlight ? const PdfColor.fromInt(0xffe3ebf8) : null),
    padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
    child: fonts.text(value, size: 8.8, isBold: isLabel || highlight),
  );
}

pw.Widget _buildReportSummaryTable(
  ArabicPdfFonts fonts,
  SupervisorRecordedCosts report,
) {
  pw.TableRow pair(
    String label1,
    String value1,
    String label2,
    String value2, {
    bool highlight = false,
  }) =>
      pw.TableRow(
        children: rtlTableColumns(<pw.Widget>[
          _summaryCell(fonts, label1, isLabel: true),
          _summaryCell(fonts, value1, highlight: highlight),
          _summaryCell(fonts, label2, isLabel: true),
          _summaryCell(fonts, value2, highlight: highlight),
        ]),
      );

  final rows = <pw.TableRow>[
    pair(
      'صافي تسجيلات المشرف في يوم التقرير',
      ProjectCosts.formatMoney(report.supervisorChange),
      'أثر تحديث الأسعار في اليوم (منفصل)',
      ProjectCosts.formatMoney(report.priceChange),
      highlight: true,
    ),
    pair(
      'إجمالي الفعلي المسجَّل (تراكمي)',
      ProjectCosts.formatMoney(report.actualTotal),
      'إجمالي المخطط للبنود (للمقارنة)',
      ProjectCosts.formatMoney(report.plannedTotal),
      highlight: true,
    ),
    pair(
      'الفرق عن المخطط (فعلي ناقص مخطط)',
      ProjectCosts.formatMoney(report.variance),
      'البنود المسجَّلة / إجمالي البنود',
      '${report.recorded.length} / ${report.items.length}',
    ),
    pair(
      'عدد الأسطر المسجَّلة',
      '${report.recordedLineCount}',
      'بنود بانتظار تسجيل المشرف',
      '${report.pending.length}',
    ),
  ];

  return pw.Table(
    border: pw.TableBorder.all(color: _costBorderColor, width: .55),
    columnWidths: rtlTableColumnWidths(const <pw.TableColumnWidth>[
      pw.FlexColumnWidth(31),
      pw.FlexColumnWidth(19),
      pw.FlexColumnWidth(31),
      pw.FlexColumnWidth(19),
    ]),
    defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
    children: rows,
  );
}

List<pw.Widget> _buildCategoryComparison(
  ArabicPdfFonts fonts,
  SupervisorRecordedCosts report,
) {
  final actual = report.actualByCategory;
  final planned = report.plannedByCategory;
  final categories = ProjectCosts.categories
      .where(
        (c) => (actual[c.key] ?? 0).abs() > 0.005 || (planned[c.key] ?? 0) > 0.005,
      )
      .toList();
  if (categories.isEmpty) return const <pw.Widget>[];

  pw.Widget cell(String text, {bool bold = false, bool shade = false}) =>
      pw.Container(
        color: shade ? _costSummaryColor : null,
        padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 3.5),
        child: fonts.text(text, size: 8.8, isBold: bold),
      );

  return <pw.Widget>[
    fonts.text('ملخص الأقسام: الفعلي المسجَّل مقابل المخطط', size: 11, isBold: true),
    pw.SizedBox(height: 4),
    pw.Table(
      border: pw.TableBorder.all(color: _costBorderColor, width: .55),
      columnWidths: rtlTableColumnWidths(const <pw.TableColumnWidth>[
        pw.FlexColumnWidth(34),
        pw.FlexColumnWidth(22),
        pw.FlexColumnWidth(22),
        pw.FlexColumnWidth(22),
      ]),
      defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
      children: [
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: _costHeaderColor),
          children: rtlTableColumns(<pw.Widget>[
            cell('القسم', bold: true),
            cell('الفعلي المسجَّل', bold: true),
            cell('المخطط', bold: true),
            cell('الفرق', bold: true),
          ]),
        ),
        for (final category in categories)
          pw.TableRow(
            children: rtlTableColumns(<pw.Widget>[
              cell(category.shortLabel),
              cell(ProjectCosts.formatMoney(actual[category.key] ?? 0)),
              cell(ProjectCosts.formatMoney(planned[category.key] ?? 0)),
              cell(
                ProjectCosts.formatMoney(
                  (actual[category.key] ?? 0) - (planned[category.key] ?? 0),
                ),
              ),
            ]),
          ),
        pw.TableRow(
          children: rtlTableColumns(<pw.Widget>[
            cell('الإجمالي', bold: true, shade: true),
            cell(
              ProjectCosts.formatMoney(report.actualTotal),
              bold: true,
              shade: true,
            ),
            cell(
              ProjectCosts.formatMoney(report.plannedTotal),
              bold: true,
              shade: true,
            ),
            cell(
              ProjectCosts.formatMoney(report.variance),
              bold: true,
              shade: true,
            ),
          ]),
        ),
      ],
    ),
  ];
}

pw.Widget _buildRecordedItemSection(
  ArabicPdfFonts fonts,
  SupervisorItemCostRecord record,
) {
  final title = record.code.isEmpty
      ? record.name
      : '${record.name} (${record.code})';
  final savedLabel = record.recordedAt != null
      ? formatPdfDateTime(record.recordedAt!)
      : (record.hasSupervisorStamp
          ? 'محفوظ من شاشة المشرف'
          : 'رصيد فعلي محفوظ قبل تفعيل ختم وقت الحفظ');
  final quantityLabel =
      'الكمية المنفذة: ${ProjectCosts.formatNumber(record.executedQuantity)} من '
      '${ProjectCosts.formatNumber(record.contractQuantity)}'
      '${record.unit.isEmpty ? '' : ' ${record.unit}'}';

  final header = pw.Container(
    color: _costSummaryColor,
    padding: const pw.EdgeInsets.fromLTRB(7, 5, 7, 5),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        fonts.text('البند: $title', size: 11, isBold: true),
        if (record.typeName.isNotEmpty)
          fonts.text('نوع البند: ${record.typeName}', size: 8.5),
        pw.SizedBox(height: 2),
        fonts.text(
          'سجّل التكلفة: ${record.supervisorName}    —    آخر حفظ: $savedLabel',
          size: 8.5,
        ),
        fonts.text(
          '$quantityLabel    —    المخطط: ${ProjectCosts.formatMoney(record.plannedTotal)}'
          '    —    الفعلي المسجَّل: ${ProjectCosts.formatMoney(record.actualTotal)}',
          size: 8.5,
        ),
        if (record.dayChange.abs() > 0.005)
          fonts.text(
            'صافي ما سجّله المشرف على هذا البند في يوم التقرير: '
            '${ProjectCosts.formatMoney(record.dayChange)}',
            size: 8.5,
            isBold: true,
          ),
        if (!record.hasSupervisorStamp && record.recordedLineCount > 0)
          fonts.text(
            'ملاحظة: هذا الرصيد سبق تفعيل ختم المشرف؛ اسم المشرف المعروض هو المشرف المسند للبند.',
            size: 8,
            color: ArabicPdfFonts.mutedColor,
          ),
      ],
    ),
  );

  pw.Widget cell(
    String value, {
    double size = 8.6,
    bool isBold = false,
    PdfColor? fill,
    PdfColor? color,
  }) =>
      pw.Container(
        color: fill,
        padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 3.5),
        child: fonts.text(value, size: size, isBold: isBold, color: color),
      );

  final rows = <pw.TableRow>[
    pw.TableRow(
      decoration: const pw.BoxDecoration(color: _costHeaderColor),
      children: rtlTableColumns(<pw.Widget>[
        cell('التصنيف', size: 9, isBold: true),
        cell('البيان والكمية المسجَّلة', size: 9, isBold: true),
        cell('السعر المعتمد', size: 9, isBold: true),
        cell('التكلفة', size: 9, isBold: true),
      ]),
    ),
  ];

  for (final schema in CostLineSchema.ordered) {
    final category = ProjectCosts.categories.firstWhere(
      (entry) => entry.key == schema.kind.categoryKey,
    );
    for (final line in record.recordedLines[schema.kind]) {
      final consumed = schema.hasConsumedQuantity(line);
      final price = CostLineSchema.number(line, schema.priceKey);
      final unpriced = consumed && price <= 0 && schema.costOf(line) <= 0;
      final priceText = !consumed
          ? '—'
          : (price > 0 ? ProjectCosts.formatMoney(price) : 'بلا سعر');
      final description = <String>[
        schema.describe(line),
        schema.describeRecordedQuantity(line),
      ].join('\n');
      rows.add(
        pw.TableRow(
          children: rtlTableColumns(<pw.Widget>[
            cell(
              category.shortLabel,
              fill: unpriced ? _costNoteColor : null,
            ),
            cell(
              description,
              fill: unpriced ? _costNoteColor : null,
            ),
            cell(
              priceText,
              fill: unpriced ? _costNoteColor : null,
              color: unpriced ? const PdfColor.fromInt(0xff8a4b00) : null,
            ),
            cell(
              ProjectCosts.formatMoney(schema.costOf(line)),
              isBold: true,
              fill: unpriced ? _costNoteColor : null,
            ),
          ]),
        ),
      );
    }

    final remainder = record.unitemizedOf(schema.kind);
    if (remainder > 0.01) {
      rows.add(
        pw.TableRow(
          children: rtlTableColumns(<pw.Widget>[
            cell(category.shortLabel, fill: _costSummaryColor),
            cell(
              'رصيد فعلي محفوظ للقسم بلا أسطر كميات مفصلة',
              fill: _costSummaryColor,
            ),
            cell('—', fill: _costSummaryColor),
            cell(
              ProjectCosts.formatMoney(remainder),
              isBold: true,
              fill: _costSummaryColor,
            ),
          ]),
        ),
      );
    }
  }

  rows.add(
    pw.TableRow(
      children: rtlTableColumns(<pw.Widget>[
        cell('إجمالي البند', size: 9, isBold: true, fill: _costSummaryColor),
        cell(
          'عدد الأسطر المسجَّلة: ${record.recordedLineCount}',
          size: 8.8,
          isBold: true,
          fill: _costSummaryColor,
        ),
        cell('', fill: _costSummaryColor),
        cell(
          ProjectCosts.formatMoney(record.actualTotal),
          size: 9,
          isBold: true,
          fill: _costSummaryColor,
        ),
      ]),
    ),
  );

  final table = pw.Table(
    border: pw.TableBorder.all(color: _costBorderColor, width: .55),
    // pw.Table يرسم الفهرس 0 يساراً؛ rtlTableColumns يجعل «التصنيف» في اليمين.
    columnWidths: rtlTableColumnWidths(const <pw.TableColumnWidth>[
      pw.FlexColumnWidth(18),
      pw.FlexColumnWidth(44),
      pw.FlexColumnWidth(18),
      pw.FlexColumnWidth(20),
    ]),
    defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
    children: rows,
  );

  return pw.Container(
    decoration: pw.BoxDecoration(
      border: pw.Border.all(color: _costBorderColor, width: .6),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [header, table],
    ),
  );
}

pw.Widget _buildPendingItemsTable(
  ArabicPdfFonts fonts,
  List<SupervisorItemCostRecord> pending,
) {
  pw.Widget cell(String value, {bool bold = false, PdfColor? fill}) =>
      pw.Container(
        color: fill,
        padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 3),
        child: fonts.text(value, size: 8.4, isBold: bold),
      );

  return pw.Table(
    border: pw.TableBorder.all(color: _costBorderColor, width: .5),
    columnWidths: rtlTableColumnWidths(const <pw.TableColumnWidth>[
      pw.FlexColumnWidth(36),
      pw.FlexColumnWidth(24),
      pw.FlexColumnWidth(20),
      pw.FlexColumnWidth(20),
    ]),
    defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
    children: [
      pw.TableRow(
        decoration: const pw.BoxDecoration(color: _costHeaderColor),
        children: rtlTableColumns(<pw.Widget>[
          cell('البند', bold: true),
          cell('المشرف المسند', bold: true),
          cell('المنفذ / التعاقدي', bold: true),
          cell('الحالة', bold: true),
        ]),
      ),
      for (final record in pending)
        pw.TableRow(
          children: rtlTableColumns(<pw.Widget>[
            cell(
              record.code.isEmpty
                  ? record.name
                  : '${record.name} (${record.code})',
            ),
            cell(record.assignedSupervisorName),
            cell(
              '${ProjectCosts.formatNumber(record.executedQuantity)} / '
              '${ProjectCosts.formatNumber(record.contractQuantity)}'
              '${record.unit.isEmpty ? '' : ' ${record.unit}'}',
            ),
            cell(
              record.hasExecutionWithoutCost
                  ? 'كمية منفذة بلا تكاليف مسجَّلة'
                  : 'لم يسجّل تكاليف بعد',
            ),
          ]),
        ),
    ],
  );
}
