import '../../core/widgets/report_photo.dart';
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/services/supabase_storage_service.dart';
import '../../core/services/project_access.dart';
import '../../core/services/project_team.dart';
import '../../core/utils/report_photo_paths.dart';
import '../../core/utils/supervisor_daily_report.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/widgets/app_widgets.dart';
import 'daily_report_draft.dart';
import 'daily_report_output_page.dart';
import 'daily_report_preview_page.dart';

/// نموذج تقرير الموقع اليومي، منسق كصفحة تقرير قابلة للتعبئة والحفظ.
class DailyReportFormPage extends StatefulWidget {
  const DailyReportFormPage({
    super.key,
    this.projectIds = const <String>[],
    this.fixedProjectId,
  });

  final List<String> projectIds;

  /// إن حُدِّد مشروع واحد من شاشة الاختيار يُقفل حقل المشروع عليه.
  final String? fixedProjectId;

  @override
  State<DailyReportFormPage> createState() => _DailyReportFormPageState();
}

class _DailyReportFormPageState extends State<DailyReportFormPage> {
  final _firestore = FirebaseFirestore.instance;
  final _workController = TextEditingController();
  final _notesController = TextEditingController();
  final _engineerController = TextEditingController();
  final _sectorOfficerController = TextEditingController();
  final _imagePicker = ImagePicker();
  final List<_ReportRowControllers> _workers = [_ReportRowControllers.worker()];
  final List<_ReportRowControllers> _equipment = [_ReportRowControllers.equipment()];
  final List<_ReportRowControllers> _materials = [_ReportRowControllers.material()];
  final List<_FuelRowControllers> _fuel = [_FuelRowControllers()];
  final List<String> _photoUrls = [];
  List<String> _sitePhotoUrls = const <String>[];
  bool _loadingSitePhotos = false;
  int _sitePhotoLoadGeneration = 0;

  DateTime _date = DateTime.now();
  String? _projectId;
  bool _loadingProjects = true;
  bool _saving = false;
  ProjectAccess _access = ProjectAccess.pending;
  bool _uploadingPhotos = false;
  List<QueryDocumentSnapshot<Map<String, dynamic>>> _projects = [];

  @override
  void initState() {
    super.initState();
    _loadProjects();
  }

  @override
  void dispose() {
    _workController.dispose();
    _notesController.dispose();
    _engineerController.dispose();
    _sectorOfficerController.dispose();
    for (final row in [..._workers, ..._equipment, ..._materials]) {
      row.dispose();
    }
    for (final row in _fuel) {
      row.dispose();
    }
    super.dispose();
  }

  Future<void> _loadProjects() async {
    try {
      final access = await ProjectAccess.resolve(
        userProjectIds: widget.projectIds,
      );
      if (!access.isResolved || !access.scope.isValid) {
        throw StateError('تعذر التحقق من نطاق المحافظة والإسناد.');
      }
      final requested = widget.projectIds
          .map((id) => id.trim())
          .where((id) => id.isNotEmpty)
          .toSet();
      if (!access.unrestricted && !access.projectIds.containsAll(requested)) {
        throw StateError('أحد المشاريع خارج نطاق المحافظة أو الإسناد.');
      }
      final documents = await access
          .projectsStream(_firestore.collection('projects'))
          .first;
      final projects = documents
          .where((doc) => requested.isEmpty || requested.contains(doc.id))
          .toList()
        ..sort((a, b) => _projectName(a.data()).compareTo(_projectName(b.data())));
      if (!mounted) return;
      setState(() {
        _access = access;
        _projects = projects;
        final fixed = widget.fixedProjectId?.trim() ?? '';
        _projectId = fixed.isNotEmpty && projects.any((p) => p.id == fixed)
            ? fixed
            : (projects.isEmpty ? null : projects.first.id);
        _loadingProjects = false;
      });
      if (_projectId != null) {
        unawaited(_refreshSitePhotos());
        unawaited(_refreshEngineerName());
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingProjects = false);
      _toast('تعذر تحميل المشاريع: $e', error: true);
    }
  }

  Future<void> _refreshEngineerName() async {
    final projectId = _projectId;
    _engineerController.clear();
    if (projectId == null) return;
    final name = await ProjectTeam.reportEngineerName(projectId);
    if (!mounted || _projectId != projectId) return;
    setState(() => _engineerController.text = name);
  }

  String _projectName(Map<String, dynamic> data) {
    return (data['name'] ?? data['projectName'] ?? 'مشروع بدون اسم').toString();
  }

  String _dateLabel(DateTime d) => '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';

  DateTime? _dateOf(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value.trim());
    return null;
  }

  String _imageExtension(String name) {
    final extension = name.contains('.') ? name.split('.').last.toLowerCase() : 'jpg';
    return const {'jpg', 'jpeg', 'png', 'webp', 'heic'}.contains(extension)
        ? extension
        : 'jpg';
  }

  Future<void> _chooseDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      helpText: 'اختر تاريخ التقرير',
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child!,
      ),
    );
    if (selected != null) {
      setState(() => _date = selected);
      await _refreshSitePhotos();
    }
  }

  Future<void> _refreshSitePhotos() async {
    final projectId = _projectId;
    if (projectId == null) return;
    final generation = ++_sitePhotoLoadGeneration;
    if (mounted) setState(() => _loadingSitePhotos = true);
    try {
      final urls = await _loadProjectPhotos(projectId: projectId, date: _date);
      if (!mounted || generation != _sitePhotoLoadGeneration) return;
      setState(() {
        _sitePhotoUrls = urls;
        _loadingSitePhotos = false;
      });
    } catch (_) {
      if (!mounted || generation != _sitePhotoLoadGeneration) return;
      setState(() {
        _sitePhotoUrls = const <String>[];
        _loadingSitePhotos = false;
      });
    }
  }

  Future<void> _addPhotos() async {
    final projectId = _projectId;
    if (projectId == null || !_access.allows(projectId)) {
      _toast('اختر مشروعاً مسموحاً أولاً.', error: true);
      return;
    }
    try {
      final picked = await _imagePicker.pickMultiImage(
        maxWidth: 2048,
        maxHeight: 2048,
        imageQuality: 82,
        // إخراج JPEG دائمًا: الصور الأصلية بصيغة HEIC قد لا تُفكّكها بعض المنصات
        // عند بناء ملف الـ PDF فتُتخطى، أما JPEG فيُقرأ على كل المنصات.
        imageFormat: ImageFormat.jpeg,
      );
      if (picked.isEmpty) return;
      setState(() => _uploadingPhotos = true);
      final reportId = '${projectId}_${DateTime.now().millisecondsSinceEpoch}';
      final urls = <String>[];
      for (var i = 0; i < picked.length; i++) {
        final image = picked[i];
        final bytes = await image.readAsBytes();
        final extension = _imageExtension(image.name);
        final url = await SupabaseStorageService.instance.uploadImage(
          bytes: bytes,
          fileName: reportPhotoUploadFileName(
            projectId: projectId,
            suffix: 'report_${reportId}_${i + 1}.$extension',
          ),
          // Upload directly under the configured storage root.
          folder: 'admin/assets',
        );
        urls.add(url);
      }
      if (!mounted) return;
      setState(() {
        _photoUrls.addAll(urls);
        _uploadingPhotos = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _uploadingPhotos = false);
      _toast('تعذر رفع الصور. تحقق من إعداد التخزين ثم أعد المحاولة.\n$e', error: true);
    }
  }

  Map<String, dynamic> _rowData(_ReportRowControllers row) => row.toMap();

  /// صف معدات لمعاينة النموذج: الكود والساعات والديزل من النموذج نفسه حين
  /// تتوفر حقولها، وإلا يبقى الصف بالاسم والساعات فقط.
  Map<String, dynamic> _equipmentRowData(_ReportRowControllers row) => row.toMap();

  Future<Map<String, dynamic>> _loadSupervisorCosts() =>
      loadSupervisorDailyReportSnapshot(
        firestore: _firestore,
        projectId: _projectId!,
        reportDate: _date,
      );

  Future<List<String>> _loadProjectPhotos({
    String? projectId,
    DateTime? date,
  }) async {
    final targetProjectId = projectId ?? _projectId;
    final targetDate = date ?? _date;
    if (targetProjectId == null) return const <String>[];
    final snapshot = await _firestore
        .collection('daily_project_photos')
        .where('projectId', isEqualTo: targetProjectId)
        .get();
    return snapshot.docs
        .map((doc) => doc.data())
        .where((data) {
          final photoDate =
              _dateOf(data['reportDate']) ?? _dateOf(data['createdAt']);
          return photoDate != null &&
              photoDate.year == targetDate.year &&
              photoDate.month == targetDate.month &&
              photoDate.day == targetDate.day;
        })
        .map((data) => (data['photoUrl'] ?? '').toString().trim())
        .where((url) => url.isNotEmpty)
        .toSet()
        .toList();
  }

  /// العدد: تسلسل التقرير ضمن تقارير المشروع حتى يوم التقرير.
  Future<int> _nextReportNumber() async {
    try {
      final snapshot = await _firestore
          .collection('daily_site_reports')
          .where('projectId', isEqualTo: _projectId)
          .get();
      final dayStart = DateTime(_date.year, _date.month, _date.day);
      var number = 1;
      for (final doc in snapshot.docs) {
        final raw = doc.data()['reportDate'];
        final date = raw is Timestamp ? raw.toDate() : raw is DateTime ? raw : null;
        if (date == null || date.isBefore(dayStart)) number++;
      }
      return number;
    } catch (_) {
      return 1;
    }
  }

  Future<void> _save() async {
    if (_projectId == null || !_access.allows(_projectId)) {
      _toast('اختر المشروع أولاً.', error: true);
      return;
    }
    if (_workController.text.trim().isEmpty) {
      _toast('أدخل ملخص الأعمال المنفذة.', error: true);
      return;
    }
    if (_uploadingPhotos) {
      _toast('انتظر حتى يكتمل رفع الصور.');
      return;
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      _toast('يجب تسجيل الدخول أولاً.', error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      final project = _projects.firstWhere((p) => p.id == _projectId);
      final supervisorSnapshot = await _loadSupervisorCosts();
      final galleryPhotos = await _loadProjectPhotos();
      final reportPhotos = <String>{..._photoUrls, ...galleryPhotos}.toList();
      final reportNumber = await _nextReportNumber();
      final report = await _firestore.collection('daily_site_reports').add({
        ...supervisorSnapshot,
        'projectId': _projectId,
        'projectName': _projectName(project.data()),
        if (_access.scope.isScoped) ...<String, dynamic>{
          'governorateId': _access.scope.governorateId,
          'governorateName': _access.scope.governorateName,
        },
        'reportDate': Timestamp.fromDate(DateTime(_date.year, _date.month, _date.day)),
        'reportNumber': reportNumber,
        'workDescription': _workController.text.trim(),
        'workers': _workers.map(_rowData).where((r) => r['name'].toString().trim().isNotEmpty).toList(),
        'equipment': _equipment.map(_rowData).where((r) => r['name'].toString().trim().isNotEmpty).toList(),
        'materials': _materials.map(_rowData).where((r) => r['name'].toString().trim().isNotEmpty).toList(),
        'fuel': _fuel.map((row) => row.toMap()).where((r) => r['name'].toString().trim().isNotEmpty).toList(),
        'engineerName': supervisorSnapshot['engineerName'],
        'engineerNameSource': 'projectSupervisor',
        'sectorOfficer': _sectorOfficerController.text.trim(),
        'notes': _notesController.text.trim(),
        'photoUrls': reportPhotos,
        'createdBy': user.uid,
        'createdAt': FieldValue.serverTimestamp(),
      });
      if (!mounted) return;
      await Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => DailyReportOutputPage(
            reportId: report.id,
            access: _access,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      _toast('تعذر حفظ التقرير: $e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// ما كتبه المشرف في النموذج الآن، يُمرَّر لمعاينة «نموذج التقرير اليومي».
  Map<String, dynamic> _draftMap() => <String, dynamic>{
        'workDescription': _workController.text.trim(),
        'notes': _notesController.text.trim(),
        'engineerName': _engineerController.text.trim(),
        'sectorOfficer': _sectorOfficerController.text.trim(),
        'workers': _workers.map(_rowData).toList(),
        'equipment': _equipment.map(_equipmentRowData).toList(),
        'materials': _materials.map(_rowData).toList(),
        'fuel': _fuel.map((row) => row.toMap()).toList(),
        'photoUrls': _photoUrls,
      };

  /// معاينة التقرير بكل صفحاته قبل الحفظ.
  Future<void> _preview() async {
    if (_projectId == null) {
      _toast('اختر المشروع أولاً.', error: true);
      return;
    }
    await _refreshSitePhotos();
    if (!mounted) return;
    final project = _projects.firstWhere((p) => p.id == _projectId);
    final previewDraft = _draftMap()
      ..['photoUrls'] = <String>{..._photoUrls, ..._sitePhotoUrls}.toList();
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => DailyReportPreviewPage(
          projectId: _projectId!,
          projectName: _projectName(project.data()),
          date: _date,
          draft: previewDraft,
        ),
      ),
    );
  }

  void _toast(String message, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message, textDirection: TextDirection.rtl),
      backgroundColor: error ? AppColors.danger : AppColors.success,
    ));
  }

  void _addRow(List<_ReportRowControllers> rows, String type) {
    setState(() => rows.add(_ReportRowControllers.forType(type)));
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
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: const Text('نموذج التقرير اليومي'),
          centerTitle: true,
          bottom: const PreferredSize(
            preferredSize: Size.fromHeight(38),
            child: Padding(
              padding: EdgeInsets.only(bottom: 5),
              child: ReportIdentityMarks(height: 31),
            ),
          ),
          actions: [
            IconButton(
              tooltip: 'معاينة النموذج',
              onPressed: _saving ? null : _preview,
              icon: const Icon(Icons.preview_outlined),
            ),
            IconButton(
              tooltip: 'حفظ التقرير',
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.save_outlined),
            ),
          ],
        ),
        body: _loadingProjects
            ? const AppLoading(message: 'جاري تحميل المشاريع...')
            : _projects.isEmpty
                ? const AppEmpty(
                    icon: Icons.business_outlined,
                    message: 'لا توجد مشاريع مرتبطة بحسابك.',
                  )
                : ListView(
                    padding: EdgeInsets.fromLTRB(
                      horizontalGutter,
                      20,
                      horizontalGutter,
                      36,
                    ),
                    children: [
                      _reportBanner(),
                      const SizedBox(height: 8),
                      _actualCostsNotice(),
                      const SizedBox(height: 12),
                      _section('بيانات التقرير', Icons.assignment_outlined, [
                        DropdownButtonFormField<String>(
                          value: _projectId,
                          decoration: InputDecoration(
                            labelText: 'اسم المشروع',
                            prefixIcon: const Icon(Icons.domain_outlined),
                            helperText: (widget.fixedProjectId ?? '').isEmpty
                                ? null
                                : 'المشروع محدّد من شاشة الاختيار',
                          ),
                          items: _projects.map((p) => DropdownMenuItem(value: p.id, child: Text(_projectName(p.data()), overflow: TextOverflow.ellipsis))).toList(),
                          onChanged: (widget.fixedProjectId ?? '').isEmpty
                              ? (value) {
                                  setState(() {
                                    _projectId = value;
                                    _sitePhotoUrls = const <String>[];
                                  });
                                  unawaited(_refreshSitePhotos());
                                  unawaited(_refreshEngineerName());
                                }
                              : null,
                        ),
                        const SizedBox(height: 10),
                        InkWell(
                          onTap: _chooseDate,
                          borderRadius: BorderRadius.circular(12),
                          child: InputDecorator(
                            decoration: const InputDecoration(labelText: 'تاريخ التقرير', prefixIcon: Icon(Icons.calendar_today_outlined)),
                            child: Text(_dateLabel(_date)),
                          ),
                        ),
                        const SizedBox(height: 10),
                        LayoutBuilder(builder: (context, constraints) {
                          final engineerField = TextField(
                            controller: _engineerController,
                            readOnly: true,
                            decoration: const InputDecoration(labelText: 'المهندس المنفذ / مهندس المشروع', hintText: 'يُقرأ من المشرف المرتبط بالمشروع', isDense: true, border: OutlineInputBorder()),
                          );
                          final sectorField = TextField(
                            controller: _sectorOfficerController,
                            decoration: const InputDecoration(labelText: 'ضابط القطاع', hintText: 'م/ الاسم', isDense: true, border: OutlineInputBorder()),
                          );
                          if (constraints.maxWidth < 420) {
                            return Column(children: [
                              engineerField,
                              const SizedBox(height: 8),
                              sectorField,
                            ]);
                          }
                          return Row(children: [
                            Expanded(child: engineerField),
                            const SizedBox(width: 8),
                            Expanded(child: sectorField),
                          ]);
                        }),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _workController,
                          minLines: 3,
                          maxLines: 6,
                          decoration: const InputDecoration(labelText: 'الأعمال المنفذة اليوم', hintText: 'اكتب وصف الأعمال وموقع التنفيذ والكميات المنجزة...', alignLabelWithHint: true),
                        ),
                      ]),
                      const SizedBox(height: 12),
                      _rowsSection('القوى العاملة', Icons.groups_outlined, _workers, 'worker'),
                      const SizedBox(height: 12),
                      _rowsSection('الآليات والمعدات', Icons.construction_outlined, _equipment, 'equipment'),
                      const SizedBox(height: 12),
                      _rowsSection('المواد الواردة والمستخدمة', Icons.inventory_2_outlined, _materials, 'material'),
                      const SizedBox(height: 12),
                      _fuelSection(),
                      const SizedBox(height: 12),
                      _section('صور توثيق الأعمال', Icons.photo_library_outlined, [
                        Text('أرفق صوراً مباشرة، وسيُضم التقرير أيضاً صور المشروع المضافة في اليوم نفسه للمشروع المحدد.', style: TextStyle(color: Colors.grey.shade700, fontSize: 13)),
                        const SizedBox(height: 10),
                        if (_loadingSitePhotos)
                          const Padding(
                            padding: EdgeInsets.only(bottom: 8),
                            child: LinearProgressIndicator(minHeight: 2),
                          ),
                        if (_sitePhotoUrls.isNotEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(
                              'صور الموقع لهذا اليوم (${_sitePhotoUrls.length}) ستُرفق تلقائياً بالتقرير',
                              style: const TextStyle(
                                color: AppColors.primary,
                                fontWeight: FontWeight.w600,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                        Wrap(spacing: 8, runSpacing: 8, children: [
                          ..._sitePhotoUrls.map((url) => ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: ReportPhoto(
                                  url,
                                  projectId: _projectId,
                                  width: 92,
                                  height: 82,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => _photoPlaceholder(),
                                ),
                              )),
                          ..._photoUrls.asMap().entries.map((entry) => Stack(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(10),
                                    child: ReportPhoto(
                                      entry.value,
                                      projectId: _projectId,
                                      width: 92,
                                      height: 82,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) => _photoPlaceholder(),
                                    ),
                                  ),
                                  Positioned(top: 2, left: 2, child: InkWell(onTap: () => setState(() => _photoUrls.removeAt(entry.key)), child: const CircleAvatar(radius: 12, backgroundColor: Colors.black54, child: Icon(Icons.close, size: 15, color: Colors.white)))),
                                ],
                              )),
                          InkWell(
                            onTap: _uploadingPhotos ? null : _addPhotos,
                            borderRadius: BorderRadius.circular(10),
                            child: Container(width: 92, height: 82, decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: .08), borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.primary.withValues(alpha: .25))), child: _uploadingPhotos ? const Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))) : const Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.add_a_photo_outlined, color: AppColors.primary), SizedBox(height: 4), Text('إضافة صورة', style: TextStyle(fontSize: 10))])),
                          ),
                        ]),
                      ]),
                      const SizedBox(height: 12),
                      _section('ملاحظات واعتمادات', Icons.fact_check_outlined, [
                        TextField(controller: _notesController, minLines: 2, maxLines: 5, decoration: const InputDecoration(labelText: 'ملاحظات / معوقات', hintText: 'أي ملاحظات أو معوقات واجهت سير العمل...', alignLabelWithHint: true)),
                        const SizedBox(height: 14),
                        const Row(children: [Expanded(child: _SignLine(title: 'المهندس المنفذ')), SizedBox(width: 10), Expanded(child: _SignLine(title: 'ضابط القطاع'))]),
                      ]),
                      const SizedBox(height: 18),
                      SizedBox(height: 52, child: FilledButton.icon(onPressed: _saving ? null : _save, icon: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.save_outlined), label: Text(_saving ? 'جارٍ حفظ التقرير...' : 'حفظ التقرير اليومي'))),
                    ],
                  ),
      ),
    );
  }

  Widget _actualCostsNotice() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xffeef7f1),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xffcde6d4)),
        ),
        child: const Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.price_check_outlined, color: Color(0xff287a4b), size: 19),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'يُضاف إلى التقرير تلقائيًا بيان التكاليف الفعلية المسجلة من المشرف '
                'على بنود المشروع في تاريخ التقرير، بدل الاعتماد على تكاليف تقديرية.',
                style: TextStyle(fontSize: 12, height: 1.4, color: Color(0xff28543a)),
              ),
            ),
          ],
        ),
      );

  Widget _reportBanner() {
    final matchingProjects = _projects.where((p) => p.id == _projectId);
    final project = matchingProjects.isEmpty ? null : matchingProjects.first;
    final projectName = project == null ? 'اختر المشروع' : _projectName(project.data());
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [Color(0xff173b68), Color(0xff2778b7)], begin: Alignment.topRight, end: Alignment.bottomLeft),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(children: [
        Container(width: 48, height: 48, decoration: BoxDecoration(color: Colors.white.withValues(alpha: .14), borderRadius: BorderRadius.circular(14)), child: const Icon(Icons.engineering_outlined, color: Colors.white, size: 27)),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('تقرير متابعة الأعمال اليومية', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)), const SizedBox(height: 4), Text('$projectName  •  ${_dateLabel(_date)}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white.withValues(alpha: .84), fontSize: 12))])),
        const Icon(Icons.description_outlined, color: Colors.white70, size: 27),
      ]),
    );
  }

  Widget _section(String title, IconData icon, List<Widget> children) {
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, color: AppColors.primary, size: 19),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(title, style: AppTextStyles.sectionTitle),
              ),
            ],
          ),
          const Divider(height: 24),
          ...children,
        ],
      ),
    );
  }

  Widget _rowsSection(String title, IconData icon, List<_ReportRowControllers> rows, String type) {
    final isWorker = type == 'worker';
    final isEquipment = type == 'equipment';
    final headers = isWorker
        ? const ['اسم العامل', 'المهنة', 'ساعات العمل']
        : isEquipment
            ? const ['اسم المعدة', 'الوصف / العدد', 'ساعات التشغيل']
            : const ['اسم المادة', 'الوحدة', 'كمية اليوم'];
    return _section(title, icon, [
      ...rows.asMap().entries.map((entry) {
        final index = entry.key;
        final row = entry.value;
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: const Color(0xfffafbfd), borderRadius: BorderRadius.circular(11), border: Border.all(color: const Color(0xffe7ebf0))),
            child: Column(children: [
              Row(children: [Expanded(child: Text('السطر ${index + 1}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12, color: AppColors.textSecondary))), if (rows.length > 1) IconButton(visualDensity: VisualDensity.compact, tooltip: 'حذف السطر', onPressed: () { setState(() => rows.removeAt(index)); row.dispose(); }, icon: const Icon(Icons.delete_outline, size: 19, color: AppColors.danger))]),
              LayoutBuilder(builder: (context, constraints) {
                final nameField = _rowField(row.name, headers[0]);
                final detailField = _rowField(row.detail, headers[1]);
                final amountField = _rowField(row.amount, headers[2], numeric: true);
                if (constraints.maxWidth < 420) {
                  return Column(children: [
                    nameField,
                    const SizedBox(height: 8),
                    Row(children: [Expanded(child: detailField), const SizedBox(width: 8), Expanded(child: amountField)]),
                  ]);
                }
                return Row(children: [Expanded(flex: 5, child: nameField), const SizedBox(width: 8), Expanded(flex: 3, child: detailField), const SizedBox(width: 8), Expanded(flex: 3, child: amountField)]);
              }),
              if (isWorker) ...[
                const SizedBox(height: 8),
                _rowField(row.equipment, 'المعدة المسندة'),
              ],
              if (!isWorker && !isEquipment) ...[
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  SizedBox(width: 160, child: _rowField(row.supplied, 'كميات موردة مخزنياً', numeric: true)),
                  SizedBox(width: 160, child: _rowField(row.previousExpense, 'مصروفات سابقة', numeric: true)),
                  SizedBox(width: 160, child: _rowField(row.cumulativeExpense, 'مصروفات تراكمية', numeric: true)),
                  SizedBox(width: 160, child: _rowField(row.remaining, 'المتبقي بالمخزن', numeric: true)),
                ]),
              ],
              if (isWorker) Align(alignment: Alignment.centerRight, child: Row(mainAxisSize: MainAxisSize.min, children: [Checkbox(value: row.present, onChanged: (v) => setState(() => row.present = v ?? true), visualDensity: VisualDensity.compact), const Text('حاضر', style: TextStyle(fontSize: 12))])),
            ]),
          ),
        );
      }),
      Align(alignment: Alignment.centerRight, child: TextButton.icon(onPressed: () => _addRow(rows, type), icon: const Icon(Icons.add, size: 18), label: Text('إضافة ${isWorker ? 'عامل' : isEquipment ? 'معدة' : 'مادة'}'))),
    ]);
  }

  /// بيان كميات المحروقات (الديزل – لتر): السابقة والحالية لكل معدة.
  Widget _fuelSection() {
    return _section('المحروقات (الديزل – لتر)', Icons.local_gas_station_outlined, [
      ..._fuel.asMap().entries.map((entry) {
        final index = entry.key;
        final row = entry.value;
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: const Color(0xfffafbfd), borderRadius: BorderRadius.circular(11), border: Border.all(color: const Color(0xffe7ebf0))),
            child: Column(children: [
              Row(children: [Expanded(child: Text('السطر ${index + 1}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12, color: AppColors.textSecondary))), if (_fuel.length > 1) IconButton(visualDensity: VisualDensity.compact, tooltip: 'حذف السطر', onPressed: () { setState(() => _fuel.removeAt(index)); row.dispose(); }, icon: const Icon(Icons.delete_outline, size: 19, color: AppColors.danger))]),
              LayoutBuilder(builder: (context, constraints) {
                final nameField = _rowField(row.name, 'اسم المعدة');
                final previousField = _rowField(row.previous, 'السابقة (لتر)', numeric: true);
                final currentField = _rowField(row.current, 'الحالية (لتر)', numeric: true);
                if (constraints.maxWidth < 420) {
                  return Column(children: [
                    nameField,
                    const SizedBox(height: 8),
                    Row(children: [Expanded(child: previousField), const SizedBox(width: 8), Expanded(child: currentField)]),
                  ]);
                }
                return Row(children: [Expanded(flex: 5, child: nameField), const SizedBox(width: 8), Expanded(flex: 3, child: previousField), const SizedBox(width: 8), Expanded(flex: 3, child: currentField)]);
              }),
            ]),
          ),
        );
      }),
      Align(alignment: Alignment.centerRight, child: TextButton.icon(onPressed: () => setState(() => _fuel.add(_FuelRowControllers())), icon: const Icon(Icons.add, size: 18), label: const Text('إضافة معدة'))),
    ]);
  }

  Widget _rowField(
    TextEditingController controller,
    String label, {
    bool numeric = false,
  }) =>
      AppTextField(
        controller: controller,
        label: label,
        keyboardType: numeric
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.text,
        compact: true,
      );

  Widget _photoPlaceholder() => Container(width: 92, height: 82, color: Colors.grey.shade200, child: const Icon(Icons.broken_image_outlined));
}

class _ReportRowControllers {
  _ReportRowControllers.worker() : this._();
  _ReportRowControllers.equipment() : this._();
  _ReportRowControllers.material() : this._();
  _ReportRowControllers.forType(String _) : this._();

  _ReportRowControllers._()
      : name = TextEditingController(),
        detail = TextEditingController(),
        amount = TextEditingController(),
        equipment = TextEditingController(),
        supplied = TextEditingController(),
        previousExpense = TextEditingController(),
        cumulativeExpense = TextEditingController(),
        remaining = TextEditingController(),
        present = true;

  final TextEditingController name;
  final TextEditingController detail;
  final TextEditingController amount;

  /// المعدة المسندة (صفوف العمالة).
  final TextEditingController equipment;

  // أعمدة المواد: موردة مخزنياً / سابقة / تراكمية / متبقي
  // (الكمية اليومية في [amount]).
  final TextEditingController supplied;
  final TextEditingController previousExpense;
  final TextEditingController cumulativeExpense;
  final TextEditingController remaining;

  bool present;

  Map<String, dynamic> toMap() => {
        'name': name.text.trim(),
        'detail': detail.text.trim(),
        'amount': amount.text.trim(),
        'present': present,
        'equipment': equipment.text.trim(),
        if (supplied.text.trim().isNotEmpty) 'supplied': supplied.text.trim(),
        if (previousExpense.text.trim().isNotEmpty)
          'previousExpense': previousExpense.text.trim(),
        if (cumulativeExpense.text.trim().isNotEmpty)
          'cumulativeExpense': cumulativeExpense.text.trim(),
        if (remaining.text.trim().isNotEmpty) 'remaining': remaining.text.trim(),
      };

  void dispose() {
    name.dispose();
    detail.dispose();
    amount.dispose();
    equipment.dispose();
    supplied.dispose();
    previousExpense.dispose();
    cumulativeExpense.dispose();
    remaining.dispose();
  }
}

/// سطر «بيان كميات المحروقات»: المعدة والكمية السابقة والحالية باللتر.
class _FuelRowControllers {
  _FuelRowControllers()
      : name = TextEditingController(),
        previous = TextEditingController(),
        current = TextEditingController();

  final TextEditingController name;
  final TextEditingController previous;
  final TextEditingController current;

  Map<String, dynamic> toMap() => {
        'name': name.text.trim(),
        'previous': previous.text.trim(),
        'current': current.text.trim(),
      };

  void dispose() {
    name.dispose();
    previous.dispose();
    current.dispose();
  }
}

class _SignLine extends StatelessWidget {
  const _SignLine({required this.title});
  final String title;
  @override
  Widget build(BuildContext context) => Container(
        height: 72,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: const Color(0xfffafbfd), borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xffe5e9ee))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)), const Spacer(), const Divider(height: 1), const SizedBox(height: 4), const Text('الاسم والتوقيع', textAlign: TextAlign.center, style: TextStyle(fontSize: 9, color: AppColors.textSecondary))]),
      );
}
