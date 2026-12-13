import 'package:cloud_firestore/cloud_firestore.dart';

import '../utils/costs.dart';

// =============================================================
// طلبات الاحتياج — الحالات والإنشاء المشترك
// =============================================================
// طلب الاحتياج كان يُنشأ يدويًا في صفحة المشرف فقط، فلما احتاج
// «تجاوز التكاليف» إلى طلب يُرسَل إلى مدير التكلفة والإنتاج كان لا بد
// من مكان واحد يكتب مجموعة need_requests بالحقول نفسها.
//
// حالتان جديدتان:
//   • cost_overrun_mgr  : أُنشئ تلقائيًا عند تجاوز تكاليف بند، وبانتظار
//                          قرار مدير التكلفة والإنتاج (إشعار في أيقونته).
//   • cost_overrun_purchasing : بعد موافقته يصبح طلب احتياج عادي يُرسل
//                          إلى المشتريات المركزية لتقديم عرض سعر وعينة.
// =============================================================

/// حالات طلب الاحتياج وحالات إضافية تخصّ بوابة تجاوز التكاليف.
class NeedRequestStatus {
  NeedRequestStatus._();

  static const String pending = 'pending';
  static const String sentToPurchasing = 'sent_to_purchasing';
  static const String quotedToSupervisor = 'quoted_to_supervisor';
  static const String sentToAdmin = 'sent_to_admin';
  static const String nonMatchingCostMgr = 'non_matching_cost_mgr';
  static const String approved = 'approved';
  static const String fulfilled = 'fulfilled';
  static const String rejected = 'rejected';

  /// طلب تجاوز تكاليف بانتظار قرار مدير التكلفة والإنتاج.
  static const String costOverrunCostMgr = 'cost_overrun_mgr';

  /// تجاوز معتمد من مدير التكلفة، وحُوّل إلى طلب احتياج للمشتريات.
  static const String costOverrunPurchasing = 'cost_overrun_purchasing';

  /// هل الطلب ما زال بانتظار قرار مدير التكلفة والإنتاج؟
  static bool isWaitingForCostManager(String status) =>
      status == costOverrunCostMgr;

  /// هل الطلب تجاوز تكاليف (في أي من حالتي البوابة)؟
  static bool isCostOverrun(String status) =>
      status == costOverrunCostMgr || status == costOverrunPurchasing;

  static String label(String status) {
    switch (status) {
      case sentToPurchasing:
        return 'لدى المشتريات';
      case quotedToSupervisor:
        return 'مسعّر لدى المشرف';
      case sentToAdmin:
        return 'بانتظار قرار المشرف الرئيسي';
      case nonMatchingCostMgr:
        return 'محال لمدير التكلفة والإنتاج';
      case costOverrunCostMgr:
        return 'تجاوز تكاليف — بانتظار مدير التكلفة';
      case costOverrunPurchasing:
        return 'تجاوز معتمد — لدى المشتريات';
      case pending:
        return 'قيد الانتظار';
      case approved:
        return 'معتمد';
      case fulfilled:
        return 'تم الصرف / التوريد';
      case rejected:
        return 'مرفوض';
      default:
        return status;
    }
  }
}

/// إنشاء طلبات الاحتياج في مكان واحد.
///
/// لا تستخدم هذه الخدمة استعلامات مركّبة: كل ما تفعله كتابة، والقوائم
/// تُفلتر في الذاكرة كما في بقية الشاشات.
class NeedRequestsService {
  NeedRequestsService._();

  static final CollectionReference<Map<String, dynamic>> _collection =
      FirebaseFirestore.instance.collection('need_requests');

  /// طلب احتياج عادي يرسله المشرف إلى المشتريات المركزية.
  ///
  /// [plannedUnitPrice] و[categoryKey] اختياريان: إن لم يحددهما المشرف
  /// يُرسل السعر المرجعي كما هو من التسعيرة.
  static Future<String> sendToPurchasing({
    required String projectId,
    required String projectCode,
    required String projectName,
    required String itemId,
    required String itemName,
    required String title,
    required double quantity,
    required String unit,
    required String note,
    String categoryKey = '',
    String categoryLabel = '',
    double plannedUnitPrice = 0,
    String? createdBy,
  }) async {
    final doc = await _collection.add(<String, dynamic>{
      'projectId': projectId,
      'projectCode': projectCode,
      'projectName': projectName,
      'itemId': itemId,
      'itemName': itemName,
      'categoryKey': categoryKey,
      'categoryLabel': categoryLabel,
      'title': title,
      'quantity': quantity,
      'unit': unit.isEmpty ? 'وحدة' : unit,
      'plannedUnitPrice': plannedUnitPrice,
      'note': note,
      'status': NeedRequestStatus.sentToPurchasing,
      'decisionNote': '',
      'createdBy': createdBy,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    return doc.id;
  }

  /// طلب تجاوز تكاليف: يُنشأ تلقائيًا حين يتجاوز المشرف المخططة.
  ///
  /// لا يُرسل إلى المشتريات بعد؛ ينتظر قرار مدير التكلفة والإنتاج من
  /// أيقونته، ثم يُحوَّل هناك إلى طلب احتياج للمشتريات.
  static Future<String> createCostOverrun({
    required String projectId,
    required String projectCode,
    required String projectName,
    required String itemId,
    required String itemName,
    required double plannedCost,
    required double actualCost,
    required double enteredCost,
    required double requestedExcess,
    required String unit,
    required String note,
    String categoryKey = '',
    String categoryLabel = '',
    String? createdBy,
  }) async {
    final doc = await _collection.add(<String, dynamic>{
      'projectId': projectId,
      'projectCode': projectCode,
      'projectName': projectName,
      'itemId': itemId,
      'itemName': itemName,
      'categoryKey': categoryKey,
      'categoryLabel': categoryLabel,
      // عنوان صريح يفهمه المشتريات لاحقًا إن اعتُمد الطلب.
      'title': 'تجاوز تكاليف: $itemName',
      'quantity': 1,
      'unit': unit.isEmpty ? 'وحدة' : unit,
      'plannedUnitPrice': plannedCost,
      'plannedCost': plannedCost,
      'actualCost': actualCost,
      'enteredCost': enteredCost,
      'requestedExcess': requestedExcess,
      'note': note,
      'status': NeedRequestStatus.costOverrunCostMgr,
      'requestKind': 'cost_overrun',
      'decisionNote': '',
      'createdBy': createdBy,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    return doc.id;
  }

  /// يحوّل طلب تجاوز معتمدًا إلى طلب احتياج عادي للمشتريات المركزية.
  ///
  /// يُستدعى من لوحة مدير التكلفة بعد الموافقة على السقف، فيظهر الطلب
  /// في «طلبات الاحتياج» كطلب لدى المشتريات ويُتابع مساره المعتاد.
  static Future<void> approveCostOverrunToPurchasing({
    required String requestId,
    required String decidedBy,
    String note = '',
    double approvedExcess = 0,
  }) async {
    if (requestId.isEmpty) return;

    await _collection.doc(requestId).set(
      <String, dynamic>{
        'status': NeedRequestStatus.costOverrunPurchasing,
        'decisionNote': note.trim(),
        'decidedBy': decidedBy,
        'decidedAt': FieldValue.serverTimestamp(),
        if (approvedExcess > 0) 'approvedExcess': approvedExcess,
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
  }

  /// رفض طلب التجاوز من لوحة مدير التكلفة (يبقى سجلًا للرفض).
  static Future<void> rejectCostOverrun({
    required String requestId,
    required String decidedBy,
    String note = '',
  }) async {
    if (requestId.isEmpty) return;

    await _collection.doc(requestId).set(
      <String, dynamic>{
        'status': NeedRequestStatus.rejected,
        'decisionNote': note.trim(),
        'decidedBy': decidedBy,
        'decidedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
  }

  /// مبلغ التجاوز من بيانات طلب الاحتياج (يُقرأ من حقول البوابة فقط).
  static double excessOf(Map<String, dynamic> data) {
    final double stored = ProjectCosts.nonNegative(data['requestedExcess']);
    if (stored > 0) return stored;

    final double planned = ProjectCosts.nonNegative(
      data['plannedCost'] ?? data['plannedUnitPrice'],
    );
    final double entered = ProjectCosts.nonNegative(data['enteredCost']);
    if (planned <= 0 || entered <= planned) return 0;
    return entered - planned;
  }
}
