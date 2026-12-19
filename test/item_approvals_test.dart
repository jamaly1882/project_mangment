import 'package:flutter_test/flutter_test.dart';

import 'package:azal/core/services/item_approvals.dart';
import 'package:azal/core/services/need_requests_service.dart';
import 'package:azal/core/utils/cost_lines.dart';

// ============================================================
// قواعد الكميات الإضافية والزمن + استبعاد أسطر التكلفة
// ============================================================

void main() {
  group('ItemAllowance — الكمية القصوى', () {
    test('بدون موافقة: الحد هو الكمية التعاقدية', () {
      const allowance = ItemAllowance(
        contractQuantity: 1000,
        executedQuantity: 400,
        extraPercent: 0,
        extraApproved: false,
        contractStart: null,
        contractEnd: null,
        extensionDays: 0,
        extensionUntil: null,
      );

      expect(allowance.maxQuantity, 1000);
      expect(allowance.remaining, 600);
      expect(allowance.extraAllowance, 0);
      expect(allowance.isOverContract, isFalse);
    });

    test('بموافقة 20%: الحد 1200 والزيادة 200', () {
      const allowance = ItemAllowance(
        contractQuantity: 1000,
        executedQuantity: 1000,
        extraPercent: 20,
        extraApproved: true,
        contractStart: null,
        contractEnd: null,
        extensionDays: 0,
        extensionUntil: null,
      );

      expect(allowance.maxQuantity, 1200);
      expect(allowance.remaining, 200);
      expect(allowance.extraAllowance, 200);
    });

    test('النسبة لا تتجاوز 20% حتى لو حُفظت أكبر', () {
      const allowance = ItemAllowance(
        contractQuantity: 1000,
        executedQuantity: 0,
        extraPercent: 60,
        extraApproved: true,
        contractStart: null,
        contractEnd: null,
        extensionDays: 0,
        extensionUntil: null,
      );

      expect(allowance.maxQuantity, 1200);
    });

    test('الموافقة على 0% لا تمنح زيادة', () {
      const allowance = ItemAllowance(
        contractQuantity: 500,
        executedQuantity: 500,
        extraPercent: 0,
        extraApproved: true,
        contractStart: null,
        contractEnd: null,
        extensionDays: 0,
        extensionUntil: null,
      );

      expect(allowance.maxQuantity, 500);
      expect(allowance.isOverContract, isFalse);
    });

    test('قراءة الحقول من وثيقة البند', () {
      final allowance = ItemAllowance.fromData(<String, dynamic>{
        'contractQuantity': 200,
        'executedQuantity': 210,
        'extraQuantityApproved': true,
        'extraQuantityPercent': 20,
      });

      expect(allowance.maxQuantity, 240);
      expect(allowance.isOverContract, isTrue);
      expect(allowance.remaining, 30);
    });
  });

  group('ItemAllowance — الزمن', () {
    test('بلا تواريخ: لا انتهاء', () {
      final allowance = ItemAllowance.fromData(<String, dynamic>{
        'contractQuantity': 100,
      });

      expect(allowance.effectiveEnd, isNull);
      expect(allowance.isTimeExpired, isFalse);
    });

    test('نهاية في الماضي = منتهٍ، وفي المستقبل = ساري', () {
      final expired = ItemAllowance.fromData(<String, dynamic>{
        'contractQuantity': 100,
        'contractEndDate': DateTime.now().subtract(const Duration(days: 2)),
      });

      final running = ItemAllowance.fromData(<String, dynamic>{
        'contractQuantity': 100,
        'contractEndDate': DateTime.now().add(const Duration(days: 5)),
      });

      expect(expired.isTimeExpired, isTrue);
      expect(running.isTimeExpired, isFalse);
    });

    test('التمديد يمدّ النهاية المعتمدة', () {
      final base = DateTime.now().add(const Duration(days: 1));

      final allowance = ItemAllowance.fromData(<String, dynamic>{
        'contractQuantity': 100,
        'contractEndDate': base,
        'timeExtensionDays': 30,
      });

      expect(
        allowance.effectiveEnd!.difference(base).inDays,
        30,
      );
      expect(allowance.isTimeExpired, isFalse);
    });

    test('timeExtensionUntil يتقدّم على المدة المحسوبة', () {
      final until = DateTime.now().add(const Duration(days: 10));

      final allowance = ItemAllowance.fromData(<String, dynamic>{
        'contractQuantity': 100,
        'contractEndDate': DateTime.now().subtract(const Duration(days: 30)),
        'timeExtensionDays': 5,
        'timeExtensionUntil': until,
      });

      expect(allowance.effectiveEnd, until);
      expect(allowance.isTimeExpired, isFalse);
    });
  });

  group('استبعاد سطر التكلفة', () {
    test('السطر المستبعد تكلفته صفر ولا يُدقَّق', () {
      final schema = CostLineSchema.all[CostLineKind.rawMaterial]!;

      final line = <String, dynamic>{
        'materialName': 'حديد',
        'unit': 'طن',
        'unitPrice': 1000.0,
        'quantity': 5.0,
        CostLineSchema.excludedKey: true,
      };

      expect(schema.costOf(line), 0);
      expect(schema.validateLine(line, 0), isEmpty);
    });

    test('السطر غير المستبعد يُحسب طبيعيًا', () {
      final schema = CostLineSchema.all[CostLineKind.rawMaterial]!;

      final line = <String, dynamic>{
        'materialName': 'حديد',
        'unit': 'طن',
        'unitPrice': 1000.0,
        'quantity': 5.0,
      };

      expect(schema.costOf(line), 5000);
    });
  });

  group('نسبة الكمية الإضافية', () {
    test('الحد الأقصى 20%', () {
      expect(maxExtraQuantityPercent, 20);
    });
  });

  // ============================================================
  // قرار «الكمية الإضافية» قبل إدخال الكمية المنفذة
  // ============================================================
  group('ExtraQuantityPlan — قرار الكمية الإضافية', () {
    test('إدخال داخل الكمية التعاقدية: لا يحتاج طلبًا', () {
      final plan = ExtraQuantityPlan.of(
        contractQuantity: 700,
        executedQuantity: 100,
        enteredQuantity: 50,
      );

      expect(plan.totalAfter, 150);
      expect(plan.needsRequest, isFalse);
      expect(plan.exceedsCap, isFalse);
      expect(plan.excessQuantity, 0);
      expect(plan.requestedPercent, 0);
    });

    test('تراكم الكميات: 50 ثم 100 على عقد 700 = 150', () {
      final plan = ExtraQuantityPlan.of(
        contractQuantity: 700,
        executedQuantity: 50,
        enteredQuantity: 100,
      );

      expect(plan.totalAfter, 150);
      expect(plan.needsRequest, isFalse);
    });

    test('تجاوز التعاقدية: يُحسب الفائض والنسبة المطلوبة', () {
      final plan = ExtraQuantityPlan.of(
        contractQuantity: 700,
        executedQuantity: 650,
        enteredQuantity: 100,
      );

      expect(plan.totalAfter, 750);
      expect(plan.needsRequest, isTrue);
      expect(plan.exceedsCap, isFalse);
      expect(plan.excessQuantity, 50);
      expect(plan.requestedPercent, closeTo(7.1428, 0.001));
      expect(plan.requestedQuantity, closeTo(50, 0.001));
      expect(plan.requestedTotal, closeTo(750, 0.001));
      expect(plan.maxEnterableNow, 190);
    });

    test('تجاوز سقف 20%: النسبة تُقيَّد بالسقف ويُعلَم التجاوز', () {
      final plan = ExtraQuantityPlan.of(
        contractQuantity: 700,
        executedQuantity: 700,
        enteredQuantity: 200,
      );

      expect(plan.totalAfter, 900);
      expect(plan.maxAllowedQuantity, 840);
      expect(plan.needsRequest, isTrue);
      expect(plan.exceedsCap, isTrue);
      expect(plan.requestedPercent, maxExtraQuantityPercent);
      expect(plan.requestedQuantity, closeTo(140, 0.001));
      expect(plan.requestedTotal, closeTo(840, 0.001));
    });

    test('بعد موافقة 10%: الحد يرتفع إلى 110% من التعاقدية', () {
      final plan = ExtraQuantityPlan.of(
        contractQuantity: 1000,
        executedQuantity: 1090,
        enteredQuantity: 30,
        approvedPercent: 10,
        extraApproved: true,
      );

      expect(plan.allowedQuantity, 1100);
      expect(plan.totalAfter, 1120);
      expect(plan.needsRequest, isTrue);
      expect(plan.approvedPercent, 10);
      expect(plan.requestedPercent, closeTo(12, 0.001));
    });

    test('بعد موافقة 10%: إدخال داخل الحد المعتمد لا يحتاج طلبًا', () {
      final plan = ExtraQuantityPlan.of(
        contractQuantity: 1000,
        executedQuantity: 1050,
        enteredQuantity: 40,
        approvedPercent: 10,
        extraApproved: true,
      );

      expect(plan.totalAfter, 1090);
      expect(plan.allowedQuantity, 1100);
      expect(plan.needsRequest, isFalse);
      expect(plan.excessQuantity, 50);
    });

    test('بلا كمية تعاقدية: لا طلب ولا سقف', () {
      final plan = ExtraQuantityPlan.of(
        contractQuantity: 0,
        executedQuantity: 10,
        enteredQuantity: 5,
      );

      expect(plan.needsRequest, isFalse);
      expect(plan.exceedsCap, isFalse);
      expect(plan.requestedPercent, 0);
      expect(plan.allowedQuantity, double.infinity);
    });

    test('قيم سالبة تُعامل كصفر', () {
      final plan = ExtraQuantityPlan.of(
        contractQuantity: 100,
        executedQuantity: -20,
        enteredQuantity: -5,
      );

      expect(plan.executedQuantity, 0);
      expect(plan.enteredQuantity, 0);
      expect(plan.totalAfter, 0);
      expect(plan.needsRequest, isFalse);
    });
  });

  // ============================================================
  // قرار «تجاوز التكاليف» قبل حفظ التكاليف الفعلية
  // ============================================================
  group('CostOverrunPlan — قرار تجاوز التكاليف', () {
    test('الحد الأقصى للتجاوز 20%', () {
      expect(maxCostOverrunPercent, 20);
    });

    test('تكاليف داخل المخططة: لا يحتاج طلبًا', () {
      final plan = CostOverrunPlan.of(
        plannedCost: 100000,
        actualCost: 40000,
        enteredCost: 60000,
      );

      expect(plan.needsRequest, isFalse);
      expect(plan.excessCost, 0);
      expect(plan.overrunPercent, 0);
      expect(plan.remainingBeforeOverrun, 60000);
      expect(plan.allowedCost, 100000);
    });

    test('تكاليف تساوي المخططة تمامًا: لا يحتاج طلبًا', () {
      final plan = CostOverrunPlan.of(
        plannedCost: 100000,
        actualCost: 90000,
        enteredCost: 100000,
      );

      expect(plan.needsRequest, isFalse);
      expect(plan.excessCost, 0);
    });

    test('تجاوز المخططة: يُحسب الفائض ونسبته', () {
      final plan = CostOverrunPlan.of(
        plannedCost: 100000,
        actualCost: 95000,
        enteredCost: 115000,
      );

      expect(plan.needsRequest, isTrue);
      expect(plan.exceedsCap, isFalse);
      expect(plan.excessCost, 15000);
      expect(plan.overrunPercent, closeTo(15, 0.001));
      expect(plan.requestedPercent, closeTo(15, 0.001));
      expect(plan.allowedCost, 100000);
      expect(plan.maxAllowedCost, 120000);
    });

    test('تجاوز سقف 20%: النسبة تُقيَّد بالسقف', () {
      final plan = CostOverrunPlan.of(
        plannedCost: 100000,
        actualCost: 0,
        enteredCost: 150000,
      );

      expect(plan.needsRequest, isTrue);
      expect(plan.exceedsCap, isTrue);
      expect(plan.excessCost, 50000);
      expect(plan.requestedPercent, maxCostOverrunPercent);
      expect(plan.maxAllowedCost, 120000);
    });

    test('بعد موافقة 10%: السقف يرتفع إلى 110%', () {
      final plan = CostOverrunPlan.of(
        plannedCost: 100000,
        actualCost: 100000,
        enteredCost: 108000,
        approvedPercent: 10,
        overrunApproved: true,
      );

      expect(plan.allowedCost, 110000);
      expect(plan.needsRequest, isFalse);
    });

    test('بعد موافقة 10%: إدخال يتجاوز السقف المعتمد يحتاج طلبًا', () {
      final plan = CostOverrunPlan.of(
        plannedCost: 100000,
        actualCost: 100000,
        enteredCost: 112000,
        approvedPercent: 10,
        overrunApproved: true,
      );

      expect(plan.allowedCost, 110000);
      expect(plan.needsRequest, isTrue);
      expect(plan.excessCost, 12000);
    });

    test('نسبة موافقة فوق السقف تُقيَّد بـ 20%', () {
      final plan = CostOverrunPlan.of(
        plannedCost: 100000,
        actualCost: 0,
        enteredCost: 119000,
        approvedPercent: 60,
        overrunApproved: true,
      );

      expect(plan.allowedCost, 120000);
      expect(plan.needsRequest, isFalse);
    });

    test('بلا تكلفة مخططة: لا طلب ولا سقف', () {
      final plan = CostOverrunPlan.of(
        plannedCost: 0,
        actualCost: 0,
        enteredCost: 50000,
      );

      expect(plan.needsRequest, isFalse);
      expect(plan.exceedsCap, isFalse);
      expect(plan.allowedCost, double.infinity);
      expect(plan.overrunPercent, 0);
    });

    test('قيم سالبة تُعامل كصفر', () {
      final plan = CostOverrunPlan.of(
        plannedCost: -1000,
        actualCost: -500,
        enteredCost: -100,
      );

      expect(plan.plannedCost, 0);
      expect(plan.actualCost, 0);
      expect(plan.enteredCost, 0);
      expect(plan.needsRequest, isFalse);
    });
  });

  // ============================================================
  // سقف التكاليف المعتمد على وثيقة البند
  // ============================================================
  // ============================================================
  // دورة طلب الاحتياج الناتج عن تجاوز التكاليف
  // ============================================================
  group('NeedRequestStatus — مسار الاعتماد', () {
    test('كل حالة في المسار تُسمّى بعربية واضحة', () {
      expect(
        NeedRequestStatus.label(NeedRequestStatus.sentToPurchasing),
        'لدى المشتريات',
      );
      expect(
        NeedRequestStatus.label(NeedRequestStatus.quotedToSupervisor),
        contains('المشرف'),
      );
      expect(
        NeedRequestStatus.label(NeedRequestStatus.sentToAdmin),
        contains('المشرف الرئيسي'),
      );
      expect(
        NeedRequestStatus.label(NeedRequestStatus.nonMatchingCostMgr),
        contains('مدير التكلفة'),
      );
    });

    test('الحالة غير المعروفة تُعرض كما هي بلا كسر', () {
      expect(NeedRequestStatus.label('unknown_state'), 'unknown_state');
    });

    test('البوابة لا تضيف حالات إلى طلبات الاحتياج', () {
      // المسار: المشتريات ← المشرف ← المشرف الرئيسي ← (مطابق أو مدير التكلفة).
      // لا وجود لحالة «تجاوز تكاليف» هنا؛ التجاوز يوقف الحفظ فقط.
      const List<String> path = <String>[
        NeedRequestStatus.sentToPurchasing,
        NeedRequestStatus.quotedToSupervisor,
        NeedRequestStatus.sentToAdmin,
        NeedRequestStatus.nonMatchingCostMgr,
      ];

      expect(path.length, 4);
      expect(
        NeedRequestStatus.label(NeedRequestStatus.approved),
        'معتمد',
      );
    });
  });

    group('NeedRequestsService.excessOf — مبلغ التجاوز', () {
    test('يقرأ الحقل المخزّن أولًا', () {
      expect(
        NeedRequestsService.excessOf(<String, dynamic>{
          'requestedExcess': 15000,
          'plannedCost': 100000,
          'enteredCost': 130000,
        }),
        15000,
      );
    });

    test('بلا حقل مخزّن: يُحسب من الفرق', () {
      expect(
        NeedRequestsService.excessOf(<String, dynamic>{
          'plannedCost': 100000,
          'enteredCost': 115000,
        }),
        15000,
      );
    });

    test('الفعلية داخل المخططة: صفر', () {
      expect(
        NeedRequestsService.excessOf(<String, dynamic>{
          'plannedCost': 100000,
          'enteredCost': 90000,
        }),
        0,
      );
    });

    test('بلا مخططة: صفر', () {
      expect(
        NeedRequestsService.excessOf(<String, dynamic>{
          'enteredCost': 90000,
        }),
        0,
      );
    });

    test('قيم نصية تُقرأ كأرقام', () {
      expect(
        NeedRequestsService.excessOf(<String, dynamic>{
          'requestedExcess': '2500',
        }),
        2500,
      );
    });
  });

  group('CostOverrunAllowance — السقف المعتمد', () {
    test('بلا موافقة: السقف هو المخططة', () {
      final allowance = CostOverrunAllowance.fromData(<String, dynamic>{
        'totalCost': 80000,
      });

      expect(allowance.plannedCost, 80000);
      expect(allowance.approved, isFalse);
      expect(allowance.maxAllowed, 80000);
    });

    test('موافقة 15%: السقف 92000', () {
      final allowance = CostOverrunAllowance.fromData(<String, dynamic>{
        'totalCost': 80000,
        'costOverrunApproved': true,
        'costOverrunPercent': 15,
      });

      expect(allowance.approved, isTrue);
      expect(allowance.maxAllowed, 92000);
    });

    test('موافقة محفوظة بأكثر من 20% تُقيَّد بالسقف', () {
      final allowance = CostOverrunAllowance.fromData(<String, dynamic>{
        'totalCost': 80000,
        'costOverrunApproved': true,
        'costOverrunPercent': 50,
      });

      expect(allowance.maxAllowed, 96000);
    });

    test('البديل: plannedCostTotal حين لا يوجد totalCost', () {
      final allowance = CostOverrunAllowance.fromData(<String, dynamic>{
        'plannedCostTotal': 30000,
      });

      expect(allowance.plannedCost, 30000);
    });

    test('بلا مخططة: لا سقف', () {
      final allowance = CostOverrunAllowance.fromData(
        const <String, dynamic>{},
      );

      expect(allowance.plannedCost, 0);
      expect(allowance.maxAllowed, double.infinity);
    });
  });

  // ============================================================
  // قرار المسؤول: سقف 20% + أيام التمديد (1 أو 2)
  // ============================================================
  group('canApproveExtraQuantity — الموافقة مشروطة بـ20%', () {
    ItemApproval approval({
      String kind = ApprovalKind.extraQuantity,
      String status = ApprovalStatus.pending,
      double contract = 1000,
      double requestedQuantity = 0,
      double requestedPercent = 0,
    }) =>
        ItemApproval(
          id: 'a1',
          itemId: 'i1',
          projectId: 'p1',
          kind: kind,
          status: status,
          contractQuantity: contract,
          requestedQuantity: requestedQuantity,
          requestedPercent: requestedPercent,
        );

    test('طلب10% معلّق: يُوافق', () {
      final a = approval(requestedQuantity: 100);
      expect(extraRequestedPercent(a), 10);
      expect(canApproveExtraQuantity(a), isTrue);
    });

    test('طلب عند الحد تمامًا (200 من 1000 = 20%): يُوافق', () {
      final a = approval(requestedQuantity: 200);
      expect(canApproveExtraQuantity(a), isTrue);
    });

    test('طلب يتجاوز السقف (250 من 1000 = 25%): لا يُوافق', () {
      final a = approval(requestedQuantity: 250);
      expect(extraRequestedPercent(a), 25);
      expect(canApproveExtraQuantity(a), isFalse);
    });

    test(
        'النسبة المخزّنة20% لكن الكمية الفعلية300 (30%): لا يُوافق — '
        'تُقرأ الكمية لا النسبة المقيّدة', () {
      final a = approval(requestedQuantity: 300, requestedPercent: 20);
      expect(canApproveExtraQuantity(a), isFalse);
    });

    test('طلب مرفوض أو معتمد سابقًا: لا يُوافق', () {
      final rejected = approval(
        status: ApprovalStatus.rejected,
        requestedQuantity: 100,
      );
      final approved = approval(
        status: ApprovalStatus.approved,
        requestedQuantity: 100,
      );

      expect(canApproveExtraQuantity(rejected), isFalse);
      expect(canApproveExtraQuantity(approved), isFalse);
    });

    test('طلب تجاوز تكاليف: لا يمر بقاعدة كمية البند', () {
      final a = approval(kind: ApprovalKind.costOverrun);
      expect(canApproveExtraQuantity(a), isFalse);
    });

    test('بلا كمية تعاقدية: لا يُوافق', () {
      final a = approval(contract: 0, requestedQuantity: 50);
      expect(canApproveExtraQuantity(a), isFalse);
    });

    test('extraRequestedPercent: بلا كمية تعود إلى النسبة المخزّنة', () {
      final a = approval(contract: 0, requestedPercent: 12);
      expect(extraRequestedPercent(a), 12);
    });

    test('extraRequestedPercent: بلا كمية مطلوبة تعود إلى المخزّنة', () {
      final a = approval(requestedQuantity: 0, requestedPercent: 7);
      expect(extraRequestedPercent(a), 7);
    });
  });
}
