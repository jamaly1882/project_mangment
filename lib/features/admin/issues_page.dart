import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/services/project_access.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/widgets/app_widgets.dart';

// =============================================================
// الإشكاليات — متابعة إشكاليات ومعوقات المشاريع
// =============================================================

class IssuesPage extends StatefulWidget {
  const IssuesPage({
    super.key,
    this.projectIds = const <String>[],
    this.canCreateIssues = true,
  });

  final List<String> projectIds;
  final bool canCreateIssues;

  @override
  State<IssuesPage> createState() => _IssuesPageState();
}

class _IssuesPageState extends State<IssuesPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  String _projectFilter = 'all';
  String _statusFilter = 'all';
  bool _saving = false;

  /// المشاريع المسموحة للمستخدم: مشاريع محافظته، أو مشاريعه المحددة
  /// إن كان مشرف مشروع. المشرف الرئيسي العام يرى الكل.
  ProjectAccess _access = ProjectAccess.pending;

  @override
  void initState() {
    super.initState();
    _loadAccess();
  }

  Future<void> _loadAccess() async {
    final access = await ProjectAccess.resolve(
      userProjectIds: widget.projectIds,
    );
    if (!mounted) return;
    setState(() => _access = access);
  }

  /// هل يُعرض هذا المشروع للمستخدم؟
  bool _allowed(String? projectId) => _access.allows(projectId);

  static const Map<String, String> _statusLabels = <String, String>{
    'open': 'مفتوحة',
    'in_progress': 'قيد المعالجة',
    'resolved': 'محلولة',
  };

  static const Map<String, String> _severityLabels = <String, String>{
    'high': 'عاجلة',
    'medium': 'متوسطة',
    'low': 'منخفضة',
  };

  String _text(dynamic v, {String fallback = ''}) {
    final s = (v ?? '').toString().trim();
    return s.isEmpty ? fallback : s;
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'resolved':
        return AppColors.success;
      case 'in_progress':
        return AppColors.warning;
      case 'open':
      default:
        return AppColors.danger;
    }
  }

  Color _severityColor(String severity) {
    switch (severity) {
      case 'high':
        return AppColors.danger;
      case 'medium':
        return AppColors.warning;
      case 'low':
      default:
        return AppColors.info;
    }
  }

  Future<void> _openCreateDialog(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> projects,
  ) async {
    if (projects.isEmpty) {
      AppWidgets.showWarning(context, 'لا توجد مشاريع لإضافة إشكالية لها.');
      return;
    }

    String selectedProjectId = _projectFilter != 'all' &&
            projects.any((p) => p.id == _projectFilter)
        ? _projectFilter
        : projects.first.id;
    String severity = 'medium';
    final titleCtrl = TextEditingController();
    final descCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('تسجيل إشكالية جديدة'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppDropdown<String>(
                    label: 'المشروع *',
                    value: selectedProjectId,
                    items: [
                      for (final doc in projects)
                        DropdownMenuItem<String>(
                          value: doc.id,
                          child: Text(
                            _text(doc.data()['code']).isNotEmpty
                                ? '${_text(doc.data()['code'])} — ${_text(doc.data()['name'])}'
                                : _text(doc.data()['name'], fallback: 'مشروع'),
                          ),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) setDialogState(() => selectedProjectId = v);
                    },
                  ),
                  AppSpacing.verticalSm,
                  AppDropdown<String>(
                    label: 'الأولوية / الخطورة',
                    value: severity,
                    items: [
                      for (final e in _severityLabels.entries)
                        DropdownMenuItem<String>(
                          value: e.key,
                          child: Text(e.value),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) setDialogState(() => severity = v);
                    },
                  ),
                  AppSpacing.verticalSm,
                  AppTextField(
                    controller: titleCtrl,
                    label: 'عنوان الإشكالية *',
                    hint: 'مثال: تعطل معدة، نقص مواد، معوق ميداني...',
                  ),
                  AppSpacing.verticalSm,
                  AppTextField(
                    controller: descCtrl,
                    label: 'تفاصيل الإشكالية',
                    maxLines: 3,
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('إلغاء'),
            ),
            TextButton(
              onPressed: () {
                if (titleCtrl.text.trim().isEmpty) {
                  AppWidgets.showWarning(context, 'أدخل عنوان الإشكالية.');
                  return;
                }
                Navigator.pop(dialogContext, true);
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );

    if (ok != true) {
      titleCtrl.dispose();
      descCtrl.dispose();
      return;
    }
    if (!_allowed(selectedProjectId) ||
        projects.every((project) => project.id != selectedProjectId)) {
      titleCtrl.dispose();
      descCtrl.dispose();
      if (mounted) {
        AppWidgets.showError(context, 'المشروع خارج نطاق محافظتك.');
      }
      return;
    }

    setState(() => _saving = true);
    try {
      final projectDoc =
          projects.firstWhere((p) => p.id == selectedProjectId);
      final uid = _auth.currentUser?.uid ?? '';
      await _firestore.collection('project_issues').add(<String, dynamic>{
        'projectId': selectedProjectId,
        'projectCode': _text(projectDoc.data()['code']),
        'projectName': _text(projectDoc.data()['name']),
        if (_access.scope.isScoped) ...<String, dynamic>{
          'governorateId': _access.scope.governorateId,
          'governorateName': _access.scope.governorateName,
        },
        'title': titleCtrl.text.trim(),
        'description': descCtrl.text.trim(),
        'severity': severity,
        'status': 'open',
        'resolutionNote': '',
        'createdBy': uid,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      if (!mounted) return;
      AppWidgets.showSuccess(context, 'تم تسجيل الإشكالية بنجاح.');
    } catch (e) {
      if (!mounted) return;
      AppWidgets.showError(context, 'تعذر حفظ الإشكالية:\n$e');
    } finally {
      titleCtrl.dispose();
      descCtrl.dispose();
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _updateStatus(
    String docId,
    Map<String, dynamic> data,
    String nextStatus,
  ) async {
    if (!_allowed(data['projectId']?.toString())) {
      AppWidgets.showError(context, 'الإشكالية خارج نطاق محافظتك.');
      return;
    }
    final noteCtrl = TextEditingController(text: _text(data['resolutionNote']));
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('تحديث الحالة إلى: ${_statusLabels[nextStatus] ?? nextStatus}'),
        content: AppTextField(
          controller: noteCtrl,
          label: 'ملاحظة المعالجة / القرار',
          maxLines: 3,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('تحديث'),
          ),
        ],
      ),
    );

    if (ok != true) {
      noteCtrl.dispose();
      return;
    }

    setState(() => _saving = true);
    try {
      await _firestore.collection('project_issues').doc(docId).set(
        <String, dynamic>{
          'status': nextStatus,
          'resolutionNote': noteCtrl.text.trim(),
          'updatedBy': _auth.currentUser?.uid ?? '',
          'updatedAt': FieldValue.serverTimestamp(),
          if (nextStatus == 'resolved')
            'resolvedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
      if (!mounted) return;
      AppWidgets.showSuccess(context, 'تم تحديث حالة الإشكالية.');
    } catch (e) {
      if (!mounted) return;
      AppWidgets.showError(context, 'تعذر التحديث:\n$e');
    } finally {
      noteCtrl.dispose();
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteIssue(String docId) async {
    final confirmed = await AppWidgets.showConfirmDialog(
      context: context,
      title: 'حذف الإشكالية',
      message: 'هل تريد حذف هذه الإشكالية نهائيًا؟',
      confirmText: 'حذف',
      danger: true,
    );
    if (!confirmed) return;

    try {
      final ref = _firestore.collection('project_issues').doc(docId);
      final existing = await ref.get();
      if (!_allowed(existing.data()?['projectId']?.toString())) {
        AppWidgets.showError(context, 'الإشكالية خارج نطاق محافظتك.');
        return;
      }
      await ref.delete();
      if (!mounted) return;
      AppWidgets.showSuccess(context, 'تم حذف الإشكالية.');
    } catch (e) {
      if (!mounted) return;
      AppWidgets.showError(context, 'تعذر الحذف:\n$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_access.isResolved) {
      return AppScaffold(
        title: 'الإشكاليات',
        showBackButton: true,
        child: const AppLoading(message: 'جاري التحقق من نطاق المحافظة...'),
      );
    }

    if (!_access.scope.isValid) {
      return const AppScaffold(
        title: 'الإشكاليات',
        showBackButton: true,
        child: AppError(message: 'تعذر التحقق من صلاحية المحافظة والمشاريع.'),
      );
    }

    return StreamBuilder<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
      stream: _access.projectsStream(_firestore.collection('projects')),
      builder: (context, projSnap) {
        final projects = (projSnap.data ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[])
            .toList()
          ..sort((a, b) =>
              _text(a.data()['name']).compareTo(_text(b.data()['name'])));

        return AppScaffold(
          title: 'الإشكاليات',
          showBackButton: true,
          floatingActionButton: widget.canCreateIssues
              ? FloatingActionButton.extended(
                  onPressed: _saving || projects.isEmpty
                      ? null
                      : () => _openCreateDialog(projects),
                  icon: const Icon(Icons.add_alert_outlined),
                  label: const Text('تسجيل إشكالية'),
                )
              : null,
          child: AppPage(
            scrollable: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const AppPageHeader(
                  title: 'الإشكاليات',
                  subtitle:
                      'متابعة الإشكاليات والمعوقات الميدانية والإدارية في المشاريع وحلولها.',
                  icon: Icons.report_problem_outlined,
                ),
                AppSpacing.verticalMd,
                // تصفية المشروع والحالة: عمودان على الشاشات الواسعة وعمود
                // واحد على الهاتف، فلا يزاحم حقل «الحالة» حقل «المشروع».
                AppResponsiveGrid(
                  minItemWidth: 280,
                  spacing: AppSpacing.sm,
                  children: <Widget>[
                    AppDropdown<String>(
                      label: 'المشروع',
                      value: _projectFilter,
                      isExpanded: true,
                      items: [
                        const DropdownMenuItem<String>(
                          value: 'all',
                          child: Text('كل المشاريع'),
                        ),
                        for (final p in projects)
                          DropdownMenuItem<String>(
                            value: p.id,
                            child: Text(
                              _text(p.data()['name'], fallback: 'مشروع'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _projectFilter = v);
                      },
                    ),
                    AppDropdown<String>(
                      label: 'الحالة',
                      value: _statusFilter,
                      isExpanded: true,
                      items: [
                        const DropdownMenuItem<String>(
                          value: 'all',
                          child: Text('كل الحالات'),
                        ),
                        for (final e in _statusLabels.entries)
                          DropdownMenuItem<String>(
                            value: e.key,
                            child: Text(
                              e.value,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _statusFilter = v);
                      },
                    ),
                  ],
                ),
                AppSpacing.verticalMd,
                Expanded(
                  child: StreamBuilder<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
                    stream: _access.recordsStream(
                      _firestore.collection('project_issues'),
                    ),
                    builder: (context, snap) {
                      if (snap.connectionState == ConnectionState.waiting) {
                        return const AppLoading(
                            message: 'جاري تحميل الإشكاليات...');
                      }
                      if (snap.hasError) {
                        return AppError(
                            message: 'تعذر التحميل:\n${snap.error}');
                      }

                      final docs = (snap.data ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[]).where((doc) {
                        final data = doc.data();
                        // سجل خارج مشاريع محافظة المستخدم لا يُعرض.
                        if (!_allowed(data['projectId']?.toString())) {
                          return false;
                        }
                        if (_projectFilter != 'all' &&
                            data['projectId'] != _projectFilter) {
                          return false;
                        }
                        if (_statusFilter != 'all' &&
                            (data['status'] ?? 'open') != _statusFilter) {
                          return false;
                        }
                        return true;
                      }).toList()
                        ..sort((a, b) {
                          final ta = a.data()['createdAt'];
                          final tb = b.data()['createdAt'];
                          if (ta is Timestamp && tb is Timestamp) {
                            return tb.compareTo(ta);
                          }
                          return 0;
                        });

                      if (docs.isEmpty) {
                        return const AppEmpty(
                          message: 'لا توجد إشكاليات مطابقة للتصفية.',
                          icon: Icons.check_circle_outline,
                        );
                      }

                      return ListView.separated(
                        padding: const EdgeInsets.only(bottom: 84),
                        itemCount: docs.length,
                        separatorBuilder: (_, __) => AppSpacing.verticalSm,
                        itemBuilder: (context, index) {
                          final doc = docs[index];
                          final data = doc.data();
                          final status = _text(data['status'], fallback: 'open');
                          final severity =
                              _text(data['severity'], fallback: 'medium');

                          return AppCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      Icons.report_problem_outlined,
                                      color: _statusColor(status),
                                    ),
                                    AppSpacing.horizontalSm,
                                    Expanded(
                                      child: Text(
                                        _text(data['title'], fallback: 'إشكالية'),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTextStyles.cardTitle,
                                      ),
                                    ),
                                    AppSpacing.horizontalSm,
                                    // الشارة قابلة للتقلص: نص الحالة الطويل
                                    // لا يزاحم عنوان الإشكالية على الهاتف.
                                    Flexible(
                                      child: AppStatusBadge(
                                        text: _statusLabels[status] ?? status,
                                        color: _statusColor(status),
                                      ),
                                    ),
                                  ],
                                ),
                                AppSpacing.verticalXs,
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  children: [
                                    if (_text(data['projectName']).isNotEmpty)
                                      Text(
                                        'المشروع: ${_text(data['projectName'])}',
                                        style: AppTextStyles.bodySecondary,
                                      ),
                                    AppStatusBadge(
                                      text: _severityLabels[severity] ?? severity,
                                      color: _severityColor(severity),
                                    ),
                                  ],
                                ),
                                if (_text(data['description']).isNotEmpty) ...[
                                  AppSpacing.verticalSm,
                                  Text(_text(data['description']),
                                      style: AppTextStyles.body),
                                ],
                                if (_text(data['resolutionNote']).isNotEmpty) ...[
                                  AppSpacing.verticalSm,
                                  Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: AppColors.background,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      'ملاحظة المعالجة: ${_text(data['resolutionNote'])}',
                                      style: AppTextStyles.small,
                                    ),
                                  ),
                                ],
                                AppSpacing.verticalSm,
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    if (status != 'in_progress')
                                      OutlinedButton.icon(
                                        onPressed: () => _updateStatus(
                                            doc.id, data, 'in_progress'),
                                        icon: const Icon(Icons.timelapse, size: 16),
                                        label: const Text('قيد المعالجة'),
                                      ),
                                    if (status != 'resolved')
                                      OutlinedButton.icon(
                                        onPressed: () => _updateStatus(
                                            doc.id, data, 'resolved'),
                                        icon: const Icon(
                                          Icons.check_circle_outline,
                                          size: 16,
                                          color: AppColors.success,
                                        ),
                                        label: const Text('تم الحل'),
                                      ),
                                    TextButton.icon(
                                      onPressed: () => _deleteIssue(doc.id),
                                      icon: const Icon(Icons.delete_outline,
                                          size: 16, color: AppColors.danger),
                                      label: const Text(
                                        'حذف',
                                        style: TextStyle(color: AppColors.danger),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
