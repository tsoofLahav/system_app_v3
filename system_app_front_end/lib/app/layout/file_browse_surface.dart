import 'dart:async';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../features/documents/editor/editor_key_handoff.dart';
import 'file_layouts.dart';

/// A page is exactly one document slot including the gap after it.
/// The outside clip removes only the last trailing gap.
class FileBrowseSurface extends StatefulWidget {
  const FileBrowseSurface({
    super.key,
    required this.vertical,
    required this.capacity,
    required this.length,
    required this.initial,
    required this.builder,
    required this.onPin,
    required this.onCancel,
    required this.onVisible,
  });
  final bool vertical;
  final int capacity, length, initial;
  final IndexedWidgetBuilder builder;
  final ValueChanged<int> onPin, onVisible;
  final VoidCallback onCancel;
  @override
  State<FileBrowseSurface> createState() => _FileBrowseSurfaceState();
}

class _FileBrowseSurfaceState extends State<FileBrowseSurface> {
  late final pages = PageController(
    initialPage: widget.initial,
    viewportFraction: 1 / widget.capacity,
    keepPage: false,
  );
  late int target = widget.initial;
  bool pinning = false;
  Timer? wheel;
  final focus = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      runWhenKeyboardIdle(() {
        if (mounted) focus.requestFocus();
      });
    });
  }

  int get last => widget.length - widget.capacity;
  bool get rtl => Directionality.of(context) == TextDirection.rtl;
  @override
  void dispose() {
    wheel?.cancel();
    focus.dispose();
    pages.dispose();
    super.dispose();
  }

  Future<void> animate(int i) async {
    target = i.clamp(0, last);
    await pages.animateToPage(
      target,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  void step(int d) {
    if (pinning) return;
    runWhenKeyboardIdle(() {
      if (mounted && !pinning) animate(target + d);
    });
  }

  Future<void> pin(int i) async {
    if (pinning) return;
    pinning = true;
    final nearest = (pages.page ?? target.toDouble())
        .round()
        .clamp(i - widget.capacity + 1, i)
        .clamp(0, last);
    if ((pages.page! - nearest).abs() > .001) await animate(nearest);
    await whenKeyboardIdle();
    if (mounted) widget.onPin(nearest);
  }

  void signal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      if (wheel?.isActive ?? false) return;
      final d = event.scrollDelta;
      final value = d.dx.abs() > d.dy.abs()
          ? d.dx * (rtl && !widget.vertical ? -1 : 1)
          : d.dy;
      if (value != 0) step(value.sign.toInt());
      wheel = Timer(const Duration(milliseconds: 180), () {});
    });
  }

  @override
  Widget build(BuildContext context) {
    const gap = AppLayoutSpacing.gap;
    return Focus(
      focusNode: focus,
      onKeyEvent: (_, e) {
        if (e is KeyUpEvent) return KeyEventResult.ignored;
        final key = e.logicalKey;
        if (key == LogicalKeyboardKey.escape) {
          widget.onCancel();
        } else if (key == LogicalKeyboardKey.enter) {
          pin(target);
        } else if (widget.vertical && key == LogicalKeyboardKey.arrowDown) {
          step(1);
        } else if (widget.vertical && key == LogicalKeyboardKey.arrowUp) {
          step(-1);
        } else if (!widget.vertical && key == LogicalKeyboardKey.arrowRight) {
          step(rtl ? -1 : 1);
        } else if (!widget.vertical && key == LogicalKeyboardKey.arrowLeft) {
          step(rtl ? 1 : -1);
        } else {
          return KeyEventResult.ignored;
        }
        return KeyEventResult.handled;
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          PositionedDirectional(
            top: 0,
            start: 0,
            end: widget.vertical ? 0 : -gap,
            bottom: widget.vertical ? -gap : 0,
            child: NotificationListener<ScrollEndNotification>(
              onNotification: (n) {
                if (n.depth == 0 && pages.hasClients) {
                  target = pages.page!.round().clamp(0, last);
                }
                return false;
              },
              child: PageView.builder(
                controller: pages,
                padEnds: false,
                allowImplicitScrolling: true,
                scrollDirection: widget.vertical
                    ? Axis.vertical
                    : Axis.horizontal,
                onPageChanged: (i) => widget.onVisible(i.clamp(0, last)),
                itemCount: widget.length,
                itemBuilder: (context, i) => Listener(
                  onPointerSignal: signal,
                  behavior: HitTestBehavior.opaque,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => pin(i),
                    child: Padding(
                      padding: EdgeInsetsDirectional.only(
                        end: widget.vertical ? 0 : gap,
                        bottom: widget.vertical ? gap : 0,
                      ),
                      child: ExcludeFocus(
                        child: IgnorePointer(child: widget.builder(context, i)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
