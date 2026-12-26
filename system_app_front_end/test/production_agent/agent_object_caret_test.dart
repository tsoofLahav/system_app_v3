import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:super_editor/super_editor.dart';
import 'package:system_app_front_end/features/documents/editor/document_editor_controller.dart';
import 'package:system_app_front_end/features/documents/editor/super_document_editor.dart';
import 'package:system_app_front_end/features/documents/rich_text/block_text_focus.dart';
import 'package:system_app_front_end/features/documents/rich_text/formatted_text_field.dart';
import '../files/info_list_insert_test.dart' show MemoryState, file, info;

void main() {
  testWidgets('agent follows object caret, chrome blur and return to body', (
    tester,
  ) async {
    final state = MemoryState();
    final chrome = FocusNode();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              Expanded(
                child: SuperDocumentEditor(
                  file: file,
                  state: state,
                  embeds: const [info],
                ),
              ),
              TextButton(
                focusNode: chrome,
                onPressed: () {},
                child: const Text('Chrome'),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    final finder = find.byType(FormattedTextField);
    await tester.tap(finder);
    await tester.pump();
    final field = tester.widget<FormattedTextField>(finder);
    // Seed two lines without dispatching network saves.
    field.controller.value = const TextEditingValue(
      text: 'Title\nFirst line\nSecond line',
      selection: TextSelection(baseOffset: 6, extentOffset: 16),
    );
    BlockTextFocusRegistry.capturePendingMark();
    expect(
      DocumentEditorRegistry.captureMarkedTextForAgent()?.text,
      'First line',
    );
    field.controller.selection = const TextSelection.collapsed(offset: 20);
    expect(
      DocumentEditorRegistry.captureMarkedTextForAgent()?.text,
      'Second line',
    );
    chrome.requestFocus();
    await tester.pump();
    await tester.pump();
    expect(
      DocumentEditorRegistry.captureMarkedTextForAgent()?.text,
      'Second line',
    );

    // Return to the document: the old inner target must no longer win.
    final surface = tester.widget<SuperEditor>(find.byType(SuperEditor));
    surface.focusNode!.requestFocus();
    await tester.pump();
    expect(BlockTextFocusRegistry.textForAgent((_) => true), isNull);

    // Re-entering the object updates the target; an empty line has no hint.
    field.focusNode!.requestFocus();
    await tester.pump();
    field.controller.value = const TextEditingValue(
      text: 'Title\n',
      selection: TextSelection.collapsed(offset: 6),
    );
    expect(DocumentEditorRegistry.captureMarkedTextForAgent(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    BlockTextFocusRegistry.abandonStashedFocus();
    chrome.dispose();
    state.dispose();
  });
  testWidgets('moving between object fields replaces the old target', (
    tester,
  ) async {
    final first = TextEditingController(text: 'First field');
    final second = TextEditingController(text: 'Second field');
    final firstFocus = FocusNode();
    final secondFocus = FocusNode();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              FormattedTextField(
                style: const TextStyle(fontSize: 14),
                controller: first,
                focusNode: firstFocus,
              ),
              FormattedTextField(
                style: const TextStyle(fontSize: 14),
                controller: second,
                focusNode: secondFocus,
              ),
            ],
          ),
        ),
      ),
    );
    firstFocus.requestFocus();
    await tester.pump();
    first.selection = const TextSelection(baseOffset: 0, extentOffset: 5);
    BlockTextFocusRegistry.capturePendingMark();
    expect(BlockTextFocusRegistry.textForAgent((_) => true), 'First');
    secondFocus.requestFocus();
    await tester.pump();
    second.selection = const TextSelection.collapsed(offset: 3);
    expect(BlockTextFocusRegistry.textForAgent((_) => true), 'Second field');
    expect(first.selection.isCollapsed, isTrue);
    expect(BlockTextFocusRegistry.textForAgent((n) => n == firstFocus), isNull);
    BlockTextFocusRegistry.releaseLiveMark(preserveAgentTarget: true);
    DocumentEditorRegistry.register(
      DocumentEditorController(
        fileId: 99,
        insertAtBlock: (_) async {},
        focusBlock: (_) {},
        flushPendingChanges: () async {},
      ),
    );
    DocumentEditorRegistry.unregister(99);
    expect(BlockTextFocusRegistry.textForAgent((_) => true), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    BlockTextFocusRegistry.abandonStashedFocus();
    first.dispose();
    second.dispose();
    firstFocus.dispose();
    secondFocus.dispose();
  });
}
