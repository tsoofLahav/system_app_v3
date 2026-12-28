import 'package:flutter/material.dart';
import 'package:system_app_front_end/infrastructure/ui/glass_surface.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:system_app_front_end/app/shell/app_bottom_bar.dart';
import 'package:system_app_front_end/features/ai_actions/chat_message_text.dart';
import 'package:system_app_front_end/features/system_guide/production_page.dart';
import 'package:system_app_front_end/infrastructure/ui/windows/window_frame.dart';
import 'package:system_app_front_end/app/shell/scrollable_toolbar_row.dart';
import 'package:system_app_front_end/app/app_state.dart';
import 'package:system_app_front_end/features/ai_actions/agent_chat.dart';
import 'package:system_app_front_end/features/ai_actions/ai_tool_bar.dart';
import 'package:system_app_front_end/infrastructure/http/api_service.dart';
import 'package:system_app_front_end/infrastructure/ui/app_icons.dart';

class ChatApi extends ApiService {
  final calls = <Map<String, dynamic>>[];
  String style = '';
  @override
  Future<dynamic> get(String path) async => path == '/system-guide/production'
      ? {
          'chat': {
            'text': style,
            'revision': style.isEmpty ? 0 : 1,
            'fixed': 'Chat',
          },
          'fixed': 'Exec',
          'text': 'original',
          'revision': 1,
        }
      : <dynamic>[];
  @override
  Future<dynamic> patch(String path, Map<String, dynamic> data) async {
    expect(data['kind'], 'chat');
    style = data['text'];
    return {'text': style, 'revision': 1};
  }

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
    expect(find.byIcon(AppIcons.restartChat), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(WindowFrame),
        matching: find.byType(GlassSurface),
      ),
      findsOneWidget,
    );
    expect(find.text(s['chatDirect']), findsNothing);
    final input = tester.getRect(find.byType(TextField));
    final mode = tester.getCenter(find.text(s['chatDiscuss']));
    expect(mode.dy, greaterThan(input.bottom));
    expect(mode.dx, inInclusiveRange(input.left, input.right));
    await tester.enterText(find.byType(TextField), 'plan');
    await tester.pump();
    await press(find.byTooltip(s['chatSend']));
    expect(api.calls.single['apply_mode'], 'consult');
    expect(find.text('Answer 1', findRichText: true), findsOneWidget);
    await press(find.byTooltip(s['close']));
    await press(find.byIcon(AppIcons.consult));
    expect(find.text('Answer 1', findRichText: true), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'refine');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(api.calls.last['apply_mode'], 'consult');
    expect(find.text('Answer 2', findRichText: true), findsOneWidget);
    await press(find.text(s['chatExecute']));
    expect(api.calls, hasLength(2));
    expect(find.text(s['chatReview']), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(api.calls, hasLength(2));
    await tester.enterText(find.byType(TextField), 'write the outline');
    await tester.pump();
    await press(find.byTooltip(s['chatSend']));
    expect(api.calls.last['prompt'], 'write the outline');
    expect(api.calls.last['apply_mode'], 'review');
    expect(api.calls.last['history'], [
      {'role': 'user', 'content': 'plan'},
      {'role': 'assistant', 'content': 'Answer 1'},
      {'role': 'user', 'content': 'refine'},
      {'role': 'assistant', 'content': 'Answer 2'},
    ]);
    await press(find.text(s['chatExecute']));
    await press(find.text(s['chatDirect']));
    expect(api.calls, hasLength(3));
    await tester.enterText(find.byType(TextField), 'apply now');
    await tester.pump();
    await press(find.byTooltip(s['chatSend']));
    expect(api.calls.last['apply_mode'], 'direct_apply');
    await press(find.byTooltip(s['chatNew']));
    expect(find.text('Answer 1', findRichText: true), findsNothing);
    await press(find.byTooltip(s['close']));
    await press(find.byIcon(AppIcons.more));
    expect(find.text(s['createAiAction']), findsOneWidget);
    await press(find.text(s['createAiAction']));
    expect(find.byType(TextField), findsWidgets);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('settings and production page share chat preferences', (
    tester,
  ) async {
    final api = ChatApi();
    final state = AppState(api: api)..workspaceId = 1;
    addTearDown(state.dispose);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1220, 820);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) =>
            Directionality(textDirection: TextDirection.rtl, child: child!),
        home: AgentChatHost(
          state: state,
          child: Scaffold(
            body: Stack(
              children: [
                Positioned.fill(child: ProductionPage(state)),
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  child: AppBottomBar(state: state),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(AppIcons.consult));
    await tester.pumpAndSettle();
    for (final width in [1220.0, 360.0, 950.0]) {
      tester.view.physicalSize = Size(width, 820);
      await tester.pumpAndSettle();
      final panel = tester.getRect(find.byType(WindowFrame));
      final toolbar = tester.getRect(find.byType(ScrollableToolbarRow));
      expect(
        panel.overlaps(toolbar),
        false,
        reason: 'width=$width, $panel vs $toolbar',
      );
      expect(toolbar.width, greaterThan(0));
    }
    await tester.tap(find.byTooltip(state.strings['chatSettings']));
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('chat-style')).last;
    await tester.enterText(field, 'short replies');
    await tester.pumpAndSettle();
    await tester.tap(find.text(state.strings['save']).last);
    await tester.pumpAndSettle();
    expect(api.style, 'short replies');
    await tester.tap(find.text(state.strings['close']).last);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('chat-style')))
          .controller!
          .text,
      'short replies',
    );
    expect(state.guide.preferences.execution.editor.text, 'original');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Markdown renders without document markers', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: ChatMessageText('### כותרת\n\n- **הדגשה**')),
      ),
    );
    final text = tester
        .widget<SelectableText>(find.byType(SelectableText))
        .textSpan!
        .toPlainText();
    expect(text, 'כותרת\n\n• הדגשה');
  });
}
