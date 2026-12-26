import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../utils/costs.dart';
import 'excel_boq_parser.dart';
import 'project_boq_import.dart';

// =============================================================
// استيراد أسعار جدول الكميات من Excel إلى بنود مشروع واحد
// =============================================================
// هذا المسار مخصص لمدير التكلفة والإنتاج بعد اختيار المشروع.
// لا ينشئ بنودًا ولا يحذفها ولا يغيّر الكميات أو مدة العقد أو قيمة العقد.
// الصفوف تُطابق أولًا باسم البند، ثم بالكود عندما يكون عمود الكود موجودًا.

class ProjectCostExcelItem {
  const ProjectCostExcelItem({
    required this.id,
    required this.data,
  });

  final String id;
  final Map<String, dynamic> data;

  String get code => (data['code'] ?? data['serialNumber'] ?? '')
      .toString()
      .trim();

  String get name => (data['name'] ??
          data['itemDefinitionName'] ??
          data['typeName'] ??
          '')
      .toString()
      .trim();
}

/// نتيجة مطابقة صف من Excel لبند موجود في المشروع.
class ProjectCostExcelMatch {
  const ProjectCostExcelMatch({
    required this.row,
    this.item,
    this.error,
  });

  final BoqExcelItem row;
  final ProjectCostExcelItem? item;

  /// سبب عدم إمكانية الحفظ؛ null يعني أن الصف جاهز للحفظ.
  final String? error;

  bool get canImport => item != null && error == null;
}

class ProjectCostExcelImportResult {
  const ProjectCostExcelImportResult({
    required this.updatedItems,
    required this.totalProjectItems,
    required this.unmatched,
    required this.summarySynced,
  });

  final int updatedItems;
  final int totalProjectItems;

  /// صفوف لم تُحفظ مع سبب عدم حفظها.
  final List<String> unmatched;

  /// هل نجحت مزامنة ملخص جدول الكميات دون تغيير قيمة العقد؟
  final bool summarySynced;
}

class ProjectCostExcelImportService {
  ProjectCostExcelImportService._();

  static FirebaseFirestore get _firestore => FirebaseFirestore.instance;
  static FirebaseAuth get _auth => FirebaseAuth.instance;

  // حد Firestore الآمن للعمليات في الدفعة الواحدة.
  static const int _maxOperationsPerBatch = 400;

  /// يقرأ بنود المشروع المحدد فقط؛ لا يستعلم عن أي مشروع آخر.
  static Future<List<ProjectCostExcelItem>> loadProjectItems(
    String projectId,
  ) async {
    final snapshot = await _firestore
        .collection('items')
        .where('projectId', isEqualTo: projectId)
        .get();

    return snapshot.docs
        .map(
          (doc) => ProjectCostExcelItem(
            id: doc.id,
            data: doc.data(),
          ),
        )
        .toList();
  }

  /// يطابق صفوف Excel ببنود المشروع فقط، ويترك الصف غير المطابق أو الغامض
  /// بلا حفظ حتى يراجعه المستخدم في المعاينة.
  static List<ProjectCostExcelMatch> matchRows(
    List<BoqExcelItem> rows,
    List<ProjectCostExcelItem> items, {
    bool hasCodeColumn = false,
  }) {
    final Map<String, List<ProjectCostExcelItem>> nameIndex =
        <String, List<ProjectCostExcelItem>>{};
    final Map<String, List<ProjectCostExcelItem>> codeIndex =
        <String, List<ProjectCostExcelItem>>{};

    for (final item in items) {
      _addToIndex(nameIndex, _nameKey(item.name), item);
      _addToIndex(codeIndex, _codeKey(item.code), item);
    }

    final List<ProjectCostExcelMatch> result =
        <ProjectCostExcelMatch>[];
    final Set<String> usedItemIds = <String>{};

    for (final row in rows) {
      final List<ProjectCostExcelItem> nameCandidates =
          nameIndex[_nameKey(row.itemName)] ??
              const <ProjectCostExcelItem>[];
      final List<ProjectCostExcelItem> codeCandidates = hasCodeColumn
          ? (codeIndex[_codeKey(row.code)] ??
              const <ProjectCostExcelItem>[])
          : const <ProjectCostExcelItem>[];

      final bool exactName = nameCandidates.length == 1;
      final bool exactCode = codeCandidates.length == 1;

      ProjectCostExcelItem? selected;
      String? error;

      if (exactName && exactCode &&
          nameCandidates.single.id != codeCandidates.single.id) {
        error = 'اسم البند وكوده يطابقان بندين مختلفين؛ راجع الصف.';
      } else if (exactCode) {
        // الكود الصريح يفضّ الاشتباك إذا تكرر الاسم في المشروع.
        selected = codeCandidates.single;
      } else if (exactName) {
        selected = nameCandidates.single;
      } else if (nameCandidates.length > 1) {
        error = 'اسم البند يطابق أكثر من بند في المشروع.';
      } else if (hasCodeColumn && codeCandidates.length > 1) {
        error = 'كود البند مكرر في بنود المشروع.';
      } else if (nameCandidates.isEmpty && codeCandidates.isEmpty &&
          (!hasCodeColumn || _codeKey(row.code).isEmpty)) {
        // تطابق تقريبي محدود الطول لتفادي اختلاف التشكيل أو علامات الوصف.
        // لا نستخدم الاسم التقريبي إذا كان كود Excel صريحًا وغير موجود.
        final fuzzy = _fuzzyNameCandidates(row.itemName, items);
        if (fuzzy.length == 1) {
          selected = fuzzy.single;
        } else if (fuzzy.length > 1) {
          error = 'اسم البند يطابق أكثر من بند؛ راجع الصف.';
        }
      }

      if (selected == null && error == null) {
        error = 'لم يُعثر على هذا البند داخل المشروع المختار.';
      }

      if (selected != null) {
        if (usedItemIds.contains(selected.id)) {
          error = 'يوجد أكثر من صف لنفس البند؛ حُذف التكرار من الحفظ.';
        } else {
          usedItemIds.add(selected.id);
        }
      }

      if (selected != null && error == null && !_hasPrice(row)) {
        error = 'الصف لا يحتوي على سعر وحدة أو إجمالي صالح.';
      }

      result.add(
        ProjectCostExcelMatch(
          row: row,
          item: selected,
          error: error,
        ),
      );
    }

    return result;
  }

  /// يحفظ الصفوف المطابقة فقط في بنود المشروع المحدد.
  ///
  /// لا يقرأ ولا يكتب أي بند لـ projectId آخر، ولا يمرر استيراد BOQ
  /// التدميري من `ProjectBoqImportService.importItemsToProject`.
  static Future<ProjectCostExcelImportResult> importMatches({
    required String projectId,
    required List<ProjectCostExcelMatch> matches,
    required String fileName,
  }) async {
    if (projectId.trim().isEmpty) {
      throw Exception('معرّف المشروع غير صالح.');
    }

    final User? user = _auth.currentUser;
    if (user == null) {
      throw Exception('انتهت جلسة تسجيل الدخول.');
    }

    // إعادة القراءة عند الحفظ تمنع تحديث بند خرج من نطاق المشروع أو حُذف.
    final snapshot = await _firestore
        .collection('items')
        .where('projectId', isEqualTo: projectId)
        .get();
    if (snapshot.docs.isEmpty) {
      throw Exception('لا توجد بنود في المشروع المختار.');
    }

    final Map<String, QueryDocumentSnapshot<Map<String, dynamic>>> currentById =
        <String, QueryDocumentSnapshot<Map<String, dynamic>>>{
      for (final doc in snapshot.docs) doc.id: doc,
    };

    final List<_ExcelWrite> writes = <_ExcelWrite>[];
    final List<String> unmatched = <String>[];
    final Set<String> seenItemIds = <String>{};
    final Set<String> updatedItemIds = <String>{};
    final String sourceName = fileName.trim().isEmpty
        ? 'ملف Excel'
        : fileName.trim();

    for (final match in matches) {
      if (!match.canImport) {
        unmatched.add(
          '${match.row.itemName}: '
          '${match.error ?? 'لم يتم العثور على بند مطابق.'}',
        );
        continue;
      }

      final item = match.item!;
      final currentDoc = currentById[item.id];
      if (currentDoc == null ||
          (currentDoc.data()['projectId'] ?? '').toString() != projectId) {
        unmatched.add('${match.row.itemName}: البند لم يعد داخل المشروع.');
        continue;
      }
      if (!seenItemIds.add(item.id)) {
        unmatched.add('${match.row.itemName}: صف مكرر لنفس البند.');
        continue;
      }

      final current = currentDoc.data();
      final priceFields = _priceFields(match.row, current);
      if (priceFields == null) {
        unmatched.add(
          '${match.row.itemName}: تعذر حساب سعر الوحدة أو الإجمالي.',
        );
        continue;
      }

      updatedItemIds.add(item.id);
      final data = <String, dynamic>{
        ...priceFields,
        'costImportedFromExcel': true,
        'costImportedFileName': sourceName,
        'costImportedAt': FieldValue.serverTimestamp(),
        'costImportedBy': user.uid,
        'updatedAt': FieldValue.serverTimestamp(),
        'updatedBy': user.uid,
      };

      writes.add(_ExcelWrite(currentDoc.reference, data));
      // تبقي أسطر التفاصيل متسقة مع البند كما في بقية مسارات الأسعار.
      writes.add(
        _ExcelWrite(
          _firestore.collection('item_details').doc(item.id),
          data,
        ),
      );
    }

    if (writes.isEmpty) {
      throw Exception(
        'لا توجد صفوف مطابقة وصالحة للحفظ في المشروع المختار.',
      );
    }

    WriteBatch batch = _firestore.batch();
    int operations = 0;

    Future<void> flushBatch() async {
      if (operations == 0) return;
      await batch.commit();
      batch = _firestore.batch();
      operations = 0;
    }

    for (final write in writes) {
      if (operations >= _maxOperationsPerBatch) {
        await flushBatch();
      }
      batch.set(
        write.reference,
        write.data,
        SetOptions(merge: true),
      );
      operations++;
    }
    await flushBatch();

    // تحديث ملخص جدول الكميات فقط؛ قيمة العقد لا تُمس أبدًا.
    bool summarySynced = true;
    try {
      await ProjectBoqImportService.syncProjectBoqSummary(
        projectId,
        updateContractValue: false,
      );
    } catch (_) {
      summarySynced = false;
    }

    return ProjectCostExcelImportResult(
      updatedItems: updatedItemIds.length,
      totalProjectItems: snapshot.docs.length,
      unmatched: unmatched,
      summarySynced: summarySynced,
    );
  }

  /// يحسب الأسعار من الملف دون كتابة الكمية التعاقدية من Excel.
  static Map<String, dynamic>? _priceFields(
    BoqExcelItem row,
    Map<String, dynamic> currentItem,
  ) {
    final double existingQuantity =
        ProjectCosts.nonNegative(currentItem['contractQuantity']);
    final double excelQuantity = row.quantity;

    double price = row.unitPrice;
    double total = row.totalPrice;

    if (price <= 0 && total > 0) {
      final denominator = excelQuantity > 0 ? excelQuantity : existingQuantity;
      if (denominator > 0) {
        price = ExcelBoqParser.cleanNumber(total / denominator);
      }
    }

    if (total <= 0 && price > 0) {
      final denominator = existingQuantity > 0 ? existingQuantity : excelQuantity;
      if (denominator > 0) {
        total = ExcelBoqParser.cleanNumber(denominator * price);
      }
    }

    if (price <= 0 || total <= 0) return null;

    return <String, dynamic>{
      'unitPrice': price,
      'boqUnitPrice': price,
      'totalPrice': total,
      'boqTotal': total,
    };
  }

  static bool _hasPrice(BoqExcelItem row) =>
      row.unitPrice > 0 || row.totalPrice > 0;

  static void _addToIndex(
    Map<String, List<ProjectCostExcelItem>> index,
    String key,
    ProjectCostExcelItem item,
  ) {
    if (key.isEmpty) return;
    index.putIfAbsent(key, () => <ProjectCostExcelItem>[]).add(item);
  }

  static String _nameKey(String value) =>
      ExcelBoqParser.normalizeArabic(value);

  static String _codeKey(String value) {
    var key = ExcelBoqParser.normalizeArabic(value)
        .replaceAll(RegExp(r'\s+'), '');
    if (RegExp(r'^\d+$').hasMatch(key)) {
      while (key.length > 1 && key.startsWith('0')) {
        key = key.substring(1);
      }
    }
    return key;
  }

  static List<ProjectCostExcelItem> _fuzzyNameCandidates(
    String rowName,
    List<ProjectCostExcelItem> items,
  ) {
    final String key = _nameKey(rowName);
    if (key.length < 8) return const <ProjectCostExcelItem>[];

    return items.where((item) {
      final String other = _nameKey(item.name);
      if (other.length < 8) return false;
      return key.contains(other) || other.contains(key);
    }).toList();
  }
}

class _ExcelWrite {
  const _ExcelWrite(this.reference, this.data);

  final DocumentReference<Map<String, dynamic>> reference;
  final Map<String, dynamic> data;
}
