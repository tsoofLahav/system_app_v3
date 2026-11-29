import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/app_state.dart';
import '../../topics/tags/tag.dart';
import '../../../infrastructure/ui/adaptive_dialog.dart';
import '../../../infrastructure/ui/app_colors.dart';
import '../../../infrastructure/ui/app_typography.dart';
import '../../../infrastructure/ui/dialog_choice_list.dart';
import '../../topics/topic/topic_appearance.dart';
import '../data/object_embed.dart';

Future<void> showAssignObjectTagsDialog({
  required BuildContext context,
  required AppState state,
  required ObjectEmbed embed,
}) {
  return showAppDialog<void>(
    context: context,
    builder: (_) => _AssignObjectTagsDialog(state: state, embed: embed),
  );
}

class _AssignObjectTagsDialog extends StatefulWidget {
  const _AssignObjectTagsDialog({
    required this.state,
    required this.embed,
  });

  final AppState state;
  final ObjectEmbed embed;

  @override
  State<_AssignObjectTagsDialog> createState() =>
      _AssignObjectTagsDialogState();
}

class _AssignObjectTagsDialogState extends State<_AssignObjectTagsDialog> {
  late Set<int> _selected;

  @override
  void initState() {
    super.initState();
    _selected = {for (final t in widget.embed.tags) t.id};
  }

  Future<void> _toggle(AppTag tag) async {
    setState(() {
      if (_selected.contains(tag.id)) {
        _selected.remove(tag.id);
      } else {
        _selected.add(tag.id);
      }
    });
    await widget.state.setObjectTags(widget.embed, _selected.toList()..sort());
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state.strings;
    final tags = widget.state.objectTags;

    return AppAdaptiveDialogShell(
      title: Text(s['addTag']),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(s['ok']),
        ),
      ],
      child: tags.isEmpty
          ? Text(s['noTagsYet'], style: AppTypography.noteBodyStyle)
          : DialogChoiceList(
              itemCount: tags.length,
              maxHeight: 320,
              onActivate: (i) => unawaited(_toggle(tags[i])),
              itemBuilder: (context, i, _) {
                final tag = tags[i];
                final on = _selected.contains(tag.id);
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      Text(
                        tag.icon?.isNotEmpty == true
                            ? tag.icon!
                            : TopicAppearance.defaultEmoji,
                        style: const TextStyle(fontSize: 18),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          tag.name,
                          style: AppTypography.noteBodyStyle,
                        ),
                      ),
                      Icon(
                        on
                            ? Icons.check_box_rounded
                            : Icons.check_box_outline_blank_rounded,
                        color: on ? AppColors.primary : AppColors.textHint,
                        size: 22,
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
