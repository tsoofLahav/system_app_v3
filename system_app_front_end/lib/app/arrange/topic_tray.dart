import 'work_source.dart';
import '../../features/tasks/views/task_view_pane.dart';
import 'package:flutter/material.dart';
import '../app_state.dart';
import '../layout/topic_presentation.dart';
import '../shell/app_bottom_bar.dart';
import '../../features/information_boards/board_page.dart';
import '../../infrastructure/ui/top_tray.dart';
import 'file_tray.dart';

class TopicTray extends StatelessWidget {
  const TopicTray({
    super.key,
    required this.state,
    required this.topicId,
    this.phone = false,
  });
  final AppState state;
  final int topicId;
  final bool phone;
  @override
  Widget build(BuildContext context) => Positioned(
    left: 0,
    right: 0,
    top: phone ? MediaQuery.paddingOf(context).top : 0,
    bottom: phone ? AppBottomBarMetrics.phoneBarHeight : 0,
    child: Align(
      alignment: Alignment.topCenter,
      child: ListenableBuilder(
        listenable: state.presentation,
        builder: (context, _) {
          final p = state.presentation;
          if (!p.hasTray || p.topicId != topicId) {
            return const SizedBox.shrink();
          }
          return ValueListenableBuilder<bool>(
            valueListenable: p.drops.outside,
            builder: (_, outside, child) => AnimatedOpacity(
              opacity: outside ? 0.08 : 1,
              duration: const Duration(milliseconds: 110),
              child: child,
            ),
            child: TopTray(
              key: ValueKey((topicId, p.mode, p.sourceId)),
              child: p.mode == TopicMode.arrange || p.mode == TopicMode.bring
                  ? FileTray(state: state, arrange: p.mode == TopicMode.arrange)
                  : _WorkTray(state, topicId),
            ),
          );
        },
      ),
    ),
  );
}

class _WorkTray extends StatelessWidget {
  const _WorkTray(this.app, this.topic);
  final AppState app;
  final int topic;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([app.taskViews, app.boards]),
    builder: (context, _) {
      final p = app.presentation, id = p.sourceId, s = app.strings;
      final board = p.mode == TopicMode.board,
          linked = p.mode == TopicMode.windows;
      final view = app.taskViews.view(id);
      final title = linked
          ? s['boardWindows']
          : board
          ? (app.boards.board(id)?['name'] ?? s['views'])
          : view?.name ?? nowLabel(s.isRtl);
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 32,
            child: Row(
              children: [
                Icon(
                  board || linked ? Icons.dashboard_outlined : Icons.checklist,
                  size: 17,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                if (board) BoardBar(state: app, id: id!, compact: true),
                if (id != null && (board || view != null))
                  IconButton(
                    icon: const Icon(Icons.open_in_new, size: 17),
                    tooltip: s.isRtl ? 'פתיחה בעמוד מלא' : 'Open full page',
                    onPressed: () => board
                        ? app.selectBoard(id)
                        : app.selectView(view!.type),
                  ),
                IconButton(
                  key: const ValueKey('close-work-tray'),
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  onPressed: p.leave,
                  icon: const Icon(Icons.close, size: 18),
                ),
              ],
            ),
          ),
          if (linked)
            TopicWindows(state: app, topicId: topic)
          else if (board)
            BoardStrip(app, id!)
          else
            TaskStrip(app, id),
        ],
      );
    },
  );
}
