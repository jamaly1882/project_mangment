import 'package:azal/core/utils/project_statistics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('إحصاءات المشاريع تشمل البيانات القديمة وتتعامل مع القطاع الفارغ', () {
    final stats = ProjectStatistics.fromProjects([
      {'status': 'active', 'sectorId': 'sector-a'},
      {'status': 'inactive', 'sectorId': ''},
      <String, dynamic>{},
      {'status': 'active', 'sectorId': '  '},
    ]);
    expect(stats.total, 4);
    expect(stats.active, 3);
    expect(stats.inactive, 1);
    expect(stats.withoutSector, 3);
  });

  test('القائمة الفارغة تعطي أصفاراً', () {
    final stats = ProjectStatistics.fromProjects([]);
    expect(stats.total, 0);
    expect(stats.active, 0);
    expect(stats.inactive, 0);
    expect(stats.withoutSector, 0);
  });
}
