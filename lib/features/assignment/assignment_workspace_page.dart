import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/services/project_access.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/app_tap_feedback.dart';
import '../../core/widgets/app_widgets.dart';
import '../admin/issues_page.dart';
import 'assignment_details_page.dart';
import 'daily_report_launcher_page.dart';
import 'project_site_photos_page.dart';
import 'supervisor_need_request_page.dart';
import 'supervisor_need_responses_page.dart';

/// صفحة العمل المشتركة لمشرفي البنود (ولوحة السائق القديمة).
///
/// عند [supervisorMode] = true تُقرأ الإسنادات من
/// item_supervisors/supervisorId،
/// وعند false تُقرأ من السجل القديم item_drivers/driverId.
class AssignmentWorkspacePage extends StatelessWidget {
  // =========================================================
  // المشاريع المرتبط بها المستخدم
  // =========================================================

  final List<String> projectIds;

  final bool supervisorMode;

  const AssignmentWorkspacePage({
    super.key,
    required this.projectIds,
    this.supervisorMode = true,
  });

  // =========================================================
  // نصوص وأسماء الحقول حسب الوضع
  // =========================================================

  String get _assigneeLabel => supervisorMode ? 'المشرف' : 'السائق';

  String get _collectionName =>
      supervisorMode ? 'item_supervisors' : 'item_drivers';

  String get _idField => supervisorMode ? 'supervisorId' : 'driverId';

  IconData get _roleIcon => supervisorMode
      ? Icons.supervisor_account_outlined
      : Icons.local_shipping_outlined;

  // =========================================================
  // Firestore
  // =========================================================

  FirebaseFirestore get firestore => FirebaseFirestore.instance;

  // =========================================================
  // جلب البنود المسندة للمستخدم الحالي
  // =========================================================

  Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>> assignmentsStream() {
    final user = FirebaseAuth.instance.currentUser;
    final Set<String> allowedProjectIds = projectIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet();
    if (user == null || allowedProjectIds.isEmpty) {
      return Stream.value(<QueryDocumentSnapshot<Map<String, dynamic>>>[]);
    }

    // كل بث مقيّد بـ projectId داخل Firestore، ثم يُفلتر محليًا على المشرف.
    return ProjectAccess.recordsForProjectIds(
      firestore.collection(_collectionName),
      allowedProjectIds,
    ).map((documents) => documents
        .where((doc) => doc.data()[_idField]?.toString().trim() == user.uid)
        .toList(growable: false));
  }

  // =========================================================
  // تحويل الرقم
  // =========================================================

  double toDouble(dynamic value) {
    if (value == null) {
      return 0;
    }

    if (value is num) {
      return value.toDouble();
    }

    return double.tryParse(value.toString()) ?? 0;
  }

  // =========================================================
  // تنسيق الرقم
  // =========================================================

  String formatNumber(dynamic value) {
    if (value == null) {
      return '0';
    }

    final number = toDouble(value);

    if (number == number.roundToDouble()) {
      return number.toInt().toString();
    }

    return number.toString();
  }

  // =========================================================
  // Build
  // =========================================================

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: AppBarBrandTitle(
            supervisorMode ? 'لوحة مشرف المشروع' : 'لوحة السائق',
          ),
          centerTitle: true,
        ),
        body: user == null
            ? const Center(
                child: Text(
                  'يجب تسجيل الدخول أولاً',
                  textDirection: TextDirection.rtl,
                ),
              )
            : AppContentFrame(
              maxWidth: 1200,
              child: Column(
                children: [
                  if (supervisorMode && projectIds.isNotEmpty)
                    _LinkedProjectsHeader(projectIds: projectIds),
                  if (supervisorMode)
                    _SupervisorMenuBar(projectIds: projectIds),
                  Expanded(
                    child: StreamBuilder<
                        List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
                stream: assignmentsStream(),
                builder: (
                  context,
                  snapshot,
                ) {
                  // =================================================
                  // تحميل
                  // =================================================

                  if (snapshot.connectionState ==
                      ConnectionState.waiting) {
                    return const Center(
                      child: CircularProgressIndicator(),
                    );
                  }

                  // =================================================
                  // خطأ
                  // =================================================

                  if (snapshot.hasError) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          'حدث خطأ أثناء تحميل البنود:\n'
                          '${snapshot.error}',
                          textAlign: TextAlign.center,
                          textDirection: TextDirection.rtl,
                        ),
                      ),
                    );
                  }

                  // السجل نشط ما لم يكن `active` صريحًا بـ false،
                  // حتى لا تختفي التكليفات القديمة التي لا تحمل الحقل.
                  final List<QueryDocumentSnapshot<Map<String, dynamic>>>
                      assignments = (snapshot.data ??
                              <QueryDocumentSnapshot<Map<String, dynamic>>>[])
                          .where((doc) => doc.data()['active'] != false)
                          .toList();

                  // =================================================
                  // لا توجد بنود
                  // =================================================

                  if (assignments.isEmpty) {
                    return Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            _roleIcon,
                            size: 75,
                          ),
                          const SizedBox(height: 15),
                          const Text(
                            'لا توجد بنود مسندة إليك',
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.bold,
                            ),
                            textDirection: TextDirection.rtl,
                          ),
                          const SizedBox(height: 8),
                          const Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 30,
                            ),
                            child: Text(
                              'ستظهر هنا البنود التي يسندها لك مدير التكلفة والإنتاج '
                              'بعد اختيار مشرف البند في صفحة تفاصيل البند. '
                              'وبعد إسناد أي بند اضغطه هنا لإدخال تكاليفه '
                              'الفعلية واستهلاك محروقاته — وستصل محروقاته '
                              'تلقائيًا إلى مدير المحروقات.',
                              textAlign: TextAlign.center,
                              textDirection: TextDirection.rtl,
                            ),
                          ),
                        ],
                      ),
                    );
                  }

                  // =================================================
                  // البنود المسندة
                  // =================================================

                  return ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: assignments.length,
                    itemBuilder: (
                      context,
                      index,
                    ) {
                      final assignment = assignments[index].data();

                      // =================================================
                      // رقم البند
                      // =================================================

                      final itemId = assignment['itemId']?.toString();

                      if (itemId == null || itemId.isEmpty) {
                        return const SizedBox.shrink();
                      }

                      // =================================================
                      // جلب بيانات البند
                      // =================================================

                      // StreamBuilder بدل FutureBuilder حتى تتحدث
                      // الكميات فور تسجيل المشرف لها في صفحة البند.
                      return StreamBuilder<
                          DocumentSnapshot<Map<String, dynamic>>>(
                        stream: firestore
                            .collection('items')
                            .doc(itemId)
                            .snapshots(),
                        builder: (
                          context,
                          itemSnapshot,
                        ) {
                          // =================================================
                          // تحميل
                          // =================================================

                          if (itemSnapshot.connectionState ==
                              ConnectionState.waiting) {
                            return const Card(
                              margin: EdgeInsets.only(
                                bottom: 15,
                              ),
                              child: Padding(
                                padding: EdgeInsets.all(25),
                                child: Center(
                                  child: CircularProgressIndicator(),
                                ),
                              ),
                            );
                          }

                          // =================================================
                          // خطأ
                          // =================================================

                          if (itemSnapshot.hasError) {
                            return Card(
                              margin: const EdgeInsets.only(
                                bottom: 15,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Text(
                                  'حدث خطأ أثناء تحميل البند:\n'
                                  '${itemSnapshot.error}',
                                  textAlign: TextAlign.center,
                                  textDirection: TextDirection.rtl,
                                ),
                              ),
                            );
                          }

                          // =================================================
                          // البند غير موجود
                          // =================================================

                          final itemDocument = itemSnapshot.data;

                          if (itemDocument == null ||
                              !itemDocument.exists) {
                            return const SizedBox.shrink();
                          }

                          final itemData = itemDocument.data() ?? {};

                          // =================================================
                          // التأكد من المشروع
                          // =================================================

                          final itemProjectId =
                              itemData['projectId']?.toString();

                          if (itemProjectId == null ||
                              itemProjectId.isEmpty) {
                            return const SizedBox.shrink();
                          }

                          if (projectIds.isNotEmpty &&
                              !projectIds.contains(itemProjectId)) {
                            return const SizedBox.shrink();
                          }

                          // =================================================
                          // جلب تفاصيل البند
                          //
                          // item_details/{itemId}
                          // =================================================

                          return StreamBuilder<
                              DocumentSnapshot<Map<String, dynamic>>>(
                            stream: firestore
                                .collection('item_details')
                                .doc(itemId)
                                .snapshots(),
                            builder: (
                              context,
                              detailsSnapshot,
                            ) {
                              // لا نؤخر عرض البند حتى تصل تفاصيله؛
                              // تُحدّث البطاقة تلقائيًا عند وصولها.
                              // =================================================
                              // بيانات التفاصيل
                              // =================================================

                              final detailsData =
                                  detailsSnapshot.data?.data() ?? {};

                              // =================================================
                              // بطاقة البند
                              // =================================================

                              return _AssignmentItemCard(
                                data: itemData,
                                projectId: itemProjectId,
                                detailsData: detailsData,
                                detailsStatus: detailsSnapshot.hasError
                                    ? 'تعذر تحميل تفاصيل الكميات المخططة'
                                    : !detailsSnapshot.hasData
                                        ? 'جاري تحميل تفاصيل الكميات المخططة...'
                                        : null,
                                formatNumber: formatNumber,
                                toDouble: toDouble,
                                supervisorMode: supervisorMode,
                                assigneeLabel: _assigneeLabel,
                                onTap: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          AssignmentDetailsPage(
                                        projectId: itemProjectId,
                                        itemId: itemId,
                                      ),
                                    ),
                                  );
                                },
                              );
                            },
                          );
                        },
                      );
                    },
                  );
                },
                    ),
                  ),
                ],
              ),
            ),
      ),
    );
  }
}

/// أسماء المشاريع المرتبطة تظهر حتى قبل تحميل الإسنادات أو عند عدم وجودها.
class _LinkedProjectsHeader extends StatelessWidget {
  const _LinkedProjectsHeader({required this.projectIds});
  final List<String> projectIds;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      color: Theme.of(context).colorScheme.primaryContainer,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('المشاريع المرتبطة', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: projectIds.toSet().map((id) => Padding(
                padding: const EdgeInsetsDirectional.only(end: 14),
                child: _ProjectName(projectId: id),
              )).toList(),
            ),
          ),
        ],
      ),
    );
  }
}

/// الاسم الحالي من المشروع، مع اسم البند المحفوظ كبديل أثناء التحميل.
class _ProjectName extends StatelessWidget {
  const _ProjectName({required this.projectId, this.fallback});
  final String projectId;
  final String? fallback;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('projects').doc(projectId).snapshots(),
      builder: (context, snapshot) {
        final savedName = (fallback ?? '').trim();
        final currentName = (snapshot.data?.data()?['name'] ?? '').toString().trim();
        final String name;
        if (snapshot.hasData && !snapshot.data!.exists) {
          name = 'المشروع غير متاح';
        } else if (currentName.isNotEmpty) {
          name = currentName;
        } else if (savedName.isNotEmpty) {
          name = savedName;
        } else if (snapshot.hasError) {
          name = 'تعذر تحميل اسم المشروع';
        } else if (!snapshot.hasData) {
          name = 'جاري تحميل اسم المشروع...';
        } else {
          name = 'المشروع غير متاح';
        }
        return Text('المشروع: $name', style: TextStyle(color: Colors.grey.shade700, fontSize: 13));
      },
    );
  }
}

// =============================================================
// بطاقة البند المسند
// =============================================================

class _AssignmentItemCard extends StatelessWidget {
  final Map<String, dynamic> data;
  final String projectId;
  final Map<String, dynamic> detailsData;
  final String? detailsStatus;
  final String Function(dynamic) formatNumber;
  final double Function(dynamic) toDouble;
  final bool supervisorMode;
  final String assigneeLabel;
  final VoidCallback onTap;

  const _AssignmentItemCard({
    required this.data,
    required this.projectId,
    required this.detailsData,
    this.detailsStatus,
    required this.formatNumber,
    required this.toDouble,
    required this.supervisorMode,
    required this.assigneeLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    // =========================================================
    // اسم البند
    // =========================================================

    final itemName =
        data['itemDefinitionName']?.toString() ??
        data['name']?.toString() ??
        'بدون اسم';

    // =========================================================
    // نوع البند
    // =========================================================

    final typeName = data['typeName']?.toString() ?? '';

    // =========================================================
    // الكود
    // =========================================================

    final code = data['code']?.toString() ?? '-';

    // =========================================================
    // الوحدة
    // =========================================================

    final unit = data['unit']?.toString() ?? '';

    // =========================================================
    // الكمية التعاقدية
    // =========================================================

    final contractQuantity = formatNumber(
      data['contractQuantity'],
    );

    // =========================================================
    // متابعة التنفيذ
    // =========================================================

    final contractValue = toDouble(data['contractQuantity']);
    final executedValue = toDouble(data['executedQuantity']);

    final remainingValue = (contractValue - executedValue) < 0
        ? 0.0
        : (contractValue - executedValue);

    final progressValue = contractValue <= 0
        ? 0.0
        : (executedValue / contractValue).clamp(0.0, 1.0).toDouble();

    // =========================================================
    // القيم الافتراضية
    // =========================================================

    final defaultWorkingHours =
        detailsData['defaultWorkingHours'];

    final defaultDiesel =
        detailsData['defaultDieselQuantity'];

    final defaultOil =
        detailsData['defaultOilQuantity'];

    return Card(
      margin: const EdgeInsets.only(bottom: 15),
      elevation: 2,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // =================================================
              // اسم البند
              // =================================================

              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      color: Theme.of(context)
                          .colorScheme
                          .primaryContainer,
                    ),
                    child: Icon(
                      supervisorMode
                          ? Icons.supervisor_account_outlined
                          : Icons.local_shipping,
                      size: 30,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          itemName,
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.bold,
                          ),
                          textDirection: TextDirection.rtl,
                        ),
                        if (supervisorMode) ...[
                          const SizedBox(height: 4),
                          _ProjectName(
                            projectId: projectId,
                            fallback: data['projectName']?.toString(),
                          ),
                        ],
                        if (typeName.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            'النوع: $typeName',
                            style: TextStyle(
                              color: Colors.grey.shade700,
                            ),
                            textDirection: TextDirection.rtl,
                          ),
                        ],
                        const SizedBox(height: 4),
                        Text(
                          'الكود: $code',
                          style: TextStyle(
                            color: Colors.grey.shade700,
                          ),
                          textDirection: TextDirection.rtl,
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              const Divider(height: 25),

              // =================================================
              // الكمية التعاقدية
              // =================================================

              _Info(
                title: 'الكمية التعاقدية',
                value: '$contractQuantity $unit',
                icon: Icons.assignment,
              ),

              const SizedBox(height: 8),

              Row(
                children: [
                  Expanded(
                    child: _Info(
                      title: 'الكمية المنفذة',
                      value:
                          '${formatNumber(executedValue)} $unit',
                      icon: Icons.done_all,
                    ),
                  ),
                  Expanded(
                    child: _Info(
                      title: 'المتبقي',
                      value:
                          '${formatNumber(remainingValue)} $unit',
                      icon: Icons.pending_actions,
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 10),

              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: progressValue,
                  minHeight: 8,
                  backgroundColor:
                      Colors.blueGrey.shade100,
                ),
              ),

              const SizedBox(height: 4),

              Text(
                'نسبة التنفيذ: '
                '${(progressValue * 100).toStringAsFixed(1)}%',
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.grey.shade700,
                ),
                textDirection: TextDirection.rtl,
              ),

              if ('${detailsData['supervisorName'] ?? detailsData['driverName'] ?? ''}'
                      .isNotEmpty) ...[
                const SizedBox(height: 8),
                _Info(
                  title: assigneeLabel,
                  value:
                      '${detailsData['supervisorName'] ?? detailsData['driverName']}',
                  icon: Icons.person_outline,
                ),
              ],

              const SizedBox(height: 15),

              // =================================================
              // الكميات المخططة (من مدير التكلفة والإنتاج)
              // =================================================

              if (detailsStatus != null)
                Text(detailsStatus!, style: TextStyle(color: Colors.grey.shade700))
              else ...[
              const Text(
                'الكميات المخططة من مدير التكلفة والإنتاج',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
                textDirection: TextDirection.rtl,
              ),

              const SizedBox(height: 10),

              Row(
                children: [
                  Expanded(
                    child: _Info(
                      title: 'ساعات العمل',
                      value: defaultWorkingHours == null
                          ? 'غير محدد'
                          : '${formatNumber(defaultWorkingHours)} ساعة',
                      icon: Icons.access_time,
                    ),
                  ),
                  Expanded(
                    child: _Info(
                      title: 'الديزل',
                      value: defaultDiesel == null
                          ? 'غير محدد'
                          : '${formatNumber(defaultDiesel)} لتر',
                      icon: Icons.local_gas_station,
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 15),

              _Info(
                title: 'الزيت',
                value: defaultOil == null
                    ? 'غير محدد'
                    : '${formatNumber(defaultOil)} لتر',
                icon: Icons.oil_barrel,
              ),

              ],
              const SizedBox(height: 18),

              // =================================================
              // زر التفاصيل
              // =================================================

              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton.icon(
                  onPressed: onTap,
                  icon: const Icon(Icons.visibility),
                  label: Text(
                    supervisorMode
                        ? 'عرض البند وتسجيل الكميات'
                        : 'عرض البند والتفاصيل',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// =============================================================
// معلومات
// =============================================================

class _Info extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;

  const _Info({
    required this.title,
    required this.value,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          icon,
          size: 20,
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.grey.shade600,
                ),
                textDirection: TextDirection.rtl,
              ),
              const SizedBox(height: 3),
              Text(
                value,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                ),
                textDirection: TextDirection.rtl,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// =============================================================
// أيقونات واجهة مشرف المشروع:
//   1) الكميات والتكاليف (عرض البنود المسندة أدناه)
//   2) الإشكاليات
//   3) طلب احتياج (يرحل إلى المشتريات ثم يعود للموافقة)
//   4) الرد على طلبات الاحتياج
//   5) التقارير اليومية
// =============================================================

class _SupervisorMenuBar extends StatelessWidget {
  const _SupervisorMenuBar({required this.projectIds});

  final List<String> projectIds;

  @override
  Widget build(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 680;
          final tileWidth = isWide
              ? (constraints.maxWidth - 40) / 6
              : (constraints.maxWidth - 8) / 2;

          return Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              SizedBox(
                width: tileWidth,
                child: _menuTile(
                  context,
                  title: 'الكميات والتكاليف',
                  subtitle: 'البنود المسندة',
                  icon: Icons.calculate_outlined,
                  color: AppColors.supervisor,
                  active: true,
                  onTap: () {},
                ),
              ),
              SizedBox(
                width: tileWidth,
                child: _menuTile(
                  context,
                  title: 'الإشكاليات',
                  subtitle: 'رفع ومتابعة الإشكاليات',
                  icon: Icons.report_problem_outlined,
                  color: AppColors.danger,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => IssuesPage(projectIds: projectIds),
                    ),
                  ),
                ),
              ),
              SizedBox(
                width: tileWidth,
                child: _menuTile(
                  context,
                  title: 'صور المشروع',
                  subtitle: 'إضافة صور الموقع اليوم',
                  icon: Icons.add_photo_alternate_outlined,
                  color: AppColors.engineer,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ProjectSitePhotosPage(
                        projectIds: projectIds,
                        canUpload: true,
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(
                width: tileWidth,
                child: StreamBuilder<
                    List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
                  stream: ProjectAccess.recordsForProjectIds(
                    FirebaseFirestore.instance.collection('item_approvals'),
                    projectIds,
                  ),
                  builder: (context, snap) {
                    // الشارة = تجاوزات هذا المشرف في مشاريعه المسندة.
                    final overrunCount =
                        (snap.data ??
                                <QueryDocumentSnapshot<Map<String, dynamic>>>[])
                            .where((doc) {
                      final d = doc.data();
                      final projectId =
                          (d['projectId'] ?? '').toString().trim();
                      return projectIds.map((id) => id.trim()).contains(projectId) &&
                          (d['requestedBy'] ?? '').toString().trim() == uid &&
                          (d['kind'] ?? '').toString().trim() ==
                              'cost_overrun' &&
                          (d['status'] ?? '').toString().trim() == 'pending';
                    }).length;

                    return _menuTile(
                      context,
                      title: 'طلب احتياج',
                      subtitle: overrunCount > 0
                          ? '$overrunCount تجاوز يُوقف الحفظ'
                          : 'أنشئ طلبًا للمشتريات',
                      icon: Icons.assignment_outlined,
                      color: AppColors.centralPurchasing,
                      badgeCount: overrunCount,
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => SupervisorNeedRequestPage(
                            projectIds: projectIds,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              SizedBox(
                width: tileWidth,
                child: StreamBuilder<
                    List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
                  stream: ProjectAccess.recordsForProjectIds(
                    FirebaseFirestore.instance.collection('need_requests'),
                    projectIds,
                  ),
                  builder: (context, snap) {
                    final quotedCount =
                        (snap.data ??
                                <QueryDocumentSnapshot<Map<String, dynamic>>>[])
                            .where((doc) {
                      final d = doc.data();
                      final String pid =
                          (d['projectId'] ?? '').toString().trim();
                      return (d['status'] ?? '').toString().trim() ==
                              'quoted_to_supervisor' &&
                          (d['createdBy'] ?? '').toString().trim() == uid &&
                          projectIds.map((id) => id.trim()).contains(pid);
                    }).length;

                    return _menuTile(
                      context,
                      title: 'الرد على طلبات الاحتياج',
                      subtitle: quotedCount > 0
                          ? '$quotedCount بانتظار تأكيدك'
                          : 'عروض الأسعار والعينات',
                      icon: Icons.assignment_return_outlined,
                      color: AppColors.centralPurchasing,
                      badgeCount: quotedCount,
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => SupervisorNeedResponsesPage(
                            projectIds: projectIds,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              SizedBox(
                width: tileWidth,
                child: _menuTile(
                  context,
                  title: 'التقرير اليومي',
                  subtitle: 'غلاف + كميات + عمالة + صور',
                  icon: Icons.assessment_outlined,
                  color: AppColors.info,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => DailyReportLauncherPage(
                        projectIds: projectIds,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _menuTile(
    BuildContext context, {
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
    bool active = false,
    int badgeCount = 0,
  }) {
    return InkWell(
      onTap: AppTapFeedback.withTap(onTap),
      enableFeedback: false,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        constraints: const BoxConstraints(minHeight: 82),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: active ? color.withValues(alpha: 0.09) : AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: active ? color.withValues(alpha: 0.65) : AppColors.border,
            width: active ? 1.4 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.grey.shade600,
                    ),
                  ),
                ],
              ),
            ),
            if (badgeCount > 0)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$badgeCount',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            const SizedBox(width: 6),
            Icon(
              Icons.chevron_left_rounded,
              size: 19,
              color: active ? color : AppColors.textLight,
            ),
          ],
        ),
      ),
    );
  }
}