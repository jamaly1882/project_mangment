/// ملخص المشاريع من البيانات نفسها المعروضة في القائمة الحية.
class ProjectStatistics {
  const ProjectStatistics({
    required this.total,
    required this.active,
    required this.withoutSector,
  });

  final int total;
  final int active;
  /// مشاريع لم يُحدَّد لها قطاع بعد؛ لا تظهر لضباط القطاعات.
  final int withoutSector;
  int get inactive => total - active;

  factory ProjectStatistics.fromProjects(Iterable<Map<String, dynamic>> projects) {
    var total = 0;
    var active = 0;
    var withoutSector = 0;
    for (final project in projects) {
      total++;
      if ((project['status'] ?? 'active') == 'active') active++;
      if ((project['sectorId'] ?? '').toString().trim().isEmpty) {
        withoutSector++;
      }
    }
    return ProjectStatistics(
      total: total,
      active: active,
      withoutSector: withoutSector,
    );
  }
}
