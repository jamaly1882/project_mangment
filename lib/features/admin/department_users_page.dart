import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../../core/constants/roles.dart';
import '../../core/services/governorate_scope.dart';
import '../../core/services/sector_scope.dart';
import '../../core/widgets/app_widgets.dart';

// ============================================================
// صفحة مستخدمي إدارة — «كل إدارة تنشئ مستخدميها»
// ============================================================
//
// قاعدة إنشاء الحسابات المعتمدة (AppRoles.creatableBy):
// • المشرف الرئيسي ينشئ رؤساء الإدارات الثلاثة فقط:
//   مدير إدارة المشاريع، مدير إدارة الحركة، المدير المالي.
// • كل رئيس إدارة ينشئ كل من في إدارته من صفحته:
//   - المشاريع: مدير التكلفة والإنتاج، ضابط القطاع، مشرف المشروع.
//     (مهندس المشروع أُلغي وأُسندت مهامه للمشرف.)
//   - الحركة: مدير المحروقات، مراقب الحركة، مدير الورشة.
//   - المالية: المحاسب (مسؤول السندات والصندوق والقيود).
// • بقية الأدوار لا تنشئ حسابات.
//
// هذه الصفحة واحدة وتُستخدَم للأربع إدارات: تُمرَّر لها
// قائمة الأدوار المسموحة (من creatableBy) فتعرض تبويبًا
// لكل دور: قائمة شاغليه + إنشاء حساب جديد (Firebase Auth
// بتطبيق ثانوي، كما في صفحة المستخدمين السابقة) + التفعيل
// والتعطيل والحذف من النظام.
//
// ربط المشاريع حسب الدور (من AppRoles):
// • المحاسب: مشروع واحد مطلوب (projectId/projectCode/projectName)؛
//   لا يفتح الحساب بلا مشروع.
// • مشرف المشروع ومراقب الحركة: مشاريع متعددة (projectIds).
// • بقية الأدوار: بلا ربط.
//
// ويمكن تغيير الربط بعد الإنشاء من قائمة الحساب ←
// «ربط الحساب بمشروع» (تُحدَّث وثيقة المستخدم فيسري الربط على
// شاشات الدور مباشرة عبر role_route).
//
// Firestore: users/{uid} بنفس حقول النظام الحالية
// (name, username, phone, authEmail, role, projectId(s),
// projectName(s), active, mustChangePassword, createdAt,
// createdBy) — والدور يُكتب بمفتاحه الجديد في الهيكل،
// والحسابات القديمة (supervisor/accountant...) تظهر في
// تبويب دورها الجديد عبر AppRoles.normalize.
// ============================================================

class DepartmentUsersPage extends StatefulWidget {
  const DepartmentUsersPage({
    super.key,
    required this.title,
    required this.roles,
    this.subtitle,
    this.initialRole,
    this.initialProjectId,
    this.initialProjectCode,
    this.initialProjectName,
    this.openAddOnStart = false,
    this.sectorId = '',
    this.sectorName = '',
  });

  /// عنوان الصفحة (مثل: مديرو الإدارات / مستخدمو إدارة الحركة).
  final String title;

  /// الأدوار التي يديرها مستخدم هذه الصفحة (من
  /// [AppRoles.creatableBy] لدور رئيس الإدارة).
  final List<String> roles;

  /// شرح اختياري يظهر أعلى القائمة.
  final String? subtitle;

  final String? initialRole;
  final String? initialProjectId;
  final String? initialProjectCode;
  final String? initialProjectName;
  final bool openAddOnStart;

  /// قطاع المستخدم الحالي عندما يكون ضابط قطاع:
  /// • الحسابات التي ينشئها (مشرفو المشروع) ترث القطاع.
  /// • قوائم المشاريع تُقيَّد بمشاريع القطاع.
  /// فارغ لبقية الأدوار.
  final String sectorId;
  final String sectorName;

  @override
  State<DepartmentUsersPage> createState() =>
      _DepartmentUsersPageState();
}

class _DepartmentUsersPageState extends State<DepartmentUsersPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final TextEditingController _searchController = TextEditingController();

  int _tabIndex = 0;
  String _search = '';

  /// نطاق محافظة المستخدم الحالي.
  ///
  /// كل حساب يُنشأ من هنا يأخذ `governorateId` الخاصة بالمُنشئ تلقائيًا،
  /// فلا يستطيع مدير حركة صنعاء إنشاء مستخدم تابع لمحافظة أخرى — وهذا
  /// نصّ طلب المستخدم: «المستخدمون الذين تحته يكونون محددين لمحافظة صنعاء».
  GovernorateScope _scope = GovernorateScope.unresolved;

  /// قطاعات محافظة المستخدم (لإنشاء ضابط قطاع أو تغيير قطاعه).
  List<ProjectSector> _sectors = const <ProjectSector>[];

  /// مشاريع قطاع المستخدم الحالي (عندما يكون ضابط قطاع).
  Set<String> _sectorProjectIds = <String>{};

  @override
  void initState() {
    super.initState();
    _loadScope();
    if (widget.initialRole != null && widget.roles.isNotEmpty) {
      final idx = widget.roles.indexOf(widget.initialRole!);
      if (idx >= 0) _tabIndex = idx;
    }
  }

  CollectionReference<Map<String, dynamic>> get _users =>
      _firestore.collection('users');

  CollectionReference<Map<String, dynamic>> get _projects =>
      _firestore.collection('projects');

  /// مشاريع محافظة المستخدم فقط (كل المشاريع للمشرف الرئيسي العام).
  ///
  /// حقل واحد (`governorateId`) فلا حاجة لفهرس مركّب.
  /// مشاريع النطاق: محافظة الحساب، أو قطاع ضابط القطاع وحده.
  ///
  /// ضابط القطاع لا يستطيع استعلام المشاريع بحقل المحافظة وحده (قاعدة
  /// القراءة تشترط مطابقة `sectorId`)، فيُستعلم بالقطاع مباشرة.
  Query<Map<String, dynamic>> get _projectScopeQuery {
    final String sectorId = widget.sectorId.trim();
    if (sectorId.isNotEmpty) {
      return _projects.where('sectorId', isEqualTo: sectorId);
    }
    return _scope.projectsQuery(_projects);
  }

  String get _currentRole {
    if (widget.roles.isEmpty) return '';
    final int index =
        _tabIndex.clamp(0, widget.roles.length - 1).toInt();
    return widget.roles[index];
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _showMessage(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? Colors.red : Colors.green,
      ),
    );
  }

  // ==========================================================
  // إنشاء مستخدم Firebase Authentication بتطبيق ثانوي
  // (حتى لا يخرج المنشئ من حسابه) — نفس آلية النظام الحالية.
  // ==========================================================

  Future<UserCredential> _createSecondaryAuthUser({
    required String email,
    required String password,
  }) async {
    final FirebaseApp secondaryApp = await Firebase.initializeApp(
      name: 'usersCreation_${DateTime.now().microsecondsSinceEpoch}',
      options: Firebase.app().options,
    );

    try {
      final FirebaseAuth secondaryAuth =
          FirebaseAuth.instanceFor(app: secondaryApp);
      return await secondaryAuth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
    } finally {
      await secondaryApp.delete();
    }
  }

  String _buildAuthEmail(String username) {
    return '${username.trim()}@users.azal.local';
  }

  /// يُقرأ نطاق المحافظة مرة واحدة؛ تغييره يعني تغيير المستخدم نفسه.
  Future<void> _loadScope() async {
    final GovernorateScope scope = await GovernorateScope.current();
    if (!mounted) return;
    setState(() => _scope = scope);

    // ضابط القطاع: نقيّد مشاريع المشرفين بمشاريع قطاعه، ونعرف مشاريعه
    // لتصفية قائمة المشرفين (من ينشئه هذا الضابط ومن كان مربوطًا بقطاعه).
    if (widget.sectorId.trim().isNotEmpty) {
      try {
        // استعلام بحقل واحد (`sectorId`) يطابق قاعدة القراءة لضابط
        // القطاع، فلا حاجة لفهرس مركّب.
        final QuerySnapshot<Map<String, dynamic>> sectorProjects = await _projects
            .where('sectorId', isEqualTo: widget.sectorId.trim())
            .get();
        if (mounted) {
          setState(() {
            _sectorProjectIds =
                sectorProjects.docs.map((doc) => doc.id).toSet();
          });
        }
      } catch (_) {
        // الفشل يترك القائمة فارغة، فلا تظهر مشاريع خارج القطاع.
      }
    }

    // مدير إدارة المشاريع ينشئ ضباط القطاعات (كل قطاعات محافظته)،
    // وضابط القطاع يحتاج قطاعه فقط لتغيير قطاع مشرفٍ تابعٍ له.
    final String ownSectorId = widget.sectorId.trim();
    if (scope.isScoped &&
        (AppRoles.creatableBy(scope.role).contains(AppRoles.sectorOfficer) ||
            ownSectorId.isNotEmpty)) {
      try {
        final List<ProjectSector> all = await ProjectSectors.listFor(
          governorateId: scope.governorateId,
        );
        final List<ProjectSector> sectors = ownSectorId.isEmpty
            ? all
            : all.where((sector) => sector.id == ownSectorId).toList();
        if (mounted) setState(() => _sectors = sectors);
      } catch (_) {
        // تبقى القائمة فارغة؛ نموذج الإنشاء يوضح أن القطاعات لم تُدخل.
      }
    }

    if (widget.openAddOnStart && widget.roles.isNotEmpty && scope.isValid) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _showAddUserDialog(
          _currentRole,
          initialProjectId: widget.initialProjectId,
          initialProjectCode: widget.initialProjectCode,
          initialProjectName: widget.initialProjectName,
        );
      });
    }
  }

  // ==========================================================
  // Build
  // ==========================================================

  @override
  Widget build(BuildContext context) {
    if (!_scope.isResolved) {
      return Scaffold(
        appBar: AppBar(title: AppBarBrandTitle(widget.title)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (!_scope.isValid) {
      return Scaffold(
        appBar: AppBar(title: AppBarBrandTitle(widget.title)),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'تعذر التحقق من محافظة الحساب. أعد تسجيل الدخول أو راجع المسؤول.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: AppBarBrandTitle(widget.title),
          centerTitle: true,
        ),
        floatingActionButton: widget.roles.isEmpty
            ? null
            : FloatingActionButton.extended(
                onPressed: () => _showAddUserDialog(_currentRole),
                icon: const Icon(Icons.person_add_alt_1),
                label: Text('إضافة ${AppRoles.label(_currentRole)}'),
              ),
        body: widget.roles.isEmpty
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'لا توجد أدوار يمكن لهذا الحساب إنشاءها.',
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            : Column(
                children: <Widget>[
                  if (widget.subtitle != null)
                    Padding(
                      padding:
                          const EdgeInsets.fromLTRB(16, 14, 16, 0),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          widget.subtitle!,
                          style: const TextStyle(color: Colors.black54),
                        ),
                      ),
                    ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 10),
                    child: Row(
                      children: <Widget>[
                        for (int i = 0; i < widget.roles.length; i++)
                          Padding(
                            padding:
                                const EdgeInsetsDirectional.only(end: 6),
                            child: ChoiceChip(
                              label: Text(AppRoles.label(widget.roles[i])),
                              selected: _tabIndex == i,
                              onSelected: (_) =>
                                  setState(() => _tabIndex = i),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: TextField(
                      controller: _searchController,
                      decoration: InputDecoration(
                        hintText: 'بحث بالاسم أو اسم المستخدم أو الهاتف...',
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: _search.isEmpty
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.clear),
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _search = '');
                                },
                              ),
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (value) => setState(
                          () => _search = value.trim().toLowerCase()),
                    ),
                  ),
                  Expanded(child: _usersList()),
                ],
              ),
      ),
    );
  }

  /// معرّفات مشاريع المستخدم من `projectId` و`projectIds` (قائمة أو نص).
  Set<String> _projectIdsOf(Map<String, dynamic> data) {
    final Set<String> ids = <String>{};
    void add(dynamic value) {
      final String id = (value ?? '').toString().trim();
      if (id.isNotEmpty) ids.add(id);
    }

    final dynamic rawList = data['projectIds'];
    if (rawList is Iterable) {
      for (final value in rawList) {
        add(value);
      }
    } else {
      add(rawList);
    }
    add(data['projectId']);
    return ids;
  }

  /// هل يظهر هذا المستخدم في نطاق الصفحة؟
  ///
  /// ضابط القطاع يرى من ينتمي إلى قطاعه صراحةً (`sectorId`) أو من
  /// كان مربوطًا بأحد مشاريع القطاع — ولا يرى مشرفي القطاعات الأخرى.
  bool _inSectorScope(Map<String, dynamic> data) {
    final String sectorId = widget.sectorId.trim();
    if (sectorId.isEmpty) return true;
    final String userSector = (data['sectorId'] ?? '').toString().trim();
    if (userSector.isNotEmpty) return userSector == sectorId;
    return _projectIdsOf(data).intersection(_sectorProjectIds).isNotEmpty;
  }

  Widget _usersList() {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      // حقل المحافظة وحده؛ فلا تظهر حسابات الإدارات الأخرى.
      stream: _scope.usersQuery(_users).snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'تعذر تحميل المستخدمين.\n${snapshot.error}',
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs =
            (snapshot.data?.docs ??
                    <QueryDocumentSnapshot<Map<String, dynamic>>>[])
                .where((doc) {
          final Map<String, dynamic> d = doc.data();
          if (AppRoles.normalize(d['role']?.toString()) !=
              _currentRole) {
            return false;
          }
          if (!_inSectorScope(d)) return false;
          if (_search.isEmpty) return true;
          final String text =
              '${d['name'] ?? ''} ${d['username'] ?? ''} ${d['phone'] ?? ''}'
                  .toLowerCase();
          return text.contains(_search);
        }).toList()
              ..sort((a, b) => (a.data()['name'] ?? '')
                  .toString()
                  .compareTo((b.data()['name'] ?? '').toString()));

        if (docs.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const Icon(Icons.people_outline,
                      size: 52, color: Colors.grey),
                  const SizedBox(height: 12),
                  Text(
                    'لا يوجد «${AppRoles.label(_currentRole)}» بعد',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'اضغط زر الإضافة لإنشاء أول حساب بهذا الدور.',
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 96),
          itemCount: docs.length,
          itemBuilder: (context, index) => _userCard(docs[index]),
        );
      },
    );
  }

  Widget _userCard(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final Map<String, dynamic> d = doc.data();
    final String name = (d['name'] ?? '').toString().trim();
    final String username = (d['username'] ?? '').toString().trim();
    final String phone = (d['phone'] ?? '').toString().trim();
    final bool isActive = d['active'] != false;

    final List<String> projectNames = <String>[
      ...((d['projectNames'] as List?) ?? const <dynamic>[])
          .map((e) => e.toString())
          .where((e) => e.trim().isNotEmpty),
    ];
    final String singleProject = (d['projectName'] ?? '').toString().trim();
    if (projectNames.isEmpty && singleProject.isNotEmpty) {
      projectNames.add(singleProject);
    }

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 5),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor:
              (isActive ? Colors.green : Colors.grey).withValues(alpha: 0.12),
          child: Icon(
            Icons.person_outline,
            color: isActive ? Colors.green : Colors.grey,
          ),
        ),
        title: Text(
          name.isNotEmpty ? name : 'مستخدم بدون اسم',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            'اسم المستخدم: ${username.isEmpty ? '—' : username}'
            '${phone.isEmpty || phone == username ? '' : '  |  الهاتف: $phone'}'
            '${(d['sectorName'] ?? '').toString().trim().isEmpty ? '' : '\nالقطاع: ${(d['sectorName'] ?? '').toString().trim()}'}'
            '${projectNames.isEmpty ? '' : '\nالمشاريع: ${projectNames.join('، ')}'}'
            '${projectNames.isEmpty && AppRoles.bindsSingleProject(_currentRole) ? '\nغير مربوط بمشروع — يرى كل المشاريع' : ''}'
            '${isActive ? '' : '\nالحساب معطّل'}',
          ),
        ),
        isThreeLine: true,
        trailing: PopupMenuButton<String>(
          onSelected: (value) {
            if (value == 'bind') _bindProject(doc, _currentRole);
            if (value == 'sector') _bindSector(doc);
            if (value == 'toggle') _toggleActive(doc);
            if (value == 'delete') _deleteUser(doc);
          },
          itemBuilder: (_) => <PopupMenuEntry<String>>[
            // ضابط القطاع يقدر يعدّل قطاع حسابات قطاعه فقط (قاعدة
            // التحديث تشترط بقاء sectorId كما هو)، لذا لا يظهر الخيار
            // لحسابٍ بلا قطاع عندما يكون العارض ضابط قطاع.
            if ((AppRoles.bindsSector(_currentRole) ||
                    AppRoles.isFieldSupervisor(_currentRole)) &&
                (widget.sectorId.trim().isEmpty ||
                    (d['sectorId'] ?? '').toString().trim() ==
                        widget.sectorId.trim()))
              const PopupMenuItem<String>(
                value: 'sector',
                child: Text('تحديد قطاع الحساب'),
              ),
            if (AppRoles.bindsSingleProject(_currentRole) ||
                AppRoles.bindsMultipleProjects(_currentRole))
              PopupMenuItem(
                value: 'bind',
                child: Text(
                  AppRoles.bindsSingleProject(_currentRole)
                      ? 'ربط الحساب بمشروع'
                      : 'ربط الحساب بمشاريع',
                ),
              ),
            PopupMenuItem(
              value: 'toggle',
              child: Text(isActive ? 'تعطيل الحساب' : 'تفعيل الحساب'),
            ),
            const PopupMenuItem(
              value: 'delete',
              child: Text('حذف من النظام'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _toggleActive(
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
  ) async {
    final bool isActive = doc.data()['active'] != false;
    try {
      await _users.doc(doc.id).update(<String, dynamic>{
        'active': !isActive,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      _showMessage(isActive ? 'تم تعطيل الحساب' : 'تم تفعيل الحساب');
    } catch (error) {
      _showMessage('تعذر تحديث حالة الحساب: $error', error: true);
    }
  }

  Future<void> _deleteUser(
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
  ) async {
    final String name = (doc.data()['name'] ?? '').toString();
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('حذف المستخدم من النظام'),
          content: Text(
            'سيُحذف «$name» (${AppRoles.label(_currentRole)}) من قائمة '
            'مستخدمي النظام ولن يستطيع تسجيل الدخول.\n\n'
            'ملاحظة: يبقى حساب الدخول في Firebase Authentication، '
            'فلا يمكن إعادة استخدام اسم المستخدم نفسه لحساب جديد.',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('حذف'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;
    try {
      await _users.doc(doc.id).delete();
      _showMessage('تم حذف المستخدم من النظام');
    } catch (error) {
      _showMessage('تعذر حذف المستخدم: $error', error: true);
    }
  }

  // ==========================================================
  // ربط حساب قائم بمشروع (أو بمشاريع)
  // ==========================================================
  //
  // الربط يُكتب في `users/{uid}` بنفس حقول الإنشاء
  // (projectId/projectCode/projectName للمشروع الواحد،
  // وprojectIds/projectNames للمشاريع المتعددة)، فيقرأه
  // التوجيه في role_route ويقيّد شاشات الدور بمشروعه.
  //
  // المحاسب (project_accountant) يُربط بمشروع واحد إلزاميًا؛
  // لا يوجد خيار «كل مشاريع الوحدة» حتى لا يتجاوز المحافظة والإسناد.

  Future<void> _bindProject(
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
    String role,
  ) async {
    final bool single = AppRoles.bindsSingleProject(role);
    final bool multi = AppRoles.bindsMultipleProjects(role);
    if (!single && !multi) return;

    final Map<String, dynamic> data = doc.data();

    String selectedId = (data['projectId'] ?? '').toString().trim();
    String selectedCode = (data['projectCode'] ?? '').toString().trim();
    String selectedName = (data['projectName'] ?? '').toString().trim();

    final List<String> ids = <String>[];
    final List<String> names = <String>[];

    final dynamic rawIds = data['projectIds'];
    final dynamic rawNames = data['projectNames'];
    final List<dynamic> nameList = rawNames is Iterable
        ? rawNames.toList()
        : <dynamic>[rawNames];

    if (rawIds is Iterable) {
      final List<dynamic> idList = rawIds.toList();
      for (int i = 0; i < idList.length; i++) {
        final String id = (idList[i] ?? '').toString().trim();
        if (id.isEmpty) continue;
        ids.add(id);
        names.add(
          i < nameList.length ? (nameList[i] ?? '').toString().trim() : '',
        );
      }
    }

    final String userLabel = (data['name'] ?? '').toString().trim().isEmpty
        ? (data['username'] ?? '').toString()
        : (data['name'] ?? '').toString();

    bool loading = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return Directionality(
              textDirection: TextDirection.rtl,
              child: AlertDialog(
                title: Text(
                  single ? 'ربط $userLabel بمشروع' : 'ربط $userLabel بمشاريع',
                ),
                content: SizedBox(
                  width: 520,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text(
                        single
                            ? 'يقتصر عمل ${AppRoles.label(role)} على '
                                'سندات وقيود وصندوق المشروع المختار.'
                            : 'يعمل ${AppRoles.label(role)} على المشاريع '
                                'المختارة فقط.',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.black54,
                        ),
                      ),
                      const SizedBox(height: 14),
                      if (single)
                        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                          stream: _projectScopeQuery.snapshots(),
                          builder: (context, snapshot) {
                            final docs = _sortedProjects(
                              snapshot.data,
                              sectorId: widget.sectorId,
                            );
                            final bool hasSelected = selectedId.isNotEmpty &&
                                docs.any((d) => d.id == selectedId);
                            final String? initialValue =
                                hasSelected ? selectedId : null;

                            return DropdownButtonFormField<String>(
                              key: ValueKey<String>(
                                'bind-project-$selectedId-${docs.length}',
                              ),
                              initialValue: initialValue,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'المشروع',
                                border: OutlineInputBorder(),
                                isDense: true,
                                prefixIcon:
                                    Icon(Icons.apartment_outlined),
                              ),
                              hint: const Text('اختر المشروع'),
                              items: <DropdownMenuItem<String>>[
                                ...docs.map(
                                  (d) => DropdownMenuItem<String>(
                                    value: d.id,
                                    child: Text(
                                      _projectLabel(d.data()),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                              ],
                              onChanged: loading
                                  ? null
                                  : (String? value) {
                                      if (value == null) return;
                                      setDialogState(() {
                                        if (value.isEmpty) {
                                          selectedId = '';
                                          selectedCode = '';
                                          selectedName = '';
                                          return;
                                        }
                                        final selected = docs
                                            .firstWhere((d) => d.id == value);
                                        selectedId = value;
                                        selectedCode =
                                            (selected.data()['code'] ?? '')
                                                .toString()
                                                .trim();
                                        selectedName =
                                            (selected.data()['name'] ?? '')
                                                .toString();
                                      });
                                    },
                            );
                          },
                        ),
                      if (multi)
                        _multiProjectsField(
                          sectorId: widget.sectorId,
                          selectedProjectIds: ids,
                          onToggle: (id, name, selected) {
                            setDialogState(() {
                              if (selected) {
                                if (!ids.contains(id)) {
                                  ids.add(id);
                                  names.add(name);
                                }
                              } else {
                                final int index = ids.indexOf(id);
                                if (index >= 0) {
                                  ids.removeAt(index);
                                  if (index < names.length) {
                                    names.removeAt(index);
                                  }
                                }
                              }
                            });
                          },
                        ),
                    ],
                  ),
                ),
                actions: <Widget>[
                  TextButton(
                    onPressed: loading
                        ? null
                        : () => Navigator.pop(dialogContext),
                    child: const Text('إلغاء'),
                  ),
                  FilledButton.icon(
                    onPressed: loading
                        ? null
                        : () async {
                            if (single && selectedId.isEmpty) {
                              _showMessage('اختر المشروع', error: true);
                              return;
                            }
                            if (multi && ids.isEmpty) {
                              _showMessage(
                                'اختر مشروعًا واحدًا على الأقل',
                                error: true,
                              );
                              return;
                            }

                            final List<String> finalIds = single
                                ? (selectedId.isEmpty
                                    ? <String>[]
                                    : <String>[selectedId])
                                : List<String>.of(ids);
                            final List<String> finalNames = single
                                ? (selectedName.isEmpty
                                    ? <String>[]
                                    : <String>[selectedName])
                                : List<String>.of(names);

                            setDialogState(() => loading = true);
                            try {
                              await _users.doc(doc.id).update(
                                <String, dynamic>{
                                  'projectId': finalIds.isEmpty
                                      ? ''
                                      : finalIds.first,
                                  'projectCode': single ? selectedCode : '',
                                  'projectName': finalNames.isEmpty
                                      ? ''
                                      : finalNames.first,
                                  'projectIds': finalIds,
                                  'projectNames': finalNames,
                                  'updatedAt':
                                      FieldValue.serverTimestamp(),
                                },
                              );
                              loading = false;
                              if (dialogContext.mounted) {
                                Navigator.pop(dialogContext);
                              }
                              _showMessage(
                                finalIds.isEmpty
                                    ? 'تم فصل الحساب عن المشاريع'
                                    : 'تم ربط الحساب بالمشروع',
                              );
                            } catch (error) {
                              setDialogState(() => loading = false);
                              _showMessage(
                                'تعذر ربط الحساب: $error',
                                error: true,
                              );
                            }
                          },
                    icon: loading
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.link),
                    label: Text(loading ? 'جارٍ الحفظ...' : 'حفظ الربط'),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  // ==========================================================
  // تحديد قطاع الحساب (ضابط القطاع أو مشرف المشروع)
  // ==========================================================
  // تغيير القطاع يحدّث وثيقة المستخدم (sectorId/sectorName ومديرية
  // القطاع). وإذا كان الحساب ضابط قطاع يسجّل اسمه على وثيقة القطاع
  // الجديد ويمسحه من القطاع السابق، حتى يبقى جدول القطاعات صادقًا.
  // ==========================================================

  Future<void> _bindSector(
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
  ) async {
    if (_sectors.isEmpty) {
      _showMessage(
        'لا توجد قطاعات في محافظتك. يُدخلها مدير إدارة المشاريع من صفحة '
        '«القطاعات» أولًا.',
        error: true,
      );
      return;
    }

    final Map<String, dynamic> data = doc.data();
    final String previousSectorId =
        (data['sectorId'] ?? '').toString().trim();
    // سجل «ضابط القطاع» على وثيقة القطاع يخص ضباط القطاعات فقط،
    // ولا يُكتب فيه اسم مشرف المشروع عند إسناد قطاعه.
    final bool targetIsSectorOfficer =
        AppRoles.bindsSector(data['role']?.toString());
    final String userLabel = ((data['name'] ?? '').toString().trim().isEmpty
            ? (data['username'] ?? '').toString()
            : (data['name'] ?? '').toString());

    String? selectedSectorId =
        _sectors.any((sector) => sector.id == previousSectorId)
            ? previousSectorId
            : null;
    bool loading = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return Directionality(
              textDirection: TextDirection.rtl,
              child: AlertDialog(
                title: Text('تحديد قطاع $userLabel'),
                content: SizedBox(
                  width: 480,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      const Text(
                        'ضابط القطاع يرى مشاريع قطاعه فقط وينشئ مشرف '
                        'المشروع لمشاريع ذلك القطاع.',
                        style: TextStyle(fontSize: 12, color: Colors.black54),
                      ),
                      const SizedBox(height: 14),
                      DropdownButtonFormField<String>(
                        key: ValueKey<String?>('bind-sector-$selectedSectorId'),
                        initialValue: selectedSectorId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'القطاع',
                          border: OutlineInputBorder(),
                          isDense: true,
                          prefixIcon: Icon(Icons.map_outlined),
                        ),
                        hint: const Text('اختر القطاع'),
                        items: _sectors
                            .map(
                              (sector) => DropdownMenuItem<String>(
                                value: sector.id,
                                child: Text(
                                  sector.fullLabel,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: loading
                            ? null
                            : (value) => setDialogState(
                                  () => selectedSectorId = value,
                                ),
                      ),
                    ],
                  ),
                ),
                actions: <Widget>[
                  TextButton(
                    onPressed: loading
                        ? null
                        : () => Navigator.pop(dialogContext),
                    child: const Text('إلغاء'),
                  ),
                  FilledButton.icon(
                    onPressed: loading
                        ? null
                        : () async {
                            ProjectSector? sector;
                            for (final ProjectSector element in _sectors) {
                              if (element.id == selectedSectorId) {
                                sector = element;
                                break;
                              }
                            }
                            if (sector == null) {
                              _showMessage('اختر القطاع', error: true);
                              return;
                            }

                            setDialogState(() => loading = true);
                            try {
                              await _users.doc(doc.id).update(
                                <String, dynamic>{
                                  ...SectorFields.of(
                                    sectorId: sector.id,
                                    sectorName: sector.name,
                                    districtId: sector.districtId,
                                    districtName: sector.districtName,
                                  ),
                                  'updatedAt': FieldValue.serverTimestamp(),
                                },
                              );

                              if (targetIsSectorOfficer) {
                                try {
                                  await FirebaseFirestore.instance
                                      .collection(ProjectSectors.collection)
                                      .doc(sector.id)
                                      .set(
                                    <String, dynamic>{
                                      'officerId': doc.id,
                                      'officerName': userLabel,
                                      'updatedAt':
                                          FieldValue.serverTimestamp(),
                                    },
                                    SetOptions(merge: true),
                                  );
                                  if (previousSectorId.isNotEmpty &&
                                      previousSectorId != sector.id) {
                                    await FirebaseFirestore.instance
                                        .collection(ProjectSectors.collection)
                                        .doc(previousSectorId)
                                        .set(
                                      <String, dynamic>{
                                        'officerId': '',
                                        'officerName': '',
                                        'updatedAt':
                                            FieldValue.serverTimestamp(),
                                      },
                                      SetOptions(merge: true),
                                    );
                                  }
                                } catch (e) {
                                  debugPrint(
                                    'تعذر تحديث ضابط القطاع على وثيقة القطاع: $e',
                                  );
                                }
                              }

                              loading = false;
                              if (dialogContext.mounted) {
                                Navigator.pop(dialogContext);
                              }
                              _showMessage('تم تحديد قطاع الحساب');
                            } catch (error) {
                              setDialogState(() => loading = false);
                              _showMessage(
                                'تعذر تحديد القطاع: $error',
                                error: true,
                              );
                            }
                          },
                    icon: loading
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.link),
                    label: Text(loading ? 'جارٍ الحفظ...' : 'حفظ القطاع'),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  // ==========================================================
  // إنشاء حساب جديد بدور محدد
  // ==========================================================

  Future<void> _showAddUserDialog(
    String role, {
    String? initialProjectId,
    String? initialProjectCode,
    String? initialProjectName,
  }) async {
    final GlobalKey<FormState> formKey = GlobalKey<FormState>();
    final TextEditingController nameController = TextEditingController();
    final TextEditingController usernameController =
        TextEditingController();
    final TextEditingController passwordController =
        TextEditingController();
    final TextEditingController phoneController = TextEditingController();

    final bool singleProject = AppRoles.bindsSingleProject(role);
    final bool multiProjects = AppRoles.bindsMultipleProjects(role);

    // ضابط القطاع يُنشأ بقطاع محدد، والمشرف الذي ينشئه الضابط يرث قطاعه.
    final bool sectorOfficer = AppRoles.bindsSector(role);
    final bool inheritedSector = widget.sectorId.trim().isNotEmpty;

    String? selectedSectorId = inheritedSector ? widget.sectorId.trim() : null;
    String selectedSectorName =
        inheritedSector ? widget.sectorName.trim() : '';
    String selectedSectorDistrictId = '';
    String selectedSectorDistrictName = '';

    String? selectedProjectId =
        (initialProjectId != null && initialProjectId.trim().isNotEmpty)
            ? initialProjectId.trim()
            : null;
    String selectedProjectName = (initialProjectName ?? '').trim();
    String selectedProjectCode = (initialProjectCode ?? '').trim();
    List<String> selectedProjectIds = <String>[];
    List<String> selectedProjectNames = <String>[];

    bool active = true;
    bool obscurePassword = true;
    bool loading = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return Directionality(
              textDirection: TextDirection.rtl,
              child: AlertDialog(
                title: Text('إضافة ${AppRoles.label(role)}'),
                content: SizedBox(
                  width: 560,
                  child: Form(
                    key: formKey,
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Text(
                            AppRoles.duties(role),
                            style: const TextStyle(
                                fontSize: 12, color: Colors.black54),
                          ),
                          const SizedBox(height: 14),
                          _field(
                            controller: nameController,
                            label: 'الاسم الكامل',
                            required: true,
                            icon: Icons.person_outline,
                          ),
                          _field(
                            controller: usernameController,
                            label: 'اسم المستخدم (للدخول)',
                            required: true,
                            icon: Icons.alternate_email,
                            validator: (value) {
                              final String v = (value ?? '').trim();
                              if (v.isEmpty) return 'اسم المستخدم مطلوب';
                              // اسم المستخدم يصبح بريد الدخول
                              // (username@users.azal.local) لذا لا يقبل
                              // إلا الأحرف اللاتينية والأرقام.
                              if (!RegExp(r'^[A-Za-z0-9._-]+$')
                                  .hasMatch(v)) {
                                return 'أحرف إنجليزية وأرقام فقط (يسمح بـ . _ -)';
                              }
                              return null;
                            },
                          ),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: TextFormField(
                              controller: passwordController,
                              obscureText: obscurePassword,
                              decoration: InputDecoration(
                                labelText: 'كلمة السر *',
                                border: const OutlineInputBorder(),
                                isDense: true,
                                prefixIcon:
                                    const Icon(Icons.lock_outline),
                                suffixIcon: IconButton(
                                  icon: Icon(obscurePassword
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined),
                                  onPressed: () => setDialogState(() =>
                                      obscurePassword = !obscurePassword),
                                ),
                              ),
                              validator: (value) {
                                final String v = value ?? '';
                                if (v.isEmpty) return 'كلمة السر مطلوبة';
                                if (v.length < 6) {
                                  return '6 أحرف على الأقل';
                                }
                                return null;
                              },
                            ),
                          ),
                          _field(
                            controller: phoneController,
                            label: 'رقم الهاتف (اختياري)',
                            icon: Icons.phone_outlined,
                            keyboardType: TextInputType.phone,
                          ),
                          if (inheritedSector)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: InputDecorator(
                                decoration: const InputDecoration(
                                  labelText: 'القطاع',
                                  prefixIcon: Icon(Icons.map_outlined),
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                child: Text(
                                  widget.sectorName.trim().isEmpty
                                      ? widget.sectorId
                                      : widget.sectorName,
                                ),
                              ),
                            ),
                          if (sectorOfficer && !inheritedSector)
                            if (_sectors.isEmpty)
                              const Padding(
                                padding: EdgeInsets.only(bottom: 12),
                                child: Text(
                                  'لا توجد قطاعات في محافظتك. يُدخلها مدير '
                                  'إدارة المشاريع من صفحة «القطاعات» أولًا، '
                                  'ثم تُحدَّد هنا عند إنشاء ضابط القطاع.',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.black54,
                                  ),
                                ),
                              )
                            else
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: DropdownButtonFormField<String>(
                                  key: ValueKey<String?>(
                                    'sector-$selectedSectorId',
                                  ),
                                  initialValue: selectedSectorId,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'القطاع *',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                    prefixIcon: Icon(Icons.map_outlined),
                                  ),
                                  hint: const Text('اختر القطاع'),
                                  items: _sectors
                                      .map(
                                        (sector) => DropdownMenuItem<String>(
                                          value: sector.id,
                                          child: Text(
                                            sector.fullLabel,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      )
                                      .toList(),
                                  onChanged: loading
                                      ? null
                                      : (value) {
                                          if (value == null) return;
                                          final ProjectSector sector =
                                              _sectors.firstWhere(
                                            (element) => element.id == value,
                                          );
                                          setDialogState(() {
                                            selectedSectorId = sector.id;
                                            selectedSectorName = sector.name;
                                            selectedSectorDistrictId =
                                                sector.districtId;
                                            selectedSectorDistrictName =
                                                sector.districtName;
                                          });
                                        },
                                ),
                              ),
                          if (singleProject)
                            _singleProjectField(
                              sectorId: widget.sectorId,
                              selectedProjectId: selectedProjectId,
                              onChanged: (id, code, name) {
                                setDialogState(() {
                                  selectedProjectId = id;
                                  selectedProjectName = name;
                                  selectedProjectCode = code;
                                });
                              },
                            ),
                          if (multiProjects)
                            _multiProjectsField(
                              sectorId: widget.sectorId,
                              selectedProjectIds: selectedProjectIds,
                              onToggle: (id, name, selected) {
                                setDialogState(() {
                                  if (selected) {
                                    if (!selectedProjectIds.contains(id)) {
                                      selectedProjectIds =
                                          <String>[...selectedProjectIds, id];
                                      selectedProjectNames = <String>[
                                        ...selectedProjectNames,
                                        name
                                      ];
                                    }
                                  } else {
                                    final int i =
                                        selectedProjectIds.indexOf(id);
                                    selectedProjectIds = <String>[
                                      ...selectedProjectIds
                                    ]..remove(id);
                                    if (i >= 0 &&
                                        i < selectedProjectNames.length) {
                                      selectedProjectNames = <String>[
                                        ...selectedProjectNames
                                      ]..removeAt(i);
                                    }
                                  }
                                });
                              },
                            ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('الحساب مفعّل'),
                            value: active,
                            onChanged: loading
                                ? null
                                : (value) =>
                                    setDialogState(() => active = value),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                actions: <Widget>[
                  TextButton(
                    onPressed: loading
                        ? null
                        : () => Navigator.pop(dialogContext),
                    child: const Text('إلغاء'),
                  ),
                  FilledButton.icon(
                    onPressed: loading
                        ? null
                        : () async {
                            if (!formKey.currentState!.validate()) return;
                            if (singleProject &&
                                (selectedProjectId == null ||
                                    selectedProjectId!.isEmpty)) {
                              _showMessage(
                                role == AppRoles.projectAccountant
                                    ? 'اختر المشروع الذي يحاسب عليه '
                                        '${AppRoles.label(role)}'
                                    : 'اختر المشروع الذي سيديره '
                                        '${AppRoles.label(role)}',
                                error: true,
                              );
                              return;
                            }
                            if (multiProjects &&
                                selectedProjectIds.isEmpty) {
                              _showMessage(
                                'اختر مشروعًا واحدًا على الأقل',
                                error: true,
                              );
                              return;
                            }
                            if (sectorOfficer &&
                                !inheritedSector &&
                                (selectedSectorId == null ||
                                    selectedSectorId!.isEmpty)) {
                              _showMessage(
                                'اختر قطاع ضابط القطاع من جدول القطاعات',
                                error: true,
                              );
                              return;
                            }

                            final String name =
                                nameController.text.trim();
                            final String username =
                                usernameController.text.trim();
                            final String password =
                                passwordController.text;
                            final String phone =
                                phoneController.text.trim();
                            final String authEmail =
                                _buildAuthEmail(username);
                            final String singleId =
                                selectedProjectId ?? '';
                            final List<String> finalProjectIds =
                                singleProject
                                    ? <String>[singleId]
                                    : List<String>.of(selectedProjectIds);
                            final List<String> finalProjectNames =
                                singleProject
                                    ? <String>[selectedProjectName]
                                    : List<String>.of(selectedProjectNames);

                            if (!_scope.isValid ||
                                (AppRoles.isGovernorateScoped(role) &&
                                    !_scope.isScoped)) {
                              _showMessage(
                                'تعذر التحقق من محافظة الحساب؛ لم يتم إنشاء المستخدم.',
                                error: true,
                              );
                              return;
                            }

                            setDialogState(() => loading = true);
                            try {
                              final UserCredential credential =
                                  await _createSecondaryAuthUser(
                                email: authEmail,
                                password: password,
                              );
                              final User? firebaseUser = credential.user;
                              if (firebaseUser == null) {
                                throw Exception('فشل إنشاء حساب المستخدم');
                              }

                              await _users.doc(firebaseUser.uid).set(
                                <String, dynamic>{
                                  'name': name,
                                  'username': username,
                                  'phone':
                                      phone.isEmpty ? username : phone,
                                  'authEmail': authEmail,
                                  'role': role,
                                  if (singleProject)
                                    'projectId': singleId,
                                  if (singleProject)
                                    'projectName': selectedProjectName,
                                  if (singleProject)
                                    'projectCode': selectedProjectCode,
                                  'projectIds': finalProjectIds,
                                  'projectNames': finalProjectNames,
                                  // قطاع ضابط القطاع، أو قطاع المشرف
                                  // الذي ينشئه ضابط القطاع (يورَّث).
                                  if (sectorOfficer && !inheritedSector)
                                    ...SectorFields.of(
                                      sectorId: selectedSectorId ?? '',
                                      sectorName: selectedSectorName,
                                      districtId: selectedSectorDistrictId,
                                      districtName:
                                          selectedSectorDistrictName,
                                    ),
                                  if (inheritedSector)
                                    // المشرف يرث قطاع الضابط ومديرية
                                    // القطاع نفسها (لا مشروع آخر).
                                    ...SectorFields.of(
                                      sectorId: widget.sectorId,
                                      sectorName: widget.sectorName,
                                      districtId: _scope.districtId,
                                      districtName: _scope.districtName,
                                    ),
                                  // قيد المحافظة: يورَّث من المُنشئ تلقائيًا
                                  // فلا يمكن إنشاء مستخدم لمحافظة أخرى.
                                  ...GovernorateFields.of(_scope),
                                  'active': active,
                                  'mustChangePassword': true,
                                  'createdAt':
                                      FieldValue.serverTimestamp(),
                                  'createdBy': FirebaseAuth
                                      .instance.currentUser?.uid,
                                },
                              );

                              // يُسجَّل اسم ضابط القطاع على وثيقة القطاع
                              // ليظهر في جدول القطاعات (أفضل جهد).
                              if (sectorOfficer &&
                                  !inheritedSector &&
                                  (selectedSectorId ?? '').isNotEmpty) {
                                try {
                                  await FirebaseFirestore.instance
                                      .collection(ProjectSectors.collection)
                                      .doc(selectedSectorId)
                                      .set(
                                    <String, dynamic>{
                                      'officerId': firebaseUser.uid,
                                      'officerName': name,
                                      'updatedAt':
                                          FieldValue.serverTimestamp(),
                                    },
                                    SetOptions(merge: true),
                                  );
                                } catch (e) {
                                  debugPrint(
                                    'تعذر تسجيل ضابط القطاع على وثيقة القطاع: $e',
                                  );
                                }
                              }

                              // لا setDialogState بعد إغلاق الحوار
                              // (نفس ملاحظة صفحة المستخدمين السابقة).
                              loading = false;
                              if (dialogContext.mounted) {
                                Navigator.pop(dialogContext);
                              }
                              _showMessage(
                                'تم إنشاء حساب ${AppRoles.label(role)} بنجاح',
                              );
                            } on FirebaseAuthException catch (e) {
                              setDialogState(() => loading = false);
                              String message =
                                  'حدث خطأ أثناء إنشاء حساب Firebase';
                              if (e.code == 'email-already-in-use') {
                                message =
                                    'اسم المستخدم موجود بالفعل في نظام الدخول';
                              } else if (e.code == 'weak-password') {
                                message = 'كلمة المرور ضعيفة';
                              } else if (e.code == 'invalid-email') {
                                message = 'بيانات حساب الدخول غير صحيحة';
                              } else if (e.message != null) {
                                message = e.message!;
                              }
                              _showMessage(message, error: true);
                            } catch (error) {
                              setDialogState(() => loading = false);
                              _showMessage(
                                'تعذر إنشاء الحساب: $error',
                                error: true,
                              );
                            }
                          },
                    icon: loading
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.person_add_alt_1),
                    label: Text(loading ? 'جارٍ الإنشاء...' : 'إنشاء الحساب'),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    nameController.dispose();
    usernameController.dispose();
    passwordController.dispose();
    phoneController.dispose();
  }

  Widget _field({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    bool required = false,
    TextInputType keyboardType = TextInputType.text,
    String? Function(String? value)? validator,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: controller,
        keyboardType: keyboardType,
        decoration: InputDecoration(
          labelText: required ? '$label *' : label,
          border: const OutlineInputBorder(),
          isDense: true,
          prefixIcon: Icon(icon),
        ),
        validator: validator ??
            (required
                ? (value) =>
                    (value == null || value.trim().isEmpty)
                        ? 'هذا الحقل مطلوب'
                        : null
                : null),
      ),
    );
  }

  // ==========================================================
  // اختيار مشروع واحد (المحاسب) / مشاريع
  // متعددة (مشرف المشروع ومراقب الحركة) من مشاريع النظام.
  // ==========================================================

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _sortedProjects(
    QuerySnapshot<Map<String, dynamic>>? snapshot, {
    String sectorId = '',
  }) {
    // المشاريع النشطة فقط (كما في صفحة المستخدمين السابقة)،
    // وفرز محلي بالاسم دون فهارس مركبة. ضابط القطاع يرى مشاريع
    // قطاعه فقط حتى لا يربط مشرفًا بمشروع خارج قطاعه.
    final String sector = sectorId.trim();
    final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs =
        (snapshot?.docs ??
                <QueryDocumentSnapshot<Map<String, dynamic>>>[])
            .where((d) => (d.data()['status'] ?? 'active') == 'active')
            .where((d) =>
                sector.isEmpty ||
                (d.data()['sectorId'] ?? '').toString().trim() == sector)
            .toList()
          ..sort((a, b) => (a.data()['name'] ?? '')
              .toString()
              .compareTo((b.data()['name'] ?? '').toString()));
    return docs;
  }

  String _projectLabel(Map<String, dynamic> data) {
    final String name = (data['name'] ?? '').toString().trim();
    final String code = (data['code'] ?? '').toString().trim();
    if (code.isNotEmpty && name.isNotEmpty) return '$code — $name';
    if (name.isNotEmpty) return name;
    if (code.isNotEmpty) return code;
    return 'مشروع بدون اسم';
  }

  Widget _singleProjectField({
    required String? selectedProjectId,
    required void Function(String id, String code, String name) onChanged,
    String sectorId = '',
  }) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _projectScopeQuery.snapshots(),
      builder: (context, snapshot) {
        final docs = _sortedProjects(snapshot.data, sectorId: sectorId);
        final bool hasSelected = selectedProjectId != null &&
            docs.any((d) => d.id == selectedProjectId);
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: DropdownButtonFormField<String>(
            key: ValueKey<String?>('dept-project-$selectedProjectId'),
            initialValue: hasSelected ? selectedProjectId : null,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'المشروع *',
              border: OutlineInputBorder(),
              isDense: true,
              prefixIcon: Icon(Icons.apartment_outlined),
            ),
            hint: const Text('اختر المشروع برقمه'),
            items: docs
                .map(
                  (d) => DropdownMenuItem<String>(
                    value: d.id,
                    child: Text(
                      _projectLabel(d.data()),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                )
                .toList(),
            onChanged: (String? value) {
              if (value == null) return;
              final doc = docs.firstWhere((d) => d.id == value);
              onChanged(
                value,
                (doc.data()['code'] ?? '').toString().trim(),
                (doc.data()['name'] ?? '').toString(),
              );
            },
            validator: (String? value) =>
                (value == null || value.isEmpty) ? 'اختر المشروع' : null,
          ),
        );
      },
    );
  }

  Widget _multiProjectsField({
    required List<String> selectedProjectIds,
    required void Function(String id, String name, bool selected) onToggle,
    String sectorId = '',
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InputDecorator(
        decoration: const InputDecoration(
          labelText: 'المشاريع *',
          border: OutlineInputBorder(),
          isDense: true,
        ),
        child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _projectScopeQuery.snapshots(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData) {
              return const Text('جاري تحميل المشاريع...');
            }
            final docs = _sortedProjects(snapshot.data, sectorId: sectorId);
            if (docs.isEmpty) {
              return const Text('لا توجد مشاريع متاحة لهذا القطاع بعد');
            }
            return ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 200),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        selectedProjectIds.isEmpty
                            ? 'اختر مشروعًا واحدًا على الأقل'
                            : 'تم اختيار ${selectedProjectIds.length} مشروع',
                        style: const TextStyle(
                            fontSize: 12, color: Colors.black54),
                      ),
                    ),
                    ...docs.map(
                      (d) => CheckboxListTile(
                        dense: true,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: Text(_projectLabel(d.data())),
                        value: selectedProjectIds.contains(d.id),
                        onChanged: (bool? value) => onToggle(
                          d.id,
                          (d.data()['name'] ?? '').toString(),
                          value == true,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
