import '../utils/cost_lines.dart';
import 'cost_prices.dart';
import 'unit_analysis_seed.dart';

/// أسطر التكلفة التي اختارها مدير البند، دون جدول التحليل الافتراضي كله.
class SupervisorCostLines {
  SupervisorCostLines._();

  static Map<CostLineKind, List<String>> selectedNames(
    CostLines planned, {
    bool isSanaaScope = false,
  }) {
    return {
      for (final schema in CostLineSchema.ordered)
        schema.kind: [
          for (final line in planned[schema.kind])
            if (_isSelected(schema, line, isSanaaScope: isSanaaScope))
              CostLineSchema.text(line, schema.titleKey),
        ],
    };
  }

  static bool _isSelected(
    CostLineSchema schema,
    Map<String, dynamic> line, {
    required bool isSanaaScope,
  }) {
    final name = CostLineSchema.text(line, schema.titleKey).trim();
    if (name.isEmpty || line[CostLineSchema.excludedKey] == true ||
        line[CostLineSchema.pickedKey] == false) return false;
    if (line[CostLineSchema.pickedKey] == true) return true;

    // التوافق مع أسطر جدول صنعاء القديمة التي لم تحمل علامة الاختيار:
    // السطر المخصص أو ذو الكميات الفعلية كان مدخلاً، لا بذرة فارغة.
    // لا نستخدم قائمة صنعاء لتصنيف بنود المحافظات الأخرى.
    final isCatalogLine = isSanaaScope &&
        UnitAnalysisSeed.rowsOf(schema.kind)
            .any((row) => sameLineName(row.name, name));
    if (!isCatalogLine) return true;
    return schema.quantityKeys.isNotEmpty && schema.quantityKeys.every(
      (key) => CostLineSchema.number(line, key) > 0,
    );
  }

  static bool sameSelection(
    Map<CostLineKind, List<String>> first,
    Map<CostLineKind, List<String>> second,
  ) {
    for (final schema in CostLineSchema.ordered) {
      final a = (first[schema.kind] ?? const <String>[])
          .map(normalizedLineName).toSet();
      final b = (second[schema.kind] ?? const <String>[])
          .map(normalizedLineName).toSet();
      if (a.length != b.length || !a.containsAll(b)) return false;
    }
    return true;
  }

  /// يحافظ على جميع البيانات الفعلية السابقة، ويضيف ما اختاره المدير
  /// بكميات صفرية ويحدث أسعار الأسطر من مخطط هذا البند فقط.
  static CostLines prepare({required CostLines planned, required CostLines actual}) {
    return CostPrices.mirrorPlannedPrices(planned: planned, actual: actual);
  }
}
