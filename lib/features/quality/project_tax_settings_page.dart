import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/services/cost_prices.dart';
import '../../core/services/project_access.dart';
import '../../core/services/project_cost_sync.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/costs.dart';
import '../../core/widgets/app_widgets.dart';

// =============================================================
// ضريبة المعدات لكل بند وضريبة السندات لكل مشروع — مدير التكلفة والإنتاج
// =============================================================
// ضريبة المعدات إعداد مستقل على مستوى البند وتشمل كل أسطر قسم المعدات.
// أما ضريبة السندات فتبقى على مستوى المشروع ولا تتأثر بنسبة البند.
// =============================================================

enum _ItemTaxDialogResult { cancel, save, clear }

class ProjectTaxSettingsPage extends StatefulWidget {
  const ProjectTaxSettingsPage({
    super.key,
    this.projectIds = const <String>[],
    required this.access,
  });

  final List<String> projectIds;
  final ProjectAccess access;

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
      (widget.projectIds.isEmpty || widget.projectIds.contains(projectId));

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
        title: Text('ضريبة السندات — $projectName'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'هذه ضريبة المشروع على السندات فقط. لا تُستخدم في حساب تكاليف '
                'المعدات؛ تُحدد ضريبة المعدات بشكل مستقل لكل بند من إعدادات البنود.',
                style: AppTextStyles.bodySecondary,
              ),
              AppSpacing.verticalMd,
              AppNumberField(
                controller: rateCtrl,
                label: 'نسبة ضريبة السندات (%)',
                hint: 'مثال: 15 أو 5 أو 0',
                suffixText: '%',
                prefixIcon: Icons.percent,
              ),
              AppSpacing.verticalSm,
              AppTextField(
                controller: noteCtrl,
                label: 'ملاحظات ضريبة السندات (اختياري)',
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
        'تم حفظ ضريبة السندات (${ProjectCosts.formatNumber(rate)}%) لمشروع $projectName.',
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
              title: 'ضريبة المعدات حسب البند وضريبة السندات',
              subtitle:
                  'حدد ضريبة المعدات لكل بند. ضريبة المشروع على السندات '
                  'إعداد مستقل ولا تتغير بتغيير نسبة البند.',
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
                          widget.access.unrestricted ||
                          widget.projectIds.contains(p.id))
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
                                                ? 'ضريبة السندات على المشروع: ${ProjectCosts.formatNumber(rate)}%'
                                                : 'ضريبة السندات على المشروع: 0%',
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
                                                    access: widget.access,
                                                    projectIds: widget.projectIds,
                                                  ),
                                                ),
                                              ),
                                      icon: const Icon(
                                        Icons.list_alt_outlined,
                                        size: 16,
                                      ),
                                      label: const Text('ضريبة المعدات لكل بند'),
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
                                      label: const Text('ضريبة السندات'),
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
    required this.access,
    required this.projectIds,
  });

  final String projectId;
  final String projectName;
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
        title: Text('ضريبة المعدات — $itemName'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'تطبق هذه النسبة على جميع أسطر قسم تكاليف المعدات في هذا البند '
                'وتدخل في إجمالي المعدات المخططة فقط. لا تؤثر في ضريبة السندات. '
                'إدخال 0% يعفي معدات هذا البند.',
                style: AppTextStyles.bodySecondary,
              ),
              AppSpacing.verticalMd,
              AppNumberField(
                controller: rateController,
                label: 'نسبة ضريبة المعدات (%)',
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
                _ItemTaxDialogResult.clear,
              ),
              child: const Text('إلغاء ضريبة المعدات (0%)'),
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

    final double? rate = decision == _ItemTaxDialogResult.clear
        ? null
        : ProjectCosts.parseOptional(rateController.text)!
            .clamp(0.0, 100.0)
            .toDouble();
    final note = noteController.text.trim();
    rateController.dispose();
    noteController.dispose();

    final uid = _auth.currentUser?.uid ?? '';
    setState(() => _saving = true);
    try {
      await CostPrices.saveEquipmentTaxRate(
        itemId: itemId,
        projectId: widget.projectId,
        userId: uid,
        equipmentTaxRate: rate,
        note: note,
      );

      ProjectCostTotals? totals;
      try {
        totals = await ProjectCostSync.applyTotals(widget.projectId);
      } catch (error) {
        debugPrint('تعذرت مزامنة إجمالي المشروع بعد تحديث ضريبة المعدات: $error');
      }

      if (!mounted) return;
      AppWidgets.showSuccess(
        context,
        <String>[
          rate == null
              ? 'تم إلغاء ضريبة المعدات للبند «$itemName» (0%).'
              : 'تم حفظ ضريبة معدات «$itemName» بنسبة '
                  '${ProjectCosts.formatNumber(rate)}%.',
          if (totals != null)
            'إجمالي تكلفة المشروع المخطط: '
                '${ProjectCosts.formatMoney(totals.total)}',
        ].join('\n'),
      );
    } catch (error) {
      if (!mounted) return;
      AppWidgets.showError(context, 'تعذر حفظ ضريبة المعدات للبند:\n$error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_canAccessProject) {
      return const AppScaffold(
        title: 'ضريبة المعدات حسب البند',
        child: AppError(message: 'المشروع خارج نطاق المحافظة أو الإسناد.'),
      );
    }

    return AppScaffold(
      title: 'ضريبة المعدات حسب البند',
      showBackButton: true,
      child: AppPage(
        scrollable: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppPageHeader(
              title: 'ضريبة المعدات حسب البند',
              subtitle: widget.projectName,
              icon: Icons.percent_outlined,
            ),
            AppSpacing.verticalSm,
            const Text(
              'نسبة واحدة لكل بند تُطبق على جميع أسطر قسم تكاليف المعدات، '
              'وتدخل في إجمالي المعدات المخططة. لا تُستخدم هذه النسبة في '
              'السندات؛ ضريبة السندات تُحدد من إعداد المشروع المستقل.',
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
                      final hasItemRate =
                          ProjectCosts.hasEquipmentTaxRate(data);
                      final rate = ProjectCosts.equipmentTaxRateOf(data);
                      final note = _text(
                        data[ProjectCosts.equipmentTaxNoteField] ??
                            data['taxNote'],
                      );
                      final name = _text(
                        data['name'],
                        fallback: _text(
                          data['typeName'],
                          fallback: _text(data['itemDefinitionName'], fallback: 'بند'),
                        ),
                      );
                      final code = _text(data['code']);
                      final rateLabel = hasItemRate
                          ? 'ضريبة المعدات للبند: ${ProjectCosts.formatNumber(rate)}%'
                          : 'لا توجد ضريبة معدات لهذا البند (0%)';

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
                                  if (note.isNotEmpty)
                                    Text(note, style: AppTextStyles.small),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'تحديد ضريبة المعدات للبند',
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
