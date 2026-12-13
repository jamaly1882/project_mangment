import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../constants/roles.dart';

// =============================================================
// نطاق المحافظة — تقييد كل شاشة ببيانات محافظة المستخدم
// =============================================================
// الهيكل الجديد:
//
//   المشرف الرئيسي (كل المحافظات)
//   └── مشرف رئيسي للمحافظة            governorateId
//       ├── مدير إدارة مشاريع المحافظة  governorateId
//       ├── مدير حركة المحافظة          governorateId
//       └── المدير المالي للمحافظة      governorateId
//
// المدير المالي لمحافظة صنعاء ينشئ المستخدمين التابعين لمحافظة صنعاء
// فقط، وكذلك الثلاثة جميعًا: كل مستخدم ينشئونه يأخذ `governorateId`
// الخاصة بهم تلقائيًا، فلا يحتاج المُنشئ أن يختارها — وهي القاعدة التي
// طلبها المستخدم: «المستخدمين الذي تحته يكون محددين لمحافظة صنعاء».
//
// القاعدة الذهبية هنا: لا نستخدم استعلامات مركّبة (حقلان فأكثر) لأن
// Firestore يحتاج فهرسًا لكل تركيبة؛ نجلب بمحافظة واحدة أو نحذف الشرط
// ثم نفلتر في الذاكرة.
// =============================================================

/// بيانات المحافظة الحالية للمستخدم المسجّل.
class GovernorateScope {
  const GovernorateScope({
    required this.role,
    required this.governorateId,
    required this.governorateName,
  });

  final String role;

  /// معرّف المحافظة (فارغ للمشرف الرئيسي العام = كل المحافظات).
  final String governorateId;

  final String governorateName;

  /// هل المستخدم مقيَّد بمحافظة واحدة؟
  bool get isScoped => governorateId.isNotEmpty;

  /// نص العرض: اسم المحافظة أو «كل المحافظات».
  String get label =>
      governorateName.isNotEmpty ? governorateName : 'كل المحافظات';

  static const GovernorateScope all = GovernorateScope(
    role: AppRoles.generalManager,
    governorateId: '',
    governorateName: '',
  );

  /// يقرأ نطاق المستخدم الحالي من وثيقة `users/{uid}`.
  ///
  /// لا يرمي استثناءً: أي تعذّر يعني نطاقًا غير مقيّد حتى لا تُقفل
  /// الشاشات على مستخدم سليم بسبب انقطاع قراءة.
  static Future<GovernorateScope> current() async {
    final User? user = FirebaseAuth.instance.currentUser;
    if (user == null) return all;

    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();
      final data = doc.data();
      if (data == null) return all;

      final String role = AppRoles.normalize(data['role']?.toString());
      final String governorateId = AppRoles.governorateOf(role, data);

      return GovernorateScope(
        role: role,
        governorateId: governorateId,
        governorateName: (data['governorateName'] ?? '').toString().trim(),
      );
    } catch (_) {
      return all;
    }
  }

  /// يقيّد استعلام مشاريع بنطاق المحافظة.
  ///
  /// حقل واحد فقط (`governorateId`) فلا حاجة لفهرس مركّب.
  Query<Map<String, dynamic>> projectsQuery(
    CollectionReference<Map<String, dynamic>> collection,
  ) {
    if (!isScoped) return collection;
    return collection.where('governorateId', isEqualTo: governorateId);
  }

  /// يقيّد استعلام مستخدمين بنطاق المحافظة.
  Query<Map<String, dynamic>> usersQuery(
    CollectionReference<Map<String, dynamic>> collection,
  ) {
    if (!isScoped) return collection;
    return collection.where('governorateId', isEqualTo: governorateId);
  }

  /// هل هذا العنصر داخل نطاق المحافظة؟
  bool includes(Map<String, dynamic>? data) {
    if (!isScoped) return true;
    if (data == null) return false;
    return (data['governorateId'] ?? '').toString().trim() == governorateId;
  }

  /// يفلتر قائمة وثائق في الذاكرة بنطاق المحافظة.
  List<T> filter<T>(
    Iterable<T> docs,
    Map<String, dynamic> Function(T) dataOf,
  ) {
    if (!isScoped) return docs.toList();
    return docs.where((doc) => includes(dataOf(doc))).toList();
  }
}

/// الحقول التي تُكتب على كل مستخدم ينتمي إلى محافظة.
///
/// تُستخدم عند إنشاء الحسابات من أي شاشة، فيسري التقييد على كل الشاشات
/// دون أن تعرف كل شاشة بوجود محافظات.
class GovernorateFields {
  GovernorateFields._();

  static Map<String, dynamic> of(GovernorateScope scope) {
    if (!scope.isScoped) return const <String, dynamic>{};

    return <String, dynamic>{
      'governorateId': scope.governorateId,
      'governorateName': scope.governorateName,
    };
  }
}
