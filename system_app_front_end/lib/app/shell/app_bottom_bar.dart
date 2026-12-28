import '../../features/information_boards/board_page.dart';
import 'package:flutter/material.dart';

import '../app_state.dart';
import '../../infrastructure/localization/app_strings.dart';
import '../../infrastructure/platform/app_form_factor.dart';
import '../../infrastructure/ui/app_colors.dart';
import '../../infrastructure/ui/app_icons.dart';
import '../../infrastructure/ui/app_typography.dart';
import '../../infrastructure/ui/confirm_dialog.dart';
import '../../infrastructure/ui/glass_surface.dart';
import '../layout/topic_presentation.dart';
import '../layout/file_layout_picker.dart';
import '../layout/file_layouts.dart';
import '../shortcuts/app_shortcuts.dart';
import '../shortcuts/shortcut_catalog.dart';
import '../../features/ai_actions/agent_chat.dart';
import '../../features/ai_actions/ai_running_status.dart';
import '../../features/ai_actions/ai_tool_bar.dart';
import '../../features/automations/automation_dialog.dart';
import '../../features/documents/editor/document_editor_controller.dart';
import '../../features/documents/editor/document_insert_bar.dart';
import '../../features/embedded_items/diagram/diagram_graph_config_dialog.dart';
import '../../features/embedded_items/diagram/diagram_tag_filter_bar.dart';
import 'chrome_anchors.dart';
import 'dismiss_focus_on_outside_tap.dart';
import 'preferences_dialog.dart';
import 'scrollable_toolbar_row.dart';
import '../../features/tasks/views/view_chrome_menu.dart';

abstract final class AppBottomBarMetrics {
  static const barHeight = 48.0;
  static const floatMargin = 12.0;
  static const scrollInset = 72.0;

  static const phoneSegmentHeight = 42.0;
  static const phoneFloatMargin = 5.0;
  static const phoneFooterStripe = 3.0;
  static const phoneSegmentGap = 14.0;
  static const phonePeekInset = 7.0;
  static const phoneVerticalPeek = 4.0;
  static const phoneOmbreFade = 16.0;

  /// Phone tools row (top or bottom), floating on the ombre.
  static const phoneBarHeight = phoneFloatMargin * 2 + phoneSegmentHeight;

    /// Extra scroll room under the last view frame so phone editing can bring
    /// lower cards above the keyboard (Scaffold already shrinks the body).
    static const phoneViewEndBreathFactor = 0.48;

    static double phoneViewEndBreath(double screenHeight) =>
        screenHeight * phoneViewEndBreathFactor;

  static double segmentHeight({required bool phone}) =>
      phone ? phoneSegmentHeight : barHeight;
}

abstract final class AppTopicHeaderMetrics {
  static const headerHeight = 32.0;
  static const addButtonSize = 32.0;
  static const headerGap = 8.0;
  static const horizontalMargin = 16.0;
  static const floatMargin = 6.0;
  static const scrollTopInset = 38.0;
}

const _iconSize = 25.0;
const _iconTapPadding = 4.0;
const _segmentPadding = EdgeInsets.symmetric(horizontal: 4);

class AppBottomBar extends StatelessWidget {
  const AppBottomBar({super.key, required this.state});

  final AppState state;

  bool get _showArrange =>
      !isPhoneLayout &&
      !state.isArchiveMode &&
      !state.isViewMode &&
      !state.isDiagramMode &&
      state.selectedDetail != null;

  bool get _showArchiveDelete =>
      state.isArchiveMode && state.archiveTotalCount > 0;

  @override
  Widget build(BuildContext context) {
    // Rebuild for both app state and editor focus, so the insert segment
    // appears in the centered group when a document is active.
    return KeepEditorFocus(
      child: ListenableBuilder(
        listenable: Listenable.merge([state, state.guide, DocumentEditorRegistry.notifier]),
        builder: (context, _) => _buildBar(context),
      ),
    );
  }

  Widget _buildBar(BuildContext context) {
    final s = state.strings;
    final canAi = state.canUseAiTools && !AgentChatHost.isOpen(context);
    final hasEditor = state.selectedBoardId == null && DocumentEditorRegistry.active != null;
    final diagramMode = state.isDiagramMode;

    final chrome = _chromeSegment(context, s);
    final center = _centerSegments(context, s, canAi);

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(
          20, AppBottomBarMetrics.floatMargin - 8,
          20 + AgentChatHost.reservedWidth(context), AppBottomBarMetrics.floatMargin - 8,
        ),
        child: ScrollableToolbarRow(
          leading: chrome,
          content: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (diagramMode) ...[
                SizedBox(width: 280, child: DiagramTagFilterBar(state: state)),
                if (center.isNotEmpty) const SizedBox(width: 8),
              ] else ...[
                if (state.isViewMode && !state.isGuide && state.selectedBoardId == null) ...[
                  ViewEmojiInsertBar(state: state),
                  if (center.isNotEmpty) const SizedBox(width: 8),
                ],
                if (hasEditor) ...[
                  DocumentInsertBar(state: state, embedded: true),
                  if (center.isNotEmpty) const SizedBox(width: 8),
                ],
              ],
              ...center,
            ],
          ),
        ),
      ),
    );
  }

  Widget _chromeSegment(BuildContext context, AppStrings s) {
    return GlassBarSegment(
      height: AppBottomBarMetrics.barHeight,
      padding: _segmentPadding,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _BarIconButton(
            buttonKey: ChromeAnchors.preferencesButton,
            tooltip: s['preferences'],
            icon: AppIcons.preferences,
            onPressed: () async {
              if (await state.presentation.leave() && context.mounted) {
                await showPreferencesDialog(context: context, state: state);
              }
            },
          ),
          _BarIconButton(
            tooltip: s['automations'],
            icon: AppIcons.automations,
            onPressed: () async {
              if (await state.presentation.leave() && context.mounted) {
                await showAutomationDialog(context: context, state: state);
              }
            },
          ),
          if (state.isDiagramMode)
            _BarIconButton(
              tooltip: s['diagramGraphConfig'],
              icon: AppIcons.diagramGraphConfig,
              onPressed: () =>
                  showDiagramGraphConfigDialog(context: context, state: state),
            ),
          if (_showArrange || (state.isGuide && !state.isProduction)) ...[
            if (state.isGuide ? state.guide.layout != FileLayouts.grid : state.canBrowse)
              ListenableBuilder(
                listenable: state.presentation,
                builder: (context, _) => _BarIconButton(
                  tooltip: _shortcutTooltip(state, s['browseFiles'], ShortcutActionIds.browseFiles),
                  icon: AppIcons.swap,
                  active: state.isGuide ? state.guide.browsing : state.presentation.browsing,
                  onPressed: state.isGuide ? () => state.guide.toggleBrowse?.call() : () => state.toggleTopicMode(TopicMode.browse),
                ),
              ),
            _BarIconButton(
              tooltip: _shortcutTooltip(
                state,
                s['layout'],
                ShortcutActionIds.openFileLayout,
              ),
              icon: AppIcons.layout,
              onPressed: () async {
                if (await state.presentation.leave() && context.mounted) {
                  await showFileLayoutPicker(context, state);
                }
              },
            ),
          ],
          if (_showArrange) ...[
            _BarIconButton(
              tooltip: _shortcutTooltip(
                state,
                s['arrangeFiles'],
                ShortcutActionIds.openArrange,
              ),
              icon: AppIcons.arrange,
              onPressed: () => state.toggleTopicMode(TopicMode.arrange),
            ),
          ],
          if (_showArchiveDelete)
            _BarIconButton(
              tooltip: state.archiveDeleteMode
                  ? (state.archiveDeleteSelection.isEmpty
                        ? s['archiveDeleteDone']
                        : s['archiveDeleteConfirm'])
                  : s['archiveDeleteSelect'],
              icon: AppIcons.trash,
              active: state.archiveDeleteMode,
              onPressed: () => _handleArchiveDelete(context),
            ),
        ],
      ),
    );
  }

  List<Widget> _centerSegments(BuildContext context, AppStrings s, bool canAi) {
    return [
      if (_showArchiveDelete && state.archiveDeleteMode) ...[
        GlassBarSegment(
          height: AppBottomBarMetrics.barHeight,
          padding: _segmentPadding,
          child: TextButton(
            onPressed: state.archiveDeleteSelection.isEmpty
                ? null
                : () => _confirmArchiveDelete(context),
            child: Text(
              s['archiveDeleteConfirm'],
              style: AppTypography.metaStyle.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        if (canAi || state.aiRunning) const SizedBox(width: 8),
      ],
      if (canAi)
        GlassBarSegment(
          style: AppGlassStyle.aiAccent,
          height: AppBottomBarMetrics.barHeight,
          padding: _segmentPadding,
          label: 'AI',
          labelOnBorder: true,
          child: AiToolBar(state: state, compact: true),
        ),
        if (state.aiRunning && !AgentChatHost.isOpen(context)) ...[
          if (canAi) const SizedBox(width: 8),
          AiRunningStatus(state: state),
        ],
    ];
  }

  Future<void> _handleArchiveDelete(BuildContext context) async {
    if (!state.archiveDeleteMode) {
      state.toggleArchiveDeleteMode();
      return;
    }
    if (state.archiveDeleteSelection.isEmpty) {
      state.toggleArchiveDeleteMode();
      return;
    }
    await _confirmArchiveDelete(context);
  }

  Future<void> _confirmArchiveDelete(BuildContext context) async {
    final s = state.strings;
    final count = state.archiveDeleteSelection.length;
    final ok = await showAppConfirmDialog(
      context: context,
      title: s['archiveDeleteTitle'],
      message: s.archiveDeleteBody(count),
      confirmLabel: s['delete'],
      cancelLabel: s['cancel'],
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    await state.deleteSelectedArchiveFiles();
  }
}

/// Phone topic tools: the same parts as the desktop bar, in one horizontally
/// scrolling row. File-carousel swipes and this strip are separate hit targets.
class PhoneBottomBar extends StatelessWidget {
  const PhoneBottomBar({super.key, required this.state});

  final AppState state;

  static bool showInsert(AppState state) =>
      !state.isArchiveMode &&
      !state.isViewMode &&
      !state.isDiagramMode &&
      DocumentEditorRegistry.active != null;

  static bool showAi(AppState state) => state.canUseAiTools || state.aiRunning;

  static bool showArrange(AppState state) =>
      !state.isArchiveMode &&
      !state.isViewMode &&
      !state.isDiagramMode &&
      state.selectedDetail != null;

  static bool showArchiveDeleteConfirm(AppState state) =>
      state.isArchiveMode &&
      state.archiveDeleteMode &&
      state.archiveDeleteSelection.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    return KeepEditorFocus(
      child: ListenableBuilder(
        listenable: Listenable.merge([
          state,
          DocumentEditorRegistry.notifier,
          DocumentEditorRegistry.objectGateNotifier,
          ViewChromeRegistry.notifier,
        ]),
        builder: (context, _) => _buildBar(context),
      ),
    );
  }

  Widget _buildBar(BuildContext context) {
    final s = state.strings;
    final viewChrome = ViewChromeRegistry.active;
    final objectPad = _objectPad(s);
    final parts = <Widget>[
      ?objectPad,
      _chromeSegment(context, s),
      if (state.isDiagramMode)
        DiagramTagFilterBar(state: state),
      if (state.selectedBoardId case final id?) BoardBar(state: state, id: id),
      if (state.isViewMode && !state.isGuide && state.selectedBoardId == null && viewChrome != null)
        ViewChromeMenu(
          state: state,
          displayMode: state.viewDisplayMode,
          frameReorderMode: viewChrome.frameReorderMode,
          onToggleDisplayMode: viewChrome.onToggleDisplayMode,
          onAddSection: viewChrome.onAddSection,
          onStartFrameReorder: viewChrome.onStartFrameReorder,
        ),
      if (state.isViewMode && !state.isGuide && state.selectedBoardId == null) ViewEmojiInsertBar(state: state),
      if (showInsert(state)) DocumentInsertBar(state: state, embedded: true),
      if (showArchiveDeleteConfirm(state)) _archiveConfirmSegment(context, s),
      if (showAi(state) && !AgentChatHost.isOpen(context)) _aiSegment(),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        12,
        AppBottomBarMetrics.phoneFloatMargin,
        12,
        AppBottomBarMetrics.phoneFloatMargin,
      ),
      child: SingleChildScrollView(
        primary: false,
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < parts.length; i++) ...[
              if (i > 0)
                const SizedBox(width: AppBottomBarMetrics.phoneSegmentGap),
              parts[i],
            ],
          ],
        ),
      ),
    );
  }

  Widget _chromeSegment(BuildContext context, AppStrings s) {
    return GlassBarSegment(
      style: AppGlassStyle.phoneFloating,
      height: AppBottomBarMetrics.phoneSegmentHeight,
      padding: _segmentPadding,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _BarIconButton(
            buttonKey: ChromeAnchors.preferencesButton,
            tooltip: s['preferences'],
            icon: AppIcons.preferences,
            onPressed: () async {
              if (await state.presentation.leave() && context.mounted) {
                await showPreferencesDialog(context: context, state: state);
              }
            },
          ),
          _BarIconButton(
            tooltip: s['automations'],
            icon: AppIcons.automations,
            onPressed: () async {
              if (await state.presentation.leave() && context.mounted) {
                await showAutomationDialog(context: context, state: state);
              }
            },
          ),
          if (state.isDiagramMode)
            _BarIconButton(
              tooltip: s['diagramGraphConfig'],
              icon: AppIcons.diagramGraphConfig,
              onPressed: () =>
                  showDiagramGraphConfigDialog(context: context, state: state),
            ),
          if (showArrange(state))
            _BarIconButton(
              tooltip: s['arrangeFiles'],
              icon: AppIcons.arrange,
              onPressed: () =>
                  state.toggleTopicMode(TopicMode.arrange),
            ),
          if (state.isArchiveMode && state.archiveTotalCount > 0)
            _BarIconButton(
              tooltip: state.archiveDeleteMode
                  ? (state.archiveDeleteSelection.isEmpty
                        ? s['archiveDeleteDone']
                        : s['archiveDeleteConfirm'])
                  : s['archiveDeleteSelect'],
              icon: AppIcons.trash,
              active: state.archiveDeleteMode,
              onPressed: () => _handleArchiveDelete(context),
            ),
        ],
      ),
    );
  }

  Widget _archiveConfirmSegment(BuildContext context, AppStrings s) {
    return GlassBarSegment(
      style: AppGlassStyle.phoneFloating,
      height: AppBottomBarMetrics.phoneSegmentHeight,
      padding: _segmentPadding,
      child: TextButton(
        onPressed: () => _confirmArchiveDelete(context),
        child: Text(
          s['archiveDeleteConfirm'],
          style: AppTypography.metaStyle.copyWith(fontWeight: FontWeight.w600),
        ),
      ),
    );
  }

  Widget _aiSegment() {
    return GlassBarSegment(
      style: AppGlassStyle.phoneAi,
      height: AppBottomBarMetrics.phoneSegmentHeight,
      padding: _segmentPadding,
      label: 'AI',
      labelOnBorder: true,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Opacity(
            opacity: state.aiRunning ? 0.28 : 1,
            child: IgnorePointer(
              ignoring: state.aiRunning,
              child: state.canUseAiTools
                  ? AiToolBar(state: state, compact: true)
                  : const SizedBox(width: 88),
            ),
          ),
          if (state.aiRunning)
            AiRunningStatus(state: state, overlay: true),
        ],
      ),
    );
  }

  Widget? _objectPad(AppStrings s) {
    final editor = DocumentEditorRegistry.active;
    if (editor == null) return null;
    final leave = editor.canLeaveObject?.call() ?? false;
    final enter = editor.canEnterObject?.call() ?? false;
    if (!leave && !enter) return null;
    return GlassBarSegment(
      style: AppGlassStyle.phoneFloating,
      height: AppBottomBarMetrics.phoneSegmentHeight,
      padding: _segmentPadding,
      child: ObjectArrowPad(
        leftTooltip: s['objectArrowLeft'],
        downTooltip: s['objectArrowDown'],
        upTooltip: s['objectArrowUp'],
        rightTooltip: s['objectArrowRight'],
        enterLeaveTooltip: leave ? s['objectLeave'] : s['objectEnter'],
        leave: leave,
        onNudge: (direction) => editor.nudgeObjectCaret?.call(direction),
        onEnterOrLeave: () {
          if (leave) {
            editor.leaveObject?.call();
          } else {
            editor.enterObject?.call();
          }
        },
      ),
    );
  }

  Future<void> _handleArchiveDelete(BuildContext context) async {
    if (!state.archiveDeleteMode) {
      state.toggleArchiveDeleteMode();
      return;
    }
    if (state.archiveDeleteSelection.isEmpty) {
      state.toggleArchiveDeleteMode();
      return;
    }
    await _confirmArchiveDelete(context);
  }

  Future<void> _confirmArchiveDelete(BuildContext context) async {
    final s = state.strings;
    final count = state.archiveDeleteSelection.length;
    final ok = await showAppConfirmDialog(
      context: context,
      title: s['archiveDeleteTitle'],
      message: s.archiveDeleteBody(count),
      confirmLabel: s['delete'],
      cancelLabel: s['cancel'],
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    await state.deleteSelectedArchiveFiles();
  }
}

/// Phone object-pad arrows. Physical left/right — never mirrors with the app UI.
///
/// The icons only *draw* a direction. Hebrew still means left is left.
class ObjectArrowPad extends StatelessWidget {
  const ObjectArrowPad({
    super.key,
    required this.leftTooltip,
    required this.downTooltip,
    required this.upTooltip,
    required this.rightTooltip,
    required this.enterLeaveTooltip,
    required this.leave,
    required this.onNudge,
    required this.onEnterOrLeave,
  });

  static const padKey = Key('object-arrow-pad');

  final String leftTooltip;
  final String downTooltip;
  final String upTooltip;
  final String rightTooltip;
  final String enterLeaveTooltip;
  final bool leave;
  final ValueChanged<AxisDirection> onNudge;
  final VoidCallback onEnterOrLeave;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Row(
        key: padKey,
        mainAxisSize: MainAxisSize.min,
        children: [
          _BarIconButton(
            tooltip: leftTooltip,
            icon: AppIcons.arrowLeft,
            textDirection: TextDirection.ltr,
            onPressed: () => onNudge(AxisDirection.left),
          ),
          _BarIconButton(
            tooltip: downTooltip,
            icon: AppIcons.arrowDown,
            textDirection: TextDirection.ltr,
            onPressed: () => onNudge(AxisDirection.down),
          ),
          _BarIconButton(
            tooltip: upTooltip,
            icon: AppIcons.arrowUp,
            textDirection: TextDirection.ltr,
            onPressed: () => onNudge(AxisDirection.up),
          ),
          _BarIconButton(
            tooltip: rightTooltip,
            icon: AppIcons.arrowRight,
            textDirection: TextDirection.ltr,
            onPressed: () => onNudge(AxisDirection.right),
          ),
          _BarIconButton(
            tooltip: enterLeaveTooltip,
            icon: leave ? AppIcons.leaveObject : AppIcons.enterObject,
            textDirection: TextDirection.ltr,
            active: leave,
            onPressed: onEnterOrLeave,
          ),
        ],
      ),
    );
  }
}

String _shortcutTooltip(AppState state, String label, String actionId) {
  final suffix = shortcutTooltipSuffix(state, actionId);
  return suffix == null ? label : '$label ($suffix)';
}

class _BarIconButton extends StatelessWidget {
  const _BarIconButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.active = false,
    this.buttonKey,
    this.textDirection,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;
  final bool active;
  final Key? buttonKey;
  final TextDirection? textDirection;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      key: buttonKey,
      tooltip: tooltip,
      padding: const EdgeInsets.all(_iconTapPadding),
      constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
      onPressed: onPressed,
      icon: AppIcon(
        icon,
        size: _iconSize,
        textDirection: textDirection,
        weight: isPhoneLayout ? AppIcon.phoneBarWeight : 200,
        color: active
            ? AppColors.primary.withValues(alpha: 0.96)
            : AppColors.text.withValues(alpha: isPhoneLayout ? 1 : 0.9),
      ),
    );
  }
}
