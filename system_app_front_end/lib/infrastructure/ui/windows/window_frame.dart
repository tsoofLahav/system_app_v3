import 'package:flutter/gestures.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import '../note_widgets.dart';
import '../glass_surface.dart';
import '../app_colors.dart';
import '../top_tray.dart';

abstract final class WindowMetrics {
  static const size = 260.0;
  static const gap = 12.0;
  static const traySize = 232.0;
  static const trayGap = 8.0;
}

class WindowStrip extends StatelessWidget {
  const WindowStrip({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) =>
      HorizontalStrip(gap: WindowMetrics.trayGap, children: children);
}

class WindowGrid extends StatelessWidget {
  const WindowGrid({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: WindowMetrics.gap,
    runSpacing: WindowMetrics.gap,
    children: children,
  );
}

class WindowFrame extends StatefulWidget {
  const WindowFrame({
    super.key,
    required this.header,
    required this.body,
    this.footer,
    this.bodyScrollController,
    this.accent,
    this.seed,
    this.draggingTasks = false,
    this.glass = false,
  });
  final Widget header, body;
  final Widget? footer;
  final ScrollController? bodyScrollController;
  final Color? accent;
  final int? seed;
  final bool draggingTasks;
  final bool glass;

  @override
  State<WindowFrame> createState() => _WindowFrameState();
}

class _WindowFrameState extends State<WindowFrame> {
  final scroll = ScrollController();
  Timer? timer;
  double step = 0;
  final viewport = GlobalKey();

  void stop() {
    timer?.cancel();
    timer = null;
  }

  void move(Offset point) {
    final box = viewport.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final p = box.globalToLocal(point);
    if (!box.size.contains(p)) return stop();
    step = p.dy < 32
        ? -6
        : p.dy > box.size.height - 32
        ? 6
        : 0;
    if (step == 0) return stop();
    timer ??= Timer.periodic(const Duration(milliseconds: 24), (_) {
      if (!scroll.hasClients || !widget.draggingTasks) return stop();
      scroll.jumpTo(
        (scroll.offset + step).clamp(0.0, scroll.position.maxScrollExtent),
      );
    });
  }

  @override
  void dispose() {
    stop();
    if (widget.draggingTasks) _track(false);
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final compact =
        context.findAncestorWidgetOfExactType<WindowStrip>() != null;
    final content = SingleChildScrollView(
      key: viewport,
      controller: widget.bodyScrollController ?? scroll,
      primary: false,
      child: widget.body,
    );
    final panel = Padding(
      padding: compact
          ? const EdgeInsets.fromLTRB(10, 8, 10, 10)
          : const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          widget.header,
          SizedBox(height: compact ? 5 : 8),
          Expanded(child: content),
          if (widget.footer != null) widget.footer!,
        ],
      ),
    );
    return SizedBox.square(
      dimension: compact ? WindowMetrics.traySize : WindowMetrics.size,
      child: widget.glass
          ? GlassSurface(
              borderRadius: BorderRadius.circular(AppGlassStyle.floatingRadius),
              blurSigma: 22,
              tintOpacity: .9,
              tintColor: AppColors.glassTint,
              border: Border.all(
                color: AppColors.noteBorder.withValues(alpha: .5),
              ),
              child: panel,
            )
          : NoteCard(
              topicAccent: widget.accent,
              fileId: widget.seed,
              child: panel,
            ),
    );
  }

  void _pointer(PointerEvent event) {
    if (event is PointerMoveEvent) move(event.position);
    if (event is PointerUpEvent || event is PointerCancelEvent) stop();
  }

  void _track(bool enabled) {
    final router = GestureBinding.instance.pointerRouter;
    if (enabled) {
      router.addGlobalRoute(_pointer);
    } else {
      router.removeGlobalRoute(_pointer);
      stop();
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.draggingTasks) _track(true);
  }

  @override
  void didUpdateWidget(WindowFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.draggingTasks != widget.draggingTasks)
      _track(widget.draggingTasks);
  }
}
