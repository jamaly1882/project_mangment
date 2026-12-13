import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/services/project_access.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/costs.dart';
import '../../core/widgets/app_widgets.dart';

// =============================================================
// إعدادات الضريبة (%) للمشاريع — مدير التكلفة والإنتاج
// =============================================================
// مدير التكلفة والإنتاج يحدّد نسبة الضريبة (%) لكل مشروع،
// ويحسبها المحاسب تلقائيًا ضمن المبالغ عند إدخال السندات.
// =============================================================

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
        title: Text('نسبة الضريبة — $projectName'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'أدخل نسبة الضريبة المئوية (%) لهذا المشروع. سيعتمدها المحاسب '
                'عند إدخال السندات والمصروفات.',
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
                label: 'ملاحظات الضريبة (اختياري)',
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
              final r = ProjectCosts.parseNumber(rateCtrl.text);
              if (r < 0 || r > 100) {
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

    final rate = ProjectCosts.parseNumber(rateCtrl.text)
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
        'تم حفظ نسبة الضريبة (${ProjectCosts.formatNumber(rate)}%) لمشروع $projectName.',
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
              title: 'إعدادات الضريبة (%) للمشاريع',
              subtitle:
                  'يحدّد مدير التكلفة والإنتاج نسبة الضريبة (%) لكل مشروع، '
                  'ويحسبها المحاسب ضمن المبالغ تلقائيًا.',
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
                            child: Row(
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
                                            ? 'نسبة الضريبة المعتمدة: ${ProjectCosts.formatNumber(rate)}%'
                                            : 'غير مفعّلة (0%)',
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
                                FilledButton.icon(
                                  onPressed: _saving
                                      ? null
                                      : () => _editTax(
                                            projectId: p.id,
                                            projectName: name,
                                            currentRate: rate,
                                            currentNote: note,
                                          ),
                                  icon: const Icon(Icons.edit, size: 16),
                                  label: const Text('تحديد النسبة'),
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
