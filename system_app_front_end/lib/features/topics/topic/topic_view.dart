import '../../../app/arrange/work_source.dart';

import '../../../app/arrange/topic_tray.dart';
import '../../change_review/topic_review_queue.dart';
import 'package:flutter/material.dart';

import '../../../app/app_state.dart';
import '../../../infrastructure/platform/app_form_factor.dart';
import '../../documents/data/app_file.dart';
import '../data/topic.dart';
import 'topic_appearance.dart';
import 'topic_header.dart';
import 'phone_topic_view.dart';
import '../../../infrastructure/ui/app_colors.dart';
import '../../../infrastructure/ui/app_typography.dart';
import '../../../app/layout/file_layout_board.dart';
import '../../../app/layout/file_layouts.dart';
import '../../../app/shell/app_bottom_bar.dart';
import '../../../app/widgets/main_pane_loader.dart';
import '../../documents/add_file_dialog.dart';

/// The topic canvas. Desktop draws the files the layout has room for.
/// Phone draws every file in order, one at a time ([PhoneTopicView]).
/// On Home, visiting files from other topics sit in that same order.
///
/// Listens to [AppState] itself and only rebuilds when the open topic / files /
/// layout / language change — not on every `notifyListeners` (AI actions,
/// automations, embed payload patches). A parent [ListenableBuilder] around
/// this widget remounts Super Editor mid-keystroke and desyncs
/// [HardwareKeyboard].
class TopicView extends StatefulWidget {
  const TopicView({super.key, required this.state});

  final AppState state;

  @override
  State<TopicView> createState() => _TopicViewState();
}

class _TopicViewState extends State<TopicView> {
  AppState get state => widget.state;
  late Object _signature;
  int? _reviewedVisitTopicId;

  @override
  void initState() {
    super.initState();
    _signature = _canvasSignature(state);
    state.addListener(_onState);
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeReviewTopic());
  }

  @override
  void didUpdateWidget(covariant TopicView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state) {
      oldWidget.state.removeListener(_onState);
      _signature = _canvasSignature(state);
      state.addListener(_onState);
    }
  }

  @override
  void dispose() {
    state.removeListener(_onState);
    super.dispose();
  }

  void _onState() {
    _maybeReviewTopic();
    final next = _canvasSignature(state);
    if (next == _signature || !mounted) return;
    setState(() => _signature = next);
  }

  void _maybeReviewTopic() {
    if (!mounted) return;
    if (state.isViewMode || state.isArchiveMode || state.isDiagramMode) {
      _reviewedVisitTopicId = null;
      return;
    }
    final topic = state.selectedDetail?.topic;
    if (topic == null ||
        topic.id != state.selectedTopic?.id ||
        state.topicDetailStale ||
        state.reviewInteractionActive ||
        _reviewedVisitTopicId == topic.id)
      return;
    _reviewedVisitTopicId = topic.id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && state.selectedTopic?.id == topic.id && !state.isViewMode) {
        openTopicReviewQueue(context, state, topic.id);
      }
    });
  }

  /// What the canvas actually paints — not embed payloads, AI actions, etc.
  static Object _canvasSignature(AppState s) {
    final topic = s.selectedDetail?.topic ?? s.selectedTopic;
    final files = s.selectedDetail?.files;
    return Object.hash(
      s.loading,
      s.error,
      s.topicDetailStale,
      s.language,
      s.documentTextSize,
      topic?.id,
      topic?.name,
      topic?.icon,
      topic?.color,
      topic?.fileLayout,
      topic?.isMain,
      Object.hashAll([
        for (final file in files ?? const <AppFile>[])
          Object.hash(file.id, file.name, file.orderIndex),
      ]),
      Object.hashAll([
        for (final file
            in topic == null
                ? const <AppFile>[]
                : s.orderedFilesFor(topic, files ?? const <AppFile>[]))
          Object.hash(file.id, file.name, file.topicId),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (state.loading &&
        state.selectedDetail == null &&
        state.selectedTopic == null) {
      return const MainPaneLoader();
    }

    if (state.error != null &&
        state.selectedDetail == null &&
        state.selectedTopic == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(state.error!, textAlign: TextAlign.center),
            const SizedBox(height: AppSpacing.md),
            FilledButton(
              onPressed: () => state.initialize(),
              child: Text(state.strings['retry']),
            ),
          ],
        ),
      );
    }

    final detail = state.selectedDetail;
    if (detail == null && !state.topicDetailStale) {
      return Center(child: Text(state.strings['selectTopic']));
    }

    final topic = detail?.topic ?? state.selectedTopic;
    if (topic == null) {
      return Center(child: Text(state.strings['selectTopic']));
    }

    if (state.topicDetailStale) {
      return const MainPaneLoader();
    }

    if (isPhoneLayout) {
      return Stack(
        fit: StackFit.expand,
        children: [
          ListenableBuilder(
            listenable: state.presentation,
            builder: (context, _) => PhoneTopicView(
              state: state,
              topic: topic,
              files: state.presentation.previewOrder(
                state.orderedFilesFor(topic, detail!.files),
              ),
            ),
          ),
        ],
      );
    }

    final shown = state.shownFilesFor(topic, detail!.files);
    final accent = TopicAppearance.accentFor(topic);

    // The header floats over the files, so the canvas reserves its height at
    // the top and the bottom bar's at the bottom. Files begin right under the
    // header — a topic reads from its first file down, never from the middle.
    final canvasPadding = AppSpacing.canvasPadding.copyWith(
      top: AppSpacing.canvasPadding.top + AppTopicHeaderMetrics.scrollTopInset,
      bottom: AppSpacing.canvasPadding.bottom + AppBottomBarMetrics.scrollInset,
    );

    final canvas = Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: SingleChildScrollView(
            key: PageStorageKey('topic-scroll-${topic.id}'),
            padding: canvasPadding,
            child: shown.isEmpty
                ? _EmptyTopic(state: state)
                : ListenableBuilder(
                    listenable: state.presentation,
                    builder: (context, _) => _board(
                      context,
                      topic,
                      state.shownFilesFor(topic, detail.files),
                      canvasPadding,
                    ),
                  ),
          ),
        ),

        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: TopicHeader(
            topic: topic,
            accent: accent,
            state: state,
            onAddFile: () => _addFile(context, topic),
          ),
        ),
        TopicTray(state: state, topicId: topic.id),
      ],
    );
    return topic.isMain ? homeTarget(state, canvas) : canvas;
  }

  Widget _board(
    BuildContext context,
    Topic topic,
    List<AppFile> shown,
    EdgeInsets canvasPadding,
  ) {
    return FileLayoutBoard(
      topic: topic,
      files: shown,
      layoutId: state.layoutFor(topic),
      state: state,
      onDeleteFile: state.deleteFile,
      slotHeight: FileLayouts.primarySlotHeight(
        context,
        canvasPaddingTop: canvasPadding.top,
        canvasPaddingBottom: canvasPadding.bottom,
      ),
    );
  }

  Future<void> _addFile(BuildContext context, Topic topic) async {
    if (!await state.presentation.leave() || !context.mounted) return;
    final result = await showAddFileDialog(
      context: context,
      state: state,
      topic: topic,
    );
    if (result == null) return;
    await state.addFile(topic: topic, name: result.name);
  }
}

/// A topic with nothing in it yet. The header already carries the `+`, so this
/// says where to look rather than offering a second button.
class _EmptyTopic extends StatelessWidget {
  const _EmptyTopic({required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 64),
      child: Center(
        child: Text(
          state.strings['topicNoFiles'],
          textAlign: TextAlign.center,
          style: AppTypography.metaStyle,
        ),
      ),
    );
  }
}
