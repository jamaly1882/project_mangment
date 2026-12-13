import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../services/project_access.dart';
import '../utils/costs.dart';
import '../utils/supervisor_cost_report.dart';
import 'app_widgets.dart';

/// يعرض التكلفة التراكمية الحالية وحركة الفترة كلٌ على حدة.
class SupervisorCostReportCard extends StatefulWidget {
  const SupervisorCostReportCard({
    super.key,
    this.projectId,
    this.access,
    this.start,
    this.endExclusive,
    this.periodLabel = 'الفترة',
  });

  final String? projectId;
  final ProjectAccess? access;
  final DateTime? start;
  final DateTime? endExclusive;
  final String periodLabel;

  @override
  State<SupervisorCostReportCard> createState() =>
      _SupervisorCostReportCardState();
}

class _SupervisorCostReportCardState extends State<SupervisorCostReportCard> {
  late Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>> _items;
  late Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>> _changes;

  Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>> _streamFor(
    String collection,
  ) {
    final ref = FirebaseFirestore.instance.collection(collection);
    final String projectId = (widget.projectId ?? '').trim();
    if (projectId.isNotEmpty) {
      return ref
          .where('projectId', isEqualTo: projectId)
          .snapshots()
          .map((snapshot) => snapshot.docs);
    }
    final ProjectAccess? access = widget.access;
    if (access != null) return access.recordsStream(ref);
    return ref.snapshots().map((snapshot) => snapshot.docs);
  }

  void _listen() {
    _items = _streamFor('items');
    _changes = _streamFor('item_cost_changes');
  }

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(SupervisorCostReportCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.projectId != widget.projectId ||
        oldWidget.access != widget.access) {
      _listen();
    }
  }

  @override
  Widget build(BuildContext context) =>
      StreamBuilder<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
        stream: _items,
        builder: (context, items) {
          if (items.hasError) {
            return const Text('تعذر تحميل تكاليف البنود.');
          }
          if (!items.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          return StreamBuilder<
              List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
            stream: _changes,
            builder: (context, changes) {
              if (changes.hasError) {
                return const Text('تعذر تحميل حركة التكاليف.');
              }
              if (!changes.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final report = SupervisorCostReport.calculate(
                items: items.data!.map((doc) => doc.data()),
                changes: changes.data!.map((doc) => doc.data()),
                projectId: widget.projectId,
                start: widget.start,
                endExclusive: widget.endExclusive,
              );
              return AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const Text(
                      'تكاليف البنود الفعلية',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    AppInfoRow(
                      label: 'التراكمي الحالي',
                      value: ProjectCosts.formatMoney(report.actual),
                      icon: Icons.account_balance_wallet_outlined,
                    ),
                    AppInfoRow(
                      label: 'صافي تسجيل المشرف (${widget.periodLabel})',
                      value: ProjectCosts.formatMoney(report.supervisorChange),
                      icon: Icons.today_outlined,
                    ),
                    AppInfoRow(
                      label: 'أثر تعديل الأسعار (${widget.periodLabel})',
                      value: ProjectCosts.formatMoney(report.priceChange),
                      icon: Icons.price_change_outlined,
                    ),
                    for (final category in ProjectCosts.categories)
                      if ((report.categories[category.key] ?? 0) != 0)
                        AppInfoRow(
                          label: category.shortLabel,
                          value: ProjectCosts.formatMoney(
                            report.categories[category.key]!,
                          ),
                          icon: category.icon,
                        ),
                    const SizedBox(height: 8),
                    const Text(
                      'التراكمي بالأسعار الحالية؛ حركة الفترة تبدأ من تفعيل '
                      'سجل التكاليف وقد تتضمن تصحيحات سالبة. أثر الأسعار '
                      'ليس سند صرف.',
                      style: TextStyle(fontSize: 12),
                    ),
                  ],
                ),
              );
            },
          );
        },
      );
}
