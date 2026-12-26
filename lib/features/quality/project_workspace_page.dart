import 'package:flutter/material.dart';

import '../../core/services/project_access.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/widgets/app_widgets.dart';
import '../project_manager/items_page.dart';
import 'contract_duration_picker_page.dart';
import 'item_prices_page.dart';
import 'project_costs_page.dart';
import 'project_overhead_costs_page.dart';
import 'project_prices_page.dart';
import 'project_tax_settings_page.dart';

// =============================================================
// مساحة عمل مشروع واحد — مدير التكلفة والإنتاج
// =============================================================
// تُفتح بعد اختيار المشروع من أيقونة «المشاريع» في لوحة مدير
// التكلفة والإنتاج، وتضم أربع أيقونات لكل مشروع على حدة:
//   • استيراد التكاليف للمشروع (تحديث جماعي أو إدخال بند واحد).
//   • بنود المشروع: تظهر الوحدة والكمية للقراءة فقط، ويُدخل فقط
//     الفترة الزمنية للبند (بلا تحديد معدات).
//   • احتساب الضريبة لكل بند.
//   • تكاليف محملة على المشروع.
// إضافة إلى زر ثانوي لجدول تكاليف المشروع وموازنته التخطيطية.
// =============================================================

class ProjectWorkspacePage extends StatelessWidget {
  final String projectId;
  final String projectName;
  final ProjectAccess access;

  const ProjectWorkspacePage({
    super.key,
    required this.projectId,
    required this.projectName,
    required this.access,
  });

  void _push(BuildContext context, Widget page) {
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));
  }

  /// استيراد التكاليف: تحديث جماعي لكل البنود، أو إدخال تكاليف بند محدد.
  Future<void> _showImportOptions(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('استيراد التكاليف للمشروع'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ListTile(
                leading: const Icon(Icons.price_change_outlined),
                title: const Text('استيراد وتحديث أسعار كل البنود'),
                subtitle: const Text(
                  'الصق جدول الأسعار مرة واحدة ليُحدَّث كل بند في المشروع '
                  'في أقسامه الستة.',
                ),
                onTap: () {
                  Navigator.pop(dialogContext);
                  _push(
                    context,
                    ProjectPricesPage(
                      projectIds: <String>[projectId],
                      access: access,
                    ),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.playlist_add_outlined),
                title: const Text('إدخال تكاليف جديدة لبند محدد'),
                subtitle: const Text(
                  'اختر البند ثم أضف أسطر تكاليف جديدة بأسعارها '
                  '(مواد، مواد غير أولية، معدات، عمالة، سائقون ومشرفون، '
                  'مصروفات أخرى).',
                ),
                onTap: () {
                  Navigator.pop(dialogContext);
                  _push(
                    context,
                    ItemPricesPage(
                      projectIds: <String>[projectId],
                      access: access,
                    ),
                  );
                },
              ),
            ],
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTile({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,

    /// زر/أيقونة إضافية أسفل وصف البطاقة (مثل «إضافة المدة الزمنية»).
    Widget? footer,
  }) {
    return AppCard(
      padding: EdgeInsets.zero,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: color),
            ),
            AppSpacing.horizontalMd,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppTextStyles.cardTitle),
                  AppSpacing.verticalXs,
                  Text(subtitle, style: AppTextStyles.bodySecondary),
                  if (footer != null) ...[
                    AppSpacing.verticalSm,
                    footer,
                  ],
                ],
              ),
            ),
            const Icon(
              Icons.arrow_forward_ios,
              size: 16,
              color: AppColors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: 'المشروع',
      showBackButton: true,
      child: AppPage(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            AppPageHeader(
              title: projectName.trim().isEmpty ? 'المشروع' : projectName,
              subtitle:
                  'اختر الإجراء المطلوب لهذا المشروع وحده — تعديل مشروع لا يمس غيره.',
              icon: Icons.business_outlined,
            ),
            AppSpacing.verticalMd,

            // استيراد التكاليف للمشروع (جماعي أو بند محدد).
            _buildTile(
              icon: Icons.price_change_outlined,
              color: AppColors.info,
              title: 'استيراد التكاليف للمشروع',
              subtitle:
                  'استورد جدول أسعار كل البنود مرة واحدة، أو أدخل تكاليف '
                  'جديدة لبند محدد.',
              onTap: () => _showImportOptions(context),
            ),
            AppSpacing.verticalSm,

            // بنود المشروع: الوحدة والكمية للقراءة فقط وإدخال الفترة الزمنية فقط.
            _buildTile(
              icon: Icons.timelapse_outlined,
              color: AppColors.qualityCostManager,
              title: 'بنود المشروع',
              subtitle:
                  'تظهر الوحدة والكمية تلقائيًا للقراءة فقط — اضغط أيقونة '
                  '«إضافة المدة الزمنية» واختر البند ثم أدخل عدد الأيام.',
              onTap: () => _push(
                context,
                ItemsPage(
                  projectId: projectId,
                  projectName: projectName,
                  contractDurationOnly: true,
                ),
              ),
              // أيقونة/زر «إضافة المدة الزمنية» ظاهر في بطاقة البنود نفسها:
              // يفتح صفحة المدة الزمنية لاختيار البند ثم إدخال عدد الأيام.
              footer: AppOutlinedButton(
                text: 'إضافة المدة الزمنية',
                icon: Icons.more_time,
                expanded: true,
                onPressed: () => _push(
                  context,
                  ContractDurationPickerPage(
                    projectId: projectId,
                    projectName: projectName,
                  ),
                ),
              ),
            ),
            AppSpacing.verticalSm,

            // التكاليف المحملة على هذا المشروع وحده.
            _buildTile(
              icon: Icons.account_balance_wallet_outlined,
              color: AppColors.success,
              title: 'تكاليف محملة على المشروع',
              subtitle:
                  'المصروفات المحملة على هذا المشروع وحده (غير المرتبطة ببند).',
              onTap: () => _push(
                context,
                ProjectOverheadCostsPage(
                  projectIds: <String>[projectId],
                  fixedProjectId: projectId,
                  access: access,
                ),
              ),
            ),
            AppSpacing.verticalSm,

            // احتساب الضريبة لكل بند في هذا المشروع.
            _buildTile(
              icon: Icons.percent_outlined,
              color: AppColors.primary,
              title: 'احتساب الضريبة لكل بند',
              subtitle:
                  'نسبة الضريبة (%) لكل بند في هذا المشروع ونسبة المشروع الافتراضية.',
              onTap: () => _push(
                context,
                ProjectTaxSettingsPage(
                  projectIds: <String>[projectId],
                  access: access,
                  fixedProjectId: projectId,
                ),
              ),
            ),
            AppSpacing.verticalMd,

            // جدول تكاليف المشروع وموازنته التخطيطية (مرجع شامل).
            AppOutlinedButton(
              label: 'جدول تكاليف المشروع والموازنة التخطيطية',
              icon: Icons.pie_chart_outline,
              expanded: true,
              onPressed: () => _push(
                context,
                ProjectCostsPage(
                  projectId: projectId,
                  projectName: projectName,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
