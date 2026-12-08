import 'package:azal/features/admin/daily_reports_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('التقرير اليومي يحتفظ بنموذج الموقع وخيارات الصرف والإنجاز',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: DailyReportsPage()));
    expect(find.text('إنشاء تقرير الموقع اليومي'), findsOneWidget);
    expect(find.text('إخراج التقارير المحفوظة'), findsOneWidget);
    expect(find.text('كم صرف المشروع'), findsOneWidget);
    expect(find.text('كم أنجز المشروع'), findsOneWidget);
  });

  testWidgets('التقرير التراكمي يعرض خيارات الصرف والإنجاز دون نموذج يومي',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: DailyReportsPage(cumulative: true)),
    );
    expect(find.text('التقرير التراكمي'), findsWidgets);
    expect(find.text('إنشاء تقرير الموقع اليومي'), findsNothing);
    expect(find.text('إخراج التقارير المحفوظة'), findsNothing);
    expect(find.text('كم صرف المشروع'), findsOneWidget);
    expect(find.text('كم أنجز المشروع'), findsOneWidget);
  });
}
