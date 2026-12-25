import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/constants/roles.dart';
import '../../core/services/governorate_scope.dart';
import '../../core/services/sector_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/widgets/app_widgets.dart';

// =============================================================
// جدول القطاعات — يدخله مدير إدارة المشاريع
// =============================================================
// القطاع = المحافظة + المديرية + اسم القطاع (+ كود اختياري).
// ثم يُستدعى في مكانين:
//   1) عند بناء المشروع: يُختار القطاع بعد المحافظة والمديرية،
//      فيُحفظ على المشروع `sectorId`/`sectorName`.
//   2) عند إنشاء حساب ضابط القطاع: يُختار قطاعه، فيُحفظ على
//      المستخدم `sectorId`، ويرى مشاريع ذلك القطاع فقط.
//
// الصفحة مقيَّدة بمحافظة الحساب: مدير إدارة مشاريع صنعاء يرى
// ويضيف قطاعات صنعاء فقط، ولا يستطيع تحويل قطاع إلى محافظة أخرى.
// المشرف الرئيسي العام (بلا محافظة) يرى كل القطاعات ويختار محافظتها.
// =============================================================

class SectorsPage extends StatefulWidget {
  const SectorsPage({super.key});

  @override
  State<SectorsPage> createState() => _SectorsPageState();
}

class _SectorsPageState extends State<SectorsPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final TextEditingController _searchController = TextEditingController();

  GovernorateScope _scope = GovernorateScope.unresolved;
  List<ProjectSector> _sectors = const <ProjectSector>[];
  bool _loading = true;
  String? _error;
  String _search = '';

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() {
      if (!mounted) return;
      setState(() => _search = _searchController.text.trim().toLowerCase());
    });
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool get _canManage =>
      _scope.canSeeAll || _scope.role == AppRoles.projectsDeptManager;

  Future<void> _load() async {
    final GovernorateScope scope = await GovernorateScope.current();
    if (!mounted) return;

    if (!scope.isValid || !(scope.canSeeAll || scope.role == AppRoles.projectsDeptManager)) {
      setState(() {
        _scope = scope;
        _loading = false;
        _error = 'هذه الصفحة لمدير إدارة المشاريع فقط.';
      });
      return;
    }

    try {
      final List<ProjectSector> sectors = await ProjectSectors.listAll(
        governorateId: scope.isScoped ? scope.governorateId : '',
        activeOnly: false,
      );
      if (!mounted) return;
      setState(() {
        _scope = scope;
        _sectors = sectors;
        _loading = false;
        _error = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _scope = scope;
        _loading = false;
        _error = 'تعذر تحميل القطاعات. تحقق من الاتصال والصلاحيات.';
      });
    }
  }

  List<ProjectSector> get _visibleSectors {
    if (_search.isEmpty) return _sectors;
    return _sectors.where((ProjectSector sector) {
      final String text =
          '${sector.name} ${sector.code} ${sector.districtName} ${sector.governorateName} ${sector.officerName}'
              .toLowerCase();
      return text.contains(_search);
    }).toList(growable: false);
  }

  void _message(String text, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: error ? AppColors.danger : AppColors.success,
      ),
    );
  }

  Future<void> _refresh() => _load();

  Future<void> _openForm({ProjectSector? sector}) async {
    final bool? saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _SectorFormDialog(
        scope: _scope,
        existing: sector,
      ),
    );

    if (saved == true) {
      await _load();
      _message(sector == null ? 'تمت إضافة القطاع' : 'تم تعديل القطاع');
    }
  }

  Future<void> _delete(ProjectSector sector) async {
    // لا يُحذف قطاع عليه مشاريع: تُترك المشاريع بلا قطاع فتختفي من
    // ضباط القطاعات بصمت. نطلب النقل أو التعطيل أولًا.
    //
    // الاستعلام بالمحافظة (حقل واحد) ثم تُصفَّى القطاعات في الذاكرة،
    // لأن قاعدة قراءة المشاريع للمدير تشترط مطابقة محافظته.
    final QuerySnapshot<Map<String, dynamic>> used = await _firestore
        .collection('projects')
        .where('governorateId', isEqualTo: sector.governorateId)
        .get();
    final bool hasProjects = used.docs.any(
      (doc) => (doc.data()['sectorId'] ?? '').toString().trim() == sector.id,
    );
    if (hasProjects) {
      _message(
        'لا يمكن حذف «${sector.name}»: عليه مشاريع. انقل المشاريع إلى قطاع '
        'آخر أو عطّل القطاع بدل حذفه.',
        error: true,
      );
      return;
    }

    final bool confirmed = await AppWidgets.showConfirmDialog(
      context: context,
      title: 'حذف القطاع',
      message: 'هل تريد حذف قطاع «${sector.name}»؟',
      confirmText: 'حذف',
      cancelText: 'إلغاء',
      danger: true,
    );
    if (!confirmed || !mounted) return;

    try {
      await _firestore
          .collection(ProjectSectors.collection)
          .doc(sector.id)
          .delete();
      await _load();
      _message('تم حذف القطاع');
    } catch (e) {
      _message('تعذر حذف القطاع: $e', error: true);
    }
  }

  Future<void> _toggle(ProjectSector sector) async {
    try {
      await _firestore
          .collection(ProjectSectors.collection)
          .doc(sector.id)
          .update(<String, dynamic>{
        'active': !sector.active,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      await _load();
      _message(sector.active ? 'تم تعطيل القطاع' : 'تم تفعيل القطاع');
    } catch (e) {
      _message('تعذر تحديث القطاع: $e', error: true);
    }
  }

  Future<void> _logout() async {
    await FirebaseAuth.instance.signOut();
    if (!mounted) return;
    Navigator.of(context).pushNamedAndRemoveUntil('/', (route) => false);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const AppScaffold(
        title: 'القطاعات',
        child: AppLoading(message: 'جاري تحميل القطاعات...'),
      );
    }
    if (_error != null) {
      return AppScaffold(
        title: 'القطاعات',
        child: AppError(message: _error!, onRetry: _refresh),
      );
    }

    final List<ProjectSector> sectors = _visibleSectors;

    return AppScaffold(
      title: 'القطاعات',
      actions: <Widget>[
        IconButton(
          tooltip: 'تسجيل الخروج',
          onPressed: _logout,
          icon: const Icon(Icons.logout),
        ),
      ],
      floatingActionButton: _canManage
          ? FloatingActionButton.extended(
              onPressed: () => _openForm(),
              icon: const Icon(Icons.add_location_alt_outlined),
              label: const Text('إضافة قطاع'),
            )
          : null,
      child: AppPage(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            AppPageHeader(
              title: 'جدول القطاعات',
              subtitle: _scope.isScoped
                  ? 'قطاعات محافظة «${_scope.label}»: كل قطاع يُربط بمديرية، '
                      'ثم يُستدعى عند بناء المشاريع وعند إنشاء ضابط القطاع.'
                  : 'كل قطاعات المحافظات: يُستدعى القطاع عند بناء المشاريع '
                      'وعند إنشاء حساب ضابط القطاع.',
              icon: Icons.map_outlined,
            ),
            AppSpacing.verticalMd,
            AppTextField(
              controller: _searchController,
              label: 'بحث',
              hint: 'اسم القطاع أو الكود أو المديرية أو ضابط القطاع',
              prefixIcon: Icons.search,
            ),
            AppSpacing.verticalMd,
            AppCard(
              color: AppColors.background,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const <Widget>[
                  Icon(Icons.info_outline, color: AppColors.info, size: 20),
                  AppSpacingHorizontal.sm,
                  Expanded(
                    child: Text(
                      'خطوات العمل: أضف القطاع هنا (المحافظة والمديرية والاسم) '
                      '← عند إنشاء المشروع اختر قطاعه ← عند إنشاء حساب ضابط '
                      'القطاع اختر قطاعه ← سيرى الضابط مشاريع قطاعه فقط '
                      'وينشئ مشرف المشروع ويتابع التنفيذ.',
                      style: AppTextStyles.bodySecondary,
                    ),
                  ),
                ],
              ),
            ),
            AppSpacing.verticalLg,
            if (sectors.isEmpty)
              AppCard(
                child: AppEmpty(
                  message: _search.isEmpty
                      ? 'لا توجد قطاعات بعد. اضغط «إضافة قطاع» وأدخل '
                          'المحافظة والمديرية واسم القطاع.'
                      : 'لا توجد نتائج مطابقة للبحث.',
                  icon: Icons.map_outlined,
                ),
              )
            else ...<Widget>[
              Text(
                'القطاعات (${sectors.length})',
                style: AppTextStyles.sectionTitle,
              ),
              AppSpacing.verticalSm,
              ...sectors.map(_sectorCard),
            ],
            AppSpacing.verticalXl,
          ],
        ),
      ),
    );
  }

  Widget _sectorCard(ProjectSector sector) {
    final bool active = sector.active;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.09),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.location_on_outlined,
                      color: AppColors.primary),
                ),
                AppSpacing.horizontalSm,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(sector.displayName,
                          style: AppTextStyles.cardTitle),
                      const SizedBox(height: 4),
                      Text(
                        '${_scope.isScoped ? '' : '${sector.governorateName} — '}'
                        '${sector.districtName.isEmpty ? 'بلا مديرية' : sector.districtName}'
                        '${sector.officerName.isEmpty ? '' : '  |  ضابط القطاع: ${sector.officerName}'}',
                        style: AppTextStyles.bodySecondary,
                      ),
                    ],
                  ),
                ),
                AppStatusBadge(
                  text: active ? 'نشط' : 'معطّل',
                  color: active ? AppColors.success : AppColors.textLight,
                ),
                if (_canManage)
                  PopupMenuButton<String>(
                    onSelected: (String value) {
                      if (value == 'edit') _openForm(sector: sector);
                      if (value == 'toggle') _toggle(sector);
                      if (value == 'delete') _delete(sector);
                    },
                    itemBuilder: (_) => <PopupMenuEntry<String>>[
                      const PopupMenuItem<String>(
                        value: 'edit',
                        child: Text('تعديل القطاع'),
                      ),
                      PopupMenuItem<String>(
                        value: 'toggle',
                        child: Text(active ? 'تعطيل القطاع' : 'تفعيل القطاع'),
                      ),
                      const PopupMenuItem<String>(
                        value: 'delete',
                        child: Text('حذف القطاع'),
                      ),
                    ],
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// =============================================================
// نموذج إضافة/تعديل قطاع
// =============================================================

class _SectorFormDialog extends StatefulWidget {
  const _SectorFormDialog({required this.scope, this.existing});

  final GovernorateScope scope;
  final ProjectSector? existing;

  @override
  State<_SectorFormDialog> createState() => _SectorFormDialogState();
}

class _SectorFormDialogState extends State<_SectorFormDialog> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  late final TextEditingController _nameController;
  late final TextEditingController _codeController;

  String? _governorateId;
  String _governorateName = '';
  String? _districtId;
  String _districtName = '';
  bool _active = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final ProjectSector? existing = widget.existing;
    _nameController = TextEditingController(text: existing?.name ?? '');
    _codeController = TextEditingController(text: existing?.code ?? '');
    _governorateId = existing != null && existing.governorateId.isNotEmpty
        ? existing.governorateId
        : (widget.scope.isScoped ? widget.scope.governorateId : null);
    _governorateName = existing != null && existing.governorateName.isNotEmpty
        ? existing.governorateName
        : (widget.scope.isScoped ? widget.scope.governorateName : '');
    _districtId =
        existing != null && existing.districtId.isNotEmpty ? existing.districtId : null;
    _districtName = existing?.districtName ?? '';
    _active = existing?.active ?? true;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) return;
    if (_governorateId == null || _governorateId!.isEmpty) {
      setState(() => _error = 'اختر المحافظة');
      return;
    }
    if (_districtId == null || _districtId!.isEmpty) {
      setState(() => _error = 'اختر المديرية');
      return;
    }

    final String governorateId = (_governorateId ?? '').trim();
    final String districtId = (_districtId ?? '').trim();

    // اسم المحافظة من وثيقة المحافظة نفسها، لا من نص قديم.
    if (widget.scope.isScoped) {
      _governorateName = widget.scope.governorateName;
    } else if (_governorateName.isEmpty) {
      try {
        final DocumentSnapshot<Map<String, dynamic>> governorate =
            await _firestore.collection('governorates').doc(governorateId).get();
        _governorateName = (governorate.data()?['name'] ?? '').toString().trim();
      } catch (_) {
        _governorateName = '';
      }
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final Map<String, dynamic> data = <String, dynamic>{
        'name': _nameController.text.trim(),
        'code': _codeController.text.trim(),
        'governorateId': governorateId,
        'governorateName': _governorateName,
        'districtId': districtId,
        'districtName': _districtName,
        'active': _active,
        'updatedAt': FieldValue.serverTimestamp(),
      };

      final ProjectSector? existing = widget.existing;
      if (existing == null) {
        data['createdAt'] = FieldValue.serverTimestamp();
        data['createdBy'] = FirebaseAuth.instance.currentUser?.uid;
        await _firestore.collection(ProjectSectors.collection).add(data);
      } else {
        await _firestore
            .collection(ProjectSectors.collection)
            .doc(existing.id)
            .update(data);
      }

      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'تعذر حفظ القطاع: $e';
      });
    }
  }

  Widget _governorateField() {
    if (widget.scope.isScoped) {
      return InputDecorator(
        decoration: const InputDecoration(
          labelText: 'المحافظة',
          prefixIcon: Icon(Icons.location_city),
          border: OutlineInputBorder(),
          isDense: true,
        ),
        child: Text(widget.scope.label),
      );
    }

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _firestore
          .collection('governorates')
          .where('active', isEqualTo: true)
          .snapshots(),
      builder: (context, snapshot) {
        final docs = snapshot.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[];
        return AppDropdown<String>(
          value: _governorateId,
          label: 'المحافظة',
          hint: 'اختر المحافظة',
          prefixIcon: Icons.location_city,
          isExpanded: true,
          items: docs
              .map((doc) => DropdownMenuItem<String>(
                    value: doc.id,
                    child: Text(
                      (doc.data()['name'] ?? '').toString(),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ))
              .toList(),
          onChanged: _saving
              ? null
              : (value) {
                  if (value == null) return;
                  final doc = docs.firstWhere((element) => element.id == value);
                  setState(() {
                    _governorateId = value;
                    _governorateName = (doc.data()['name'] ?? '').toString();
                    _districtId = null;
                    _districtName = '';
                  });
                },
        );
      },
    );
  }

  Widget _districtField() {
    if (_governorateId == null || _governorateId!.isEmpty) {
      return const AppDropdown<String>(
        value: null,
        label: 'المديرية',
        hint: 'اختر المحافظة أولًا',
        prefixIcon: Icons.location_on,
        items: <DropdownMenuItem<String>>[],
        onChanged: null,
      );
    }

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      // استعلام بحقل واحد (المحافظة) ثم تُصفَّى المديريات النشطة في
      // الذاكرة، فلا حاجة إلى فهرس مركّب.
      stream: _firestore
          .collection('districts')
          .where('governorateId', isEqualTo: _governorateId)
          .snapshots(),
      builder: (context, snapshot) {
        final docs = (snapshot.data?.docs ??
                const <QueryDocumentSnapshot<Map<String, dynamic>>>[])
            .where((doc) => doc.data()['active'] != false)
            .toList()
          ..sort((a, b) => (a.data()['name'] ?? '')
              .toString()
              .compareTo((b.data()['name'] ?? '').toString()));

        return AppDropdown<String>(
          value: _districtId,
          label: 'المديرية',
          hint: 'اختر المديرية',
          prefixIcon: Icons.location_on,
          isExpanded: true,
          items: docs
              .map((doc) => DropdownMenuItem<String>(
                    value: doc.id,
                    child: Text(
                      (doc.data()['name'] ?? '').toString(),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ))
              .toList(),
          onChanged: _saving
              ? null
              : (value) {
                  if (value == null) return;
                  final doc = docs.firstWhere((element) => element.id == value);
                  setState(() {
                    _districtId = value;
                    _districtName = (doc.data()['name'] ?? '').toString();
                  });
                },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Text(widget.existing == null ? 'إضافة قطاع' : 'تعديل القطاع'),
        content: SizedBox(
          width: 480,
          child: Form(
            key: _formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  AppTextField(
                    controller: _nameController,
                    label: 'اسم القطاع',
                    hint: 'مثال: قطاع طريق إب',
                    prefixIcon: Icons.map_outlined,
                    validator: (value) => (value == null || value.trim().isEmpty)
                        ? 'أدخل اسم القطاع'
                        : null,
                  ),
                  AppSpacing.verticalSm,
                  AppTextField(
                    controller: _codeController,
                    label: 'كود القطاع (اختياري)',
                    hint: 'مثال: SEC-01',
                    prefixIcon: Icons.qr_code,
                  ),
                  AppSpacing.verticalSm,
                  _governorateField(),
                  AppSpacing.verticalSm,
                  _districtField(),
                  AppSpacing.verticalXs,
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('القطاع نشط'),
                    value: _active,
                    onChanged: _saving
                        ? null
                        : (value) => setState(() => _active = value),
                  ),
                  if (_error != null) ...<Widget>[
                    const SizedBox(height: 8),
                    Text(
                      _error!,
                      style: const TextStyle(color: AppColors.danger, fontSize: 12),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.save),
            label: Text(_saving ? 'جارٍ الحفظ...' : 'حفظ'),
          ),
        ],
      ),
    );
  }
}
