import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:system_app_front_end/app/app_state.dart';
import 'package:system_app_front_end/features/documents/rich_text/dialog_formatted_field.dart';
import 'package:system_app_front_end/features/documents/rich_text/formatted_text_field.dart';
import 'package:system_app_front_end/app/shortcuts/app_shortcuts.dart';

void main() {
  testWidgets('Command V pastes once in a prompt dialog over the shell', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    String? clipboard;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData')
          clipboard = (call.arguments as Map)['text'] as String;
        if (call.method == 'Clipboard.getData') return {'text': clipboard};
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final state = AppState();
    final controller = TextEditingController();
    await tester.pumpWidget(
      MaterialApp(
        home: AppShortcutsScope(
          state: state,
          child: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => AlertDialog(
                    content: DialogFormattedField(
                      controller: controller,
                      strings: state.strings,
                      maxLines: 8,
                    ),
                  ),
                ),
                child: const Text('Prompt'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Prompt'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FormattedTextField));
    await tester.pump();
    await Clipboard.setData(const ClipboardData(text: 'first\nsecond'));
    Future<void> paste() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pumpAndSettle();
    }

    await paste();
    expect(controller.text, 'first\nsecond');
    await paste();
    expect(controller.text, 'first\nsecondfirst\nsecond');
    controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: controller.text.length,
    );
    await paste();
    expect(controller.text, 'first\nsecond');
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
    state.dispose();
    debugDefaultTargetPlatformOverride = null;
  });
}
