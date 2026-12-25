import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../core/services/project_access.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/costs.dart';
import '../../core/widgets/app_widgets.dart';

import '../project_manager/items_page.dart';

/// ============================================================
/// «بنود المشاريع ومدة العقد» — صلاحية مدير التكلفة والإنتاج
/// ============================================================
///
/// يختار مدير التكلفة والإنتاج المشروع ثم يختار البند من البنود المستوردة
/// (فتظهر الوحدة والكمية تلقائيًا للقراءة فقط) ويضيف فقط المدة الزمنية
/// للعقد.
class ProjectItemsPage extends StatefulWidget {
  /// المشاريع المرتبطة بالمدير، بعد تقاطعها مع نطاق الوصول الموثوق.
  final List<String> projectIds;
  final ProjectAccess access;

  const ProjectItemsPage({
    super.key,
    this.projectIds = const <String>[],
    required this.access,
  });

  @override
  State<ProjectItemsPage> createState() => _ProjectItemsPageState();
}

class _ProjectItemsPageState extends State<ProjectItemsPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final TextEditingController _searchController = TextEditingController();

  String _search = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _text(dynamic value, {String fallback = ''}) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? fallback : text;
  }

  bool _matches(Map<String, dynamic> data) {
    if (_search.isEmpty) return true;

    return _text(data['name']).toLowerCase().contains(_search) ||
        _text(data['code']).toLowerCase().contains(_search);
  }

  @override
  Widget build(BuildContext context) {
    final linkedOnly = widget.projectIds.isNotEmpty;

    return AppScaffold(
      title: 'بنود المشاريع',
      showBackButton: true,
      child: AppPage(
        scrollable: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AppPageHeader(
              title: 'بنود المشاريع ومدة العقد',
              subtitle:
                  'اختر المشروع ثم اختر البند لعرض الوحدة والكمية المستوردة '
                  'تلقائيًا وإضافة المدة الزمنية للعقد فقط.',
              icon: Icons.timelapse_outlined,
            ),
            AppSpacing.verticalMd,
            AppTextField(
              controller: _searchController,
              label: 'البحث',
              hint: 'اسم المشروع أو كوده',
              prefixIcon: Icons.search,
              onChanged: (value) {
                setState(() => _search = value.trim().toLowerCase());
              },
            ),
            AppSpacing.verticalMd,
            Expanded(
              child: StreamBuilder<
                  List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
                stream: widget.access.projectsStream(
                  _firestore.collection('projects'),
                ),
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return AppError(
                      message: 'تعذر تحميل المشاريع:\n${snapshot.error}',
                      onRetry: () => setState(() {}),
                    );
                  }

                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const AppLoading(message: 'جاري تحميل المشاريع...');
                  }

                  final docs = (snapshot.data ??
                          <QueryDocumentSnapshot<Map<String, dynamic>>>[])
                      .where(
                        (doc) => widget.projectIds.isNotEmpty
                            ? widget.projectIds.contains(doc.id)
                            : widget.access.unrestricted,
                      )
                      .where((doc) => _matches(doc.data()))
                      .toList();

                  if (docs.isEmpty) {
                    return const AppEmpty(
                      message: 'لا توجد مشاريع مطابقة.',
                      icon: Icons.business_outlined,
                    );
                  }

                  return ListView.separated(
                    itemCount: docs.length,
                    separatorBuilder: (_, __) => AppSpacing.verticalSm,
                    itemBuilder: (context, index) {
                      final doc = docs[index];
                      final data = doc.data();

                      final name = _text(data['name'], fallback: 'مشروع');
                      final code = _text(data['code']);
                      final active = data['status'] != 'inactive';
                      final int boqCount =
                          ProjectCosts.nonNegative(data['boqItemsCount']).round();

                      return AppCard(
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => ItemsPage(
                              projectId: doc.id,
                              projectName: name,
                              contractDurationOnly: true,
                            ),
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: AppColors.qualityCostManager
                                    .withValues(alpha: 0.10),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: const Icon(
                                Icons.timelapse_outlined,
                                color: AppColors.qualityCostManager,
                              ),
                            ),
                            AppSpacing.horizontalMd,
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    code.isEmpty ? name : '$name — $code',
                                    style: AppTextStyles.cardTitle,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  AppSpacing.verticalXs,
                                  Text(
                                    boqCount > 0
                                        ? '$boqCount بند مستورد — اضغط لاختيار البند وإضافة المدة الزمنية للعقد'
                                        : 'اضغط لاختيار البند وعرض الوحدة والكمية وإضافة المدة الزمنية للعقد',
                                    style: AppTextStyles.bodySecondary,
                                  ),
                                ],
                              ),
                            ),
                            AppStatusBadge(
                              text: active ? 'نشط' : 'موقوف',
                              color: active
                                  ? AppColors.success
                                  : AppColors.textSecondary,
                            ),
                            const Icon(
                              Icons.chevron_left,
                              color: AppColors.textSecondary,
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
