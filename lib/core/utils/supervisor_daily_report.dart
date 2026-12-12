import 'package:cloud_firestore/cloud_firestore.dart';

import '../services/project_team.dart';
import 'cost_lines.dart';
import 'costs.dart';
import 'supervisor_cost_report.dart';

/// Loads the project's actual cost entries and builds the daily report snapshot.
/// Shared by the report form's save and live preview paths so both surfaces use
/// the exact same supervisor-entered source data.
Future<Map<String, dynamic>> loadSupervisorDailyReportSnapshot({
  required FirebaseFirestore firestore,
  required String projectId,
  required DateTime reportDate,
}) async {
  final itemSnapshot = await firestore
      .collection('items')
      .where('projectId', isEqualTo: projectId)
      .get();
  final items = <Map<String, dynamic>>[
    for (final doc in itemSnapshot.docs) <String, dynamic>{...doc.data(), 'id': doc.id},
  ];
  final itemIds = itemSnapshot.docs.map((doc) => doc.id).toList();

  Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> docsByIds(
    String collection,
  ) async {
    final result = <QueryDocumentSnapshot<Map<String, dynamic>>>[];
    for (var start = 0; start < itemIds.length; start += 10) {
      final end = start + 10 > itemIds.length ? itemIds.length : start + 10;
      final snapshot = await firestore.collection(collection)
          .where(FieldPath.documentId, whereIn: itemIds.sublist(start, end))
          .get();
      result.addAll(snapshot.docs);
    }
    return result;
  }

  final details = <String, Map<String, dynamic>>{};
  for (final doc in await docsByIds('item_details')) {
    final data = doc.data();
    final id = (data['itemId'] ?? doc.id).toString().trim();
    if (id.isNotEmpty) details[id] = data;
  }

  final assignments = <String, Map<String, dynamic>>{};
  for (final doc in await docsByIds('item_supervisors')) {
    final data = doc.data();
    final id = (data['itemId'] ?? doc.id).toString().trim();
    if (id.isNotEmpty) assignments[id] = data;
  }
  final assignmentSnapshot = await firestore.collection('item_supervisors')
      .where('projectId', isEqualTo: projectId)
      .get();
  for (final doc in assignmentSnapshot.docs) {
    final data = doc.data();
    final id = (data['itemId'] ?? doc.id).toString().trim();
    if (id.isNotEmpty) assignments.putIfAbsent(id, () => data);
  }

  final changesSnapshot = await firestore.collection('item_cost_changes')
      .where('projectId', isEqualTo: projectId)
      .get();
  final engineerName = await ProjectTeam.reportEngineerName(projectId);
  return {
    'engineerName': engineerName,
    'engineerNameSource': 'projectSupervisor',
    ...buildSupervisorDailyReportSnapshot(
      items: items,
      itemDetails: details,
      assignments: assignments,
      changes: changesSnapshot.docs.map((doc) => doc.data()),
      projectId: projectId,
      reportDate: reportDate,
    ),
  };
}

/// Creates a Firestore-safe snapshot of the supervisor-entered task costs for a
/// daily site report. Seeded price rows with no recorded quantity are excluded
/// by [SupervisorRecordedCosts].
Map<String, dynamic> buildSupervisorDailyReportSnapshot({
  required Iterable<Map<String, dynamic>> items,
  Map<String, Map<String, dynamic>> itemDetails = const {},
  Map<String, Map<String, dynamic>> assignments = const {},
  Iterable<Map<String, dynamic>> changes = const [],
  String? projectId,
  required DateTime reportDate,
}) {
  final start = DateTime(reportDate.year, reportDate.month, reportDate.day);
  final endExclusive = start.add(const Duration(days: 1));
  final report = SupervisorRecordedCosts.build(
    items: items,
    itemDetails: itemDetails,
    assignments: assignments,
    changes: changes,
    projectId: projectId,
    start: start,
    endExclusive: endExclusive,
  );

  Map<String, dynamic> snapshotCostItem(SupervisorItemCostRecord record) {
    final lines = <Map<String, dynamic>>[];
    for (final schema in CostLineSchema.ordered) {
      for (final line in record.recordedLines[schema.kind]) {
        final label = CostLineSchema.text(line, schema.titleKey);
        lines.add(<String, dynamic>{
          'category': schema.title,
          'description': label.isEmpty ? schema.rowTitle : label,
          'unit': CostLineSchema.text(line, 'unit'),
          'quantityDescription': schema.describeRecordedQuantity(line),
          'cost': schema.costOf(line),
        });
      }
    }
    for (final entry in record.unitemizedByCategory.entries) {
      final category = ProjectCosts.categoryByKey(entry.key);
      lines.add(<String, dynamic>{
        'category': category?.label ?? 'تكاليف أخرى',
        'description': 'تكلفة فعلية محفوظة سابقاً (غير مفصلة)',
        'unit': '',
        'quantityDescription': 'إجمالي محمّل على البند',
        'cost': entry.value,
      });
    }
    return <String, dynamic>{
      'itemId': record.itemId,
      'itemName': record.name,
      'itemCode': record.code,
      'unit': record.unit,
      'executedQuantity': record.executedQuantity,
      'actualTotal': record.actualTotal,
      'supervisorName': record.supervisorName,
      'recordedAt': record.recordedAt?.toIso8601String(),
      'lines': lines,
    };
  }

  // A compact per-item balance avoids duplicating every historical cost line
  // in each saved report document; detailed lines are kept for the report day.
  final allActualCostItems = <Map<String, dynamic>>[
    for (final record in report.recorded)
      <String, dynamic>{
        'itemId': record.itemId,
        'itemName': record.name,
        'itemCode': record.code,
        'actualTotal': record.actualTotal,
      },
  ];
  final dailyRecords = report.recorded.where((record) {
    final recordedAt = record.recordedAt;
    final savedOnReportDate = recordedAt != null &&
        !recordedAt.isBefore(start) && recordedAt.isBefore(endExclusive);
    return savedOnReportDate || record.dayChange.abs() > 0.005;
  });
  final taskCosts = <Map<String, dynamic>>[
    for (final record in dailyRecords) snapshotCostItem(record),
  ];

  final changeItems = <Map<String, dynamic>>[];
  final itemNames = <String, String>{
    for (final item in items)
      if ((item['id'] ?? item['itemId'] ?? '').toString().trim().isNotEmpty)
        (item['id'] ?? item['itemId']).toString().trim():
            (item['itemDefinitionName'] ?? item['name'] ?? 'بند بدون اسم').toString(),
  };
  final dailyChanges = <String, double>{};
  for (final change in changes) {
    if (change['kind'] != 'supervisor') continue;
    final at = SupervisorCostReport.dateOf(change['createdAt']);
    if (at == null || at.isBefore(start) || !at.isBefore(endExclusive)) continue;
    final itemId = (change['itemId'] ?? '').toString().trim();
    if (itemId.isEmpty) continue;
    dailyChanges[itemId] = (dailyChanges[itemId] ?? 0) +
        ProjectCosts.toDouble(change['amount']);
  }
  for (final entry in dailyChanges.entries) {
    if (entry.value.abs() <= 0.005) continue;
    changeItems.add(<String, dynamic>{
      'itemId': entry.key,
      'itemName': itemNames[entry.key] ?? 'بند بدون اسم',
      'amount': entry.value,
    });
  }

  // Keep resource quantities numeric; never infer headcounts from money or
  // formatted quantity descriptions. Only consumed, supervisor-entered rows.
  final workers = <Map<String, dynamic>>[];
  final equipment = <Map<String, dynamic>>[];
  final fuel = <Map<String, dynamic>>[];
  final counts = <String, int>{
    'laborCount': 0, 'driversCount': 0, 'supervisorsCount': 0,
    'surveyorsCount': 0, 'activeEquipmentCount': 0,
  };
  for (final record in dailyRecords) {
    for (final kind in [CostLineKind.labor, CostLineKind.driversSupervisors,
        CostLineKind.equipment, CostLineKind.nonRawMaterial]) {
      final schema = CostLineSchema.of(kind);
      for (final line in record.recordedLines[kind]) {
        if (!schema.hasConsumedQuantity(line)) continue;
        final name = CostLineSchema.text(line, schema.titleKey);
        if (kind == CostLineKind.nonRawMaterial) {
          if (!name.contains('ديزل') && !name.toLowerCase().contains('diesel')) continue;
          // The fuel table is in liters. Other units cannot be added to it.
          final unit = CostLineSchema.text(line, 'unit').toLowerCase();
          if (!['لتر', 'لترات', 'لتر ديزل', 'l', 'liter', 'litre'].contains(unit)) continue;
          fuel.add({'name': '$name — ${record.name}', 'previous': 0,
            'current': ProjectCosts.nonNegative(line['quantity'])});
          continue;
        }
        final count = ProjectCosts.nonNegative(line['count']).toInt();
        final row = <String, dynamic>{
          'name': '$name (العدد: $count)', 'detail': name,
          'amount': '${ProjectCosts.nonNegative(line[kind == CostLineKind.equipment ? 'quantity' : 'duration'])}',
          'present': true,
        };
        if (kind == CostLineKind.equipment) {
          counts['activeEquipmentCount'] = counts['activeEquipmentCount']! + count;
          equipment.add(row);
        } else {
          workers.add(row);
          counts['laborCount'] = counts['laborCount']! + count;
          for (final entry in <String, bool>{
            'driversCount': name.contains('سائق'),
            'surveyorsCount': name.contains('مساح'),
            'supervisorsCount': ['مشرف', 'مهندس', 'ضابط', 'مدير'].any(name.contains),
          }.entries) {
            if (entry.value) counts[entry.key] = counts[entry.key]! + count;
          }
        }
      }
    }
  }

  return <String, dynamic>{
    'supervisorResources': {'workers': workers, 'equipment': equipment,
      'fuel': fuel, ...counts},
    'supervisorCostItems': taskCosts,
    'supervisorActualCostItems': allActualCostItems,
    'supervisorCostChanges': changeItems,
    'supervisorCostSummary': <String, dynamic>{
      'dailyChange': report.supervisorChange,
      'priceChange': report.priceChange,
      'actualTotal': report.actualTotal,
      'plannedTotal': report.plannedTotal,
      'recordedCount': report.recorded.length,
      'dailyRecordedCount': taskCosts.length,
      'pendingCount': report.pending.length,
      'lineCount': report.recordedLineCount,
    },
  };
}

/// New reports use cost resources exclusively, including an empty cost day.
/// Older saved reports without this snapshot retain their original manual data.
Map<String, dynamic> withSupervisorResources(Map<String, dynamic> report) {
  final resources = report['supervisorResources'];
  if (resources is! Map) return report;
  return {...report, ...Map<String, dynamic>.from(resources)};
}
