import 'package:flutter/material.dart';
import 'glass_surface.dart';

/// Floating surface for a single horizontal row below a page header.
class TopTray extends StatelessWidget {
  const TopTray({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 200),
    curve: Curves.easeOutCubic,
    builder: (context, value, content) => ClipRect(
      child: Align(
        alignment: Alignment.topCenter,
        heightFactor: value,
        child: content,
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
      child: GlassSurface(
        style: AppGlassStyle.dialog,
        borderRadius: BorderRadius.circular(AppGlassStyle.floatingRadius),
        padding: const EdgeInsets.all(10),
        child: SizedBox(
          width: double.infinity,
          child: SingleChildScrollView(primary: false, child: child),
        ),
      ),
    ),
  );
}

class HorizontalStrip extends StatefulWidget {
  const HorizontalStrip({super.key, required this.children, this.gap = 12});
  final List<Widget> children;
  final double gap;
  @override
  State<HorizontalStrip> createState() => _HorizontalStripState();
}

class _HorizontalStripState extends State<HorizontalStrip> {
  final controller = ScrollController();
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScrollConfiguration(
    behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
    child: Scrollbar(
      controller: controller,
      thumbVisibility: true,
      thickness: 3,
      child: SingleChildScrollView(
        controller: controller,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.only(bottom: 6),
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: widget.gap,
            children: widget.children,
          ),
        ),
      ),
    ),
  );
}
