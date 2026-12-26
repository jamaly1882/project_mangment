import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/widgets/app_widgets.dart';
import '../project_manager/items_page.dart';

/// صفحة قراءة فقط لمدير الوحدة التنفيذية.
///
/// مستقلة عن صفحة إدارة المشاريع: لا تحتوي على نموذج إنشاء أو تعديل أو حذف
/// مشاريع، ولا على استيراد بنود. اختيار مشروع يفتح بنوده عبر ItemsPage
/// بوضع readOnly.
class ExecutiveProjectsPage extends StatefulWidget {
  const ExecutiveProjectsPage({super.key});

  @override
  State<ExecutiveProjectsPage> createState() =>
      _ExecutiveProjectsPageState();
}

class _ExecutiveProjectsPageState extends State<ExecutiveProjectsPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  late Stream<QuerySnapshot<Map<String, dynamic>>> _projectsStream;

  @override
  void initState() {
    super.initState();
    _projectsStream = _firestore.collection('projects').snapshots();
  }

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: 'المشاريع',
      showBackButton: true,
      child: AppPage(
        maxWidth: 980,
        scrollable: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const AppPageHeader(
              title: 'المشاريع',
              subtitle: 'اختر مشروعًا لعرض بنوده للقراءة فقط',
              icon: Icons.folder_copy_outlined,
            ),
            AppSpacing.verticalLg,
            Expanded(child: _buildProjects()),
          ],
        ),
      ),
    );
  }

  Widget _buildProjects() {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _projectsStream,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const AppLoading(message: 'جاري تحميل المشاريع...');
        }

        if (snapshot.hasError) {
          return const AppError(
            message: 'تعذر تحميل المشاريع. تحقق من الاتصال والصلاحيات.',
          );
        }

        final documents = snapshot.data?.docs ??
            <QueryDocumentSnapshot<Map<String, dynamic>>>[];
        if (documents.isEmpty) {
          return const AppEmpty(
            icon: Icons.business_outlined,
            title: 'لا توجد مشاريع',
            message: 'لا توجد مشاريع مسجلة لعرضها.',
          );
        }

        final sortedDocuments =
            List<QueryDocumentSnapshot<Map<String, dynamic>>>.from(documents)
              ..sort(_compareProjects);

        return ListView.separated(
          padding: const EdgeInsets.only(bottom: 20),
          itemCount: sortedDocuments.length,
          separatorBuilder: (context, index) => AppSpacing.verticalSm,
          itemBuilder: (context, index) => _buildProjectCard(
            sortedDocuments[index],
          ),
        );
      },
    );
  }

  Widget _buildProjectCard(
    QueryDocumentSnapshot<Map<String, dynamic>> project,
  ) {
    final data = project.data();
    final name = (data['name'] ?? data['projectName'] ?? '')
        .toString()
        .trim();
    final code = (data['code'] ?? '').toString().trim();
    final governorate =
        (data['governorateName'] ?? '').toString().trim();
    final subtitle = code.isEmpty
        ? (governorate.isEmpty ? 'مشروع بدون رقم' : governorate)
        : 'رقم: $code${governorate.isEmpty ? '' : ' — $governorate'}';

    return AppCard(
      padding: const EdgeInsets.all(16),
      onTap: () => _openProject(project),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.business_outlined,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  name.isEmpty ? 'مشروع بدون اسم' : name,
                  style: AppTextStyles.cardTitle,
                ),
                const SizedBox(height: 6),
                Text(subtitle, style: AppTextStyles.bodySecondary),
                const SizedBox(height: 6),
                Text(
                  '${_itemCount(data['boqItemsCount'])} بند — '
                  'اضغط لعرض البنود',
                  style: AppTextStyles.small.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const Icon(
            Icons.chevron_left_rounded,
            color: AppColors.textSecondary,
          ),
        ],
      ),
    );
  }

  void _openProject(QueryDocumentSnapshot<Map<String, dynamic>> project) {
    final data = project.data();
    final name = (data['name'] ?? data['projectName'] ?? '')
        .toString()
        .trim();

    Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ItemsPage(
          projectId: project.id,
          projectName: name.isEmpty ? 'مشروع بدون اسم' : name,
          readOnly: true,
        ),
      ),
    );
  }

  static int _compareProjects(
    QueryDocumentSnapshot<Map<String, dynamic>> a,
    QueryDocumentSnapshot<Map<String, dynamic>> b,
  ) {
    final aName = (a.data()['name'] ?? a.data()['projectName'] ?? '')
        .toString();
    final bName = (b.data()['name'] ?? b.data()['projectName'] ?? '')
        .toString();
    final byName = aName.compareTo(bName);
    return byName != 0 ? byName : a.id.compareTo(b.id);
  }

  static int _itemCount(dynamic value) {
    final count = value is num
        ? value.toInt()
        : int.tryParse(value?.toString() ?? '') ?? 0;
    return count < 0 ? 0 : count;
  }
}
