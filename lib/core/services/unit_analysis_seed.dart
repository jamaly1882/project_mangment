import '../constants/unit_analysis_prices.dart';
import '../utils/cost_lines.dart';

/// ============================================================
/// بذور أسعار التحليل المرجعية لصنعاء (الأقسام الستة)
/// لا تستخدمها تلقائيًا مع مشاريع المحافظات الأخرى.
/// ============================================================
class UnitAnalysisSeed {
  UnitAnalysisSeed._();

  /// الأسطر المجمّعة حسب القسم.
  static Map<CostLineKind, List<Map<String, dynamic>>> get lines =>
      <CostLineKind, List<Map<String, dynamic>>>{
        CostLineKind.rawMaterial:
            _build(CostLineKind.rawMaterial, unitAnalysisRawMaterials),
        CostLineKind.nonRawMaterial:
            _build(CostLineKind.nonRawMaterial, unitAnalysisNonRawMaterials),
        CostLineKind.equipment:
            _build(CostLineKind.equipment, unitAnalysisEquipment),
        CostLineKind.labor: _build(CostLineKind.labor, unitAnalysisLabor),
        CostLineKind.driversSupervisors: _build(
          CostLineKind.driversSupervisors,
          unitAnalysisDriversSupervisors,
        ),
        CostLineKind.otherExpense:
            _build(CostLineKind.otherExpense, unitAnalysisOtherExpenses),
      };

  /// نفس الأسطر جاهزة للحفظ داخل وثيقة البند مباشرة.
  static Map<String, dynamic> saveData({double contractQuantity = 0}) {
    final seeded = CostLines(lines);

    return <String, dynamic>{
      ...seeded.toSaveData(contractQuantity: contractQuantity),
      ...seeded.toSaveData(actual: true, contractQuantity: contractQuantity),
    };
  }

  /// عدد الأسطر التي ستُضاف للبند الجديد.
  static int get lineCount => unitAnalysisRowCount;

  /// وصف مختصر لعدد الأسطر لكل قسم.
  static String get summary =>
      'مواد أولية $unitAnalysisRawMaterialsCount · '
      'غير أولية $unitAnalysisNonRawMaterialsCount · '
      'معدات $unitAnalysisEquipmentCount · '
      'عمالة $unitAnalysisLaborCount · '
      'سائقين ومشرفين $unitAnalysisDriversSupervisorsCount · '
      'أخرى $unitAnalysisOtherExpensesCount';

  /// أسطر التحليل الخام لقسم واحد (تُستخدم في جداول الاختيار).
  static List<UnitAnalysisRow> rowsOf(CostLineKind kind) {
    switch (kind) {
      case CostLineKind.rawMaterial:
        return unitAnalysisRawMaterials;
      case CostLineKind.nonRawMaterial:
        return unitAnalysisNonRawMaterials;
      case CostLineKind.equipment:
        return unitAnalysisEquipment;
      case CostLineKind.labor:
        return unitAnalysisLabor;
      case CostLineKind.driversSupervisors:
        return unitAnalysisDriversSupervisors;
      case CostLineKind.otherExpense:
        return unitAnalysisOtherExpenses;
    }
  }

  static List<Map<String, dynamic>> _build(
    CostLineKind kind,
    List<UnitAnalysisRow> rows,
  ) {
    return <Map<String, dynamic>>[
      for (final row in rows)
        buildCostLine(kind: kind, label: row.name, price: row.amount),
    ];
  }
}
