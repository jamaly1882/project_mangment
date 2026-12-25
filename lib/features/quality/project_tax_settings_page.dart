import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/services/project_access.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/costs.dart';
import '../../core/widgets/app_widgets.dart';

// =============================================================
// إعدادات الضريبة (%) حسب البند — مدير التكلفة والإنتاج
// =============================================================
// يحدد مدير التكلفة والإنتاج نسبة مستقلة لكل بند. تبقى نسبة المشروع
// الافتراضية كحل احتياطي للبنود التي لم تُحدد لها نسبة خاصة.
// =============================================================

enum _ItemTaxDialogResult { cancel, save, inherit }

class ProjectTaxSettingsPage extends StatefulWidget {
  const ProjectTaxSettingsPage({
    super.key,
    this.projectIds = const <String>[],
    required this.access,
    this.fixedProjectId = '',
  });

  final List<String> projectIds;
  final ProjectAccess access;

  /// عند فتح الصفحة من «تكاليف مشروع» تُقيَّد بهذا المشروع وحده.
  final String fixedProjectId;

  @override
  State<ProjectTaxSettingsPage> createState() => _ProjectTaxSettingsPageState();
}

class _ProjectTaxSettingsPageState extends State<ProjectTaxSettingsPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  bool _saving = false;

  String _text(dynamic v, {String fallback = ''}) {
    final s = (v ?? '').toString().trim();
    return s.isEmpty ? fallback : s;
  }

  bool _allowsProject(String projectId) =>
      widget.access.isResolved &&
      widget.access.scope.isValid &&
      widget.access.allows(projectId) &&
      (widget.projectIds.isEmpty || widget.projectIds.contains(projectId)) &&
      (widget.fixedProjectId.trim().isEmpty ||
          projectId == widget.fixedProjectId.trim());

  Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
      _taxSettingsStream() {
    final settings = _firestore.collection('project_tax_settings');
    if (widget.access.unrestricted) {
      return settings.snapshots().map((snapshot) => snapshot.docs);
    }
    return ProjectAccess.documentsByIdStream(
      settings,
      widget.access.projectIds,
    );
  }

  Future<void> _editTax({
    required String projectId,
    required String projectName,
    required double currentRate,
    required String currentNote,
  }) async {
    if (!_allowsProject(projectId)) {
      AppWidgets.showError(context, 'المشروع خارج نطاق المحافظة أو الإسناد.');
      return;
    }
    final rateCtrl = TextEditingController(
      text: currentRate > 0 ? ProjectCosts.toEditText(currentRate) : '0',
    );
    final noteCtrl = TextEditingController(text: currentNote);

    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('النسبة الافتراضية — $projectName'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'هذه النسبة الافتراضية لبنود المشروع التي لم تُحدد لها نسبة خاصة، '
                'وتبقى مستخدمة للسندات غير المرتبطة ببند. يمكنك ضبط نسبة مستقلة '
                'لكل بند من قائمة إعدادات البنود.',
                style: AppTextStyles.bodySecondary,
              ),
              AppSpacing.verticalMd,
              AppNumberField(
                controller: rateCtrl,
                label: 'نسبة الضريبة (%)',
                hint: 'مثال: 15 أو 5 أو 0',
                suffixText: '%',
                prefixIcon: Icons.percent,
              ),
              AppSpacing.verticalSm,
              AppTextField(
                controller: noteCtrl,
                label: 'ملاحظات النسبة الافتراضية (اختياري)',
                maxLines: 2,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          TextButton(
            onPressed: () {
              final r = ProjectCosts.parseOptional(rateCtrl.text);
              if (r == null || r < 0 || r > 100) {
                AppWidgets.showWarning(
                    context, 'أدخل نسبة ضريبة صحيحة بين 0 و 100.');
                return;
              }
              Navigator.pop(dialogContext, true);
            },
            child: const Text('حفظ النسبة'),
          ),
        ],
      ),
    );

    if (ok != true) {
      rateCtrl.dispose();
      noteCtrl.dispose();
      return;
    }

    final rate = ProjectCosts.parseOptional(rateCtrl.text)!
        .clamp(0.0, 100.0)
        .toDouble();
    final note = noteCtrl.text.trim();
    rateCtrl.dispose();
    noteCtrl.dispose();

    setState(() => _saving = true);
    try {
      final uid = _auth.currentUser?.uid ?? '';
      final batch = _firestore.batch();
      batch.set(
        _firestore.collection('project_tax_settings').doc(projectId),
        <String, dynamic>{
          'projectId': projectId,
          'projectName': projectName,
          'taxRate': rate,
          'note': note,
          'updatedBy': uid,
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
      batch.set(
        _firestore.collection('projects').doc(projectId),
        <String, dynamic>{
          'taxRate': rate,
          'taxUpdatedBy': uid,
          'taxUpdatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
      await batch.commit();

      if (!mounted) return;
      AppWidgets.showSuccess(
        context,
        'تم حفظ النسبة الافتراضية (${ProjectCosts.formatNumber(rate)}%) لمشروع $projectName.',
      );
    } catch (e) {
      if (!mounted) return;
      AppWidgets.showError(context, 'تعذر حفظ نسبة الضريبة:\n$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.access.isResolved || !widget.access.scope.isValid) {
      return const AppScaffold(
        title: 'إعدادات الضريبة (%)',
        child: AppError(message: 'تعذر التحقق من نطاق المحافظة والمشاريع.'),
      );
    }

    return AppScaffold(
      title: 'إعدادات الضريبة (%)',
      showBackButton: true,
      child: AppPage(
        scrollable: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AppPageHeader(
              title: 'إعدادات الضريبة (%) حسب البند',
              subtitle:
                  'حدّد نسبة مستقلة لكل بند في المشروع. تُستخدم النسبة '
                  'الافتراضية للمشروع عند غياب نسبة خاصة، وتبقى للسندات غير '
                  'المرتبطة ببند.',
              icon: Icons.percent_outlined,
            ),
            AppSpacing.verticalMd,
            Expanded(
              child: StreamBuilder<
                  List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
                stream: widget.access.projectsStream(
                  _firestore.collection('projects'),
                ),
                builder: (context, projSnap) {
                  if (projSnap.connectionState == ConnectionState.waiting) {
                    return const AppLoading(message: 'جاري تحميل المشاريع...');
                  }
                  if (projSnap.hasError) {
                    return AppError(
                        message: 'تعذر التحميل:\n${projSnap.error}');
                  }

                  final projects = (projSnap.data ??
                          <QueryDocumentSnapshot<Map<String, dynamic>>>[])
                      .where((p) =>
                          (widget.projectIds.isNotEmpty
                              ? widget.projectIds.contains(p.id)
                              : widget.access.unrestricted) &&
                          (widget.fixedProjectId.trim().isEmpty ||
                              p.id == widget.fixedProjectId.trim()))
                      .toList()
                    ..sort((a, b) => _text(a.data()['name'])
                        .compareTo(_text(b.data()['name'])));

                  if (projects.isEmpty) {
                    return const AppEmpty(
                      message: 'لا توجد مشاريع لعرضها.',
                      icon: Icons.business_outlined,
                    );
                  }

                  return StreamBuilder<
                      List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
                    stream: _taxSettingsStream(),
                    builder: (context, taxSnap) {
                      if (taxSnap.hasError) {
                        return AppError(
                          message: 'تعذر تحميل إعدادات الضريبة: ${taxSnap.error}',
                        );
                      }
                      if (!taxSnap.hasData) {
                        return const AppLoading(
                          message: 'جاري تحميل إعدادات الضريبة...',
                        );
                      }
                      final taxByProject = <String, Map<String, dynamic>>{
                        for (final d in taxSnap.data!) d.id: d.data(),
                      };

                      return ListView.separated(
                        padding: const EdgeInsets.only(bottom: 24),
                        itemCount: projects.length,
                        separatorBuilder: (_, __) => AppSpacing.verticalSm,
                        itemBuilder: (context, index) {
                          final p = projects[index];
                          final data = p.data();
                          final taxDoc = taxByProject[p.id];
                          final rate = ProjectCosts.nonNegative(
                            taxDoc?['taxRate'] ?? data['taxRate'],
                          );
                          final note = _text(taxDoc?['note']);
                          final name = _text(data['name'], fallback: 'مشروع');
                          final code = _text(data['code']);

                          return AppCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      width: 48,
                                      height: 48,
                                      decoration: BoxDecoration(
                                        color: AppColors.qualityCostManager
                                            .withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: const Icon(
                                        Icons.percent,
                                        color: AppColors.qualityCostManager,
                                      ),
                                    ),
                                    AppSpacing.horizontalMd,
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            code.isEmpty ? name : '$code — $name',
                                            style: AppTextStyles.cardTitle,
                                          ),
                                          AppSpacing.verticalXs,
                                          Text(
                                            rate > 0
                                                ? 'النسبة الافتراضية للبنود غير المحددة: ${ProjectCosts.formatNumber(rate)}%'
                                                : 'النسبة الافتراضية: 0%',
                                            style: AppTextStyles.small.copyWith(
                                              color: rate > 0
                                                  ? AppColors.primary
                                                  : AppColors.textSecondary,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          if (note.isNotEmpty)
                                            Text(note, style: AppTextStyles.small),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                AppSpacing.verticalSm,
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    FilledButton.icon(
                                      onPressed: _saving
                                          ? null
                                          : () => Navigator.of(context).push(
                                                MaterialPageRoute<void>(
                                                  builder: (_) =>
                                                      _ProjectItemTaxSettingsPage(
                                                    projectId: p.id,
                                                    projectName: name,
                                                    projectDefaultRate: rate,
                                                    access: widget.access,
                                                    projectIds: widget.projectIds,
                                                  ),
                                                ),
                                              ),
                                      icon: const Icon(
                                        Icons.list_alt_outlined,
                                        size: 16,
                                      ),
                                      label: const Text('إعدادات البنود'),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: _saving
                                          ? null
                                          : () => _editTax(
                                                projectId: p.id,
                                                projectName: name,
                                                currentRate: rate,
                                                currentNote: note,
                                              ),
                                      icon: const Icon(Icons.edit, size: 16),
                                      label: const Text('النسبة الافتراضية'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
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
  }
}

class _ProjectItemTaxSettingsPage extends StatefulWidget {
  const _ProjectItemTaxSettingsPage({
    required this.projectId,
    required this.projectName,
    required this.projectDefaultRate,
    required this.access,
    required this.projectIds,
  });

  final String projectId;
  final String projectName;
  final double projectDefaultRate;
  final ProjectAccess access;
  final List<String> projectIds;

  @override
  State<_ProjectItemTaxSettingsPage> createState() =>
      _ProjectItemTaxSettingsPageState();
}

class _ProjectItemTaxSettingsPageState
    extends State<_ProjectItemTaxSettingsPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  bool _saving = false;

  String _text(dynamic value, {String fallback = ''}) {
    final text = (value ?? '').toString().trim();
    return text.isEmpty ? fallback : text;
  }

  bool get _canAccessProject =>
      widget.access.isResolved &&
      widget.access.scope.isValid &&
      widget.access.allows(widget.projectId) &&
      (widget.projectIds.isEmpty ||
          widget.projectIds.contains(widget.projectId));

  Stream<QuerySnapshot<Map<String, dynamic>>> _itemsStream() => _firestore
      .collection('items')
      .where('projectId', isEqualTo: widget.projectId)
      .snapshots();

  Future<void> _editItemTax({
    required String itemId,
    required String itemName,
    required double currentRate,
    required bool hasItemRate,
    required String currentNote,
  }) async {
    if (!_canAccessProject) {
      AppWidgets.showError(context, 'المشروع خارج نطاق المحافظة أو الإسناد.');
      return;
    }

    final rateController = TextEditingController(
      text: ProjectCosts.toEditText(currentRate),
    );
    final noteController = TextEditingController(text: currentNote);

    final decision = await showDialog<_ItemTaxDialogResult>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('نسبة الضريبة — $itemName'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'حدد نسبة خاصة بهذا البند. إدخال 0% يعفي البند من الضريبة، '
                'حتى لو كانت للمشروع نسبة افتراضية.',
                style: AppTextStyles.bodySecondary,
              ),
              AppSpacing.verticalMd,
              AppNumberField(
                controller: rateController,
                label: 'نسبة الضريبة للبند (%)',
                hint: 'مثال: 15 أو 5 أو 0',
                suffixText: '%',
                prefixIcon: Icons.percent,
              ),
              AppSpacing.verticalSm,
              AppTextField(
                controller: noteController,
                label: 'ملاحظات (اختياري)',
                maxLines: 2,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(
              dialogContext,
              _ItemTaxDialogResult.cancel,
            ),
            child: const Text('إلغاء'),
          ),
          if (hasItemRate)
            TextButton(
              onPressed: () => Navigator.pop(
                dialogContext,
                _ItemTaxDialogResult.inherit,
              ),
              child: const Text('استخدام نسبة المشروع الافتراضية'),
            ),
          TextButton(
            onPressed: () {
              final rate = ProjectCosts.parseOptional(rateController.text);
              if (rate == null || rate < 0 || rate > 100) {
                AppWidgets.showWarning(
                  context,
                  'أدخل نسبة ضريبة صحيحة بين 0 و 100.',
                );
                return;
              }
              Navigator.pop(dialogContext, _ItemTaxDialogResult.save);
            },
            child: const Text('حفظ النسبة'),
          ),
        ],
      ),
    );

    if (decision == null || decision == _ItemTaxDialogResult.cancel) {
      rateController.dispose();
      noteController.dispose();
      return;
    }

    final rate = ProjectCosts.parseOptional(rateController.text)!
        .clamp(0.0, 100.0)
        .toDouble();
    final note = noteController.text.trim();
    rateController.dispose();
    noteController.dispose();

    final uid = _auth.currentUser?.uid ?? '';
    setState(() => _saving = true);
    try {
      final itemRef = _firestore.collection('items').doc(itemId);
      if (decision == _ItemTaxDialogResult.inherit) {
        await itemRef.update(<String, dynamic>{
          'taxRate': FieldValue.delete(),
          'taxNote': FieldValue.delete(),
          'taxUpdatedBy': uid,
          'taxUpdatedAt': FieldValue.serverTimestamp(),
        });
      } else {
        await itemRef.set(
          <String, dynamic>{
            'taxRate': rate,
            'taxNote': note,
            'taxUpdatedBy': uid,
            'taxUpdatedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );
      }
      if (!mounted) return;
      AppWidgets.showSuccess(
        context,
        decision == _ItemTaxDialogResult.inherit
            ? 'تمت إعادة ضريبة «$itemName» إلى النسبة الافتراضية للمشروع.'
            : 'تم حفظ ضريبة «$itemName» بنسبة ${ProjectCosts.formatNumber(rate)}%.',
      );
    } catch (error) {
      if (!mounted) return;
      AppWidgets.showError(context, 'تعذر حفظ نسبة ضريبة البند:\n$error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_canAccessProject) {
      return const AppScaffold(
        title: 'ضريبة بنود المشروع',
        child: AppError(message: 'المشروع خارج نطاق المحافظة أو الإسناد.'),
      );
    }

    return AppScaffold(
      title: 'ضريبة بنود المشروع',
      showBackButton: true,
      child: AppPage(
        scrollable: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppPageHeader(
              title: 'نسبة الضريبة حسب البند',
              subtitle: widget.projectName,
              icon: Icons.percent_outlined,
            ),
            AppSpacing.verticalSm,
            const Text(
              'تُطبق النسبة الخاصة على سندات الصرف المرتبطة بالبند. '
              'إذا لم تُحدد نسبة خاصة، تُستخدم نسبة المشروع الافتراضية. '
              'احفظ 0% لإعفاء بند بعينه.',
              style: AppTextStyles.bodySecondary,
            ),
            AppSpacing.verticalMd,
            Expanded(
              child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: _itemsStream(),
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return AppError(
                      message: 'تعذر تحميل بنود المشروع:\n${snapshot.error}',
                    );
                  }
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const AppLoading(
                      message: 'جاري تحميل بنود المشروع...',
                    );
                  }

                  final items = [...?snapshot.data?.docs]
                    ..sort((a, b) {
                      final aData = a.data();
                      final bData = b.data();
                      final aName = _text(
                        aData['name'],
                        fallback: _text(aData['typeName']),
                      );
                      final bName = _text(
                        bData['name'],
                        fallback: _text(bData['typeName']),
                      );
                      return aName.compareTo(bName);
                    });

                  if (items.isEmpty) {
                    return const AppEmpty(
                      message: 'لا توجد بنود مضافة لهذا المشروع بعد.',
                      icon: Icons.list_alt_outlined,
                    );
                  }

                  return ListView.separated(
                    padding: const EdgeInsets.only(bottom: 24),
                    itemCount: items.length,
                    separatorBuilder: (_, __) => AppSpacing.verticalSm,
                    itemBuilder: (context, index) {
                      final item = items[index];
                      final data = item.data();
                      final hasItemRate = data.containsKey('taxRate');
                      final rate = hasItemRate
                          ? ProjectCosts.nonNegative(data['taxRate'])
                          : widget.projectDefaultRate;
                      final note = _text(data['taxNote']);
                      final name = _text(
                        data['name'],
                        fallback: _text(
                          data['typeName'],
                          fallback: _text(data['itemDefinitionName'], fallback: 'بند'),
                        ),
                      );
                      final code = _text(data['code']);
                      final rateLabel = hasItemRate
                          ? 'نسبة خاصة بالبند: ${ProjectCosts.formatNumber(rate)}%'
                          : widget.projectDefaultRate > 0
                              ? 'موروثة من النسبة الافتراضية: ${ProjectCosts.formatNumber(rate)}%'
                              : 'غير مفعّلة (0%)';

                      return AppCard(
                        child: Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: AppColors.qualityCostManager
                                    .withValues(alpha: 0.10),
                                borderRadius: BorderRadius.circular(11),
                              ),
                              child: const Icon(
                                Icons.percent,
                                color: AppColors.qualityCostManager,
                              ),
                            ),
                            AppSpacing.horizontalSm,
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    code.isEmpty ? name : '$code — $name',
                                    style: AppTextStyles.cardTitle,
                                  ),
                                  AppSpacing.verticalXs,
                                  Text(
                                    rateLabel,
                                    style: AppTextStyles.small.copyWith(
                                      color: rate > 0
                                          ? AppColors.primary
                                          : AppColors.textSecondary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  if (!hasItemRate &&
                                      widget.projectDefaultRate <= 0)
                                    const Text(
                                      'لم تُحدد نسبة خاصة أو افتراضية.',
                                      style: AppTextStyles.small,
                                    ),
                                  if (note.isNotEmpty)
                                    Text(note, style: AppTextStyles.small),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'تحديد نسبة البند',
                              onPressed: _saving
                                  ? null
                                  : () => _editItemTax(
                                        itemId: item.id,
                                        itemName: name,
                                        currentRate: rate,
                                        hasItemRate: hasItemRate,
                                        currentNote: note,
                                      ),
                              icon: const Icon(Icons.edit_outlined),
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
  }
}
