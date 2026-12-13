import 'package:azal/features/admin/admin_project_report_picker_page.dart';
import 'package:azal/features/admin/admin_reports_hub_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// اختبارات تنظيم شاشة «التقارير» في لوحة المشرف الرئيسي.
///
/// المسار المطلوب:
///   اللوحة → «التقارير» → «التقرير اليومي» أو «التقرير التراكمي»
///        → اختيار المشروع (+ التاريخ في اليومي)
///        → «كم صرف» و«كم أنجز».
void main() {
  testWidgets('صفحة التقارير تعرض التقرير اليومي والتراكمي فقط', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: AdminReportsHubPage()));
    await tester.pump();

    expect(find.text('التقرير اليومي'), findsOneWidget);
    expect(find.text('التقرير التراكمي'), findsOneWidget);

    // ليست فيها بطاقات التقارير الأخرى.
    expect(find.text('الإشكاليات'), findsNothing);
    expect(find.text('طلبات الاحتياج'), findsNothing);
    expect(find.text('صور المشاريع اليومية'), findsNothing);
  });

  testWidgets('التقرير اليومي يوضح اختيار المشروع والتاريخ', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: AdminProjectReportPickerPage(
          scope: AdminProjectReportScope.daily,
        ),
      ),
    );
    await tester.pump();

    // العنوان والوصف يذكران التاريخ.
    expect(find.text('التقارير اليومية'), findsWidgets);
    expect(find.textContaining('تاريخ التقرير'), findsWidgets);
  });

  testWidgets('التقرير التراكمي لا يعرض اختيار تاريخ', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: AdminProjectReportPickerPage(
          scope: AdminProjectReportScope.cumulative,
        ),
      ),
    );
    await tester.pump();

    expect(find.text('التقارير التراكمية'), findsWidgets);
    expect(find.text('تاريخ التقرير'), findsNothing);
  });

  test('نطاق التقرير يميّز اليومي عن التراكمي', () {
    expect(AdminProjectReportScope.daily, isNot(AdminProjectReportScope.cumulative));
    expect(AdminProjectReportScope.values.length, 2);
  });
}
