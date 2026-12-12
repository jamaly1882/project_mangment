import 'dart:convert';

import 'package:azal/features/admin/management_report_preview_page.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('يبني تقرير الإدارة بغلاف وجدول متعدد الصفحات', () async {
    final bytes = await buildManagementReportPdf(
      title: 'تقرير إنجاز المشروع',
      projectName: 'مشروع تجريبي',
      period: 'هذا الشهر',
      generatedAt: DateTime(2026, 12, 12),
      sections: [
        ManagementReportSection(
          title: 'كميات الأعمال',
          headers: const ['البند', 'الوحدة', 'التعاقدي', 'منفذ الفترة', 'التراكمي', 'الإنجاز %'],
          rows: List.generate(100, (index) => ['بند $index', 'م³', '100', '5', '25', '25']),
        ),
      ],
      notes: 'لا تجمع الوحدات المختلفة.',
    );
    expect(ascii.decode(bytes.take(5).toList()), '%PDF-');
    expect(bytes.length, greaterThan(1000));
  });

  test('يبني تقريراً للفترة الخالية من البيانات', () async {
    final bytes = await buildManagementReportPdf(
      title: 'تقرير صرف المشروع', projectName: 'مشروع', period: 'اليوم',
      generatedAt: DateTime(2026, 12, 12),
      sections: const [ManagementReportSection(title: 'الحركة', headers: ['البيان', 'المبلغ'], rows: [])],
    );
    expect(ascii.decode(bytes.take(5).toList()), '%PDF-');
  });
}
