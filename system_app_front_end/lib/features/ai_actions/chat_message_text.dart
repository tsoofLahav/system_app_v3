import 'package:flutter/material.dart';
import 'package:markdown/markdown.dart' as md;
import '../../infrastructure/ui/app_typography.dart';

/// Render conversation Markdown without the document editor's marker codec.
class ChatMessageText extends StatelessWidget {
  const ChatMessageText(this.source, {super.key});
  final String source;

  @override
  Widget build(BuildContext context) {
    final nodes = md.Document(encodeHtml: false).parseLines(source.split('\n'));
    return SelectableText.rich(
      TextSpan(style: AppTypography.noteBodyStyle, children: _spans(nodes)),
    );
  }

  List<TextSpan> _spans(List<md.Node> nodes, {String? parent}) {
    final spans = <TextSpan>[];
    for (final (i, node) in nodes.indexed) {
      if (node is! md.Element) {
        spans.add(TextSpan(text: node.textContent));
        continue;
      }
      final tag = node.tag;
      final heading = RegExp(r'^h[1-6]$').hasMatch(tag);
      if (i > 0 &&
          (heading ||
              const {
                'p',
                'ul',
                'ol',
                'li',
                'pre',
                'blockquote',
              }.contains(tag))) {
        spans.add(TextSpan(text: tag == 'li' ? '\n' : '\n\n'));
      }
      if (tag == 'li') {
        spans.add(TextSpan(text: parent == 'ol' ? '${i + 1}. ' : '• '));
      }
      spans.add(
        TextSpan(
          text: tag == 'br'
              ? '\n'
              : tag == 'img'
              ? node.attributes['alt']
              : null,
          style: heading
              ? AppTypography.blockHeaderStyle
              : switch (tag) {
                  'strong' => const TextStyle(fontWeight: FontWeight.bold),
                  'em' => const TextStyle(fontStyle: FontStyle.italic),
                  'code' => const TextStyle(fontFamily: 'monospace'),
                  _ => null,
                },
          children: _spans(node.children ?? [], parent: tag),
        ),
      );
    }
    return spans;
  }
}
