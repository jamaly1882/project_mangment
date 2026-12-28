import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../core/services/map_launcher.dart';
import '../../core/services/project_cost_sync.dart';
import '../../core/services/sector_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/costs.dart';
import '../../core/utils/project_location.dart';
import '../../core/utils/project_statistics.dart';
import '../../core/widgets/app_widgets.dart';
import '../project_manager/items_page.dart';
import 'project_boq_import_page.dart';

/// Deletes only the project document. Related records are not removed by Firestore.
Future<bool> confirmDeleteProject(
  BuildContext context,
  String projectId,
  Map<String, dynamic> data,
) async {
  final name = data['name']?.toString() ?? 'هذا المشروع';
  final confirmed = await AppWidgets.showConfirmDialog(
    context: context,
    title: 'حذف المشروع',
    message: 'هل أنت متأكد من حذف المشروع "$name"؟\n\n'
        'سيُحذف سجل المشروع فقط، ولن تُحذف البنود أو المستخدمون أو البيانات المرتبطة به. '
        'يمكنك تعطيل المشروع بدلاً من حذفه.',
    confirmText: 'حذف',
    cancelText: 'إلغاء',
    danger: true,
  );
  if (!confirmed || !context.mounted) return false;
  try {
    await FirebaseFirestore.instance.collection('projects').doc(projectId).delete();
    if (context.mounted) AppWidgets.showSuccess(context, 'تم حذف المشروع');
    return true;
  } catch (e) {
    debugPrint('Delete project error: $e');
    if (context.mounted) AppWidgets.showError(context, 'حدث خطأ أثناء حذف المشروع');
    return false;
  }
}

class ProjectsPage extends StatefulWidget {
  const ProjectsPage({
    super.key,
    this.governorateId,
    this.governorateName,
    this.showExcelImport = true,
    this.viewItemsOnly = false,
  });

  /// تقييد الصفحة بمحافظة (يُمرَّر من شاشة مشرف المحافظة أو مديرها).
  ///
  /// فارغ = كل المحافظات (المشرف الرئيسي العام).
  final String? governorateId;
  final String? governorateName;

  /// إظهار خيار «استيراد ملف إكسل للبنود» عند اختيار المشروع (لمدير إدارة المشاريع).
  final bool showExcelImport;

  /// وضع «عرض المشاريع» لمدير إدارة المشاريع: الضغط على المشروع يعرض
  /// بنوده فقط (للقراءة)، دون استيراد أو إضافة/تعديل/حذف مشروع.
  final bool viewItemsOnly;

  @override
  State<ProjectsPage> createState() => _ProjectsPageState();
}

class _ProjectsPageState extends State<ProjectsPage> {
  final FirebaseFirestore _firestore =
      FirebaseFirestore.instance;

  final TextEditingController _searchController =
      TextEditingController();

  /// وحدة تحكم تمرير قائمة المشاريع لعرض شريط تمرير واضح دائمًا.
  final ScrollController _listScrollController =
      ScrollController();

  String _searchText = '';

  // Both the list and the counters use the same live subscription.
  late Stream<QuerySnapshot<Map<String, dynamic>>> _projectSnapshots;

  Stream<QuerySnapshot<Map<String, dynamic>>> _createProjectSnapshots() {
    // حقل واحد (`governorateId`) فلا حاجة لفهرس مركّب.
    final String governorateId =
        (widget.governorateId ?? '').trim();

    final query = governorateId.isEmpty
        ? _firestore.collection('projects')
        : _firestore
            .collection('projects')
            .where('governorateId', isEqualTo: governorateId);

    return query.snapshots().asBroadcastStream(
      onCancel: (subscription) => subscription.cancel(),
    );
  }

  @override
  void initState() {
    super.initState();

    _searchController.addListener(_onSearchChanged);
    _projectSnapshots = _createProjectSnapshots();
  }

  @override
  void dispose() {
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    _listScrollController.dispose();

    super.dispose();
  }

  // ============================================================
  // البحث
  // ============================================================

  void _onSearchChanged() {
    if (!mounted) return;

    setState(() {
      _searchText =
          _searchController.text.trim().toLowerCase();
    });
  }

  bool _matchesSearch(
    Map<String, dynamic> data,
  ) {
    if (_searchText.isEmpty) {
      return true;
    }

    final name =
        (data['name'] ?? '')
            .toString()
            .toLowerCase();

    final code =
        (data['code'] ?? '')
            .toString()
            .toLowerCase();

    final governorate =
        (data['governorateName'] ?? '')
            .toString()
            .toLowerCase();

    final district =
        (data['districtName'] ?? '')
            .toString()
            .toLowerCase();

    final sector =
        (data['sectorName'] ?? '')
            .toString()
            .toLowerCase();

    return name.contains(_searchText) ||
        code.contains(_searchText) ||
        governorate.contains(_searchText) ||
        district.contains(_searchText) ||
        sector.contains(_searchText);
  }

  // ============================================================
  // الإحصائيات
  // ============================================================

  Future<void> _refreshProjects() async {
    try {
      // Normal updates arrive through the listener; only an explicit pull
      // requests the server again.
      final String governorateId = (widget.governorateId ?? '').trim();
      final query = governorateId.isEmpty
          ? _firestore.collection('projects')
          : _firestore
              .collection('projects')
              .where('governorateId', isEqualTo: governorateId);
      await query.get(const GetOptions(source: Source.server));
    } catch (e) {
      if (mounted) AppWidgets.showError(context, 'تعذر تحديث المشاريع. تحقق من الاتصال.');
    }
  }

  // ============================================================
  // إضافة مشروع
  // ============================================================

  Future<void> _showAddProjectDialog() async {
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => ProjectFormDialog(
        governorateId: widget.governorateId,
        governorateName: widget.governorateName,
      ),
    );
  }

  // ============================================================
  // تعديل مشروع
  // ============================================================

  Future<void> _showEditProjectDialog(
    String projectId,
    Map<String, dynamic> data,
  ) async {
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) {
        return ProjectFormDialog(
          projectId: projectId,
          existingData: data,
          governorateId: widget.governorateId,
          governorateName: widget.governorateName,
        );
      },
    );
  }

  // ============================================================
  // تفعيل / تعطيل
  // ============================================================

  Future<void> _toggleProjectStatus(
    String projectId,
    Map<String, dynamic> data,
  ) async {
    final currentStatus =
        data['status'] ?? 'active';

    final bool isActive =
        currentStatus == 'active';

    final confirmed =
        await AppWidgets.showConfirmDialog(
      context: context,
      title: isActive
          ? 'تعطيل المشروع'
          : 'تفعيل المشروع',
      message: isActive
          ? 'هل أنت متأكد من تعطيل هذا المشروع؟'
          : 'هل تريد تفعيل هذا المشروع؟',
      confirmText:
          isActive ? 'تعطيل' : 'تفعيل',
      cancelText: 'إلغاء',
      danger: isActive,
    );

    if (!confirmed) return;

    try {
      await _firestore
          .collection('projects')
          .doc(projectId)
          .update({
        'status':
            isActive ? 'inactive' : 'active',
        'updatedAt':
            FieldValue.serverTimestamp(),
      });

      if (!mounted) return;

      AppWidgets.showSuccess(
        context,
        isActive
            ? 'تم تعطيل المشروع'
            : 'تم تفعيل المشروع',
      );

    } catch (e, stackTrace) {
      debugPrint(
        'Toggle project error: $e',
      );

      debugPrint(
        stackTrace.toString(),
      );

      if (!mounted) return;

      AppWidgets.showError(
        context,
        'حدث خطأ أثناء تحديث حالة المشروع',
      );
    }
  }

  // ============================================================
  // حذف المشروع
  // ============================================================

  Future<void> _deleteProject(
    String projectId,
    Map<String, dynamic> data,
  ) async {
    await confirmDeleteProject(context, projectId, data);
  }

  // ============================================================
  // استيراد ملف إكسل لبنود المشروع
  // ============================================================

  void _openBoqImport(
    String projectId,
    Map<String, dynamic> data,
  ) {
    final String name =
        (data['name'] ?? 'مشروع بدون اسم').toString().trim();
    final String code =
        (data['code'] ?? '').toString().trim();
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ProjectBoqImportPage(
          projectId: projectId,
          projectName: name.isEmpty ? 'مشروع بدون اسم' : name,
          projectCode: code,
        ),
      ),
    );
  }

  // ============================================================
  // عرض بنود المشروع فقط (وضع viewItemsOnly)
  // ============================================================

  void _openProjectItems(
    String projectId,
    Map<String, dynamic> data,
  ) {
    final String name =
        (data['name'] ?? 'مشروع بدون اسم').toString().trim();
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ItemsPage(
          projectId: projectId,
          projectName: name.isEmpty ? 'مشروع بدون اسم' : name,
          readOnly: true,
        ),
      ),
    );
  }

  // ============================================================
  // الصفحة
  // ============================================================

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: widget.viewItemsOnly ? 'عرض المشاريع' : 'المشاريع',
      actions: <Widget>[
        if (!widget.viewItemsOnly)
          IconButton(
            tooltip: 'إضافة مشروع',
            onPressed: _showAddProjectDialog,
            icon: const Icon(
              Icons.add_business,
            ),
          ),
      ],
      floatingActionButton: widget.viewItemsOnly
          ? null
          : FloatingActionButton.extended(
              onPressed: _showAddProjectDialog,
              icon: const Icon(Icons.add),
              label: const Text('إضافة مشروع'),
            ),
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: AppPage(
          scrollable: false,
          child: RefreshIndicator(
            onRefresh: _refreshProjects,
            child: StreamBuilder<
                QuerySnapshot<Map<String, dynamic>>>(
              stream: _projectSnapshots,
              builder: (context, snapshot) {
                // ==================================================
                // سطح تمرير واحد للصفحة كلها
                // (إصلاح اختفاء المشاريع في متصفح الهاتف)
                // ==================================================
                // كان الرأس والإحصائيات والبحث أجزاءً ثابتة فوق قائمة
                // Expanded داخل صفحة غير قابلة للتمرير. على الهاتف
                // تتكدس بطاقات الإحصائيات الأربع عموديًا فتستهلك مع
                // الرأس والبحث كامل ارتفاع الشاشة تقريبًا، وتصبح قائمة
                // المشاريع بلا ارتفاع فلا تظهر، ولا تظهر إلا في «وضع
                // الكمبيوتر» حيث تصطف الإحصائيات في صف واحد. بوضع
                // الرأس والإحصائيات والبحث والقائمة في سطح تمرير واحد
                // (CustomScrollView) تظهر المشاريع دائمًا مهما كان
                // ارتفاع شاشة الهاتف.
                if (snapshot.hasError) {
                  debugPrint(
                    'Projects stream error: ${snapshot.error}',
                  );
                }

                final bool isWaiting =
                    snapshot.connectionState ==
                        ConnectionState.waiting;

                final docs =
                    snapshot.data?.docs ?? [];

                final filteredDocs =
                    docs.where(
                  (doc) {
                    return _matchesSearch(
                      doc.data(),
                    );
                  },
                ).toList()
                  ..sort((a, b) {
                    final aDate = a.data()['createdAt'];
                    final bDate = b.data()['createdAt'];
                    final aMillis = aDate is Timestamp ? aDate.millisecondsSinceEpoch : 0;
                    final bMillis = bDate is Timestamp ? bDate.millisecondsSinceEpoch : 0;
                    return bMillis.compareTo(aMillis);
                  });

                return Scrollbar(
                  controller: _listScrollController,
                  thumbVisibility: true,
                  trackVisibility: true,
                  thickness: 8,
                  child: CustomScrollView(
                    controller: _listScrollController,
                    physics:
                        const AlwaysScrollableScrollPhysics(),
                    slivers: <Widget>[
                      // ==================================================
                      // الرأس والإحصائيات والبحث وعنوان القسم
                      // ==================================================

                      SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment:
                              CrossAxisAlignment.stretch,
                          children: [
                            AppPageHeader(
                              title: widget.viewItemsOnly
                                  ? 'عرض المشاريع'
                                  : 'إدارة المشاريع',
                              subtitle: widget.viewItemsOnly
                                  ? 'اضغط على أي مشروع لعرض بنوده فقط'
                                  : widget.showExcelImport
                                      ? 'إضافة المشاريع واختيار أي مشروع لاستيراد أي ملف لبنوده (Excel / PDF / Word / CSV / أي ملف)'
                                      : 'إضافة ومتابعة وإدارة مشاريع النظام',
                              icon: Icons.business,
                            ),
                            AppSpacing.verticalMd,
                            _buildStatistics(),
                            AppSpacing.verticalLg,
                            AppTextField(
                              controller: _searchController,
                              label: 'البحث',
                              hint:
                                  'ابحث باسم المشروع أو الرقم أو المحافظة...',
                              prefixIcon: Icons.search,
                              suffixIcon:
                                  _searchText.isNotEmpty
                                      ? IconButton(
                                          tooltip: 'مسح البحث',
                                          onPressed: () {
                                            _searchController.clear();
                                          },
                                          icon: const Icon(
                                            Icons.clear,
                                          ),
                                        )
                                      : null,
                            ),
                            AppSpacing.verticalLg,
                            AppSectionTitle(
                              title: 'المشاريع المضافة',
                              subtitle: widget.viewItemsOnly
                                  ? 'اضغط على المشروع لعرض بنوده فقط'
                                  : widget.showExcelImport
                                      ? 'اختر المشروع لعرض تفاصيله أو لاستيراد أي ملف لبنود المشروع'
                                      : 'اضغط على المشروع لعرض تفاصيله',
                              icon: Icons.business_center,
                            ),
                            AppSpacing.verticalMd,
                          ],
                        ),
                      ),

                      // ==================================================
                      // حالات التحميل والخطأ والفراغ، أو قائمة المشاريع
                      // ==================================================

                      if (isWaiting)
                        const SliverToBoxAdapter(
                          child: AppLoading(
                            message: 'جاري تحميل المشاريع...',
                          ),
                        )
                      else if (snapshot.hasError)
                        SliverToBoxAdapter(
                          child: AppError(
                            message:
                                'حدث خطأ أثناء تحميل المشاريع',
                            onRetry: () {
                              setState(() {
                                _projectSnapshots =
                                    _createProjectSnapshots();
                              });
                            },
                          ),
                        )
                      else if (docs.isEmpty)
                        const SliverToBoxAdapter(
                          child: AppEmpty(
                            icon: Icons.business_outlined,
                            title: 'لا توجد مشاريع',
                            message:
                                'لم تتم إضافة أي مشروع حتى الآن',
                          ),
                        )
                      else if (filteredDocs.isEmpty)
                        const SliverToBoxAdapter(
                          child: AppEmpty(
                            icon: Icons.search_off,
                            title: 'لا توجد نتائج',
                            message:
                                'لم يتم العثور على مشروع مطابق للبحث',
                          ),
                        )
                      else
                        SliverPadding(
                          padding: EdgeInsets.only(
                            bottom:
                                widget.viewItemsOnly ? 24 : 100,
                          ),
                          sliver: SliverList.separated(
                            itemCount: filteredDocs.length,
                            separatorBuilder:
                                (context, index) =>
                                    AppSpacing.verticalSm,
                            itemBuilder: (context, index) {
                              final doc =
                                  filteredDocs[index];

                              final data = doc.data();

                              return _ProjectCard(
                                projectId: doc.id,
                                data: data,
                                showExcelImport:
                                    widget.showExcelImport,
                                viewItemsOnly:
                                    widget.viewItemsOnly,
                                onOpenItems: () {
                                  _openProjectItems(
                                    doc.id,
                                    data,
                                  );
                                },
                                onImportExcel: () {
                                  _openBoqImport(
                                    doc.id,
                                    data,
                                  );
                                },
                                onEdit: () {
                                  _showEditProjectDialog(
                                    doc.id,
                                    data,
                                  );
                                },
                                onToggleStatus: () {
                                  _toggleProjectStatus(
                                    doc.id,
                                    data,
                                  );
                                },
                                onDelete: () {
                                  _deleteProject(
                                    doc.id,
                                    data,
                                  );
                                },
                              );
                            },
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  // ============================================================
  // الإحصائيات
  // ============================================================

  Widget _buildStatistics() {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _projectSnapshots,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Text('تعذر تحميل إحصاءات المشاريع');
        }
        final docs = snapshot.data?.docs;
        if (docs == null) {
      return AppResponsiveGrid(
        minItemWidth: 150,
        spacing: 16,
        children: const [
          AppStatCard(
            title: 'إجمالي المشاريع',
            value: '...',
            icon: Icons.business,
            color: AppColors.primary,
          ),
          AppStatCard(
            title: 'المشاريع النشطة',
            value: '...',
            icon: Icons.check_circle,
            color: AppColors.success,
          ),
          AppStatCard(
            title: 'المشاريع المعطلة',
            value: '...',
            icon: Icons.pause_circle,
            color: AppColors.warning,
          ),
          AppStatCard(
            title: 'بدون مدير',
            value: '...',
            icon: Icons.person_off,
            color: AppColors.danger,
          ),
        ],
      );
    }

        final stats = ProjectStatistics.fromProjects(docs.map((doc) => doc.data()));
        return AppResponsiveGrid(
      minItemWidth: 150,
      spacing: 16,
      children: [
        AppStatCard(
          title: 'إجمالي المشاريع',
          value: '${stats.total}',
          icon: Icons.business,
          color: AppColors.primary,
        ),
        AppStatCard(
          title: 'المشاريع النشطة',
          value: '${stats.active}',
          icon: Icons.check_circle,
          color: AppColors.success,
        ),
        AppStatCard(
          title: 'المشاريع المعطلة',
          value: '${stats.inactive}',
          icon: Icons.pause_circle,
          color: AppColors.warning,
        ),
        AppStatCard(
          title: 'بدون قطاع',
          value: '${stats.withoutSector}',
          icon: Icons.person_off,
          color: AppColors.danger,
        ),
      ],
    );
      },
    );
  }
}

// ==================================================================
// بطاقة المشروع
// ==================================================================

class _ProjectCard extends StatefulWidget {
  final String projectId;
  final Map<String, dynamic> data;
  final bool showExcelImport;

  /// عرض البنود فقط: الضغط على البطاقة يعرض بنود المشروع (للقراءة)،
  /// دون استيراد أو تفاصيل إدارة.
  final bool viewItemsOnly;

  final VoidCallback onImportExcel;
  final VoidCallback onEdit;
  final VoidCallback onToggleStatus;
  final VoidCallback onDelete;

  /// تُستدعى في وضع viewItemsOnly عند الضغط على المشروع.
  final VoidCallback? onOpenItems;

  const _ProjectCard({
    required this.projectId,
    required this.data,
    this.showExcelImport = true,
    this.viewItemsOnly = false,
    required this.onImportExcel,
    required this.onEdit,
    required this.onToggleStatus,
    required this.onDelete,
    this.onOpenItems,
  });

  @override
  State<_ProjectCard> createState() =>
      _ProjectCardState();
}

class _ProjectCardState
    extends State<_ProjectCard> {
  bool _expanded = false;
  bool _recomputing = false;

  // ============================================================
  // footnote: عدد البنود وآخر تحديث للتكاليف
  // ============================================================

  String _costsFootnote(Map<String, dynamic> data) {
    final items =
        data['costsProjectItemCount'];

    final costed =
        data['costsItemCount'];

    final updated =
        data['costsUpdatedAt'];

    final buffer = StringBuffer();

    if (items is int && items > 0) {
      buffer.write('محسوبة من $items بند');

      if (costed is int) {
        buffer.write('، ولـ $costed بند تكلفة مسجلة');
      }
    } else {
      buffer.write(
        'لا توجد بنود لهذا المشروع بعد، '
        'أو لم تتم إعادة حساب التكاليف',
      );
    }

    if (updated is Timestamp) {
      final date = updated.toDate();

      buffer.write(
        ' — آخر تحديث: ${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year}',
      );
    }

    return buffer.toString();
  }

  /// سطر قسم واحد في بطاقة المشروع: المخطط، ومع الفعلي إن وُجد.
  /// ملخص عدد أسطر التكلفة المفصّلة في بنود المشروع.
  String? _costsLineSummary(Map<String, dynamic> data) {
    final planned = data['costsLineCount'];
    final actual = data['actualCostsLineCount'];

    final plannedCount = planned is num ? planned.toInt() : 0;
    final actualCount = actual is num ? actual.toInt() : 0;

    if (plannedCount <= 0 && actualCount <= 0) return null;

    if (actualCount > 0) {
      return '$plannedCount سطر مخطط، $actualCount سطر فعلي';
    }

    return '$plannedCount سطر مخطط';
  }

  String _costsCategoryValue(
    Map<String, dynamic> data,
    CostCategory category,
  ) {
    final planned =
        ProjectCosts.nonNegative(data[category.totalField]);
    final actual =
        ProjectCosts.nonNegative(data[category.actualField]);

    final plannedText = ProjectCosts.formatMoney(planned);

    if (actual <= 0) return plannedText;

    return 'فعلي ${ProjectCosts.formatMoney(actual)} '
        '/ مخطط $plannedText';
  }

  // ============================================================
  // إعادة حساب تكاليف المشروع من بنوده
  // ============================================================

  Future<void> _recomputeCosts() async {
    if (_recomputing) return;

    setState(() {
      _recomputing = true;
    });

    try {
      final totals =
          await ProjectCostSync.applyTotals(
        widget.projectId,
      );

      if (!mounted) return;

      AppWidgets.showSuccess(
        context,
        totals.hasCosts
            ? 'تمت إعادة الحساب: '
                '${ProjectCosts.formatMoney(totals.total)}'
            : 'لا توجد تكاليف مسجلة في بنود هذا المشروع',
      );
    } catch (e) {
      if (!mounted) return;

      AppWidgets.showError(
        context,
        'تعذرت إعادة حساب التكاليف:\n$e',
      );
    } finally {
      if (mounted) {
        setState(() {
          _recomputing = false;
        });
      }
    }
  }

  // ============================================================
  // تنسيق التاريخ
  // ============================================================

  String _formatDate(dynamic value) {
    if (value == null) {
      return 'غير محدد';
    }

    DateTime? date;

    if (value is Timestamp) {
      date = value.toDate();
    } else if (value is DateTime) {
      date = value;
    }

    if (date == null) {
      return 'غير محدد';
    }

    return '${date.day.toString().padLeft(2, '0')} / '
        '${date.month.toString().padLeft(2, '0')} / '
        '${date.year}';
  }

  // ============================================================
  // بناء البطاقة
  // ============================================================

  @override
  Widget build(BuildContext context) {
    final data = widget.data;

    final name =
        data['name']?.toString() ??
            'بدون اسم';

    final code =
        data['code']?.toString() ??
            '';

    final governorate =
        data['governorateName']
                ?.toString() ??
            'غير محددة';

    final district =
        data['districtName']
                ?.toString() ??
            'غير محددة';

    final sector =
        (data['sectorName'] ?? '')
            .toString()
            .trim();

    final location =
        ProjectLocation.fromProject(data);

    final status =
        data['status']?.toString() ??
            'active';

    final bool isActive =
        status == 'active';

    final startDate =
        _formatDate(
      data['startDate'],
    );

    final endDate =
        _formatDate(
      data['endDate'],
    );

    final duration =
        data['duration'];

    final int boqItemsCount =
        ProjectCosts.nonNegative(data['boqItemsCount']).round();
    final double boqTotal =
        ProjectCosts.nonNegative(data['boqGrandTotal']) > 0
            ? ProjectCosts.nonNegative(data['boqGrandTotal'])
            : ProjectCosts.nonNegative(data['boqTotal']);
    final String boqFileName =
        (data['boqFileName'] ?? '').toString().trim();

    return AppCard(
      padding:
          const EdgeInsets.all(18),
      onTap: widget.viewItemsOnly ? widget.onOpenItems : null,
      child: Column(
        crossAxisAlignment:
            CrossAxisAlignment.stretch,
        children: [
          // ======================================================
          // رأس المشروع
          // ======================================================

          InkWell(
            borderRadius:
                BorderRadius.circular(12),
            // في وضع «عرض المشاريع» يفتح الضغط على رأس البطاقة بنود
            // المشروع للقراءة فقط، بدل طي/فتح التفاصيل.
            onTap: widget.viewItemsOnly
                ? widget.onOpenItems
                : () {
                    setState(() {
                      _expanded =
                          !_expanded;
                    });
                  },
            child: Padding(
              padding:
                  const EdgeInsets.all(4),
              child: Row(
                crossAxisAlignment:
                    CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration:
                        BoxDecoration(
                      color: AppColors
                          .primary
                          .withValues(
                        alpha: 0.10,
                      ),
                      borderRadius:
                          BorderRadius
                              .circular(
                        14,
                      ),
                    ),
                    child:
                        const Icon(
                      Icons.business,
                      color:
                          AppColors.primary,
                      size: 27,
                    ),
                  ),

                  AppSpacingHorizontal.md,

                  Expanded(
                    child: Column(
                      crossAxisAlignment:
                          CrossAxisAlignment
                              .start,
                      children: [
                        Text(
                          name,
                          maxLines: 2,
                          overflow:
                              TextOverflow
                                  .ellipsis,
                          style:
                              AppTextStyles
                                  .cardTitle,
                        ),

                        AppSpacing
                            .verticalXs,

                        Row(
                          children: [
                            const Icon(
                              Icons.qr_code,
                              size: 16,
                              color:
                                  AppColors
                                      .textSecondary,
                            ),
                            AppSpacingHorizontal
                                .xs,
                            Expanded(
                              child: Text(
                                code.isEmpty
                                    ? 'رقم المشروع غير محدد'
                                    : 'رقم المشروع: $code',
                                overflow:
                                    TextOverflow
                                        .ellipsis,
                                style:
                                    AppTextStyles
                                        .bodySecondary,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  AppSpacingHorizontal.sm,

                  AppStatusBadge(
                    text: isActive
                        ? 'نشط'
                        : 'معطل',
                    color: isActive
                        ? AppColors.success
                        : AppColors.warning,
                  ),

                  AppSpacingHorizontal.xs,

                  Icon(
                    widget.viewItemsOnly
                        ? Icons.chevron_left
                        : _expanded
                            ? Icons.expand_less
                            : Icons.expand_more,
                    color:
                        AppColors.textSecondary,
                  ),
                ],
              ),
            ),
          ),

          // في وضع العرض فقط: عرض بنود المشروع مباشرة مع إمكانية فتح التفاصيل الكاملة.
          if (widget.viewItemsOnly) ...[
            AppSpacing.verticalSm,
            Row(
              children: [
                const Icon(
                  Icons.table_chart_outlined,
                  size: 16,
                  color: AppColors.textSecondary,
                ),
                AppSpacingHorizontal.xs,
                Expanded(
                  child: Text(
                    boqItemsCount > 0
                        ? '$boqItemsCount بند مستورد — اضغط لعرض بنود المشروع'
                        : 'اضغط لعرض بنود المشروع',
                    style: AppTextStyles.bodySecondary,
                  ),
                ),
              ],
            ),
            AppSpacing.verticalSm,
            _ProjectItemsInlineList(
              projectId: widget.projectId,
              onOpenAll: widget.onOpenItems,
            ),
          ],

          // خيار سريع وواضح لاستيراد أي ملف بنود عند اختيار المشروع.
          if (widget.showExcelImport && !widget.viewItemsOnly) ...[
            AppSpacing.verticalSm,
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ElevatedButton.icon(
                  onPressed: widget.onImportExcel,
                  icon: const Icon(Icons.upload_file_outlined, size: 18),
                  label: Text(
                    boqItemsCount > 0
                        ? 'استيراد / تحديث ملف البنود ($boqItemsCount بند)'
                        : 'استيراد ملف بنود المشروع (أي ملف)',
                  ),
                ),
                if (boqTotal > 0)
                  Text(
                    'إجمالي جدول الكميات: ${ProjectCosts.formatNumber(boqTotal)}'
                    '${boqFileName.isNotEmpty ? ' • $boqFileName' : ''}',
                    style: AppTextStyles.small.copyWith(
                      color: AppColors.success,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
          ],

          // ======================================================
          // التفاصيل
          // ======================================================

          if (_expanded) ...[
            AppSpacing.verticalMd,

            const Divider(),

            AppSpacing.verticalMd,

            Row(
              children: [
                const Icon(
                  Icons.info_outline,
                  color:
                      AppColors.primary,
                ),
                AppSpacingHorizontal.sm,
                Text(
                  'تفاصيل المشروع',
                  style:
                      AppTextStyles.sectionTitle,
                ),
              ],
            ),

            AppSpacing.verticalMd,

            AppInfoRow(
              icon: Icons.qr_code,
              label: 'رقم المشروع',
              value: code.isEmpty
                  ? 'غير محدد'
                  : code,
            ),

            AppInfoRow(
              icon: Icons.business,
              label: 'اسم المشروع',
              value: name,
            ),

            AppInfoRow(
              icon: Icons.location_city,
              label: 'المحافظة',
              value: governorate,
            ),

            AppInfoRow(
              icon: Icons.location_on,
              label: 'المديرية',
              value: district,
            ),

            AppInfoRow(
              icon: Icons.map_outlined,
              label: 'القطاع',
              value: sector.isEmpty ? 'غير محدد' : sector,
            ),

            if (location != null)
              AppInfoRow(
                icon: Icons.location_on_outlined,
                label: 'الموقع الجغرافي (GPS)',
                value: location.label,
              ),

            AppInfoRow(
              icon: Icons.info_outline,
              label: 'الحالة',
              value: isActive
                  ? 'نشط'
                  : 'معطل',
            ),

            AppInfoRow(
              icon: Icons.calendar_month,
              label: 'تاريخ البداية',
              value: startDate,
            ),

            AppInfoRow(
              icon: Icons.event,
              label: 'تاريخ النهاية',
              value: endDate,
            ),

            if (duration != null)
              AppInfoRow(
                icon: Icons.timer,
                label: 'مدة المشروع',
                value: '$duration يوم',
              ),

            if (widget.showExcelImport && !widget.viewItemsOnly) ...[
              AppSpacing.verticalMd,
              const Divider(),
              AppSpacing.verticalMd,
              Row(
                children: [
                  const Icon(
                    Icons.table_chart_outlined,
                    color: AppColors.primary,
                  ),
                  AppSpacingHorizontal.sm,
                  const Expanded(
                    child: Text(
                      'بنود المشروع (استيراد أي ملف)',
                      style: AppTextStyles.sectionTitle,
                    ),
                  ),
                ],
              ),
              AppSpacing.verticalSm,
              AppInfoRow(
                icon: Icons.format_list_numbered,
                label: 'عدد البنود المستوردة',
                value: boqItemsCount > 0 ? '$boqItemsCount بند' : 'لم تُستورد بعد',
              ),
              if (boqTotal > 0)
                AppInfoRow(
                  icon: Icons.receipt_long_outlined,
                  label: 'إجمالي جدول الكميات',
                  value: ProjectCosts.formatNumber(boqTotal),
                ),
              if (boqFileName.isNotEmpty)
                AppInfoRow(
                  icon: Icons.attach_file_outlined,
                  label: 'آخر ملف بنود مستورد',
                  value: boqFileName,
                ),
              AppSpacing.verticalSm,
              AppButton(
                text: 'استيراد أي ملف بنود للمشروع وعرض جدول الكميات',
                icon: Icons.upload_file_outlined,
                expanded: true,
                onPressed: widget.onImportExcel,
              ),
            ],

            AppSpacing.verticalMd,

            const Divider(),

            AppSpacing.verticalMd,

            // ======================================================
            // تكاليف المشروع
            // ======================================================

            Row(
              children: [
                const Icon(
                  Icons.payments_outlined,
                  color: AppColors.primary,
                ),
                AppSpacingHorizontal.sm,
                Expanded(
                  child: Text(
                    'تكاليف المشروع (محسوبة من البنود)',
                    style:
                        AppTextStyles.sectionTitle,
                  ),
                ),
                IconButton(
                  tooltip:
                      'إعادة حساب التكاليف من البنود',
                  onPressed:
                      _recomputing
                          ? null
                          : _recomputeCosts,
                  icon: _recomputing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child:
                              CircularProgressIndicator(
                            strokeWidth:
                                2,
                          ),
                        )
                      : const Icon(
                          Icons.refresh,
                        ),
                ),
              ],
            ),

            AppSpacing.verticalSm,

            for (final category in ProjectCosts.categories)
              AppInfoRow(
                icon: category.icon,
                label: category.label,
                value: _costsCategoryValue(data, category),
              ),

            AppInfoRow(
              icon: Icons.calculate_outlined,
              label: 'إجمالي تكلفة المشروع المخطط',
              value: ProjectCosts.formatMoney(
                ProjectCosts.totalOf(data),
              ),
            ),

            if (_costsLineSummary(data) != null)
              AppInfoRow(
                icon: Icons.list_alt,
                label: 'أسطر التكلفة المفصّلة',
                value: _costsLineSummary(data)!,
              ),

            if (ProjectCosts.actualTotalOf(data) > 0)
              AppInfoRow(
                icon: Icons.check_circle_outline,
                label: 'الإجمالي الفعلي المسجل في البنود',
                value: ProjectCosts.formatMoney(
                  ProjectCosts.actualTotalOf(data),
                ),
              ),

            if (ProjectCosts.actualTotalOf(data) > 0)
              AppInfoRow(
                icon: Icons.payments_outlined,
                label: 'إجمالي تكلفة المشروع المعتمد',
                value: ProjectCosts.formatMoney(
                  ProjectCosts.effectiveTotalOf(data),
                ),
              ),

            AppSpacing.verticalXs,

            Text(
              _costsFootnote(data),
              textAlign:
                  TextAlign.right,
              style:
                  AppTextStyles.small,
            ),

            AppSpacing.verticalMd,

            const Divider(),

            AppSpacing.verticalMd,

            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment:
                  WrapAlignment.end,
              children: [
                if (location != null)
                  OutlinedButton.icon(
                    onPressed: () async {
                      final opened =
                          await MapLauncher.openLocation(
                        location,
                      );

                      if (!opened && context.mounted) {
                        AppWidgets.showError(
                          context,
                          'تعذر فتح الخرائط على هذا الجهاز.',
                        );
                      }
                    },
                    icon: const Icon(
                      Icons.map_outlined,
                      size: 18,
                    ),
                    label:
                        const Text('الموقع على الخريطة'),
                  ),

                OutlinedButton.icon(
                  onPressed:
                      widget.onEdit,
                  icon: const Icon(
                    Icons.edit,
                    size: 18,
                  ),
                  label:
                      const Text('تعديل'),
                ),

                OutlinedButton.icon(
                  onPressed:
                      widget.onToggleStatus,
                  icon: Icon(
                    isActive
                        ? Icons.pause_circle_outline
                        : Icons.play_circle_outline,
                    size: 18,
                  ),
                  label: Text(
                    isActive
                        ? 'تعطيل'
                        : 'تفعيل',
                  ),
                ),

                IconButton(
                  tooltip:
                      'حذف المشروع',
                  onPressed:
                      widget.onDelete,
                  color:
                      AppColors.danger,
                  icon:
                      const Icon(
                    Icons.delete_outline,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

// ==================================================================
// نموذج إضافة / تعديل المشروع
// ==================================================================

class ProjectFormDialog
    extends StatefulWidget {
  final String? projectId;
  final Map<String, dynamic>?
      existingData;
  final String? governorateId;
  final String? governorateName;

  const ProjectFormDialog({
    super.key,
    this.projectId,
    this.existingData,
    this.governorateId,
    this.governorateName,
  });

  @override
  State<ProjectFormDialog> createState() =>
      _ProjectFormDialogState();
}

class _ProjectFormDialogState
    extends State<ProjectFormDialog> {
  final FirebaseFirestore _firestore =
      FirebaseFirestore.instance;

  final GlobalKey<FormState>
      _formKey =
      GlobalKey<FormState>();

  late final TextEditingController
      _nameController;

  late final TextEditingController
      _codeController;

  late final TextEditingController
      _durationController;

  late final TextEditingController
      _latitudeController;

  late final TextEditingController
      _longitudeController;

  /// هل بدأ إدخال الإحداثيات؟ يُظهر زر «معاينة على الخريطة».
  bool _gpsStarted = false;

  DateTime? _startDate;

  String? _selectedGovernorateId;
  String? _selectedGovernorateName;

  String? _selectedDistrictId;
  String? _selectedDistrictName;

  /// القطاع المختار من جدول القطاعات (sectors).
  String? _selectedSectorId;
  String? _selectedSectorName;

  /// قطاعات المديرية المختارة (تُجلب مرة عند تغيير المديرية).
  List<ProjectSector> _sectorOptions = const <ProjectSector>[];
  bool _sectorsLoading = false;

  bool _loading = false;

  bool get _isEditing =>
      widget.projectId != null;

  // ============================================================
  // البداية
  // ============================================================

  @override
  void initState() {
    super.initState();

    final data =
        widget.existingData;

    _nameController =
        TextEditingController(
      text:
          data?['name']?.toString() ??
              '',
    );

    _codeController =
        TextEditingController(
      text:
          data?['code']?.toString() ??
              '',
    );

    _durationController =
        TextEditingController(
      text:
          data?['duration']?.toString() ??
              '',
    );

    // الموقع الجغرافي المسجّل سابقًا (إن وُجد) يُعبّأ في الحقول.
    final existingLocation =
        ProjectLocation.fromProject(data);

    _latitudeController =
        TextEditingController(
      text:
          existingLocation?.latitudeText ??
              '',
    );

    _longitudeController =
        TextEditingController(
      text:
          existingLocation?.longitudeText ??
              '',
    );

    // زر «معاينة على الخريطة» يظهر فور بدء إدخال الإحداثيات.
    _gpsStarted =
        _latitudeController.text.trim().isNotEmpty ||
        _longitudeController.text.trim().isNotEmpty;
    _latitudeController.addListener(_handleGpsInputChanged);
    _longitudeController.addListener(_handleGpsInputChanged);

    _selectedGovernorateId =
        (widget.governorateId?.trim().isNotEmpty == true
            ? widget.governorateId
            : data?['governorateId']?.toString());

    _selectedGovernorateName =
        (widget.governorateName?.trim().isNotEmpty == true
            ? widget.governorateName
            : data?['governorateName']?.toString());

    _selectedDistrictId =
        data?['districtId']?.toString();

    _selectedDistrictName =
        data?['districtName']?.toString();

    _selectedSectorId =
        (data?['sectorId'] ?? '').toString().trim().isEmpty
            ? null
            : (data?['sectorId'] ?? '').toString().trim();

    _selectedSectorName =
        (data?['sectorName'] ?? '').toString().trim().isEmpty
            ? null
            : (data?['sectorName'] ?? '').toString().trim();

    // قطاعات المديرية الحالية (عند التعديل) تُجلب بعد بناء النموذج.
    if ((_selectedGovernorateId ?? '').trim().isNotEmpty &&
        (_selectedDistrictId ?? '').trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadSectorOptions();
      });
    }

    final startDate =
        data?['startDate'];

    if (startDate is Timestamp) {
      _startDate =
          startDate.toDate();
    } else if (startDate is DateTime) {
      _startDate = startDate;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _codeController.dispose();
    _durationController.dispose();
    _latitudeController.dispose();
    _longitudeController.dispose();

    super.dispose();
  }

  // ============================================================
  // معاينة الموقع الجغرافي (GPS) قبل الحفظ
  // ============================================================

  /// إظهار/إخفاء زر «معاينة على الخريطة» حسب بدء إدخال الإحداثيات.
  void _handleGpsInputChanged() {
    final bool started =
        _latitudeController.text.trim().isNotEmpty ||
        _longitudeController.text.trim().isNotEmpty;

    if (started == _gpsStarted) return;
    if (!mounted) return;

    setState(() => _gpsStarted = started);
  }

  /// فتح الإحداثيات المكتوبة حاليًا في خرائط جوجل قبل الحفظ.
  ///
  /// يدعم اللصق المدمج «خط العرض، خط الطول» في الحقل الأول،
  /// ويرفض القيم الناقصة أو خارج النطاق برسالة عربية صريحة.
  Future<void> _previewGpsLocation() async {
    ProjectLocation? location;

    try {
      location = ProjectLocation.parse(
        latitude: _latitudeController.text,
        longitude: _longitudeController.text,
      );
    } on FormatException catch (e) {
      if (!mounted) return;

      AppWidgets.showError(context, '${e.message}');
      return;
    }

    if (location == null) {
      if (!mounted) return;

      AppWidgets.showWarning(
        context,
        'أدخل خط العرض وخط الطول أولًا '
        '(أو الصق الإحداثيتين معًا في حقل خط العرض).',
      );
      return;
    }

    final bool opened =
        await MapLauncher.openLocation(location);

    if (!opened && mounted) {
      AppWidgets.showError(
        context,
        'تعذر فتح الخرائط على هذا الجهاز.',
      );
    }
  }

  // ============================================================
  // تنسيق التاريخ
  // ============================================================

  String _formatDate(DateTime date) {
    return '${date.day.toString().padLeft(2, '0')} / '
        '${date.month.toString().padLeft(2, '0')} / '
        '${date.year}';
  }

  // ============================================================
  // اختيار تاريخ البداية
  // ============================================================

  Future<void> _selectStartDate() async {
    if (_loading) return;

    final now = DateTime.now();

    final selected =
        await showDatePicker(
      context: context,

      initialDate:
          _startDate ?? now,

      firstDate:
          DateTime(2020),

      lastDate:
          DateTime(2100),

      // ========================================================
      // مهم:
      // لا نضع locale هنا.
      //
      // هذا يمنع ظهور مشكلة التقويم/التاريخ في بعض
      // إصدارات Flutter وخصوصًا Web.
      // ========================================================

      helpText:
          'اختر تاريخ بداية المشروع',

      cancelText:
          'إلغاء',

      confirmText:
          'اختيار',

      fieldLabelText:
          'التاريخ',

      fieldHintText:
          'يوم/شهر/سنة',
    );

    if (selected == null ||
        !mounted) {
      return;
    }

    // ==========================================================
    // نخزن التاريخ بدون وقت
    // ==========================================================

    setState(() {
      _startDate = DateTime(
        selected.year,
        selected.month,
        selected.day,
      );
    });
  }

  // ============================================================
  // حفظ المشروع
  // ============================================================

  Future<void> _saveProject() async {
    if (_loading) return;

    if (!_formKey.currentState!.validate()) {
      AppWidgets.showWarning(
        context,
        'يرجى إكمال البيانات المطلوبة',
      );

      return;
    }

    if (_selectedGovernorateId == null) {
      AppWidgets.showWarning(
        context,
        'اختر المحافظة',
      );

      return;
    }

    final String scopedGovernorateId =
        (widget.governorateId ?? '').trim();
    if (scopedGovernorateId.isNotEmpty &&
        (_selectedGovernorateId != scopedGovernorateId ||
            (_isEditing &&
                (widget.existingData?['governorateId'] ?? '')
                        .toString()
                        .trim() !=
                    scopedGovernorateId))) {
      AppWidgets.showError(
        context,
        'لا يمكن إضافة أو تعديل مشروع خارج نطاق محافظتك.',
      );
      return;
    }

    if (_selectedDistrictId == null) {
      AppWidgets.showWarning(
        context,
        'اختر المديرية',
      );

      return;
    }

    if (_sectorOptions.isNotEmpty &&
        (_selectedSectorId == null || _selectedSectorId!.isEmpty)) {
      AppWidgets.showWarning(
        context,
        'اختر القطاع',
      );

      return;
    }

    if (_startDate == null) {
      AppWidgets.showWarning(
        context,
        'اختر تاريخ بداية المشروع',
      );

      return;
    }

    final duration =
        int.tryParse(
      _durationController.text.trim(),
    );

    if (duration == null ||
        duration <= 0) {
      AppWidgets.showWarning(
        context,
        'أدخل مدة صحيحة بالأيام',
      );

      return;
    }

    setState(() {
      _loading = true;
    });

    try {
      final code =
          _codeController.text.trim();

      // ========================================================
      // التحقق من عدم تكرار رقم المشروع
      // ========================================================

      final codeQuery =
          await _firestore
              .collection('projects')
              .where(
                'code',
                isEqualTo: code,
              )
              .limit(10)
              .get();

      final duplicateExists =
          codeQuery.docs.any(
        (doc) =>
            doc.id !=
            widget.projectId,
      );

      if (duplicateExists) {
        if (!mounted) return;

        setState(() {
          _loading = false;
        });

        AppWidgets.showError(
          context,
          'رقم المشروع مستخدم بالفعل',
        );

        return;
      }

      // ========================================================
      // حساب تاريخ النهاية
      //
      // إذا كانت البداية 01/01 والمدة 30 يومًا
      // فالنهاية تكون بعد 30 يومًا.
      // ========================================================

      final endDate =
          DateTime(
        _startDate!.year,
        _startDate!.month,
        _startDate!.day,
      ).add(
        Duration(
          days: duration,
        ),
      );

      // ========================================================
      // الموقع الجغرافي (GPS)
      //
      // اختياري: يُترك فارغًا إن لم يتوفر، ويُرفض إن كان
      // ناقصًا أو خارج النطاق الجغرافي.
      // ========================================================

      ProjectLocation? location = null;

      try {
        location = ProjectLocation.parse(
          latitude: _latitudeController.text,
          longitude: _longitudeController.text,
        );
      } on FormatException catch (e) {
        if (!mounted) return;

        AppWidgets.showError(
          context,
          '${e.message}',
        );

        return;
      }

      // ========================================================
      // بيانات المشروع
      // ========================================================

      final projectData =
          <String, dynamic>{
        'name':
            _nameController.text.trim(),

        'code':
            code,

        'governorateId':
            _selectedGovernorateId,

        'governorateName':
            _selectedGovernorateName,

        'districtId':
            _selectedDistrictId,

        'districtName':
            _selectedDistrictName,

        'sectorId':
            _selectedSectorId ?? '',

        'sectorName':
            _selectedSectorName ?? '',

        'startDate':
            Timestamp.fromDate(
          DateTime(
            _startDate!.year,
            _startDate!.month,
            _startDate!.day,
          ),
        ),

        'duration':
            duration,

        'endDate':
            Timestamp.fromDate(
          DateTime(
            endDate.year,
            endDate.month,
            endDate.day,
          ),
        ),

      };

      if (location != null) {
        projectData[ProjectLocation.latitudeField] =
            location.latitude;
        projectData[ProjectLocation.longitudeField] =
            location.longitude;
      }

      // ========================================================
      // إضافة مشروع
      // ========================================================

      if (!_isEditing) {
        projectData.addAll({
          'status': 'active',
          'createdAt':
              FieldValue.serverTimestamp(),
        });

        final document =
            await _firestore
                .collection('projects')
                .add(
          projectData,
        );

        debugPrint(
          'Project created: ${document.id}',
        );

        // ========================================================
        // تكاليف المشروع تُحسب من البنود،
        // ونجهّز الوثيقة بقيم صفرية حتى تظهر في القوائم.
        // ========================================================

        try {
          await ProjectCostSync.applyTotals(
            document.id,
          );
        } catch (e) {
          debugPrint(
            'تعذر تهيئة تكاليف المشروع: $e',
          );
        }

      }

      // ========================================================
      // تعديل مشروع
      // ========================================================

      else {
        projectData['updatedAt'] =
            FieldValue.serverTimestamp();

        // مسح الموقع إن أُفرغت الحقول عند التعديل.
        if (location == null) {
          projectData[ProjectLocation.latitudeField] =
              FieldValue.delete();
          projectData[ProjectLocation.longitudeField] =
              FieldValue.delete();
        }

        await _firestore
            .collection('projects')
            .doc(widget.projectId)
            .update(
          projectData,
        );

        debugPrint(
          'Project updated: ${widget.projectId}',
        );
      }

      if (!mounted) return;

      AppWidgets.showSuccess(
        context,
        _isEditing ? 'تم تعديل المشروع بنجاح' : 'تمت إضافة المشروع بنجاح',
      );
      Navigator.of(context).pop();
    } catch (e, stackTrace) {
      debugPrint(
        'SAVE PROJECT ERROR: $e',
      );

      debugPrint(
        stackTrace.toString(),
      );

      if (!mounted) return;

      AppWidgets.showError(
        context,
        'حدث خطأ أثناء حفظ المشروع',
      );
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  // ============================================================
  // قطاعات المديرية (من جدول القطاعات الذي يدخله مدير إدارة
  // المشاريع) — يُختار القطاع بعد المحافظة والمديرية.
  // ============================================================

  Future<void> _loadSectorOptions() async {
    final String governorateId = (_selectedGovernorateId ?? '').trim();
    final String districtId = (_selectedDistrictId ?? '').trim();

    if (governorateId.isEmpty || districtId.isEmpty) {
      if (!mounted) return;
      setState(() {
        _sectorOptions = const <ProjectSector>[];
        _sectorsLoading = false;
        _selectedSectorId = null;
        _selectedSectorName = null;
      });
      return;
    }

    setState(() => _sectorsLoading = true);

    List<ProjectSector> options = const <ProjectSector>[];
    try {
      // تُجلب المعطّلة أيضًا، ثم تظهر النشطة فقط — مع إبقاء قطاع
      // المشروع الحالي ولو عُطّل، حتى لا يفقده تعديل المشروع.
      final List<ProjectSector> all = await ProjectSectors.listFor(
        governorateId: governorateId,
        districtId: districtId,
        activeOnly: false,
      );
      options = all
          .where((sector) =>
              sector.active ||
              (_selectedSectorId != null &&
                  sector.id == _selectedSectorId))
          .toList();
    } catch (_) {
      options = const <ProjectSector>[];
    }

    if (!mounted) return;
    setState(() {
      _sectorOptions = options;
      _sectorsLoading = false;
      if (_selectedSectorId != null &&
          !options.any((sector) => sector.id == _selectedSectorId)) {
        _selectedSectorId = null;
        _selectedSectorName = null;
      }
    });
  }

  Widget _buildSectorDropdown() {
    if ((_selectedDistrictId ?? '').trim().isEmpty) {
      return const AppDropdown<String>(
        value: null,
        label: 'القطاع',
        hint: 'اختر المحافظة والمديرية أولًا',
        prefixIcon: Icons.map_outlined,
        items: <DropdownMenuItem<String>>[],
        onChanged: null,
      );
    }

    if (_sectorsLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: LinearProgressIndicator(),
      );
    }

    if (_sectorOptions.isEmpty) {
      return const AppDropdown<String>(
        value: null,
        label: 'القطاع',
        hint: 'لا توجد قطاعات لهذه المديرية — أضفها من «القطاعات» في لوحة إدارة المشاريع',
        prefixIcon: Icons.map_outlined,
        items: <DropdownMenuItem<String>>[],
        onChanged: null,
      );
    }

    return AppDropdown<String>(
      value: _selectedSectorId,
      label: 'القطاع',
      hint: 'اختر القطاع',
      prefixIcon: Icons.map_outlined,
      isExpanded: true,
      items: _sectorOptions
          .map((sector) => DropdownMenuItem<String>(
                value: sector.id,
                child: Text(
                  sector.displayName,
                  overflow: TextOverflow.ellipsis,
                ),
              ))
          .toList(),
      onChanged: _loading
          ? null
          : (value) {
              if (value == null) return;
              final ProjectSector sector =
                  _sectorOptions.firstWhere((element) => element.id == value);
              setState(() {
                _selectedSectorId = sector.id;
                _selectedSectorName = sector.name;
              });
            },
    );
  }

  // ============================================================
  // اختيار المحافظة
  // ============================================================

  Widget _buildGovernorateDropdown() {
    return StreamBuilder<
        QuerySnapshot<
            Map<String, dynamic>>>(
      stream: (() {
        final String scopedGovernorateId =
            (widget.governorateId ?? '').trim();
        Query<Map<String, dynamic>> query =
            _firestore.collection('governorates');
        if (scopedGovernorateId.isNotEmpty) {
          query = query.where(
            FieldPath.documentId,
            isEqualTo: scopedGovernorateId,
          );
        } else {
          query = query.where('active', isEqualTo: true);
        }
        return query.snapshots();
      })(),
      builder:
          (context, snapshot) {
        if (snapshot.connectionState ==
            ConnectionState.waiting) {
          return const LinearProgressIndicator();
        }

        if (snapshot.hasError) {
          debugPrint(
            'Governorates error: ${snapshot.error}',
          );

          return AppError(
            message:
                'تعذر تحميل المحافظات',
            onRetry: () {
              setState(() {});
            },
          );
        }

        final docs = (snapshot.data?.docs ?? const [])
            .where((doc) => doc.data()['active'] != false)
            .toList();

        if (docs.isEmpty) {
          return const AppEmpty(
            message:
                'لا توجد محافظات نشطة',
            icon:
                Icons.location_city,
          );
        }

        final sortedDocs =
            [...docs];

        sortedDocs.sort(
          (a, b) {
            final nameA =
                a.data()['name']?.toString() ??
                    '';

            final nameB =
                b.data()['name']?.toString() ??
                    '';

            return nameA.compareTo(nameB);
          },
        );

        return AppDropdown<String>(
          value:
              _selectedGovernorateId,
          label:
              'المحافظة',
          hint:
              'اختر المحافظة',
          prefixIcon:
              Icons.location_city,
          items:
              sortedDocs.map(
            (doc) {
              final data =
                  doc.data();

              return DropdownMenuItem<String>(
                value: doc.id,
                child: Text(
                  data['name']?.toString() ??
                      '',
                ),
              );
            },
          ).toList(),
          onChanged:
              _loading || widget.governorateId?.trim().isNotEmpty == true
                  ? null
                  : (value) {
                      if (value == null) {
                        return;
                      }

                      final doc =
                          sortedDocs.firstWhere(
                        (element) =>
                            element.id == value,
                      );

                      final data =
                          doc.data();

                      setState(() {
                        _selectedGovernorateId =
                            value;

                        _selectedGovernorateName =
                            data['name']?.toString();

                        _selectedDistrictId =
                            null;

                        _selectedDistrictName =
                            null;

                        _selectedSectorId = null;
                        _selectedSectorName = null;
                        _sectorOptions = const <ProjectSector>[];
                      });
                      _loadSectorOptions();
                    },
        );
      },
    );
  }

  // ============================================================
  // اختيار المديرية
  // ============================================================

  Widget _buildDistrictDropdown() {
    if (_selectedGovernorateId == null) {
      return AppDropdown<String>(
        value: null,
        label: 'المديرية',
        hint: 'اختر المحافظة أولًا',
        prefixIcon:
            Icons.location_on,
        items: const [],
        onChanged: null,
      );
    }

    return StreamBuilder<
        QuerySnapshot<
            Map<String, dynamic>>>(
      stream: _firestore
          .collection('districts')
          .where(
            'governorateId',
            isEqualTo:
                _selectedGovernorateId,
          )
          .where(
            'active',
            isEqualTo: true,
          )
          .snapshots(),
      builder:
          (context, snapshot) {
        if (snapshot.connectionState ==
            ConnectionState.waiting) {
          return const LinearProgressIndicator();
        }

        if (snapshot.hasError) {
          debugPrint(
            'Districts error: ${snapshot.error}',
          );

          return AppError(
            message:
                'تعذر تحميل المديريات',
            onRetry: () {
              setState(() {});
            },
          );
        }

        final docs =
            snapshot.data?.docs ?? [];

        if (docs.isEmpty) {
          return const AppEmpty(
            message:
                'لا توجد مديريات نشطة لهذه المحافظة',
            icon:
                Icons.location_on,
          );
        }

        final sortedDocs =
            [...docs];

        sortedDocs.sort(
          (a, b) {
            final nameA =
                a.data()['name']?.toString() ??
                    '';

            final nameB =
                b.data()['name']?.toString() ??
                    '';

            return nameA.compareTo(nameB);
          },
        );

        return AppDropdown<String>(
          value:
              _selectedDistrictId,
          label:
              'المديرية',
          hint:
              'اختر المديرية',
          prefixIcon:
              Icons.location_on,
          items:
              sortedDocs.map(
            (doc) {
              final data =
                  doc.data();

              return DropdownMenuItem<String>(
                value: doc.id,
                child: Text(
                  data['name']?.toString() ??
                      '',
                ),
              );
            },
          ).toList(),
          onChanged: _loading
              ? null
              : (value) {
                  if (value == null) return;

                  final doc = sortedDocs.firstWhere(
                    (element) => element.id == value,
                  );
                  final data = doc.data();

                  setState(() {
                    _selectedDistrictId = value;
                    _selectedDistrictName = data['name']?.toString();
                    _selectedSectorId = null;
                    _selectedSectorName = null;
                    _sectorOptions = const <ProjectSector>[];
                  });
                  _loadSectorOptions();
                },
        );
      },
    );
  }

  // ============================================================
  // تاريخ البداية
  // ============================================================

  Widget _buildStartDateField() {
    final dateText =
        _startDate == null
            ? 'اختر تاريخ البداية'
            : _formatDate(
                _startDate!,
              );

    return InkWell(
      onTap:
          _loading
              ? null
              : _selectStartDate,
      borderRadius:
          BorderRadius.circular(12),
      child: InputDecorator(
        decoration:
            InputDecoration(
          labelText:
              'تاريخ بداية المشروع',
          prefixIcon:
              const Icon(
            Icons.calendar_month,
          ),
          border:
              OutlineInputBorder(
            borderRadius:
                BorderRadius.circular(12),
          ),
        ),
        child: Text(
          dateText,
          textAlign:
              TextAlign.right,
          style:
              _startDate == null
                  ? AppTextStyles.bodySecondary
                  : AppTextStyles.body,
        ),
      ),
    );
  }

  // ============================================================
  // النموذج
  // ============================================================

  Widget _buildForm() {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment:
            CrossAxisAlignment.stretch,
        children: [
          AppTextField(
            controller:
                _nameController,
            label:
                'اسم المشروع',
            hint:
                'مثال: مشروع طريق إب',
            prefixIcon:
                Icons.business,
            validator:
                (value) {
              if (value == null ||
                  value.trim().isEmpty) {
                return 'أدخل اسم المشروع';
              }

              return null;
            },
          ),

          AppSpacing.verticalMd,

          AppTextField(
            controller:
                _codeController,
            label:
                'رقم / كود المشروع',
            hint:
                'مثال: PRJ-001',
            prefixIcon:
                Icons.qr_code,
            validator:
                (value) {
              if (value == null ||
                  value.trim().isEmpty) {
                return 'أدخل رقم المشروع';
              }

              return null;
            },
          ),

          AppSpacing.verticalMd,

          _buildGovernorateDropdown(),

          AppSpacing.verticalMd,

          _buildDistrictDropdown(),

          AppSpacing.verticalMd,

          _buildSectorDropdown(),

          AppSpacing.verticalMd,

          _buildStartDateField(),

          AppSpacing.verticalMd,

          AppNumberField(
            controller:
                _durationController,
            label:
                'مدة المشروع بالأيام',
            hint:
                'مثال: 360',
            prefixIcon:
                Icons.timer,
            validator:
                (value) {
              if (value == null ||
                  value.trim().isEmpty) {
                return 'أدخل مدة المشروع';
              }

              final number =
                  int.tryParse(
                value.trim(),
              );

              if (number == null ||
                  number <= 0) {
                return 'أدخل عدد أيام صحيح';
              }

              return null;
            },
          ),

          AppSpacing.verticalMd,

          // ========================================================
          // الموقع الجغرافي (GPS) — يُحدَّد عند إنشاء المشروع
          // ويمكن تعديله لاحقًا؛ الفراغ يعني عدم توفر الموقع.
          // ========================================================

          AppResponsiveGrid(
            minItemWidth: 240,
            spacing: AppSpacing.sm,
            children: <Widget>[
              AppTextField(
                controller: _latitudeController,
                label: 'خط العرض (GPS)',
                hint: 'مثال: 15.3694',
                prefixIcon: Icons.location_on_outlined,
                helperText:
                    'يمكن لصق «خط العرض، خط الطول» معًا هنا',
                keyboardType: const TextInputType
                    .numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
              ),
              AppTextField(
                controller: _longitudeController,
                label: 'خط الطول (GPS)',
                hint: 'مثال: 44.191',
                prefixIcon: Icons.my_location,
                keyboardType: const TextInputType
                    .numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
              ),
            ],
          ),

          AppSpacing.verticalSm,

          // زر المعاينة يظهر بعد بدء إدخال الإحداثيات
          // (قبل الحفظ) لفتح الموقع في خرائط جوجل فورًا.
          if (_gpsStarted) ...[
            AppOutlinedButton(
              label: 'معاينة على الخريطة',
              icon: Icons.map_outlined,
              expanded: true,
              onPressed: _previewGpsLocation,
            ),
          ],

          AppSpacing.verticalLg,

          // ========================================================
          // ملاحظة التكاليف: لا إدخال يدوي هنا.
          // ========================================================

          AppCard(
            color: AppColors.background,
            child: Row(
              crossAxisAlignment:
                  CrossAxisAlignment.start,
              children: const [
                Icon(
                  Icons.payments_outlined,
                  size: 20,
                  color: AppColors.info,
                ),
                AppSpacingHorizontal.sm,
                Expanded(
                  child: Text(
                    'تكاليف المشروع (المواد، أجور العمالة، المعدات، '
                    'المحروقات) لا تُدخل هنا؛ تُحسب تلقائيًا من '
                    'صفحة تفاصيل كل بند وتُجمّع في هذا المشروع.',
                    style: AppTextStyles.bodySecondary,
                  ),
                ),
              ],
            ),
          ),

          AppSpacing.verticalLg,

          Row(
            children: [
              Expanded(
                child:
                    AppOutlinedButton(
                  text:
                      'إلغاء',
                  icon:
                      Icons.close,
                  onPressed:
                      _loading
                          ? null
                          : () {
                              Navigator.of(
                                context,
                              ).pop();
                            },
                ),
              ),

              AppSpacingHorizontal.md,

              Expanded(
                child:
                    ElevatedButton.icon(
                  onPressed:
                      _loading
                          ? null
                          : _saveProject,
                  icon: _loading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child:
                              CircularProgressIndicator(
                            strokeWidth:
                                2,
                            color:
                                Colors.white,
                          ),
                        )
                      : Icon(
                          _isEditing
                              ? Icons.save
                              : Icons.add_business,
                        ),
                  label: Text(
                    _loading
                        ? 'جاري الحفظ...'
                        : _isEditing
                            ? 'حفظ التعديلات'
                            : 'إضافة المشروع',
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ============================================================
  // واجهة النافذة
  // ============================================================

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection:
          TextDirection.rtl,
      child: AlertDialog(
        title: Row(
          children: [
            const Icon(
              Icons.business,
              color:
                  AppColors.primary,
            ),

            AppSpacingHorizontal.sm,

            Expanded(
              child: Text(
                _isEditing
                    ? 'تعديل المشروع'
                    : 'إضافة مشروع',
                style:
                    AppTextStyles.sectionTitle,
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 600,
          child:
              SingleChildScrollView(
            child:
                _buildForm(),
          ),
        ),
      ),
    );
  }
}

/// قائمة مدمجة لبنود المشروع تُعرض مباشرة في وضع «عرض المشاريع».
class _ProjectItemsInlineList extends StatelessWidget {
  const _ProjectItemsInlineList({
    required this.projectId,
    required this.onOpenAll,
  });

  final String projectId;
  final VoidCallback? onOpenAll;

  String _formatQty(dynamic value) {
    final double number = value is num
        ? value.toDouble()
        : (double.tryParse(value?.toString() ?? '') ?? 0);
    if (number == number.roundToDouble()) {
      return number.toInt().toString();
    }
    return number.toStringAsFixed(2);
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('items')
          .where('projectId', isEqualTo: projectId)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 8),
                Text('جاري تحميل البنود...', style: AppTextStyles.small),
              ],
            ),
          );
        }

        if (snapshot.hasError) {
          return Text(
            'تعذر تحميل البنود',
            style: AppTextStyles.small.copyWith(color: AppColors.danger),
          );
        }

        final docs = List<QueryDocumentSnapshot<Map<String, dynamic>>>.from(
          snapshot.data?.docs ?? const [],
        );

        if (docs.isEmpty) {
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.surfaceSubtle,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Text(
              'لا توجد بنود مضافة لهذا المشروع بعد',
              style: AppTextStyles.small,
            ),
          );
        }

        docs.sort((a, b) {
          final da = a.data();
          final db = b.data();
          final sa = da['serialNumber'] ?? da['code'] ?? '';
          final sb = db['serialNumber'] ?? db['code'] ?? '';
          return sa.toString().compareTo(sb.toString());
        });

        const int maxPreview = 5;
        final preview = docs.take(maxPreview).toList();
        final remaining = docs.length - preview.length;

        return Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AppColors.surfaceSubtle,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.list_alt_outlined,
                    size: 16,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'البنود (${docs.length})',
                      style: AppTextStyles.small.copyWith(
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              for (final doc in preview) ...[
                Builder(
                  builder: (context) {
                    final item = doc.data();
                    final String itemName =
                        (item['name'] ?? 'بند بدون اسم').toString().trim();
                    final String code =
                        (item['code'] ?? item['serialNumber'] ?? '')
                            .toString()
                            .trim();
                    final String unit = (item['unit'] ?? '').toString().trim();
                    final String qty = _formatQty(item['contractQuantity']);

                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (code.isNotEmpty) ...[
                            Text(
                              '$code • ',
                              style: AppTextStyles.small.copyWith(
                                fontWeight: FontWeight.bold,
                                color: AppColors.primary,
                              ),
                            ),
                          ],
                          Expanded(
                            child: Text(
                              itemName.isEmpty ? 'بند بدون اسم' : itemName,
                              style: AppTextStyles.small.copyWith(
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            unit.isEmpty ? qty : '$qty $unit',
                            style: AppTextStyles.small,
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
              if (remaining > 0 && onOpenAll != null) ...[
                const SizedBox(height: 4),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: onOpenAll,
                    icon: const Icon(Icons.open_in_new, size: 16),
                    label: Text('عرض كل البنود (+$remaining بند إضافي)'),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}