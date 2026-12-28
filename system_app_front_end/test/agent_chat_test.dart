import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:system_app_front_end/app/app_state.dart';
import 'package:system_app_front_end/features/ai_actions/agent_chat.dart';
import 'package:system_app_front_end/features/ai_actions/ai_tool_bar.dart';
import 'package:system_app_front_end/infrastructure/http/api_service.dart';
import 'package:system_app_front_end/infrastructure/ui/app_icons.dart';

class ChatApi extends ApiService {
  final calls = <Map<String, dynamic>>[];
  @override
  Future<dynamic> get(String path) async => <dynamic>[];
  @override
  Future<dynamic> post(String path, Map<String, dynamic> body) async {
    expect(path, '/agent/chat');
    calls.add(body);
    return {'summary': 'Answer ${calls.length}', 'applied': false};
  }
}

void main() {
  testWidgets('chat remembers turns, executes explicitly and resets', (
    tester,
  ) async {
    final api = ChatApi();
    final state = AppState(api: api)..workspaceId = 1;
    addTearDown(state.dispose);
    final s = state.strings;
    await tester.pumpWidget(
      MaterialApp(
        home: AgentChatHost(
          state: state,
          child: Scaffold(body: AiToolBar(state: state)),
        ),
      ),
    );
    Future<void> press(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await press(find.byIcon(AppIcons.consult));
    await tester.enterText(find.byType(TextField), 'plan');
    await tester.pump();
    await press(find.byTooltip(s['chatSend']));
    expect(api.calls.single['apply_mode'], 'consult');
    expect(find.text('Answer 1'), findsOneWidget);
    await press(find.byTooltip(s['close']));
    await press(find.byIcon(AppIcons.consult));
    expect(find.text('Answer 1'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'refine');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(api.calls.last['apply_mode'], 'consult');
    expect(find.text('Answer 2'), findsOneWidget);
    await press(find.text(s['chatExecute']));
    await press(find.text(s['consultApplyModeReview']));
    expect(api.calls.last['apply_mode'], 'review');
    expect(api.calls.last['history'], [
      {'role': 'user', 'content': 'plan'},
      {'role': 'assistant', 'content': 'Answer 1'},
      {'role': 'user', 'content': 'refine'},
      {'role': 'assistant', 'content': 'Answer 2'},
    ]);
    await press(find.byTooltip(s['chatNew']));
    expect(find.text('Answer 1'), findsNothing);
    await press(find.byTooltip(s['close']));
    await press(find.byIcon(AppIcons.more));
    expect(find.text(s['createAiAction']), findsOneWidget);
    await press(find.text(s['createAiAction']));
    expect(find.byType(TextField), findsWidgets);
    await tester.pumpWidget(const SizedBox());
  });
}
