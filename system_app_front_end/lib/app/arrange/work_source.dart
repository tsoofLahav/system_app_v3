import 'package:flutter/material.dart';
import '../app_state.dart';
import '../../infrastructure/platform/app_form_factor.dart';
import '../layout/topic_presentation.dart';

typedef TraySource = ({TopicMode mode, int id});
String trayLabel(bool rtl) => rtl ? 'פתיחה בבר העליון' : 'Open in top tray';
String nowLabel(bool rtl) => rtl ? 'משימות עכשיו' : 'Tasks now';

Widget dragSource(
  AppState app,
  TopicMode mode,
  int id,
  String name,
  Widget child,
) {
  if (app.sidebarReorderMode || isPhoneLayout) return child;
  return Draggable<TraySource>(
    key: ValueKey((mode, id)),
    data: (mode: mode, id: id),
    feedback: Material(
      elevation: 4,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              mode == TopicMode.board
                  ? Icons.dashboard_outlined
                  : Icons.checklist,
              size: 18,
            ),
            const SizedBox(width: 6),
            Text(name),
          ],
        ),
      ),
    ),
    child: child,
  );
}

Widget homeTarget(AppState app, Widget child) => DragTarget<TraySource>(
  onAcceptWithDetails: (d) => app.openInTray(d.data.mode, d.data.id),
  builder: (context, items, _) => Stack(
    fit: StackFit.expand,
    children: [
      child,
      if (items.isNotEmpty)
        Positioned(
          top: 4,
          left: 6,
          right: 6,
          child: IgnorePointer(
            child: Container(
              height: 5,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primary,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
        ),
    ],
  ),
);

class NowBadge extends StatefulWidget {
  const NowBadge(this.app, this.child, {super.key});
  final AppState app;
  final Widget child;
  @override
  State<NowBadge> createState() => _NowBadgeState();
}

class _NowBadgeState extends State<NowBadge> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.app.taskViews.refresh();
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.app.taskViews,
    builder: (_, child) => Badge(
      isLabelVisible: widget.app.taskViews.active.isNotEmpty,
      child: child,
    ),
    child: widget.child,
  );
}
