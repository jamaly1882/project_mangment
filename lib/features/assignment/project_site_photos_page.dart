import '../../core/widgets/report_photo.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/services/project_access.dart';
import '../../core/services/supabase_storage_service.dart';
import '../../core/utils/report_photo_paths.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_widgets.dart';

/// صور الموقع الميدانية: المشرف يرفع صور اليوم، والمشرف الرئيسي يستعرضها.
class ProjectSitePhotosPage extends StatefulWidget {
  const ProjectSitePhotosPage({
    super.key,
    this.projectIds = const <String>[],
    this.canUpload = true,
  });

  final List<String> projectIds;
  final bool canUpload;

  @override
  State<ProjectSitePhotosPage> createState() => _ProjectSitePhotosPageState();
}

class _ProjectSitePhotosPageState extends State<ProjectSitePhotosPage> {
  final _firestore = FirebaseFirestore.instance;
  final _picker = ImagePicker();
  final _captionController = TextEditingController();
  List<QueryDocumentSnapshot<Map<String, dynamic>>> _projects = [];
  ProjectAccess _access = ProjectAccess.pending;
  String? _projectId;
  bool _loadingProjects = true;
  bool _uploading = false;
  DateTime _filterDate = DateTime.now();
  bool _showAllDates = false;

  @override
  void initState() {
    super.initState();
    _loadProjects();
  }

  @override
  void dispose() {
    _captionController.dispose();
    super.dispose();
  }

  String _projectName(Map<String, dynamic> data) =>
      (data['name'] ?? data['projectName'] ?? 'مشروع بدون اسم').toString();

  String _imageExtension(String name) {
    final extension = name.contains('.') ? name.split('.').last.toLowerCase() : 'jpg';
    return const {'jpg', 'jpeg', 'png', 'webp', 'heic'}.contains(extension)
        ? extension
        : 'jpg';
  }

  DateTime get _today => DateTime.now();

  DateTime? _toDate(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  bool _sameDay(DateTime? a, DateTime b) =>
      a != null && a.year == b.year && a.month == b.month && a.day == b.day;

  /// اشتراكان محفوظان حتى لا يُعاد الاشتراك في Firestore مع كل بناء.
  Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>>? _galleryStream;
  Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>>? _reportsStream;

  /// مفتاح توحيد: نفس كائن Storage قد يُحفظ برابط عام أو برابط موقّع.
  String _photoKey(String url) => url.split('?').first.trim();

  /// مصدر الصورة كما يظهر في بطاقتها.
  String _text(dynamic value, {String fallback = ''}) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? fallback : text;
  }

  bool _inScope(String projectId, Set<String> requested) {
    if (_access.unrestricted) {
      return requested.isEmpty || requested.contains(projectId);
    }
    return _access.allows(projectId) &&
        (requested.isEmpty || requested.contains(projectId));
  }

  /// يدمج صور معرض الموقع (`daily_project_photos`) مع الصور المرفقة بالتقارير
  /// اليومية (`daily_site_reports.photoUrls`) في قائمة واحدة بلا تكرار، حتى
  /// تظهر كل الصور داخل التطبيق لا في التقرير وحده.
  List<_GalleryPhoto> _mergePhotos({
    required List<QueryDocumentSnapshot<Map<String, dynamic>>> galleryDocs,
    required List<QueryDocumentSnapshot<Map<String, dynamic>>> reportDocs,
  }) {
    final Set<String> requested = widget.projectIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet();
    final Map<String, _GalleryPhoto> photos = <String, _GalleryPhoto>{};

    for (final doc in galleryDocs) {
      final data = doc.data();
      final projectId = _text(data['projectId']);
      if (!_inScope(projectId, requested)) continue;
      final date = _toDate(data['reportDate']) ?? _toDate(data['createdAt']);
      if (!_showAllDates && !_sameDay(date, _filterDate)) continue;
      final url = _text(data['photoUrl']);
      if (url.isEmpty) continue;
      photos[_photoKey(url)] = _GalleryPhoto(
        url: url,
        projectId: projectId,
        projectName: _text(data['projectName'], fallback: 'المشروع'),
        date: date,
        caption: _text(data['caption']),
      );
    }

    for (final doc in reportDocs) {
      final data = doc.data();
      final projectId = _text(data['projectId']);
      if (!_inScope(projectId, requested)) continue;
      final date = _toDate(data['reportDate']);
      if (!_showAllDates && !_sameDay(date, _filterDate)) continue;
      final rawUrls = data['photoUrls'];
      if (rawUrls is! List) continue;
      final number = data['reportNumber'];
      final source = number is num && number > 0
          ? 'التقرير اليومي رقم ${number.round()}'
          : 'التقرير اليومي';
      for (final rawUrl in rawUrls) {
        final url = _text(rawUrl);
        if (url.isEmpty) continue;
        final key = _photoKey(url);
        if (photos.containsKey(key)) continue;
        photos[key] = _GalleryPhoto(
          url: url,
          projectId: projectId,
          projectName: _text(data['projectName'], fallback: 'المشروع'),
          date: date,
          caption: source,
          fromReport: true,
        );
      }
    }

    final list = photos.values.toList(growable: false)
      ..sort((a, b) => (b.date ?? DateTime(1970))
          .compareTo(a.date ?? DateTime(1970)));
    return list;
  }

  String _dateText(DateTime date) =>
      '${date.year}/${date.month.toString().padLeft(2, '0')}/${date.day.toString().padLeft(2, '0')}';

  Future<void> _loadProjects() async {
    try {
      final Set<String> requested = widget.projectIds
          .map((id) => id.trim())
          .where((id) => id.isNotEmpty)
          .toSet();
      final ProjectAccess access = await ProjectAccess.resolve(
        userProjectIds: requested.toList(growable: false),
      );
      if (!mounted) return;
      if (!access.isResolved || !access.scope.isValid ||
          (!access.unrestricted &&
              !access.projectIds.containsAll(requested))) {
        setState(() {
          _access = access;
          _loadingProjects = false;
        });
        _message('تعذر التحقق من نطاق المحافظة والمشاريع.', isError: true);
        return;
      }

      final documents = await access
          .projectsStream(_firestore.collection('projects'))
          .first;
      final projects = documents
          .where((doc) => access.unrestricted
              ? requested.isEmpty || requested.contains(doc.id)
              : access.allows(doc.id) &&
                  (requested.isEmpty || requested.contains(doc.id)))
          .toList()
        ..sort((a, b) =>
            _projectName(a.data()).compareTo(_projectName(b.data())));
      if (!mounted) return;
      final galleryStream =
          access.recordsStream(_firestore.collection('daily_project_photos'));
      final reportsStream =
          access.recordsStream(_firestore.collection('daily_site_reports'));
      if (!mounted) return;
      setState(() {
        _access = access;
        _projects = projects;
        _projectId = projects.isEmpty ? null : projects.first.id;
        _galleryStream = galleryStream;
        _reportsStream = reportsStream;
        _loadingProjects = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingProjects = false);
      _message('تعذر تحميل المشاريع: $e', isError: true);
    }
  }

  Future<void> _uploadPhotos() async {
    final projectId = _projectId;
    if (projectId == null || !_access.allows(projectId)) {
      _message('المشروع خارج نطاق المحافظة أو الإسناد.', isError: true);
      return;
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      _message('يجب تسجيل الدخول أولاً.', isError: true);
      return;
    }
    try {
      final source = await showModalBottomSheet<ImageSource>(
        context: context,
        builder: (context) => Directionality(
          textDirection: TextDirection.rtl,
          child: SafeArea(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(
                leading: const Icon(Icons.photo_camera_outlined),
                title: const Text('التقاط صورة بالكاميرا'),
                onTap: () => Navigator.pop(context, ImageSource.camera),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('اختيار صور من المعرض'),
                onTap: () => Navigator.pop(context, ImageSource.gallery),
              ),
            ]),
          ),
        ),
      );
      if (source == null) return;
      final List<XFile> picked;
      if (source == ImageSource.camera) {
        final image = await _picker.pickImage(
          source: ImageSource.camera,
          maxWidth: 2048,
          maxHeight: 2048,
          imageQuality: 82,
        );
        picked = image == null ? <XFile>[] : <XFile>[image];
      } else {
        picked = await _picker.pickMultiImage(
          maxWidth: 2048,
          maxHeight: 2048,
          imageQuality: 82,
        );
      }
      if (picked.isEmpty) return;
      setState(() => _uploading = true);
      final project = _projects.firstWhere((p) => p.id == projectId);
      final dateOnly = DateTime(_today.year, _today.month, _today.day);
      final collection = _firestore.collection('daily_project_photos');
      for (var i = 0; i < picked.length; i++) {
        final image = picked[i];
        final bytes = await image.readAsBytes();
        final extension = _imageExtension(image.name);
        final url = await SupabaseStorageService.instance.uploadImage(
          bytes: bytes,
          fileName: reportPhotoUploadFileName(
            projectId: projectId,
            suffix: 'site_${DateTime.now().millisecondsSinceEpoch}_$i.$extension',
          ),
          // SupabaseConfig.mediaRootFolder already points to admin/assets.
          // Keep objects directly under that allowed root instead of creating
          // nested folders that some bucket policies reject as InvalidKey.
          folder: 'admin/assets',
        );
        await collection.add({
          'projectId': projectId,
          'projectName': _projectName(project.data()),
          'photoUrl': url,
          'caption': _captionController.text.trim(),
          'reportDate': Timestamp.fromDate(dateOnly),
          'createdAt': FieldValue.serverTimestamp(),
          'createdBy': user.uid,
        });
      }
      if (!mounted) return;
      _captionController.clear();
      _message('تم رفع ${picked.length} صورة بتاريخ ${_dateText(dateOnly)}.');
    } catch (e) {
      if (mounted) _message('تعذر رفع الصور: $e', isError: true);
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  void _message(String text, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(text, textDirection: TextDirection.rtl),
      backgroundColor: isError ? AppColors.danger : AppColors.success,
    ));
  }

  Future<void> _chooseFilterDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _filterDate,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      helpText: 'اختر تاريخ عرض الصور',
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child!,
      ),
    );
    if (date != null) setState(() { _filterDate = date; _showAllDates = false; });
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.canUpload ? 'صور المشروع اليومية' : 'صور المشاريع اليومية';
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xfff3f5f8),
        appBar: AppBar(
          title: AppBarBrandTitle(title),
          centerTitle: true,
        ),
        body: _loadingProjects && widget.canUpload
            ? const Center(child: CircularProgressIndicator())
            : Column(children: [
                if (widget.canUpload) _uploadPanel(),
                _filterBar(),
                Expanded(child: _photosStream()),
              ]),
      ),
    );
  }

  Widget _uploadPanel() {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [Color(0xff173b68), Color(0xff2778b7)], begin: Alignment.topRight, end: Alignment.bottomLeft),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Row(children: [Icon(Icons.add_photo_alternate_outlined, color: Colors.white), SizedBox(width: 8), Text('إضافة صور الموقع', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15))]),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          value: _projectId,
          dropdownColor: Colors.white,
          decoration: const InputDecoration(labelText: 'المشروع', filled: true, fillColor: Colors.white, isDense: true),
          items: _projects.map((p) => DropdownMenuItem(value: p.id, child: Text(_projectName(p.data()), overflow: TextOverflow.ellipsis))).toList(),
          onChanged: _uploading ? null : (id) => setState(() => _projectId = id),
        ),
        const SizedBox(height: 8),
        Text('تاريخ الصور: ${_dateText(_today)}', style: const TextStyle(color: Colors.white, fontSize: 12)),
        const SizedBox(height: 8),
        TextField(
          controller: _captionController,
          minLines: 1,
          maxLines: 2,
          decoration: const InputDecoration(labelText: 'وصف مختصر (اختياري)', filled: true, fillColor: Colors.white, isDense: true),
        ),
        const SizedBox(height: 10),
        SizedBox(height: 44, child: FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: AppColors.primary),
          onPressed: _uploading || _projects.isEmpty ? null : _uploadPhotos,
          icon: _uploading ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.photo_library_outlined),
          label: Text(_uploading ? 'جارٍ رفع الصور...' : 'اختيار صور من الجهاز'),
        )),
      ]),
    );
  }

  Widget _filterBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Row(children: [
        Expanded(child: Text(_showAllDates ? 'كل الصور المرفوعة' : 'صور تاريخ ${_dateText(_filterDate)}', style: const TextStyle(fontWeight: FontWeight.bold))),
        TextButton.icon(onPressed: _chooseFilterDate, icon: const Icon(Icons.calendar_month_outlined, size: 18), label: const Text('التاريخ')),
        TextButton(onPressed: () => setState(() => _showAllDates = !_showAllDates), child: Text(_showAllDates ? 'حسب التاريخ' : 'الكل')),
      ]),
    );
  }

  Widget _photosStream() {
    final galleryStream = _galleryStream;
    final reportsStream = _reportsStream;
    if (galleryStream == null || reportsStream == null) {
      if (_loadingProjects) return const Center(child: CircularProgressIndicator());
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'تعذر تحميل الصور؛ تحقق من نطاق المحافظة والمشاريع.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return StreamBuilder<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
      stream: reportsStream,
      builder: (context, reportSnapshot) {
        return StreamBuilder<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
          stream: galleryStream,
          builder: (context, gallerySnapshot) {
            final bool waiting =
                reportSnapshot.connectionState == ConnectionState.waiting ||
                    gallerySnapshot.connectionState ==
                        ConnectionState.waiting;
            if (waiting) return const Center(child: CircularProgressIndicator());

            final bool galleryFailed = gallerySnapshot.hasError;
            final bool reportsFailed = reportSnapshot.hasError;
            if (galleryFailed && reportsFailed) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    'تعذر تحميل صور المشاريع:\n'
                    '${gallerySnapshot.error ?? reportSnapshot.error}',
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }

            final photos = _mergePhotos(
              galleryDocs: gallerySnapshot.data ??
                  const <QueryDocumentSnapshot<Map<String, dynamic>>>[],
              reportDocs: reportSnapshot.data ??
                  const <QueryDocumentSnapshot<Map<String, dynamic>>>[],
            );

            if (photos.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    _showAllDates
                        ? 'لا توجد صور مرفوعة لهذه المشاريع بعد.'
                        : 'لا توجد صور بتاريخ ${_dateText(_filterDate)}.',
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }

            return Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                  child: Row(
                    children: <Widget>[
                      const Icon(Icons.photo_library_outlined,
                          size: 16, color: AppColors.textSecondary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '${photos.length} صورة — صور معرض الموقع وصور '
                          'التقارير اليومية',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                      if (reportsFailed || galleryFailed)
                        const Text(
                          'بعض المصادر لم تُحمّل',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.danger,
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: GridView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 360,
                      mainAxisExtent: 250,
                      crossAxisSpacing: 10,
                      mainAxisSpacing: 10,
                    ),
                    itemCount: photos.length,
                    itemBuilder: (context, index) =>
                        _photoCard(photos[index]),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _photoCard(_GalleryPhoto photo) {
    final String projectId =
        photo.projectId.isNotEmpty ? photo.projectId : (_projectId ?? '');
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(
            child: GestureDetector(
              onTap: () => showDialog<void>(
                context: context,
                builder: (context) => Dialog(
                  child: InteractiveViewer(
                    child: ReportPhoto(
                      photo.url,
                      projectId: projectId,
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => const Padding(
                        padding: EdgeInsets.all(32),
                        child: Icon(Icons.broken_image_outlined, size: 48),
                      ),
                    ),
                  ),
                ),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  ReportPhoto(
                    photo.url,
                    projectId: projectId,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const Center(
                      child: Icon(Icons.broken_image_outlined, size: 40),
                    ),
                  ),
                  Positioned(
                    top: 6,
                    right: 6,
                    child: _sourceBadge(photo),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  photo.projectName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 3),
                Row(
                  children: <Widget>[
                    const Icon(
                      Icons.calendar_today_outlined,
                      size: 13,
                      color: AppColors.textSecondary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      photo.date == null ? '—' : _dateText(photo.date!),
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    if (photo.caption.isNotEmpty) ...<Widget>[
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          photo.caption,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sourceBadge(_GalleryPhoto photo) {
    final bool fromReport = photo.fromReport;
    final Color color =
        fromReport ? AppColors.primary : AppColors.success;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            fromReport
                ? Icons.assignment_outlined
                : Icons.photo_camera_outlined,
            size: 11,
            color: Colors.white,
          ),
          const SizedBox(width: 4),
          Text(
            fromReport ? 'تقرير يومي' : 'معرض الموقع',
            style: const TextStyle(
              fontSize: 10,
              color: Colors.white,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

}

/// صورة واحدة في معرض الصور داخل التطبيق.
class _GalleryPhoto {
  const _GalleryPhoto({
    required this.url,
    required this.projectId,
    required this.projectName,
    required this.date,
    this.caption = '',
    this.fromReport = false,
  });

  final String url;
  final String projectId;
  final String projectName;
  final DateTime? date;
  final String caption;

  /// true: صورة مرفقة بتقرير يومي، false: صورة من معرض الموقع.
  final bool fromReport;
}
