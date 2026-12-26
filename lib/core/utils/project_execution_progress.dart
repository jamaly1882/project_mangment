// ============================================================
// متابعة تنفيذ المشروع من كميات بنوده — قراءة فقط
// ============================================================
// لا نجمع الكميات بين البنود لأن وحداتها قد تختلف (م³، م²، وحدة...).
// لذلك تعرض نسبة المشروع كمتوسط نسب البنود التي لها كمية تعاقدية،
// ويظل لكل بند نسبة مستقلة بحسب الكمية المنفذة ÷ الكمية التعاقدية.

class ProjectItemExecutionProgress {
  const ProjectItemExecutionProgress({
    required this.contractQuantity,
    required this.executedQuantity,
    required this.progress,
    required this.hasContractQuantity,
    required this.isCompleted,
  });

  final double contractQuantity;
  final double executedQuantity;

  /// نسبة البند من 0 إلى 1؛ صفر عندما لا توجد كمية تعاقدية.
  final double progress;

  /// هل يمكن احتساب نسبة لهذا البند؟
  final bool hasContractQuantity;

  /// هل اكتملت الكمية التعاقدية لهذا البند؟
  final bool isCompleted;

  factory ProjectItemExecutionProgress.fromData(
    Map<String, dynamic> data,
  ) {
    final double contract = _nonNegativeNumber(data['contractQuantity']);
    final double executed = _nonNegativeNumber(data['executedQuantity']);
    final bool hasContract = contract > 0;
    final double ratio = hasContract ? executed / contract : 0;

    return ProjectItemExecutionProgress(
      contractQuantity: contract,
      executedQuantity: executed,
      progress: ratio.clamp(0.0, 1.0).toDouble(),
      hasContractQuantity: hasContract,
      isCompleted: hasContract && executed >= contract,
    );
  }

  static double _nonNegativeNumber(dynamic value) {
    final double? number = value is num
        ? value.toDouble()
        : (value is String ? double.tryParse(value.trim()) : null);
    if (number == null || !number.isFinite || number < 0) return 0;
    return number;
  }
}

class ProjectExecutionProgress {
  const ProjectExecutionProgress({
    required this.itemCount,
    required this.completedItemCount,
    required this.measurableItemCount,
    required this.progress,
    required this.items,
  });

  /// كل بنود المشروع، بما فيها التي بلا كمية تعاقدية.
  final int itemCount;

  /// عدد البنود التي اكتملت كميتها التعاقدية.
  final int completedItemCount;

  /// عدد البنود التي تدخل في حساب المتوسط.
  final int measurableItemCount;

  /// متوسط نسب البنود القابلة للقياس من 0 إلى 1.
  final double progress;

  final List<ProjectItemExecutionProgress> items;

  bool get hasProgressData => measurableItemCount > 0;
  int get itemsWithoutContractQuantity =>
      itemCount - measurableItemCount;

  factory ProjectExecutionProgress.fromItems(
    Iterable<Map<String, dynamic>> source,
  ) {
    final List<ProjectItemExecutionProgress> items = source
        .map(
          (Map<String, dynamic> data) =>
              ProjectItemExecutionProgress.fromData(data),
        )
        .toList(growable: false);
    final List<ProjectItemExecutionProgress> measurable =
        items.where((item) => item.hasContractQuantity).toList(
              growable: false,
            );

    double sum = 0;
    for (final ProjectItemExecutionProgress item in measurable) {
      sum += item.progress;
    }

    return ProjectExecutionProgress(
      itemCount: items.length,
      completedItemCount: items
          .where((ProjectItemExecutionProgress item) => item.isCompleted)
          .length,
      measurableItemCount: measurable.length,
      progress: measurable.isEmpty ? 0 : sum / measurable.length,
      items: items,
    );
  }
}
