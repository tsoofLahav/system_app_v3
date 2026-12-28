import 'package:flutter/material.dart';

import '../../../app/app_state.dart';
import 'scheduled_tasks_dialog.dart';
import '../../../infrastructure/ui/app_icons.dart';
import '../../../infrastructure/ui/windows/window_bar.dart';

/// Phone bottom bar talks to the open view pane through this.
class ViewChromeHost {
  const ViewChromeHost({
    required this.onToggleDisplayMode,
    required this.onAddSection,
    required this.onStartFrameReorder,
    required this.onToggleTaskReorder,
    required this.frameReorderMode,
  });

  final VoidCallback onToggleDisplayMode;
  final VoidCallback onAddSection;
  final VoidCallback onStartFrameReorder;
  final VoidCallback onToggleTaskReorder;
  final bool frameReorderMode;
}

class ViewChromeRegistry extends ChangeNotifier {
  ViewChromeRegistry._();
  static final instance = ViewChromeRegistry._();
  static ChangeNotifier get notifier => instance;
  static ViewChromeHost? active;

  static void attach(ViewChromeHost host) {
    active = host;
    instance.notifyListeners();
  }

  static void detach(ViewChromeHost host) {
    if (active != host) return;
    active = null;
    instance.notifyListeners();
  }
}

/// Compact floating chrome for the view page — same capsule language as the
/// bottom bar. On phone it sits in [PhoneBottomBar], not as a second overlay.
class ViewChromeMenu extends StatelessWidget {
  const ViewChromeMenu({
    super.key,
    required this.state,
    required this.displayMode,
    required this.frameReorderMode,
    required this.onToggleDisplayMode,
    required this.onAddSection,
    required this.onStartFrameReorder,
  });

  final AppState state;
  final ViewDisplayMode displayMode;
  final bool frameReorderMode;
  final VoidCallback onToggleDisplayMode;
  final VoidCallback onAddSection;

  /// Enters frame-reorder mode; exit is tap-outside-frames on the view pane.
  final VoidCallback onStartFrameReorder;

  @override
  Widget build(BuildContext context) {
    final s = state.strings;
    final bySection = displayMode != ViewDisplayMode.byTopic;

    return WindowBar(
      children: [
        WindowBarButton(
          tooltip: bySection ? s['switchToTopics'] : s['switchToSections'],
          icon: AppIcons.swap,
          onPressed: onToggleDisplayMode,
        ),
        WindowBarButton(
          tooltip: s['addSection'],
          icon: AppIcons.add,
          enabled: bySection,
          onPressed: bySection ? onAddSection : null,
        ),
        WindowBarButton(
          tooltip: s['scheduledTasks'],
          icon: AppIcons.scheduledTasks,
          onPressed: () => showScheduledTasks(context, state),
        ),
        WindowBarButton(
          tooltip: bySection ? s['reorderSections'] : s['reorderTopics'],
          icon: AppIcons.arrange,
          active: frameReorderMode,
          onPressed: frameReorderMode ? null : onStartFrameReorder,
        ),
      ],
    );
  }
}
