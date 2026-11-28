/// ملخص المشاريع من البيانات نفسها المعروضة في القائمة الحية.
class ProjectStatistics {
  const ProjectStatistics({
    required this.total,
    required this.active,
    required this.withoutManager,
  });

  final int total;
  final int active;
  final int withoutManager;
  int get inactive => total - active;

  factory ProjectStatistics.fromProjects(Iterable<Map<String, dynamic>> projects) {
    var total = 0;
    var active = 0;
    var withoutManager = 0;
    for (final project in projects) {
      total++;
      if ((project['status'] ?? 'active') == 'active') active++;
      if ((project['managerId'] ?? '').toString().trim().isEmpty) {
        withoutManager++;
      }
    }
    return ProjectStatistics(total: total, active: active, withoutManager: withoutManager);
  }
}
