import '../embedded_items/data/object_embed.dart';
import '../documents/editor/editor_save_registry.dart';
import '../../app/widgets/disclosure_icon.dart';
import '../../app/arrange/work_source.dart';
import '../../app/layout/topic_presentation.dart';
import '../../infrastructure/ui/top_tray.dart';
import '../topics/topic_picker.dart';
import '../topics/data/topic.dart';
import '../../app/widgets/topic_emoji.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_state.dart';
import '../../app/shell/app_bottom_bar.dart';
import '../../infrastructure/platform/app_form_factor.dart';
import '../../infrastructure/ui/app_colors.dart';
import '../../infrastructure/ui/app_icons.dart';
import '../../infrastructure/ui/windows/window_bar.dart';
import '../../app/widgets/app_context_menu.dart';
import '../../infrastructure/ui/adaptive_dialog.dart';
import '../../infrastructure/ui/app_typography.dart';
import '../../infrastructure/ui/color_dialog.dart';
import '../../infrastructure/ui/confirm_dialog.dart';
import '../../infrastructure/ui/windows/window_frame.dart';
import '../documents/rich_text/span_text_editing_controller.dart';
import '../documents/rich_text/formatted_text_field.dart';
import '../documents/rich_text/document_context_menu.dart';
import '../documents/rich_text/block_text_actions.dart';
import '../topics/topic/topic_appearance.dart';
import 'board_store.dart';
import 'board_reviews.dart';

Future<void> guardBoard(
  BuildContext context,
  Future<void> Function() action,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    await action();
  } catch (e) {
    if (messenger != null && messenger.mounted)
      messenger.showSnackBar(SnackBar(content: Text(e.toString())));
  }
}

Future<bool> confirmRemoval(
  BuildContext context,
  AppState state,
  String message,
) {
  final s = state.strings;
  return showAppConfirmDialog(
    context: context,
    title: s['delete'],
    message: message,
    confirmLabel: s['delete'],
    cancelLabel: s['cancel'],
    destructive: true,
  );
}

Future<String?> _name(
  BuildContext context,
  AppState state,
  String title, [
  String initial = '',
]) async {
  final s = state.strings;
  String value = initial;
  return showAppDialog<String>(
    context: context,
    builder: (ctx) {
      void save() {
        if (value.trim().isNotEmpty) Navigator.pop(ctx, value.trim());
      }

      return AppAdaptiveDialogShell(
        title: Text(title),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(s['cancel']),
          ),
          FilledButton(onPressed: save, child: Text(s['save'])),
        ],
        child: TextFormField(
          initialValue: initial,
          autofocus: true,
          onChanged: (v) => value = v,
          onFieldSubmitted: (_) => save(),
        ),
      );
    },
  );
}

Future<void> createBoardFromDialog(
  BuildContext context,
  AppState state,
  Future<void> Function(int) onSelect,
) => guardBoard(context, () async {
  final name = await _name(context, state, state.strings['boardNew']);
  if (name == null) return;
  final created = await state.boards.change('/information-boards', {
    'name': name,
  });
  if (context.mounted) await onSelect(created['id']);
});

Future<void> addInfoToBoard(
  BuildContext context,
  AppState state,
  ObjectEmbed embed,
) => guardBoard(context, () async {
  final s = state.strings;
  await EditorSaveRegistry.flushObject(embed.id);
  await state.boards.refresh();
  if (!context.mounted) return;
  if (state.boards.loadError != null) throw state.boards.loadError!;
  final board = await showAppDialog<int>(
    context: context,
    builder: (ctx) => AppAdaptiveDialogShell(
      title: Text(s['infoToBoard']),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final b in state.boards.boards)
              ListTile(
                title: Text(b['name']),
                onTap: () => Navigator.pop(ctx, b['id']),
              ),
            ListTile(
              leading: const Icon(AppIcons.add),
              title: Text(s['boardNew']),
              onTap: () => Navigator.pop(ctx, -1),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text(s['cancel']),
        ),
      ],
    ),
  );
  if (!context.mounted || board == null) return;
  Future<void> link(int id) async {
    await state.linkInfoToBoard(id, embed);
    if (context.mounted)
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text(s['infoOnBoard'])));
  }

  if (board == -1) {
    await createBoardFromDialog(context, state, link);
  } else {
    await link(board);
  }
});

class BoardSidebar extends StatelessWidget {
  final ValueChanged<int>? onTray;
  final bool expanded;
  final VoidCallback? toggle;
  const BoardSidebar({
    this.expanded = true,
    this.toggle,
    this.onTray,
    super.key,
    required this.state,
    required this.onSelect,
  });
  final AppState state;
  final Future<void> Function(int) onSelect;

  @override
  Widget build(BuildContext context) {
    final store = state.boards, s = state.strings;
    Future<void> edit(BoardData b) => guardBoard(context, () async {
      final name = await _name(context, state, s['edit'], b['name']);
      if (name != null)
        await store.change('/information-boards/${b['id']}', {
          'name': name,
        }, method: 'PATCH');
    });
    Future<void> menu(BoardData b, Offset at) => guardBoard(context, () async {
      final action = await AppContextMenu.show(
        context: context,
        globalPosition: at,
        isRtl: s.isRtl,
        entries: [
          if (onTray != null)
            AppContextMenuItem(value: 'tray', label: trayLabel(s.isRtl)),
          AppContextMenuItem(value: 'edit', label: s['edit']),
          AppContextMenuItem(
            value: 'delete',
            label: s['delete'],
            destructive: true,
          ),
        ],
      );
      if (!context.mounted) return;
      if (action == 'tray') onTray?.call(b['id']);
      if (action == 'edit') return edit(b);
      if (action == 'delete' &&
          await confirmRemoval(
            context,
            state,
            "${s['boardDelete']} · ${b['window_count']}",
          )) {
        await store.change('/information-boards/${b['id']}', {
          'window_count': b['window_count'],
        }, method: 'DELETE');
        if (state.selectedBoardId == b['id']) await state.goHome();
      }
    });
    Widget tile(BoardData b, int i) => Material(
      key: ValueKey(b['id']),
      borderRadius: BorderRadius.circular(6),
      color: state.selectedBoardId == b['id']
          ? Theme.of(
              context,
            ).colorScheme.primaryContainer.withValues(alpha: 0.5)
          : Colors.transparent,
      child: InkWell(
        onTap: () => onSelect(b['id']),
        onSecondaryTapDown: (d) => menu(b, d.globalPosition),
        onLongPress: () {
          final box = context.findRenderObject() as RenderBox;
          menu(b, box.localToGlobal(box.size.center(Offset.zero)));
        },
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(42, 3, 4, 3),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  b['name'],
                  style: AppTypography.sidebarItemStyle,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (state.sidebarReorderMode)
                ReorderableDragStartListener(
                  index: i,
                  child: const Icon(Icons.drag_handle, size: 18),
                ),
            ],
          ),
        ),
      ),
    );
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
              children: [
                Expanded(child: SidebarDisclosure(
                  title: s['views'], expanded: expanded,
                  onTap: state.sidebarReorderMode ? null : toggle,
                )),
                if (store.loadError != null)
                  IconButton(
                    tooltip: s['boardLoadFailed'],
                    icon: const Icon(Icons.refresh, size: 17),
                    onPressed: store.refresh,
                  ),
                if (store.reviews.isNotEmpty)
                  TextButton(
                    onPressed: () => showBoardReviews(context, state),
                    child: Text('✓ ${store.reviews.length}'),
                  ),
              ],
          ),
          if (state.sidebarReorderMode)
            ReorderableListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              itemCount: store.boards.length,
              itemBuilder: (_, i) => tile(store.boards[i], i),
              onReorder: (from, to) => guardBoard(context, () async {
                final ids = store.boards.map((b) => b['id']).toList();
                ids.insert(from < to ? to - 1 : to, ids.removeAt(from));
                await store.change('/information-boards/order', {
                  'ids': ids,
                }, method: 'PUT');
              }),
            )
          else if (expanded)
            for (final b in store.boards)
              dragSource(
                state,
                TopicMode.board,
                b['id'],
                b['name'],
                tile(b, 0),
              ),
        ],
      ),
    );
  }
}

class BoardBar extends StatelessWidget {
  const BoardBar({super.key, required this.state, required this.id});
  final AppState state;
  final int id;
  @override
  Widget build(BuildContext context) {
    final store = state.boards, s = state.strings;
    return ListenableBuilder(
      listenable: Listenable.merge([store, store.arranging]),
      builder: (context, _) {
        final sorting = store.arranging.value == id;
        final bar = WindowBar(
          children: [
            WindowBarButton(
              tooltip: s['windowNew'],
              icon: AppIcons.add,
              onPressed: () => guardBoard(context, () async {
                store.arranging.value = null;
                final title = await _name(context, state, s['windowNew']);
                if (title != null)
                  await store.change('/information-boards/$id/windows', {
                    'title': title,
                  });
              }),
            ),
            WindowBarButton(
              tooltip: s['boardSort'],
              icon: AppIcons.arrange,
              active: sorting,
              onPressed: () {
                FocusManager.instance.primaryFocus?.unfocus();
                store.arranging.value = sorting ? null : id;
              },
            ),
            WindowBarButton(
              tooltip: s['retry'],
              icon: AppIcons.refresh,
              onPressed: store.refresh,
            ),
            if (store.reviews.isNotEmpty)
              WindowBarButton(
                tooltip: s['boardReviews'],
                icon: AppIcons.review,
                onPressed: () => showBoardReviews(context, state),
              ),
          ],
        );
        return bar;
      },
    );
  }
}

class BoardPage extends StatelessWidget {
  const BoardPage({super.key, required this.state, required this.id});
  final AppState state;
  final int id;
  @override
  Widget build(BuildContext context) {
    final store = state.boards;
    return Stack(
      children: [
        Positioned.fill(
          child: ValueListenableBuilder<int?>(
            valueListenable: store.arranging,
            builder: (context, active, _) {
              final reorder = active == id;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: reorder ? () => store.arranging.value = null : null,
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    AppSpacing.canvasPadding.left,
                    isPhoneLayout
                        ? MediaQuery.paddingOf(context).top +
                              AppBottomBarMetrics.phoneBarHeight +
                              AppSpacing.md
                        : AppSpacing.canvasPadding.top,
                    AppSpacing.canvasPadding.right,
                    AppSpacing.canvasPadding.bottom +
                        (isPhoneLayout
                            ? AppBottomBarMetrics.phoneBarHeight +
                                  AppBottomBarMetrics.phoneOmbreFade +
                                  AppSpacing.md +
                                  AppBottomBarMetrics.phoneViewEndBreath(
                                    MediaQuery.sizeOf(context).height,
                                  )
                            : AppBottomBarMetrics.scrollInset + 52),
                  ),

                  children: [
                    ListenableBuilder(
                      listenable: store,
                      builder: (context, _) => Text(
                        store.board(id)?['name'] ?? state.strings['views'],
                        style: AppTypography.pageTitleStyle,
                        textAlign: TextAlign.start,
                      ),
                    ),
                    const SizedBox(height: 16),
                    _Windows(
                      state: state,
                      path: '/information-boards/$id/windows',
                      reorder: reorder,
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        if (!isPhoneLayout)
          Positioned(
            left: 0,
            right: 0,
            bottom: AppBottomBarMetrics.scrollInset + 4,
            child: Center(
              child: BoardBar(state: state, id: id),
            ),
          ),
      ],
    );
  }
}

class BoardStrip extends StatelessWidget {
  const BoardStrip(this.app, this.id, {super.key});
  final AppState app;
  final int id;
  @override
  Widget build(BuildContext context) => _Windows(
    state: app,
    path: '/information-boards/$id/windows',
    horizontal: true,
  );
}

class TopicWindows extends StatelessWidget {
  const TopicWindows({super.key, required this.state, required this.topicId});
  final AppState state;
  final int topicId;
  @override
  Widget build(BuildContext context) => _Windows(
    state: state,
    path: '/topics/$topicId/information-windows',
    topic: true,
  );
}

class _Windows extends StatefulWidget {
  const _Windows({
    required this.state,
    required this.path,
    this.horizontal = false,
    this.topic = false,
    this.reorder = false,
  });
  final AppState state;
  final String path;
  final bool topic, reorder, horizontal;
  @override
  State<_Windows> createState() => _WindowsState();
}

class _WindowsState extends State<_Windows> {
  BoardStore get store => widget.state.boards;
  @override
  void initState() {
    super.initState();
    store.watch(widget.path);
  }

  @override
  void dispose() {
    store.unwatch(widget.path);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final rows = store.rows(widget.path);
      if (widget.topic || widget.horizontal) {
        if (rows.isEmpty) {
          if (store.loadError != null) {
            return Center(
              child: TextButton(
                onPressed: () => store.load(widget.path),
                child: Text(widget.state.strings['retry']),
              ),
            );
          }
          if (!store.loaded(widget.path)) {
            return const Center(
              child: SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            );
          }
          return Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              widget.topic
                  ? widget.state.strings['noLinkedWindows']
                  : (widget.state.strings.isRtl
                        ? 'אין חלונות בתצוגה'
                        : 'No windows in this view'),
              style: AppTypography.noteBodyStyle,
            ),
          );
        }
        return WindowStrip(
          children: [
            for (final row in rows)
              _InformationCard(
                key: ValueKey(row['id']),
                state: widget.state,
                row: row,
              ),
          ],
        );
      }
      return WindowGrid(
        children: [
          for (final row in rows)
            _MovableWindow(
              key: ValueKey(row['id']),
              row: row,
              state: widget.state,
              reorder: widget.reorder,
              move: (from) => guardBoard(context, () async {
                final ids = rows.map((r) => r['id']).toList();
                final index = ids.indexOf(row['id']);
                ids.remove(from);
                ids.insert(index, from);
                await store.change('${widget.path}/order', {
                  'ids': ids,
                }, method: 'PUT');
              }),
            ),
        ],
      );
    },
  );
}

class _WindowDrag {
  const _WindowDrag(this.id);
  final int id;
}

class _MovableWindow extends StatelessWidget {
  const _MovableWindow({
    super.key,
    required this.row,
    required this.state,
    required this.reorder,
    required this.move,
  });
  final BoardData row;
  final AppState state;
  final bool reorder;
  final ValueChanged<int> move;
  @override
  Widget build(BuildContext context) {
    final card = _InformationCard(state: state, row: row);
    if (!reorder) return card;
    return DragTarget<_WindowDrag>(
      onWillAcceptWithDetails: (d) => d.data.id != row['id'],
      onAcceptWithDetails: (d) => move(d.data.id),
      builder: (context, hover, _) => Draggable<_WindowDrag>(
        // The editor ignores pointers while arranging, so the drag surface
        // must hit-test independently of its child.
        hitTestBehavior: HitTestBehavior.opaque,
        data: _WindowDrag(row['id']),
        feedback: Material(
          elevation: 6,
          child: SizedBox.square(
            dimension: WindowMetrics.size,
            child: Center(child: Text(row['title'])),
          ),
        ),
        childWhenDragging: Opacity(
          opacity: .3,
          child: IgnorePointer(child: card),
        ),
        child: MouseRegion(
          cursor: SystemMouseCursors.grab,
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: AppColors.primary.withValues(
                  alpha: hover.isEmpty ? .25 : .8,
                ),
                width: hover.isEmpty ? 1 : 2,
              ),
            ),
            child: IgnorePointer(child: card),
          ),
        ),
      ),
    );
  }
}

class _InformationCard extends StatefulWidget {
  const _InformationCard({super.key, required this.state, required this.row});
  final BoardData row;
  final AppState state;
  @override
  State<_InformationCard> createState() => _InformationCardState();
}

class _InformationCardState extends State<_InformationCard> {
  BoardData get row => widget.row;
  AppState get state => widget.state;
  BoardStore get store => state.boards;
  int get id => row['id'];
  final title = SpanTextEditingController(), body = SpanTextEditingController();
  final titleFocus = FocusNode(), bodyFocus = FocusNode();
  bool get focused => titleFocus.hasFocus || bodyFocus.hasFocus;
  List<BoardData> spans(String key) =>
      ((row['metadata']?[key] as List?) ?? []).cast<BoardData>();
  void hydrate() {
    title.setRichState(
      text: row['title'],
      spans: spans('title_spans'),
      preserveSelection: true,
    );
    body.setRichState(
      text: row['body'],
      spans: spans('spans'),
      preserveSelection: true,
    );
  }

  @override
  void initState() {
    super.initState();
    hydrate();
    titleFocus.addListener(focusChanged);
    bodyFocus.addListener(focusChanged);
  }

  void focusChanged() {
    if (focused) {
      store.activeWindow = id;
    } else if (store.activeWindow == id) {
      store.activeWindow = null;
    }
  }

  @override
  void didUpdateWidget(_InformationCard old) {
    super.didUpdateWidget(old);
    if (old.row['content_revision'] != row['content_revision'] &&
        (!focused || title.text != row['title'] || body.text != row['body']))
      hydrate();
  }

  @override
  void dispose() {
    if (store.activeWindow == id && focused) store.activeWindow = null;
    title.dispose();
    body.dispose();
    titleFocus.dispose();
    bodyFocus.dispose();
    super.dispose();
  }

  void changed(String _) {
    store.edit(id, {
      'title': imeVisibleText(title.text),
      'body': imeVisibleText(body.text),
      'metadata': {
        ...?(row['metadata'] as BoardData?),
        'title_spans': title.spans,
        'spans': body.spans,
      },
    });
  }

  Future<void> menu(String choice) async {
    final s = state.strings;
    final patch = <String, dynamic>{};
    switch (choice) {
      case 'topic':
        await store.flush();
        if (!mounted) return;
        final revision = store.revision(id);
        final ids = await showAppDialog<List<int>>(
          context: context,
          builder: (_) => TopicPicker<Topic>(
            state: state,
            title: s['windowTopic'],
            items: state.activeTopics,
            topicOf: (t) => t,
            multiple: linkedTopicIds(row),
          ),
        );
        if (ids == null) return;
        await store.change('/information-windows/$id', {
          'topic_ids': ids,
          'base_revision': revision,
        }, method: 'PATCH');
        return;
      case 'color':
        final hex = await showAppColorDialog(
          context: context,
          strings: s,
          selectedHex: row['custom_color'] ?? TopicAppearance.defaultColor,
          presetHexes: state.activeTopics
              .map((t) => t.color)
              .whereType<String>()
              .toSet()
              .toList(),
        );
        if (hex == null) return;
        patch['custom_color'] = hex;
      case 'delete':
        if (!await confirmRemoval(context, state, s['windowDelete'])) return;
    }
    await store.flush();
    await store.change('/information-windows/$id', {
      ...patch,
      'base_revision': store.revision(id),
    }, method: choice == 'delete' ? 'DELETE' : 'PATCH');
  }

  @override
  Widget build(BuildContext context) {
    final s = state.strings;
    final byId = {for (final t in state.activeTopics) t.id: t};
    final topics = linkedTopicIds(
      row,
    ).map((id) => byId[id]).whereType<Topic>().toList();
    final topic = topics.firstOrNull;
    final accent = topic == null
        ? TopicAppearance.colorFromHex(row['custom_color'])
        : TopicAppearance.accentFor(topic);
    Widget field(bool isTitle) => FormattedTextField(
      controller: isTitle ? title : body,
      focusNode: isTitle ? titleFocus : bodyFocus,
      style: isTitle
          ? AppTypography.noteTitleStyle
          : AppTypography.noteBodyStyle,
      maxLines: isTitle ? 1 : null,
      minLines: isTitle ? 1 : 7,
      hintText: isTitle ? s['windowTitle'] : s['windowHint'],
      onChanged: changed,
      onEnter: isTitle ? () => bodyFocus.requestFocus() : null,
      onSecondaryTapDown: (details) => DocumentContextMenu.showTextMenu(
        context: context,
        globalPosition: details.globalPosition,
        strings: s,
        onAction: runBlockTextAction,
      ),
    );
    return WindowFrame(
      accent: accent,
      seed: topic?.id ?? id,
      header: Row(
        children: [
          Expanded(child: field(true)),
          if (store.errors[id] != null)
            IconButton(
              icon: const Icon(Icons.warning_amber, size: 18),
              tooltip: s['windowConflict'],
              onPressed: () async {
                final useServer = await showAppDialog<bool>(
                  context: context,
                  builder: (ctx) => AppAdaptiveDialogShell(
                    title: Text(s['windowConflict']),
                    child: SelectableText('${title.text}\n${body.text}'),
                    actions: [
                      TextButton(
                        onPressed: () => Clipboard.setData(
                          ClipboardData(text: '${title.text}\n${body.text}'),
                        ),
                        child: Text(s['windowCopy']),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: Text(s['windowReload']),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: Text(s['retry']),
                      ),
                    ],
                  ),
                );
                if (useServer != null)
                  await store.resolve(id, useServer: useServer);
              },
            ),
          Builder(
            builder: (anchor) => IconButton(
              icon: const AppIcon(AppIcons.more, size: 18),
              onPressed: () async {
                final box = anchor.findRenderObject() as RenderBox;
                final choice = await AppContextMenu.show(
                  context: anchor,
                  globalPosition: box.localToGlobal(
                    box.size.bottomCenter(Offset.zero),
                  ),
                  isRtl: s.isRtl,
                  entries: [
                    AppContextMenuItem(value: 'topic', label: s['windowTopic']),
                    if (topic == null)
                      AppContextMenuItem(
                        value: 'color',
                        label: s['windowColor'],
                      ),
                    const AppContextMenuDivider(),
                    AppContextMenuItem(
                      value: 'delete',
                      label: s['delete'],
                      destructive: true,
                    ),
                  ],
                );
                if (choice != null && anchor.mounted) {
                  await guardBoard(anchor, () => menu(choice));
                }
              },
            ),
          ),
        ],
      ),
      body: field(false),
      footer: topics.isEmpty
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Divider(height: 1),
                HorizontalStrip(
                  children: [
                    for (final t in topics)
                      InkWell(
                        onTap: () => guardBoard(context, () async {
                          await state.presentation.leave();
                          await state.selectTopic(t);
                        }),
                        child: Padding(
                          padding: const EdgeInsets.only(top: 6, bottom: 3),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              TopicEmoji(value: t.icon, size: 14),
                              const SizedBox(width: 5),
                              Text(
                                state.topicDisplayName(t),
                                maxLines: 1,
                                style: AppTypography.noteBodyStyle.copyWith(
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
    );
  }
}
