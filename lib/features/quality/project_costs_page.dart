import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../core/services/project_access.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/costs.dart';
import '../../core/widgets/app_widgets.dart';
import '../accounting/project_planning_budget_page.dart';
import 'item_prices_page.dart';
import 'project_overhead_costs_page.dart';
import 'project_prices_page.dart';
import 'project_tax_settings_page.dart';

// =============================================================
// تكاليف مشروع واحد — جدول مستقل لكل مشروع
// =============================================================
// أُلغي مهندس المشروع، وصارت التكاليف تُدار لكل مشروع على حدة:
//   • أسعار البنود تُحفظ في البند نفسه (items/item_details) والبند
//     يتبع مشروعًا واحدًا، فلا تتسرب أسعار مشروع إلى مشروع آخر.
//   • التكاليف المحملة والموازنة والضريبة تُحفظ بمفتاح المشروع
//     (project_overhead_costs / project_tax_settings / projects).
//   • كل صفحة تُفتح من هنا تُقيَّد بهذا المشروع فقط (projectIds=[id])
//     أو بـ fixedProjectId، فلا تعرض بنود مشروع آخر ولا تعدّلها.
//
// الصفحة تعرض مجاميع هذا المشروع من وثيقته (تُحدَّث آليًا عبر
// ProjectCostSync) وقائمة بنوده، مع مداخل تعديل أسعاره.
// =============================================================

class ProjectCostsPage extends StatefulWidget {
  const ProjectCostsPage({
    super.key,
    required this.projectId,
    this.projectName = '',
  });

  final String projectId;
  final String projectName;

  @override
  State<ProjectCostsPage> createState() => _ProjectCostsPageState();
}

class _ProjectCostsPageState extends State<ProjectCostsPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  ProjectAccess _access = ProjectAccess.pending;

  String get _projectId => widget.projectId.trim();

  @override
  void initState() {
    super.initState();
    _loadAccess();
  }

  Future<void> _loadAccess() async {
    final ProjectAccess access = await ProjectAccess.resolve();
    if (!mounted) return;
    setState(() => _access = access);
  }

  String _text(dynamic value, {String fallback = ''}) {
    final String text = (value ?? '').toString().trim();
    return text.isEmpty ? fallback : text;
  }

  double _money(dynamic value) => ProjectCosts.nonNegative(value);

  void _push(Widget page) {
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));
  }

  List<String> get _projectScope => <String>[_projectId];

  @override
  Widget build(BuildContext context) {
    if (!_access.isResolved) {
      return const AppScaffold(
        title: 'تكاليف المشروع',
        showBackButton: true,
        child: AppLoading(message: 'جاري التحقق من نطاق المشروع...'),
      );
    }

    final bool allowed = _access.isResolved &&
        _access.scope.isValid &&
        _access.allows(_projectId);

    if (!allowed) {
      return AppScaffold(
        title: 'تكاليف المشروع',
        showBackButton: true,
        child: AppError(
          message: 'هذا المشروع خارج نطاق محافظتك أو غير مسند إلى حسابك.',
          onRetry: _loadAccess,
        ),
      );
    }

    return AppScaffold(
      title: 'تكاليف المشروع',
      showBackButton: true,
      child: AppPage(
        child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: _firestore.collection('projects').doc(_projectId).snapshots(),
          builder: (context, projectSnapshot) {
            if (projectSnapshot.hasError) {
              return AppError(
                message: 'تعذر تحميل المشروع: ${projectSnapshot.error}',
                onRetry: () => setState(() {}),
              );
            }
            if (!projectSnapshot.hasData) {
              return const AppLoading(message: 'جاري تحميل المشروع...');
            }

            final Map<String, dynamic> project = projectSnapshot.data!.data() ??
                <String, dynamic>{};
            final String name = _text(
              project['name'],
              fallback: widget.projectName.isEmpty ? 'مشروع' : widget.projectName,
            );
            final String code = _text(project['code']);
            final String sector = _text(project['sectorName'], fallback: 'غير محدد');
            final String district =
                _text(project['districtName'], fallback: 'غير محددة');
            final bool active = (project['status'] ?? 'active') == 'active';

            final double plannedTotal = _money(project[ProjectCosts.totalField]);
            final double actualTotal =
                _money(project[ProjectCosts.actualTotalField]);
            final double overhead = _money(
              project[ProjectCosts.overheadPlannedField],
            );
            final double grandTotal = _money(
              project[ProjectCosts.grandTotalField],
            );
            final int itemsCount = _int(project['costsProjectItemCount']);
            final double taxRate = _money(project['taxRate']);

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                AppPageHeader(
                  title: code.isEmpty ? name : '$name — $code',
                  subtitle:
                      'القطاع: $sector  |  المديرية: $district\n'
                      'جدول تكاليف هذا المشروع وحده: تعديل أي سعر هنا لا يمس '
                      'أي مشروع آخر.',
                  icon: Icons.account_balance_wallet_outlined,
                ),
                AppSpacing.verticalMd,
                AppResponsiveGrid(
                  minItemWidth: 210,
                  spacing: 12,
                  children: <Widget>[
                    AppStatCard(
                      title: 'إجمالي التكلفة المخططة',
                      value: ProjectCosts.formatMoney(plannedTotal),
                      icon: Icons.calculate_outlined,
                      color: AppColors.qualityCostManager,
                    ),
                    AppStatCard(
                      title: 'إجمالي التكلفة الفعلية',
                      value: ProjectCosts.formatMoney(actualTotal),
                      icon: Icons.receipt_long_outlined,
                      color: AppColors.info,
                    ),
                    AppStatCard(
                      title: 'التكاليف المحملة',
                      value: ProjectCosts.formatMoney(overhead),
                      icon: Icons.apartment_outlined,
                      color: AppColors.warning,
                    ),
                    AppStatCard(
                      title: 'الإجمالي الشامل',
                      value: ProjectCosts.formatMoney(grandTotal),
                      icon: Icons.functions,
                      color: AppColors.primary,
                    ),
                    AppStatCard(
                      title: 'عدد بنود المشروع',
                      value: '$itemsCount',
                      icon: Icons.list_alt_outlined,
                      color: AppColors.success,
                    ),
                    AppStatCard(
                      title: 'الضريبة (%)',
                      value: taxRate > 0 ? ProjectCosts.toEditText(taxRate) : '—',
                      icon: Icons.percent_outlined,
                      color: AppColors.textSecondary,
                    ),
                  ],
                ),
                if (!active) ...<Widget>[
                  AppSpacing.verticalMd,
                  AppCard(
                    color: AppColors.warning.withValues(alpha: 0.08),
                    child: const Text(
                      'المشروع غير نشط؛ تبقى تكاليفه محفوظة ومستقلة عن بقية المشاريع.',
                      style: AppTextStyles.bodySecondary,
                    ),
                  ),
                ],
                AppSpacing.verticalLg,
                AppSectionTitle(
                  title: 'إدارة تكاليف هذا المشروع',
                  subtitle: 'كل مدخل مقيَّد بهذا المشروع فقط',
                  icon: Icons.tune_outlined,
                ),
                AppResponsiveGrid(
                  minItemWidth: 280,
                  spacing: 12,
                  children: <Widget>[
                    AppManagementCard(
                      title: 'بنود المشروع وأسعارها',
                      subtitle:
                          'اختر بندًا من بنود هذا المشروع لإدخال أسطر تكاليفه '
                          'أو تعديل أسعارها.',
                      icon: Icons.price_change_outlined,
                      color: AppColors.qualityCostManager,
                      onTap: () => _push(
                        ItemPricesPage(
                          projectIds: _projectScope,
                          access: _access,
                        ),
                      ),
                    ),
                    AppManagementCard(
                      title: 'تحديث الأسعار من جدول',
                      subtitle:
                          'الصق جدول الأسعار لتطبيقه على بنود هذا المشروع وحده.',
                      icon: Icons.table_chart_outlined,
                      color: AppColors.info,
                      onTap: () => _push(
                        ProjectPricesPage(
                          projectIds: _projectScope,
                          access: _access,
                        ),
                      ),
                    ),
                    AppManagementCard(
                      title: 'التكاليف المحملة على المشروع',
                      subtitle:
                          'إيجارات وحراسة وفحوصات ورسوم تخص هذا المشروع فقط.',
                      icon: Icons.account_balance_wallet_outlined,
                      color: AppColors.warning,
                      onTap: () => _push(
                        ProjectOverheadCostsPage(
                          projectIds: _projectScope,
                          fixedProjectId: _projectId,
                          access: _access,
                        ),
                      ),
                    ),
                    AppManagementCard(
                      title: 'الموازنة التخطيطية',
                      subtitle: 'موازنة هذا المشروع ومقارنتها بتكاليفه.',
                      icon: Icons.pie_chart_outline,
                      color: AppColors.success,
                      onTap: () => _push(
                        ProjectPlanningBudgetPage(
                          projectIds: _projectScope,
                          fixedProjectId: _projectId,
                          access: _access,
                        ),
                      ),
                    ),
                    AppManagementCard(
                      title: 'إعدادات الضريبة',
                      subtitle: 'نسبة الضريبة الافتراضية ونسب البنود لهذا المشروع.',
                      icon: Icons.percent_outlined,
                      color: AppColors.primary,
                      onTap: () => _push(
                        ProjectTaxSettingsPage(
                          projectIds: _projectScope,
                          access: _access,
                          fixedProjectId: _projectId,
                        ),
                      ),
                    ),
                  ],
                ),
                AppSpacing.verticalLg,
                AppSectionTitle(
                  title: 'بنود المشروع وتكاليفها',
                  subtitle:
                      'المخطط والفعلي لكل بند داخل هذا المشروع (اضغط البند لتعديل أسعاره)',
                  icon: Icons.list_alt_outlined,
                ),
                _buildItems(project),
                AppSpacing.verticalXl,
              ],
            );
          },
        ),
      ),
    );
  }

  int _int(dynamic value) {
    if (value is num) return value.toInt();
    return int.tryParse((value ?? '').toString().trim()) ?? 0;
  }

  Widget _buildItems(Map<String, dynamic> project) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _firestore
          .collection('items')
          .where('projectId', isEqualTo: _projectId)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return AppCard(
            child: Text(
              'تعذر تحميل بنود المشروع: ${snapshot.error}',
              style: AppTextStyles.bodySecondary,
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Padding(
            padding: EdgeInsets.all(20),
            child: Center(child: CircularProgressIndicator()),
          );
        }

        final docs = snapshot.data!.docs.toList()
          ..sort((a, b) => _text(a.data()['name']).compareTo(
                _text(b.data()['name']),
              ));

        if (docs.isEmpty) {
          return AppCard(
            child: AppEmpty(
              message:
                  'لا توجد بنود في هذا المشروع بعد. تُستورد بنود المشروع من '
                  'صفحة «إدارة المشاريع واستيراد إكسل».',
              icon: Icons.list_alt_outlined,
            ),
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: docs.map((doc) {
            final Map<String, dynamic> data = doc.data();
            final String name = _text(
              data['name'],
              fallback: _text(data['typeName'], fallback: 'بند'),
            );
            final String unit = _text(data['unit'], fallback: '—');
            final double contractQty =
                _money(data['contractQuantity']);
            final double executedQty = _money(data['executedQuantity']);
            final double planned = ProjectCosts.totalOf(data);
            final double actual = ProjectCosts.actualTotalOf(data);

            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppCard(
                onTap: () => _push(
                  ItemPriceEditorPage(
                    itemId: doc.id,
                    projectId: _projectId,
                    itemName: name,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: AppColors.qualityCostManager
                                .withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.list_alt_outlined,
                            color: AppColors.qualityCostManager,
                          ),
                        ),
                        AppSpacing.horizontalSm,
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(name, style: AppTextStyles.cardTitle),
                              const SizedBox(height: 4),
                              Text(
                                'الوحدة: $unit  |  الكمية التعاقدية: '
                                '${ProjectCosts.toEditText(contractQty)}  |  '
                                'المنفذة: ${ProjectCosts.toEditText(executedQty)}',
                                style: AppTextStyles.bodySecondary,
                              ),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.chevron_left,
                          color: AppColors.textLight,
                        ),
                      ],
                    ),
                    const Divider(height: 20),
                    Wrap(
                      spacing: 18,
                      runSpacing: 6,
                      children: <Widget>[
                        Text(
                          'التكلفة المخططة: ${ProjectCosts.formatMoney(planned)}',
                          style: AppTextStyles.small,
                        ),
                        Text(
                          'التكلفة الفعلية: ${ProjectCosts.formatMoney(actual)}',
                          style: AppTextStyles.small,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }).toList(growable: false),
        );
      },
    );
  }
}
