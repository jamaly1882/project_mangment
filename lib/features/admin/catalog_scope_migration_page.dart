import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../core/services/governorate_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/widgets/app_widgets.dart';

/// ينسب الكتالوجات القديمة غير المقيّدة إلى محافظة صنعاء.
/// يعمل من حساب المشرف العام فقط، ولا يمس سجلات المشاريع أو تكاليفها.
class CatalogScopeMigrationPage extends StatefulWidget {
  const CatalogScopeMigrationPage({super.key});

  @override
  State<CatalogScopeMigrationPage> createState() =>
      _CatalogScopeMigrationPageState();
}

class _CatalogScopeMigrationPageState extends State<CatalogScopeMigrationPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  GovernorateScope _scope = GovernorateScope.unresolved;
  String? _sanaaId;
  String? _error;
  int _unscopedItems = 0;
  int _unscopedMaterials = 0;
  int _alreadyScopedItems = 0;
  int _alreadyScopedMaterials = 0;
  bool _loading = true;
  bool _running = false;

  @override
  void initState() {
    super.initState();
    _loadPreview();
  }

  Future<void> _loadPreview() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final scope = await GovernorateScope.current();
      if (!scope.isValid || !scope.canSeeAll) {
        throw StateError('هذه التهيئة متاحة للمشرف العام فقط.');
      }

      final governorates = await _firestore.collection('governorates').get();
      final sanaaDocs = governorates.docs.where((doc) {
        final data = doc.data();
        return data['active'] != false &&
            GovernorateNames.isSanaa((data['name'] ?? '').toString());
      }).toList(growable: false);

      if (sanaaDocs.length != 1) {
        throw StateError(
          sanaaDocs.isEmpty
              ? 'لم أجد وثيقة محافظة باسم صنعاء. أنشئها أو صحح اسمها أولًا.'
              : 'وجدت أكثر من وثيقة لمحافظة صنعاء؛ وحّد السجلات قبل التهيئة.',
        );
      }

      final sanaaId = sanaaDocs.single.id;
      final itemDocs = await _firestore.collection('item_definitions').get();
      final materialDocs = await _firestore.collection('materials').get();

      int countUnscoped(
        Iterable<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
      ) => docs.where((doc) {
        return (doc.data()['governorateId'] ?? '').toString().trim().isEmpty;
      }).length;

      if (!mounted) return;
      setState(() {
        _scope = scope;
        _sanaaId = sanaaId;
        _unscopedItems = countUnscoped(itemDocs.docs);
        _unscopedMaterials = countUnscoped(materialDocs.docs);
        _alreadyScopedItems = itemDocs.docs.length - _unscopedItems;
        _alreadyScopedMaterials = materialDocs.docs.length - _unscopedMaterials;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Bad state: ', '');
        _loading = false;
      });
    }
  }

  Future<int> _assignUnscopedCatalog(
    String collectionName,
    String governorateId,
    String governorateName,
  ) async {
    final snapshot = await _firestore.collection(collectionName).get();
    var batch = _firestore.batch();
    var batchSize = 0;
    var assigned = 0;

    for (final doc in snapshot.docs) {
      final existingId = (doc.data()['governorateId'] ?? '').toString().trim();
      if (existingId.isNotEmpty) continue;

      batch.update(doc.reference, <String, dynamic>{
        'governorateId': governorateId,
        'governorateName': governorateName,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      batchSize++;
      assigned++;

      // Keep a safety margin below Firestore's 500-write batch limit.
      if (batchSize == 400) {
        await batch.commit();
        batch = _firestore.batch();
        batchSize = 0;
      }
    }

    if (batchSize > 0) await batch.commit();
    return assigned;
  }

  Future<void> _runMigration() async {
    if (_running || _sanaaId == null || !_scope.canSeeAll) return;

    final confirmed = await AppWidgets.showConfirmDialog(
      context: context,
      title: 'إسناد القوائم الحالية إلى صنعاء',
      message: 'سيُضاف معرّف محافظة صنعاء إلى تعريفات البنود والمواد '
          'التي لا تحمل محافظة حاليًا. أي سجل مرتبط بمحافظة بالفعل سيبقى '
          'كما هو. لن تتغير البنود أو التكاليف المحفوظة داخل المشاريع.',
      confirmText: 'إسناد إلى صنعاء',
    );
    if (!confirmed || !mounted) return;

    setState(() => _running = true);
    try {
      final governorate = await _firestore
          .collection('governorates')
          .doc(_sanaaId)
          .get();
      final governorateName =
          (governorate.data()?['name'] ?? GovernorateNames.sanaa).toString();

      final itemsAssigned = await _assignUnscopedCatalog(
        'item_definitions',
        _sanaaId!,
        governorateName,
      );
      final materialsAssigned = await _assignUnscopedCatalog(
        'materials',
        _sanaaId!,
        governorateName,
      );

      if (!mounted) return;
      setState(() => _running = false);
      AppWidgets.showSuccess(
        context,
        'اكتملت التهيئة: أُسند $itemsAssigned تعريف بند و'
        '$materialsAssigned مادة إلى صنعاء. السجلات الأخرى لم تتغير.',
      );
      await _loadPreview();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _running = false;
        _error = e.toString().replaceFirst('Bad state: ', '');
      });
      AppWidgets.showError(context, 'تعذرت تهيئة القوائم:\n$e');
    }
  }

  Widget _countCard(String title, int unscoped, int scoped, IconData icon) {
    return AppCard(
      child: Row(
        children: [
          Icon(icon, color: AppColors.primary),
          AppSpacing.horizontalMd,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppTextStyles.cardTitle),
                const SizedBox(height: 6),
                Text('غير مقيّد: $unscoped · مقيّد مسبقًا: $scoped'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const AppScaffold(
        title: 'تهيئة نطاق البنود والمواد',
        child: AppLoading(message: 'جاري التحقق من الصلاحية والقوائم...'),
      );
    }

    if (!_scope.isValid || !_scope.canSeeAll || _error != null) {
      return AppScaffold(
        title: 'تهيئة نطاق البنود والمواد',
        child: AppError(
          message: _error ?? 'هذه التهيئة متاحة للمشرف العام فقط.',
          onRetry: _loadPreview,
        ),
      );
    }

    return AppScaffold(
      title: 'تهيئة نطاق البنود والمواد',
      showBackButton: true,
      actions: [
        IconButton(
          tooltip: 'تحديث المعاينة',
          onPressed: _running ? null : _loadPreview,
          icon: const Icon(Icons.refresh),
        ),
      ],
      child: AppPage(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AppPageHeader(
              title: 'فصل كتالوجات المحافظات',
              subtitle: 'تُسند القوائم القديمة غير المقيّدة إلى صنعاء، '
                  'وتبدأ أمانة العاصمة بكتالوج مستقل عند إضافة بنودها وموادها.',
            ),
            AppSpacing.verticalMd,
            _countCard(
              'تعريفات البنود',
              _unscopedItems,
              _alreadyScopedItems,
              Icons.category_outlined,
            ),
            AppSpacing.verticalSm,
            _countCard(
              'المواد',
              _unscopedMaterials,
              _alreadyScopedMaterials,
              Icons.inventory_2_outlined,
            ),
            AppSpacing.verticalMd,
            AppCard(
              color: AppColors.warning.withValues(alpha: 0.08),
              child: const Text(
                'شغّل الإسناد مرة واحدة قبل استخدام صفحات الكتالوجات بعد نشر '
                'قواعد Firestore الجديدة. تُحفظ تكاليف المشاريع الحالية داخل '
                'مشاريعها ولا تُنقل أو تُعاد تسعيرها.',
                style: AppTextStyles.bodySecondary,
              ),
            ),
            AppSpacing.verticalMd,
            ElevatedButton.icon(
              onPressed: _running ||
                      (_unscopedItems == 0 && _unscopedMaterials == 0)
                  ? null
                  : _runMigration,
              icon: _running
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.playlist_add_check_circle_outlined),
              label: Text(_running ? 'جارٍ الإسناد...' : 'إسناد القوائم إلى صنعاء'),
            ),
          ],
        ),
      ),
    );
  }
}
