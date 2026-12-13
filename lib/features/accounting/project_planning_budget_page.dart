import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/services/project_access.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/costs.dart';
import '../../core/widgets/app_widgets.dart';
import 'project_planning_budget.dart';

// =============================================================
// صفحة الموازنة التخطيطية للمشروع
// =============================================================

class ProjectPlanningBudgetPage extends StatefulWidget {
  const ProjectPlanningBudgetPage({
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
  State<ProjectPlanningBudgetPage> createState() =>
      _ProjectPlanningBudgetPageState();
}

class _ProjectPlanningBudgetPageState extends State<ProjectPlanningBudgetPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  String? _selectedProjectId;
  bool _saving = false;
  ProjectAccess _access = ProjectAccess.pending;

  @override
  void initState() {
    super.initState();
    if (widget.fixedProjectId != null && widget.fixedProjectId!.isNotEmpty) {
      _selectedProjectId = widget.fixedProjectId;
    } else if (widget.projectIds.isNotEmpty) {
      _selectedProjectId = widget.projectIds.first;
    }
    _loadAccess();
  }

  Future<void> _loadAccess() async {
    final ProjectAccess access = widget.access ?? await ProjectAccess.resolve(
      userProjectIds: widget.projectIds,
    );
    if (!mounted) return;
    setState(() => _access = access);
  }

  String _text(dynamic v, {String fallback = ''}) {
    final s = (v ?? '').toString().trim();
    return s.isEmpty ? fallback : s;
  }

  Future<void> _editBudget(ProjectPlanningBudget current) async {
    if (!_access.isResolved ||
        !_access.scope.isValid ||
        !_access.allows(current.projectId) ||
        (widget.fixedProjectId?.trim().isNotEmpty == true &&
            widget.fixedProjectId!.trim() != current.projectId) ||
        (widget.projectIds.isNotEmpty &&
            !widget.projectIds.contains(current.projectId))) {
      AppWidgets.showError(context, 'المشروع خارج نطاق المحافظة أو الإسناد.');
      return;
    }
    final revenueCtrl = TextEditingController(
      text: ProjectCosts.toEditText(current.contractRevenue),
    );
    final overheadCtrl = TextEditingController(
      text: ProjectCosts.toEditText(current.overheadBudgetLimit),
    );
    final contingencyCtrl = TextEditingController(
      text: ProjectCosts.toEditText(current.contingencyReserve),
    );
    final periodCtrl = TextEditingController(text: current.fiscalPeriod);
    final notesCtrl = TextEditingController(text: current.notes);

    final Map<String, TextEditingController> catCtrls = {
      for (final c in ProjectCosts.categories)
        c.key: TextEditingController(
          text: ProjectCosts.toEditText(
            current.categoryBudgetLimits[c.key] ?? 0,
          ),
        ),
    };

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('تعديل الموازنة التخطيطية — ${current.label}'),
        content: SizedBox(
          width: 540,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppNumberField(
                  controller: revenueCtrl,
                  label: 'قيمة العقد / الإيرادات التقديرية',
                  suffixText: ProjectCosts.currency,
                ),
                AppSpacing.verticalSm,
                AppTextField(
                  controller: periodCtrl,
                  label: 'الفترة / السنة التخطيطية',
                  hint: 'مثال: 2026 / المرحلة الأولى',
                ),
                const Divider(height: 22),
                Text(
                  'مخصصات البنود على مستوى المشروع (اختياري — يُترك فارغًا '
                  'لاعتماد مجموع البنود تلقائيًا):',
                  style: AppTextStyles.small,
                ),
                AppSpacing.verticalSm,
                for (final c in ProjectCosts.categories) ...[
                  AppNumberField(
                    controller: catCtrls[c.key]!,
                    label: '${c.label} (البنود: ${ProjectCosts.formatMoney(current.itemsPlannedByCategory[c.key] ?? 0)})',
                    suffixText: ProjectCosts.currency,
                  ),
                  AppSpacing.verticalXs,
                ],
                const Divider(height: 22),
                AppNumberField(
                  controller: overheadCtrl,
                  label:
                      'مخصص التكاليف المحملة على المشروع (المسجلة: ${ProjectCosts.formatMoney(current.overheadPlannedFromDocs)})',
                  suffixText: ProjectCosts.currency,
                ),
                AppSpacing.verticalSm,
                AppNumberField(
                  controller: contingencyCtrl,
                  label: 'احتياطي الطوارئ والمخاطر',
                  suffixText: ProjectCosts.currency,
                ),
                AppSpacing.verticalSm,
                AppTextField(
                  controller: notesCtrl,
                  label: 'ملاحظات واعتمادات الموازنة',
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
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('حفظ الموازنة'),
          ),
        ],
      ),
    );

    if (confirmed != true) {
      revenueCtrl.dispose();
      overheadCtrl.dispose();
      contingencyCtrl.dispose();
      periodCtrl.dispose();
      notesCtrl.dispose();
      for (final ctrl in catCtrls.values) {
        ctrl.dispose();
      }
      return;
    }

    setState(() => _saving = true);
    try {
      final uid = _auth.currentUser?.uid ?? '';
      final updated = ProjectPlanningBudget(
        projectId: current.projectId,
        projectCode: current.projectCode,
        projectName: current.projectName,
        contractRevenue: ProjectCosts.parseNumber(revenueCtrl.text),
        itemsPlannedByCategory: current.itemsPlannedByCategory,
        itemsActualByCategory: current.itemsActualByCategory,
        categoryBudgetLimits: <String, double>{
          for (final c in ProjectCosts.categories)
            c.key: ProjectCosts.parseNumber(catCtrls[c.key]!.text),
        },
        overheadPlannedFromDocs: current.overheadPlannedFromDocs,
        overheadBudgetLimit: ProjectCosts.parseNumber(overheadCtrl.text),
        overheadActual: current.overheadActual,
        contingencyReserve: ProjectCosts.parseNumber(contingencyCtrl.text),
        fiscalPeriod: periodCtrl.text.trim(),
        notes: notesCtrl.text.trim(),
      );

      final data = updated.toSaveMap(userId: uid)
        ..['updatedAt'] = FieldValue.serverTimestamp();

      if (!_access.allows(current.projectId)) {
        throw StateError('المشروع خارج نطاق المحافظة أو الإسناد.');
      }
      if (_access.scope.isScoped) {
        data['governorateId'] = _access.scope.governorateId;
        data['governorateName'] = _access.scope.governorateName;
      }
      await _firestore
          .collection('project_planning_budgets')
          .doc(current.projectId)
          .set(data, SetOptions(merge: true));

      if (!mounted) return;
      AppWidgets.showSuccess(context, 'تم حفظ الموازنة التخطيطية للمشروع.');
    } catch (e) {
      if (!mounted) return;
      AppWidgets.showError(context, 'تعذر حفظ الموازنة:\n$e');
    } finally {
      revenueCtrl.dispose();
      overheadCtrl.dispose();
      contingencyCtrl.dispose();
      periodCtrl.dispose();
      notesCtrl.dispose();
      for (final ctrl in catCtrls.values) {
        ctrl.dispose();
      }
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_access.isResolved) {
      return const AppScaffold(
        title: 'الموازنة التخطيطية للمشروع',
        child: AppLoading(message: 'جاري التحقق من نطاق المحافظة...'),
      );
    }
    if (!_access.scope.isValid) {
      return const AppScaffold(
        title: 'الموازنة التخطيطية للمشروع',
        child: AppError(message: 'تعذر التحقق من نطاق المشاريع.'),
      );
    }

    return AppScaffold(
      title: 'الموازنة التخطيطية للمشروع',
      showBackButton: true,
      child: AppPage(
        scrollable: false,
        child: StreamBuilder<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
          stream: _access.projectsStream(_firestore.collection('projects')),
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
                  if (widget.projectIds.isNotEmpty &&
                      !widget.projectIds.contains(d.id)) return false;
                  if (!_access.allows(d.id)) return false;
                  return d.data()['isActive'] != false;
                })
                .toList()
              ..sort((a, b) => _text(a.data()['name'])
                  .compareTo(_text(b.data()['name'])));

            if (projects.isEmpty) {
              return const AppEmpty(
                message: 'لا توجد مشاريع متاحة.',
                icon: Icons.pie_chart_outline,
              );
            }

            if (_selectedProjectId == null ||
                !projects.any((p) => p.id == _selectedProjectId)) {
              _selectedProjectId = projects.first.id;
            }

            final projectDoc =
                projects.firstWhere((p) => p.id == _selectedProjectId);

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const AppPageHeader(
                  title: 'الموازنة التخطيطية للمشروع',
                  subtitle:
                      'موازنة شاملة على مستوى المشروع تجمع بنوده بالأقسام الستة '
                      'والتكاليف المحملة واحتياطي الطوارئ ومقارنتها بالمنصرف الفعلي.',
                  icon: Icons.pie_chart_outline,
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
                  child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                    stream: _firestore
                        .collection('project_planning_budgets')
                        .doc(projectDoc.id)
                        .snapshots(),
                    builder: (context, budgetSnap) {
                      if (budgetSnap.connectionState == ConnectionState.waiting) {
                        return const AppLoading(
                            message: 'جاري تحميل الموازنة التخطيطية...');
                      }

                      final budget = ProjectPlanningBudget.fromMaps(
                        projectId: projectDoc.id,
                        projectData: projectDoc.data(),
                        savedBudget: budgetSnap.data?.data(),
                      );

                      return ListView(
                        padding: const EdgeInsets.only(bottom: 32),
                        children: [
                          if (!widget.readOnly) ...[
                            AppButton(
                              label: _saving
                                  ? 'جارٍ الحفظ...'
                                  : 'تعديل / اعتماد الموازنة التخطيطية',
                              icon: Icons.edit_note_outlined,
                              expanded: true,
                              onPressed:
                                  _saving ? null : () => _editBudget(budget),
                            ),
                            AppSpacing.verticalMd,
                          ],
                          _buildSummaryCard(budget),
                          AppSpacing.verticalMd,
                          _buildOverheadAndReserveCard(budget),
                          AppSpacing.verticalMd,
                          const AppSectionTitle(
                            title: 'تفصيل الموازنة حسب أقسام التكلفة الستة',
                          ),
                          AppSpacing.verticalSm,
                          for (final line in budget.categoryLines) ...[
                            _buildCategoryRow(line),
                            AppSpacing.verticalSm,
                          ],
                          if (budget.notes.isNotEmpty) ...[
                            AppSpacing.verticalSm,
                            AppCard(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('ملاحظات الموازنة',
                                      style: AppTextStyles.cardTitle),
                                  AppSpacing.verticalXs,
                                  Text(budget.notes, style: AppTextStyles.body),
                                ],
                              ),
                            ),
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

  Widget _buildSummaryCard(ProjectPlanningBudget budget) {
    final ratio = (budget.utilizationPercent / 100).clamp(0.0, 1.0);
    final statusColor =
        budget.isOverBudget ? AppColors.danger : AppColors.success;

    return AppCard(
      color: AppColors.primary.withValues(alpha: 0.04),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  budget.label,
                  style: AppTextStyles.cardTitle,
                ),
              ),
              AppStatusBadge(
                text: budget.isOverBudget
                    ? 'تجاوز الموازنة'
                    : 'ضمن الموازنة',
                color: statusColor,
              ),
            ],
          ),
          if (budget.fiscalPeriod.isNotEmpty) ...[
            AppSpacing.verticalXs,
            Text('الفترة: ${budget.fiscalPeriod}',
                style: AppTextStyles.bodySecondary),
          ],
          const Divider(height: 20),
          AppInfoRow(
            label: 'قيمة العقد / الإيرادات التقديرية',
            value: ProjectCosts.formatMoney(budget.contractRevenue),
            icon: Icons.account_balance_outlined,
          ),
          AppSpacing.verticalXs,
          AppInfoRow(
            label: 'إجمالي الموازنة التخطيطية',
            value: ProjectCosts.formatMoney(budget.totalPlannedBudget),
            icon: Icons.pie_chart_outline,
          ),
          AppSpacing.verticalXs,
          AppInfoRow(
            label: 'إجمالي المنصرف الفعلي',
            value: ProjectCosts.formatMoney(budget.totalActualSpent),
            icon: Icons.payments_outlined,
          ),
          AppSpacing.verticalXs,
          AppInfoRow(
            label: budget.remainingBudget >= 0
                ? 'المتبقي من الموازنة'
                : 'تجاوز الموازنة بمقدار',
            value: ProjectCosts.formatMoney(budget.remainingBudget.abs()),
            icon: budget.remainingBudget >= 0
                ? Icons.savings_outlined
                : Icons.warning_amber_outlined,
          ),
          AppSpacing.verticalXs,
          AppInfoRow(
            label: 'صافي الفائض / الربح التخطيطي',
            value:
                '${ProjectCosts.formatMoney(budget.expectedProfit)} (${budget.expectedMarginPercent.toStringAsFixed(1)}%)',
            icon: Icons.trending_up_outlined,
          ),
          AppSpacing.verticalMd,
          AppProgress(
            value: ratio,
            label:
                'نسبة الصرف من الموازنة (${budget.utilizationPercent.toStringAsFixed(1)}%)',
            progressColor: statusColor,
          ),
        ],
      ),
    );
  }

  Widget _buildOverheadAndReserveCard(ProjectPlanningBudget budget) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'التكاليف على مستوى المشروع (خارج البنود)',
            style: AppTextStyles.cardTitle,
          ),
          const Divider(height: 16),
          AppInfoRow(
            label: 'التكاليف المحملة المخططة (موازنة)',
            value: ProjectCosts.formatMoney(budget.effectiveOverheadBudget),
            icon: Icons.account_balance_wallet_outlined,
          ),
          AppSpacing.verticalXs,
          AppInfoRow(
            label: 'التكاليف المحملة الفعلية',
            value: ProjectCosts.formatMoney(budget.overheadActual),
            icon: Icons.payments_outlined,
          ),
          AppSpacing.verticalXs,
          AppInfoRow(
            label: 'احتياطي الطوارئ والمخاطر',
            value: ProjectCosts.formatMoney(budget.contingencyReserve),
            icon: Icons.shield_outlined,
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryRow(PlanningCategoryLine line) {
    final ratio = (line.utilizationPercent / 100).clamp(0.0, 1.0);
    final color = line.isOverBudget ? AppColors.danger : line.category.color;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(line.category.icon, color: line.category.color, size: 20),
              AppSpacing.horizontalSm,
              Expanded(
                child: Text(
                  line.category.label,
                  style: AppTextStyles.cardTitle,
                ),
              ),
              AppStatusBadge(
                text: '${line.utilizationPercent.toStringAsFixed(1)}%',
                color: color,
              ),
            ],
          ),
          const Divider(height: 14),
          AppInfoRow(
            label: 'موازنة المشروع المعتمدة',
            value: ProjectCosts.formatMoney(line.effectiveBudget),
            icon: Icons.pie_chart_outline,
          ),
          AppSpacing.verticalXs,
          AppInfoRow(
            label: 'مجموع مخطط البنود',
            value: ProjectCosts.formatMoney(line.itemsPlanned),
            icon: Icons.list_alt_outlined,
          ),
          AppSpacing.verticalXs,
          AppInfoRow(
            label: 'المنصرف الفعلي',
            value: ProjectCosts.formatMoney(line.actualSpent),
            icon: Icons.payments_outlined,
          ),
          AppSpacing.verticalXs,
          AppInfoRow(
            label: line.variance >= 0 ? 'المتبقي' : 'التجاوز',
            value: ProjectCosts.formatMoney(line.variance.abs()),
            icon: line.variance >= 0
                ? Icons.check_circle_outline
                : Icons.error_outline,
          ),
          AppSpacing.verticalSm,
          AppProgress(
            value: ratio,
            progressColor: color,
          ),
        ],
      ),
    );
  }
}
