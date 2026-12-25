import '../../../app/arrange/work_source.dart';
import 'package:flutter/material.dart';

import '../../../app/app_state.dart';
import '../data/topic.dart';
import '../../../infrastructure/ui/app_colors.dart';
import '../../../infrastructure/ui/app_icons.dart';
import '../../../infrastructure/ui/app_typography.dart';
import '../../../infrastructure/ui/glass_surface.dart';
import '../../../app/shell/app_bottom_bar.dart';
import '../../../app/widgets/topic_emoji.dart';
import '../../../app/layout/topic_presentation.dart';

/// The strip at the top of a topic: which topic this is, and the buttons
/// that belongs to the topic itself.
///
/// It floats above the files rather than scrolling with them. The topic colour
/// wash itself is painted by [AppShellCanvas] across the whole window (including
/// behind the sidebar); this header only carries the name and topic controls.
class TopicHeader extends StatelessWidget {
  const TopicHeader({
    super.key,
    required this.topic,
    required this.accent,
    required this.state,
    required this.onAddFile,
    this.addEnabled = true,
  });

  final Topic topic;
  final Color accent;
  final AppState state;
  final VoidCallback onAddFile;
  final bool addEnabled;

  @override
  Widget build(BuildContext context) {
    final isMain = topic.isMain;
    final s = state.strings;

    return SizedBox(
      height: AppTopicHeaderMetrics.scrollTopInset,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppTopicHeaderMetrics.horizontalMargin,
          AppTopicHeaderMetrics.floatMargin,
          AppTopicHeaderMetrics.horizontalMargin,
          0,
        ),
        child: SizedBox(
          height: AppTopicHeaderMetrics.headerHeight,
          child: Row(
            children: [
              if (!isMain) ...[
                TopicEmoji(value: topic.icon, size: 16),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  state.topicHeadline(topic),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.noteTitleStyle.copyWith(
                    fontSize: 15,
                    height: 1.2,
                    color: AppColors.text.withValues(alpha: 0.94),
                  ),
                ),
              ),
              const SizedBox(width: AppTopicHeaderMetrics.headerGap),
              if (isMain) ...[
                NowBadge(
                  state,
                  GlassCircleButton(
                    size: AppTopicHeaderMetrics.addButtonSize,
                    iconSize: 20,
                    tooltip: nowLabel(state.strings.isRtl),
                    icon: AppIcons.pending,
                    onPressed: () => state.toggleTopicMode(TopicMode.tasksNow),
                  ),
                ),
                const SizedBox(width: 6),
                Opacity(
                  opacity: addEnabled ? 1 : 0.35,
                  child: GlassCircleButton(
                    tooltip: s['bringFile'],
                    icon: AppIcons.bringFile,
                    onPressed: addEnabled
                        ? () => state.toggleTopicMode(TopicMode.bring)
                        : () {},
                    size: AppTopicHeaderMetrics.addButtonSize,
                    iconSize: 20,
                  ),
                ),
                const SizedBox(width: AppTopicHeaderMetrics.headerGap),
              ],
              if (!isMain) ...[
                GlassCircleButton(
                  tooltip: s['boardWindows'],
                  icon: AppIcons.layout,
                  onPressed: () => state.toggleTopicMode(TopicMode.windows),
                  size: AppTopicHeaderMetrics.addButtonSize,
                  iconSize: 20,
                ),
                const SizedBox(width: AppTopicHeaderMetrics.headerGap),
              ],
              Opacity(
                opacity: addEnabled ? 1 : 0.35,
                child: GlassCircleButton(
                  tooltip: s['addFile'],
                  icon: AppIcons.add,
                  onPressed: addEnabled ? onAddFile : () {},
                  size: AppTopicHeaderMetrics.addButtonSize,
                  iconSize: 20,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
