import 'package:cloud_firestore/cloud_firestore.dart';

import '../utils/costs.dart';

// =============================================================
// طلبات الاحتياج — الحالات والإنشاء المشترك
// =============================================================
// المسار المعتمد (من المشرف إلى الصرف):
//   المشرف ينشئ الطلب → المشتريات تعرض السعر والعينة → تعود إلى المشرف
//   → يوافق فيرحل إلى المشرف الرئيسي → إن كانت مطابقة للتكاليف يعتمد،
//   وإن كانت غير مطابقة يحال إلى مدير التكلفة والإنتاج.
//
// بوابة تجاوز التكاليف لا تُنشئ طلبًا تلقائيًا، ولا تضيف حالة إلى
// need_requests: التجاوز يُوقف الحفظ ويُرسل طلب موافقة إلى مدير التكلفة
// (item_approvals)، ويظهر للمشرف أن أيقونة «طلب احتياج» متاحة له.
// هنا فقط الحالات التي يعرفها المسار أعلاه.
// =============================================================

/// حالات طلب الاحتياج كما يعرفها مسار الاعتماد.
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

  /// مبلغ تجاوز التكاليف المخزّن على الطلب (إن وُجد).
  ///
  /// تُستخدم لعرض «مقدار التجاوز» مع طلب الاحتياج في صفحة المشرف.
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
