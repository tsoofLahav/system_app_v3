/// Marker-text (v4) ↔ Super Editor [MutableDocument] bridge.
///
/// Disk SoT stays marker text; Super Editor is the runtime editing surface.
library;

import 'dart:ui' show Color;
import 'package:flutter/foundation.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:super_editor/super_editor.dart';

import '../rich_text/list_text_parse.dart';
import 'document_text_codec.dart';
import 'text_direction_marker.dart';
import 'object_embed_node.dart';

/// Convert wrapped or bare editor text into a Super Editor document.
MutableDocument markerTextToMutableDocument(String? raw) {
  final body = DocumentTextCodec.stripHeader(raw ?? '');
  if (body.isEmpty) {
    return MutableDocument(
      nodes: [ParagraphNode(id: Editor.createNodeId(), text: AttributedText())],
    );
  }

  final nodes = <DocumentNode>[];
  final parts = body.split('\n\n');
  for (final rawPart in parts) {
    final direction = TextDirectionMarker.direction(rawPart);
    final part = TextDirectionMarker.strip(rawPart);
    final trimmed = part.trim();
    final info = DocumentTextCodec.classifyTopLevel(trimmed);
    switch (info.kind) {
      case MarkerPartKind.embed:
        final oid = info.objectId ?? 0;
        nodes.add(
          ObjectEmbedNode(
            id: ObjectEmbedNode.idFor(oid),
            objectId: oid,
            objectType: info.objectType ?? 'embed',
          ),
        );
      case MarkerPartKind.spacer:
        // Agent apply may merge consecutive blanks into `[SPACER n="N"]`;
        // expand N empty paragraphs so gaps survive Finish / reload.
        final n = (info.spacerCount ?? 1).clamp(1, 12);
        for (var i = 0; i < n; i++) {
          nodes.add(
            ParagraphNode(id: Editor.createNodeId(), text: AttributedText()),
          );
        }
      case MarkerPartKind.bulletList:
        nodes.addAll(
          listItemsFromMarkerBody(info.listBody ?? '', ordered: false),
        );
      case MarkerPartKind.orderedList:
        nodes.addAll(
          listItemsFromMarkerBody(info.listBody ?? '', ordered: true),
        );
      case MarkerPartKind.table:
        // Legacy structure fence — caller migrates to a table object.
        nodes.add(
          LegacyTableFenceNode(
            id: Editor.createNodeId(),
            rows: _parseTableRows(info.tableBody ?? ''),
          ),
        );
      case MarkerPartKind.heading:
        final heading = DocumentTextCodec.headingRe.firstMatch(trimmed);
        final level = (info.headingLevel ?? heading?.group(1)?.length ?? 1)
            .clamp(1, 6);
        final text = heading?.group(2) ?? '';
        nodes.add(
          ParagraphNode(
            id: Editor.createNodeId(),
            text: markerLineToAttributedText(text),
            metadata: {
              'blockType': _headerAttribution(level),
              if (direction != null) 'writingDirection': direction,
            },
          ),
        );
      case MarkerPartKind.paragraph:
        nodes.add(
          ParagraphNode(
            id: Editor.createNodeId(),
            text: markerLineToAttributedText(part),
            metadata: {if (direction != null) 'writingDirection': direction},
          ),
        );
    }
  }

  if (nodes.isEmpty) {
    nodes.add(ParagraphNode(id: Editor.createNodeId(), text: AttributedText()));
  }
  // File ending on an embed needs a writable paragraph below (Enter-to-exit).
  if (nodes.last is ObjectEmbedNode) {
    nodes.add(ParagraphNode(id: Editor.createNodeId(), text: AttributedText()));
  }
  return MutableDocument(nodes: nodes);
}

/// Serialize a Super Editor document to wrapped v4 marker text.
String mutableDocumentToMarkerText(Document document) {
  final lines = <String>[];
  var i = 0;
  final nodeCount = document.nodeCount;

  while (i < nodeCount) {
    final node = document.getNodeAt(i);
    if (node == null) {
      i++;
      continue;
    }

    if (node is ObjectEmbedNode) {
      lines.add(DocumentTextCodec.pointerLine(node.objectId, node.objectType));
      i++;
      continue;
    }

    if (node is LegacyTableFenceNode) {
      final rowLines = [
        for (final row in node.rows) row.map(_escapeCell).join('\t'),
      ];
      if (rowLines.isNotEmpty) {
        lines.add('[TABLE]\n${rowLines.join('\n')}\n[/TABLE]');
      }
      i++;
      continue;
    }

    if (node is ListItemNode) {
      final ordered = node.type == ListItemType.ordered;
      final items = <ListItemNode>[node];
      var j = i + 1;
      while (j < nodeCount) {
        final next = document.getNodeAt(j);
        if (next is! ListItemNode) break;
        if ((next.type == ListItemType.ordered) != ordered) break;
        items.add(next);
        j++;
      }
      final tag = ordered ? 'ORDERED_LIST' : 'BULLET_LIST';
      final body = [
        for (var k = 0; k < items.length; k++)
          listItemClipboardLine(
            items[k],
            k,
            ordered: ordered,
            includeDirection: true,
          ),
      ].join('\n');
      if (body.isNotEmpty) {
        lines.add('[$tag]\n$body\n[/$tag]');
      }
      i = j;
      continue;
    }

    if (node is ParagraphNode) {
      final blockType = node.getMetadataValue('blockType');
      final level = _headingLevel(blockType);
      final text = attributedTextToMarkerLine(node.text);
      final direction = node.getMetadataValue('writingDirection');
      String encode(String value) =>
          TextDirectionMarker.encode(value, direction);
      if (level != null) {
        lines.add(encode('${'#' * level} $text'));
      } else if (text.isEmpty) {
        // Keep authored empty paragraphs, including leading ones. A lone
        // initial empty paragraph is the canonical new-document sentinel.
        if (direction != null) {
          lines.add(encode(''));
        } else if (nodeCount > 1) {
          lines.add('[SPACER n="1"]');
        }
      } else {
        // Two soft breaks contain an authored blank line. Bare double
        // newlines delimit marker blocks, so make that blank explicit.
        final parts = text.split('\n\n');
        for (var j = 0; j < parts.length; j++) {
          if (j > 0) lines.add('[SPACER n="1"]');
          lines.add(
            parts[j].isEmpty
                ? (direction == null ? '[SPACER n="1"]' : encode(''))
                : encode(parts[j]),
          );
        }
      }
      i++;
      continue;
    }

    // Unknown node types — skip.
    i++;
  }

  if (lines.isEmpty) return DocumentTextCodec.empty();
  return DocumentTextCodec.wrap(lines.join('\n\n'));
}

/// Map a Super Editor node index to a top-level marker-part insert gap.
///
/// Consecutive [ListItemNode]s of the same type collapse to one fence part.
int markerGapIndexForNodeIndex(Document document, int nodeIndex) {
  var gap = 0;
  var i = 0;
  final n = document.nodeCount;
  final target = nodeIndex.clamp(0, n);
  while (i < target) {
    final node = document.getNodeAt(i);
    if (node == null) {
      i++;
      continue;
    }
    if (node is ListItemNode) {
      final ordered = node.type == ListItemType.ordered;
      var j = i + 1;
      while (j < n) {
        final next = document.getNodeAt(j);
        if (next is! ListItemNode) break;
        if ((next.type == ListItemType.ordered) != ordered) break;
        j++;
      }
      gap++;
      i = j;
      continue;
    }
    gap++;
    i++;
  }
  return gap;
}

/// True when [document] still contains unmigrated table fences.
bool documentHasLegacyTableFences(Document document) {
  for (var i = 0; i < document.nodeCount; i++) {
    if (document.getNodeAt(i) is LegacyTableFenceNode) return true;
  }
  return false;
}

List<LegacyTableFenceNode> legacyTableFencesIn(Document document) {
  final out = <LegacyTableFenceNode>[];
  for (var i = 0; i < document.nodeCount; i++) {
    final n = document.getNodeAt(i);
    if (n is LegacyTableFenceNode) out.add(n);
  }
  return out;
}

NamedAttribution _headerAttribution(int level) => switch (level) {
  1 => header1Attribution,
  2 => header2Attribution,
  3 => header3Attribution,
  4 => header4Attribution,
  5 => header5Attribution,
  _ => header6Attribution,
};

int? _headingLevel(Object? blockType) {
  if (blockType == header1Attribution) return 1;
  if (blockType == header2Attribution) return 2;
  if (blockType == header3Attribution) return 3;
  if (blockType == header4Attribution) return 4;
  if (blockType == header5Attribution) return 5;
  if (blockType == header6Attribution) return 6;
  return null;
}

List<ListItemNode> listItemsFromClipboard(String raw) {
  final ordered = clipboardLooksLikeOrderedList(raw);
  return listItemsFromMarkerBody(
    clipboardListAsMarkerBody(raw, ordered: ordered),
    ordered: ordered,
  );
}

List<ListItemNode> listItemsFromPlainLines(
  List<String> lines, {
  bool ordered = false,
}) {
  if (lines.isEmpty) {
    return listItemsFromMarkerBody('', ordered: ordered);
  }
  final body = [
    for (var i = 0; i < lines.length; i++)
      ordered ? '${i + 1}. ${lines[i]}' : '- ${lines[i]}',
  ].join('\n');
  return listItemsFromMarkerBody(body, ordered: ordered);
}

List<ListItemNode> listItemsFromMarkerBody(
  String body, {
  required bool ordered,
}) {
  final items = <ListItemNode>[];
  final itemRe = ordered
      ? RegExp(r'^(\s*)\d+[\.\)]\s+(.*)$')
      : RegExp(r'^(\s*)[-*]\s+(.*)$');
  for (final line in body.split('\n')) {
    final m = itemRe.firstMatch(line);
    if (m == null) continue;
    final spaces = m.group(1)?.length ?? 0;
    final rawText = m.group(2) ?? '';
    final text = TextDirectionMarker.strip(rawText);
    final direction = TextDirectionMarker.direction(rawText);
    items.add(
      ordered
          ? ListItemNode.ordered(
              id: Editor.createNodeId(),
              text: markerLineToAttributedText(text),
              indent: spaces ~/ 2,
              metadata: {if (direction != null) 'writingDirection': direction},
            )
          : ListItemNode.unordered(
              id: Editor.createNodeId(),
              text: markerLineToAttributedText(text),
              indent: spaces ~/ 2,
              metadata: {if (direction != null) 'writingDirection': direction},
            ),
    );
  }
  if (items.isEmpty) {
    items.add(
      ordered
          ? ListItemNode.ordered(
              id: Editor.createNodeId(),
              text: AttributedText(),
            )
          : ListItemNode.unordered(
              id: Editor.createNodeId(),
              text: AttributedText(),
            ),
    );
  }
  return items;
}

String listItemClipboardLine(
  ListItemNode item,
  int index, {
  required bool ordered,
  bool includeDirection = false,
}) {
  final indent = '  ' * item.indent;
  final text = TextDirectionMarker.encode(
    attributedTextToMarkerLine(item.text),
    includeDirection ? item.getMetadataValue('writingDirection') : null,
  );
  if (ordered) return '$indent${index + 1}. $text';
  return '$indent- $text';
}

/// Encode style + link attributions for a paragraph / list / heading line.
///
/// Bold / italic / underline / strikethrough / links use Super Editor markdown
/// (`**` / `*` / `¬` / `~` / `[text](url)`). Colour is stored in explicit RGB runs.
String attributedTextToMarkerLine(AttributedText text) {
  final plain = text.toPlainText();
  if (plain.isEmpty) return plain;
  // The package markdown serializer inserts hard-break spaces and its inline
  // reader drops those breaks. Encode each physical line independently so
  // newline characters remain literal and style spans close on each line.
  var offset = 0;
  return plain
      .split('\n')
      .map((line) {
        final encoded = line.isEmpty
            ? ''
            : _styledLine(text.copyText(offset, offset + line.length));
        offset += line.length + 1;
        return encoded;
      })
      .join('\n');
}

const _emphasis = {
  'b': boldAttribution,
  'i': italicsAttribution,
  'u': underlineAttribution,
  's': strikethroughAttribution,
};

// Markdown delimiters cannot reliably reopen in the middle of a word or
// close after whitespace. Keep exact runs when a size or color cuts a span.
String _styledLine(AttributedText text) {
  final plain = text.toPlainText();
  final output = StringBuffer();
  var start = 0;
  var active = text.getAllAttributionsAt(0);
  var styled = false;
  for (var i = 1; i <= text.length; i++) {
    final next = i == text.length
        ? <Attribution>{}
        : text.getAllAttributionsAt(i);
    if (i < text.length && setEquals(active, next)) continue;
    final value = plain.substring(start, i);
    final color = active.whereType<ColorAttribution>().firstOrNull?.color;
    final size = active.whereType<FontSizeAttribution>().firstOrNull?.fontSize;
    final link = active.whereType<LinkAttribution>().firstOrNull;
    final hex = color == null
        ? null
        : (color.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0');
    styled |= size != null || color != null;
    final codes = [
      for (final entry in _emphasis.entries)
        if (active.contains(entry.value)) entry.key,
      if (size != null) 'size=$size',
      if (hex != null) '#$hex',
      if (link != null) 'url=${Uri.encodeComponent(link.plainTextUri)}',
    ];
    if (codes.isEmpty) {
      output.write(value);
    } else if (hex != null &&
        codes.length == 1 &&
        !value.contains(RegExp(r'[*~¬\[]'))) {
      output.write('⟦color:#$hex⟧$value⟦/color⟧');
    } else {
      output.write('⟦style:${codes.join(",")}⟧$value⟦/style⟧');
    }
    start = i;
    active = next;
  }
  return styled ? output.toString() : text.toMarkdown();
}

final _styleRun = RegExp(
  r'⟦color:#([0-9a-fA-F]{6})⟧(.+?)⟦/color⟧|⟦style:([^⟧]+)⟧(.+?)⟦/style⟧',
);

AttributedText _readRun(String codes, String value) {
  final run = AttributedText(value);
  for (final code in codes.split(',')) {
    Attribution? attr = _emphasis[code];
    if (code.startsWith('size=')) {
      final size = double.tryParse(code.substring(5));
      if (size != null && size.isFinite && size > 0)
        attr = FontSizeAttribution(size);
    } else if (RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(code)) {
      attr = ColorAttribution(
        Color(int.parse('ff${code.substring(1)}', radix: 16)),
      );
    } else if (code.startsWith('url=')) {
      try {
        final url = Uri.decodeComponent(code.substring(4));
        final uri = Uri.tryParse(url);
        attr = uri == null
            ? LinkAttribution(url)
            : LinkAttribution.fromUri(uri);
      } on FormatException {
        continue;
      }
    }
    if (attr != null) run.addAttribution(attr, SpanRange(0, value.length - 1));
  }
  return run;
}

AttributedText _parseStyledLine(String line) {
  AttributedText parse(String value) => parseInlineMarkdown(
    value,
    inlineMarkdownSyntaxes: [
      _SpacedStrikethroughSyntax(),
      ...defaultSuperEditorInlineSyntaxes,
    ],
  );
  final matches = _styleRun.allMatches(line);
  if (matches.isEmpty) return parse(line);
  var result = AttributedText();
  int start = 0;
  for (final match in matches) {
    if (match.start > start) {
      result = result.copyAndAppend(parse(line.substring(start, match.start)));
    }
    if (match[3] != null) {
      result = result.copyAndAppend(_readRun(match[3]!, match[4]!));
      start = match.end;
      continue;
    }
    final run = parse(match[2]!);
    if (run.length > 0) {
      run.addAttribution(
        ColorAttribution(Color(int.parse('ff${match[1]}', radix: 16))),
        SpanRange(0, run.length - 1),
      );
      result = result.copyAndAppend(run);
    }
    start = match.end;
  }
  if (start < line.length) {
    result = result.copyAndAppend(parse(line.substring(start)));
  }
  return result;
}

/// Parse marker-line styles back into [AttributedText].
AttributedText markerLineToAttributedText(String line) {
  if (line.isEmpty) return AttributedText();
  var result = AttributedText();
  final lines = line.split('\n');
  for (var i = 0; i < lines.length; i++) {
    if (i > 0) result = result.copyAndAppend(AttributedText('\n'));
    result = result.copyAndAppend(_parseStyledLine(lines[i]));
  }
  return result;
}

/// The serializer may enclose selected edge spaces in ~...~. CommonMark's
/// delimiter-flanking rules reject that output. Accept this storage form while
/// leaving ordinary valid Markdown (and escapes/code) to the standard parser.
class _SpacedStrikethroughSyntax extends md.InlineSyntax {
  _SpacedStrikethroughSyntax()
    : super(r'(~{1,2})(?!~)((?:[ \t][^~\n]*|[^~\n]*[ \t]))\1(?!~)');

  @override
  bool onMatch(md.InlineParser parser, Match match) {
    final inner = match[2]!;
    parser.addNode(
      md.Element('del', md.InlineParser(inner, parser.document).parse()),
    );
    return true;
  }
}

String listItemClipboardPrefix({required bool ordered, required int index}) {
  if (ordered) return '${index + 1}. ';
  return '- ';
}

List<List<String>> _parseTableRows(String body) {
  final rows = <List<String>>[];
  for (final line in body.split('\n')) {
    if (line.trim().isEmpty) continue;
    rows.add([
      for (final cell in line.split('\t'))
        cell.replaceAll(r'\t', '\t').replaceAll(r'\\', r'\'),
    ]);
  }
  if (rows.isEmpty) {
    rows.add(['', '']);
  }
  return rows;
}

String _escapeCell(String text) =>
    text.replaceAll(r'\', r'\\').replaceAll('\t', r'\t');

/// Temporary node for unmigrated `[TABLE]…[/TABLE]` fences.
@immutable
class LegacyTableFenceNode extends BlockNode {
  LegacyTableFenceNode({required this.id, required this.rows, super.metadata}) {
    initAddToMetadata({
      'blockType': const NamedAttribution('legacyTableFence'),
    });
  }

  @override
  final String id;
  final List<List<String>> rows;

  @override
  String? copyContent(NodeSelection selection) => null;

  @override
  bool hasEquivalentContent(DocumentNode other) =>
      other is LegacyTableFenceNode && listEquals(other.rows, rows);

  @override
  DocumentNode copyWithAddedMetadata(Map<String, dynamic> newProperties) {
    return LegacyTableFenceNode(
      id: id,
      rows: rows,
      metadata: {...metadata, ...newProperties},
    );
  }

  @override
  DocumentNode copyAndReplaceMetadata(Map<String, dynamic> newMetadata) {
    return LegacyTableFenceNode(id: id, rows: rows, metadata: newMetadata);
  }
}
