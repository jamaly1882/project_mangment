import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/services/need_requests_service.dart';
import '../../core/services/project_access.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/costs.dart';
import '../../core/widgets/app_widgets.dart';

// =============================================================
// طلب الاحتياج — مشرف المشروع
// =============================================================
// حين يتجاوز المشرف التكلفة المخططة: يتوقف الحفظ، ويُرسل طلب موافقة إلى
// مدير التكلفة والإنتاج، وتظهر له هذه الأيقونة ليُنشئ طلب احتياج بنفسه.
//
// المسار بعد ذلك (كما هو معتمد في التطبيق):
//   المشتريات (عرض سعر وعينة) → المشرف (موافقة) → المشرف الرئيسي
//   → مطابق للتكاليف: اعتماد | غير مطابق: إحالة إلى مدير التكلفة والإنتاج
// =============================================================

class SupervisorNeedRequestPage extends StatefulWidget {
  const SupervisorNeedRequestPage({
    super.key,
    this.projectIds = const <String>[],
    this.initialProjectId = '',
    this.initialItemId = '',
  });

  /// مشاريع المشرف (فارغة = كل البنود المسندة إليه).
  final List<String> projectIds;

  /// preselection عند الفتح من صفحة بند معيّن (بعد إيقاف الحفظ).
  final String initialProjectId;
  final String initialItemId;

  @override
  State<SupervisorNeedRequestPage> createState() =>
      _SupervisorNeedRequestPageState();
}

class _SupervisorNeedRequestPageState extends State<SupervisorNeedRequestPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  bool _saving = false;
  ProjectAccess _access = ProjectAccess.pending;

  @override
  void initState() {
    super.initState();
    _loadAccess();
  }

  Future<void> _loadAccess() async {
    final ProjectAccess access = await ProjectAccess.resolve(
      userProjectIds: widget.projectIds,
    );
    if (!mounted) return;
    setState(() => _access = access);
  }

  String _text(dynamic value, {String fallback = ''}) {
    final text = (value ?? '').toString().trim();
    return text.isEmpty ? fallback : text;
  }

  double _num(dynamic value) => ProjectCosts.nonNegative(value);

  @override
  Widget build(BuildContext context) {
    if (!_access.isResolved) {
      return const AppScaffold(
        title: 'طلب الاحتياج',
        child: AppLoading(message: 'جاري التحقق من نطاق المشاريع...'),
      );
    }
    final Set<String> requestedProjectIds = widget.projectIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet();
    if (!_access.scope.isValid ||
        !_access.assignmentRestricted ||
        _access.projectIds.isEmpty ||
        !_access.projectIds.containsAll(requestedProjectIds)) {
      return const AppScaffold(
        title: 'طلب الاحتياج',
        child: AppError(message: 'تعذر التحقق من إسناد المشاريع للمستخدم.'),
      );
    }
    final String uid = _auth.currentUser?.uid ?? '';

    return AppScaffold(
      title: 'طلب الاحتياج',
      showBackButton: true,
      // القائمة تستخدم Expanded فلا بد من تمرير scrollable: false.
      child: AppPage(
        scrollable: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            AppPageHeader(
              title: 'طلب الاحتياج',
              subtitle:
                  'أنشئ طلب احتياج لبند تجاوزت تكاليفه أو نقصت مواده. '
                  'يرحل الطلب إلى المشتريات المركزية لعرض السعر والعينة، '
                  'ثم يعود إليك، ثم يمرّ بالمشرف الرئيسي ومدير التكلفة.',
              icon: Icons.assignment_outlined,
            ),
            AppSpacing.verticalMd,
            Expanded(
              child: StreamBuilder<
                  List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
                // القراءة مقيّدة بالمشاريع المعتمدة، ثم يُطبَّق معرف المشرف.
                stream: _access
                    .recordsStream(_firestore.collection('item_supervisors'))
                    .map((documents) => documents.where((doc) {
                          final Map<String, dynamic> data = doc.data();
                          final String projectId = _text(data['projectId']);
                          return data['active'] != false &&
                              _text(data['supervisorId']) == uid &&
                              _access.allows(projectId) &&
                              (requestedProjectIds.isEmpty ||
                                  requestedProjectIds.contains(projectId));
                        }).toList(growable: false)),
                builder: (context, snap) {
                  if (snap.connectionState == ConnectionState.waiting) {
                    return const AppLoading(
                      message: 'جاري تحميل بنودك...',
                    );
                  }
                  if (snap.hasError) {
                    return AppError(
                      message: 'تعذر تحميل بنودك:\n${snap.error}',
                      onRetry: () => setState(() {}),
                    );
                  }

                  final items = snap.data ??
                      <QueryDocumentSnapshot<Map<String, dynamic>>>[];

                  return ListView(
                    padding: const EdgeInsets.only(bottom: 24),
                    children: <Widget>[
                      // تحذير التجاوز يظهر دائمًا: قد تكون البنود فارغة
                      // بعد إعادة إسناد، ومع ذلك الطلب ما زال معلّقًا.
                      _buildOverrunCard(uid),
                      if (items.isNotEmpty) ...<Widget>[
                        AppSpacing.verticalLg,
                        const AppSectionTitle(
                          title: 'بنودك',
                          subtitle: 'اختر بندًا لإنشاء طلب احتياج له',
                          icon: Icons.list_alt_outlined,
                        ),
                        AppSpacing.verticalSm,
                        ...items.map((doc) => _buildItemRow(doc)),
                      ] else ...<Widget>[
                        AppSpacing.verticalLg,
                        const AppEmpty(
                          message: 'لا توجد بنود مسندة إليك حاليًا. '
                              'اطلب من مدير إدارة المشاريع إسناد البنود.',
                          icon: Icons.assignment_outlined,
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// بطاقة توضح للمشرف حالة تجاوز التكاليف (إن وُجد) قبل إنشاء الطلب.
  Widget _buildOverrunCard(String uid) {
    return StreamBuilder<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
      stream: _access
          .recordsStream(_firestore.collection('item_approvals'))
          .map((documents) => documents.where((doc) {
                final Map<String, dynamic> data = doc.data();
                return _text(data['requestedBy']) == uid &&
                    _access.allows(_text(data['projectId']));
              }).toList(growable: false)),
      builder: (context, snap) {
        final pending = (snap.data ??
                <QueryDocumentSnapshot<Map<String, dynamic>>>[])
            .where((doc) {
          final d = doc.data();
          return _text(d['kind']) == 'cost_overrun' &&
              _text(d['status']) == 'pending';
        }).toList();

        if (pending.isEmpty) return const SizedBox.shrink();

        final data = pending.first.data();
        final double planned = _num(data['plannedCost']);
        final double entered = _num(data['enteredCost']);
        final double excess = NeedRequestsService.excessOf(data);

        return AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const Icon(
                    Icons.trending_up,
                    color: AppColors.danger,
                  ),
                  AppSpacing.horizontalSm,
                  Expanded(
                    child: Text(
                      'تكاليف تجاوزت المخططة — الحفظ متوقف',
                      style: AppTextStyles.cardTitle,
                    ),
                  ),
                  AppStatusBadge(
                    text: '${pending.length}',
                    color: AppColors.danger,
                  ),
                ],
              ),
              const Divider(height: 20),
              AppInfoRow(
                label: 'البند',
                value: _text(data['itemName'], fallback: '—'),
                icon: Icons.assignment_outlined,
              ),
              AppSpacing.verticalXs,
              AppInfoRow(
                label: 'التكلفة المخططة',
                value: ProjectCosts.formatMoney(planned),
                icon: Icons.assignment_outlined,
              ),
              AppSpacing.verticalXs,
              AppInfoRow(
                label: 'إجمالي تكاليفك',
                value: ProjectCosts.formatMoney(entered),
                icon: Icons.payments_outlined,
              ),
              AppSpacing.verticalXs,
              AppInfoRow(
                label: 'مقدار التجاوز',
                value: ProjectCosts.formatMoney(excess),
                icon: Icons.trending_up,
              ),
              AppSpacing.verticalSm,
              Text(
                'أُرسل طلب الموافقة إلى مدير التكلفة والإنتاج، ولا تُحفظ '
                'تكاليف البند حتى يوافق. يمكنك الآن إنشاء طلب احتياج '
                'ليمرّ بمسار المشتريات والمشرف الرئيسي.',
                style: AppTextStyles.small,
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildItemRow(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data();

    // وثيقة الإسناد تحمل الاسم والوحدة والمشروع؛ حقول التكاليف في البند
    // نفسه (items)، فلا نقرأها من هنا.
    final String itemName = _text(
      d['itemDefinitionName'],
      fallback: _text(d['name'], fallback: 'بند'),
    );
    final String projectName = _text(d['projectName']);
    final String unit = _text(d['unit'], fallback: 'وحدة');

    return AppCard(
      onTap: _saving ? null : () => _openRequestDialog(doc),
      child: Row(
        children: <Widget>[
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.centralPurchasing.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.assignment_outlined,
              color: AppColors.centralPurchasing,
            ),
          ),
          AppSpacing.horizontalMd,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(itemName, style: AppTextStyles.cardTitle),
                if (projectName.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(projectName, style: AppTextStyles.small),
                ],
              ],
            ),
          ),
          Text(unit, style: AppTextStyles.small),
          const Icon(
            Icons.chevron_left,
            size: 18,
            color: AppColors.textSecondary,
          ),
        ],
      ),
    );
  }

  Future<void> _openRequestDialog(
    QueryDocumentSnapshot<Map<String, dynamic>> itemDoc,
  ) async {
    final data = itemDoc.data();
    final String projectId =
        _text(data['projectId'], fallback: widget.initialProjectId);
    if (!_access.allows(projectId) ||
        (widget.projectIds.isNotEmpty &&
            !widget.projectIds.map((id) => id.trim()).contains(projectId))) {
      AppWidgets.showError(context, 'البند خارج نطاق المحافظة أو الإسناد.');
      return;
    }
    final String unit = _text(data['unit'], fallback: 'وحدة');
    final String itemName = _text(
      data['itemDefinitionName'],
      fallback: _text(data['name']),
    );
    final String itemId = _text(data['itemId'], fallback: itemDoc.id);

    final titleCtrl = TextEditingController(text: itemName);
    final qtyCtrl = TextEditingController(text: '1');
    final unitCtrl = TextEditingController(text: unit);
    final priceCtrl = TextEditingController();
    final noteCtrl = TextEditingController();

    final bool ok = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => StatefulBuilder(
            builder: (context, setDialogState) => AlertDialog(
              title: const Row(
                children: <Widget>[
                  Icon(
                    Icons.shopping_cart_checkout,
                    color: AppColors.centralPurchasing,
                  ),
                  SizedBox(width: 8),
                  Expanded(child: Text('طلب احتياج إلى المشتريات')),
                ],
              ),
              content: SizedBox(
                width: 460,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text(
                        'يُرسل الطلب إلى المشتريات المركزية لعرض السعر '
                        'والعينة، ثم يعود إليك للموافقة، ثم إلى المشرف '
                        'الرئيسي، وإن كان غير مطابق للتكاليف يُحال إلى '
                        'مدير التكلفة والإنتاج.',
                        style: AppTextStyles.bodySecondary,
                      ),
                      AppSpacing.verticalMd,
                      AppTextField(
                        controller: titleCtrl,
                        label: 'الصنف / الاحتياج المطلوب *',
                        hint: 'مثال: إسمنت، ديزل، حديد...',
                      ),
                      AppSpacing.verticalSm,
                      Row(
                        children: <Widget>[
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
                        controller: priceCtrl,
                        label: 'السعر المرجعي (اختياري)',
                        suffixText: ProjectCosts.currency,
                      ),
                      AppSpacing.verticalSm,
                      AppTextField(
                        controller: noteCtrl,
                        label: 'ملاحظات ومواصفات',
                        maxLines: 2,
                      ),
                    ],
                  ),
                ),
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('إلغاء'),
                ),
                TextButton(
                  onPressed: () {
                    if (titleCtrl.text.trim().isEmpty) {
                      AppWidgets.showWarning(
                        context,
                        'أدخل الصنف / الاحتياج المطلوب.',
                      );
                      return;
                    }
                    if (ProjectCosts.parseNumber(qtyCtrl.text) <= 0) {
                      AppWidgets.showWarning(
                        context,
                        'أدخل كمية أكبر من صفر.',
                      );
                      return;
                    }
                    Navigator.pop(dialogContext, true);
                  },
                  child: const Text('إرسال للمشتريات'),
                ),
              ],
            ),
          ),
        ) ??
        false;

    if (!ok) {
      titleCtrl.dispose();
      qtyCtrl.dispose();
      unitCtrl.dispose();
      priceCtrl.dispose();
      noteCtrl.dispose();
      return;
    }

    setState(() => _saving = true);
    try {
      await NeedRequestsService.sendToPurchasing(
        projectId: projectId,
        projectCode: _text(data['projectCode']),
        projectName: _text(data['projectName'], fallback: projectId),
        itemId: itemId,
        itemName: itemName,
        title: titleCtrl.text.trim(),
        quantity: ProjectCosts.parseNumber(qtyCtrl.text),
        unit: unitCtrl.text.trim(),
        plannedUnitPrice: ProjectCosts.parseNumber(priceCtrl.text),
        note: noteCtrl.text.trim(),
        createdBy: _auth.currentUser?.uid,
      );

      if (!mounted) return;
      AppWidgets.showSuccess(
        context,
        'تم إرسال طلب الاحتياج إلى المشتريات المركزية. '
        'ستجد عرض السعر في «الرد على طلبات الاحتياج».',
      );
    } catch (e) {
      if (!mounted) return;
      AppWidgets.showError(context, 'تعذر إرسال طلب الاحتياج:\n$e');
    } finally {
      titleCtrl.dispose();
      qtyCtrl.dispose();
      unitCtrl.dispose();
      priceCtrl.dispose();
      noteCtrl.dispose();
      if (mounted) setState(() => _saving = false);
    }
  }
}
