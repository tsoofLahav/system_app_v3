import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:system_app_front_end/features/automations/automation.dart';
import 'package:system_app_front_end/app/app_state.dart';
import 'package:system_app_front_end/infrastructure/localization/app_strings.dart';
import 'package:system_app_front_end/infrastructure/http/api_service.dart';
import 'package:system_app_front_end/features/automations/input/automation_input_dialog.dart';

class _InputApi extends ApiService {
  final submissions = <Map<String, dynamic>>[];

  @override
  Future<dynamic> get(String path) async {
    expect(path, '/automations/1/input-fields');
    return {
      'steps_version': 'version-1',
      'steps': [
        {'position': 1, 'name': 'Journal'},
      ],
      'topics': [
        {'id': 10, 'name': 'Work'},
        {'id': 20, 'name': 'Home'},
      ],
    };
  }

  @override
  Future<dynamic> post(String path, Map<String, dynamic> body) async {
    expect(path, '/automations/1/submit-input');
    submissions.add(body);
    if (submissions.length == 1) throw ApiException('Connection interrupted');
    return {
      'run': {'id': 1, 'status': 'queued'},
    };
  }
}

class _InputState extends AppState {
  _InputState(ApiService api) : super(api: api);

  @override
  AppStrings get strings => AppStrings.en;

  @override
  Future<void> refreshSectionWindows({
    bool notifyIfChanged = false,
    bool full = false,
  }) async {}
}

void main() {
  testWidgets('guards exit and retries the same per-topic submission', (
    tester,
  ) async {
    final api = _InputApi();
    final state = _InputState(api);
    addTearDown(state.dispose);
    const automation = Automation(id: 1, workspaceId: 1, name: 'Journal');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => openAutomationInput(
                context: context,
                automation: automation,
                strings: state.strings,
                topics: state.allTopics,
                input: state.automationInput,
                onSubmit: state.submitComplimentaryInput,
              ),
              child: const Text('Open input task'),
            ),
          ),
        ),
      ),
    );

    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    String currentAnswer() =>
        tester.widget<EditableText>(find.byType(EditableText)).controller.text;

    await tap('Open input task');
    await tester.enterText(find.byType(EditableText), 'Work answer');
    await tap('Next');
    expect(find.text('Input for Home'), findsOneWidget);
    await tap('Cancel');
    expect(find.text('Leave without submitting?'), findsOneWidget);
    await tap('Keep editing');
    expect(find.text('Input for Home'), findsOneWidget);
    expect(api.submissions, isEmpty);
    await tap('Back');
    expect(currentAnswer(), 'Work answer');
    await tap('Next');
    await tester.enterText(find.byType(EditableText), 'Home answer');
    await tap('Submit and run');
    expect(api.submissions.single['by_step'], {
      '1': {
        'by_topic': {'10': 'Work answer', '20': 'Home answer'},
      },
    });

    await tap('Open input task');
    expect(currentAnswer(), 'Work answer');
    await tap('Next');
    expect(currentAnswer(), 'Home answer');
    await tap('Submit and run');
    expect(api.submissions[1], api.submissions[0]);
    expect(state.automationInput.retryDraft(automation.id), isNull);

    await tap('Open input task');
    await tester.enterText(find.byType(EditableText), 'Discard this');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Leave without submitting?'), findsOneWidget);
    await tap('Leave');
    expect(find.byType(EditableText), findsNothing);
    expect(api.submissions, hasLength(2));
    await tap('Open input task');
    expect(currentAnswer(), isEmpty);
  });
}
