import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:system_app_front_end/features/ai_actions/agent_model_field.dart';
import 'package:system_app_front_end/infrastructure/localization/app_strings.dart';

void main() {
  testWidgets('choose a model and return to the workspace default', (
    tester,
  ) async {
    var selected = '';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, rebuild) => AgentModelField(
              strings: AppStrings.he,
              load: () async => ['example'],
              value: selected,
              onChanged: (value) => rebuild(() => selected = value),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final choice in ['example', 'ברירת מחדל']) {
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text(choice).last);
      await tester.pumpAndSettle();
      expect(selected, choice == 'example' ? choice : '');
    }
  });
}
