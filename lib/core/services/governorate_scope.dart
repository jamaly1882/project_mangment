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

/// أسماء المحافظات المعتمدة عند الحاجة إلى سياسة مرتبطة باسم معروف.
/// تُستخدم الأسماء لاختيار المراجع التاريخية الخاصة بصنعاء؛ أما عزل
/// البيانات بين المحافظات فيعتمد دائمًا على معرّف الوثيقة (`governorateId`).
class GovernorateNames {
  GovernorateNames._();

  static const String sanaa = 'صنعاء';

  static String normalize(String value) {
    return value
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll('أ', 'ا')
        .replaceAll('إ', 'ا')
        .replaceAll('آ', 'ا');
  }

  static bool isSanaa(String value) {
    var normalized = normalize(value);
    normalized = normalized.replaceFirst(RegExp(r'^محافظة\s+'), '');
    return normalized == normalize(sanaa);
  }

  /// يحل الاسم من وثيقة المحافظة المرتبطة بالمعرّف، لا من نص معروض قديم.
  static Future<String> resolveById(String governorateId) async {
    final id = governorateId.trim();
    if (id.isEmpty) return '';
    try {
      final doc = await FirebaseFirestore.instance
          .collection('governorates')
          .doc(id)
          .get();
      return (doc.data()?['name'] ?? '').toString().trim();
    } catch (_) {
      return '';
    }
  }
}

/// بيانات المحافظة الحالية للمستخدم المسجّل.
class GovernorateScope {
  const GovernorateScope({
    required this.role,
    required this.governorateId,
    required this.governorateName,
    this.sectorId = '',
    this.sectorName = '',
    this.districtId = '',
    this.districtName = '',
    this.isResolved = true,
  });

  final String role;

  /// هل نجح تحميل وثيقة المستخدم؟ عند الفشل لا نعامل المستخدم كمشرف عام.
  final bool isResolved;

  /// الأدوار التي تملك صلاحية النطاق العام فعلًا.
  bool get canSeeAll => role == AppRoles.generalManager || role == AppRoles.admin;

  /// صلاحية إنشاء مستخدم مقيّد تحتاج محافظة صالحة، لا مجرد قراءة ناجحة.
  bool get isValid =>
      isResolved &&
      role.trim().isNotEmpty &&
      (canSeeAll ||
          !AppRoles.isGovernorateScoped(role) ||
          governorateId.trim().isNotEmpty) &&
      // ضابط القطاع لا صحة لحسابه بلا قطاع محدد.
      (!AppRoles.requiresSectorBinding(role) || sectorId.trim().isNotEmpty);

  /// معرّف المحافظة (فارغ للمشرف الرئيسي العام = كل المحافظات).
  final String governorateId;

  final String governorateName;

  /// معرّف القطاع (لضابط القطاع فقط).
  final String sectorId;

  /// اسم القطاع (لضابط القطاع فقط).
  final String sectorName;

  /// معرّف مديرية القطاع (لضابط القطاع فقط).
  ///
  /// يُورَّث منه المشرف الذي ينشئه الضابط، فتبقى مديرية الحساب
  /// مطابقة لمديرية القطاع دون قراءة إضافية.
  final String districtId;

  /// اسم مديرية القطاع (لضابط القطاع فقط).
  final String districtName;

  /// هل المستخدم مقيَّد بمحافظة واحدة؟
  bool get isScoped => governorateId.isNotEmpty;

  /// هل المستخدم مقيَّد بقطاع محدد (ضابط القطاع)؟
  bool get isSectorScoped => sectorId.isNotEmpty;

  /// هل الحساب ضابط قطاع؟
  bool get isSectorOfficer => AppRoles.bindsSector(role);

  /// اسم القطاع أو «كل القطاعات».
  String get sectorLabel =>
      sectorName.isNotEmpty ? sectorName : 'كل القطاعات';

  /// نص العرض: اسم المحافظة أو «كل المحافظات».
  String get label =>
      governorateName.isNotEmpty ? governorateName : 'كل المحافظات';

  static const GovernorateScope all = GovernorateScope(
    role: AppRoles.generalManager,
    governorateId: '',
    governorateName: '',
  );

  /// نطاق آمن مؤقت/مرفوض: لا يعرض ولا يكتب بيانات حتى تُقرأ وثيقة المستخدم.
  static const GovernorateScope unresolved = GovernorateScope(
    role: '',
    governorateId: '',
    governorateName: '',
    isResolved: false,
  );

  /// يبني نطاقًا من بيانات المستخدم التي سبق جلبها من Firestore.
  /// يعيد نطاقًا غير محسوم عند غياب الوثيقة.
  static GovernorateScope fromUserData(Map<String, dynamic>? data) {
    if (data == null) return unresolved;
    final String role = AppRoles.normalize(data['role']?.toString());
    return GovernorateScope(
      role: role,
      governorateId: AppRoles.governorateOf(role, data),
      governorateName: (data['governorateName'] ?? '').toString().trim(),
      sectorId: AppRoles.sectorOf(role, data),
      sectorName: AppRoles.sectorNameOf(role, data),
      districtId: AppRoles.bindsSector(role)
          ? (data['districtId'] ?? '').toString().trim()
          : '',
      districtName: AppRoles.bindsSector(role)
          ? (data['districtName'] ?? '').toString().trim()
          : '',
    );
  }

  /// يقرأ نطاق المستخدم الحالي من وثيقة `users/{uid}`.
  ///
  /// لا يرمي استثناءً: أي تعذّر يعيد نطاقًا غير محسوم، ويُمنع عنده عرض
  /// البيانات أو إنشاء حسابات حتى لا يتحول انقطاع القراءة إلى صلاحية عامة.
  static Future<GovernorateScope> current() async {
    final User? user = FirebaseAuth.instance.currentUser;
    if (user == null) return unresolved;
    // حساب المشرف الرئيسي التاريخي يمرّ بتسجيل دخول خاص بالبريد ولا
    // يلزم أن يكون له سجل users/{uid}. الصلاحية العامة هنا محصورة بهذا
    // البريد الثابت؛ غياب نطاق لأي حساب آخر يبقى رفضًا آمنًا.
    if (user.email?.trim().toLowerCase() == 'ahmedul2020@gmail.com') {
      return all;
    }

    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();
      return fromUserData(doc.data());
    } catch (_) {
      return unresolved;
    }
  }

  /// يقيّد استعلام مشاريع بنطاق المحافظة.
  ///
  /// حقل واحد فقط (`governorateId`) فلا حاجة لفهرس مركّب.
  Query<Map<String, dynamic>> projectsQuery(
    CollectionReference<Map<String, dynamic>> collection,
  ) {
    if (!isValid || (!canSeeAll && !isScoped)) {
      return collection.where('governorateId', isEqualTo: '__scope_unresolved__');
    }
    if (canSeeAll) return collection;
    return collection.where('governorateId', isEqualTo: governorateId);
  }

  /// يقيّد استعلام مستخدمين بنطاق المحافظة.
  Query<Map<String, dynamic>> usersQuery(
    CollectionReference<Map<String, dynamic>> collection,
  ) {
    if (!isValid || (!canSeeAll && !isScoped)) {
      return collection.where('governorateId', isEqualTo: '__scope_unresolved__');
    }
    if (canSeeAll) return collection;
    return collection.where('governorateId', isEqualTo: governorateId);
  }

  /// هل هذا العنصر داخل نطاق المحافظة؟
  bool includes(Map<String, dynamic>? data) {
    if (!isValid) return false;
    if (canSeeAll) return true;
    if (!isScoped || data == null) return false;
    return (data['governorateId'] ?? '').toString().trim() == governorateId;
  }

  /// يفلتر قائمة وثائق في الذاكرة بنطاق المحافظة.
  List<T> filter<T>(
    Iterable<T> docs,
    Map<String, dynamic> Function(T) dataOf,
  ) {
    if (!isValid) return <T>[];
    if (canSeeAll) return docs.toList();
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
    if (!scope.isValid || !scope.isScoped) return const <String, dynamic>{};

    return <String, dynamic>{
      'governorateId': scope.governorateId,
      'governorateName': scope.governorateName,
    };
  }
}
