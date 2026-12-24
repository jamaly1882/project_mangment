import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../utils/costs.dart';
import 'excel_boq_parser.dart';
import 'project_team.dart';

// ============================================================
// خدمة استيراد بنود المشروع من ملف إكسل (BOQ Import Service)
// ============================================================
//
// يتولى مدير إدارة المشاريع استيراد ملف إكسل لكل مشروع، فتُحفظ البنود
// في مجموعة `items` (المعتمدة في كامل النظام) وتُحدَّث ملخصات جدول
// الكميات في وثيقة المشروع `projects/{projectId}`.
//
// بعد الاستيراد تظهر البنود فورًا لمدير التكلفة والإنتاج ليختار البند
// (فتظهر الوحدة والكمية تلقائيًا للقراءة فقط) ويضيف فقط المدة الزمنية
// للعقد.
// ============================================================

enum BoqImportMode {
  /// استبدال البنود السابقة لهذا المشروع بالبنود المستوردة الجديدة.
  replaceExisting,

  /// إضافة البنود المستوردة الجديدة إلى البنود الموجودة في المشروع.
  append,
}

class BoqImportResult {
  const BoqImportResult({
    required this.importedCount,
    required this.deletedCount,
    required this.boqTotal,
    required this.supervisionAllowance,
    required this.grandTotal,
    required this.updatedContractValue,
  });

  final int importedCount;
  final int deletedCount;
  final double boqTotal;
  final double supervisionAllowance;
  final double grandTotal;
  final bool updatedContractValue;
}

class ProjectBoqImportService {
  ProjectBoqImportService._();

  static FirebaseFirestore get _firestore => FirebaseFirestore.instance;
  static FirebaseAuth get _auth => FirebaseAuth.instance;

  // حد Firestore الآمن هو 500 عملية لكل دفعة، نلتزم بـ 400 للأمان.
  static const int _maxOpsPerBatch = 400;

  /// استيراد قائمة بنود جدول الكميات إلى مشروع محدد.
  static Future<BoqImportResult> importItemsToProject({
    required String projectId,
    required String projectName,
    required List<BoqExcelItem> items,
    BoqImportMode mode = BoqImportMode.replaceExisting,
    String boqFileName = '',
    double supervisionAllowance = 0,
    double grandTotal = 0,
    bool updateContractValue = true,
  }) async {
    if (projectId.trim().isEmpty) {
      throw Exception('معرّف المشروع غير صالح.');
    }
    final List<BoqExcelItem> validItems = items
        .where((BoqExcelItem item) => item.itemName.trim().isNotEmpty)
        .toList();
    if (validItems.isEmpty) {
      throw Exception('لا توجد بنود صالحة للاستيراد (تأكد من وجود اسم لكل بند).');
    }

    final User? currentUser = _auth.currentUser;
    if (currentUser == null) {
      throw Exception('المستخدم غير مسجل الدخول.');
    }

    final DocumentReference<Map<String, dynamic>> projectRef =
        _firestore.collection('projects').doc(projectId);
    final DocumentSnapshot<Map<String, dynamic>> projectSnap =
        await projectRef.get();
    final Map<String, dynamic> projectData =
        projectSnap.data() ?? <String, dynamic>{};

    final String resolvedProjectName = projectName.trim().isNotEmpty
        ? projectName.trim()
        : (projectData['name'] ?? projectData['projectName'] ?? 'مشروع')
            .toString()
            .trim();
    final String governorateId =
        (projectData['governorateId'] ?? '').toString().trim();

    // قراءة مهندس ومشرف المشروع المرتبطين (إن وُجدا) لربطهما تلقائيًا بالبنود.
    ProjectMember? linkedEngineer;
    ProjectMember? linkedSupervisor;
    try {
      linkedEngineer = await ProjectTeam.singleEngineer(projectId);
    } catch (_) {}
    try {
      linkedSupervisor = await ProjectTeam.singleSupervisor(projectId);
    } catch (_) {}

    final CollectionReference<Map<String, dynamic>> itemsCol =
        _firestore.collection('items');

    // في وضع الاستبدال: نحذف البنود السابقة التي ليس عليها تنفيذ فعلي مسجل،
    // أو نحذف كل البنود المستوردة من إكسل في هذا المشروع.
    final List<DocumentReference<Map<String, dynamic>>> refsToDelete =
        <DocumentReference<Map<String, dynamic>>>[];
    double preservedItemsTotal = 0;
    int preservedItemsCount = 0;
    final Map<String, int> previousDurationByName = <String, int>{};

    if (mode == BoqImportMode.replaceExisting) {
      final QuerySnapshot<Map<String, dynamic>> existingSnap =
          await itemsCol.where('projectId', isEqualTo: projectId).get();
      for (final QueryDocumentSnapshot<Map<String, dynamic>> doc
          in existingSnap.docs) {
        final Map<String, dynamic> data = doc.data();
        final String normName = ExcelBoqParser.normalizeArabic(
          (data['name'] ?? data['itemDefinitionName'] ?? data['typeName'] ?? '')
              .toString(),
        );
        final int prevDays =
            ProjectCosts.nonNegative(data['durationDays']).round();
        if (normName.isNotEmpty && prevDays > 0) {
          previousDurationByName[normName] = prevDays;
        }

        final double executed =
            ProjectCosts.nonNegative(data['executedQuantity']);
        final bool hasActualCost = ProjectCosts.actualTotalOf(data) > 0;

        // نحمي أي بند بدأ تنفيذه فعليًا أو سُجلت له تكاليف فعلية حتى لا تضيع بياناته.
        if (executed > 0 || hasActualCost) {
          preservedItemsTotal += _itemBoqTotal(data);
          preservedItemsCount++;
          continue;
        }
        refsToDelete.add(doc.reference);
      }
    } else {
      // في وضع الدمع/الإضافة: نحسب عدد وإجمالي البنود الموجودة سابقًا.
      final QuerySnapshot<Map<String, dynamic>> existingSnap =
          await itemsCol.where('projectId', isEqualTo: projectId).get();
      for (final QueryDocumentSnapshot<Map<String, dynamic>> doc
          in existingSnap.docs) {
        preservedItemsTotal += _itemBoqTotal(doc.data());
        preservedItemsCount++;
      }
    }

    // ترقيم البنود المضافة في وضع الدمع بعد آخر رقم موجود.
    int startSerial = 1;
    if (mode == BoqImportMode.append) {
      final QuerySnapshot<Map<String, dynamic>> existingSnap =
          await itemsCol.where('projectId', isEqualTo: projectId).get();
      for (final QueryDocumentSnapshot<Map<String, dynamic>> doc
          in existingSnap.docs) {
        final int? s = _parseSerial(doc.data());
        if (s != null && s >= startSerial) {
          startSerial = s + 1;
        }
      }
    }

    WriteBatch currentBatch = _firestore.batch();
    int opsInBatch = 0;
    int deletedCount = 0;

    Future<void> flushBatch() async {
      if (opsInBatch == 0) return;
      await currentBatch.commit();
      currentBatch = _firestore.batch();
      opsInBatch = 0;
    }

    // تنفيذ الحذف في دفعات آمنة.
    for (final DocumentReference<Map<String, dynamic>> ref in refsToDelete) {
      if (opsInBatch >= _maxOpsPerBatch) {
        await flushBatch();
      }
      currentBatch.delete(ref);
      opsInBatch++;
      deletedCount++;
    }

    double importedItemsTotal = 0;
    for (int i = 0; i < validItems.length; i++) {
      final BoqExcelItem item = validItems[i];
      final DocumentReference<Map<String, dynamic>> newDoc = itemsCol.doc();
      final int serial = mode == BoqImportMode.append
          ? (item.serialNumber > 0 ? item.serialNumber : startSerial + i)
          : (item.serialNumber > 0 ? item.serialNumber : i + 1);
      final String code = item.code.trim().isNotEmpty
          ? item.code.trim()
          : '$serial';

      final Map<String, dynamic> fields = item
          .copyWith(serialNumber: serial, code: code)
          .toFirestoreFields(
            projectId: projectId,
            projectName: resolvedProjectName,
            governorateId: governorateId,
            boqFileName: boqFileName,
          );

      if (linkedEngineer != null) {
        fields['engineerId'] = linkedEngineer.id;
        fields['engineerName'] = linkedEngineer.displayName;
      }
      if (linkedSupervisor != null) {
        fields['supervisorId'] = linkedSupervisor.id;
        fields['supervisorName'] = linkedSupervisor.displayName;
        fields['supervisorLinkedToProject'] = true;
      }

      final String normItemName = ExcelBoqParser.normalizeArabic(item.itemName);
      final int? preservedDuration = previousDurationByName[normItemName];
      if (preservedDuration != null && preservedDuration > 0) {
        fields['durationDays'] = preservedDuration;
        fields['contractDurationAdded'] = true;
      }

      fields['boqImportedAt'] = FieldValue.serverTimestamp();
      fields['boqImportedBy'] = currentUser.uid;
      fields['createdAt'] = FieldValue.serverTimestamp();
      fields['createdBy'] = currentUser.uid;
      fields['updatedAt'] = FieldValue.serverTimestamp();
      fields['updatedBy'] = currentUser.uid;

      currentBatch.set(newDoc, fields);
      opsInBatch++;
      importedItemsTotal += item.totalPrice;

      if (opsInBatch >= _maxOpsPerBatch) {
        await flushBatch();
      }
    }

    final double totalBoqAmount = ExcelBoqParser.cleanNumber(
      importedItemsTotal + preservedItemsTotal,
    );
    final double effectiveSupervision =
        ExcelBoqParser.cleanNumber(supervisionAllowance);
    final double effectiveGrandTotal = ExcelBoqParser.cleanNumber(
      grandTotal > 0
          ? (grandTotal + preservedItemsTotal)
          : (totalBoqAmount + effectiveSupervision),
    );

    final double existingContractValue =
        ProjectCosts.nonNegative(projectData['contractValue']);
    final bool shouldWriteContractValue = updateContractValue &&
        effectiveGrandTotal > 0 &&
        (existingContractValue <= 0 || mode == BoqImportMode.replaceExisting);

    final int finalItemsCount = validItems.length + preservedItemsCount;

    final Map<String, dynamic> projectUpdates = <String, dynamic>{
      'boqItemsCount': finalItemsCount,
      'boqTotal': totalBoqAmount,
      'boqSupervisionAllowance': effectiveSupervision,
      'boqGrandTotal': effectiveGrandTotal,
      if (boqFileName.trim().isNotEmpty) 'boqFileName': boqFileName.trim(),
      'boqImportedAt': FieldValue.serverTimestamp(),
      'boqImportedBy': currentUser.uid,
      'updatedAt': FieldValue.serverTimestamp(),
      'updatedBy': currentUser.uid,
      if (shouldWriteContractValue) 'contractValue': effectiveGrandTotal,
    };

    if (opsInBatch >= _maxOpsPerBatch) {
      await flushBatch();
    }
    currentBatch.set(projectRef, projectUpdates, SetOptions(merge: true));
    opsInBatch++;

    await flushBatch();

    return BoqImportResult(
      importedCount: validItems.length,
      deletedCount: deletedCount,
      boqTotal: totalBoqAmount,
      supervisionAllowance: effectiveSupervision,
      grandTotal: effectiveGrandTotal,
      updatedContractValue: shouldWriteContractValue,
    );
  }

  /// إعادة حساب إجماليات جدول الكميات في وثيقة المشروع بعد تعديل أو حذف بند.
  static Future<void> syncProjectBoqSummary(String projectId) async {
    if (projectId.trim().isEmpty) return;

    final DocumentReference<Map<String, dynamic>> projectRef =
        _firestore.collection('projects').doc(projectId);
    final DocumentSnapshot<Map<String, dynamic>> projectSnap =
        await projectRef.get();
    final Map<String, dynamic> projectData =
        projectSnap.data() ?? <String, dynamic>{};

    final QuerySnapshot<Map<String, dynamic>> snap = await _firestore
        .collection('items')
        .where('projectId', isEqualTo: projectId)
        .get();

    double total = 0;
    int count = 0;
    for (final QueryDocumentSnapshot<Map<String, dynamic>> doc in snap.docs) {
      count++;
      total += _itemBoqTotal(doc.data());
    }

    total = ExcelBoqParser.cleanNumber(total);
    final double supervision =
        ProjectCosts.nonNegative(projectData['boqSupervisionAllowance']);
    final double grandTotal = ExcelBoqParser.cleanNumber(total + supervision);

    final double existingContractValue =
        ProjectCosts.nonNegative(projectData['contractValue']);

    final Map<String, dynamic> updates = <String, dynamic>{
      'boqItemsCount': count,
      'boqTotal': total,
      'boqGrandTotal': grandTotal,
      'updatedAt': FieldValue.serverTimestamp(),
      if (existingContractValue <= 0 && grandTotal > 0)
        'contractValue': grandTotal,
    };

    await projectRef.set(updates, SetOptions(merge: true));
  }

  /// حفظ أو تعديل المدة الزمنية للعقد فقط لبند محدد (صلاحية مدير التكلفة والإنتاج).
  ///
  /// لا يعدّل الوحدة ولا الكمية ولا السعر ولا الإجمالي، ويحدّث حقول
  /// مدة العقد فقط، ويعيد حساب `contractEndDate` إن كان التنفيذ قد بدأ.
  static Future<void> saveItemContractDuration({
    required String itemId,
    required int durationDays,
  }) async {
    if (itemId.trim().isEmpty) {
      throw Exception('معرّف البند غير صالح.');
    }
    if (durationDays <= 0) {
      throw Exception('أدخل مدة زمنية صحيحة أكبر من صفر.');
    }

    final User? currentUser = _auth.currentUser;
    if (currentUser == null) {
      throw Exception('المستخدم غير مسجل الدخول.');
    }

    final DocumentReference<Map<String, dynamic>> itemRef =
        _firestore.collection('items').doc(itemId);
    final DocumentSnapshot<Map<String, dynamic>> snap = await itemRef.get();
    if (!snap.exists) {
      throw Exception('لم يتم العثور على البند.');
    }

    final Map<String, dynamic> data = snap.data() ?? <String, dynamic>{};
    final DateTime? execStart =
        _toDate(data['executionStartDate'] ?? data['contractStartDate']);

    String addedByName = (currentUser.displayName ?? '').trim();
    if (addedByName.isEmpty) {
      try {
        final userSnap =
            await _firestore.collection('users').doc(currentUser.uid).get();
        final Map<String, dynamic>? uData = userSnap.data();
        addedByName = (uData?['name'] ?? uData?['username'] ?? '').toString().trim();
      } catch (_) {}
    }

    final Map<String, dynamic> updates = <String, dynamic>{
      'durationDays': durationDays,
      'contractDurationAdded': true,
      'contractDurationAddedBy': currentUser.uid,
      'contractDurationAddedByName': addedByName,
      'contractDurationAddedAt': FieldValue.serverTimestamp(),
      if (execStart != null)
        'contractEndDate': Timestamp.fromDate(
          DateTime(execStart.year, execStart.month, execStart.day)
              .add(Duration(days: durationDays)),
        ),
      'updatedAt': FieldValue.serverTimestamp(),
      'updatedBy': currentUser.uid,
    };

    await itemRef.update(updates);
  }

  /// إزالة المدة الزمنية لبند (عند الحاجة لتصحيح إدخال خاطئ).
  static Future<void> clearItemContractDuration({
    required String itemId,
  }) async {
    final User? currentUser = _auth.currentUser;
    if (currentUser == null) {
      throw Exception('المستخدم غير مسجل الدخول.');
    }

    await _firestore.collection('items').doc(itemId).update(<String, dynamic>{
      'durationDays': null,
      'contractDurationAdded': false,
      'contractDurationAddedBy': null,
      'contractDurationAddedByName': null,
      'contractDurationAddedAt': null,
      'contractEndDate': null,
      'updatedAt': FieldValue.serverTimestamp(),
      'updatedBy': currentUser.uid,
    });
  }

  static double _itemBoqTotal(Map<String, dynamic> data) {
    final double direct = ProjectCosts.nonNegative(data['boqTotal']);
    if (direct > 0) return direct;
    final double totalPrice = ProjectCosts.nonNegative(data['totalPrice']);
    if (totalPrice > 0) return totalPrice;
    final double qty = ProjectCosts.nonNegative(data['contractQuantity']);
    final double unitPrice = ProjectCosts.nonNegative(data['unitPrice']) > 0
        ? ProjectCosts.nonNegative(data['unitPrice'])
        : ProjectCosts.nonNegative(data['boqUnitPrice']);
    if (qty > 0 && unitPrice > 0) {
      return ExcelBoqParser.cleanNumber(qty * unitPrice);
    }
    return 0;
  }

  static int? _parseSerial(Map<String, dynamic> data) {
    final dynamic s = data['serialNumber'];
    if (s is int && s > 0) return s;
    if (s is num && s > 0) return s.toInt();
    final String code = (data['code'] ?? '').toString().trim();
    return int.tryParse(code);
  }

  static DateTime? _toDate(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }
}
