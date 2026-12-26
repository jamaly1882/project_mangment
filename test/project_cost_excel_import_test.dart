import 'package:flutter_test/flutter_test.dart';

import 'package:azal/core/services/excel_boq_parser.dart';
import 'package:azal/core/services/project_cost_excel_import.dart';

void main() {
  ProjectCostExcelItem item(
    String id,
    String code,
    String name,
  ) {
    return ProjectCostExcelItem(
      id: id,
      data: <String, dynamic>{
        'code': code,
        'name': name,
        'projectId': 'project-one',
      },
    );
  }

  BoqExcelItem row(
    String name,
    String code, {
    double price = 100,
    double total = 1000,
  }) {
    return BoqExcelItem(
      serialNumber: 1,
      code: code,
      itemName: name,
      unit: 'م3',
      quantity: 10,
      unitPrice: price,
      totalPrice: total,
    );
  }

  group('ProjectCostExcelImportService.matchRows', () {
    test('يطابق اسم البند دون اعتماد عدد ثابت أو جدول مرجعي', () {
      final matches = ProjectCostExcelImportService.matchRows(
        <BoqExcelItem>[
          row('أعمال الحفر', '1'),
          row('أعمال الردم', '2'),
        ],
        <ProjectCostExcelItem>[
          item('a', 'A-1', 'أعمال الحفر'),
          item('b', 'B-2', 'أعمال الردم'),
          item('c', 'C-3', 'بند غير مستورد'),
        ],
      );

      expect(matches, hasLength(2));
      expect(matches[0].canImport, isTrue);
      expect(matches[0].item?.id, 'a');
      expect(matches[1].item?.id, 'b');
    });

    test('الكود الصريح يفضّ تكرار اسم البند داخل المشروع', () {
      final matches = ProjectCostExcelImportService.matchRows(
        <BoqExcelItem>[row('البند المتكرر', 'B-2')],
        <ProjectCostExcelItem>[
          item('a', 'A-1', 'البند المتكرر'),
          item('b', 'B-2', 'البند المتكرر'),
        ],
        hasCodeColumn: true,
      );

      expect(matches.single.canImport, isTrue);
      expect(matches.single.item?.id, 'b');
    });

    test('لا يحفظ صفًا اسمه وكوده يطابقان بندين مختلفين', () {
      final matches = ProjectCostExcelImportService.matchRows(
        <BoqExcelItem>[row('اسم أول', 'B-2')],
        <ProjectCostExcelItem>[
          item('a', 'A-1', 'اسم أول'),
          item('b', 'B-2', 'اسم ثان'),
        ],
        hasCodeColumn: true,
      );

      expect(matches.single.canImport, isFalse);
      expect(matches.single.error, isNotNull);
    });

    test('لا يكرر تحديث نفس البند عند تكرار الصف في Excel', () {
      final matches = ProjectCostExcelImportService.matchRows(
        <BoqExcelItem>[
          row('أعمال الحفر', '1'),
          row('أعمال الحفر', '1'),
        ],
        <ProjectCostExcelItem>[item('a', 'A-1', 'أعمال الحفر')],
      );

      expect(matches[0].canImport, isTrue);
      expect(matches[1].canImport, isFalse);
      expect(matches[1].error, contains('تكرار'));
    });

    test('يبقي البند غير الموجود في المشروع بلا حفظ', () {
      final matches = ProjectCostExcelImportService.matchRows(
        <BoqExcelItem>[row('بند من مشروع آخر', '99')],
        <ProjectCostExcelItem>[item('a', 'A-1', 'أعمال الحفر')],
        hasCodeColumn: true,
      );

      expect(matches.single.item, isNull);
      expect(matches.single.canImport, isFalse);
    });
  });
}
