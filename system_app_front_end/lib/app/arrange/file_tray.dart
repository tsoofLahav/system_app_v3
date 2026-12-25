import 'dart:async';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../app_state.dart';
import '../../infrastructure/platform/app_form_factor.dart';

import '../layout/topic_file_slots.dart';
import '../../features/documents/editor/editor_key_handoff.dart';
import '../../features/documents/editor/file_preview.dart';
import '../../features/home_workspace/bring_file_catalog.dart';
import '../../features/topics/topic/topic_appearance.dart';
import '../../infrastructure/ui/dialog_field_style.dart';
import '../../infrastructure/ui/adaptive_dialog.dart';
import '../../infrastructure/ui/overlay_file_preview_card.dart';
import 'file_arrange_draft.dart';
import 'file_arrange_keyboard.dart';

class FileTray extends StatefulWidget {
  const FileTray({super.key, required this.state, required this.arrange});
  final AppState state;
  final bool arrange;
  @override
  State<FileTray> createState() => _FileTrayState();
}

class _FileTrayState extends State<FileTray> {
  AppState get app => widget.state;
  late final topic = app.selectedDetail!.topic;
  late final initial = app.orderedFilesFor(topic, app.selectedDetail!.files);
  late final draft = FileArrangeDraft(
    ordered: initial,
    layoutId: effectiveLayoutId(app.layoutFor(topic), initial.length),
  );
  final scroll = ScrollController();
  final proxyOffset = ValueNotifier<double>(0);
  int? pointer;
  Offset origin = Offset.zero;
  BrowseFileEntry? dragging;
  bool droppedOutside = false;
  int? previewStart;
  SliverReorderableListState? reorderList;

  void begin(BrowseFileEntry row) {
    dragging = row;
    droppedOutside = false;
    proxyOffset.value = 0;
  }

  void track(PointerEvent event) {
    if (pointer != event.pointer || dragging == null) return;
    final box = context.findRenderObject() as RenderBox;
    final at = box.globalToLocal(event.position);
    final drops = app.presentation.drops;
    if (at.dy > box.size.height + 8 ||
        event.position.dy - origin.dy > 58 ||
        (drops.outside.value && at.dy > 56)) {
      drops.track(event.position);
      proxyOffset.value = event.position.dy - origin.dy;
    } else {
      drops.clear();
      proxyOffset.value = 0;
    }
  }

  void finish(PointerEvent event) {
    if (pointer != event.pointer) return;
    track(event);
    final row = dragging;
    pointer = null;
    dragging = null;
    if (row == null) return;
    final drops = app.presentation.drops;
    final target = drops.hover.value;
    final box = context.findRenderObject() as RenderBox;
    droppedOutside =
        drops.outside.value ||
        event is PointerCancelEvent ||
        !box.size.contains(box.globalToLocal(event.position));
    drops.clear();
    proxyOffset.value = 0;
    if (event is PointerCancelEvent || target == null || saving) return;
    if (!widget.arrange) {
      bring(row, targetId: target);
      return;
    }
    // The horizontal proxy still owns the dragged element until pointer-up
    // dispatch finishes. Release it before moving any keyed preview.
    scheduleMicrotask(() async {
      if (!mounted) return;
      final list = reorderList;
      if (list != null && list.mounted) list.cancelReorder();
      await whenKeyboardIdle();
      if (!mounted || saving) return;
      final from = draft.ordered.indexWhere((f) => f.id == row.file.id);
      final to = (previewStart == null ? initial : draft.ordered).indexWhere(
        (f) => f.id == target,
      );
      if (from < 0 || to < 0 || from == to) return;
      previewStart ??= app.presentation.start(initial, draft.layoutId);
      setState(() {
        draft.move(from, to);
        index = to;
      });
      app.presentation.preview(draft.ordered, previewStart!);
      await save();
    });
  }

  Widget bringCard(BrowseFileEntry row, Widget child) {
    final feedback = Material(
      type: MaterialType.transparency,
      child: Opacity(
        opacity: .85,
        child: SizedBox(width: extent, height: 180, child: child),
      ),
    );
    if (isPhoneLayout) {
      return LongPressDraggable<int>(
        data: row.file.id,
        onDragStarted: () => begin(row),
        feedback: feedback,
        child: child,
      );
    }
    return Draggable<int>(
      affinity: Axis.vertical,
      data: row.file.id,
      onDragStarted: () => begin(row),
      feedback: feedback,
      child: child,
    );
  }

  final query = TextEditingController();
  final focus = FocusNode();
  final searchFocus = FocusNode();
  List<BrowseFileEntry>? entries;
  bool saving = false, failed = false;
  int index = 0;
  double extent = 228;
  bool get dirty =>
      widget.arrange &&
      draft.ordered.asMap().entries.any((e) => e.value.id != initial[e.key].id);
  @override
  void initState() {
    super.initState();
    if (!widget.arrange) {
      load();
    }
    app.presentation.beforeLeave = checkLeave;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      runWhenKeyboardIdle(() {
        if (mounted) (widget.arrange ? focus : searchFocus).requestFocus();
      });
    });
  }

  Future<void> load() async {
    try {
      final data = await app.loadBringFileCatalog();
      if (mounted) setState(() => entries = data);
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  void dispose() {
    if (app.presentation.beforeLeave == checkLeave) {
      app.presentation.beforeLeave = null;
    }
    proxyOffset.dispose();
    focus.dispose();
    searchFocus.dispose();
    scroll.dispose();
    query.dispose();
    super.dispose();
  }

  Future<bool> checkLeave() async {
    if (saving) return false;
    if (!dirty) return true;
    final s = app.strings;
    final answer = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => AppAdaptiveDialogShell(
        title: Text(s['arrangeFiles']),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(s['discardOrder']),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(s['save']),
          ),
        ],
        child: Text(s['saveOrderQuestion']),
      ),
    );
    if (answer == null || !mounted) return false;
    return !answer || await save(close: false);
  }

  Future<void> closeTray() async {
    await whenKeyboardIdle();
    if (!mounted) return;
    app.presentation.beforeLeave = null;
    await app.presentation.leave();
  }

  Future<bool> save({bool close = true}) async {
    if (saving) return false;
    setState(() => saving = true);
    await whenKeyboardIdle();
    if (!mounted) return false;
    final current = app.orderedFilesFor(topic, app.selectedDetail!.files);
    final ids = current.map((f) => f.id).toSet();
    final error =
        ids.length != draft.ordered.length ||
            draft.ordered.any((f) => !ids.contains(f.id))
        ? app.strings['orderChanged']
        : await app.reorderTopicFiles(topic, ordered: draft.ordered);
    if (!mounted) return false;
    setState(() => saving = false);
    if (error != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error)));
      return false;
    }
    if (previewStart != null && previewStart! < draft.ordered.length) {
      app.presentation.anchor = draft.ordered[previewStart!].id;
    }
    if (close) await closeTray();
    return true;
  }

  Future<void> bring(BrowseFileEntry row, {int? targetId}) async {
    if (saving) return;
    setState(() => saving = true);
    try {
      await whenKeyboardIdle();
      if (!mounted) return;
      if (targetId == null) {
        await app.setBroughtFile(row);
      } else {
        app.presentation.placingVisit = true;
        await app.placeBroughtFile(row, targetId);
      }
      await closeTray();
    } catch (e) {
      if (mounted) {
        setState(() => saving = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  void select(int i, {bool move = false}) {
    setState(() {
      if (move) draft.move(index, i);
      index = i;
    });
    if (move && previewStart != null) {
      app.presentation.preview(draft.ordered, previewStart!);
    }
    if (!scroll.hasClients) return;
    final x = i * extent;
    final pos = scroll.position;
    if (x < pos.pixels || x + extent > pos.pixels + pos.viewportDimension) {
      scroll.animateTo(
        (x < pos.pixels ? x : x + extent - pos.viewportDimension).clamp(
          0.0,
          pos.maxScrollExtent,
        ),
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = app.strings;
    final rows = widget.arrange
        ? [
            for (final file in draft.ordered)
              BrowseFileEntry(
                topic: app.canvasTopicFor(topic, file),
                file: file,
              ),
          ]
        : filterBringFileCatalog(
            entries ?? [],
            query.text,
            topicLabel: app.broughtFileOriginLabel,
            fileLabel: (f) => app.fileDisplayName(f.name),
          );
    Widget card(int i) {
      final row = rows[i];
      final id = row.file.id;
      final shown = widget.arrange && (isPhoneLayout || i < draft.shownCount);
      return Padding(
        key: ValueKey(id),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: Listener(
          onPointerSignal: (event) {
            if (event is! PointerScrollEvent ||
                event.scrollDelta.dx != 0 ||
                !scroll.hasClients) {
              return;
            }
            GestureBinding.instance.pointerSignalResolver.register(event, (_) {
              if (scroll.hasClients) {
                scroll.position.pointerScroll(event.scrollDelta.dy);
              }
            });
          },
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: i == index
                  ? Border.all(
                      color: TopicAppearance.accentFor(
                        row.topic,
                      ).withValues(alpha: .55),
                      width: 1.4,
                    )
                  : null,
            ),
            child: OverlayFilePreviewCard(
              fileName:
                  (widget.arrange
                      ? (shown ? '●  ${i + 1}. ' : '${i + 1}. ')
                      : '') +
                  app.fileDisplayName(row.file.name),
              accent: TopicAppearance.accentFor(row.topic),
              topicLabel: app.broughtFileOriginLabel(row.topic),
              preview: FilePreviewLoader(
                key: ValueKey('preview-$id'),
                fileId: id,
                loadAgentText: app.loadPreviewAgentText,
              ),
              emphasized: widget.arrange ? shown : i == index,
              onTap: () => widget.arrange ? select(i) : bring(row),
            ),
          ),
        ),
      );
    }

    return Focus(
      focusNode: focus,
      onKeyEvent: (_, e) {
        if (e is KeyUpEvent || saving) return KeyEventResult.ignored;
        final k = e.logicalKey;
        if (k == LogicalKeyboardKey.escape) {
          closeTray();
          return KeyEventResult.handled;
        }
        if (k == LogicalKeyboardKey.enter) {
          if (widget.arrange) {
            save();
          } else if (rows.isNotEmpty) {
            bring(rows[index]);
          }
          return KeyEventResult.handled;
        }
        if (rows.isNotEmpty &&
            (k == LogicalKeyboardKey.arrowLeft ||
                k == LogicalKeyboardKey.arrowRight ||
                k == LogicalKeyboardKey.arrowUp ||
                k == LogicalKeyboardKey.arrowDown)) {
          final delta = k == LogicalKeyboardKey.arrowUp
              ? -1
              : k == LogicalKeyboardKey.arrowDown
              ? 1
              : spatialHorizontalDelta(
                  isRtl: app.isRtl,
                  isLeftArrow: k == LogicalKeyboardKey.arrowLeft,
                );
          select(
            (index + delta).clamp(0, rows.length - 1),
            move: widget.arrange && HardwareKeyboard.instance.isShiftPressed,
          );
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 32,
            child: Row(
              children: widget.arrange
                  ? [
                      Expanded(
                        child: Text(
                          s['arrangeFiles'],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      IconButton(
                        onPressed: saving ? null : closeTray,
                        tooltip: s['cancel'],
                        icon: const Icon(Icons.close, size: 18),
                      ),
                      TextButton(
                        onPressed: saving ? null : () => save(),
                        child: Text(s['save']),
                      ),
                    ]
                  : [
                      Expanded(
                        child: TextField(
                          controller: query,
                          focusNode: searchFocus,
                          decoration: DialogFieldStyle.decoration(
                            hintText: s['bringFileSearchHint'],
                          ),
                          onChanged: (_) {
                            setState(() => index = 0);
                            if (scroll.hasClients) scroll.jumpTo(0);
                          },
                          onSubmitted: (_) {
                            if (rows.isNotEmpty) bring(rows[index]);
                          },
                        ),
                      ),
                      IconButton(
                        onPressed: saving ? null : closeTray,
                        icon: const Icon(Icons.close, size: 18),
                        tooltip: s['cancel'],
                      ),
                    ],
            ),
          ),
          if (saving) const LinearProgressIndicator(),
          SizedBox(
            height: MediaQuery.sizeOf(context).width < 500 ? 165 : 190,
            child: LayoutBuilder(
              builder: (context, c) {
                extent = (c.maxWidth * .72).clamp(150.0, 228.0);
                if (failed) {
                  return Center(
                    child: TextButton(
                      onPressed: () {
                        setState(() => failed = false);
                        load();
                      },
                      child: Text(s['retry']),
                    ),
                  );
                }
                if (!widget.arrange && entries == null) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (rows.isEmpty) {
                  return Center(
                    child: Text(
                      s[widget.arrange ? 'topicNoFiles' : 'bringFileEmpty'],
                    ),
                  );
                }
                return Listener(
                  onPointerDown: (e) {
                    if (dragging == null) {
                      pointer = e.pointer;
                      origin = e.position;
                    }
                  },
                  onPointerMove: track,
                  onPointerUp: finish,
                  onPointerCancel: finish,
                  child: IgnorePointer(
                    ignoring: saving,
                    child: ScrollConfiguration(
                      behavior: ScrollConfiguration.of(
                        context,
                      ).copyWith(scrollbars: false),
                      child: Scrollbar(
                        controller: scroll,
                        thumbVisibility: true,
                        child: widget.arrange
                            ? ReorderableListView.builder(
                                scrollController: scroll,
                                scrollDirection: Axis.horizontal,
                                itemExtent: extent,
                                itemCount: rows.length,
                                buildDefaultDragHandles: false,
                                onReorderStart: (i) => begin(rows[i]),
                                proxyDecorator: (child, _, animation) =>
                                    ValueListenableBuilder<double>(
                                      valueListenable: proxyOffset,
                                      builder: (_, dy, card) =>
                                          Transform.translate(
                                            offset: Offset(0, dy),
                                            child: Opacity(
                                              opacity: .85,
                                              child: card,
                                            ),
                                          ),
                                      child: Material(
                                        type: MaterialType.transparency,
                                        child: child,
                                      ),
                                    ),
                                onReorder: (from, to) {
                                  if (droppedOutside) return;
                                  if (to > from) to--;
                                  setState(() {
                                    draft.move(from, to);
                                    index = to;
                                  });
                                  if (previewStart != null) {
                                    app.presentation.preview(
                                      draft.ordered,
                                      previewStart!,
                                    );
                                  }
                                },
                                itemBuilder: (context, i) {
                                  reorderList = SliverReorderableList.of(
                                    context,
                                  );
                                  return isPhoneLayout
                                      ? ReorderableDelayedDragStartListener(
                                          key: ValueKey(rows[i].file.id),
                                          index: i,
                                          child: card(i),
                                        )
                                      : ReorderableDragStartListener(
                                          key: ValueKey(rows[i].file.id),
                                          index: i,
                                          child: card(i),
                                        );
                                },
                              )
                            : ListView.builder(
                                controller: scroll,
                                scrollDirection: Axis.horizontal,
                                itemExtent: extent,
                                itemCount: rows.length,
                                itemBuilder: (_, i) =>
                                    bringCard(rows[i], card(i)),
                              ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
