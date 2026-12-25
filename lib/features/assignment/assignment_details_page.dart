import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/constants/roles.dart';
import '../../core/services/cost_prices.dart';
import '../../core/services/item_approvals.dart';
import '../../core/services/need_requests_service.dart';
import '../../core/services/project_cost_sync.dart';
import '../../core/services/governorate_scope.dart';
import '../../core/services/supervisor_cost_lines.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/cost_lines.dart';
import '../../core/utils/costs.dart';
import '../../core/widgets/app_widgets.dart';
import '../../core/widgets/cost_lines_editor.dart';
import '../../core/widgets/cost_table_editor.dart';
import '../../core/widgets/cost_widgets.dart';

/// صفحة مشرف البند (وصفحة البند وتفاصيله).
///
/// المشرف يدخل هنا:
///   1) الكمية المنفذة التي أُنجزت فعلًا في البند،
///      فتُضاف إلى الكمية المنفذة السابقة داخل معاملة (Transaction)
///      ولا تتجاوز الكمية التعاقدية.
///   2) التكاليف الفعلية للبند بأقسامها الستة:
///      المواد، أجور العمالة، المعدات، المحروقات.
///
/// ساعات العمل والوقود والزيت تُسجَّل كأسطر داخل قسمي المعدات
/// والمحروقات، فلا تُكرَّر في حقول مستقلة (كانت سابقًا بطاقة
/// «الاستهلاك الفعلي»، وقد أُزيلت لأنها ازدواج مع أسطر التكلفة).
///
/// ما يدخله المشرف هو «فعلي»، أما ما يدخله مدير المشروع في صفحة
/// تفاصيل البند فهو «مخطط». وبعد الحفظ تُجمَّع تكاليف المشروع تلقائيًا
/// من بنوده (لا تُدخل تكاليف المشروع يدويًا أبدًا).
///
/// لا تعدّل هذه الصفحة قراءة عدّاد المعدة ولا بيانات التكليف
/// (المشرف والمعدة)؛ فهي من صلاحية مدير المشروع.
class AssignmentDetailsPage extends StatefulWidget {
  final String projectId;
  final String itemId;

  const AssignmentDetailsPage({
    super.key,
    required this.projectId,
    required this.itemId,
  });

  @override
  State<AssignmentDetailsPage> createState() =>
      _AssignmentDetailsPageState();
}

class _AssignmentDetailsPageState extends State<AssignmentDetailsPage>
    with WidgetsBindingObserver {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  // ============================================================
  // أسطر التكاليف الفعلية (نفس أقسام مدير المشروع الستة)
  // ============================================================

  final Map<CostLineKind, CostLinesEditorController> _costEditors =
      <CostLineKind, CostLinesEditorController>{
    for (final schema in CostLineSchema.ordered)
      schema.kind: CostLinesEditorController(schema),
  };

  // ============================================================
  // حقل الكمية المنفذة (يدخله مشرف البند)
  // ============================================================

  final TextEditingController _executedQuantityController =
      TextEditingController();
  bool _savingQuantity = false;

  bool _loading = true;
  bool _saving = false;
  String? _errorMessage;

  Map<String, dynamic>? _itemData;
  Map<String, dynamic>? _detailsData;
  Map<String, dynamic>? _assignmentData;
  Map<CostLineKind, List<String>> _allowedCostLabels = {};

  /// مباحات البند: الكمية الإضافية والزمن (من مدير إدارة المشاريع).
  ItemAllowance? _allowance;

  /// طلب كمية إضافية قيد مراجعة مدير إدارة المشاريع (إن وُجد).
  ItemApproval? _pendingExtra;

  /// طلب تجاوز تكاليف قيد مراجعة مدير التكلفة والإنتاج (إن وُجد).
  ItemApproval? _pendingCost;

  double? _defaultWorkingHours;
  double? _defaultFuelQuantity;
  double? _defaultOilQuantity;

  /// مجاميع تكاليف المشروع (محسوبة من بنوده).
  ProjectCostTotals? _projectTotals;
  bool _isSanaaProject = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadExecutionData();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state != AppLifecycleState.resumed) return;

    // المدير قد يعتمد تجاوز التكاليف والمشرف في صفحة البند؛ إعادة القراءة
    // عند العودة تجعل السقف الجديد ظاهرًا بلا حاجة لإعادة تشغيل الصفحة.
    if (_saving || _savingQuantity) return;

    _refreshCostOverrunState();
  }

  Future<void> _refreshCostOverrunState() async {
    try {
      final pending = await ItemApprovals.pendingFor(
        itemId: widget.itemId,
        projectId: widget.projectId,
        kind: ApprovalKind.costOverrun,
      );
      final fresh = await _firestore.collection('items').doc(widget.itemId).get();
      final data = fresh.data();

      if (!mounted) return;
      setState(() {
        if (fresh.exists && data != null) {
          _itemData = <String, dynamic>{...?_itemData, ...data};
        }
        _pendingCost = pending;
      });
    } catch (e) {
      debugPrint('تعذر تحديث حالة تجاوز التكاليف: $e');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);

    for (final editor in _costEditors.values) {
      editor.dispose();
    }

    _executedQuantityController.dispose();

    super.dispose();
  }

  // ============================================================
  // أدوات قراءة البيانات
  // ============================================================

  String _stringValue(dynamic value, {String fallback = ''}) {
    if (value == null) return fallback;
    return value.toString().trim();
  }

  double? _toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    if (value == null) return null;
    return double.tryParse(value.toString().trim().replaceAll(',', '.'));
  }

  String _formatNumber(dynamic value) {
    final number = _toDouble(value);
    if (number == null) return 'غير محدد';
    if (number == number.roundToDouble()) return number.toInt().toString();
    return number
        .toStringAsFixed(2)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  /// الكمية التي تُحسب منها التكلفة الفعلية:
  /// المنفذة إن وُجدت، وإلا التعاقدية.
  double get _costQuantity {
    final item = _itemData ?? const <String, dynamic>{};

    final executed = ProjectCosts.nonNegative(item['executedQuantity']);
    if (executed > 0) return executed;

    return ProjectCosts.nonNegative(item['contractQuantity']);
  }

  /// التكلفة المخططة للبند (ما أدخله مدير المشروع).
  Map<String, dynamic> get _plannedSource {
    final item = _itemData ?? const <String, dynamic>{};
    final details = _detailsData ?? const <String, dynamic>{};

    // تفاصيل البند هي الأصل، ووثيقة البند نسخة محدّثة.
    return ProjectCosts.totalOf(details) > 0 ? details : item;
  }

  double get _plannedItemTotal =>
      ProjectCosts.totalOf(_plannedSource);

  /// الأسطر الفعلية كما هي في المحرّرات الآن.
  CostLines get _actualLines {
    return CostLines(<CostLineKind, List<Map<String, dynamic>>>{
      for (final schema in CostLineSchema.ordered)
        schema.kind: _costEditors[schema.kind]?.lines ??
            const <Map<String, dynamic>>[],
    });
  }

  /// أسطر المخطط كما حددها مدير المشروع (للمقارنة فقط هنا).
  CostLines get _plannedLines => CostLines.fromData(
        _plannedSource,
        contractQuantity: _costQuantity,
        unit: _stringValue(_plannedSource['unit']),
      );

  /// بطاقة مقارنة سطر بسطر بين المخطط وما يسجله المشرف الآن.
  Widget _buildComparisonCard() {
    final plannedLines = _plannedLines;
    final actualLines = _actualLines;

    if (plannedLines.isEmpty && actualLines.isEmpty) {
      return const SizedBox.shrink();
    }

    return CostLinesComparison(
      planned: plannedLines,
      actual: actualLines,
      title: 'مقارنة أسطر التكلفة',
      plannedLabel: 'المخطط',
      actualLabel: 'المسجَّل',
      accent: AppColors.supervisor,
    );
  }

  /// إجمالي التكاليف الفعلية المحفوظة سابقًا.
  double get _savedActualTotal =>
      ProjectCosts.actualTotalOf(_detailsData) > 0
          ? ProjectCosts.actualTotalOf(_detailsData)
          : ProjectCosts.actualTotalOf(_itemData);

  /// لون القسم المقابل: مأخوذ من القسم نفسه
  /// (`CostLineKind.categoryColor`) فلا تتكرر خريطة الربط في كل صفحة.
  Color _accentFor(CostLineKind kind) => kind.categoryColor;

  // ============================================================
  // التكليف: مشرف البند فقط
  // ============================================================

  /// يعيد تكليف المشرف الحالي؛ نتحقق من المستند القياسي أولًا،
  /// ثم ندعم بنودًا أُسندت قديمًا عبر سجلات السائق (لمستخدم حُوّل إلى مشرف).
  Future<Map<String, dynamic>?> _getCurrentAssignment(String uid) async {
    final supervisors = _firestore.collection('item_supervisors');

    final standardDoc = await supervisors.doc(widget.itemId).get();
    if (standardDoc.exists) {
      final data = standardDoc.data() ?? <String, dynamic>{};
      if (_stringValue(data['itemId']) == widget.itemId &&
          data['active'] != false &&
          _stringValue(data['supervisorId']) == uid &&
          _stringValue(data['itemId'], fallback: widget.itemId) ==
              widget.itemId &&
          _stringValue(data['projectId']) == widget.projectId) {
        return data;
      }
    }

    // سجلات سابقة قد تستخدم معرّف مستند مختلفًا.
    final oldAssignments = await supervisors
        .where('projectId', isEqualTo: widget.projectId)
        .get();
    for (final doc in oldAssignments.docs) {
      final data = doc.data();
      if (_stringValue(data['itemId']) == widget.itemId &&
          data['active'] != false &&
          _stringValue(data['supervisorId']) == uid &&
          _stringValue(data['projectId']) == widget.projectId) {
        return data;
      }
    }

    return null;
  }

  /// هل هذا البند مسند إلى حساب المشرف في سجلات السائق القديمة؟
  Future<bool> _hasLegacyAssignment(String uid) async {
    try {
      final legacy = await _firestore
          .collection('item_drivers')
          .where('projectId', isEqualTo: widget.projectId)
          .get();

      for (final doc in legacy.docs) {
        final data = doc.data();
        if (_stringValue(data['itemId']) == widget.itemId &&
            _stringValue(data['driverId']) == uid &&
            _stringValue(data['projectId']) == widget.projectId) {
          return true;
        }
      }
    } catch (e) {
      debugPrint('تعذرت قراءة سجلات التكليف القديمة: $e');
    }

    return false;
  }

  Future<void> _loadExecutionData() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _errorMessage = null;
      });
    }

    try {
      final user = _auth.currentUser;
      if (user == null) {
        throw Exception('يجب تسجيل الدخول بحساب مشرف البند أولًا.');
      }

      final userDoc =
          await _firestore.collection('users').doc(user.uid).get();
      final userData = userDoc.data() ?? <String, dynamic>{};

      final role = _stringValue(userData['role']).toLowerCase();

      // الحساب القديم `supervisor` والجديد `project_supervisor`
      // والدور القديم `driver` كلها أدوار مشرف ميداني بعد التطبيع؛
      // الاعتماد على المقارنة الحرفية كان يمنع مشرف المشروع الجديد
      // من فتح صفحة البند ويظهر له «هذا الحساب ليس مشرف بند فعلًا».
      if (!userDoc.exists || !AppRoles.isFieldSupervisor(role)) {
        throw Exception(
          'هذا الحساب ليس حساب مشرف مشروع '
          '(${AppRoles.label(role)}). اطلب من مدير إدارة المشاريع '
          'إنشاء حسابك بدور «مشرف المشروع» وربطه بالمشروع، '
          'ثم إسناد البنود إليك.',
        );
      }

      if (userData['active'] != true) {
        throw Exception(
          'حسابك موقوف أو غير مفعّل؛ راجع مسؤول النظام لتفعيل الحساب.',
        );
      }

      var assignment = await _getCurrentAssignment(user.uid);

      final legacyAssignment =
          assignment == null && await _hasLegacyAssignment(user.uid);

      if (assignment == null && !legacyAssignment) {
        throw Exception('هذا البند غير مسند إلى حسابك (أو تم إيقاف التكليف).');
      }

      final itemDoc = await _firestore
          .collection('items')
          .doc(widget.itemId)
          .get();
      if (!itemDoc.exists) {
        throw Exception('البند غير موجود.');
      }
      final item = itemDoc.data() ?? <String, dynamic>{};
      if (_stringValue(item['projectId']) != widget.projectId) {
        throw Exception('هذا البند لا يتبع المشروع المحدد.');
      }

      final projectDoc = await _firestore
          .collection('projects')
          .doc(widget.projectId)
          .get();
      final projectGovernorateId =
          _stringValue(projectDoc.data()?['governorateId']);
      if (!projectDoc.exists || projectGovernorateId.isEmpty) {
        throw Exception('تعذر التحقق من محافظة المشروع.');
      }
      final projectGovernorateName =
          await GovernorateNames.resolveById(projectGovernorateId);
      if (projectGovernorateName.isEmpty) {
        throw Exception('تعذر قراءة محافظة المشروع المرتبطة بالمعرّف.');
      }
      final isSanaaScope = GovernorateNames.isSanaa(projectGovernorateName);

      final detailsDoc = await _firestore
          .collection('item_details')
          .doc(widget.itemId)
          .get();

      final details = detailsDoc.data() ?? <String, dynamic>{};

      if (detailsDoc.exists) {
        if (_stringValue(details['projectId']) != widget.projectId) {
          throw Exception('تفاصيل البند لا تتبع المشروع المحدد.');
        }

        final detailsSupervisor = _stringValue(details['supervisorId']);
        final detailsDriver = _stringValue(details['driverId']);

        if (detailsSupervisor.isNotEmpty &&
            detailsSupervisor != user.uid &&
            detailsDriver != user.uid) {
          throw Exception(
            'مشرف البند المسجل في تفاصيل البند لا يطابق حسابك.',
          );
        }
      }

      _defaultWorkingHours = _toDouble(details['defaultWorkingHours']);
      _defaultFuelQuantity = _toDouble(
        details['defaultFuelQuantity'] ?? details['defaultDieselQuantity'],
      );
      _defaultOilQuantity = _toDouble(details['defaultOilQuantity']);

      // وثيقة البند هي النسخة المشتركة لتكاليف المدير والمشرف، حتى
      // عندما تكون التكلفة الفعلية صفرًا. لا نستخدم الإجمالي لاختيار المصدر.
      final quantity = _quantityOf(item);
      final planned = CostLines.fromData(
        item, contractQuantity: quantity, unit: _stringValue(item['unit']),
      );
      final saved = CostLines.fromData(
        item, actual: true, contractQuantity: quantity,
        unit: _stringValue(item['unit']),
      );
      final prepared = SupervisorCostLines.prepare(planned: planned, actual: saved);
      _allowedCostLabels = SupervisorCostLines.selectedNames(
        planned,
        isSanaaScope: isSanaaScope,
      );
      for (final schema in CostLineSchema.ordered) {
        _costEditors[schema.kind]?.applyLines(prepared[schema.kind]);
      }

      ProjectCostTotals? totals;
      try {
        totals = await ProjectCostSync.totalsFor(widget.projectId);
      } catch (e) {
        debugPrint('تعذر حساب تكاليف المشروع: $e');
      }

      // هل يوجد طلب كمية إضافية قيد المراجعة عند مدير إدارة المشاريع؟
      ItemApproval? pendingExtra;
      try {
        pendingExtra = await ItemApprovals.pendingFor(
          itemId: widget.itemId,
          projectId: widget.projectId,
        );
      } catch (e) {
        debugPrint('تعذر تحميل حالة طلب الكمية الإضافية: $e');
      }

      // وهل يوجد طلب تجاوز تكاليف قيد المراجعة؟
      ItemApproval? pendingCost;
      try {
        pendingCost = await ItemApprovals.pendingFor(
          itemId: widget.itemId,
          projectId: widget.projectId,
          kind: ApprovalKind.costOverrun,
        );
      } catch (e) {
        debugPrint('تعذر تحميل حالة طلب تجاوز التكاليف: $e');
      }

      if (!mounted) return;
      setState(() {
        _itemData = item;
        _pendingExtra = pendingExtra;
        _pendingCost = pendingCost;
        _detailsData = detailsDoc.exists
            ? details
            : null;
        _assignmentData = assignment;
        _projectTotals = totals;
        _isSanaaProject = isSanaaScope;
        _allowance = ItemAllowance.fromData(item);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  static double _quantityOf(Map<String, dynamic> data) {
    final executed = ProjectCosts.nonNegative(data['executedQuantity']);
    if (executed > 0) return executed;
    return ProjectCosts.nonNegative(data['contractQuantity']);
  }

  // ============================================================
  // الحفظ: التكاليف الفعلية
  // ============================================================

  Future<void> _saveActualCosts() async {
    if (_saving) return;

    // التحقق من أسطر التكاليف الفعلية إن أدخل المشرف شيئًا منها.
    if (_actualLines.isNotEmpty) {
      final errors = _actualLines.validate();

      if (errors.isNotEmpty) {
        AppWidgets.showWarning(
          context,
          'راجع التكاليف الفعلية:\n' + errors.take(3).join('\n'),
        );
        return;
      }
    }

    final user = _auth.currentUser;
    if (user == null) {
      AppWidgets.showError(context, 'انتهت جلسة تسجيل الدخول؛ سجل الدخول مجددًا.');
      return;
    }

    // ==========================================================
    // قبل الحفظ: هل تتجاوز التكاليف الفعلية المخططة؟
    // ==========================================================
    // المخططة يحددها مدير التكلفة والإنتاج. إن تجاوزها المشرف:
    //   • يُرفع طلب «تجاوز التكاليف» إليه ويظهر في صفحته،
    //   • ولا تُحفظ أي تكلفة حتى يوافق — تمامًا كما في الكمية الإضافية.
    // قراءة أحدث نسخة من البند: المدير قد يكون وافق للتو على تجاوز سابق،
    // والقرار لا يُبنى على بيانات قديمة في الذاكرة.
    Map<String, dynamic> itemForCosts = _itemData ?? const <String, dynamic>{};
    try {
      final fresh =
          await _firestore.collection('items').doc(widget.itemId).get();
      final freshData = fresh.data();
      if (fresh.exists && freshData != null) {
        itemForCosts = freshData;
        if (mounted) {
          setState(() {
            _itemData = <String, dynamic>{...?_itemData, ...freshData};
          });
        }
      }
    } catch (e) {
      debugPrint('تعذر قراءة أحدث بيانات البند قبل حفظ التكاليف: $e');
    }

    final double plannedCost = ProjectCosts.totalOf(itemForCosts);
    if (plannedCost > 0 && _actualLines.isNotEmpty) {
      // نحسب الإجمالي بنفس طريقة المعاملة: أسعار مدير التكلفة تُنعكس على
      // كميات المشرف، ثم يُجمع الناتج. الرجوع إلى grandTotal الخام عند
      // تعذّر الانعكاس يحفظ ألا تتوقف الواجهة بلا داعٍ.
      double enteredCost = _actualLines.grandTotal;
      try {
        final quantity = _quantityOf(itemForCosts);
        final plannedLines = CostLines.fromData(
          itemForCosts,
          contractQuantity: quantity,
          unit: _stringValue(itemForCosts['unit']),
        );
        enteredCost = CostPrices.mirrorPlannedPrices(
          planned: plannedLines,
          actual: _actualLines,
        ).grandTotal;
      } catch (e) {
        debugPrint('تعذر حساب إجمالي التكاليف المنعكسة: $e');
      }
      final CostOverrunAllowance allowance =
          CostOverrunAllowance.fromData(itemForCosts);
      final CostOverrunPlan plan = CostOverrunPlan.of(
        plannedCost: plannedCost,
        actualCost: ProjectCosts.actualTotalOf(itemForCosts),
        enteredCost: enteredCost,
        approvedPercent: allowance.approvedPercent,
        overrunApproved: allowance.approved,
      );

      if (plan.needsRequest) {
        // طلب سابق لا يزال عند المدير: لا نكرر الطلب، ولا نحفظ شيئًا.
        // القراءة من Firestore لا من الذاكرة: الطلب قد يكون أُرسل من
        // جهاز آخر أو من جلسة سابقة.
        ItemApproval? existing = _pendingCost;
        if (existing == null) {
          try {
            existing = await ItemApprovals.pendingFor(
              itemId: widget.itemId,
              projectId: widget.projectId,
              kind: ApprovalKind.costOverrun,
            );
          } catch (e) {
            debugPrint('تعذر فحص طلب التجاوز المعلّق: $e');
          }
        }

        if (existing != null) {
          if (mounted) {
            setState(() => _pendingCost = existing);
            AppWidgets.showWarning(
              context,
              'طلب تجاوز التكاليف لا يزال قيد مراجعة مدير التكلفة '
              'والإنتاج. لن تُحفظ التكاليف حتى تتم الموافقة.',
            );
          }
          return;
        }
        await _showCostOverrunDialog(plan: plan);
        return;
      }
    }

    setState(() => _saving = true);

    try {
      // إعادة فحص التكليف قبل الحفظ حتى لا يستمر المستخدم بعد تغيير الإسناد.
      final assignment = await _getCurrentAssignment(user.uid);
      if (assignment == null && !await _hasLegacyAssignment(user.uid)) {
        throw Exception(
          'لم يعد هذا البند مسندًا إلى حسابك. حدّث الصفحة أو راجع مدير التكلفة والإنتاج.',
        );
      }

      final itemDoc = await _firestore
          .collection('items')
          .doc(widget.itemId)
          .get();
      if (!itemDoc.exists ||
          _stringValue(itemDoc.data()?['projectId']) != widget.projectId) {
        throw Exception('تعذر التحقق من البند أو المشروع.');
      }

      final detailsRef =
          _firestore.collection('item_details').doc(widget.itemId);
      final detailsDoc = await detailsRef.get();
      final currentDetails = detailsDoc.data() ?? <String, dynamic>{};

      if (detailsDoc.exists) {
        final assigned = _stringValue(currentDetails['supervisorId']);
        final legacyAssigned = _stringValue(currentDetails['driverId']);

        if (assigned.isNotEmpty &&
            assigned != user.uid &&
            legacyAssigned != user.uid) {
          throw Exception('تفاصيل البند لم تعد مسندة إلى حسابك.');
        }
      }

      // تحديث التكاليف فقط مع إبقاء بيانات الاستهلاك السابقة دون تغيير.
      final detailsUpdate = <String, dynamic>{
        'updatedAt': FieldValue.serverTimestamp(),
      };
      final itemUpdate = <String, dynamic>{
        'updatedAt': FieldValue.serverTimestamp(),
      };

      // نقرأ أسعار المدير داخل المعاملة، ثم نطبقها على كميات المشرف.
      // إعادة محاولة المعاملة تمنع استرجاع سعر قديم عند الحفظ المتزامن.
      final enteredLines = _actualLines;
      Map<String, dynamic> actualData = const <String, dynamic>{};
      final itemRef = _firestore.collection('items').doc(widget.itemId);
      await _firestore.runTransaction((transaction) async {
        final latestDoc = await transaction.get(itemRef);
        final latest = latestDoc.data();
        if (latest == null || _stringValue(latest['projectId']) != widget.projectId) {
          throw Exception('تعذر التحقق من البند أو المشروع.');
        }
        if (enteredLines.isNotEmpty) {
          final quantity = _quantityOf(latest);
          final planned = CostLines.fromData(
            latest, contractQuantity: quantity,
            unit: _stringValue(latest['unit']),
          );
          if (!SupervisorCostLines.sameSelection(
              _allowedCostLabels,
              SupervisorCostLines.selectedNames(
                planned,
                isSanaaScope: _isSanaaProject,
              ))) {
            throw Exception('غيّر المدير أسطر تكاليف البند منذ فتح الصفحة. '
                'احتفظ بملاحظات كمياتك ثم حدّث الصفحة قبل الحفظ.');
          }
          final priced = CostPrices.mirrorPlannedPrices(
            planned: planned, actual: enteredLines,
          );
          actualData = priced.toSaveData(actual: true, contractQuantity: quantity);
          final delta = ProjectCosts.actualTotalOf(actualData) -
              ProjectCosts.actualTotalOf(latest);
          if (delta.abs() > 0.000001) {
            transaction.set(_firestore.collection('item_cost_changes').doc(), {
              'projectId': widget.projectId,
              'itemId': widget.itemId,
              'kind': 'supervisor',
              'amount': delta,
              'createdBy': user.uid,
              'createdAt': FieldValue.serverTimestamp(),
            });
          }
          detailsUpdate.addAll(actualData);
          itemUpdate.addAll(actualData);
          detailsUpdate[ProjectCosts.actualByField] = user.uid;
          detailsUpdate[ProjectCosts.actualAtField] = FieldValue.serverTimestamp();
          itemUpdate[ProjectCosts.actualByField] = user.uid;
          itemUpdate[ProjectCosts.actualAtField] = FieldValue.serverTimestamp();
        }
        transaction.set(detailsRef, detailsUpdate, SetOptions(merge: true));
        transaction.set(itemRef, itemUpdate, SetOptions(merge: true));
      });

      // تكاليف المشروع = مجموع بنوده.
      ProjectCostTotals? projectTotals;
      try {
        projectTotals =
            await ProjectCostSync.applyTotals(widget.projectId);

        if (mounted) {
          setState(() => _projectTotals = projectTotals);
        }
      } catch (e) {
        debugPrint('تعذرت مزامنة تكاليف المشروع: $e');
      }

      if (!mounted) return;

      setState(() {
        _detailsData = <String, dynamic>{
          ...currentDetails,
          ...detailsUpdate,
        };
      });

      final actualTotal =
          ProjectCosts.toDouble(actualData[ProjectCosts.actualTotalField]);

      final successMessage = <String>[
        'تم حفظ التكاليف الفعلية بنجاح.',
        if (actualTotal > 0)
          'تكلفة البند الفعلية: '
              '${ProjectCosts.formatMoney(actualTotal)}',
        if (projectTotals != null)
          'إجمالي تكلفة المشروع: '
              '${ProjectCosts.formatMoney(projectTotals.displayTotal)}',
      ].join('\n');

      AppWidgets.showSuccess(context, successMessage);
    } catch (e) {
      if (!mounted) return;
      AppWidgets.showError(context, 'تعذر حفظ التكاليف الفعلية:\n$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // ============================================================
  // تجاوز التكاليف: الطلب من مدير التكلفة والإنتاج
  // ============================================================

  /// يوضح للمشرف أن تكاليفه تجاوزت المخططة، ويرسل طلب التجاوز.
  ///
  /// لا تُحفظ أي تكلفة قبل الموافقة، ويظهر طلب الموافقة في أيقونة
  /// «تجاوزت التكاليف» بلوحة مدير التكلفة والإنتاج، بينما ينشئ المشرف
  /// طلب الاحتياج بنفسه من أيقونة «طلب احتياج».
  Future<void> _showCostOverrunDialog({required CostOverrunPlan plan}) async {
    final user = _auth.currentUser;
    if (user == null) {
      AppWidgets.showError(context, 'انتهت جلسة تسجيل الدخول; سجل الدخول مجددًا.');
      return;
    }

    final double suggested = plan.excessCost
        .clamp(0, plan.plannedCost * maxCostOverrunPercent / 100)
        .toDouble();
    final controller = TextEditingController(
      text: suggested > 0 ? ProjectCosts.toEditText(suggested) : '',
    );
    final noteController = TextEditingController();

    double excess = suggested;
    String? errorText;

    final input = await showDialog<_ExtraRequestInput>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final double percent =
              plan.plannedCost > 0 ? excess / plan.plannedCost * 100 : 0;

          return AlertDialog(
            title: const Row(
              children: <Widget>[
                Icon(Icons.trending_up, color: AppColors.danger),
                SizedBox(width: 10),
                Expanded(child: Text('تجاوزت التكاليف المخططة')),
              ],
            ),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      'إجمالي التكاليف الفعلية للبند يتجاوز التكلفة المخططة '
                      'التي حددها مدير التكلفة والإنتاج. أدخل مقدار التجاوز '
                      'المطلوب ويُرسل الطلب إليه للموافقة.',
                      style: AppTextStyles.bodySecondary,
                    ),
                    AppSpacing.verticalMd,
                    AppInfoRow(
                      label: 'التكلفة المخططة',
                      value: ProjectCosts.formatMoney(plan.plannedCost),
                      icon: Icons.assignment_outlined,
                    ),
                    AppSpacing.verticalXs,
                    AppInfoRow(
                      label: 'الفعلية المسجّلة حاليًا',
                      value: ProjectCosts.formatMoney(plan.actualCost),
                      icon: Icons.done_all,
                    ),
                    AppSpacing.verticalXs,
                    AppInfoRow(
                      label: 'إجمالي الفعلية بعد الإدخال',
                      value: ProjectCosts.formatMoney(plan.totalAfter),
                      icon: Icons.add,
                    ),
                    AppSpacing.verticalXs,
                    AppInfoRow(
                      label: 'أقصى تجاوز مسموح',
                      value: '${ProjectCosts.formatMoney(
                        plan.plannedCost * maxCostOverrunPercent / 100,
                      )} (${ProjectCosts.formatNumber(maxCostOverrunPercent)}%)',
                      icon: Icons.speed_outlined,
                    ),
                    AppSpacing.verticalMd,
                    TextField(
                      controller: controller,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      autofocus: true,
                      decoration: InputDecoration(
                        labelText: 'مقدار التجاوز المطلوب',
                        hintText: 'مثال: 5000',
                        suffixText: ProjectCosts.currency,
                        prefixIcon: const Icon(Icons.payments_outlined),
                        errorText: errorText,
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (value) {
                        final parsed = _toDouble(value.trim());
                        final double maxExcess =
                            plan.plannedCost * maxCostOverrunPercent / 100;
                        setDialogState(() {
                          excess = parsed ?? 0;
                          if (parsed == null || parsed <= 0) {
                            errorText = 'أدخل مقدارًا أكبر من صفر';
                          } else if (parsed > maxExcess) {
                            errorText =
                                'الحد الأقصى ${ProjectCosts.formatMoney(maxExcess)}';
                          } else {
                            errorText = null;
                          }
                        });
                      },
                    ),
                    AppSpacing.verticalSm,
                    AppInfoRow(
                      label: 'النسبة من التكلفة المخططة',
                      value: '${ProjectCosts.formatNumber(percent)}%',
                      icon: Icons.percent,
                    ),
                    AppSpacing.verticalSm,
                    Text(
                      'لا تُحفظ أي تكلفة الآن؛ بعد موافقة مدير التكلفة '
                      'والإنتاج يرتفع الحد المسموح للبند وتستطيع حفظ '
                      'تكاليفك من جديد.',
                      style: AppTextStyles.small,
                    ),
                    if (plan.exceedsCap) ...<Widget>[
                      AppSpacing.verticalSm,
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.danger.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'تجاوزك يتخطى الحد الأقصى المسموح '
                          '(${ProjectCosts.formatNumber(maxCostOverrunPercent)}% '
                          'من المخططة). لن يستطيع المدير اعتماد أكثر من '
                          '${ProjectCosts.formatMoney(
                            plan.plannedCost * maxCostOverrunPercent / 100,
                          )}، لذا بعد الموافقة خفّض تكاليفك إلى ما لا يتجاوز '
                          '${ProjectCosts.formatMoney(plan.maxAllowedCost)} '
                          'لتُحفظ.',
                          style: AppTextStyles.small.copyWith(
                            color: AppColors.danger,
                          ),
                        ),
                      ),
                    ],
                    AppSpacing.verticalMd,
                    TextField(
                      controller: noteController,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'سبب التجاوز (اختياري)',
                        hintText: 'مثال: ارتفاع أسعار المواد أو زيادة كميات',
                        prefixIcon: Icon(Icons.notes_outlined),
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('إلغاء'),
              ),
              ElevatedButton.icon(
                onPressed: () {
                  final parsed = _toDouble(controller.text.trim());
                  final double maxExcess =
                      plan.plannedCost * maxCostOverrunPercent / 100;
                  if (parsed == null || parsed <= 0) {
                    setDialogState(
                      () => errorText = 'أدخل مقدارًا أكبر من صفر',
                    );
                    return;
                  }
                  if (parsed > maxExcess) {
                    setDialogState(
                      () => errorText =
                          'الحد الأقصى ${ProjectCosts.formatMoney(maxExcess)}',
                    );
                    return;
                  }
                  Navigator.pop(
                    dialogContext,
                    _ExtraRequestInput(
                      extra: parsed,
                      note: noteController.text.trim(),
                    ),
                  );
                },
                icon: const Icon(Icons.send),
                label: const Text('إرسال إلى مدير التكلفة والإنتاج'),
              ),
            ],
          );
        },
      ),
    );

    controller.dispose();
    noteController.dispose();

    if (!mounted || input == null) return;

    final double percent = plan.plannedCost > 0
        ? (input.extra / plan.plannedCost * 100)
            .clamp(0, maxCostOverrunPercent)
            .toDouble()
        : 0;

    final item = _itemData ?? const <String, dynamic>{};

    try {
      await ItemApprovals.request(
        itemId: widget.itemId,
        projectId: widget.projectId,
        kind: ApprovalKind.costOverrun,
        itemName: _itemName(item),
        typeName: _stringValue(item['typeName']),
        unit: _stringValue(item['unit']),
        note: input.note.isEmpty
            ? 'تجاوزت التكاليف الفعلية التكلفة المخططة للبند'
            : input.note,
        requestedBy: user.uid,
        plannedCost: plan.plannedCost,
        actualCost: plan.actualCost,
        // المبلغ الذي يُعرض للمدير هو ما يمكن اعتماده فعلًا (المخططة +
        // التجاوز المطلوب)، لا إجماليًا يتخطى السقف فلا يمكن قبوله أصلًا.
        enteredCost: plan.plannedCost + input.extra,
        requestedPercent: percent,
        requestedQuantity: input.extra,
        requestedTotal: plan.plannedCost + input.extra,
      );
    } on ItemApprovalException catch (error) {
      if (mounted) AppWidgets.showError(context, error.message);
      return;
    } catch (error) {
      if (mounted) {
        AppWidgets.showError(
          context,
          'تعذر إرسال طلب تجاوز التكاليف إلى مدير التكلفة والإنتاج.\n$error',
        );
      }
      return;
    }

    if (!mounted) return;

    // إعادة قراءة الطلب المعلّق ليظهر شريط «قيد المراجعة» فورًا
    // ويُمنع أي محاولة حفظ جديدة حتى تتم الموافقة.
    try {
      final justSent = await ItemApprovals.pendingFor(
        itemId: widget.itemId,
        projectId: widget.projectId,
        kind: ApprovalKind.costOverrun,
      );
      if (mounted && justSent != null) {
        setState(() => _pendingCost = justSent);
      }
    } catch (_) {
      // لا يهم: النجاح في الإرسال هو الأهم.
    }

    if (!mounted) return;

    AppWidgets.showSuccess(
      context,
      'تم إيقاف الحفظ وإرسال طلب تجاوز التكاليف '
      '${ProjectCosts.formatMoney(input.extra)} إلى مدير التكلفة والإنتاج. '
      'لن تُحفظ التكاليف حتى تتم الموافقة. ويمكنك من أيقونة '
      '«طلب احتياج» إنشاء طلب للمشتريات.',
    );
  }

  // ============================================================
  // تسجيل الكمية المنفذة
  // ============================================================

  // ============================================================
  // الكمية الإضافية والوقت: الطلب من مدير إدارة المشاريع
  // ============================================================

  /// إرسال طلب إلى المسؤول: الكمية/الوقت إلى مدير إدارة المشاريع،
  /// والتكاليف إلى مدير التكلفة والإنتاج.
  ///
  /// كل الطلبات تمر من هنا؛ والفشل يُعرض برسالة عربية صريحة
  /// بدل أن يضيع الطلب بصمت.
  Future<bool> _sendApprovalRequest({
    required String kind,
    required double contractQuantity,
    required double executedQuantity,
    required double totalAfter,
    required double requestedQuantity,
    required double requestedPercent,
    double requestedDays = 0,
    String note = '',
  }) async {
    final user = _auth.currentUser;

    if (user == null) {
      if (mounted) {
        AppWidgets.showError(
          context,
          'انتهت جلسة تسجيل الدخول؛ سجل الدخول مجددًا.',
        );
      }
      return false;
    }

    final item = _itemData ?? const <String, dynamic>{};

    try {
      await ItemApprovals.request(
        itemId: widget.itemId,
        projectId: widget.projectId,
        kind: kind,
        itemName: _itemName(item),
        typeName: _stringValue(item['typeName']),
        unit: _stringValue(item['unit']),
        contractQuantity: contractQuantity,
        executedQuantity: executedQuantity,
        requestedQuantity: requestedQuantity,
        requestedTotal: totalAfter,
        requestedPercent: requestedPercent,
        requestedDays: requestedDays,
        note: note,
        requestedBy: user.uid,
      );
    } on ItemApprovalException catch (error) {
      if (mounted) AppWidgets.showError(context, error.message);
      return false;
    } catch (error) {
      if (mounted) {
        AppWidgets.showError(
          context,
          'تعذر إرسال الطلب إلى ${ApprovalKind.approverLabel(kind)}:\n'
              '$error',
        );
      }
      return false;
    }

    // تحديث حالة «قيد المراجعة» في الصفحة فورًا.
    ItemApproval? pending;
    try {
      pending = await ItemApprovals.pendingFor(itemId: widget.itemId, projectId: widget.projectId);
    } catch (_) {
      pending = null;
    }

    if (mounted) setState(() => _pendingExtra = pending);

    return true;
  }

  /// نافذة «كمية إضافية».
  ///
  /// تُفتح في حالتين:
  ///   1) تلقائيًا حين يتجاوز مجموع (المنفذة + المدخلة) الكمية التعاقدية.
  ///   2) من زر «طلب كمية إضافية» في بطاقة البند.
  ///
  /// الكمية المطلوبة تُدخل بالوحدات (لا بالنسبة) لأنها لغة الميدان،
  /// وتُحوَّل إلى نسبة بسقف 20% لحظة الإرسال.
  Future<void> _showExtraQuantityDialog({
    required double suggestedExtra,
    double enteredQuantity = 0,
  }) async {
    final item = _itemData ?? const <String, dynamic>{};
    final unit = _stringValue(item['unit']);
    final allowance =
        _allowance ?? ItemAllowance.fromData(item);
    final double contract = allowance.contractQuantity;
    final double executed = allowance.executedQuantity;

    if (contract <= 0) {
      AppWidgets.showWarning(
        context,
        'الكمية التعاقدية لهذا البند غير محددة، فلا يمكن طلب كمية '
        'إضافية. راجع مدير التكلفة والإنتاج لتحديد الكمية التعاقدية أولًا.',
      );
      return;
    }

    // سقف الكمية الإضافية = 20% من الكمية التعاقدية.
    final double maxExtra =
        contract * maxExtraQuantityPercent / 100;

    final double initialExtra =
        suggestedExtra.clamp(0, maxExtra).toDouble();

    final controller = TextEditingController(
      text: initialExtra > 0
          ? ProjectCosts.toEditText(initialExtra)
          : '',
    );
    final noteController = TextEditingController();

    double extra = initialExtra;
    String? errorText;

    // نوع الإجراء داخل النافذة: زيادة كمية (موافقة حتى 20%)
    // أو زيادة وقت (يوم أو يومان يضيفهما مدير إدارة المشاريع).
    String actionType = 'quantity';
    int timeDays = 1;

    final input = await showDialog<_ExtraRequestInput>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final double total = contract + extra;
            final double percent =
                contract > 0 ? extra / contract * 100 : 0;

            return AlertDialog(
              title: Row(
                children: [
                  Icon(
                    actionType == 'time'
                        ? Icons.more_time
                        : Icons.add_chart,
                    color: AppColors.warning,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      actionType == 'time'
                          ? 'زيادة وقت'
                          : 'كمية إضافية',
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 430,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'مجموع الكمية المنفذة يتجاوز الكمية التعاقدية '
                        'لهذا البند. حدد نوع الإجراء المطلوب ثم أرسل '
                        'الطلب إلى مدير إدارة المشاريع للموافقة.',
                        style: AppTextStyles.bodySecondary,
                      ),
                      AppSpacing.verticalMd,
                      DropdownButtonFormField<String>(
                        value: actionType,
                        decoration: const InputDecoration(
                          labelText: 'نوع الإجراء',
                          prefixIcon: Icon(Icons.tune),
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'quantity',
                            child: Text('زيادة كمية'),
                          ),
                          DropdownMenuItem(
                            value: 'time',
                            child: Text('زيادة وقت'),
                          ),
                        ],
                        onChanged: (value) {
                          if (value == null) return;
                          setDialogState(() => actionType = value);
                        },
                      ),
                      AppSpacing.verticalMd,
                      if (actionType == 'quantity') ...[
                        AppInfoRow(
                          label: 'الكمية التعاقدية',
                          value: '${_formatNumber(contract)} $unit',
                          icon: Icons.assignment_outlined,
                        ),
                      AppSpacing.verticalXs,
                      AppInfoRow(
                        label: 'الكمية المنفذة',
                        value: '${_formatNumber(executed)} $unit',
                        icon: Icons.done_all,
                      ),
                      if (enteredQuantity > 0) ...[
                        AppSpacing.verticalXs,
                        AppInfoRow(
                          label: 'الكمية المدخلة الآن',
                          value:
                              '${_formatNumber(enteredQuantity)} $unit',
                          icon: Icons.add,
                        ),
                      ],
                      AppSpacing.verticalXs,
                      AppInfoRow(
                        label: 'أقصى كمية إضافية مسموحة',
                        value: '${_formatNumber(maxExtra)} $unit '
                            '(${_formatNumber(maxExtraQuantityPercent)}%)',
                        icon: Icons.speed_outlined,
                      ),
                      AppSpacing.verticalMd,
                      TextField(
                        controller: controller,
                        keyboardType:
                            const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        autofocus: true,
                        decoration: InputDecoration(
                          labelText: 'الكمية الإضافية المطلوبة',
                          hintText: 'مثال: 50',
                          suffixText: unit.isEmpty ? null : unit,
                          prefixIcon: const Icon(Icons.add_chart),
                          errorText: errorText,
                          border: const OutlineInputBorder(),
                        ),
                        onChanged: (value) {
                          final double? parsed = _toDouble(value.trim());

                          setDialogState(() {
                            extra = parsed ?? 0;
                            if (parsed == null || parsed <= 0) {
                              errorText =
                                  'أدخل كمية إضافية أكبر من صفر';
                            } else if (parsed > maxExtra) {
                              errorText =
                                  'الحد الأقصى ${_formatNumber(maxExtra)} '
                                  '$unit';
                            } else {
                              errorText = null;
                            }
                          });
                        },
                      ),
                      AppSpacing.verticalSm,
                      AppInfoRow(
                        label: 'النسبة من الكمية التعاقدية',
                        value: '${_formatNumber(percent)}%',
                        icon: Icons.percent,
                      ),
                      AppSpacing.verticalXs,
                      AppInfoRow(
                        label: 'إجمالي المنفذ بعد الموافقة',
                        value: '${_formatNumber(total)} $unit',
                        icon: Icons.stacked_line_chart,
                      ),
                      AppSpacing.verticalSm,
                      Text(
                        'لا تُحفظ أي كمية الآن؛ بعد موافقة مدير إدارة '
                        'المشاريع يُضاف إلى الحد المسموح للبند وتستطيع '
                        'تسجيل الكمية من جديد.',
                        style: AppTextStyles.small,
                      ),
                      ] else ...[
                        // ===== زيادة الوقت =====
                        AppInfoRow(
                          label: 'الكمية التعاقدية',
                          value: '${_formatNumber(contract)} $unit',
                          icon: Icons.assignment_outlined,
                        ),
                        AppSpacing.verticalXs,
                        AppInfoRow(
                          label: 'الكمية المنفذة',
                          value: '${_formatNumber(executed)} $unit',
                          icon: Icons.done_all,
                        ),
                        AppSpacing.verticalSm,
                        Text(
                          'اختر مدة الزيادة التي يعتمدها مدير إدارة '
                          'المشاريع (يوم أو يومان):',
                          style: AppTextStyles.bodySecondary,
                        ),
                        RadioListTile<int>(
                          value: 1,
                          groupValue: timeDays,
                          dense: true,
                          title: const Text('يوم واحد'),
                          contentPadding: EdgeInsets.zero,
                          onChanged: (value) {
                            if (value != null) {
                              setDialogState(() => timeDays = value);
                            }
                          },
                        ),
                        RadioListTile<int>(
                          value: 2,
                          groupValue: timeDays,
                          dense: true,
                          title: const Text('يومان'),
                          contentPadding: EdgeInsets.zero,
                          onChanged: (value) {
                            if (value != null) {
                              setDialogState(() => timeDays = value);
                            }
                          },
                        ),
                        AppSpacing.verticalSm,
                        Text(
                          'لا تُحتسب الأيام قبل الموافقة؛ بعدها يُضاف '
                          'التمديد إلى تاريخ انتهاء البند.',
                          style: AppTextStyles.small,
                        ),
                      ],
                      AppSpacing.verticalMd,
                      TextField(
                        controller: noteController,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'سبب الطلب (اختياري)',
                          hintText: 'مثال: زيادة في أطوال الطريق',
                          prefixIcon: Icon(Icons.notes_outlined),
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('إلغاء'),
                ),
                ElevatedButton.icon(
                  onPressed: () {
                    // زيادة الوقت: تُرسل بطلب تمديد (يوم أو يومان).
                    if (actionType == 'time') {
                      Navigator.pop(
                        dialogContext,
                        _ExtraRequestInput(
                          extra: 0,
                          note: noteController.text.trim(),
                          isTime: true,
                          days: timeDays,
                        ),
                      );
                      return;
                    }

                    final double? parsed =
                        _toDouble(controller.text.trim());

                    if (parsed == null || parsed <= 0) {
                      setDialogState(() {
                        errorText = 'أدخل كمية إضافية أكبر من صفر';
                      });
                      return;
                    }

                    if (parsed > maxExtra) {
                      setDialogState(() {
                        errorText = 'الحد الأقصى '
                            '${_formatNumber(maxExtra)} $unit';
                      });
                      return;
                    }

                    Navigator.pop(
                      dialogContext,
                      _ExtraRequestInput(
                        extra: parsed,
                        note: noteController.text.trim(),
                      ),
                    );
                  },
                  icon: const Icon(Icons.send),
                  label: const Text('إرسال إلى مدير إدارة المشاريع'),
                ),
              ],
            );
          },
        );
      },
    );

    controller.dispose();
    noteController.dispose();

    if (!mounted || input == null) return;

    // ===== زيادة الوقت: طلب تمديد بدل طلب الكمية =====
    if (input.isTime) {
      final bool sentTime = await _sendApprovalRequest(
        kind: ApprovalKind.timeExtension,
        contractQuantity: contract,
        executedQuantity: executed,
        totalAfter: executed,
        requestedQuantity: 0,
        requestedPercent: 0,
        requestedDays: input.days.toDouble(),
        note: input.note.isEmpty
            ? 'طلب زيادة وقت بعد تجاوز الكمية التعاقدية'
            : input.note,
      );

      if (!mounted || !sentTime) return;

      AppWidgets.showSuccess(
        context,
        'تم إرسال طلب زيادة وقت '
        '(${input.days == 2 ? 'يومان' : 'يوم واحد'}) '
        'إلى مدير إدارة المشاريع. '
        'لا تُحتسب الأيام قبل الموافقة.',
      );
      return;
    }

    final double percent =
        (input.extra / contract * 100)
            .clamp(0, maxExtraQuantityPercent)
            .toDouble();

    final bool sent = await _sendApprovalRequest(
      kind: ApprovalKind.extraQuantity,
      contractQuantity: contract,
      executedQuantity: executed,
      totalAfter: contract + input.extra,
      requestedQuantity: input.extra,
      requestedPercent: percent,
      note: input.note.isEmpty
          ? 'تجاوزت الكمية المنفذة الكمية التعاقدية'
          : input.note,
    );

    if (!mounted || !sent) return;

    AppWidgets.showSuccess(
      context,
      'تم إرسال طلب كمية إضافية ${_formatNumber(input.extra)} $unit '
      'إلى مدير إدارة المشاريع. '
      'لن تُحفظ الكمية حتى تتم الموافقة.',
    );
  }

  /// يضيف الكمية التي يدخلها المشرف إلى `executedQuantity`
  /// في معاملة واحدة، فلا تضيع أي إضافة عند تعدد الأجهزة،
  /// ولا تتجاوز الكمية التعاقدية.
  Future<void> _saveExecutedQuantity() async {
    if (_savingQuantity) return;

    final entered = _toDouble(_executedQuantityController.text);

    if (entered == null || entered <= 0) {
      AppWidgets.showWarning(
        context,
        'أدخل كمية منفذة صحيحة أكبر من صفر.',
      );
      return;
    }

    final user = _auth.currentUser;
    if (user == null) {
      AppWidgets.showError(
        context,
        'انتهت جلسة تسجيل الدخول؛ سجل الدخول مجددًا.',
      );
      return;
    }

    // ==========================================================
    // قراءة أحدث بيانات البند قبل القرار
    // ==========================================================
    // مدير إدارة المشاريع قد يكون وافق للتو على كمية أو رفض الطلب،
    // فالقرار لا يُبنى على بيانات قديمة (كان الطلب يظهر مرتين).
    try {
      final fresh =
          await _firestore.collection('items').doc(widget.itemId).get();
      final data = fresh.data();

      if (fresh.exists && data != null) {
        final freshAllowance = ItemAllowance.fromData(data);

        ItemApproval? pending;
        try {
          pending = await ItemApprovals.pendingFor(itemId: widget.itemId, projectId: widget.projectId);
        } catch (_) {
          pending = _pendingExtra;
        }

        if (mounted) {
          setState(() {
            _itemData = <String, dynamic>{...?_itemData, ...data};
            _allowance = freshAllowance;
            _pendingExtra = pending;
          });
        }
      }
    } catch (e) {
      debugPrint('تعذر تحديث بيانات البند قبل الحفظ: $e');
    }

    // ==========================================================
    // قبل الكتابة: هل يتجاوز الإدخال الحد المسموح؟
    // ==========================================================
    // إن تجاوز، تُفتح واجهة «كمية إضافية» (كمية أو وقت) ويُرسل
    // الطلب إلى مدير إدارة المشاريع، ولا تُحفظ الكمية حتى يوافق.
    final allowance =
        _allowance ?? ItemAllowance.fromData(_itemData ?? const {});
    final enteredDouble = entered;

    if (!allowance.isTimeExpired) {
      final plan = ExtraQuantityPlan.of(
        contractQuantity: allowance.contractQuantity,
        executedQuantity: allowance.executedQuantity,
        enteredQuantity: enteredDouble,
        approvedPercent: allowance.extraPercent,
        extraApproved: allowance.extraApproved,
      );

      if (plan.needsRequest) {
        await _showExtraQuantityDialog(
          suggestedExtra: plan.excessQuantity,
          enteredQuantity: enteredDouble,
        );
        return;
      }
    }

    setState(() => _savingQuantity = true);

    // تُعلن قبل try لتكون مرئية داخل catch عند رفع الطلب للمسؤول.
    double previousExecuted = 0;
    double newExecuted = 0;
    double contractQuantity = 0;
    bool requestedExtra = false;
    bool requestedTime = false;

    try {
      // إعادة التحقق من التكليف قبل الكتابة.
      final assignment = await _getCurrentAssignment(user.uid);
      if (assignment == null && !await _hasLegacyAssignment(user.uid)) {
        throw Exception(
          'لم يعد هذا البند مسندًا إلى حسابك. راجع مدير التكلفة والإنتاج.',
        );
      }

      final itemRef =
          _firestore.collection('items').doc(widget.itemId);

      await _firestore.runTransaction((transaction) async {
        final snapshot = await transaction.get(itemRef);

        if (!snapshot.exists) {
          throw Exception('البند غير موجود.');
        }

        final data = snapshot.data() ?? <String, dynamic>{};

        if (_stringValue(data['projectId']) != widget.projectId) {
          throw Exception('هذا البند لا يتبع المشروع المحدد.');
        }

        contractQuantity =
            ProjectCosts.nonNegative(data['contractQuantity']);
        previousExecuted =
            ProjectCosts.nonNegative(data['executedQuantity']);
        newExecuted = previousExecuted + entered;

        final allowance = ItemAllowance.fromData(data);

        // 1) زمن البند: مدة العقد من أول يوم تنفيذ + أي تمديد معتمد.
        if (allowance.isTimeExpired) {
          requestedTime = true;

          final end = allowance.effectiveEnd;

          throw Exception(
            'انتهى زمن هذا البند'
            '${end == null ? '' : ' في ${_formatDateValue(end)}'}'
            '. رُفع طلب تمديد إلى مدير إدارة المشاريع، '
            'ولا يمكن تسجيل كميات حتى تتم الموافقة.',
          );
        }

        // 2) الكمية: التعاقدية، وأي كمية إضافية لن تتجاوز 20% بموافقة
        //    مدير إدارة المشاريع.
        if (contractQuantity > 0 && newExecuted > allowance.maxQuantity) {
          final remaining = allowance.remaining;

          if (!allowance.extraApproved) {
            requestedExtra = true;

            throw Exception(
              'الكمية المضافة تتجاوز الكمية التعاقدية. '
              'المتبقي: ${_formatNumber(remaining)} '
              '${_stringValue(data['unit'])}. '
              'رُفع طلب كمية إضافية إلى مدير إدارة المشاريع '
              '(الحد الأقصى 20% من الكمية التعاقدية).',
            );
          }

          throw Exception(
            'الكمية المضافة تتجاوز الحد المسموح بعد الكمية الإضافية '
            '(${_formatNumber(allowance.extraPercent)}% من التعاقدية). '
            'المتبقي المسموح: ${_formatNumber(remaining)} '
            '${_stringValue(data['unit'])}',
          );
        }

        final updates = <String, dynamic>{
          'executedQuantity': newExecuted,
          'updatedAt': FieldValue.serverTimestamp(),
          'executionUpdatedBy': user.uid,
          'executionUpdatedAt': FieldValue.serverTimestamp(),
        };

        // أول يوم تنفيذ: يُسجَّل تلقائيًا من أول إدخال للمشرف،
        // ومنه يُحسب تاريخ انتهاء البند = البداية + مدة العقد.
        if (data['executionStartDate'] == null) {
          final start = DateTime.now();

          updates['executionStartDate'] = Timestamp.fromDate(start);
          updates['contractStartDate'] = Timestamp.fromDate(start);

          final days = ProjectCosts.nonNegative(data['durationDays']).round();
          if (days > 0) {
            updates['contractEndDate'] = Timestamp.fromDate(
              start.add(Duration(days: days)),
            );
          }
        }

        // تكلفة التنفيذ = تكلفة الوحدة × الكمية المنفذة الجديدة.
        final unitCost = ProjectCosts.totalUnitCost(data);
        if (unitCost > 0) {
          updates[ProjectCosts.executedCostField] = unitCost * newExecuted;
        }

        transaction.update(itemRef, updates);
      });

      // سجل التنفيذ: يظهر في صفحة المهندس وتقارير التنفيذ.
      final itemData = _itemData ?? const <String, dynamic>{};
      try {
        await _firestore.collection('item_executions').add(
          <String, dynamic>{
            'itemId': widget.itemId,
            'projectId': widget.projectId,
            'projectName': itemData['projectName'],
            'itemName': _itemName(itemData),
            'typeName': itemData['typeName'],
            'executedQuantity': entered,
            'executedQuantityBefore': previousExecuted,
            'executedQuantityAfter': newExecuted,
            'contractQuantity': contractQuantity,
            'unit': _stringValue(itemData['unit']),
            'source': 'supervisor',
            'createdBy': user.uid,
            'createdAt': FieldValue.serverTimestamp(),
          },
        );
      } catch (e) {
        debugPrint('تعذر تسجيل حركة التنفيذ: $e');
      }

      // مزامنة الكمية المنفذة إلى تفاصيل البند.
      try {
        await _firestore.collection('item_details').doc(widget.itemId).set(
          <String, dynamic>{
            'executedQuantity': newExecuted,
            'updatedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );
      } catch (e) {
        debugPrint('تعذر مزامنة الكمية في تفاصيل البند: $e');
      }

      // تحديث الحالة المحلية فورًا.
      if (mounted) {
        setState(() {
          _itemData = <String, dynamic>{
            ...(_itemData ?? const <String, dynamic>{}),
            'executedQuantity': newExecuted,
          };
          _detailsData = <String, dynamic>{
            ...(_detailsData ?? const <String, dynamic>{}),
            'executedQuantity': newExecuted,
          };
        });
      }

      ProjectCostTotals? projectTotals;
      try {
        projectTotals = await ProjectCostSync.applyTotals(widget.projectId);
      } catch (e) {
        debugPrint('تعذرت مزامنة تكاليف المشروع: $e');
      }

      _executedQuantityController.clear();

      if (!mounted) return;

      if (projectTotals != null) {
        setState(() => _projectTotals = projectTotals);
      }

      AppWidgets.showSuccess(
        context,
        'تم تسجيل الكمية المنفذة: ${_formatNumber(entered)} '
        '${_stringValue(_itemData?['unit'])}.\n'
        'إجمالي المنفذ بعد الإضافة: '
        '${_formatNumber(newExecuted)} '
        '${_stringValue(_itemData?['unit'])}',
      );
    } catch (e) {
      // رفع الطلب إلى مدير إدارة المشاريع إن كان السبب كمية أو زمنًا.
      if (requestedExtra || requestedTime) {
        final double excess = requestedExtra
            ? (newExecuted - contractQuantity)
                .clamp(0, double.infinity)
                .toDouble()
            : 0;
        final double percent = requestedExtra && contractQuantity > 0
            ? (excess / contractQuantity * 100)
                .clamp(0, maxExtraQuantityPercent)
                .toDouble()
            : 0;

        await _sendApprovalRequest(
          kind: requestedExtra
              ? ApprovalKind.extraQuantity
              : ApprovalKind.timeExtension,
          contractQuantity: contractQuantity,
          executedQuantity: previousExecuted,
          totalAfter: newExecuted,
          requestedQuantity: excess,
          requestedPercent: percent,
          note: requestedExtra
              ? 'تجاوزت الكمية المنفذة الكمية التعاقدية'
              : 'انتهى زمن البند',
        );
      }

      if (!mounted) return;
      AppWidgets.showError(
        context,
        'تعذر تسجيل الكمية المنفذة:\n'
        '${e.toString().replaceFirst('Exception: ', '')}',
      );
    } finally {
      if (mounted) setState(() => _savingQuantity = false);
    }
  }

  /// تنسيق تاريخ للعرض داخل الرسائل.
  String _formatDateValue(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}/${date.year}';

  // ============================================================
  // العرض
  // ============================================================

  String _itemName(Map<String, dynamic> item) {
    final name = _stringValue(item['name']);
    if (name.isNotEmpty) return name;
    final definition = _stringValue(item['itemDefinitionName']);
    if (definition.isNotEmpty) return definition;
    return _stringValue(item['typeName'], fallback: 'بدون اسم');
  }

  String _assigneeName(Map<String, dynamic> details) {
    final name = _stringValue(details['supervisorName']);
    if (name.isNotEmpty) return name;
    return _stringValue(details['driverName'], fallback: 'غير محدد');
  }

  // ============================================================
  // بطاقة تسجيل الكمية المنفذة
  // ============================================================

  Widget _buildExecutionCard() {
    final item = _itemData ?? const <String, dynamic>{};
    final unit = _stringValue(item['unit']);
    final allowance =
        _allowance ?? ItemAllowance.fromData(item);
    final contract = allowance.contractQuantity;
    final executed = allowance.executedQuantity;
    final maxQuantity = allowance.maxQuantity;

    final remaining = maxQuantity.isFinite
        ? (maxQuantity - executed).clamp(0.0, double.infinity).toDouble()
        : null;

    final progress = contract <= 0
        ? 0.0
        : (executed / contract).clamp(0.0, 1.0).toDouble();

    // «اكتملت» تعني استهلاك كل المسموح بعد الكمية الإضافية المعتمدة.
    final completed = maxQuantity.isFinite && executed >= maxQuantity;
    final timeExpired = allowance.isTimeExpired;
    final start = allowance.contractStart;
    final end = allowance.effectiveEnd;

    return AppCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if ((_allowance?.extraApproved ?? false) ||
              (_allowance?.extensionDays ?? 0) > 0) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.success.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.verified_outlined,
                    color: AppColors.success,
                    size: 20,
                  ),
                  AppSpacing.horizontalSm,
                  Expanded(
                    child: Text(
                      [
                        if (_allowance?.extraApproved ?? false)
                          'سمح لك مدير إدارة المشاريع بإدخال كمية إضافية حتى '
                              '${_formatNumber(_allowance!.extraPercent)}% '
                              'من الكمية التعاقدية.',
                        if ((_allowance?.extensionDays ?? 0) > 0)
                          'تم تمديد زمن البند '
                              '${_formatNumber(_allowance!.extensionDays)} يومًا.',
                      ].join(' '),
                      style: AppTextStyles.small.copyWith(
                        color: AppColors.success,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const AppSectionTitle(
            title: 'تسجيل الكمية المنفذة',
            subtitle:
                'أدخل الكمية التي نفذتها في هذا البند؛ تُضاف إلى الكمية '
                'المنفذة السابقة ولا تتجاوز الكمية التعاقدية (إلا بكمية '
                'إضافية معتمدة من مدير إدارة المشاريع بحد 20%)، وتُحدَّث معها '
                'تكلفة التنفيذ وتكاليف المشروع تلقائيًا. '
                'أول إدخال يسجّل تاريخ بداية البند ويُحسب منه تاريخ الانتهاء.',
            icon: Icons.playlist_add_check,
          ),
          _statStrip(<_StatData>[
            _StatData(
              'الكمية التعاقدية',
              contract <= 0 ? 'غير محددة' : '${_formatNumber(contract)} $unit',
              AppColors.primary,
            ),
            _StatData(
              'الكمية المنفذة',
              '${_formatNumber(executed)} $unit',
              AppColors.supervisor,
            ),
            _StatData(
              'المتبقي',
              remaining == null
                  ? 'غير محدد'
                  : '${_formatNumber(remaining)} $unit',
              remaining != null && remaining <= 0
                  ? AppColors.warning
                  : AppColors.success,
            ),
          ]),
          if (start != null) ...[
            AppSpacing.verticalSm,
            AppInfoRow(
              label: 'أول يوم تنفيذ (بداية البند)',
              value: _formatDateValue(start),
              icon: Icons.event_available_outlined,
            ),
          ],
          if (end != null) ...[
            AppSpacing.verticalSm,
            AppInfoRow(
              label: 'تاريخ انتهاء البند',
              value: _formatDateValue(end) +
                  (allowance.extensionDays > 0 ? ' (بعد تمديد)' : ''),
              icon: Icons.event_busy_outlined,
            ),
          ],
          if (allowance.extraApproved) ...[
            AppSpacing.verticalSm,
            AppInfoRow(
              label: 'كمية إضافية معتمدة من مدير إدارة المشاريع',
              value: '+${_formatNumber(allowance.extraAllowance)} $unit '
                  '(${_formatNumber(allowance.extraPercent)}%)',
              icon: Icons.verified_outlined,
            ),
          ],
          if (_pendingExtra != null) ...[
            AppSpacing.verticalSm,
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.warning.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.hourglass_top,
                    color: AppColors.warning,
                    size: 20,
                  ),
                  AppSpacing.horizontalSm,
                  Expanded(
                    child: Text(
                      _pendingExtra!.kind == ApprovalKind.timeExtension
                          ? 'طلب زيادة وقت قيد مراجعة مدير إدارة '
                              'المشاريع (${_pendingExtra!.requestedDays == 2 ? 'يومان' : 'يوم واحد'}). '
                              'لا تُحتسب الأيام قبل الموافقة.'
                          : 'طلب كمية إضافية قيد مراجعة مدير إدارة '
                              'المشاريع: '
                              '+${_formatNumber(_pendingExtra!.effectiveQuantity)} '
                              '$unit '
                              '(${_formatNumber(_pendingExtra!.effectivePercent)}%). '
                              'لا يمكن تجاوز الكمية التعاقدية حتى تتم الموافقة.',
                      style: AppTextStyles.small.copyWith(
                        color: AppColors.warning,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (!allowance.extraApproved && allowance.isOverContract) ...[
            AppSpacing.verticalSm,
            Text(
              'الكمية المنفذة تجاوزت الكمية التعاقدية دون موافقة. '
              'راجع مدير إدارة المشاريع.',
              style: AppTextStyles.small.copyWith(color: AppColors.danger),
            ),
          ],
          if (timeExpired) ...[
            AppSpacing.verticalSm,
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.danger.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Text(
                'انتهى زمن هذا البند. رُفع طلب تمديد إلى مدير التكلفة '
                'والإنتاج، ولا يمكن تسجيل كميات حتى تتم الموافقة.',
                style: AppTextStyles.small,
              ),
            ),
          ],
          AppSpacing.verticalMd,
          AppProgress(
            value: progress,
            label: 'نسبة التنفيذ',
            progressColor: AppColors.supervisor,
          ),
          AppSpacing.verticalMd,
          AppNumberField(
            controller: _executedQuantityController,
            label: 'الكمية المنفذة المضافة',
            hint: 'أدخل الكمية التي أنجزتها الآن',
            suffixText: unit.isEmpty ? null : unit,
            prefixIcon: Icons.add_chart,
            enabled: !completed && !timeExpired,
          ),
          if (completed) ...[
            AppSpacing.verticalSm,
            Text(
              'اكتملت الكمية التعاقدية لهذا البند.',
              style: AppTextStyles.small.copyWith(color: AppColors.success),
              textAlign: TextAlign.center,
            ),
          ],
          AppSpacing.verticalMd,
          AppButton(
            label: 'إضافة الكمية المنفذة',
            icon: Icons.add_task,
            expanded: true,
            loading: _savingQuantity,
            onPressed: completed || timeExpired || _savingQuantity
                ? null
                : _saveExecutedQuantity,
          ),
          if (completed && _pendingExtra == null) ...[
            AppSpacing.verticalSm,
            Text(
              'استُهلكت الكمية المسموحة لهذا البند. إن كانت لديك كمية '
              'أخرى فاطلب كمية إضافية من مدير إدارة المشاريع.',
              style: AppTextStyles.small,
              textAlign: TextAlign.center,
            ),
          ],
          if (contract > 0 && !timeExpired) ...[
            AppSpacing.verticalSm,
            AppOutlinedButton(
              label: _pendingExtra == null
                  ? 'طلب كمية إضافية'
                  : 'طلب كمية إضافية (قيد المراجعة)',
              icon: Icons.add_chart_outlined,
              expanded: true,
              onPressed: _savingQuantity || _pendingExtra != null
                  ? null
                  : () => _showExtraQuantityDialog(
                        suggestedExtra: 0,
                      ),
            ),
          ],
        ],
      ),
    );
  }

  /// ترويسة البند: الاسم والمشروع وأهم ثلاثة أرقام في نظرة واحدة.
  Widget _buildHero() {
    final item = _itemData ?? const <String, dynamic>{};
    final details = _detailsData ?? const <String, dynamic>{};
    final unit = _stringValue(item['unit']);
    final allowance = _allowance ?? ItemAllowance.fromData(item);
    final contract = allowance.contractQuantity;
    final executed = allowance.executedQuantity;
    final maxQuantity = allowance.maxQuantity;

    final remaining = maxQuantity.isFinite
        ? (maxQuantity - executed).clamp(0.0, double.infinity).toDouble()
        : null;

    final progress = contract <= 0
        ? 0.0
        : (executed / contract).clamp(0.0, 1.0).toDouble();

    final typeName = _stringValue(item['typeName'], fallback: 'غير محدد');

    return AppDashboardHero(
      eyebrow: 'المشروع: '
          '${_stringValue(item['projectName'], fallback: widget.projectId)}',
      title: _itemName(item),
      subtitle: 'نوع البند: $typeName · مشرف البند: ${_assigneeName(details)}',
      icon: Icons.engineering_outlined,
      badgeText: _assignmentData?['active'] == true
          ? 'تكليف نشط'
          : 'تكليف من سجل قديم',
      badgeIcon: Icons.verified_user_outlined,
      badgeColor: AppColors.success,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final bool narrow = constraints.maxWidth < 480;

              final List<Widget> metrics = <Widget>[
                _heroMetric(
                  'الكمية التعاقدية',
                  contract <= 0
                      ? 'غير محددة'
                      : '${_formatNumber(contract)} $unit',
                  Icons.assignment_outlined,
                  narrow,
                ),
                _heroMetric(
                  'الكمية المنفذة',
                  '${_formatNumber(executed)} $unit',
                  Icons.done_all,
                  narrow,
                ),
                _heroMetric(
                  'المتبقي',
                  remaining == null
                      ? 'غير محدد'
                      : '${_formatNumber(remaining)} $unit',
                  Icons.pending_actions_outlined,
                  narrow,
                ),
              ];

              return Row(
                children: [
                  for (var i = 0; i < metrics.length; i++) ...[
                    if (i > 0) const SizedBox(width: 10),
                    Expanded(child: metrics[i]),
                  ],
                ],
              );
            },
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Text(
                'نسبة التنفيذ',
                style: AppTextStyles.small.copyWith(
                  color: AppColors.surface.withValues(alpha: 0.82),
                ),
              ),
              const Spacer(),
              Text(
                '${(progress * 100).toStringAsFixed(0)}%',
                style: AppTextStyles.small.copyWith(
                  color: AppColors.surface,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 6,
              backgroundColor: AppColors.surface.withValues(alpha: 0.18),
              color: AppColors.secondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _heroMetric(
    String label,
    String value,
    IconData icon,
    bool narrow,
  ) {
    final Widget labelText = Text(
      label,
      textAlign: narrow ? TextAlign.center : TextAlign.start,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: AppTextStyles.small.copyWith(
        color: AppColors.surface.withValues(alpha: 0.82),
        height: 1.35,
      ),
    );

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: narrow ? 8 : 12,
        vertical: 10,
      ),
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: AppColors.surface.withValues(alpha: 0.18),
        ),
      ),
      child: Column(
        crossAxisAlignment:
            narrow ? CrossAxisAlignment.center : CrossAxisAlignment.start,
        children: [
          if (narrow)
            labelText
          else
            Row(
              children: [
                Icon(
                  icon,
                  size: 15,
                  color: AppColors.surface.withValues(alpha: 0.8),
                ),
                const SizedBox(width: 6),
                Expanded(child: labelText),
              ],
            ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment:
                narrow ? Alignment.center : AlignmentDirectional.centerStart,
            child: Text(
              value,
              maxLines: 1,
              softWrap: false,
              style: const TextStyle(
                color: AppColors.surface,
                fontSize: 18,
                height: 1.3,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// عمودان على الشاشات العريضة: بيانات البند والمعدة يمينًا،
  /// وتسجيل الكمية يسارًا.
  Widget _buildWorkspace() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final bool wide = constraints.maxWidth >= 900;

        if (!wide) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildItemInfoCard(),
              AppSpacing.verticalMd,
              _buildEquipmentCard(),
              AppSpacing.verticalMd,
              _buildExecutionCard(),
            ],
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildItemInfoCard(),
                  AppSpacing.verticalMd,
                  _buildEquipmentCard(),
                ],
              ),
            ),
            AppSpacing.horizontalMd,
            Expanded(flex: 6, child: _buildExecutionCard()),
          ],
        );
      },
    );
  }

  Widget _buildItemInfoCard() {
    final item = _itemData ?? <String, dynamic>{};
    final details = _detailsData ?? <String, dynamic>{};

    final List<Widget> tiles = <Widget>[
      _infoTile(
        label: 'مشرف البند',
        value: _assigneeName(details),
        icon: Icons.person_outline,
        color: AppColors.supervisor,
      ),
      _infoTile(
        label: 'حالة التكليف',
        value: _assignmentData?['active'] == true
            ? 'نشط'
            : 'نشط من سجل قديم',
        icon: Icons.verified_user_outlined,
        color: AppColors.success,
      ),
      _infoTile(
        label: 'نوع البند',
        value: _stringValue(item['typeName'], fallback: 'غير محدد'),
        icon: Icons.category_outlined,
        color: AppColors.primary,
      ),
      _infoTile(
        label: 'المشروع',
        value: _stringValue(
          item['projectName'],
          fallback: widget.projectId,
        ),
        icon: Icons.business_outlined,
        color: AppColors.info,
      ),
    ];

    return AppCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppSectionTitle(
            title: 'بيانات البند',
            subtitle: 'التكليف والمشروع ونوع البند',
            icon: Icons.badge_outlined,
          ),
          LayoutBuilder(
            builder: (context, constraints) {
              const double gap = 10;
              final double tileWidth = (constraints.maxWidth - gap) / 2;

              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final tile in tiles)
                    SizedBox(width: tileWidth, child: tile),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _infoTile({
    required String label,
    required String value,
    required IconData icon,
    required Color color,
  }) {
    final Widget iconBox = Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icon, size: 18, color: color),
    );

    final Widget text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppTextStyles.small),
        const SizedBox(height: 2),
        Text(
          value,
          style: AppTextStyles.body.copyWith(
            fontWeight: FontWeight.w600,
            height: 1.5,
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 170) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                iconBox,
                const SizedBox(height: 8),
                text,
              ],
            );
          }

          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              iconBox,
              const SizedBox(width: 10),
              Expanded(child: text),
            ],
          );
        },
      ),
    );
  }

  Widget _buildEquipmentCard() {
    final details = _detailsData ?? <String, dynamic>{};

    // قد يعمل على البند أكثر من معدة.
    final equipmentNames = <String>[];
    final rawEquipmentNames = details['equipmentNames'];
    if (rawEquipmentNames is Iterable) {
      for (final value in rawEquipmentNames) {
        final name = (value ?? '').toString().trim();
        if (name.isNotEmpty) equipmentNames.add(name);
      }
    }
    if (equipmentNames.isEmpty) {
      final single = _stringValue(details['equipmentName']);
      if (single.isNotEmpty) equipmentNames.add(single);
    }

    final equipmentName = equipmentNames.isEmpty
        ? 'غير محددة'
        : equipmentNames.join(' + ');
    final equipmentCode = _stringValue(details['equipmentCode'], fallback: '—');
    final equipmentWorkUnit =
        _stringValue(details['equipmentWorkUnit'], fallback: 'غير محددة');
    final meter =
        _toDouble(details['equipmentCurrentMeterAtAssignment']);

    const Color tone = AppColors.movementDeptManager;

    return AppCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSectionTitle(
            title: 'المعدة المسندة',
            subtitle: equipmentNames.length > 1
                ? '${equipmentNames.length} معدات تعمل على البند'
                : null,
            icon: Icons.precision_manufacturing_outlined,
          ),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: tone.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: tone.withValues(alpha: 0.20)),
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: tone.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.construction_outlined,
                    color: tone,
                    size: 21,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        equipmentNames.length > 1
                            ? 'المعدات (${equipmentNames.length})'
                            : 'اسم المعدة',
                        style: AppTextStyles.small,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        equipmentName,
                        style: AppTextStyles.body.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          AppSpacing.verticalSm,
          _statStrip(<_StatData>[
            _StatData('كود المعدة', equipmentCode, AppColors.textPrimary),
            _StatData(
              'وحدة عمل المعدة',
              equipmentWorkUnit,
              AppColors.textPrimary,
            ),
            _StatData(
              'قراءة العداد وقت الإسناد',
              meter == null ? 'غير مسجلة' : _formatNumber(meter),
              AppColors.textPrimary,
            ),
          ]),
        ],
      ),
    );
  }

  /// شريط أرقام: بطاقات متجاورة على الشاشات المتوسطة، وصفوف مضغوطة على الهاتف.
  Widget _statStrip(List<_StatData> stats) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final bool narrow = constraints.maxWidth < 440;

        if (narrow) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < stats.length; i++) ...[
                if (i > 0) const SizedBox(height: 8),
                _statTile(stats[i], narrow),
              ],
            ],
          );
        }

        return Row(
          children: [
            for (var i = 0; i < stats.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(child: _statTile(stats[i], narrow)),
            ],
          ],
        );
      },
    );
  }

  Widget _statTile(_StatData stat, bool narrow) {
    final Color color = stat.color;

    final BoxDecoration decoration = BoxDecoration(
      color: color.withValues(alpha: 0.07),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: color.withValues(alpha: 0.18)),
    );

    final Widget valueText = Text(
      stat.value,
      maxLines: 1,
      softWrap: false,
      style: AppTextStyles.body.copyWith(
        fontWeight: FontWeight.w800,
        color: color,
      ),
    );

    if (narrow) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: decoration,
        child: Row(
          children: [
            Expanded(child: Text(stat.label, style: AppTextStyles.small)),
            const SizedBox(width: 8),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerEnd,
                child: valueText,
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: decoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            stat.label,
            style: AppTextStyles.small.copyWith(
              fontSize: 10.5,
              height: 1.35,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: valueText,
          ),
        ],
      ),
    );
  }

  Widget _buildLimitsCard() {
    return AppCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppSectionTitle(
            title: 'الكميات المخططة للتكليف',
            subtitle: 'من مدير التكلفة والإنتاج، للمقارنة فقط',
            icon: Icons.rule_outlined,
          ),
          _statStrip(<_StatData>[
            _StatData(
              'الوقود المخطط',
              _defaultFuelQuantity == null
                  ? 'غير محدد'
                  : '${_formatNumber(_defaultFuelQuantity)} لتر',
              AppColors.fuelManager,
            ),
            _StatData(
              'الزيت المخطط',
              _defaultOilQuantity == null
                  ? 'غير محدد'
                  : '${_formatNumber(_defaultOilQuantity)} لتر',
              AppColors.info,
            ),
            _StatData(
              'ساعات العمل المخططة',
              _defaultWorkingHours == null
                  ? 'غير محددة'
                  : '${_formatNumber(_defaultWorkingHours)} ساعة',
              AppColors.time,
            ),
          ]),
          AppSpacing.verticalMd,
          const Text(
            'هذه الكميات المخططة من مدير التكلفة والإنتاج للمقارنة فقط. '
            'الفعلي تسجّله في بطاقة «الكمية المنفذة» وأسطر التكاليف '
            'أدناه (ساعات العمل والوقود والزيت سطرًا سطرًا)، وقراءة '
            'عدّاد المعدة تبقى بيد إدارة الحركة.',
            style: AppTextStyles.bodySecondary,
          ),
        ],
      ),
    );
  }

  // ============================================================
  // طلب احتياج من المشتريات المركزية
  // ============================================================

  Future<void> _showNeedRequestDialog() async {
    final user = _auth.currentUser;
    if (user == null) {
      AppWidgets.showError(context, 'انتهت جلسة تسجيل الدخول.');
      return;
    }

    final item = _itemData ?? const <String, dynamic>{};
    String categoryKey = ProjectCosts.categories.first.key;
    final titleCtrl = TextEditingController();
    final qtyCtrl = TextEditingController(text: '1');
    final unitCtrl = TextEditingController(
      text: _stringValue(item['unit'], fallback: 'وحدة'),
    );
    final plannedPriceCtrl = TextEditingController();
    final noteCtrl = TextEditingController();

    final planned = _plannedLines;

    List<Map<String, dynamic>> pricedLinesForCategory(String catKey) {
      for (final kind in CostLineKind.values) {
        if (kind.categoryKey == catKey) {
          return planned[kind];
        }
      }
      return const <Map<String, dynamic>>[];
    }

    CostLineKind? kindForCategory(String catKey) {
      for (final kind in CostLineKind.values) {
        if (kind.categoryKey == catKey) return kind;
      }
      return null;
    }

    String? selectedLineLabel;

    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final kind = kindForCategory(categoryKey);
          final schema = kind == null ? null : CostLineSchema.of(kind);
          final lines = pricedLinesForCategory(categoryKey);
          final options = <String, double>{};
          if (kind != null && schema != null) {
            for (final line in lines) {
              final label = CostLineSchema.text(line, schema.titleKey);
              if (label.isNotEmpty) {
                options[label] = CostPrices.priceOf(kind, line);
              }
            }
          }

          return AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.shopping_cart_checkout,
                    color: AppColors.centralPurchasing),
                SizedBox(width: 8),
                Expanded(child: Text('طلب احتياج إلى المشتريات')),
              ],
            ),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'يُرسل طلب الاحتياج إلى المشتريات المركزية لتقديم عرض '
                      'سعر وعينة ثم يعود إليك في «الرد على طلبات الاحتياج».',
                      style: AppTextStyles.bodySecondary,
                    ),
                    AppSpacing.verticalMd,
                    AppDropdown<String>(
                      label: 'قسم التكلفة',
                      value: categoryKey,
                      items: [
                        for (final c in ProjectCosts.categories)
                          DropdownMenuItem<String>(
                            value: c.key,
                            child: Text(c.label),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setDialogState(() {
                            categoryKey = v;
                            selectedLineLabel = null;
                          });
                        }
                      },
                    ),
                    if (options.isNotEmpty) ...[
                      AppSpacing.verticalSm,
                      AppDropdown<String>(
                        label: 'اختيار بند من التسعيرة (اختياري)',
                        value: selectedLineLabel,
                        items: [
                          for (final entry in options.entries)
                            DropdownMenuItem<String>(
                              value: entry.key,
                              child: Text(
                                '${entry.key} (${ProjectCosts.formatMoney(entry.value)})',
                              ),
                            ),
                        ],
                        onChanged: (v) {
                          if (v == null) return;
                          setDialogState(() {
                            selectedLineLabel = v;
                            titleCtrl.text = v;
                            final p = options[v] ?? 0;
                            plannedPriceCtrl.text =
                                p > 0 ? ProjectCosts.toEditText(p) : '';
                          });
                        },
                      ),
                    ],
                    AppSpacing.verticalSm,
                    AppTextField(
                      controller: titleCtrl,
                      label: 'الاحتياج / الصنف المطلوب *',
                      hint: 'مثال: إسمنت، ديزل، حديد...',
                    ),
                    AppSpacing.verticalSm,
                    Row(
                      children: [
                        Expanded(
                          child: AppNumberField(
                            controller: qtyCtrl,
                            label: 'الكمية *',
                          ),
                        ),
                        AppSpacing.horizontalSm,
                        Expanded(
                          child: AppTextField(
                            controller: unitCtrl,
                            label: 'الوحدة',
                          ),
                        ),
                      ],
                    ),
                    AppSpacing.verticalSm,
                    AppNumberField(
                      controller: plannedPriceCtrl,
                      label: 'السعر المرجعي في التسعيرة (اختياري)',
                      suffixText: ProjectCosts.currency,
                    ),
                    AppSpacing.verticalSm,
                    AppTextField(
                      controller: noteCtrl,
                      label: 'ملاحظات ومواصفات مطلوبة',
                      maxLines: 2,
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('إلغاء'),
              ),
              TextButton(
                onPressed: () {
                  if (titleCtrl.text.trim().isEmpty) {
                    AppWidgets.showWarning(
                        context, 'أدخل الصنف / الاحتياج المطلوب.');
                    return;
                  }
                  if (ProjectCosts.parseNumber(qtyCtrl.text) <= 0) {
                    AppWidgets.showWarning(context, 'أدخل كمية أكبر من صفر.');
                    return;
                  }
                  Navigator.pop(dialogContext, true);
                },
                child: const Text('إرسال للمشتريات'),
              ),
            ],
          );
        },
      ),
    );

    if (ok != true) {
      titleCtrl.dispose();
      qtyCtrl.dispose();
      unitCtrl.dispose();
      plannedPriceCtrl.dispose();
      noteCtrl.dispose();
      return;
    }

    try {
      final categoryLabel =
          ProjectCosts.categoryByKey(categoryKey)?.label ?? '';
      await NeedRequestsService.sendToPurchasing(
        projectId: widget.projectId,
        projectCode: _stringValue(item['projectCode']),
        projectName: _stringValue(item['projectName'], fallback: widget.projectId),
        itemId: widget.itemId,
        itemName: _itemName(item),
        categoryKey: categoryKey,
        categoryLabel: categoryLabel,
        title: titleCtrl.text.trim(),
        quantity: ProjectCosts.parseNumber(qtyCtrl.text),
        unit: unitCtrl.text.trim(),
        plannedUnitPrice: ProjectCosts.parseNumber(plannedPriceCtrl.text),
        note: noteCtrl.text.trim(),
        createdBy: user.uid,
      );

      if (!mounted) return;
      AppWidgets.showSuccess(
        context,
        'تم ترحيل طلب الاحتياج إلى المشتريات المركزية بنجاح.',
      );
    } catch (e) {
      if (!mounted) return;
      AppWidgets.showError(context, 'تعذر إرسال طلب الاحتياج:\n$e');
    } finally {
      titleCtrl.dispose();
      qtyCtrl.dispose();
      unitCtrl.dispose();
      plannedPriceCtrl.dispose();
      noteCtrl.dispose();
    }
  }

  // ============================================================
  // التكاليف الفعلية للبند + تكاليف المشروع
  // ============================================================

  Widget _buildCostsCard() {
    final lines = _actualLines;
    final planned = ProjectCosts.breakdownOf(_plannedSource);
    final plannedTotal = _plannedItemTotal;
    final actualTotal = lines.grandTotal;
    final savedActual = _savedActualTotal;
    final unit = _stringValue(_itemData?['unit']);
    final quantity = _costQuantity;
    final difference = actualTotal - plannedTotal;

    return AppCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppSectionTitle(
            title: 'التكاليف الفعلية للبند',
            subtitle:
                'أنت تسجّل المستهلك فعليًا: سطر لكل مادة أو مهنة أو معدة '
                'أو نوع وقود. أرقام مدير التكلفة والإنتاج تبقى كما هي للمقارنة.',
            icon: Icons.account_balance_wallet_outlined,
          ),
          _statStrip(<_StatData>[
            _StatData(
              'المخطط لهذا البند',
              ProjectCosts.formatMoney(plannedTotal),
              AppColors.primary,
            ),
            _StatData(
              'الفعلي المسجّل الآن',
              ProjectCosts.formatMoney(actualTotal),
              AppColors.supervisor,
            ),
            _StatData(
              difference > 0
                  ? 'زيادة عن المخطط'
                  : (difference < 0 ? 'أقل من المخطط' : 'الفرق'),
              ProjectCosts.formatMoney(difference.abs()),
              difference > 0 ? AppColors.danger : AppColors.success,
            ),
          ]),
          AppSpacing.verticalSm,
          Text(
            'الكمية المحسوب عليها الإجمالي: '
            '${_formatNumber(quantity)} $unit',
            style: AppTextStyles.bodySecondary,
          ),
          AppSpacing.verticalSm,
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.info.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.price_change_outlined,
                  color: AppColors.info,
                ),
                AppSpacing.horizontalSm,
                Expanded(
                  child: Text(
                    'الأسعار منقولة من مدير التكلفة والإنتاج وتظهر لك '
                    'للقراءة فقط — أدخل الكميات. تبقى التكاليف الفعلية القديمة محفوظة حتى إن أزال المدير أسطرها من الاختيار.',
                    style: AppTextStyles.bodySecondary,
                  ),
                ),
              ],
            ),
          ),
          AppSpacing.verticalMd,

          if (ProjectCosts.nonNegative(_itemData?['executedQuantity']) > 0) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.centralPurchasing.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: AppColors.centralPurchasing.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.shopping_cart_checkout,
                    color: AppColors.centralPurchasing,
                  ),
                  AppSpacing.horizontalSm,
                  const Expanded(
                    child: Text(
                      'طلب احتياج: أرسل احتياج البند إلى المشتريات المركزية لتقديم عرض سعر وعينة.',
                      style: AppTextStyles.small,
                    ),
                  ),
                  AppSpacing.horizontalSm,
                  FilledButton.icon(
                    onPressed: _showNeedRequestDialog,
                    icon: const Icon(Icons.send_outlined, size: 16),
                    label: const Text('طلب احتياج'),
                  ),
                ],
              ),
            ),
            AppSpacing.verticalMd,
          ],

          // جداول الاختيار: علّم ✓ على السطر ثم أدخل الكمية/العدد والمدة،
          // فتظهر التكلفة. الأسعار منقولة من التكلفة والإنتاج (مقفلة).
          for (final schema in CostLineSchema.ordered) ...[
            CostTableEditor(
              schema: schema,
              controller: _costEditors[schema.kind]!,
              priceEditable: false,
              // يظهر فقط ما اختاره المدير لهذا البند؛ لا يضاف كتالوج آخر.
              allowedLabels: _allowedCostLabels[schema.kind] ?? const [],
              allowCustom: false,
              quantitySelection: true,
              trailingNote: 'هذه تكاليف البند التي اختارها مدير التكلفة والإنتاج. '
                  'أدخل الكميات فقط؛ السعر للقراءة فقط.',
              accent: _accentFor(schema.kind),
              onChanged: () {
                if (mounted) setState(() {});
              },
            ),
            AppSpacing.verticalMd,
          ],

          // حالة سقف التكاليف: معتمد من المدير / قيد المراجعة / متجاوز بلا طلب.
          _buildCostOverrunStatus(plannedTotal: plannedTotal, actualTotal: actualTotal),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.supervisor.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppInfoRow(
                  label: 'إجمالي تكلفتك الفعلية لهذا البند',
                  value: ProjectCosts.formatMoney(actualTotal),
                  icon: Icons.payments_outlined,
                ),
                if (savedActual > 0 &&
                    (savedActual - actualTotal).abs() >= 0.01) ...[
                  AppSpacing.verticalXs,
                  AppInfoRow(
                    label: 'آخر إجماليات محفوظة',
                    value: ProjectCosts.formatMoney(savedActual),
                    icon: Icons.history,
                  ),
                ],
                if (actualTotal > 0 && plannedTotal > 0) ...[
                  AppSpacing.verticalXs,
                  AppInfoRow(
                    label: difference >= 0
                        ? 'زيادة عن المخطط'
                        : 'أقل من المخطط',
                    value: ProjectCosts.formatMoney(difference.abs()),
                    icon: difference > 0
                        ? Icons.trending_up_outlined
                        : Icons.trending_down_outlined,
                  ),
                  AppSpacing.verticalXs,
                  AppProgress(
                    value: (actualTotal / plannedTotal)
                        .clamp(0.0, 1.0)
                        .toDouble(),
                    label: 'الفعلي مقابل المخطط',
                    height: 8,
                  ),
                ],
              ],
            ),
          ),
          AppSpacing.verticalMd,
          CostSummaryCard(
            title: 'أقسام التكلفة: الفعلي مقابل المخطط',
            breakdown: lines.categoryTotals(),
            reference: planned,
            referenceLabel: 'المخطط',
            total: actualTotal,
            icon: Icons.swap_horiz,
          ),
          AppSpacing.verticalMd,
          _buildProjectCostsCard(),
        ],
      ),
    );
  }

  /// شريط يوضح للمشرف موقف سقف التكاليف قبل أن يضغط حفظ.
  ///
  /// ثلاث حالات:
  ///   • تجاوز معتمد من المدير: يظهر السقف الجديد بوضوح.
  ///   • طلب قيد المراجعة: يمنع الحفظ حتى الموافقة.
  ///   • تجاوز حالي بلا طلب: تنبيه بأن الضغط على «حفظ» سيرفع الطلب.
  Widget _buildCostOverrunStatus({
    required double plannedTotal,
    required double actualTotal,
  }) {
    if (plannedTotal <= 0) return const SizedBox.shrink();

    final CostOverrunAllowance allowance =
        CostOverrunAllowance.fromData(_itemData ?? const <String, dynamic>{});

    final double allowed = allowance.maxAllowed;
    final bool approved = allowance.approved && allowance.approvedPercent > 0;
    final bool overNow = actualTotal > plannedTotal + 0.0001;
    final bool withinAllowed = actualTotal <= allowed + 0.0001;

    // لا شيء يُعرض إن كان داخل المخطط أو داخل سقف معتمد.
    if (withinAllowed) {
      if (!approved) return const SizedBox.shrink();

      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.success.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: AppColors.success.withValues(alpha: 0.35),
            ),
          ),
          child: Row(
            children: [
              const Icon(Icons.verified_outlined, color: AppColors.success),
              AppSpacing.horizontalSm,
              Expanded(
                child: Text(
                  'اعتمد مدير التكلفة والإنتاج تجاوزًا بنسبة '
                  '${_formatNumber(allowance.approvedPercent)}%، '
                  'فأصبح سقف هذا البند '
                  '${ProjectCosts.formatMoney(allowed)} بدل '
                  '${ProjectCosts.formatMoney(plannedTotal)}.',
                  style: AppTextStyles.small.copyWith(
                    color: AppColors.success,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    // متجاوز: هل هناك طلب معلّق من هذا النوع؟
    final bool pending = _pendingCost != null;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.danger.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.danger.withValues(alpha: 0.35)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              pending ? Icons.hourglass_top : Icons.warning_amber_rounded,
              color: AppColors.danger,
            ),
            AppSpacing.horizontalSm,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    overNow
                        ? 'تكاليفك تتجاوز المخطط: '
                            '${ProjectCosts.formatMoney(actualTotal)} مقابل '
                            '${ProjectCosts.formatMoney(plannedTotal)}.'
                        : 'سقف التكاليف المسموح: '
                            '${ProjectCosts.formatMoney(allowed)}.',
                    style: AppTextStyles.small.copyWith(
                      color: AppColors.danger,
                    ),
                  ),
                  AppSpacing.verticalXs,
                  Text(
                    pending
                        ? 'طلب التجاوز قيد مراجعة مدير التكلفة والإنتاج؛ لا يمكن '
                            'حفظ التكاليف حتى يوافق. وأنشئ طلب احتياج من '
                            'أيقونة «طلب احتياج» ليُفتح باب التوريد.'
                        : 'عند الحفظ سيُرسل طلب تجاوز إلى مدير التكلفة والإنتاج، '
                            'ولن تُحفظ التكاليف حتى يوافق. ويمكنك إنشاء طلب '
                            'احتياج من أيقونة «طلب احتياج».',
                    style: AppTextStyles.small,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProjectCostsCard() {
    final totals = _projectTotals;

    if (totals == null) {
      return const AppLoading(message: 'جاري حساب تكاليف المشروع...');
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppSectionTitle(
            title: 'تكاليف المشروع بعد حفظك',
            subtitle:
                'مجموع تكاليف كل بنود المشروع، تُحسب تلقائيًا.',
            icon: Icons.business_outlined,
          ),
          AppSpacing.verticalXs,
          AppInfoRow(
            label: 'المخطط للمشروع',
            value: ProjectCosts.formatMoney(totals.total),
            icon: Icons.timeline_outlined,
          ),
          AppSpacing.verticalXs,
          AppInfoRow(
            label: 'الفعلي المسجل في البنود',
            value: ProjectCosts.formatMoney(totals.actualTotal),
            icon: Icons.check_circle_outline,
          ),
          AppSpacing.verticalXs,
          AppInfoRow(
            label: 'إجمالي تكلفة المشروع المعتمد',
            value: ProjectCosts.formatMoney(totals.displayTotal),
            icon: Icons.payments_outlined,
          ),
          AppSpacing.verticalSm,
          Text(
            'عدد بنود المشروع: ${totals.itemCount}، '
            'ولـ ${totals.costedItemCount} بند تكلفة مخططة، '
            'ولـ ${totals.actualItemCount} بند تكلفة فعلية. '
            'تُجمَّع هذه الأرقام تلقائيًا من البنود ولا تُدخل يدويًا.',
            style: AppTextStyles.small,
          ),
        ],
      ),
    );
  }

  Widget _buildSaveCard() {
    return AppCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppButton(
            label: _saving
                ? 'جارٍ الحفظ...'
                : 'حفظ التكاليف الفعلية',
            icon: Icons.save_outlined,
            loading: _saving,
            expanded: true,
            onPressed: _saving ? null : _saveActualCosts,
          ),
          AppSpacing.verticalSm,
          const Text(
            'بعد الحفظ تُحدَّث تكاليف المشروع تلقائيًا من بنوده.',
            style: AppTextStyles.small,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: 'صفحة البند: الكميات المنفذة والتكاليف',
      showBackButton: true,
      child: _loading
          ? const AppLoading(
              message: 'جارٍ التحقق من التكليف وتحميل التفاصيل...',
            )
          : _errorMessage != null
              ? AppPage(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 600),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Icon(
                            Icons.lock_outline,
                            size: 56,
                            color: AppColors.warning,
                          ),
                          AppSpacing.verticalMd,
                          Text(
                            _errorMessage!,
                            textAlign: TextAlign.center,
                            style: AppTextStyles.body,
                          ),
                          AppSpacing.verticalLg,
                          AppButton(
                            label: 'إعادة المحاولة',
                            icon: Icons.refresh,
                            expanded: true,
                            onPressed: _loadExecutionData,
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              : AppPage(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildHero(),
                      AppSpacing.verticalMd,
                      _buildWorkspace(),
                      AppSpacing.verticalMd,
                      _buildCostsCard(),
                      AppSpacing.verticalMd,
                      _buildComparisonCard(),
                      AppSpacing.verticalMd,
                      _buildLimitsCard(),
                      AppSpacing.verticalMd,
                      _buildSaveCard(),
                      AppSpacing.verticalXl,
                    ],
                  ),
                ),
    );
  }
}

/// نتيجة نافذة «كمية إضافية»: الكمية المطلوبة بالوحدات وسبب الطلب.
/// نتيجة نافذة «طلب إلى مدير التكلفة والإنتاج».
///
/// تُستخدم للكمية الإضافية ولمبلغ تجاوز التكاليف: [extra] هو الرقم الذي
/// أدخله المشرف (كمية أو مبلغًا)، و[note] السبب الاختياري.
class _ExtraRequestInput {
  const _ExtraRequestInput({
    required this.extra,
    required this.note,
    this.isTime = false,
    this.days = 1,
  });

  final double extra;

  /// نوع الطلب: كمية (extra) أو وقت (isTime + days).
  final bool isTime;
  final int days;
  final String note;
}

/// رقم واحد في شريط البطاقات: العنوان والقيمة ولون التمييز.
class _StatData {
  const _StatData(this.label, this.value, this.color);

  final String label;
  final String value;
  final Color color;
}
