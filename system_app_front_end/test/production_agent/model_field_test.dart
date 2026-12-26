import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:system_app_front_end/features/ai_actions/agent_model_field.dart';
import 'package:system_app_front_end/infrastructure/localization/app_strings.dart';

void main() {
  testWidgets('compact Hebrew choices map to available models and reset', (
    tester,
  ) async {
    var selected = '';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Directionality(
            textDirection: TextDirection.rtl,
            child: SizedBox(
              width: 270,
              child: StatefulBuilder(
                builder: (context, rebuild) => AgentModelField(
                  strings: AppStrings.he,
                  load: () async => [
                    'gpt-5.5',
                    'gpt-5.6-terra',
                    'gpt-5.6-luna',
                    'gpt-5.1',
                  ],
                  value: selected,
                  onChanged: (value) => rebuild(() => selected = value),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('gpt-5.1'), findsNothing);
    for (final choice in {
      'מהיר': 'gpt-5.6-luna',
      'מאוזן': 'gpt-5.6-terra',
      'מעמיק': 'gpt-5.5',
      'ברירת מחדל': '',
    }.entries) {
      await tester.tap(find.text(choice.key));
      await tester.pumpAndSettle();
      expect(selected, choice.value);
    }
  });

  testWidgets('keeps an older selection without offering unavailable models', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AgentModelField(
            strings: AppStrings.en,
            load: () async => ['gpt-5.5'],
            value: 'gpt-5.1',
            onChanged: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('gpt-5.1'), findsOneWidget);
    expect(find.text('Deep'), findsOneWidget);
    expect(find.text('Fast'), findsNothing);
    expect(find.text('Balanced'), findsNothing);
  });
}
