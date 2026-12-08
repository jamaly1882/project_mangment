import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../utils/costs.dart';
import '../utils/supervisor_cost_report.dart';
import 'app_widgets.dart';

/// يعرض التكلفة التراكمية الحالية وحركة الفترة كلٌ على حدة.
class SupervisorCostReportCard extends StatefulWidget {
  const SupervisorCostReportCard({super.key, this.projectId, this.start,
    this.endExclusive, this.periodLabel = 'الفترة'});
  final String? projectId;
  final DateTime? start;
  final DateTime? endExclusive;
  final String periodLabel;

  @override
  State<SupervisorCostReportCard> createState() => _SupervisorCostReportCardState();
}

class _SupervisorCostReportCardState extends State<SupervisorCostReportCard> {
  late Stream<QuerySnapshot<Map<String, dynamic>>> _items;
  late Stream<QuerySnapshot<Map<String, dynamic>>> _changes;

  void _listen() {
    final db = FirebaseFirestore.instance;
    Query<Map<String, dynamic>> items = db.collection('items');
    Query<Map<String, dynamic>> changes = db.collection('item_cost_changes');
    if (widget.projectId != null) {
      items = items.where('projectId', isEqualTo: widget.projectId);
      changes = changes.where('projectId', isEqualTo: widget.projectId);
    }
    _items = items.snapshots();
    _changes = changes.snapshots();
  }

  @override
  void initState() { super.initState(); _listen(); }
  @override
  void didUpdateWidget(SupervisorCostReportCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.projectId != widget.projectId) _listen();
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
    stream: _items,
    builder: (context, items) {
      if (items.hasError) return const Text('تعذر تحميل تكاليف البنود.');
      if (!items.hasData) return const Center(child: CircularProgressIndicator());
      return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _changes,
        builder: (context, changes) {
          if (changes.hasError) return const Text('تعذر تحميل حركة التكاليف.');
          if (!changes.hasData) return const Center(child: CircularProgressIndicator());
          final report = SupervisorCostReport.calculate(
            items: items.data!.docs.map((d) => d.data()),
            changes: changes.data!.docs.map((d) => d.data()),
            projectId: widget.projectId, start: widget.start, endExclusive: widget.endExclusive,
          );
          return AppCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('تكاليف البنود الفعلية', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            AppInfoRow(label: 'التراكمي الحالي', value: ProjectCosts.formatMoney(report.actual), icon: Icons.account_balance_wallet_outlined),
            AppInfoRow(label: 'صافي تسجيل المشرف (${widget.periodLabel})', value: ProjectCosts.formatMoney(report.supervisorChange), icon: Icons.today_outlined),
            AppInfoRow(label: 'أثر تعديل الأسعار (${widget.periodLabel})', value: ProjectCosts.formatMoney(report.priceChange), icon: Icons.price_change_outlined),
            for (final c in ProjectCosts.categories)
              if ((report.categories[c.key] ?? 0) != 0)
                AppInfoRow(label: c.shortLabel, value: ProjectCosts.formatMoney(report.categories[c.key]!), icon: c.icon),
            const SizedBox(height: 8),
            const Text('التراكمي بالأسعار الحالية؛ حركة الفترة تبدأ من تفعيل سجل التكاليف وقد تتضمن تصحيحات سالبة. أثر الأسعار ليس سند صرف.', style: TextStyle(fontSize: 12)),
          ]));
        },
      );
    },
  );
}
