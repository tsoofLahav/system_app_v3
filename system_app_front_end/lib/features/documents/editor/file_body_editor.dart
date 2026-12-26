import 'package:super_editor/super_editor.dart';

Editor createFileBodyEditor(
  MutableDocument document,
  MutableDocumentComposer composer,
) {
  final editor = createDefaultDocumentEditor(
    document: document,
    composer: composer,
    isHistoryEnabled: true,
  );
  editor.reactionPipeline.removeWhere(
    (reaction) => reaction is LinkifyReaction,
  );
  editor.requestHandlers.insert(0, _handlePlainTextPaste);
  return editor;
}

/// Preserve Super Editor's plain-text paste layout without inferring links.
EditCommand? _handlePlainTextPaste(Editor editor, EditRequest request) {
  if (request is! PasteEditorRequest) return null;
  return _PastePlainTextCommand(request.content, request.pastePosition);
}

class _PastePlainTextCommand extends EditCommand {
  _PastePlainTextCommand(String content, this._position)
    : _paragraphs = [
        for (final line in content.split('\n'))
          ParagraphNode(id: Editor.createNodeId(), text: AttributedText(line)),
      ];

  final List<ParagraphNode> _paragraphs;
  final _splitNodeId = Editor.createNodeId();
  final DocumentPosition _position;

  @override
  HistoryBehavior get historyBehavior => HistoryBehavior.undoable;

  @override
  void execute(EditContext context, CommandExecutor executor) {
    final node = context.document.getNodeById(_position.nodeId);
    if (node is! TextNode) return;

    final offset = (_position.nodePosition as TextNodePosition).offset;
    if (_paragraphs.length > 1 && offset < node.text.length) {
      executor.executeCommand(
        SplitParagraphCommand(
          nodeId: node.id,
          splitPosition: TextNodePosition(offset: offset),
          newNodeId: _splitNodeId,
          replicateExistingMetadata: true,
        ),
      );
    }

    executor.executeCommand(
      InsertAttributedTextCommand(
        documentPosition: _position,
        textToInsert: _paragraphs.first.text,
      ),
    );

    var last = context.document.getNodeById(node.id)!;
    for (final paragraph in _paragraphs.skip(1)) {
      executor.executeCommand(
        InsertNodeAfterNodeCommand(existingNodeId: last.id, newNode: paragraph),
      );
      last = paragraph;
    }

    executor.executeCommand(
      ChangeSelectionCommand(
        DocumentSelection.collapsed(
          position: DocumentPosition(
            nodeId: last.id,
            nodePosition: last.endPosition,
          ),
        ),
        SelectionChangeType.insertContent,
        SelectionReason.userInteraction,
      ),
    );
  }
}
