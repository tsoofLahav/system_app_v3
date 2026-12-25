import 'package:flutter/material.dart';

/// ReorderableListView owns the pointer during a reorder, so ordinary
/// DragTargets cannot receive its proxy. Both trays resolve the same painted
/// document bounds using the original pointer in global coordinates.
class FileDropController {
  final _slots = <_FileDropSlotState>{};
  final hover = ValueNotifier<int?>(null);
  final outside = ValueNotifier<bool>(false);
  void track(Offset point) {
    outside.value = true;
    hover.value = _slots
        .where((slot) => slot.contains(point))
        .firstOrNull
        ?.widget
        .fileId;
  }

  void clear() {
    hover.value = null;
    outside.value = false;
  }

  void dispose() {
    hover.dispose();
    outside.dispose();
  }
}

class FileDropSlot extends StatefulWidget {
  const FileDropSlot({
    super.key,
    required this.controller,
    required this.fileId,
    required this.child,
  });
  final FileDropController controller;
  final int fileId;
  final Widget child;
  @override
  State<FileDropSlot> createState() => _FileDropSlotState();
}

class _FileDropSlotState extends State<FileDropSlot> {
  bool contains(Offset point) {
    if (!mounted) return false;
    final box = context.findRenderObject() as RenderBox?;
    return box != null &&
        box.attached &&
        box.hasSize &&
        box.size.contains(box.globalToLocal(point));
  }

  @override
  void initState() {
    super.initState();
    widget.controller._slots.add(this);
  }

  @override
  void didUpdateWidget(FileDropSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller._slots.remove(this);
      widget.controller._slots.add(this);
    }
  }

  @override
  void dispose() {
    widget.controller._slots.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int?>(
    valueListenable: widget.controller.hover,
    child: widget.child,
    builder: (context, id, child) {
      final accent = Theme.of(context).colorScheme.primary;
      return DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: id == widget.fileId ? accent.withValues(alpha: .10) : null,
          border: id == widget.fileId
              ? Border.all(color: accent, width: 3)
              : null,
        ),
        child: child,
      );
    },
  );
}
