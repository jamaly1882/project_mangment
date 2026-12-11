import 'package:azal/features/assignment/daily_report_draft.dart';
import 'package:azal/features/assignment/daily_report_preview_page.dart';
import 'package:flutter_test/flutter_test.dart';

/// اختبارات حسابات «نموذج التقرير اليومي» التي تُبنى لحظيًا من بيانات
/// المشروع (بلا Firestore): الإجماليات ونسب الإنجاز وترتيب الأعمدة.
void main() {
  DailyReportDraft buildDraft({
    Map<String, dynamic> supervisorCostSnapshot = const <String, dynamic>{},
  }) => DailyReportDraft(
        projectId: 'p1',
        projectName: 'مشروع تجريبي',
        district: 'السبعين',
        governorate: 'أمانة العاصمة',
        contractValue: 1000,
        contractDuration: 365,
        reportNumber: 3,
        date: DateTime(2026, 12, 11),
        engineerName: 'م/ أحمد',
        sectorOfficer: 'م/ يوسف',
        notes: 'لا ملاحظات',
        workDescription: '',
        boqRows: const <DailyReportBoqRow>[
          DailyReportBoqRow(
            number: 1,
            itemId: 'item-1',
            description: 'حفر',
            unit: 'م3',
            unitPrice: 10,
            contractQuantity: 100,
            previousQuantity: 20,
            currentQuantity: 5,
            notes: '',
          ),
          DailyReportBoqRow(
            number: 2,
            description: 'أساس',
            unit: 'م3',
            unitPrice: 20,
            contractQuantity: 50,
            previousQuantity: 10,
            currentQuantity: 0,
            notes: '',
          ),
        ],
        workers: const <DailyReportWorker>[
          DailyReportWorker(
              name: 'عامل 1', profession: 'سائق', equipment: 'EQ-1', hours: '8'),
          DailyReportWorker(
              name: 'عامل 2', profession: 'مشرف موقع', equipment: '—', hours: '9'),
          DailyReportWorker(
              name: 'عامل 3', profession: 'مهندس مساح', equipment: '—', hours: '8'),
        ],
        equipment: const <DailyReportEquipment>[
          DailyReportEquipment(
            code: 'EQ-1',
            name: 'حفار',
            detail: '—',
            hours: '6',
            currentDiesel: 40,
            cumulativeDiesel: 400,
            status: 'تعمل',
          ),
        ],
        materials: const <DailyReportMaterial>[],
        fuel: const <DailyReportFuel>[
          DailyReportFuel(equipment: 'EQ-1', previous: 360, current: 40),
        ],
        photoUrls: const <String>[],
        supervisorCostSnapshot: supervisorCostSnapshot,
      );

  test('صف البند يحسب التراكمي والقيم ونسبة الإنجاز', () {
    const row = DailyReportBoqRow(
      number: 1,
      description: 'حفر',
      unit: 'م3',
      unitPrice: 10,
      contractQuantity: 100,
      previousQuantity: 20,
      currentQuantity: 5,
      notes: '',
    );
    expect(row.totalQuantity, 25);
    expect(row.currentValue, 50);
    expect(row.totalValue, 250);
    expect(row.achievement, closeTo(0.25, 0.0001));
  });

  test('إجماليات المشروع ونسب الإنجاز بالقيمة وبالكمية', () {
    final draft = buildDraft();
    // القيمة التراكمية: 250 + 200 = 450، واليومية: 50.
    expect(draft.totalValue, 450);
    expect(draft.todayValue, 50);
    expect(draft.totalQuantity, 35);
    expect(draft.contractQuantity, 150);
    expect(draft.achievementByValue, closeTo(0.45, 0.0001));
    expect(draft.todayAchievementByValue, closeTo(0.05, 0.0001));
    expect(draft.achievementByQuantity, closeTo(35 / 150, 0.0001));
  });

  test('إحصاءات العمالة والمعدات', () {
    final draft = buildDraft();
    expect(draft.laborCount, 3);
    expect(draft.driversCount, 1);
    expect(draft.supervisorsCount, 1);
    expect(draft.surveyorsCount, 1);
    expect(draft.activeEquipmentCount, 1);
  });

  test('تاريخ التقرير والهجري واليوم', () {
    final draft = buildDraft();
    expect(draft.dateText, '2026/12/11');
    expect(draft.weekday, isNotEmpty);
    expect(draft.hijriText, isNotEmpty);
  });

  test('المحروقات: التراكمي = السابق + الحالي', () {
    const row = DailyReportFuel(equipment: 'EQ-1', previous: 360, current: 40);
    expect(row.cumulative, 400);
  });

  test('المعاينة تعرض التكاليف الفعلية التي سجلها المشرف', () {
    final draft = buildDraft(
      supervisorCostSnapshot: <String, dynamic>{
        'supervisorCostItems': <Map<String, dynamic>>[
          <String, dynamic>{
            'itemId': 'item-1',
            'itemName': 'أعمال الحفر',
            'actualTotal': 1250,
            'lines': <Map<String, dynamic>>[
              <String, dynamic>{
                'category': 'تكلفة مواد',
                'description': 'ديزل',
                'unit': 'لتر',
                'quantityDescription': '25 لتر',
                'cost': 1250,
              },
            ],
          },
        ],
        'supervisorActualCostItems': <Map<String, dynamic>>[
          <String, dynamic>{
            'itemId': 'item-1',
            'itemName': 'أعمال الحفر',
            'actualTotal': 1800,
            'lines': <Map<String, dynamic>>[
              <String, dynamic>{
                'category': 'تكلفة مواد',
                'description': 'أسفلت',
                'cost': 1800,
              },
            ],
          },
        ],
        'supervisorCostChanges': <Map<String, dynamic>>[
          <String, dynamic>{
            'itemId': 'item-1',
            'itemName': 'أعمال الحفر',
            'amount': 1250,
          },
        ],
        'supervisorCostSummary': <String, dynamic>{
          'dailyChange': 1250,
          'actualTotal': 1800,
          'dailyRecordedCount': 1,
          'lineCount': 1,
        },
      },
    );

    final template = DailyReportPreviewPage.toTemplateData(draft);
    expect(template.hasSupervisorCostSnapshot, isTrue);
    expect(template.supervisorCostSummary.actualTotal, 1800);
    expect(template.boqRows.first.itemId, 'item-1');
    expect(template.dailySupervisorCostForItem('item-1'), 1250);
    expect(template.supervisorActualCostForItem('item-1'), 1800);
    expect(template.supervisorCostItems.single.itemName, 'أعمال الحفر');
    expect(template.supervisorCostItems.single.lines.single.description, 'ديزل');
    expect(template.supervisorCostChanges.single.amount, 1250);
  });

  test('مشروع بلا قيمة عقد لا يُنتج نسبة إنجاز لا نهائية', () {
    final draft = DailyReportDraft(
      projectId: 'p2',
      projectName: 'بلا عقد',
      district: '',
      governorate: 'صنعاء',
      contractValue: 0,
      contractDuration: 0,
      reportNumber: 1,
      date: DateTime(2026, 12, 11),
      engineerName: '—',
      sectorOfficer: '—',
      notes: '',
      workDescription: '',
      boqRows: const <DailyReportBoqRow>[
        DailyReportBoqRow(
          number: 1,
          description: 'بند',
          unit: 'م3',
          unitPrice: 10,
          contractQuantity: 0,
          previousQuantity: 0,
          currentQuantity: 0,
          notes: '',
        ),
      ],
      workers: const <DailyReportWorker>[],
      equipment: const <DailyReportEquipment>[],
      materials: const <DailyReportMaterial>[],
      fuel: const <DailyReportFuel>[],
      photoUrls: const <String>[],
    );
    expect(draft.achievementByValue, 0);
    expect(draft.achievementByQuantity, 0);
    expect(draft.todayAchievementByValue, 0);
  });
}
