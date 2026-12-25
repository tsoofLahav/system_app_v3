import 'package:flutter/material.dart';
import '../../app/app_state.dart';
import '../../app/widgets/topic_emoji.dart';
import '../../infrastructure/ui/adaptive_dialog.dart';
import '../../infrastructure/ui/dialog_choice_list.dart';
import '../../infrastructure/ui/dialog_field_style.dart';
import '../../infrastructure/ui/dialog_metrics.dart';
import '../../infrastructure/ui/app_typography.dart';
import 'data/topic.dart';

class TopicPicker<T> extends StatefulWidget {
  const TopicPicker({
    super.key,
    required this.state,
    required this.items,
    required this.title,
    required this.topicOf,
    this.label,
    this.initialIndex = 0,
    this.multiple,
    this.emptyLabel,
  });
  final AppState state;
  final String title;
  final List<T> items;
  final Topic? Function(T) topicOf;
  final String Function(T)? label;
  final int initialIndex;
  final List<int>? multiple;
  final String? emptyLabel;
  @override
  State<TopicPicker<T>> createState() => _PickerState<T>();
}

class _PickerState<T> extends State<TopicPicker<T>> {
  late final chosen = widget.multiple
      ?.where(
        (id) => !widget.state.allTopics.any((t) => t.id == id && t.isMain),
      )
      .toSet();
  String query = '';
  String name(T item) {
    final t = widget.topicOf(item);
    return t == null ? widget.label!(item) : widget.state.topicDisplayName(t);
  }

  void chooseItem(T item) {
    final ids = chosen;
    if (ids == null) {
      Navigator.pop(context, item);
      return;
    }
    final id = widget.topicOf(item)!.id;
    setState(() {
      if (!ids.add(id)) ids.remove(id);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state.strings;
    final rows = widget.items
        .where((item) => widget.topicOf(item)?.isMain != true)
        .where(
          (item) =>
              name(item).toLowerCase().contains(query) ||
              (widget.topicOf(item)?.name.toLowerCase().contains(query) ??
                  false),
        )
        .toList();
    final initial =
        query.isEmpty &&
            widget.initialIndex >= 0 &&
            widget.initialIndex < widget.items.length
        ? rows
              .indexOf(widget.items[widget.initialIndex])
              .clamp(0, widget.items.length)
        : 0;
    return AppAdaptiveDialogShell(
      title: Text(widget.title),
      width: AppDialogMetrics.wideWidth,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(s['cancel']),
        ),
        if (chosen != null)
          TextButton(
            onPressed: () => Navigator.pop(context, chosen!.toList()),
            child: Text(s['save']),
          ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppDialogField(
            label: s['searchTopics'],
            child: TextField(
              autofocus: true,
              style: AppTypography.noteBodyStyle,
              decoration: DialogFieldStyle.decoration(),
              onChanged: (v) => setState(() => query = v.trim().toLowerCase()),
              onSubmitted: (_) {
                if (rows.isNotEmpty) chooseItem(rows[initial]);
              },
            ),
          ),
          const SizedBox(height: DialogFieldStyle.fieldGap),
          if (rows.isEmpty)
            Text(
              widget.items.isEmpty
                  ? widget.emptyLabel ?? s['noTopicMatches']
                  : s['noTopicMatches'],
              style: AppTypography.noteBodyStyle,
            )
          else
            DialogChoiceList(
              key: ValueKey(query),
              autofocus: false,
              itemCount: rows.length,
              initialIndex: initial,
              maxHeight: 240,
              onActivate: (i) => chooseItem(rows[i]),
              itemBuilder: (context, i, _) {
                final item = rows[i];
                final t = widget.topicOf(item);
                return Row(
                  children: [
                    Expanded(
                      child: DialogChoiceText(
                        name(item),
                        leading: t == null
                            ? null
                            : TopicEmoji(value: t.icon, size: 18),
                      ),
                    ),
                    if (chosen?.contains(t?.id) ?? false)
                      const Icon(Icons.check, size: 17),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}
