import 'package:flutter_test/flutter_test.dart';
import 'package:super_editor/super_editor.dart';
import 'package:system_app_front_end/features/documents/editor/file_body_editor.dart';

void main() {
  test('typing a dotted word followed by space keeps it plain', () {
    const typed = 'example.com ';
    final document = MutableDocument(
      nodes: [ParagraphNode(id: 'p', text: AttributedText())],
    );
    final editor = createFileBodyEditor(document, MutableDocumentComposer());
    editor.execute([
      ChangeSelectionRequest(
        DocumentSelection.collapsed(
          position: const DocumentPosition(
            nodeId: 'p',
            nodePosition: TextNodePosition(offset: 0),
          ),
        ),
        SelectionChangeType.placeCaret,
        SelectionReason.userInteraction,
      ),
    ]);

    for (final character in typed.split('')) {
      editor.execute([
        InsertStyledTextAtCaretRequest(AttributedText(character)),
      ]);
    }

    final text = (document.getNodeAt(0) as ParagraphNode).text;
    expect(text.toPlainText(), typed);
    for (var offset = 0; offset < typed.length; offset++) {
      expect(
        text.getAllAttributionsAt(offset).whereType<LinkAttribution>(),
        isEmpty,
      );
    }
  });

  test('multiline paste keeps URLs plain and preserves existing links', () {
    const url = 'https://example.com';
    final link = LinkAttribution.fromUri(Uri.parse(url));
    final text = AttributedText('linked tail');
    text.addAttribution(link, const SpanRange(0, 5));
    final document = MutableDocument(
      nodes: [ParagraphNode(id: 'p', text: text)],
    );
    final editor = createFileBodyEditor(document, MutableDocumentComposer());

    editor.execute([
      PasteEditorRequest(
        content: ' $url\nwww.example.com',
        pastePosition: const DocumentPosition(
          nodeId: 'p',
          nodePosition: TextNodePosition(offset: 7),
        ),
      ),
    ]);

    final first = (document.getNodeAt(0) as ParagraphNode).text;
    final second = (document.getNodeAt(1) as ParagraphNode).text;
    final tail = (document.getNodeAt(2) as ParagraphNode).text;
    expect(first.toPlainText(), 'linked  $url');
    expect(first.getAllAttributionsAt(0), contains(link));
    expect(first.getAllAttributionsAt(8), isEmpty);
    expect(second.toPlainText(), 'www.example.com');
    expect(second.getAllAttributionsAt(0), isEmpty);
    expect(tail.toPlainText(), 'tail');
  });
}
