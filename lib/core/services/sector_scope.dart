import 'package:cloud_firestore/cloud_firestore.dart';

import '../constants/roles.dart';
import 'governorate_scope.dart';

// =============================================================
// القطاعات — جدول يدخله مدير إدارة المشاريع
// =============================================================
// القطاع سجل مستقل: المحافظة + المديرية + اسم القطاع (+ كود اختياري).
// ثم يُستدعى عند بناء المشروع (projects.sectorId)، وعند إنشاء حساب
// ضابط القطاع (users.sectorId)، فيُقيَّد الضابط بمشاريع قطاعه فقط.
//
// لماذا وثيقة مستقلة بدل نص في المشروع؟
//   • الاسم لا يتكرر بأخطاء إملائية بين المشاريع.
//   • تغيير اسم القطاع أو مديريته يقع في مكان واحد.
//   • ضابط القطاع يُربط بمعرّف ثابت لا باسم قابل للتغيير.
//
// استعلام Firestore هنا بحقل واحد فقط (`governorateId`) ثم تُصفَّى
// المديرية والفعالية في الذاكرة، فلا حاجة إلى فهرس مركّب.
// =============================================================

/// قطاع محفوظ في مجموعة `sectors`.
class ProjectSector {
  const ProjectSector({
    required this.id,
    required this.name,
    required this.code,
    required this.governorateId,
    required this.governorateName,
    required this.districtId,
    required this.districtName,
    required this.active,
    required this.officerName,
  });

  final String id;
  final String name;
  final String code;
  final String governorateId;
  final String governorateName;
  final String districtId;
  final String districtName;
  final bool active;

  /// اسم ضابط القطاع المعيَّن (يُحدَّث عند إنشاء حسابه أو تغييره).
  final String officerName;

  /// اسم العرض: «الكود — الاسم» أو الاسم.
  String get displayName {
    final String trimmedCode = code.trim();
    final String trimmedName = name.trim();
    if (trimmedCode.isEmpty) return trimmedName;
    if (trimmedName.isEmpty) return trimmedCode;
    return '$trimmedCode — $trimmedName';
  }

  /// الاسم مع المديرية للقوائم المزدحمة.
  String get fullLabel =>
      districtName.trim().isEmpty ? displayName : '$displayName (${districtName.trim()})';

  /// يبني قطاعًا من معرّف الوثيقة وبياناتها.
  static ProjectSector? fromData(
    String id,
    Map<String, dynamic> data,
  ) {
    final String name = (data['name'] ?? '').toString().trim();
    if (name.isEmpty) return null;
    return ProjectSector(
      id: id,
      name: name,
      code: (data['code'] ?? '').toString().trim(),
      governorateId: (data['governorateId'] ?? '').toString().trim(),
      governorateName: (data['governorateName'] ?? '').toString().trim(),
      districtId: (data['districtId'] ?? '').toString().trim(),
      districtName: (data['districtName'] ?? '').toString().trim(),
      active: data['active'] != false,
      officerName: (data['officerName'] ?? '').toString().trim(),
    );
  }
}

class ProjectSectors {
  ProjectSectors._();

  /// اسم مجموعة القطاعات في Firestore.
  static const String collection = 'sectors';

  static CollectionReference<Map<String, dynamic>> get _ref =>
      FirebaseFirestore.instance.collection(collection);

  /// قطاعات محافظة (واختياريًا مديرية) — النشطة فقط افتراضيًا.
  static Future<List<ProjectSector>> listFor({
    required String governorateId,
    String districtId = '',
    bool activeOnly = true,
  }) async {
    final String governorate = governorateId.trim();
    if (governorate.isEmpty) return const <ProjectSector>[];

    final QuerySnapshot<Map<String, dynamic>> snapshot =
        await _ref.where('governorateId', isEqualTo: governorate).get();

    final List<ProjectSector> sectors = <ProjectSector>[];
    for (final QueryDocumentSnapshot<Map<String, dynamic>> doc in snapshot.docs) {
      final ProjectSector? sector = ProjectSector.fromData(doc.id, doc.data());
      if (sector == null) continue;
      if (activeOnly && !sector.active) continue;
      if (districtId.trim().isNotEmpty && sector.districtId != districtId.trim()) {
        continue;
      }
      sectors.add(sector);
    }

    sectors.sort((a, b) => a.name.compareTo(b.name));
    return sectors;
  }

  /// كل القطاعات (للمشرف الرئيسي العام) مع تصفية اختيارية بالمحافظة.
  static Future<List<ProjectSector>> listAll({
    String governorateId = '',
    bool activeOnly = true,
  }) async {
    final String governorate = governorateId.trim();
    final QuerySnapshot<Map<String, dynamic>> snapshot = governorate.isEmpty
        ? await _ref.get()
        : await _ref.where('governorateId', isEqualTo: governorate).get();

    final List<ProjectSector> sectors = <ProjectSector>[];
    for (final QueryDocumentSnapshot<Map<String, dynamic>> doc in snapshot.docs) {
      final ProjectSector? sector = ProjectSector.fromData(doc.id, doc.data());
      if (sector == null) continue;
      if (activeOnly && !sector.active) continue;
      sectors.add(sector);
    }

    sectors.sort((a, b) => a.name.compareTo(b.name));
    return sectors;
  }

  /// قطاع واحد بمعرّفه (لقراءة اسمه عند فتح صفحة ضابط القطاع).
  static Future<ProjectSector?> byId(String sectorId) async {
    final String id = sectorId.trim();
    if (id.isEmpty) return null;
    try {
      final DocumentSnapshot<Map<String, dynamic>> doc = await _ref.doc(id).get();
      final Map<String, dynamic>? data = doc.data();
      if (data == null) return null;
      return ProjectSector.fromData(doc.id, data);
    } catch (_) {
      return null;
    }
  }

  /// هل المشروع يتبع القطاع المحدد؟
  static bool projectInSector(
    Map<String, dynamic>? project,
    String sectorId,
  ) {
    final String id = sectorId.trim();
    if (id.isEmpty || project == null) return false;
    return (project['sectorId'] ?? '').toString().trim() == id;
  }

  /// اسم القطاع من وثيقة مشروع (للقراءة السريعة دون استعلام).
  static String nameOfProject(Map<String, dynamic>? project) {
    return (project?['sectorName'] ?? '').toString().trim();
  }
}

// =============================================================
// حقول القطاع على وثائق المستخدمين
// =============================================================

/// حقول تُكتب على ضابط القطاع وعلى المشرفين الذين ينشئهم،
/// فتصبح تصفية الشاشات واستعلاماتها ممكنة دون قراءة وثيقة القطاع.
class SectorFields {
  SectorFields._();

  static Map<String, dynamic> of({
    required String sectorId,
    required String sectorName,
    String districtId = '',
    String districtName = '',
  }) {
    final String id = sectorId.trim();
    if (id.isEmpty) return const <String, dynamic>{};
    return <String, dynamic>{
      'sectorId': id,
      'sectorName': sectorName.trim(),
      'districtId': districtId.trim(),
      'districtName': districtName.trim(),
    };
  }

  /// حقول القطاع من نطاق المستخدم (لم تُحدَّد = لا شيء يُكتب).
  static Map<String, dynamic> fromScope(GovernorateScope scope) =>
      of(sectorId: scope.sectorId, sectorName: scope.sectorName);

  /// هل الدور يحتاج قطاعًا عند إنشاء الحساب؟
  static bool requiredForRole(String? role) => AppRoles.requiresSectorBinding(role);
}
