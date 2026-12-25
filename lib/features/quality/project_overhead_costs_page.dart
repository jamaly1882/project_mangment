import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/services/project_access.dart';
import '../../core/services/project_cost_sync.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/costs.dart';
import '../../core/widgets/app_widgets.dart';

// =============================================================
// التكاليف المحملة على المشروع (على مستوى المشروع لا البنود)
// =============================================================
//
// تشمل المصاريف العامة غير المرتبطة ببند بعينه:
// إيجارات، حراسة، تجهيز موقع، فحوصات مخبرية، رسوم وتأمينات،
// مصاريف إدارية ميدانية، إلخ.
// تُحفظ في `project_overhead_costs` وتُجمع تلقائيًا إلى وثيقة المشروع.
// =============================================================

class ProjectOverheadCostsPage extends StatefulWidget {
  const ProjectOverheadCostsPage({
    super.key,
    this.projectIds = const <String>[],
    this.fixedProjectId,
    this.readOnly = false,
    this.access,
  });

  final List<String> projectIds;
  final String? fixedProjectId;
  final bool readOnly;
  final ProjectAccess? access;

  @override
  State<ProjectOverheadCostsPage> createState() =>
      _ProjectOverheadCostsPageState();
}

class _ProjectOverheadCostsPageState extends State<ProjectOverheadCostsPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  static const List<String> _categories = <String>[
    'إدارية ومكتبية',
    'إشراف عام وموقع',
    'تجهيز موقع وحراسة',
    'فحوصات مخبرية',
    'رسوم وتأمينات',
    'نقل ولوجستيات عامة',
    'أخرى',
  ];

  String? _selectedProjectId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    if (widget.fixedProjectId != null && widget.fixedProjectId!.isNotEmpty) {
      _selectedProjectId = widget.fixedProjectId;
    } else if (widget.projectIds.isNotEmpty) {
      _selectedProjectId = widget.projectIds.first;
    }
  }

  String _text(dynamic v, {String fallback = ''}) {
    final s = (v ?? '').toString().trim();
    return s.isEmpty ? fallback : s;
  }

  bool _allowsProject(String projectId) {
    final String fixedId = (widget.fixedProjectId ?? '').trim();
    if (fixedId.isNotEmpty && fixedId != projectId) return false;
    if (widget.projectIds.isNotEmpty &&
        !widget.projectIds.contains(projectId)) {
      return false;
    }
    final ProjectAccess? access = widget.access;
    if (access == null) return fixedId.isNotEmpty;
    return access.isResolved && access.scope.isValid && access.allows(projectId);
  }

  Future<void> _openForm({
    String? docId,
    Map<String, dynamic>? existing,
  }) async {
    final projectId = _selectedProjectId;
    if (projectId == null || !_allowsProject(projectId)) {
      AppWidgets.showError(context, 'المشروع خارج نطاق المحافظة أو الإسناد.');
      return;
    }

    final titleController =
        TextEditingController(text: _text(existing?['title']));
    final plannedController = TextEditingController(
      text: existing != null
          ? ProjectCosts.toEditText(
              ProjectCosts.nonNegative(existing['plannedAmount']),
            )
          : '',
    );
    final actualController = TextEditingController(
      text: existing != null
          ? ProjectCosts.toEditText(
              ProjectCosts.nonNegative(existing['actualAmount']),
            )
          : '',
    );
    final noteController =
        TextEditingController(text: _text(existing?['note']));

    String category = _text(
      existing?['category'],
      fallback: _categories.first,
    );
    if (!_categories.contains(category)) {
      category = _categories.first;
    }

    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(
            docId == null
                ? 'إضافة تكلفة محملة على المشروع'
                : 'تعديل تكلفة محملة',
          ),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppDropdown<String>(
                    label: 'التصنيف *',
                    value: category,
                    items: [
                      for (final c in _categories)
                        DropdownMenuItem<String>(value: c, child: Text(c)),
                    ],
                    onChanged: (v) {
                      if (v != null) setDialogState(() => category = v);
                    },
                  ),
                  AppSpacing.verticalSm,
                  AppTextField(
                    controller: titleController,
                    label: 'البيان / الوصف *',
                    hint: 'مثال: إيجار مكتب الموقع، حراسة، تجهيز...',
                  ),
                  AppSpacing.verticalSm,
                  AppNumberField(
                    controller: plannedController,
                    label: 'التكلفة التقديرية (المخططة)',
                    suffixText: ProjectCosts.currency,
                  ),
                  AppSpacing.verticalSm,
                  AppNumberField(
                    controller: actualController,
                    label: 'التكلفة الفعلية المنصرفة',
                    suffixText: ProjectCosts.currency,
                  ),
                  AppSpacing.verticalSm,
                  AppTextField(
                    controller: noteController,
                    label: 'ملاحظات',
                    maxLines: 2,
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
                if (titleController.text.trim().isEmpty) {
                  AppWidgets.showWarning(
                    context,
                    'أدخل البيان أو وصف التكلفة.',
                  );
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

    if (saved != true) {
      titleController.dispose();
      plannedController.dispose();
      actualController.dispose();
      noteController.dispose();
      return;
    }

    setState(() => _saving = true);
    try {
      final planned = ProjectCosts.parseNumber(plannedController.text);
      final actual = ProjectCosts.parseNumber(actualController.text);
      final uid = _auth.currentUser?.uid ?? '';

      final payload = <String, dynamic>{
        'projectId': projectId,
        'category': category,
        'title': titleController.text.trim(),
        'plannedAmount': planned < 0 ? 0 : planned,
        'actualAmount': actual < 0 ? 0 : actual,
        'note': noteController.text.trim(),
        'updatedBy': uid,
        'updatedAt': FieldValue.serverTimestamp(),
      };

      if (docId == null) {
        payload['createdBy'] = uid;
        payload['createdAt'] = FieldValue.serverTimestamp();
        await _firestore.collection('project_overhead_costs').add(payload);
      } else {
        await _firestore
            .collection('project_overhead_costs')
            .doc(docId)
            .set(payload, SetOptions(merge: true));
      }

      await ProjectCostSync.applyTotals(projectId);

      if (!mounted) return;
      AppWidgets.showSuccess(
        context,
        'تم حفظ التكلفة المحملة وتحديث إجمالي المشروع.',
      );
    } catch (e) {
      if (!mounted) return;
      AppWidgets.showError(context, 'تعذر الحفظ:\n$e');
    } finally {
      titleController.dispose();
      plannedController.dispose();
      actualController.dispose();
      noteController.dispose();
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteItem(String docId) async {
    final projectId = _selectedProjectId;
    if (projectId == null || !_allowsProject(projectId)) {
      AppWidgets.showError(context, 'المشروع خارج نطاق المحافظة أو الإسناد.');
      return;
    }

    final confirmed = await AppWidgets.showConfirmDialog(
      context: context,
      title: 'حذف تكلفة محملة',
      message: 'هل تريد حذف هذا المصروف من التكاليف المحملة على المشروع؟',
      confirmText: 'حذف',
      danger: true,
    );
    if (!confirmed) return;

    setState(() => _saving = true);
    try {
      await _firestore.collection('project_overhead_costs').doc(docId).delete();
      await ProjectCostSync.applyTotals(projectId);
      if (!mounted) return;
      AppWidgets.showSuccess(context, 'تم حذف التكلفة المحملة.');
    } catch (e) {
      if (!mounted) return;
      AppWidgets.showError(context, 'تعذر الحذف:\n$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
      _projectsStream() {
    final ProjectAccess? access = widget.access;
    final Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>> source;
    if (access != null) {
      source = access.projectsStream(_firestore.collection('projects'));
    } else {
      final String fixedId = (widget.fixedProjectId ?? '').trim();
      if (fixedId.isEmpty) {
        return Stream.value(<QueryDocumentSnapshot<Map<String, dynamic>>>[]);
      }
      source = _firestore
          .collection('projects')
          .where(FieldPath.documentId, isEqualTo: fixedId)
          .snapshots()
          .map((snapshot) => snapshot.docs);
    }
    // جدول مستقل لكل مشروع: لا تُعرض مشاريع أخرى إلا للمدير العام.
    final bool unrestricted = access?.unrestricted ?? true;
    return source.map((documents) => documents.where((doc) {
          final String fixedId = (widget.fixedProjectId ?? '').trim();
          if (fixedId.isNotEmpty && doc.id != fixedId) return false;
          return widget.projectIds.isNotEmpty
              ? widget.projectIds.contains(doc.id)
              : unrestricted;
        }).toList(growable: false));
  }

  Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
      _overheadCostsStream() {
    final String projectId = (_selectedProjectId ?? '').trim();
    if (projectId.isEmpty) {
      return Stream.value(<QueryDocumentSnapshot<Map<String, dynamic>>>[]);
    }
    final ProjectAccess? access = widget.access;
    if (access != null) {
      if (!access.isResolved || !access.allows(projectId)) {
        return Stream.value(<QueryDocumentSnapshot<Map<String, dynamic>>>[]);
      }
      return access.recordsStream(_firestore.collection('project_overhead_costs'))
          .map((documents) => documents
              .where((doc) => doc.data()['projectId']?.toString() == projectId)
              .toList(growable: false));
    }
    return _firestore
        .collection('project_overhead_costs')
        .where('projectId', isEqualTo: projectId)
        .snapshots()
        .map((snapshot) => snapshot.docs);
  }

  @override
  Widget build(BuildContext context) {
    final linkedOnly = widget.projectIds.isNotEmpty;

    return AppScaffold(
      title: 'التكاليف المحملة على المشروع',
      showBackButton: true,
      floatingActionButton: (!widget.readOnly && _selectedProjectId != null)
          ? FloatingActionButton.extended(
              onPressed: _saving ? null : () => _openForm(),
              icon: const Icon(Icons.add),
              label: const Text('إضافة تكلفة محملة'),
            )
          : null,
      child: AppPage(
        scrollable: false,
        child: StreamBuilder<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
          stream: _projectsStream(),
          builder: (context, projSnap) {
            if (projSnap.connectionState == ConnectionState.waiting) {
              return const AppLoading(message: 'جاري تحميل المشاريع...');
            }
            if (projSnap.hasError) {
              return AppError(message: 'تعذر تحميل المشاريع:\n${projSnap.error}');
            }

            final projects = (projSnap.data ??
                    <QueryDocumentSnapshot<Map<String, dynamic>>>[])
                .where((d) {
                  if (widget.fixedProjectId != null &&
                      widget.fixedProjectId!.isNotEmpty) {
                    return d.id == widget.fixedProjectId;
                  }
                  if (linkedOnly) return widget.projectIds.contains(d.id);
                  return d.data()['isActive'] != false;
                })
                .toList()
              ..sort((a, b) => _text(a.data()['name'])
                  .compareTo(_text(b.data()['name'])));

            if (projects.isEmpty) {
              return const AppEmpty(
                message: 'لا توجد مشاريع متاحة.',
                icon: Icons.apartment_outlined,
              );
            }

            if (_selectedProjectId == null ||
                !projects.any((p) => p.id == _selectedProjectId)) {
              _selectedProjectId = projects.first.id;
            }

            final currentProject =
                projects.firstWhere((p) => p.id == _selectedProjectId).data();

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const AppPageHeader(
                  title: 'التكاليف المحملة على المشروع',
                  subtitle:
                      'تكاليف عامة تُحمَّل مباشرة على المشروع ككل خارج البنود '
                      '(إدارية، حراسة، تجهيز موقع، فحوصات، رسوم).',
                  icon: Icons.account_balance_wallet_outlined,
                ),
                AppSpacing.verticalMd,
                if (widget.fixedProjectId == null ||
                    widget.fixedProjectId!.isEmpty) ...[
                  AppDropdown<String>(
                    label: 'المشروع',
                    value: _selectedProjectId,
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
                      if (v != null) setState(() => _selectedProjectId = v);
                    },
                  ),
                  AppSpacing.verticalMd,
                ],
                Expanded(
                  child: StreamBuilder<
                      List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
                    stream: _overheadCostsStream(),
                    builder: (context, snap) {
                      if (snap.connectionState == ConnectionState.waiting) {
                        return const AppLoading(
                            message: 'جاري تحميل التكاليف المحملة...');
                      }
                      if (snap.hasError) {
                        return AppError(
                            message: 'تعذر تحميل البيانات:\n${snap.error}');
                      }

                      final docs = snap.data ??
                          <QueryDocumentSnapshot<Map<String, dynamic>>>[];
                      double totalPlanned = 0;
                      double totalActual = 0;
                      for (final doc in docs) {
                        totalPlanned += ProjectCosts.nonNegative(
                            doc.data()['plannedAmount']);
                        totalActual += ProjectCosts.nonNegative(
                            doc.data()['actualAmount']);
                      }

                      final itemsPlanned = ProjectCosts.totalOf(currentProject);
                      final itemsActual =
                          ProjectCosts.actualTotalOf(currentProject);

                      return ListView(
                        padding: const EdgeInsets.only(bottom: 84),
                        children: [
                          AppCard(
                            color: AppColors.primary.withValues(alpha: 0.05),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                AppInfoRow(
                                  label: 'إجمالي المحملة المخططة',
                                  value: ProjectCosts.formatMoney(totalPlanned),
                                  icon: Icons.calculate_outlined,
                                ),
                                AppSpacing.verticalXs,
                                AppInfoRow(
                                  label: 'إجمالي المحملة الفعلية',
                                  value: ProjectCosts.formatMoney(totalActual),
                                  icon: Icons.payments_outlined,
                                ),
                                const Divider(height: 18),
                                AppInfoRow(
                                  label: 'تكاليف البنود (مخطط / فعلي)',
                                  value:
                                      '${ProjectCosts.formatMoney(itemsPlanned)} / ${ProjectCosts.formatMoney(itemsActual)}',
                                  icon: Icons.list_alt_outlined,
                                ),
                                AppSpacing.verticalXs,
                                AppInfoRow(
                                  label: 'إجمالي المشروع الشامل (مخطط)',
                                  value: ProjectCosts.formatMoney(
                                      itemsPlanned + totalPlanned),
                                  icon: Icons.summarize_outlined,
                                ),
                                AppSpacing.verticalXs,
                                AppInfoRow(
                                  label: 'إجمالي المشروع الشامل (فعلي)',
                                  value: ProjectCosts.formatMoney(
                                      itemsActual + totalActual),
                                  icon: Icons.done_all_outlined,
                                ),
                              ],
                            ),
                          ),
                          AppSpacing.verticalMd,
                          if (docs.isEmpty)
                            const AppEmpty(
                              message:
                                  'لا توجد تكاليف محملة مسجلة لهذا المشروع بعد.',
                              icon: Icons.receipt_long_outlined,
                            )
                          else
                            for (final doc in docs) ...[
                              _buildOverheadCard(doc.id, doc.data()),
                              AppSpacing.verticalSm,
                            ],
                        ],
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildOverheadCard(String docId, Map<String, dynamic> data) {
    final planned = ProjectCosts.nonNegative(data['plannedAmount']);
    final actual = ProjectCosts.nonNegative(data['actualAmount']);
    final over = actual > planned && planned > 0;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _text(data['title'], fallback: 'مصروف محمل'),
                      style: AppTextStyles.cardTitle,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _text(data['category'], fallback: 'عام'),
                      style: AppTextStyles.bodySecondary,
                    ),
                  ],
                ),
              ),
              if (over)
                const AppStatusBadge(text: 'تجاوز المخطط', color: AppColors.danger)
              else if (actual > 0)
                const AppStatusBadge(text: 'منصرف', color: AppColors.success)
              else
                const AppStatusBadge(text: 'تقديري', color: AppColors.info),
            ],
          ),
          const Divider(height: 16),
          AppInfoRow(
            label: 'التكلفة التقديرية',
            value: ProjectCosts.formatMoney(planned),
            icon: Icons.request_quote_outlined,
          ),
          AppSpacing.verticalXs,
          AppInfoRow(
            label: 'التكلفة الفعلية',
            value: ProjectCosts.formatMoney(actual),
            icon: Icons.payments_outlined,
          ),
          if (_text(data['note']).isNotEmpty) ...[
            AppSpacing.verticalXs,
            Text(_text(data['note']), style: AppTextStyles.small),
          ],
          if (!widget.readOnly) ...[
            AppSpacing.verticalSm,
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton.icon(
                  onPressed:
                      _saving ? null : () => _openForm(docId: docId, existing: data),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('تعديل'),
                ),
                TextButton.icon(
                  onPressed: _saving ? null : () => _deleteItem(docId),
                  icon: const Icon(Icons.delete_outline,
                      size: 18, color: AppColors.danger),
                  label: const Text(
                    'حذف',
                    style: TextStyle(color: AppColors.danger),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
