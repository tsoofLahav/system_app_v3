import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../app_state.dart';
import '../../features/documents/editor/editor_key_handoff.dart';

/// Keep the same widget tree around the editable hero when Browse toggles.
class VisitSwipe extends StatefulWidget {
  const VisitSwipe({
    super.key,
    required this.state,
    required this.fileId,
    required this.sideways,
    required this.enabled,
    required this.child,
  });
  final AppState state;
  final int fileId;
  final bool sideways, enabled;
  final Widget child;
  @override
  State<VisitSwipe> createState() => _VisitSwipeState();
}

class _VisitSwipeState extends State<VisitSwipe> {
  double displacement = 0;
  bool dragging = false, busy = false;
  double get extent =>
      widget.sideways ? context.size!.width : context.size!.height;
  void update(DragUpdateDetails d) {
    if (busy) return;
    setState(() {
      dragging = true;
      displacement = (displacement + d.primaryDelta!).clamp(
        -extent,
        widget.sideways ? extent : 0.0,
      );
    });
  }

  void reset() => setState(() {
    dragging = false;
    displacement = 0;
  });
  void end(DragEndDetails d) {
    if (displacement.abs() >= extent * .30) {
      remove(displacement.sign);
    } else {
      reset();
    }
  }

  Future<void> remove(double sign) async {
    if (busy || !widget.enabled) return;
    final id = widget.fileId;
    final state = widget.state;
    setState(() {
      busy = true;
      dragging = false;
      displacement = sign * extent;
    });
    try {
      await Future<void>.delayed(const Duration(milliseconds: 150));
      await whenKeyboardIdle();
      if (mounted &&
          widget.fileId == id &&
          widget.enabled &&
          state.presentation.browsing &&
          state.isBroughtFile(id)) {
        await state.dismissBroughtFile(id);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      busy = false;
      if (mounted) reset();
    }
  }

  void signal(PointerSignalEvent event) {
    if (!widget.enabled || event is! PointerScrollEvent) return;
    final d = event.scrollDelta;
    final cross = widget.sideways
        ? d.dx.abs() > d.dy.abs() * 1.5
        : d.dy < 0 && -d.dy > d.dx.abs() * 1.5;
    if (!cross) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      final delta = widget.sideways ? d.dx : d.dy;
      if (widget.state.presentation.shouldDismiss(
        widget.fileId,
        event.timeStamp,
        delta,
      )) {
        remove(delta.sign);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final x = widget.enabled && widget.sideways;
    final y = widget.enabled && !widget.sideways;
    return Listener(
      onPointerSignal: signal,
      behavior: HitTestBehavior.opaque,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: x ? update : null,
        onHorizontalDragEnd: x ? end : null,
        onHorizontalDragCancel: x ? reset : null,
        onVerticalDragUpdate: y ? update : null,
        onVerticalDragEnd: y ? end : null,
        onVerticalDragCancel: y ? reset : null,
        child: ClipRect(
          child: AnimatedContainer(
            duration: dragging
                ? Duration.zero
                : const Duration(milliseconds: 150),
            curve: Curves.easeOut,
            transform: Matrix4.translationValues(
              x ? displacement : 0,
              y ? displacement : 0,
              0,
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}
