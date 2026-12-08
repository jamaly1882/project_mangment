import 'package:cloud_firestore/cloud_firestore.dart';
import 'costs.dart';

/// ملخص تكاليف البنود الفعلية وحركتها، مستقل عن السندات المالية.
class SupervisorCostReport {
  SupervisorCostReport({required this.actual, required this.categories,
      required this.supervisorChange, required this.priceChange});

  final double actual;
  final Map<String, double> categories;
  final double supervisorChange;
  final double priceChange;

  static SupervisorCostReport calculate({
    required Iterable<Map<String, dynamic>> items,
    required Iterable<Map<String, dynamic>> changes,
    String? projectId,
    DateTime? start,
    DateTime? endExclusive,
  }) {
    bool belongs(Map<String, dynamic> data) => projectId == null ||
        (data['projectId'] ?? '').toString() == projectId;
    final totals = <String, double>{for (final c in ProjectCosts.categories) c.key: 0};
    for (final item in items.where(belongs)) {
      final breakdown = ProjectCosts.actualBreakdownOf(item);
      for (final c in ProjectCosts.categories) {
        totals[c.key] = totals[c.key]! + (breakdown[c.key] ?? 0);
      }
    }
    double supervisor = 0;
    double price = 0;
    for (final change in changes.where(belongs)) {
      final rawDate = change['createdAt'];
      final DateTime? date = rawDate is Timestamp ? rawDate.toDate() :
          rawDate is DateTime ? rawDate :
          rawDate is String ? DateTime.tryParse(rawDate) : null;
      if (date == null || (start != null && date.isBefore(start)) ||
          (endExclusive != null && !date.isBefore(endExclusive))) continue;
      final amount = ProjectCosts.toDouble(change['amount']);
      if (change['kind'] == 'supervisor') supervisor += amount;
      if (change['kind'] == 'price') price += amount;
    }
    return SupervisorCostReport(
      actual: totals.values.fold(0.0, (a, b) => a + b),
      categories: totals, supervisorChange: supervisor, priceChange: price,
    );
  }
}
