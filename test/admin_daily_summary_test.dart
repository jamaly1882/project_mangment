import 'dart:convert';

import 'package:azal/core/utils/admin_daily_summary.dart';
import 'package:azal/features/admin/admin_totals_report_pdf.dart';
import 'package:flutter_test/flutter_test.dart';

/// اختبارات تقرير «كم صرف وكم أنجز» للمشرف الرئيسي.
///
/// الحساب كله في [AdminDailySummaryBuilder] من خرائط البيانات، فلا حاجة
/// إلى Firestore في هذه الاختبارات.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final DateTime date = DateTime(2026, 12, 12);

  AdminDailySummary buildSummary() => AdminDailySummaryBuilder.build(
        date: date,
        generatedAt: DateTime(2026, 12, 12, 9, 30),
        governorate: 'أمانة العاصمة',
        projectDocs: <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'p1',
            'code': 'A-1',
            'name': 'تأهيل الجزيرة الوسطية',
            'contractValue': 1000,
            'governorateName': 'أمانة العاصمة',
          },
          <String, dynamic>{
            'id': 'p2',
            'code': 'B-2',
            'name': 'صيانة طريق',
            'contractValue': 0,
          },
        ],
        itemDocs: <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'i1',
            'projectId': 'p1',
            'itemDefinitionName': 'حفر',
            'unit': 'م3',
            'unitPrice': 10,
            'contractQuantity': 100,
            'executedQuantity': 30,
            'rawMaterialsActualCost': 400,
            'rawMaterialsCost': 500,
            'laborActualCost': 100,
            'laborCost': 200,
          },
          <String, dynamic>{
            'id': 'i2',
            'projectId': 'p2',
            'typeName': 'ردم',
            'unit': 'م3',
            'unitPrice': 5,
            'contractQuantity': 50,
            'executedQuantity': 50,
            'otherExpensesActualCost': 60,
          },
        ],
        executions: <Map<String, dynamic>>[
          // سابق: 20 + 10 = 30 مخزنة، وحالي: 5 اليوم.
          <String, dynamic>{
            'itemId': 'i1',
            'projectId': 'p1',
            'executedQuantity': 20,
            'createdAt': DateTime(2026, 12, 10),
          },
          <String, dynamic>{
            'itemId': 'i1',
            'projectId': 'p1',
            'executedQuantity': 10,
            'createdAt': DateTime(2026, 12, 11),
          },
          <String, dynamic>{
            'itemId': 'i1',
            'projectId': 'p1',
            'executedQuantity': 5,
            'createdAt': DateTime(2026, 12, 12, 8),
          },
        ],
        costChanges: <Map<String, dynamic>>[
          <String, dynamic>{
            'projectId': 'p1',
            'itemId': 'i1',
            'kind': 'supervisor',
            'amount': 75,
            'createdAt': DateTime(2026, 12, 12, 9),
          },
          <String, dynamic>{
            'projectId': 'p1',
            'itemId': 'i1',
            'kind': 'price',
            'amount': 999,
            'createdAt': DateTime(2026, 12, 12, 9),
          },
          <String, dynamic>{
            'projectId': 'p1',
            'itemId': 'i1',
            'kind': 'supervisor',
            'amount': 50,
            'createdAt': DateTime(2026, 12, 11),
          },
        ],
        vouchers: <Map<String, dynamic>>[
          <String, dynamic>{
            'projectId': 'p1',
            'kind': 'payment',
            'amount': 200,
            'date': DateTime(2026, 12, 12, 10),
          },
          <String, dynamic>{
            'projectId': 'p1',
            'kind': 'payment',
            'amount': 300,
            'date': DateTime(2026, 12, 1),
          },
          <String, dynamic>{
            'projectId': 'p1',
            'kind': 'receipt',
            'amount': 999,
            'date': DateTime(2026, 12, 12),
          },
        ],
        dieselLogs: <Map<String, dynamic>>[
          <String, dynamic>{
            'projectId': 'p1',
            'totalCost': 40,
            'date': DateTime(2026, 12, 12),
          },
        ],
        maintenanceLogs: <Map<String, dynamic>>[
          <String, dynamic>{
            'projectId': 'p1',
            'cost': 10,
            'date': DateTime(2026, 12, 12),
          },
        ],
        siteReports: <Map<String, dynamic>>[
          <String, dynamic>{
            'projectId': 'p1',
            'projectName': 'تأهيل الجزيرة الوسطية',
            'reportDate': DateTime(2026, 12, 12),
            'notes': 'تم صب الخرسانة',
            'workers': <Map<String, dynamic>>[
              <String, dynamic>{'name': 'علي', 'detail': 'سائق', 'amount': '8'},
              <String, dynamic>{'name': 'محمد', 'detail': 'مشرف موقع', 'amount': '9'},
            ],
            'equipment': <Map<String, dynamic>>[
              <String, dynamic>{'name': 'حفار', 'detail': '—', 'amount': '6'},
            ],
            'fuel': <Map<String, dynamic>>[
              <String, dynamic>{'name': 'حفار', 'previous': 100, 'current': 40},
            ],
            'materials': <Map<String, dynamic>>[
              <String, dynamic>{
                'name': 'أسمنت',
                'detail': 'كيس',
                'supplied': 50,
                'amount': 10,
                'remaining': 40,
              },
            ],
            'workDescription': 'أعمال حفر وردم',
          },
          <String, dynamic>{
            'projectId': 'p1',
            'projectName': 'تأهيل الجزيرة الوسطية',
            'reportDate': DateTime(2026, 12, 11),
            'workers': <Map<String, dynamic>>[
              <String, dynamic>{'name': 'خالد', 'detail': 'عامل', 'amount': '8'},
            ],
          },
        ],
      );

  test('ملخص الصرف: اليوم من حركة المشرف والتراكمي من فعلي البنود', () {
    final summary = buildSummary();

    // حركة اليوم 75 فقط؛ 50 قبل اليوم و999 أثر أسعار لا تُحسب.
    expect(summary.dailySpend, 75);
    expect(summary.itemsActualTotal, 460 + 60);
    expect(summary.plannedTotal, 500 + 200);
    expect(summary.projects.length, 2);
    // قيمة المنفذ اليوم: 5 وحدات × 10.
    expect(summary.dailyValueTotal, 50);
    expect(summary.executedValueTotal, 35 * 10 + 50 * 5);
    expect(summary.spendAgainstPlanned, closeTo(520 / 700, 1e-9));
    // أثر تعديل الأسعار يظهر منفصلًا ولا يدخل في حركة الصرف.
    expect(summary.priceChange, 999);
  });

  test('ملخص الصرف: مصادر الصرف المستقلة لا تُجمع مع تكاليف البنود', () {
    final summary = buildSummary();
    final diesel = summary.sources.firstWhere((s) => s.label.contains('الديزل'));
    expect(diesel.dailyAmount, 50);
    expect(diesel.cumulativeAmount, 50);
    final vouchers = summary.sources.firstWhere((s) => s.label.contains('سندات'));
    expect(vouchers.dailyAmount, 200);
    expect(vouchers.cumulativeAmount, 500);
  });

  test('ملخص الإنجاز: سابق/حالي/تراكمي ونسبة البند', () {
    final summary = buildSummary();
    final rows = summary.allItems;
    final first = rows.firstWhere((row) => row.itemId == 'i1');
    expect(first.previousQuantity, 30);
    expect(first.currentQuantity, 5);
    expect(first.totalQuantity, 35);
    expect(first.achievement, closeTo(0.35, 1e-9));
    expect(first.unitPrice, 10);

    // بند بلا حركات تنفيذ مسجلة: الكمية المخزنة تُحسب سابقًا.
    final second = rows.firstWhere((row) => row.itemId == 'i2');
    expect(second.previousQuantity, 50);
    expect(second.currentQuantity, 0);
    expect(second.achievement, 1);

    expect(summary.totalItems, 2);
    expect(summary.completedItems, 1);
    expect(summary.achievementByUnit['م3'], closeTo(85 / 150, 1e-9));
    expect(summary.achievementByQuantity, closeTo(85 / 150, 1e-9));
  });

  test('الكوادر والمواد والمحروقات من تقارير اليوم فقط', () {
    final summary = buildSummary();
    expect(summary.laborCount, 2); // خالد من تقرير الأمس لا يُحسب
    expect(summary.driversCount, 1);
    expect(summary.supervisorsCount, 1);
    expect(summary.activeEquipmentCount, 1);
    expect(summary.fuel.single.label, 'حفار');
    expect(summary.materials.single.label, 'أسمنت');
    expect(summary.reportCount, 1);
    expect(summary.earlierReportCount, 1);
    expect(summary.notes, contains('صب الخرسانة'));
    expect(summary.dailyWorkRows.map((row) => row.description),
        anyElement(contains('حفر')));
  });

  test('تصفية بمشروع واحد تعيد الحساب على بياناته فقط', () {
    final summary = AdminDailySummaryBuilder.build(
      date: date,
      generatedAt: DateTime(2026, 12, 12),
      projectDocs: <Map<String, dynamic>>[
        <String, dynamic>{'id': 'p1', 'name': 'أ', 'contractValue': 100},
        <String, dynamic>{'id': 'p2', 'name': 'ب', 'contractValue': 100},
      ],
      itemDocs: <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'i1',
          'projectId': 'p1',
          'unitPrice': 1,
          'contractQuantity': 10,
          'executedQuantity': 10,
        },
        <String, dynamic>{
          'id': 'i2',
          'projectId': 'p2',
          'unitPrice': 1,
          'contractQuantity': 10,
          'executedQuantity': 5,
        },
      ],
      projectIds: <String>{'p1'},
    );
    expect(summary.projects.single.projectId, 'p1');
    expect(summary.totalItems, 1);
    expect(summary.achievementByQuantity, 1);
  });

  test('تاريخ التقرير والموافق والعدد', () {
    final summary = buildSummary();
    expect(summary.dateText, '2026/12/12');
    expect(summary.weekday, isNotEmpty);
    expect(summary.hijriText, isNotEmpty);
    // تقرير واحد اليوم + تقرير واحد قبله = العدد 2.
    expect(summary.reportNumber, 2);
  });

  test('«العدد» يتبع رقم التقرير المحفوظ في اليوم إن وُجد', () {
    final summary = AdminDailySummaryBuilder.build(
      date: date,
      generatedAt: date,
      projectDocs: <Map<String, dynamic>>[
        <String, dynamic>{'id': 'p1', 'name': 'أ'},
      ],
      itemDocs: const <Map<String, dynamic>>[],
      siteReports: <Map<String, dynamic>>[
        <String, dynamic>{
          'projectId': 'p1',
          'reportDate': date,
          'reportNumber': 9,
        },
      ],
    );
    expect(summary.reportCount, 1);
    expect(summary.dayReportNumber, 9);
    expect(summary.reportNumber, 9);
  });

  test('تقرير «كم صرف» المستقل يُصفّر بيانات الإنجاز', () {
    final spend = buildSummary().spendOnly();
    // يبقى الصرف…
    expect(spend.dailySpend, 75);
    expect(spend.priceChange, 999);
    expect(spend.categories, isNotEmpty);
    expect(spend.sources.length, 2);
    expect(spend.projects.length, 2);
    // …ويخلو من الإنجاز والكوادر والأعمال.
    expect(spend.laborCount, 0);
    expect(spend.driversCount, 0);
    expect(spend.activeEquipmentCount, 0);
    expect(spend.reportCount, 0);
    expect(spend.workers, isEmpty);
    expect(spend.equipment, isEmpty);
    expect(spend.fuel, isEmpty);
    expect(spend.materials, isEmpty);
    expect(spend.dailyWorkRows, isEmpty);
    expect(spend.notes, isEmpty);
    // البنود تبقى لأن جداول الصرف تُبنى منها.
    expect(spend.totalItems, 2);
  });

  test('تقرير «كم أنجز» المستقل يُصفّر بيانات الصرف', () {
    final progress = buildSummary().progressOnly();
    // يبقى الإنجاز…
    expect(progress.totalItems, 2);
    expect(progress.laborCount, 2);
    expect(progress.reportCount, 1);
    expect(progress.fuel, isNotEmpty);
    expect(progress.dailyWorkRows, isNotEmpty);
    expect(progress.notes, contains('صب الخرسانة'));
    // …ويخلو من جداول الصرف.
    expect(progress.categories, isEmpty);
    expect(progress.sources, isEmpty);
    expect(progress.priceChange, 0);
    // الكميات تبقى للتقرير لأن نسب الإنجاز منها.
    expect(progress.achievementByQuantity, closeTo(85 / 150, 1e-9));
  });

  test('كل تقرير مستقل له PDF صالح بعنوانه', () async {
    final base = buildSummary();
    final spendPdf = await buildAdminTotalsReportPdf(
      base.spendOnly(),
      kind: AdminTotalsReportKind.spend,
    );
    final progressPdf = await buildAdminTotalsReportPdf(
      base.progressOnly(),
      kind: AdminTotalsReportKind.progress,
    );
    expect(ascii.decode(spendPdf.take(5).toList()), '%PDF-');
    expect(ascii.decode(progressPdf.take(5).toList()), '%PDF-');
    expect(spendPdf.length, greaterThan(1000));
    expect(progressPdf.length, greaterThan(1000));
  });

  test('ينشئ PDF التقرير بنص عربي مضمّن', () async {
    final bytes = await buildAdminTotalsReportPdf(buildSummary());
    final pdf = String.fromCharCodes(bytes);
    expect(ascii.decode(bytes.take(5).toList()), '%PDF-');
    expect(pdf, contains('/FontFile2'));
    expect(pdf, contains('Amiri-Regular'));
  });
}
