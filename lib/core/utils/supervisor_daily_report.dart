import 'package:cloud_firestore/cloud_firestore.dart';

import 'cost_lines.dart';
import 'costs.dart';
import 'supervisor_cost_report.dart';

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

  final taskCosts = <Map<String, dynamic>>[];
  final dailyRecords = report.recorded.where((record) {
    final recordedAt = record.recordedAt;
    final savedOnReportDate = recordedAt != null &&
        !recordedAt.isBefore(start) && recordedAt.isBefore(endExclusive);
    return savedOnReportDate || record.dayChange.abs() > 0.005;
  });
  for (final record in dailyRecords) {
    final lines = <Map<String, dynamic>>[];
    for (final schema in CostLineSchema.ordered) {
      for (final line in record.recordedLines[schema.kind]) {
        final label = CostLineSchema.text(line, schema.titleKey);
        final unit = CostLineSchema.text(line, 'unit');
        lines.add(<String, dynamic>{
          'category': schema.title,
          'description': label.isEmpty ? schema.rowTitle : label,
          'unit': unit,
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
    taskCosts.add(<String, dynamic>{
      'itemId': record.itemId,
      'itemName': record.name,
      'itemCode': record.code,
      'unit': record.unit,
      'executedQuantity': record.executedQuantity,
      'actualTotal': record.actualTotal,
      'supervisorName': record.supervisorName,
      'recordedAt': record.recordedAt?.toIso8601String(),
      'lines': lines,
    });
  }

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

  return <String, dynamic>{
    'supervisorCostItems': taskCosts,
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
