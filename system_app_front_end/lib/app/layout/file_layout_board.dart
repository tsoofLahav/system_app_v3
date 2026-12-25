import 'visit_swipe.dart';
import 'file_drop.dart';
import 'file_browse_surface.dart';
import 'package:flutter/material.dart';

import '../app_state.dart';
import '../../features/documents/data/app_file.dart';
import '../../features/topics/data/topic.dart';
import '../../features/documents/editor/document_pane.dart';
import '../../features/topics/topic/topic_appearance.dart';
import 'file_layouts.dart';
import 'topic_file_slots.dart';

/// Draws a topic's files in the shape the user chose.
///
/// It is handed the files that fit — deciding which those are belongs to
/// [shownFiles]. Every slot is a fixed rectangle, so each pane scrolls its own
/// document instead of stretching the canvas.
class FileLayoutBoard extends StatelessWidget {
  const FileLayoutBoard({
    super.key,
    required this.topic,
    required this.files,
    required this.layoutId,
    required this.state,
    required this.onDeleteFile,
    this.slotHeight,
  });

  final Topic topic;
  final List<AppFile> files;
  final String layoutId;
  final AppState state;
  final void Function(AppFile file) onDeleteFile;

  /// Height for the layouts that fill the viewport. Grid sizes its own
  /// rectangles and ignores it.
  final double? slotHeight;

  @override
  Widget build(BuildContext context) {
    final layout = FileLayouts.byId(effectiveLayoutId(layoutId, files.length));

    Widget pane(AppFile file, {bool browsing = false}) {
      final child = SizedBox.expand(
        child: DocumentPane(
          key: PageStorageKey('topic-${topic.id}-file-${file.id}'),
          topic: state.canvasTopicFor(topic, file),
          file: file,
          state: state,
          autoOpenPendingReview: !browsing,
          accent: TopicAppearance.accentFor(state.canvasTopicFor(topic, file)),
          isBrought: state.isBroughtFileOnCanvas(topic, file.id),
          onDelete: () => onDeleteFile(file),
        ),
      );
      final visit = state.isBroughtFileOnCanvas(topic, file.id);
      final body = browsing ? IgnorePointer(child: child) : child;
      final content = visit
          ? VisitSwipe(
              state: state,
              fileId: file.id,
              sideways: layout.id == FileLayouts.hero,
              enabled: state.presentation.browsing,
              child: body,
            )
          : body;
      if (browsing) return content;
      return FileDropSlot(
        controller: state.presentation.drops,
        fileId: file.id,
        child: content,
      );
    }

    final p = state.presentation;
    final detail = state.selectedDetail;
    if (p.browsing &&
        p.topicId == topic.id &&
        detail != null &&
        state.canBrowse) {
      final ordered = state.orderedFilesFor(topic, detail.files);
      final hero = layout.id == FileLayouts.hero;
      final offset = hero ? 1 : 0;
      final strip = FileBrowseSurface(
        key: ValueKey((
          topic.id,
          layout.id,
          Object.hashAll(ordered.map((f) => f.id)),
        )),
        capacity: hero ? 2 : layout.fixedCapacity!,
        length: ordered.length - offset,
        initial: p.start(ordered, layoutId) - offset,
        vertical: hero,
        builder: (_, i) => pane(ordered[i + offset], browsing: true),
        onVisible: (i) {
          if (p.browsing) p.anchor = ordered[i + offset].id;
        },
        onPin: (i) {
          if (p.browsing) p.pin(ordered[i + offset].id);
        },
        onCancel: p.leave,
      );
      return SizedBox(
        height: slotHeight,
        child: hero
            ? FileLayouts.heroWithSide(pane(ordered.first), strip)
            : strip,
      );
    }
    final slots = [for (final file in files) pane(file)];
    final board = layout.builder(context, slots);
    if (slotHeight == null || layout.fixedCapacity == null) return board;
    return SizedBox(height: slotHeight, child: board);
  }
}
