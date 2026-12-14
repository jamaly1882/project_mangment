import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/constants/previous_prices.dart';
import '../../core/services/governorate_scope.dart';
import '../../core/services/project_cost_sync.dart';
import '../../core/services/unit_analysis_seed.dart';
import '../../core/services/project_team.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/costs.dart';
import '../../core/widgets/app_widgets.dart';
import '../../core/constants/roles.dart';
import 'item_details_page.dart';

class AddItemPage extends StatefulWidget {
  final String projectId;

  const AddItemPage({
    super.key,
    required this.projectId,
  });

  @override
  State<AddItemPage> createState() => _AddItemPageState();
}

class _AddItemPageState extends State<AddItemPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  final TextEditingController _codeController = TextEditingController();
  final TextEditingController _customItemNameController =
      TextEditingController();
  final TextEditingController _quantityController = TextEditingController();
  final TextEditingController _durationController = TextEditingController();

  String? _projectName;
  String? _projectGovernorateId;
  String _projectGovernorateName = '';
  bool _projectLoaded = false;

  bool get _isSanaaProject =>
      GovernorateNames.isSanaa(_projectGovernorateName);

  /// التكاليف التي حددها مسؤول النظام للمشروع (للمقارنة فقط).
  Map<String, double> _projectPlannedCosts = <String, double>{};
  double _projectPlannedTotal = 0;

  String? _selectedItemDefinitionId;
  String? _selectedItemDefinitionName;

  String? _selectedTypeId;
  String? _selectedTypeName;
  bool _isCustomItem = false;

  String? _selectedEngineerId;
  String? _selectedEngineerName;

  /// مهندس المشروع كما هو مربوط في المشروع (يُقرأ تلقائيًا).
  ProjectMember? _projectEngineer;

  /// مشرف المشروع المرتبط — لا يُطلب اختياره، يُحفظ مع البند ويُسند
  /// إليه البند تلقائيًا في صفحة التفاصيل.
  ProjectMember? _projectSupervisor;

  /// المعدات المُختارة للبند — يمكن أن يكون أكثر من معدة.
  List<String> _selectedEquipmentIds = <String>[];

  /// أول معدة مختارة (حقل واحد للتوافق مع باقي الصفحات).
  String? get _selectedEquipmentId =>
      _selectedEquipmentIds.isEmpty ? null : _selectedEquipmentIds.first;

  String? _selectedUnit;

  /// السعر السابق (1447هـ) للنوع المختار — يُقترح تلقائيًا.
  double? _selectedPreviousPrice;
  String? _selectedPreviousPriceCode;
  String? _selectedPreviousPriceSource;
  String _selectedPreviousPriceYear = '';

  bool _saving = false;

  /// تعبئة أسعار التحليل (133 سطرًا) في البند الجديد فور إنشائه،
  /// فتظهر للمشرف في تكليفه بلا انتظار استيراد يدوي.
  bool _seedAnalysisPrices = false;

  static const List<String> _units = [
    'م3',
    'م2',
    'م',
    'م.ط',
    'طن',
    'كجم',
    'قطعة',
    'عدد',
    'كم',
    'م3*كم',
    'طن*كم',
    'ساعة',
    'لتر',
    'يوم',
    'أخرى',
  ];

  @override
  void initState() {
    super.initState();
    _loadProjectName();
    _loadProjectTeam();
  }

  /// يقرأ مهندس المشروع ومشرفه من ربط المستخدمين بالمشروع،
  /// فلا حاجة لاختيارهما يدويًا عند إدخال البند.
  Future<void> _loadProjectTeam() async {
    final engineer = await ProjectTeam.singleEngineer(widget.projectId);
    final supervisor = await ProjectTeam.singleSupervisor(widget.projectId);

    if (!mounted) return;

    setState(() {
      _projectEngineer = engineer;
      _projectSupervisor = supervisor;

      if (engineer != null && (_selectedEngineerId ?? '').isEmpty) {
        _selectedEngineerId = engineer.id;
        _selectedEngineerName = engineer.name;
      }
    });
  }

  @override
  void dispose() {
    _codeController.dispose();
    _customItemNameController.dispose();
    _quantityController.dispose();
    _durationController.dispose();
    super.dispose();
  }

  double? _parseNumber(String value) {
    final normalized = value
        .replaceAll('٠', '0')
        .replaceAll('١', '1')
        .replaceAll('٢', '2')
        .replaceAll('٣', '3')
        .replaceAll('٤', '4')
        .replaceAll('٥', '5')
        .replaceAll('٦', '6')
        .replaceAll('٧', '7')
        .replaceAll('٨', '8')
        .replaceAll('٩', '9')
        .replaceAll('٫', '.')
        .replaceAll(',', '.')
        .trim();

    return double.tryParse(normalized);
  }

  /// الوحدة المقترحة للنوع بناءً على كوده في خلاصة أسعار 1447هـ
  /// أو على كلمات وصف النوع (كيلومتر، متر طولي، طن …).
  String? _unitFromPreviousType(String typeName, String? code) {
    if (_isSanaaProject && code != null && code.isNotEmpty) {
      final previousType = PreviousPrices.findByAnyCode(code);
      if (previousType != null) return previousType.appUnit;
    }

    final name = typeName.toLowerCase();
    if (name.contains('كيلو') || name.contains('كم')) return 'كم';
    if (name.contains('متر طولي') || name.contains('م.ط')) return 'م';
    if (name.contains('طن')) return 'طن';
    if (name.contains('عدد') || name.contains('لوحة')) return 'قطعة';
    if (name.contains('م3') || name.contains('مكعب')) return 'م3';
    if (name.contains('م2') || name.contains('مربع')) return 'م2';

    return null;
  }

  String _text(dynamic value, {String fallback = ''}) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? fallback : text;
  }

  Future<void> _loadProjectName() async {
    try {
      final doc = await _firestore
          .collection('projects')
          .doc(widget.projectId)
          .get();

      if (!doc.exists) throw StateError('المشروع غير موجود.');
      final data = doc.data() ?? <String, dynamic>{};

      final name = _text(
        data['name'],
        fallback: _text(
          data['projectName'],
          fallback: _text(data['title']),
        ),
      );
      final governorateId = _text(data['governorateId']);
      final governorateName =
          await GovernorateNames.resolveById(governorateId);
      final planned = ProjectCosts.breakdownOf(data);
      final plannedTotal = ProjectCosts.totalOf(data);

      if (!mounted) return;
      setState(() {
        _projectName = name.isEmpty ? null : name;
        _projectGovernorateId = governorateId.isEmpty ? null : governorateId;
        _projectGovernorateName = governorateName;
        _projectPlannedCosts = planned;
        _projectPlannedTotal = plannedTotal;
        _projectLoaded = true;
        _seedAnalysisPrices = GovernorateNames.isSanaa(governorateName);
      });
    } catch (e) {
      debugPrint('خطأ في جلب بيانات المشروع: $e');
      if (!mounted) return;
      setState(() {
        _projectLoaded = true;
        _projectGovernorateId = null;
        _projectGovernorateName = '';
        _seedAnalysisPrices = false;
      });
    }
  }

  bool get _canSelectType =>
      _selectedItemDefinitionId != null &&
      _selectedItemDefinitionName != null &&
      _selectedItemDefinitionName!.trim().isNotEmpty;

  bool get _hasItemName => _isCustomItem
      ? _customItemNameController.text.trim().isNotEmpty
      : _selectedTypeId != null &&
          _selectedTypeName != null &&
          _selectedTypeName!.trim().isNotEmpty;

  bool get _canSelectEngineer =>
      _hasItemName &&
      (_isCustomItem || _codeController.text.trim().isNotEmpty) &&
      (_parseNumber(_quantityController.text) ?? 0) > 0 &&
      _selectedUnit != null &&
      _selectedUnit!.trim().isNotEmpty;

  /// تفاصيل التنفيذ تُتاح بعد اكتمال الاسم والكمية والوحدة.
  bool get _canSelectEquipment => _canSelectEngineer;

  bool get _canSave =>
      _canSelectEquipment &&
      (_isCustomItem || _selectedEquipmentId != null) &&
      _durationController.text.trim().isNotEmpty &&
      (int.tryParse(_durationController.text.trim()) ?? 0) > 0;

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _typedDocs(
    QuerySnapshot<Map<String, dynamic>>? snapshot,
  ) {
    return List<QueryDocumentSnapshot<Map<String, dynamic>>>.from(
      snapshot?.docs ??
          <QueryDocumentSnapshot<Map<String, dynamic>>>[],
    );
  }

  Widget _buildDefinitionDropdown() {
    if (!_projectLoaded) {
      return const AppLoading(message: 'جاري التحقق من محافظة المشروع...');
    }
    if ((_projectGovernorateId ?? '').isEmpty) {
      return const AppError(
        message: 'لا يمكن عرض البنود؛ بيانات محافظة المشروع غير مكتملة.',
      );
    }

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _firestore
          .collection('item_definitions')
          .where('governorateId', isEqualTo: _projectGovernorateId)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return AppError(
            message: 'حدث خطأ في تحميل البنود:\n${snapshot.error}',
          );
        }

        if (snapshot.connectionState == ConnectionState.waiting) {
          return const AppLoading(message: 'جاري تحميل البنود...');
        }

        final List<QueryDocumentSnapshot<Map<String, dynamic>>> definitionDocs =
            _typedDocs(snapshot.data)
                .where((doc) => doc.data()['active'] != false)
                .toList(growable: false);

        if (definitionDocs.isEmpty) {
          return const AppEmpty(
            icon: Icons.category_outlined,
            title: 'لا توجد بنود متاحة',
            message: 'أضف تعريفات البنود أولاً من إدارة البنود.',
          );
        }

        final items = definitionDocs.map((doc) {
          final data = doc.data();
          return DropdownMenuItem<String>(
            value: doc.id,
            child: Text(
              _text(data['name'], fallback: 'بدون اسم'),
              overflow: TextOverflow.ellipsis,
            ),
          );
        }).toList();

        final selectedExists = definitionDocs.any(
          (doc) => doc.id == _selectedItemDefinitionId,
        );

        return AppDropdown<String>(
          label: 'البند *',
          hint: 'اختر البند',
          value: selectedExists ? _selectedItemDefinitionId : null,
          items: items,
          prefixIcon: Icons.category_outlined,
          onChanged: (value) {
            if (value == null) return;

            final doc = definitionDocs.firstWhere(
              (element) => element.id == value,
            );
            final data = doc.data();

            setState(() {
              _selectedItemDefinitionId = doc.id;
              _selectedItemDefinitionName =
                  _text(data['name'], fallback: 'بدون اسم');
              _selectedTypeId = null;
              _selectedTypeName = null;
              _selectedPreviousPrice = null;
              _selectedPreviousPriceCode = null;
              _selectedPreviousPriceSource = null;
              _selectedPreviousPriceYear = '';
              _selectedEngineerId = null;
              _selectedEngineerName = null;
              _selectedEquipmentIds = <String>[];
            });
          },
        );
      },
    );
  }

  Widget _buildTypeDropdown() {
    if (!_canSelectType) {
      return const AppCard(
        color: AppColors.background,
        child: Row(
          children: [
            Icon(Icons.lock_outline, color: AppColors.textSecondary),
            AppSpacing.horizontalSm,
            Expanded(
              child: Text(
                'اختر البند أولاً لعرض الأنواع.',
                style: AppTextStyles.bodySecondary,
              ),
            ),
          ],
        ),
      );
    }

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _firestore
          .collection('item_definitions')
          .doc(_selectedItemDefinitionId)
          .collection('types')
          .where('active', isEqualTo: true)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return AppError(
            message: 'حدث خطأ في تحميل الأنواع:\n${snapshot.error}',
          );
        }

        if (snapshot.connectionState == ConnectionState.waiting) {
          return const AppLoading(message: 'جاري تحميل الأنواع...');
        }

        final subcollectionDocs = _typedDocs(snapshot.data);
        final items = <DropdownMenuItem<String>>[];

        if (subcollectionDocs.isNotEmpty) {
          for (final doc in subcollectionDocs) {
            final data = doc.data();
            items.add(
              DropdownMenuItem<String>(
                value: doc.id,
                child: Text(
                  _text(data['name'], fallback: 'بدون اسم'),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            );
          }
        } else {
          return AppCard(
            color: AppColors.warning.withValues(alpha: 0.08),
            child: const Row(
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  color: AppColors.warning,
                ),
                AppSpacing.horizontalSm,
                Expanded(
                  child: Text(
                    'لا توجد أنواع فعالة لهذا البند في مجموعة الأنواع.',
                    style: AppTextStyles.bodySecondary,
                  ),
                ),
              ],
            ),
          );
        }

        if (items.isEmpty) {
          return const AppCard(
            color: AppColors.warning,
            child: Text('لا توجد أنواع فعالة لهذا البند.'),
          );
        }

        final selectedExists = items.any(
          (item) => item.value == _selectedTypeId,
        );

        return AppDropdown<String>(
          label: 'نوع البند *',
          hint: 'اختر نوع البند',
          value: selectedExists ? _selectedTypeId : null,
          items: items,
          prefixIcon: Icons.list_alt_outlined,
          onChanged: (value) async {
            if (value == null) return;

            String typeName = '';
            double? previousPrice;
            String? previousCode;
            String? previousSource;
            String previousYear = '';

            if (subcollectionDocs.isNotEmpty) {
              final doc = subcollectionDocs.firstWhere(
                (element) => element.id == value,
              );
              final data = doc.data();
              typeName = _text(data['name']);

              // سعر النوع السابق يخص كتالوج المحافظة. لا نمرر مرجع صنعاء
              // إلى مشروع أمانة العاصمة حتى لو وُجدت بيانات قديمة خاطئة.
              final sourceText =
                  (data['previousPriceSource'] ?? '').toString().trim();
              final isSanaaReference = sourceText.contains(GovernorateNames.sanaa);
              if (_isSanaaProject || !isSanaaReference) {
                final rawPrice = data['previousPrice'];
                if (rawPrice is num && rawPrice > 0) {
                  previousPrice = rawPrice.toDouble();
                }

                final rawCode = data['code'] ?? data['previousPriceCode'];
                final codeText = rawCode?.toString().trim() ?? '';
                previousCode = codeText.isEmpty ? null : codeText;
                previousSource = sourceText.isEmpty ? null : sourceText;
                previousYear = _text(data['previousPriceYear']);
              }
            } else {
              return;
            }

            if (!mounted) return;

            setState(() {
              _selectedTypeId = value;
              _selectedTypeName = typeName;
              _selectedPreviousPrice = previousPrice;
              _selectedPreviousPriceCode = previousCode;
              _selectedPreviousPriceSource = previousSource;
              _selectedPreviousPriceYear = previousYear;

              // اقتراح الوحدة من النوع تلقائيًا (م3، م2، م.ط …).
              final suggestedUnit = _unitFromPreviousType(typeName, previousCode);
              if (suggestedUnit != null && _units.contains(suggestedUnit)) {
                _selectedUnit = suggestedUnit;
              }
              _selectedEngineerId = null;
              _selectedEngineerName = null;
              _selectedEquipmentIds = <String>[];
            });
          },
        );
      },
    );
  }

  /// قسم المهندس والمشرف: يُقرآن من ربط المشروع، فلا يُطلبان يدويًا.
  Widget _buildTeamSection() {
    final engineer = _projectEngineer;
    final supervisor = _projectSupervisor;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (engineer != null)
          AppCard(
            color: AppColors.success.withValues(alpha: 0.07),
            child: Row(
              children: [
                const Icon(
                  Icons.engineering_outlined,
                  color: AppColors.success,
                ),
                AppSpacing.horizontalSm,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'مهندس المشروع: ${engineer.displayName}',
                        style: AppTextStyles.body.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'مرتبط بالمشروع مسبقًا — لا حاجة لاختياره.',
                        style: AppTextStyles.small,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          )
        else
          _buildEngineerDropdown(),

        AppSpacing.verticalSm,

        if (supervisor != null)
          AppCard(
            color: AppColors.info.withValues(alpha: 0.07),
            child: Row(
              children: [
                const Icon(
                  Icons.supervisor_account_outlined,
                  color: AppColors.info,
                ),
                AppSpacing.horizontalSm,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'مشرف المشروع: ${supervisor.displayName}',
                        style: AppTextStyles.body.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'سيُسند إليه هذا البند تلقائيًا عند حفظ التفاصيل.',
                        style: AppTextStyles.small,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          )
        else
          const AppCard(
            color: AppColors.warning,
            child: Text(
              'لا يوجد مشرف مرتبط بهذا المشروع بعد. '
              'اربط مشرف المشروع من إدارة المستخدمين ليُسند إليه البند تلقائيًا.',
            ),
          ),
      ],
    );
  }

  Widget _buildEngineerDropdown() {
    if (!_canSelectEngineer) {
      return AppCard(
        color: AppColors.background,
        child: Row(
          children: [
            const Icon(Icons.lock_outline, color: AppColors.textSecondary),
            AppSpacing.horizontalSm,
            const Expanded(
              child: Text(
                'أكمل البند والنوع والكود والكمية والوحدة أولاً لتحديد المهندس.',
                style: AppTextStyles.bodySecondary,
              ),
            ),
          ],
        ),
      );
    }

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _firestore
          .collection('users')
          .where(
            'role',
            whereIn: <String>[
              AppRoles.engineer,
              AppRoles.projectEngineer,
            ],
          )
          .where('active', isEqualTo: true)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return AppError(
            message: 'تعذر تحميل المهندسين:\n${snapshot.error}',
          );
        }

        if (snapshot.connectionState == ConnectionState.waiting) {
          return const AppLoading(message: 'جاري تحميل المهندسين...');
        }

        final docs = _typedDocs(snapshot.data);

        if (docs.isEmpty) {
          return const AppCard(
            color: AppColors.warning,
            child: Text('لا يوجد مهندسون فعالون. أضف المهندس من إدارة المستخدمين أولاً.'),
          );
        }

        final sorted = [...docs]
          ..sort(
            (a, b) => _text(
              a.data()['name'],
              fallback: _text(a.data()['username']),
            ).compareTo(
              _text(
                b.data()['name'],
                fallback: _text(b.data()['username']),
              ),
            ),
          );

        final items = sorted.map((doc) {
          final data = doc.data();
          final name = _text(
            data['name'],
            fallback: _text(data['username'], fallback: doc.id),
          );

          return DropdownMenuItem<String>(
            value: doc.id,
            child: Text(
              name,
              overflow: TextOverflow.ellipsis,
            ),
          );
        }).toList();

        final selectedExists = sorted.any(
          (doc) => doc.id == _selectedEngineerId,
        );

        return AppDropdown<String>(
          label: 'المهندس *',
          hint: 'اختر المهندس',
          value: selectedExists ? _selectedEngineerId : null,
          items: items,
          prefixIcon: Icons.engineering_outlined,
          onChanged: (value) {
            if (value == null) return;

            final doc = sorted.firstWhere(
              (element) => element.id == value,
            );
            final data = doc.data();

            setState(() {
              _selectedEngineerId = doc.id;
              _selectedEngineerName = _text(
                data['name'],
                fallback: _text(data['username'], fallback: doc.id),
              );
              _selectedEquipmentIds = <String>[];
            });
          },
        );
      },
    );
  }

  /// اختيار المعدات — قائمة اختيارية (checkbox) تتيح اختيار أكثر من معدة.
  Widget _buildEquipmentSection() {
    if (!_canSelectEquipment) {
      return AppCard(
        color: AppColors.background,
        child: Row(
          children: [
            const Icon(Icons.lock_outline, color: AppColors.textSecondary),
            AppSpacing.horizontalSm,
            const Expanded(
              child: Text(
                'أكمل بيانات البند والكمية والوحدة أولاً لتتمكن من اختيار المعدات.',
                style: AppTextStyles.bodySecondary,
              ),
            ),
          ],
        ),
      );
    }

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _firestore
          .collection('equipment')
          .where('status', isEqualTo: 'active')
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return AppError(
            message: 'تعذر تحميل المعدات:\n${snapshot.error}',
          );
        }

        if (snapshot.connectionState == ConnectionState.waiting) {
          return const AppLoading(message: 'جاري تحميل المعدات...');
        }

        final docs = _typedDocs(snapshot.data)
          ..sort(
            (a, b) => _text(a.data()['code']).compareTo(
              _text(b.data()['code']),
            ),
          );

        if (docs.isEmpty) {
          return AppCard(
            color: _isCustomItem ? AppColors.background : AppColors.warning,
            child: Text(
              _isCustomItem
                  ? 'يمكن تجاوز المعدة عند الإنشاء، وستحتاج إلى ربطها '
                      'عند حفظ تفاصيل التنفيذ.'
                  : 'لا توجد معدات نشطة. أضف المعدات من صفحة حصر المعدات أولاً.',
            ),
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              'المعدات العاملة على البند — يمكنك اختيار أكثر من معدة.',
              style: AppTextStyles.bodySecondary,
            ),
            AppSpacing.verticalSm,
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: <Widget>[
                  for (final doc in docs)
                    _buildEquipmentOption(doc),
                ],
              ),
            ),
            if (_selectedEquipmentIds.isEmpty && !_isCustomItem) ...[
              AppSpacing.verticalXs,
              Text(
                'اختر معدة واحدة على الأقل.',
                style: AppTextStyles.small.copyWith(
                  color: AppColors.danger,
                ),
              ),
            ],
            if (_selectedEquipmentIds.isNotEmpty) ...[
              AppSpacing.verticalSm,
              AppCard(
                color: AppColors.success.withValues(alpha: 0.08),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const Row(
                      children: <Widget>[
                        Icon(
                          Icons.check_circle_outline,
                          color: AppColors.success,
                        ),
                        AppSpacing.horizontalSm,
                        Expanded(
                          child: Text(
                            'المعدات المختارة',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: AppColors.success,
                            ),
                          ),
                        ),
                      ],
                    ),
                    AppSpacing.verticalSm,
                    AppInfoRow(
                      label: 'عدد المعدات',
                      value: '${_selectedEquipmentIds.length}',
                      icon: Icons.precision_manufacturing_outlined,
                    ),
                    for (var i = 0; i < _selectedEquipmentIds.length; i++) ...[
                      AppSpacing.verticalXs,
                      AppInfoRow(
                        label: i == 0
                            ? 'المعدة الرئيسية'
                            : 'معدة إضافية ${i + 1}',
                        value:
                            _equipmentLabelById(docs, _selectedEquipmentIds[i]),
                        icon: Icons.construction_outlined,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _buildEquipmentOption(
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final subtitle = _equipmentSubtitle(doc.data());

    return CheckboxListTile(
      value: _selectedEquipmentIds.contains(doc.id),
      onChanged: (value) => _toggleEquipment(doc.id, value == true),
      controlAffinity: ListTileControlAffinity.leading,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: 2,
      ),
      title: Text(
        _equipmentLabel(doc.data()),
        style: AppTextStyles.body.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: subtitle.isEmpty
          ? null
          : Text(subtitle, style: AppTextStyles.small),
    );
  }

  /// لقب المعدة: الاسم مع الكود عند وجوده.
  String _equipmentLabel(Map<String, dynamic> data) {
    final name = _text(
      data['name'],
      fallback: _text(data['type'], fallback: 'معدة'),
    );
    final code = _text(data['code']);
    return code.isEmpty ? name : '$name — $code';
  }

  /// سطر فرعي يوضح وحدة العمل وقراءة العداد عند توفرهما.
  String _equipmentSubtitle(Map<String, dynamic> data) {
    final parts = <String>[];
    final workUnit = _text(data['workUnit']);
    if (workUnit.isNotEmpty) parts.add('وحدة العمل: $workUnit');
    final meter = _equipmentMeter(data);
    if (meter != null) parts.add('العداد: ${_formatMeter(meter)}');
    return parts.join(' · ');
  }

  double? _equipmentMeter(Map<String, dynamic> data) {
    final raw = data['currentMeter'];
    if (raw is num) return raw.toDouble();
    if (raw == null) return null;
    return _parseNumber(raw.toString());
  }

  String _formatMeter(double meter) {
    if (meter == meter.roundToDouble()) return meter.toInt().toString();
    return meter.toStringAsFixed(2);
  }

  String _equipmentLabelById(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
    String id,
  ) {
    for (final doc in docs) {
      if (doc.id == id) return _equipmentLabel(doc.data());
    }
    return 'معدة غير موجودة';
  }

  void _toggleEquipment(String id, bool selected) {
    setState(() {
      if (selected) {
        if (!_selectedEquipmentIds.contains(id)) {
          _selectedEquipmentIds = <String>[..._selectedEquipmentIds, id];
        }
      } else {
        _selectedEquipmentIds =
            _selectedEquipmentIds.where((item) => item != id).toList();
      }
    });
  }

  Widget _buildUnitDropdown() {
    return AppDropdown<String>(
      label: 'الوحدة *',
      hint: 'اختر الوحدة',
      value: _selectedUnit,
      items: _units
          .map(
            (unit) => DropdownMenuItem<String>(
              value: unit,
              child: Text(unit),
            ),
          )
          .toList(),
      prefixIcon: Icons.straighten_outlined,
      onChanged: (value) {
        setState(() {
          _selectedUnit = value;
          if (value == null) {
            _selectedEngineerId = null;
            _selectedEngineerName = null;
            _selectedEquipmentIds = <String>[];
          }
        });
      },
    );
  }

  Future<void> _saveItem() async {
    if (_saving) return;

    if (!_canSave) {
      AppWidgets.showWarning(
        context,
        'أكمل جميع البيانات المطلوبة قبل الحفظ.',
      );
      return;
    }

    final currentUser = _auth.currentUser;
    if (currentUser == null) {
      AppWidgets.showError(context, 'المستخدم غير مسجل الدخول.');
      return;
    }

    final itemName = _isCustomItem
        ? _customItemNameController.text.trim()
        : (_selectedTypeName ?? '').trim();
    if (itemName.isEmpty) {
      AppWidgets.showWarning(context, 'أدخل اسم البند.');
      return;
    }

    final quantity = _parseNumber(_quantityController.text);
    final durationDays = int.tryParse(_durationController.text.trim());

    if (quantity == null || quantity <= 0) {
      AppWidgets.showWarning(context, 'كمية العقد غير صحيحة.');
      return;
    }

    if (durationDays == null || durationDays <= 0) {
      AppWidgets.showWarning(context, 'مدة العقد غير صحيحة.');
      return;
    }

    if (!_projectLoaded) await _loadProjectName();
    if (!mounted) return;
    if ((_projectGovernorateId ?? '').isEmpty) {
      AppWidgets.showError(
        context,
        'لا يمكن حفظ البند؛ تعذر التحقق من محافظة المشروع.',
      );
      return;
    }

    if (_projectEngineer == null && _projectSupervisor == null) {
      await _loadProjectTeam();
      if (!mounted) return;
    }

    if (!mounted) return;

    setState(() {
      _saving = true;
    });

    try {
      final itemRef = _firestore.collection('items').doc();

      // قراءة المعدة/المعدات المُختارة من حصر المعدات، مع بقاء الحقول
      // المفردة = أول معدة للتوافق مع باقي الصفحات.
      final equipmentIdsList = <String>[];
      final equipmentNamesList = <String>[];
      final equipmentCodesList = <String>[];
      final equipmentWorkUnitsList = <String>[];
      final equipmentMetersList = <double?>[];

      for (final id in _selectedEquipmentIds) {
        final equipmentDoc =
            await _firestore.collection('equipment').doc(id).get();

        if (!equipmentDoc.exists) {
          throw Exception(
            'إحدى المعدات المحددة لم تعد موجودة في حصر المعدات',
          );
        }

        final data = equipmentDoc.data() ?? <String, dynamic>{};
        equipmentIdsList.add(id);
        equipmentNamesList.add(
          _text(
            data['name'],
            fallback: _text(data['type'], fallback: 'معدة'),
          ),
        );
        equipmentCodesList.add(_text(data['code']));
        equipmentWorkUnitsList.add(_text(data['workUnit']));
        equipmentMetersList.add(_equipmentMeter(data));
      }

      final itemData = <String, dynamic>{
        'projectId': widget.projectId,
        'projectName': _projectName,

        'name': itemName,
        // البند المخصص يتبع هذا المشروع فقط ولا يرتبط بكتالوج RD/BD.
        'itemDefinitionName': _isCustomItem
            ? itemName
            : _selectedItemDefinitionName,
        'typeName': itemName,
        'customItem': _isCustomItem,
        if (!_isCustomItem) 'itemDefinitionId': _selectedItemDefinitionId,
        if (!_isCustomItem) 'typeId': _selectedTypeId,

        'code': _codeController.text.trim().isEmpty
            ? null
            : _codeController.text.trim(),
        'contractQuantity': quantity,
        'unit': _selectedUnit,

        // الأسعار المرجعية تخص البنود المرتبطة بكتالوج المحافظة فقط.
        if (!_isCustomItem) 'previousPrice': _selectedPreviousPrice,
        if (!_isCustomItem) 'previousPriceCode': _selectedPreviousPriceCode,
        if (!_isCustomItem)
          'previousPriceYear': _selectedPreviousPriceYear.isEmpty
              ? null
              : _selectedPreviousPriceYear,
        if (!_isCustomItem &&
            _selectedPreviousPrice != null &&
            _selectedPreviousPrice! > 0 &&
            (_selectedPreviousPriceSource ?? '').trim().isNotEmpty)
          'previousPriceSource': _selectedPreviousPriceSource,

        // المهندس والمشرف يُقرآن من ربط المشروع، فلا يُطلبان يدويًا.
        'engineerId': _selectedEngineerId ?? _projectEngineer?.id,
        'engineerName': _selectedEngineerName ?? _projectEngineer?.name,
        'supervisorId': _projectSupervisor?.id,
        'supervisorName': _projectSupervisor?.name,
        'supervisorLinkedToProject': _projectSupervisor != null,

        // أول معدة (توافق مع باقي الصفحات) + كل المعدات المرتبطة بالبند.
        'equipmentId': equipmentIdsList.isEmpty ? null : equipmentIdsList.first,
        'equipmentCode':
            equipmentCodesList.isEmpty ? null : equipmentCodesList.first,
        'equipmentName':
            equipmentNamesList.isEmpty ? null : equipmentNamesList.first,
        'equipmentWorkUnit': equipmentWorkUnitsList.isEmpty
            ? null
            : equipmentWorkUnitsList.first,
        'equipmentCurrentMeter': equipmentMetersList.isEmpty
            ? null
            : equipmentMetersList.first,
        'equipmentIds': equipmentIdsList,
        'equipmentNames': equipmentNamesList,
        'equipmentCodes': equipmentCodesList,
        'equipmentWorkUnits': equipmentWorkUnitsList,
        'equipmentMetersAtAssignment': equipmentMetersList,
        'equipmentCount': equipmentIdsList.length,

        'durationDays': durationDays,

        // تاريخ العقد غير محدد هنا.
        // تاريخ بداية ونهاية التنفيذ يحددهما المهندس من صفحة التفاصيل.
        'contractStartDate': null,
        'contractEndDate': null,
        'executionStartDate': null,
        'executionEndDate': null,

        // يبدأ التنفيذ من صفر.
        'executedQuantity': 0.0,

        // أسعار التحليل تُحفظ مع البند نفسه: بلا كميات (تكلفة صفر)
        // حتى يدخل المشرف كمياته، فلا حاجة لكتابة إضافية بعد الإنشاء.
        if (_seedAnalysisPrices && !_isCustomItem) ...UnitAnalysisSeed.saveData(
          contractQuantity: quantity,
        ),

        'detailsAdded': false,
        'status': 'active',
        'createdAt': FieldValue.serverTimestamp(),
        'createdBy': currentUser.uid,
        'updatedAt': FieldValue.serverTimestamp(),
        'updatedBy': currentUser.uid,
      };

      await itemRef.set(itemData);

      // مجاميع المشروع تُحدّث بعد حفظ أسطر التحليل (وهي صفرية بلا كميات).
      try {
        await ProjectCostSync.applyTotals(widget.projectId);
      } catch (e) {
        debugPrint('تعذرت مزامنة تكاليف المشروع: $e');
      }

      if (!mounted) return;

      AppWidgets.showSuccess(
        context,
        'تم إنشاء البند بنجاح.',
      );

      await Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => ItemDetailsPage(
            projectId: widget.projectId,
            itemId: itemRef.id,
          ),
        ),
      );
    } catch (e) {
      debugPrint('خطأ في حفظ البند: $e');

      if (!mounted) return;

      AppWidgets.showError(
        context,
        'حدث خطأ أثناء حفظ البند:\n$e',
      );
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
        });
      }
    }
  }

  Widget _buildLockedInfo(String message) {
    return AppCard(
      color: AppColors.background,
      child: Row(
        children: [
          const Icon(
            Icons.lock_outline,
            color: AppColors.textSecondary,
          ),
          AppSpacing.horizontalSm,
          Expanded(
            child: Text(
              message,
              style: AppTextStyles.bodySecondary,
            ),
          ),
        ],
      ),
    );
  }

  void _setCustomItemMode(bool custom) {
    if (_isCustomItem == custom) return;

    setState(() {
      _isCustomItem = custom;
      _selectedItemDefinitionId = null;
      _selectedItemDefinitionName = null;
      _selectedTypeId = null;
      _selectedTypeName = null;
      _selectedPreviousPrice = null;
      _selectedPreviousPriceCode = null;
      _selectedPreviousPriceSource = null;
      _selectedPreviousPriceYear = '';
      _selectedEngineerId = null;
      _selectedEngineerName = null;
      _selectedEquipmentIds = <String>[];
      _selectedUnit = null;
      _seedAnalysisPrices = !custom && _isSanaaProject;
    });
  }

  Widget _buildItemEntryMode() {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'طريقة إضافة البند',
            style: AppTextStyles.body.copyWith(fontWeight: FontWeight.bold),
          ),
          AppSpacing.verticalSm,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: const Text('من كتالوج المحافظة'),
                selected: !_isCustomItem,
                onSelected: _saving ? null : (_) => _setCustomItemMode(false),
              ),
              ChoiceChip(
                label: const Text('بند مخصص للمشروع'),
                selected: _isCustomItem,
                onSelected: _saving ? null : (_) => _setCustomItemMode(true),
              ),
            ],
          ),
          AppSpacing.verticalXs,
          Text(
            _isCustomItem
                ? 'يُحفظ البند داخل هذا المشروع فقط، دون اختيار تصنيف '
                    'أو كود RD/BD.'
                : 'اختر بندًا ونوعًا من كتالوج المحافظة.',
            style: AppTextStyles.bodySecondary,
          ),
        ],
      ),
    );
  }

  Widget _buildCustomItemNameField() {
    if (!_projectLoaded) {
      return const AppLoading(message: 'جاري التحقق من محافظة المشروع...');
    }
    if ((_projectGovernorateId ?? '').isEmpty) {
      return const AppError(
        message: 'لا يمكن إضافة بند مخصص قبل التحقق من محافظة المشروع.',
      );
    }

    return AppTextField(
      controller: _customItemNameController,
      label: 'اسم البند *',
      hint: 'اكتب اسمًا خاصًا بهذا المشروع',
      prefixIcon: Icons.edit_note_outlined,
      onChanged: (_) => setState(() {}),
    );
  }

  @override
  Widget build(BuildContext context) {
    final itemDisplayName = _isCustomItem
        ? _customItemNameController.text.trim()
        : (_selectedTypeName ?? '').trim();

    return AppScaffold(
      title: 'إضافة بند',
      showBackButton: true,
      child: AppPage(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AppPageHeader(
                title: 'إضافة بند جديد',
                subtitle:
                    'إضافة بند من كتالوج المحافظة أو بند مخصص للمشروع.',
                icon: Icons.add_business_outlined,
              ),

              AppSpacing.verticalLg,

              const AppSectionTitle(
                title: 'بيانات المشروع',
                icon: Icons.business_outlined,
              ),
              AppSpacing.verticalSm,

              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AppInfoRow(
                      label: 'المشروع',
                      value: _projectName ?? 'جاري تحميل اسم المشروع...',
                      icon: Icons.business_outlined,
                    ),
                    const Divider(height: 24),
                    AppInfoRow(
                      label: 'رقم المشروع',
                      value: widget.projectId,
                      icon: Icons.tag_outlined,
                    ),
                    if (_projectPlannedTotal > 0) ...[
                      const Divider(height: 24),
                      AppInfoRow(
                        label: 'إجمالي تكلفة المشروع (محسوبة من البنود)',
                        value: ProjectCosts.formatMoney(
                          _projectPlannedTotal,
                        ),
                        icon: Icons.payments_outlined,
                      ),
                      for (final category in ProjectCosts.categories)
                        if ((_projectPlannedCosts[category.key] ?? 0) > 0)
                          AppInfoRow(
                            label: category.label,
                            value: ProjectCosts.formatMoney(
                              _projectPlannedCosts[category.key] ?? 0,
                            ),
                            icon: category.icon,
                          ),
                    ],
                  ],
                ),
              ),

              AppSpacing.verticalLg,

              const AppSectionTitle(
                title: 'البند',
                icon: Icons.category_outlined,
              ),
              AppSpacing.verticalSm,
              _buildItemEntryMode(),
              AppSpacing.verticalSm,
              if (_isCustomItem)
                _buildCustomItemNameField()
              else
                _buildDefinitionDropdown(),

              if (!_isCustomItem) ...[
                AppSpacing.verticalMd,
                const AppSectionTitle(
                  title: 'نوع البند',
                  icon: Icons.list_alt_outlined,
                ),
                AppSpacing.verticalSm,
                _buildTypeDropdown(),
              ],

              if (!_isCustomItem && _selectedPreviousPrice != null &&
                  _selectedPreviousPrice! > 0) ...[
                AppSpacing.verticalSm,
                AppCard(
                  color: AppColors.info.withValues(alpha: 0.08),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AppInfoRow(
                        label: 'سعر سابق (${_selectedPreviousPriceYear.trim().isEmpty ? previousPricesYear : _selectedPreviousPriceYear})',
                        value: ProjectCosts.formatMoney(
                          _selectedPreviousPrice!,
                        ),
                        icon: Icons.price_change_outlined,
                      ),
                      if (_selectedPreviousPriceCode != null) ...[
                        AppSpacing.verticalXs,
                        AppInfoRow(
                          label: 'كود البند في قائمة الأسعار',
                          value: '${_selectedPreviousPriceCode}',
                          icon: Icons.tag_outlined,
                        ),
                      ],
                      AppSpacing.verticalXs,
                      Text(
                        'هذا السعر مرجع فقط، ويُقترح تلقائيًا عند إدخال تكاليف البند.',
                        style: AppTextStyles.bodySecondary,
                      ),
                    ],
                  ),
                ),
              ],

              if (itemDisplayName.isNotEmpty) ...[
                AppSpacing.verticalSm,
                AppCard(
                  color: AppColors.success.withValues(alpha: 0.08),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.check_circle_outline,
                        color: AppColors.success,
                      ),
                      AppSpacing.horizontalSm,
                      Expanded(
                        child: Text(
                          'اسم البند: $itemDisplayName',
                          style: AppTextStyles.body.copyWith(
                            fontWeight: FontWeight.bold,
                            color: AppColors.success,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              AppSpacing.verticalLg,

              const AppSectionTitle(
                title: 'بيانات العقد',
                icon: Icons.description_outlined,
              ),
              AppSpacing.verticalSm,

              AppTextField(
                controller: _codeController,
                label: _isCustomItem ? 'كود العقد (اختياري)' : 'كود البند *',
                hint: _isCustomItem ? 'إن وُجد' : 'أدخل كود البند',
                prefixIcon: Icons.qr_code_2_outlined,
                onChanged: (_) => setState(() {}),
              ),

              AppSpacing.verticalMd,

              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 2,
                    child: AppNumberField(
                      controller: _quantityController,
                      label: 'الكمية التعاقدية *',
                      hint: 'أدخل الكمية',
                      prefixIcon: Icons.numbers_outlined,
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  AppSpacing.horizontalMd,
                  Expanded(
                    flex: 1,
                    child: _buildUnitDropdown(),
                  ),
                ],
              ),

              AppSpacing.verticalLg,

              const AppSectionTitle(
                title: 'المهندس والمشرف',
                icon: Icons.groups_outlined,
                subtitle:
                    'يُقرآن من ربط المشروع: المهندس والمشرف مضافان '
                    'إلى المشروع مسبقًا فلا حاجة لاختيارهما.',
              ),
              AppSpacing.verticalSm,
              _canSelectEngineer
                  ? _buildTeamSection()
                  : _buildLockedInfo(
                      'أكمل بيانات البند والكمية والوحدة أولاً.',
                    ),

              AppSpacing.verticalLg,

              AppSectionTitle(
                title: 'المعدة',
                icon: Icons.precision_manufacturing_outlined,
                subtitle: _isCustomItem
                    ? 'يمكن تجاوزها عند الإنشاء، ثم ربطها عند حفظ التفاصيل.'
                    : null,
              ),
              AppSpacing.verticalSm,
              _canSelectEquipment
                  ? _buildEquipmentSection()
                  : _buildLockedInfo(
                      'أكمل بيانات البند والكمية والوحدة أولاً لتتمكن من اختيار المعدات.',
                    ),

              AppSpacing.verticalLg,

              const AppSectionTitle(
                title: 'مدة العقد',
                icon: Icons.timelapse_outlined,
              ),
              AppSpacing.verticalSm,

              AppNumberField(
                controller: _durationController,
                label: 'مدة العقد بالأيام *',
                hint: 'مثال: 30',
                suffixText: 'يوم',
                prefixIcon: Icons.timelapse_outlined,
                onChanged: (_) => setState(() {}),
              ),

              AppSpacing.verticalLg,

              const AppSectionTitle(
                title: 'أسعار التكاليف',
                icon: Icons.price_change_outlined,
              ),
              AppSpacing.verticalSm,

              AppCard(
                color: AppColors.background,
                child: !_projectLoaded
                    ? const Text('جاري التحقق من نطاق المشروع...')
                    : _isCustomItem
                        ? const Padding(
                            padding: EdgeInsets.symmetric(vertical: 8),
                            child: Text(
                              'البند المخصص لا يستورد أسعارًا مرجعية تلقائيًا. '
                              'أضف المواد والتكاليف التي يحتاجها من تفاصيل البند.',
                              style: AppTextStyles.bodySecondary,
                            ),
                          )
                        : _isSanaaProject
                            ? SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: const Text(
                                  'تعبئة أسعار التحليل في البند الجديد',
                                ),
                                subtitle: Text(
                                  '${UnitAnalysisSeed.lineCount} سطرًا بأسعارها وبلا كميات '
                                  '(${UnitAnalysisSeed.summary}). '
                                  'تظهر للمشرف في تكليف البند ويُدخل الكميات فقط.',
                                  style: AppTextStyles.bodySecondary,
                                ),
                                value: _seedAnalysisPrices,
                                onChanged: (value) => setState(
                                  () => _seedAnalysisPrices = value,
                                ),
                              )
                            : const Padding(
                                padding: EdgeInsets.symmetric(vertical: 8),
                                child: Text(
                                  'لن تُستخدم أسعار التحليل المرجعية الخاصة بصنعاء '
                                  'في هذا المشروع. أضف أسطر التكاليف وأسعارها الخاصة '
                                  'بمحافظتك من تفاصيل البند.',
                                  style: AppTextStyles.bodySecondary,
                                ),
                              ),
              ),

              AppSpacing.verticalLg,

              const AppSectionTitle(
                title: 'تواريخ التنفيذ',
                icon: Icons.event_note_outlined,
              ),
              AppSpacing.verticalSm,

              AppCard(
                color: AppColors.background,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Row(
                      children: [
                        Icon(
                          Icons.engineering_outlined,
                          color: AppColors.info,
                        ),
                        AppSpacing.horizontalSm,
                        Expanded(
                          child: Text(
                            'المهندس هو المسؤول عن تحديد تواريخ التنفيذ.',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: AppColors.info,
                            ),
                          ),
                        ),
                      ],
                    ),
                    AppSpacing.verticalMd,
                    const AppInfoRow(
                      label: 'تاريخ بداية التنفيذ',
                      value: 'لم يحدد بعد',
                      icon: Icons.calendar_month_outlined,
                    ),
                    AppSpacing.verticalSm,
                    const AppInfoRow(
                      label: 'تاريخ نهاية التنفيذ',
                      value: 'لم يحدد بعد',
                      icon: Icons.event_outlined,
                    ),
                    AppSpacing.verticalMd,
                    const Text(
                      'بعد إنشاء البند يستطيع المهندس تحديد تاريخ بداية التنفيذ ونهاية التنفيذ من صفحة تفاصيل البند.',
                      style: AppTextStyles.bodySecondary,
                    ),
                  ],
                ),
              ),

              AppSpacing.verticalLg,

              const AppSectionTitle(
                title: 'كمية التنفيذ',
                icon: Icons.construction_outlined,
              ),
              AppSpacing.verticalSm,

              const AppCard(
                color: AppColors.background,
                child: Text(
                  'تبدأ كمية التنفيذ من 0. ويقوم مدير المشروع بإضافة الكميات المنفذة من صفحة البنود، بينما تبقى تواريخ التنفيذ تحت مسؤولية المهندس.',
                  style: AppTextStyles.bodySecondary,
                ),
              ),

              AppSpacing.verticalLg,

              const AppSectionTitle(
                title: 'تكاليف البند',
                icon: Icons.payments_outlined,
              ),
              AppSpacing.verticalSm,

              AppCard(
                color: AppColors.background,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Row(
                      children: [
                        Icon(
                          Icons.info_outline,
                          color: AppColors.info,
                        ),
                        AppSpacing.horizontalSm,
                        Expanded(
                          child: Text(
                            'تكاليف المواد والعمالة والمعدات والمحروقات '
                            'لا تُدخل هنا: بعد الحفظ افتح «تفاصيل البند '
                            'والتكاليف» واملأ أسطر كل قسم (سطر لكل مادة أو '
                            'مهنة أو معدة أو نوع وقود). يمكنك إضافة مادة أو '
                            'تكلفة مخصصة بالاسم والوحدة مباشرةً دون كود RD/BD '
                            'أو تعريف مسبق. ومشرف البند يسجّل المستهلك فعليًا '
                            'من صفحته، وتُجمّع تكلفة المشروع من البنود تلقائيًا.',
                            style: AppTextStyles.bodySecondary,
                          ),
                        ),
                      ],
                    ),
                    if (_projectPlannedTotal > 0) ...[
                      AppSpacing.verticalMd,
                      Text(
                        'إجمالي تكلفة المشروع حتى الآن: '
                        '${ProjectCosts.formatMoney(_projectPlannedTotal)}',
                        style: AppTextStyles.body.copyWith(
                          fontWeight: FontWeight.bold,
                          color: AppColors.info,
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              AppSpacing.verticalXl,

              AppButton(
                label: 'حفظ البند والمتابعة للتفاصيل',
                icon: Icons.arrow_forward_outlined,
                loading: _saving,
                expanded: true,
                onPressed: _canSave && !_saving ? _saveItem : null,
              ),

              AppSpacing.verticalLg,
            ],
          ),
        ),
      ),
    );
  }
}
