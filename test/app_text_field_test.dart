import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azal/core/widgets/app_widgets.dart';

void main() {
  testWidgets('AppTextField يمرر Enter إلى onSubmitted', (tester) async {
    final TextEditingController controller = TextEditingController();
    addTearDown(controller.dispose);
    String? submitted;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppTextField(
            controller: controller,
            label: 'كلمة المرور',
            textInputAction: TextInputAction.done,
            onSubmitted: (String value) => submitted = value,
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(TextFormField), 'secret');
    await tester.testTextInput.receiveAction(TextInputAction.done);

    expect(submitted, 'secret');
  });
}
