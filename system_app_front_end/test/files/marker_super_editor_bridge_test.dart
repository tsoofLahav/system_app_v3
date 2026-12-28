import 'dart:ui' show Color;
import 'package:flutter_test/flutter_test.dart';
import 'package:super_editor/super_editor.dart';
import 'package:system_app_front_end/features/documents/model/document_text_codec.dart';
import 'package:system_app_front_end/features/documents/model/marker_super_editor_bridge.dart';
import 'package:system_app_front_end/features/documents/model/object_embed_node.dart';

void main() {
  test(
    'SE preserves overlapping size, color and emphasis across repeated saves',
    () {
      const plain = 'שלום עולם טוב';
      final text = AttributedText(plain)
        ..addAttribution(boldAttribution, const SpanRange(0, 8))
        ..addAttribution(
          const FontSizeAttribution(19.5),
          const SpanRange(2, 10),
        )
        ..addAttribution(
          const ColorAttribution(Color(0xffcc3366)),
          const SpanRange(5, 12),
        );
      var doc = MutableDocument(
        nodes: [ParagraphNode(id: Editor.createNodeId(), text: text)],
      );
      for (var pass = 0; pass < 3; pass++) {
        final stored = mutableDocumentToMarkerText(doc);
        doc = markerTextToMutableDocument(stored);
        final loaded = (doc.getNodeAt(0)! as ParagraphNode).text;
        expect(loaded.toPlainText(), plain, reason: stored);
        for (var i = 0; i < plain.length; i++) {
          expect(
            loaded.getAllAttributionsAt(i),
            text.getAllAttributionsAt(i),
            reason: '$stored @ $i',
          );
        }
      }
    },
  );

  test('color change inside a linked bold phrase preserves spaces', () {
    final text = AttributedText('one two')
      ..addAttribution(boldAttribution, const SpanRange(0, 6))
      ..addAttribution(
        LinkAttribution.fromUri(Uri.parse('https://example.com/a,b')),
        const SpanRange(0, 6),
      )
      ..addAttribution(
        const ColorAttribution(Color(0xff112233)),
        const SpanRange(4, 6),
      );
    final loaded = markerLineToAttributedText(attributedTextToMarkerLine(text));
    expect(loaded.toPlainText(), text.toPlainText());
    for (var i = 0; i < text.length; i++) {
      expect(loaded.getAllAttributionsAt(i), text.getAllAttributionsAt(i));
    }
  });

  test('agent headings and combined color survive editor saves', () {
    var raw = DocumentTextCodec.wrap(
      '## כותרת\n\n⟦color:#29866B⟧**😀שלום**⟦/color⟧ ¬word¬ ~cut~',
    );
    for (var i = 0; i < 2; i++) {
      final doc = markerTextToMutableDocument(raw);
      expect(
        doc.getNodeAt(0)!.getMetadataValue('blockType'),
        header2Attribution,
      );
      final body = (doc.getNodeAt(1) as ParagraphNode).text;
      expect(body.toPlainText(), '😀שלום word cut');
      expect(body.getAllAttributionsAt(0), contains(boldAttribution));
      expect(
        body
            .getAllAttributionsAt(2)
            .whereType<ColorAttribution>()
            .single
            .color
            .toARGB32(),
        0xff29866b,
      );
      expect(body.getAllAttributionsAt(8), contains(underlineAttribution));
      expect(
        body.getAllAttributionsAt(body.length - 1),
        contains(strikethroughAttribution),
      );
      raw = mutableDocumentToMarkerText(doc);
    }
  });

  group('marker_super_editor_bridge', () {
    test('round-trips paragraphs and info pointer', () {
      final stored =
          '${DocumentTextCodec.header}\nHello\n\n[INFO id="42"]\n\nWorld';
      final doc = markerTextToMutableDocument(stored);
      expect(doc.nodeCount, 3);
      expect(doc.getNodeAt(0), isA<ParagraphNode>());
      expect((doc.getNodeAt(0) as ParagraphNode).text.toPlainText(), 'Hello');
      expect(doc.getNodeAt(1), isA<ObjectEmbedNode>());
      final embed = doc.getNodeAt(1) as ObjectEmbedNode;
      expect(embed.objectId, 42);
      expect(embed.objectType, 'info');
      expect(embed.id, 'embed:42');
      expect(doc.getNodeAt(2), isA<ParagraphNode>());

      final out = mutableDocumentToMarkerText(doc);
      expect(out, startsWith(DocumentTextCodec.header));
      expect(out, contains('Hello'));
      expect(out, contains('[INFO id="42"]'));
      expect(out, contains('World'));
      expect(out, isNot(contains('[/INFO]')));
    });

    test(
      'round-trips markdown links on paragraphs and leaves pointers alone',
      () {
        final stored =
            '${DocumentTextCodec.header}\n'
            'See [docs](https://example.com) please\n\n'
            '[INFO id="42"]';
        final doc = markerTextToMutableDocument(stored);
        expect(doc.getNodeAt(0), isA<ParagraphNode>());
        final para = doc.getNodeAt(0) as ParagraphNode;
        expect(para.text.toPlainText(), 'See docs please');
        final linkSpans = para.text
            .getAttributionSpansByFilter((a) => a is LinkAttribution)
            .toList();
        expect(linkSpans, hasLength(1));
        expect(
          (linkSpans.first.attribution as LinkAttribution).plainTextUri,
          'https://example.com',
        );
        expect(doc.getNodeAt(1), isA<ObjectEmbedNode>());

        final out = mutableDocumentToMarkerText(doc);
        expect(out, contains('[docs](https://example.com)'));
        expect(out, contains('[INFO id="42"]'));
        expect(out, isNot(contains('[INFO](http')));
      },
    );

    test('round-trips bold italic underline and strikethrough', () {
      final bold = AttributedText('bold');
      bold.addAttribution(boldAttribution, const SpanRange(0, 3));
      final italic = AttributedText('italic');
      italic.addAttribution(italicsAttribution, const SpanRange(0, 5));
      final under = AttributedText('under');
      under.addAttribution(underlineAttribution, const SpanRange(0, 4));
      final strike = AttributedText('strike');
      strike.addAttribution(strikethroughAttribution, const SpanRange(0, 5));

      expect(attributedTextToMarkerLine(bold), '**bold**');
      expect(attributedTextToMarkerLine(italic), '*italic*');
      expect(attributedTextToMarkerLine(under), '¬under¬');
      expect(attributedTextToMarkerLine(strike), '~strike~');

      for (final sample in [bold, italic, under, strike]) {
        final encoded = attributedTextToMarkerLine(sample);
        final decoded = markerLineToAttributedText(encoded);
        expect(decoded.toPlainText(), sample.toPlainText());
        expect(
          decoded
              .getAttributionSpansByFilter(
                (a) => sample.getAllAttributionsAt(0).contains(a),
              )
              .length,
          greaterThan(0),
        );
      }
    });

    test('round-trips bullet list fence via ListItemNodes', () {
      final stored =
          '''
${DocumentTextCodec.header}
Intro

[BULLET_LIST]
- one
- two
[/BULLET_LIST]

Outro''';
      final doc = markerTextToMutableDocument(stored);
      expect(doc.getNodeAt(0), isA<ParagraphNode>());
      expect(doc.getNodeAt(1), isA<ListItemNode>());
      expect(doc.getNodeAt(2), isA<ListItemNode>());
      expect(doc.getNodeAt(3), isA<ParagraphNode>());

      final out = mutableDocumentToMarkerText(doc);
      expect(out, contains('[BULLET_LIST]'));
      expect(out, contains('- one'));
      expect(out, contains('- two'));
      expect(out, contains('[/BULLET_LIST]'));
      expect(out, contains('Intro'));
      expect(out, contains('Outro'));
    });

    test('loads table pointer as ObjectEmbedNode', () {
      final stored = '${DocumentTextCodec.header}\n[TABLE id="9"]\n\nAfter';
      final doc = markerTextToMutableDocument(stored);
      expect(doc.getNodeAt(0), isA<ObjectEmbedNode>());
      final embed = doc.getNodeAt(0) as ObjectEmbedNode;
      expect(embed.objectType, 'table');
      expect(embed.objectId, 9);
    });

    test('loads legacy table fence as LegacyTableFenceNode', () {
      final stored =
          '${DocumentTextCodec.header}\n[TABLE]\nA\tB\n1\t2\n[/TABLE]';
      final doc = markerTextToMutableDocument(stored);
      expect(doc.getNodeAt(0), isA<LegacyTableFenceNode>());
      expect(documentHasLegacyTableFences(doc), isTrue);
      final fence = doc.getNodeAt(0) as LegacyTableFenceNode;
      expect(fence.rows.first, ['A', 'B']);
    });

    test('markerGapIndexForNodeIndex collapses list items', () {
      final doc = MutableDocument(
        nodes: [
          ParagraphNode(id: 'p', text: AttributedText('Hi')),
          ListItemNode.unordered(id: 'l1', text: AttributedText('a')),
          ListItemNode.unordered(id: 'l2', text: AttributedText('b')),
          ParagraphNode(id: 'q', text: AttributedText('Bye')),
        ],
      );
      expect(markerGapIndexForNodeIndex(doc, 0), 0);
      expect(markerGapIndexForNodeIndex(doc, 1), 1); // before list fence
      expect(
        markerGapIndexForNodeIndex(doc, 3),
        2,
      ); // after list (= before Bye)
      expect(markerGapIndexForNodeIndex(doc, 4), 3); // end
    });

    test('a gap the user left beside an object is kept', () {
      final doc = MutableDocument(
        nodes: [
          ParagraphNode(id: 'a', text: AttributedText('Hi')),
          ParagraphNode(id: 'empty', text: AttributedText()),
          ObjectEmbedNode(
            id: ObjectEmbedNode.idFor(1),
            objectId: 1,
            objectType: 'info',
          ),
          ParagraphNode(id: 'empty2', text: AttributedText()),
          ParagraphNode(id: 'b', text: AttributedText('Bye')),
        ],
      );
      final body = DocumentTextCodec.stripHeader(
        mutableDocumentToMarkerText(doc),
      );

      expect(
        body,
        'Hi\n\n[SPACER n="1"]\n\n[INFO id="1"]\n\n[SPACER n="1"]\n\nBye',
      );
    });

    test('SPACER n expands to that many empty paragraphs', () {
      // Agent apply used to merge two blanks into n="2"; load must not
      // collapse that back to a single empty line.
      final stored = '${DocumentTextCodec.header}\nA\n\n[SPACER n="2"]\n\nB';
      final doc = markerTextToMutableDocument(stored);
      expect(doc.nodeCount, 4);
      expect((doc.getNodeAt(0) as ParagraphNode).text.toPlainText(), 'A');
      expect((doc.getNodeAt(1) as ParagraphNode).text.toPlainText(), '');
      expect((doc.getNodeAt(2) as ParagraphNode).text.toPlainText(), '');
      expect((doc.getNodeAt(3) as ParagraphNode).text.toPlainText(), 'B');

      final out = DocumentTextCodec.stripHeader(
        mutableDocumentToMarkerText(doc),
      );
      expect(out, 'A\n\n[SPACER n="1"]\n\n[SPACER n="1"]\n\nB');
    });

    test('blank lines at the end of a file survive the save', () {
      // Otherwise an object inserted down there lands under the last text:
      // the caret sits past parts the stored file no longer has.
      final doc = MutableDocument(
        nodes: [
          ParagraphNode(id: 'a', text: AttributedText('Hi')),
          ParagraphNode(id: 'e1', text: AttributedText()),
          ParagraphNode(id: 'e2', text: AttributedText()),
        ],
      );
      final body = DocumentTextCodec.stripHeader(
        mutableDocumentToMarkerText(doc),
      );

      expect(body.split('\n\n'), hasLength(3));
      expect(markerGapIndexForNodeIndex(doc, doc.nodeCount), 3);
    });

    test('a file of authored blank paragraphs keeps them', () {
      final doc = MutableDocument(
        nodes: [
          ParagraphNode(id: 'e1', text: AttributedText()),
          ParagraphNode(id: 'e2', text: AttributedText()),
        ],
      );

      expect(
        DocumentTextCodec.stripHeader(mutableDocumentToMarkerText(doc)),
        '[SPACER n="1"]\n\n[SPACER n="1"]',
      );
    });
  });
}
