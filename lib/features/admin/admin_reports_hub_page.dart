import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/widgets/app_widgets.dart';
import 'admin_project_report_picker_page.dart';

// =============================================================
// «التقارير» — لوحة المشرف الرئيسي
// =============================================================
// تعرض أيقونتين فقط بعد الضغط على أيقونة «التقارير»:
//
//   1) التقرير اليومي   → اختيار المشروع + التاريخ، ثم «كم صرف» و«كم أنجز».
//   2) التقرير التراكمي → اختيار المشروع، ثم «كم صرف» و«كم أنجز» لكل الفترات.
//
// بقية أيقونات القسم (الإشكاليات، طلبات الاحتياج، الصور) تبقى في اللوحة.
// =============================================================

class AdminReportsHubPage extends StatelessWidget {
  const AdminReportsHubPage({super.key});

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: 'التقارير',
      showBackButton: true,
      child: AppPage(
        maxWidth: 980,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const AppPageHeader(
              title: 'التقارير',
              subtitle:
                  'اختر نوع التقرير: يومي بتاريخ محدد، أو تراكمي لكل '
                  'الفترات. في كليهما تظهر المشاريع، ويُفتح للمشروع المختار '
                  'تقرير «كم صرف» وتقرير «كم أنجز» بنموذج التقرير اليومي، '
                  'مع معاينة وطباعة PDF.',
              icon: Icons.assessment_outlined,
            ),
            AppSpacing.verticalLg,
            AppResponsiveGrid(
              minItemWidth: 280,
              spacing: 12,
              children: <Widget>[
                _HubCard(
                  title: 'التقرير اليومي',
                  subtitle:
                      'اختر المشروع وتاريخ التقرير، ثم «كم صرف المشروع» أو '
                      '«كم أنجز المشروع» لليوم المحدد، بنموذج التقرير '
                      'اليومي مع معاينة وطباعة PDF.',
                  icon: Icons.today_outlined,
                  color: AppColors.primary,
                  badge: 'بتاريخ محدد',
                  onTap: () => Navigator.push<void>(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => const AdminProjectReportPickerPage(
                        scope: AdminProjectReportScope.daily,
                      ),
                    ),
                  ),
                ),
                _HubCard(
                  title: 'التقرير التراكمي',
                  subtitle:
                      'اختر المشروع، ثم «كم صرف» أو «كم أنجز» لإجمالي كل '
                      'الفترات: حركة الصرف والتراكمي والمخطط، ونسب الإنجاز '
                      'التراكمية للبنود.',
                  icon: Icons.stacked_line_chart_outlined,
                  color: AppColors.accent,
                  badge: 'كل الفترات',
                  onTap: () => Navigator.push<void>(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => const AdminProjectReportPickerPage(
                        scope: AdminProjectReportScope.cumulative,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// بطاقة اختيار تقرير في صفحة «التقارير».
class _HubCard extends StatelessWidget {
  const _HubCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.badge,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final String badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => AppCard(
        onTap: onTap,
        padding: const EdgeInsets.all(18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 62,
              height: 62,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Icon(icon, size: 32, color: color),
            ),
            AppSpacing.verticalMd,
            Text(
              title,
              textAlign: TextAlign.center,
              style: AppTextStyles.cardTitle,
            ),
            AppSpacing.verticalXs,
            AppStatusBadge(text: badge, color: color),
            AppSpacing.verticalSm,
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: AppTextStyles.bodySecondary,
            ),
            AppSpacing.verticalMd,
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: onTap,
                icon: const Icon(Icons.arrow_back_outlined, size: 18),
                label: const Text('فتح'),
              ),
            ),
          ],
        ),
      );
}
