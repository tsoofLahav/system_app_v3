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
    top: phone
        ? MediaQuery.paddingOf(context).top +
              AppBottomBarMetrics.phoneBarHeight +
              AppBottomBarMetrics.phoneOmbreFade
        : AppTopicHeaderMetrics.scrollTopInset,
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
              key: ValueKey((topicId, p.mode)),
              child: p.mode == TopicMode.windows
                  ? TopicWindows(state: state, topicId: topicId)
                  : FileTray(
                      state: state,
                      arrange: p.mode == TopicMode.arrange,
                    ),
            ),
          );
        },
      ),
    ),
  );
}
