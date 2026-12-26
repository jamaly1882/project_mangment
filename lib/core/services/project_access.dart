import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../constants/roles.dart';
import 'governorate_scope.dart';

// =============================================================
// تقييد بيانات المشاريع: المحافظة ∩ الإسناد الصريح
// =============================================================
// مجموعات مثل project_issues وneed_requests لا تحمل governorateId؛
// كل سجل فيها يحمل projectId. لذلك نحلّ صلاحية المشاريع من وثيقة
// المستخدم، ثم نقرأ سجلات تلك المشاريع فقط (whereIn على حقل واحد).
//
// manager roles التي لا تُربط بمشروع ترى مشاريع محافظتها. أما أدوار
// المهندس/المحاسب/المشرف/مراقب الحركة فتحتاج تقاطعًا حقيقيًا بين:
//   1) project.governorateId == user.governorateId
//   2) project.id ∈ user.projectId(s)
// انقطاع قراءة وثيقة المستخدم أو المحافظة أو المشاريع = رفض آمن، لا
// رجوع إلى «كل المشاريع».
// =============================================================

class ProjectAccess {
  const ProjectAccess({
    required this.scope,
    required this.projectIds,
    this.isResolved = true,
    this.isRestricted = true,
    this.assignmentRestricted = false,
    this.sectorRestricted = false,
  });

  final GovernorateScope scope;

  /// معرّفات المشاريع المسموح بها. عند المديرين تُستخدم لقوائم السجلات
  /// الحالية، بينما يُستخدم governorateId لمشاهدة المشاريع الجديدة لحظيًا.
  final Set<String> projectIds;

  /// false أثناء جلب النطاق؛ في هذه الحالة لا يُسمح بعرض أي بيانات.
  final bool isResolved;

  /// true لكل حساب غير عام، حتى لو كانت قائمة المشاريع فارغة.
  final bool isRestricted;

  /// هل الإسناد الصريح مطلوب (مشرف/مهندس/محاسب/مراقب حركة)؟
  final bool assignmentRestricted;

  /// هل النطاق مقيَّد بقطاع واحد (ضابط القطاع)؟
  final bool sectorRestricted;

  bool get isLoading => !isResolved;

  /// المشرف العام فقط يملك النطاق العام.
  bool get unrestricted => isResolved && !isRestricted;

  bool allows(String? projectId) {
    if (!isResolved) return false;
    if (unrestricted) return true;
    final String id = (projectId ?? '').trim();
    return id.isNotEmpty && projectIds.contains(id);
  }

  /// هل وثيقة المشروع [data] داخل نطاق هذا الحساب؟
  ///
  /// تُستخدم في الشاشات التي تقرأ بيانات المشروع من لقطة StreamBuilder
  /// فلا تحتاج استعلامًا إضافيًا لكل وثيقة.
  bool allowsProjectData(String? projectId, Map<String, dynamic>? data) {
    if (!isResolved) return false;
    if (unrestricted) return true;
    if (data == null) return false;
    if (scope.isScoped) {
      final String projectGovernorate =
          (data['governorateId'] ?? '').toString().trim();
      // مشاريع القطاع القديمة قد تفتقد governorateId؛ يبقى القطاع نفسه
      // هو الربط، أما أي محافظة صريحة مختلفة فتُرفض.
      if (projectGovernorate.isNotEmpty &&
          projectGovernorate != scope.governorateId) {
        return false;
      }
      if (!sectorRestricted && projectGovernorate.isEmpty) return false;
    }
    if (sectorRestricted &&
        (data['sectorId'] ?? '').toString().trim() != scope.sectorId) {
      return false;
    }
    return allows(projectId);
  }

  /// سياسة المعدات: المعدة المسندة تتبع مشروعها، وغير المسندة تتبع
  /// ساحة المحافظة التي أُنشئت فيها.
  bool allowsEquipment(String? projectId, String? equipmentGovernorateId) {
    if (!isResolved) return false;
    if (unrestricted) return true;
    final String id = (projectId ?? '').trim();
    if (id.isNotEmpty) return allows(id);
    return scope.isScoped &&
        (equipmentGovernorateId ?? '').trim() == scope.governorateId;
  }

  /// سجل بلا مشروع (مثل شراء مخزون مركزي) يُسمح به فقط إذا كُتب له
  /// governorateId مطابق، ولأدوار المحافظة غير المقيّدة بإسناد مشروع.
  bool allowsRecord(String? projectId, String? recordGovernorateId) {
    if (!isResolved) return false;
    if (unrestricted) return true;
    final String id = (projectId ?? '').trim();
    if (id.isNotEmpty) return allows(id);
    return !assignmentRestricted &&
        scope.isScoped &&
        (recordGovernorateId ?? '').trim() == scope.governorateId;
  }

  List<T> filter<T>(Iterable<T> rows, String Function(T) projectIdOf) {
    if (!isResolved) return <T>[];
    if (unrestricted) return rows.toList();
    return rows.where((row) => allows(projectIdOf(row))).toList();
  }

  static const ProjectAccess pending = ProjectAccess(
    scope: GovernorateScope.unresolved,
    projectIds: <String>{},
    isResolved: false,
    isRestricted: true,
  );

  static const ProjectAccess denied = ProjectAccess(
    scope: GovernorateScope.unresolved,
    projectIds: <String>{},
    isResolved: true,
    isRestricted: true,
  );

  static const ProjectAccess all = ProjectAccess(
    scope: GovernorateScope.all,
    projectIds: <String>{},
    isResolved: true,
    isRestricted: false,
  );

  /// يحسب المشاريع المسموحة للمستخدم الحالي.
  ///
  /// [userProjectIds] إن مرّرت من الدور تُعامل كإسناد صريح، لكنها لا
  /// تتجاوز محافظة الحساب؛ يجري تقاطعها مع مشاريع المحافظة دائمًا.
  /// [userData] لقطة موثوقة سبق جلبها من `users/{current uid}`؛ إعادة
  /// استخدامها تمنع قراءات متسلسلة مكررة أثناء تسجيل الدخول.
  static Future<ProjectAccess> resolve({
    List<String> userProjectIds = const <String>[],
    Map<String, dynamic>? userData,
  }) async {
    final User? user = FirebaseAuth.instance.currentUser;
    if (user == null) return denied;

    try {
      // يحتفظ بحساب المدير العام التاريخي الذي لا يملك وثيقة users/{uid}.
      if (user.email?.trim().toLowerCase() == 'ahmedul2020@gmail.com') {
        return all;
      }

      final Map<String, dynamic>? profileData = userData ??
          (await FirebaseFirestore.instance
                  .collection('users')
                  .doc(user.uid)
                  .get())
              .data();
      if (profileData == null) return denied;

      final GovernorateScope scope =
          GovernorateScope.fromUserData(profileData);
      if (!scope.isResolved) return denied;

      final String role = AppRoles.normalize(scope.role);
      if (scope.canSeeAll) return all;

      // المحافظة شرط أساسي لكل حساب غير عام، لا نسمح للأدوار القديمة
      // التي تفتقد governorateId بالتحول إلى نطاق أوسع.
      if (!scope.isValid || !scope.isScoped) return denied;

      final bool assignmentRequired = AppRoles.requiresProjectBinding(role);
      // ضابط القطاع بلا قطاع = رفض آمن (لا كل مشاريع المحافظة).
      final bool sectorRequired = AppRoles.requiresSectorBinding(role);
      if (sectorRequired && scope.sectorId.isEmpty) return denied;
      Set<String> assignedIds = _projectIdsFrom(profileData);
      final Set<String> suppliedIds = userProjectIds
          .map((id) => id.trim())
          .where((id) => id.isNotEmpty)
          .toSet();
      // وسيط الصفحة يستطيع تضييق الإسناد فقط، ولا يستطيع إضافة مشروع
      // غير مسجل صراحة في وثيقة users/{uid}.
      if (assignmentRequired && suppliedIds.isNotEmpty) {
        assignedIds = assignedIds.intersection(suppliedIds);
      }

      final CollectionReference<Map<String, dynamic>> projects =
          FirebaseFirestore.instance.collection('projects');
      final Set<String> allowed;
      if (assignmentRequired) {
        if (assignedIds.isEmpty) return denied;
        final docs = await _documentsForIds(
          projects,
          assignedIds,
          documentId: true,
        ).first;
        allowed = docs
            .where((doc) =>
                (doc.data()['governorateId'] ?? '').toString().trim() ==
                scope.governorateId)
            .map((doc) => doc.id)
            .toSet();
        if (allowed.isEmpty) return denied;
      } else {
        final snapshot = sectorRequired
            // ضابط القطاع: استعلام بحقل واحد (`sectorId`) يطابق القاعدة
            // نفسها، فلا حاجة لفهرس مركّب ولا يتسرب مشروع قطاع آخر.
            ? await projects
                .where('sectorId', isEqualTo: scope.sectorId)
                .get()
            : await projects
                .where('governorateId', isEqualTo: scope.governorateId)
                .get();
        allowed = snapshot.docs
            .where((doc) {
              final Map<String, dynamic> data = doc.data();
              if (sectorRequired) {
                final String projectGovernorate =
                    (data['governorateId'] ?? '').toString().trim();
                return (projectGovernorate.isEmpty ||
                        projectGovernorate == scope.governorateId) &&
                    (data['sectorId'] ?? '').toString().trim() ==
                        scope.sectorId;
              }
              return true;
            })
            .map((doc) => doc.id)
            .toSet();
      }

      return ProjectAccess(
        scope: scope,
        projectIds: allowed,
        isRestricted: true,
        assignmentRestricted: assignmentRequired,
        sectorRestricted: sectorRequired,
      );
    } catch (_) {
      // فشل القراءة لا يمنح نطاقًا عامًا مطلقًا.
      return denied;
    }
  }

  static Set<String> _projectIdsFrom(Map<String, dynamic> data) {
    final Set<String> ids = <String>{};

    void add(dynamic value) {
      final String id = (value ?? '').toString().trim();
      if (id.isNotEmpty) ids.add(id);
    }

    final dynamic raw = data['projectIds'];
    if (raw is Iterable) {
      for (final dynamic value in raw) {
        add(value);
      }
    } else {
      add(raw);
    }
    add(data['projectId']);
    return ids;
  }

  /// مشاريع المستخدم؛ الاستعلام في المحافظة حقل واحد فقط.
  Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
      projectsStream(CollectionReference<Map<String, dynamic>> projects) {
    if (!isResolved) return Stream.value(<QueryDocumentSnapshot<Map<String, dynamic>>>[]);
    if (unrestricted) {
      return projects.snapshots().map((snapshot) => snapshot.docs);
    }

    if (assignmentRestricted) {
      if (projectIds.isEmpty) {
        return Stream.value(<QueryDocumentSnapshot<Map<String, dynamic>>>[]);
      }
      return _documentsForIds(projects, projectIds, documentId: true).map(
        (documents) => documents
            .where((doc) =>
                (doc.data()['governorateId'] ?? '').toString().trim() ==
                scope.governorateId)
            .toList(growable: false),
      );
    }

    if (sectorRestricted) {
      return projects
          .where('sectorId', isEqualTo: scope.sectorId)
          .snapshots()
          .map((snapshot) => snapshot.docs
              .where((doc) {
                final Map<String, dynamic> data = doc.data();
                final String projectGovernorate =
                    (data['governorateId'] ?? '').toString().trim();
                return (projectGovernorate.isEmpty ||
                        projectGovernorate == scope.governorateId) &&
                    (data['sectorId'] ?? '').toString().trim() ==
                        scope.sectorId;
              })
              .toList(growable: false));
    }

    if (scope.isScoped) {
      return scope.projectsQuery(projects).snapshots().map((snapshot) => snapshot.docs);
    }

    if (projectIds.isEmpty) {
      return Stream.value(<QueryDocumentSnapshot<Map<String, dynamic>>>[]);
    }
    return _documentsForIds(projects, projectIds, documentId: true);
  }

  /// حسابات المستخدمين التابعين للمحافظة (أسماء المشرفين وغيرها).
  /// تُطبَّق المحافظة وحدها في Firestore، وأي إسناد إضافي في الذاكرة.
  Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>> usersStream(
    CollectionReference<Map<String, dynamic>> users,
  ) {
    if (!isResolved || !scope.isValid) {
      return Stream.value(<QueryDocumentSnapshot<Map<String, dynamic>>>[]);
    }
    if (unrestricted) {
      return users.snapshots().map((snapshot) => snapshot.docs);
    }
    if (!scope.isScoped) {
      return Stream.value(<QueryDocumentSnapshot<Map<String, dynamic>>>[]);
    }
    if (sectorRestricted) {
      // مستخدمو القطاع: الضابط نفسه والمشرفون التابعون لمشاريع القطاع
      // أو الحاملون `sectorId` نفسه. التصفية في الذاكرة بعد استعلام
      // المحافظة (حقل واحد) فلا حاجة لفهرس مركّب.
      return scope.usersQuery(users).snapshots().map((snapshot) => snapshot.docs
          .where((doc) {
            final Map<String, dynamic> data = doc.data();
            final String sector =
                (data['sectorId'] ?? '').toString().trim();
            if (sector.isNotEmpty) return sector == scope.sectorId;
            return _projectIdsFrom(data).intersection(projectIds).isNotEmpty;
          })
          .toList(growable: false));
    }

    if (!assignmentRestricted) {
      return scope.usersQuery(users).snapshots().map((snapshot) => snapshot.docs);
    }

    return usersForProjects(users, projectIds).map((documents) => documents
        .where((doc) {
          final Map<String, dynamic> data = doc.data();
          if ((data['governorateId'] ?? '').toString().trim() !=
              scope.governorateId) {
            return false;
          }
          final Set<String> assigned = _projectIdsFrom(data);
          return assigned.intersection(projectIds).isNotEmpty;
        })
        .toList(growable: false));
  }

  /// سجلات (إشكاليات/طلبات/غيرها) في المشاريع المسموحة فقط.
  /// الاستعلام يستخدم projectId وحده، وبُسِّط إلى دفعات whereIn عند الحاجة.
  Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>> recordsStream(
    CollectionReference<Map<String, dynamic>> records, {
    String projectIdField = 'projectId',
    List<String> alternateProjectIdFields = const <String>[],
  }) {
    if (!isResolved) return Stream.value(<QueryDocumentSnapshot<Map<String, dynamic>>>[]);
    if (unrestricted) {
      return records.snapshots().map((snapshot) => snapshot.docs);
    }

    final List<Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>>> sources =
        <Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>>>[];
    if (projectIds.isNotEmpty) {
      final Set<String> projectFields = <String>{
        projectIdField,
        ...alternateProjectIdFields,
      };
      for (final field in projectFields) {
        sources.add(_documentsForIds(records, projectIds, field: field));
      }
    }
    if (!assignmentRestricted && !sectorRestricted && scope.isScoped) {
      // دعم السجلات الجديدة بلا projectId (مثل مشتريات المخازن) وأي سجل
      // يحمل governorateId. السجلات القديمة تُقرأ باستعلام projectId أعلاه.
      // ضابط القطاع يُقرأ له بالسجلات المرتبطة بمشاريع قطاعه فقط.
      sources.add(
        records
            .where('governorateId', isEqualTo: scope.governorateId)
            .snapshots()
            .map((snapshot) => snapshot.docs),
      );
    }
    if (sources.isEmpty) {
      return Stream.value(<QueryDocumentSnapshot<Map<String, dynamic>>>[]);
    }
    final Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>> merged =
        sources.length == 1 ? sources.single : _mergeDocuments(sources);
    final List<String> projectFields = <String>[
      projectIdField,
      ...alternateProjectIdFields,
    ];
    return merged.map((docs) => docs.where((doc) {
          final data = doc.data();
          String projectId = '';
          for (final field in projectFields) {
            final String value = (data[field] ?? '').toString().trim();
            if (value.isNotEmpty) {
              projectId = value;
              break;
            }
          }
          return allowsRecord(projectId, data['governorateId']?.toString());
        }).toList(growable: false));
  }

  /// قراءة وحيدة للسجلات عبر الاستعلامات نفسها المقيّدة في [recordsStream].
  Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> recordsOnce(
    CollectionReference<Map<String, dynamic>> records, {
    String projectIdField = 'projectId',
    List<String> alternateProjectIdFields = const <String>[],
  }) =>
      recordsStream(
        records,
        projectIdField: projectIdField,
        alternateProjectIdFields: alternateProjectIdFields,
      ).first;

  static Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
      documentsByIdStream(
    CollectionReference<Map<String, dynamic>> collection,
    Set<String> ids,
  ) =>
      _documentsForIds(collection, ids, documentId: true);

  /// سجلات مشاريع معروفة مسبقًا؛ كل استعلام يتضمن projectId حتى يمكن
  /// فرض النطاق نفسه في قواعد Firestore، لا أن يعتمد على فلترة الواجهة.
  static Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
      recordsForProjectIds(
    CollectionReference<Map<String, dynamic>> collection,
    Iterable<String> projectIds, {
    String projectIdField = 'projectId',
  }) {
    final Set<String> ids = projectIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet();
    return _documentsForIds(collection, ids, field: projectIdField);
  }

  /// وثائق المستخدمين المرتبطة بمشروع (projectId مفرد أو projectIds
  /// قائمة/قيمة قديمة). لا يستخدم استعلامًا عامًا على مجموعة users.
  static Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
      usersForProjects(
    CollectionReference<Map<String, dynamic>> users,
    Iterable<String> projectIds,
  ) {
    final Set<String> ids = projectIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet();
    if (ids.isEmpty) {
      return Stream.value(<QueryDocumentSnapshot<Map<String, dynamic>>>[]);
    }

    final List<Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>>> sources =
        <Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>>>[];
    for (final String projectId in ids) {
      sources.add(
        users
            .where('projectId', isEqualTo: projectId)
            .snapshots()
            .map((snapshot) => snapshot.docs),
      );
      sources.add(
        users
            .where('projectIds', arrayContains: projectId)
            .snapshots()
            .map((snapshot) => snapshot.docs),
      );
      // دعم المستخدمين القدامى الذين خُزّنت projectIds لديهم كنص مفرد.
      sources.add(
        users
            .where('projectIds', isEqualTo: projectId)
            .snapshots()
            .map((snapshot) => snapshot.docs),
      );
    }
    final Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>> merged =
        sources.length == 1 ? sources.single : _mergeDocuments(sources);
    return merged.map((documents) {
      final Map<String, QueryDocumentSnapshot<Map<String, dynamic>>> unique =
          <String, QueryDocumentSnapshot<Map<String, dynamic>>>{
        for (final doc in documents) doc.id: doc,
      };
      return unique.values.toList(growable: false);
    });
  }

  static Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
      _documentsForIds(
    CollectionReference<Map<String, dynamic>> collection,
    Set<String> ids, {
    String? field,
    bool documentId = false,
  }) {
    const int chunkSize = 30;
    final List<String> values = ids.toList(growable: false);
    final List<Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>>> streams =
        <Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>>>
            [];

    for (int start = 0; start < values.length; start += chunkSize) {
      final List<String> batch = values
          .skip(start)
          .take(chunkSize)
          .toList(growable: false);
      Query<Map<String, dynamic>> query = collection;
      if (documentId) {
        query = query.where(FieldPath.documentId, whereIn: batch);
      } else {
        query = query.where(field!, whereIn: batch);
      }
      streams.add(
        query.snapshots().map(
              (snapshot) =>
                  snapshot.docs.toList(growable: false),
            ),
      );
    }

    if (streams.isEmpty) {
      return Stream.value(<QueryDocumentSnapshot<Map<String, dynamic>>>[]);
    }
    if (streams.length == 1) return streams.single;
    return _mergeDocuments(streams);
  }

  static Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
      _mergeDocuments(
    List<Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>>> streams,
  ) {
    late final StreamController<
        List<QueryDocumentSnapshot<Map<String, dynamic>>>> controller;
    final List<List<QueryDocumentSnapshot<Map<String, dynamic>>>?> latest =
        List<List<QueryDocumentSnapshot<Map<String, dynamic>>>?>.filled(
      streams.length,
      null,
    );
    final List<StreamSubscription<
            List<QueryDocumentSnapshot<Map<String, dynamic>>>>> subscriptions =
        <StreamSubscription<List<QueryDocumentSnapshot<Map<String, dynamic>>>>>
            [];

    void emitIfReady() {
      if (latest.any((value) => value == null)) return;
      final Map<String, QueryDocumentSnapshot<Map<String, dynamic>>> unique =
          <String, QueryDocumentSnapshot<Map<String, dynamic>>>{};
      for (final batch in latest) {
        for (final doc in batch!) {
          unique[doc.id] = doc;
        }
      }
      controller.add(unique.values.toList(growable: false));
    }

    controller = StreamController<
        List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
      onListen: () {
        for (int index = 0; index < streams.length; index++) {
          final int current = index;
          subscriptions.add(
            streams[current].listen(
              (documents) {
                latest[current] = documents;
                emitIfReady();
              },
              onError: controller.addError,
            ),
          );
        }
      },
      onCancel: () async {
        await Future.wait<void>(
          subscriptions.map((subscription) => subscription.cancel()),
        );
      },
    );
    return controller.stream;
  }
}
