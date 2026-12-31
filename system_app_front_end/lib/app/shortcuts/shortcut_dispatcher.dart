import 'package:flutter/material.dart';

import '../app_state.dart';
import '../../features/documents/data/app_file.dart';
import '../../features/documents/editor/document_editor_controller.dart';
import '../../features/documents/editor/editor_key_handoff.dart';
import '../../features/embedded_items/widgets/object_embed_widgets.dart';
import '../../features/documents/rich_text/block_text_actions.dart';
import '../../features/documents/rich_text/block_text_focus.dart';
import '../../features/documents/rich_text/text_emoji_picker.dart';
import '../../features/documents/rich_text/rich_table_editor.dart';
import '../../features/tasks/tasks/task_list_surface.dart';
import '../../features/tasks/views/assign_task_view_dialog.dart';
import '../../features/tasks/views/view_chrome_menu.dart';
import '../../infrastructure/platform/app_form_factor.dart';
import '../layout/topic_presentation.dart';
import '../layout/file_layout_picker.dart';
import '../../features/documents/add_file_dialog.dart';
import '../sidebar/sidebar_create_menu.dart';
import '../../features/ai_actions/agent_chat.dart';
import '../../features/ai_actions/agent_result_ui.dart';
import 'main_file_cycle.dart';
import 'shortcut_catalog.dart';

Future<void> dispatchShortcutAction(
  BuildContext context,
  AppState state,
  String actionId,
) async {
  if (state.isProduction && const {
    ShortcutActionIds.browseFiles, ShortcutActionIds.openFileLayout,
    ShortcutActionIds.toggleGridFileLayout,
  }.contains(actionId)) return;
  if (state.isGuide && actionId == ShortcutActionIds.browseFiles) {
    await whenKeyboardIdle();
    state.guide.toggleBrowse?.call();
    return;
  }
  final action = shortcutActionById(actionId);

  // A slot key fires whatever action sits in that seat on the AI bar, and does
  // nothing while the seat is empty.
  final slot = ShortcutActionIds.slotOfAiAction(actionId);
  if (slot != null) {
    if (!_contextAllows(state, ShortcutContextRequirement.aiContext)) return;
    final saved = state.aiActionInSlot(slot);
    if (saved == null) return;
    await runSavedAgentAction(context, state, saved);
    return;
  }

  if (action == null) return;
  if (!_contextAllows(state, action.context)) return;

  if (action.context == ShortcutContextRequirement.emojiPalette) {
    TextEmojiPalette.toggle(context, state.strings);
    return;
  }

  if (action.context == ShortcutContextRequirement.insertObject) {
    final insertType = action.insertType;
    if (insertType == null) return;
    // ⌘T inside an info adds an inner checklist line, not a task-list object.
    if (insertType == 'task_list') {
      final info = InfoEmbedState.keyboardFocus;
      if (info != null) {
        info.insertInnerChecklist();
        return;
      }
    }
    final controller = DocumentEditorRegistry.active;
    if (controller == null) return;
    await controller.insertAtBlock(insertType);
    return;
  }

  if (action.context == ShortcutContextRequirement.textFocus) {
    await _dispatchTextAction(action);
    return;
  }

  const trayActions = {
    ShortcutActionIds.bringFile,
    ShortcutActionIds.openArrange,
    ShortcutActionIds.browseFiles,
  };
  // Work trays coexist with the editor. Only navigation replaces them.
  const replacesWorkTray = {
    ShortcutActionIds.goHome,
    ShortcutActionIds.openFileLayout,
    ShortcutActionIds.toggleGridFileLayout,
    ShortcutActionIds.cycleMainFiles,
    ShortcutActionIds.cycleMainFilesBack,
  };
  if ((!state.presentation.hasWorkTray || replacesWorkTray.contains(actionId)) &&
      !trayActions.contains(actionId) &&
      state.presentation.mode != TopicMode.normal &&
      !await state.presentation.leave()) {
    return;
  }
  if (!context.mounted) return;
  switch (actionId) {
    case ShortcutActionIds.goHome:
      runWhenKeyboardIdle(() {
        if (!context.mounted) return;
        state.goHome();
      });
      return;
    case ShortcutActionIds.bringFile:
      await state.toggleTopicMode(TopicMode.bring);
      return;
    case ShortcutActionIds.openArrange:
      await state.toggleTopicMode(TopicMode.arrange);
      return;
    case ShortcutActionIds.browseFiles:
      await state.toggleTopicMode(TopicMode.browse);
      return;
    case ShortcutActionIds.openFileLayout:
      if (!context.mounted || isPhoneLayout) return;
      await showFileLayoutPicker(context, state);
      return;
    case ShortcutActionIds.toggleGridFileLayout:
      if (!context.mounted || isPhoneLayout) return;
      // Remounts the file board. Wait until keys are up so editors are not
      // disposed mid-KeyDown (NOTES.md — Editor keyboard safety).
      runWhenKeyboardIdle(() {
        if (!context.mounted) return;
        state.toggleGridFileLayout();
      });
      return;
    case ShortcutActionIds.cycleMainFiles:
      // Cmd+[ pushes the last file to the front in LTR, and the opposite in
      // RTL, so it always reads as "backward" relative to reading direction.
      await _cycleTopicFiles(context, state,
          reverse: Directionality.of(context) == TextDirection.rtl);
      return;
    case ShortcutActionIds.cycleMainFilesBack:
      // Cmd+] pushes the first file to the back in LTR, and the opposite in
      // RTL, so it always reads as "forward" relative to reading direction.
      await _cycleTopicFiles(context, state,
          reverse: Directionality.of(context) != TextDirection.rtl);
      return;
    case ShortcutActionIds.addTopic:
      await createTopicFromDialog(context, state);
      return;
    case ShortcutActionIds.addView:
      await createViewFromDialog(context, state);
      return;
    case ShortcutActionIds.addFile:
      final topic = state.selectedTopic;
      if (topic == null || !context.mounted) return;
      final fileResult = await showAddFileDialog(
        context: context,
        state: state,
        topic: topic,
      );
      if (fileResult == null) return;
      await state.addFile(topic: topic, name: fileResult.name);
      return;
    case ShortcutActionIds.assignTaskView:
      if (state.isViewMode) {
        final tasks = TaskListSurfaceState.tasksForPlace(state);
        if (tasks.isEmpty || !context.mounted) return;
        await showAssignTaskViewDialog(
          context: context,
          state: state,
          taskIds: [for (final t in tasks) t.id],
        );
        return;
      }
      final taskIds = TaskListSurfaceState.taskIdsForAssignView();
      if (taskIds.isEmpty || !context.mounted) return;
      await showAssignTaskViewDialog(
        context: context,
        state: state,
        taskIds: taskIds,
      );
      return;
    case ShortcutActionIds.aiConsult:
      AgentChatHost.toggle(context);
      return;
    case ShortcutActionIds.toggleLayoutMode:
      final next = state.viewDisplayMode == ViewDisplayMode.byTopic
          ? ViewDisplayMode.bySection
          : ViewDisplayMode.byTopic;
      runWhenKeyboardIdle(() {
        if (!context.mounted) return;
        state.setViewDisplayMode(next);
      });
      return;
    case ShortcutActionIds.toggleLanguage:
      runWhenKeyboardIdle(() {
        if (!context.mounted) return;
        state.toggleLanguage();
      });
      return;
    case ShortcutActionIds.addConnection:
      final info = InfoEmbedState.keyboardFocus;
      if (info != null) {
        info.insertInnerBulletList();
        return;
      }
      await DocumentEditorRegistry.active?.insertAtBlock('bullet_list');
      return;
    case ShortcutActionIds.connectInfo:
      final info = InfoEmbedState.keyboardFocus;
      if (info != null) {
        await info.connectInfoFromShortcut();
        return;
      }
      final list = TaskListSurfaceState.keyboardFocus;
      if (list != null) {
        await list.connectInfoFromShortcut();
        return;
      }
      final table = RichTableEditorState.keyboardFocus;
      if (table != null) {
        await table.connectInfoFromShortcut();
      }
      return;
    case ShortcutActionIds.toggleReorderMode:
      final list = TaskListSurfaceState.keyboardFocus;
      if (list != null) {
        list.toggleReorderMode();
        return;
      }
      final table = RichTableEditorState.keyboardFocus;
      if (table != null) {
        table.toggleReorderMode();
        return;
      }
      if (DocumentEditorRegistry.active?.toggleEmbedReorder?.call() == true) {
        return;
      }
      final viewChrome = ViewChromeRegistry.active;
      if (viewChrome != null) {
        viewChrome.onToggleTaskReorder();
        return;
      }
      state.toggleSidebarReorderMode();
      return;
    case ShortcutActionIds.toggleEmbedMoveMode:
      DocumentEditorRegistry.active?.toggleMoveMode?.call();
      return;
    default:
      return;
  }
}

bool shortcutHasTextFocus() {
  if (BlockTextFocusRegistry.hasFocus) return true;
  return DocumentEditorRegistry.active?.isFocused?.call() == true;
}

/// File body/object, or a view task title — not archive or the diagram.
bool emojiPaletteAvailable(AppState state) {
  if (state.isArchiveMode || state.isDiagramMode) return false;
  return DocumentEditorRegistry.active != null || state.isViewMode;
}

bool _contextAllows(AppState state, ShortcutContextRequirement requirement) {
  switch (requirement) {
    case ShortcutContextRequirement.none:
    case ShortcutContextRequirement.aiContext:
      return true;
    case ShortcutContextRequirement.topicMode:
      return _isTopicMode(state);
    case ShortcutContextRequirement.mainTopic:
      return _isTopicMode(state) && (state.selectedTopic?.isMain ?? false);
    case ShortcutContextRequirement.insertObject:
      return DocumentEditorRegistry.active != null;
    case ShortcutContextRequirement.emojiPalette:
      return emojiPaletteAvailable(state);
    case ShortcutContextRequirement.textFocus:
      return shortcutHasTextFocus();
    case ShortcutContextRequirement.toggleLayoutMode:
      return state.isViewMode && state.selectedView != null;
  }
}

bool _isTopicMode(AppState state) {
  return !state.isViewMode &&
      !state.isArchiveMode &&
      !state.isDiagramMode &&
      state.selectedTopic != null;
}

Future<void> _dispatchTextAction(ShortcutAction action) async {
  final textAction = action.textAction;
  if (textAction == null) return;

  if (BlockTextFocusRegistry.hasFocus) {
    await runBlockTextAction(textAction);
    return;
  }

  await DocumentEditorRegistry.active?.applyTextAction?.call(textAction);
}

Future<void> _cycleTopicFiles(
  BuildContext context,
  AppState state, {
  bool reverse = false,
}) async {
  final topic = state.selectedTopic;
  if (topic == null || !_isTopicMode(state)) return;
  final files = state.selectedDetail?.files ?? const <AppFile>[];
  final next = cycledTopicFileOrder(
    ordered: state.orderedFilesFor(topic, files),
    reverse: reverse,
  );
  if (next == null) return;
  // Chrome, not a text action. Waiting for KeyUp (`runWhenKeyboardIdle`) stalls
  // up to 500ms when no field is focused — Cmd stays "pressed" with no IME.
  await state.reorderTopicFiles(topic, ordered: next);
}
