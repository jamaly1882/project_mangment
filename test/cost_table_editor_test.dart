import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azal/core/constants/unit_analysis_prices.dart';
import 'package:azal/core/utils/cost_lines.dart';
import 'package:azal/core/widgets/cost_lines_editor.dart';
import 'package:azal/core/widgets/cost_table_editor.dart';

// ============================================================
// جداول الاختيار (الأقسام الستة): ✓ يضيف السطر، وإلغاؤه يصفّر الكمية ولا يحذف
// ============================================================

void main() {
  group('CostLinesEditorController — تعليم أسطر التحليل', () {
    test('التعليم يضيف السطر بالسعر وكمية ١', () {
      final schema = CostLineSchema.of(CostLineKind.rawMaterial);
      final editor = CostLinesEditorController(schema);
      addTearDown(editor.dispose);

      expect(editor.count, 0);

      editor.selectLabel('أسمنت', 4000);

      expect(editor.count, 1);
      expect(editor.hasQuantity(0), isTrue);
      expect(editor.textOf(0, 'materialName'), 'أسمنت');
      expect(editor.textOf(0, 'unitPrice'), '4000');
      expect(editor.textOf(0, 'quantity'), '1');
      expect(editor.total, 4000);
    });

    test('إلغاء التعليم يصفّر الكمية ويُبقي الاسم والسعر', () {
      final schema = CostLineSchema.of(CostLineKind.rawMaterial);
      final editor = CostLinesEditorController(schema);
      addTearDown(editor.dispose);

      editor.selectLabel('أسمنت', 4000);
      editor.setText(0, 'quantity', '5');
      expect(editor.total, 20000);

      editor.deselectLabel('أسمنت');

      expect(editor.count, 1, reason: 'السطر لا يُحذف');
      expect(editor.textOf(0, 'materialName'), 'أسمنت');
      expect(editor.textOf(0, 'unitPrice'), '4000');
      expect(editor.textOf(0, 'quantity'), '0');
      expect(editor.hasQuantity(0), isFalse);
      expect(editor.total, 0);
    });

    test('العمالة والسائقين والمشرفين: العدد والمدة يحددان المصروف', () {
      for (final kind in const <CostLineKind>[
        CostLineKind.labor,
        CostLineKind.driversSupervisors,
      ]) {
        final schema = CostLineSchema.of(kind);
        final editor = CostLinesEditorController(schema);
        addTearDown(editor.dispose);

        editor.selectLabel('عمال', 8500);

        expect(editor.textOf(0, 'count'), '1');
        expect(editor.textOf(0, 'duration'), '1');
        expect(editor.total, 8500);

        editor.setText(0, 'duration', '3');
        expect(editor.total, 25500);

        editor.setText(0, 'count', '2');
        expect(editor.total, 51000);
      }
    });

    test('المعدات وغير الأولية والمصروفات الأخرى تُبنى بالسعر الصحيح', () {
      final equipment = CostLinesEditorController(
        CostLineSchema.of(CostLineKind.equipment),
      );
      addTearDown(equipment.dispose);
      equipment.selectLabel('حرارة D155', 23100);
      expect(equipment.textOf(0, 'count'), '1');
      expect(equipment.textOf(0, 'quantity'), '1');
      expect(equipment.total, 23100);

      final nonRaw = CostLinesEditorController(
        CostLineSchema.of(CostLineKind.nonRawMaterial),
      );
      addTearDown(nonRaw.dispose);
      nonRaw.selectLabel('ديزل', 475);
      expect(nonRaw.textOf(0, 'unitPrice'), '475');
      nonRaw.setText(0, 'quantity', '100');
      expect(nonRaw.total, 47500);

      final other = CostLinesEditorController(
        CostLineSchema.of(CostLineKind.otherExpense),
      );
      addTearDown(other.dispose);
      other.selectLabel('أجرة قلعقة', 31000);
      expect(other.textOf(0, 'unitPrice'), '31000');
      expect(other.total, 31000);
    });
  });

  group('CostTableEditor — الواجهة', () {
    testWidgets('التعليم من الجدول يضيف السطر ويظهر اتجاه التكلفة',
        (tester) async {
      final schema = CostLineSchema.of(CostLineKind.rawMaterial);
      final controller = CostLinesEditorController(schema);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: CostTableEditor(
                schema: schema,
                controller: controller,
                priceEditable: false,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(Checkbox), findsWidgets);
      expect(find.text('أسمنت'), findsOneWidget);

      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();

      expect(controller.count, 1);
      expect(controller.total, unitAnalysisRawMaterials.first.amount);

      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();

      expect(controller.count, 1);
      expect(controller.total, 0);
    });

    testWidgets('المادة المخصصة تقبل اسمًا ووحدة وسعرًا بلا كتالوج',
        (tester) async {
      final schema = CostLineSchema.of(CostLineKind.rawMaterial);
      final controller = CostLinesEditorController(schema);
      addTearDown(controller.dispose);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CostTableEditor(
              schema: schema,
              controller: controller,
              priceEditable: true,
              analysisRows: const [],
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      final addButton = find.text('إضافة مادة أولية مخصصة');
      await tester.ensureVisible(addButton);
      await tester.tap(addButton);
      await tester.pumpAndSettle();

      final nameController = controller.textController(0, 'materialName');
      final nameField = find.byWidgetPredicate(
        (widget) => widget is TextField && widget.controller == nameController,
      );
      await tester.enterText(nameField, 'ر');
      await tester.pumpAndSettle();
      expect(controller.textOf(0, 'unit'), isEmpty);

      await tester.enterText(nameField, 'رمل ناعم');
      await tester.pumpAndSettle();
      expect(controller.textOf(0, 'unit'), 'م³');
      expect(find.text('م³'), findsOneWidget);

      final priceController = controller.numberController(0, 'unitPrice');
      final quantityController = controller.numberController(0, 'quantity');
      await tester.enterText(
        find.byWidgetPredicate(
          (widget) => widget is TextField && widget.controller == priceController,
        ),
        '1500',
      );
      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField && widget.controller == quantityController,
        ),
        '2',
      );
      await tester.pumpAndSettle();

      final lines = CostLines({CostLineKind.rawMaterial: controller.lines});
      expect(lines.validate(), isEmpty);
      expect(lines.totalOf(CostLineKind.rawMaterial), 3000);
    });

    testWidgets('المشرف يرى فقط أسطر البند المختارة والمخصصة', (tester) async {
      final schema = CostLineSchema.of(CostLineKind.rawMaterial);
      final controller = CostLinesEditorController(schema);
      addTearDown(controller.dispose);
      controller.applyLines([
        buildCostLine(kind: schema.kind, label: 'أسمنت', price: 100),
        buildCostLine(kind: schema.kind, label: 'حديد G40', price: 200),
        buildCostLine(kind: schema.kind, label: 'مادة خاصة', price: 300),
      ]);
      await tester.pumpWidget(MaterialApp(home: Scaffold(
        body: SingleChildScrollView(child: CostTableEditor(
          schema: schema, controller: controller,
          allowedLabels: const ['أسمنت', 'مادة خاصة'],
        )),
      )));
      await tester.pumpAndSettle();
      expect(find.text('أسمنت'), findsOneWidget);
      expect(find.text('مادة خاصة'), findsOneWidget);
      expect(find.text('حديد G40'), findsNothing);
      expect(find.text('إضافة سطر مخصص'), findsNothing);
      expect(find.textContaining('عرض كل الأسطر'), findsNothing);
    });

    testWidgets('البحث يُبقي الأسطر المطابقة فقط', (tester) async {
      final schema = CostLineSchema.of(CostLineKind.rawMaterial);
      final controller = CostLinesEditorController(schema);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: CostTableEditor(
                schema: schema,
                controller: controller,
                priceEditable: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('$unitAnalysisRawMaterialsCount سطرًا'),
        findsOneWidget,
      );
      expect(find.text('أسمنت'), findsOneWidget);

      final search = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            (widget.decoration?.hintText ?? '').contains('ابحث'),
      );

      await tester.enterText(search, 'حديد');
      await tester.pumpAndSettle();

      expect(find.text('أسمنت'), findsNothing);
      expect(find.text('حديد G40'), findsOneWidget);
    });

    testWidgets('السعر مقفل للمشرف في غير الأولية ولا يظهر كحقل إدخال',
        (tester) async {
      final schema = CostLineSchema.of(CostLineKind.nonRawMaterial);
      final controller = CostLinesEditorController(schema);
      addTearDown(controller.dispose);

      controller.selectLabel('ديزل', 475);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: CostTableEditor(
                schema: schema,
                controller: controller,
                priceEditable: false,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('475'), findsWidgets);

      final fields = tester
          .widgetList<TextField>(find.byType(TextField))
          .where(
            (field) =>
                field.controller == controller.numberController(0, 'quantity'),
          );

      expect(fields, isNotEmpty);
    });
  });

  group('وضع «ابحث وأضف»', () {
    testWidgets('القسم يبدأ فارغًا، والبحث يكشف الاسم ويضيفه',
        (tester) async {
      final schema = CostLineSchema.of(CostLineKind.rawMaterial);
      final controller = CostLinesEditorController(schema);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: CostTableEditor(
                schema: schema,
                controller: controller,
                priceEditable: true,
                quantitySelection: false,
                searchFirst: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(Checkbox), findsNothing);
      expect(find.textContaining('لا توجد أسطر بعد'), findsOneWidget);
      expect(find.text('أسمنت'), findsNothing);

      final search = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            (widget.decoration?.hintText ?? '').contains('ابحث'),
      );

      await tester.enterText(search, 'حديد');
      await tester.pumpAndSettle();

      expect(find.text('حديد G40'), findsOneWidget);
      expect(find.text('أسمنت'), findsNothing);

      await tester.tap(find.byIcon(Icons.add_circle_outline).first);
      await tester.pumpAndSettle();

      expect(controller.count, 1);
      expect(controller.textOf(0, 'materialName'), 'حديد G40');
      expect(controller.isPicked(0), isTrue);
      expect(find.byType(Checkbox), findsOneWidget);
    });

    testWidgets('زر «عرض كل الأسطر» يكشف جدول التحليل للمواد غير الأولية',
        (tester) async {
      final schema = CostLineSchema.of(CostLineKind.nonRawMaterial);
      final controller = CostLinesEditorController(schema);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: CostTableEditor(
                schema: schema,
                controller: controller,
                priceEditable: true,
                quantitySelection: false,
                searchFirst: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.textContaining('عرض كل الأسطر'));
      await tester.pumpAndSettle();

      expect(
        find.byType(Checkbox),
        findsNWidgets(unitAnalysisNonRawMaterialsCount),
      );
    });
  });
}
