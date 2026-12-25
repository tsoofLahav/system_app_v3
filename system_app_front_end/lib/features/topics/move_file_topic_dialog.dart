import 'package:flutter/material.dart';

import '../../app/app_state.dart';
import 'data/topic.dart';
import 'topic_picker.dart';
import '../../infrastructure/ui/adaptive_dialog.dart';

Future<Topic?> showMoveFileTopicDialog({
  required BuildContext context,
  required AppState state,
  required int currentTopicId,
}) {
  return showAppDialog<Topic>(
    context: context,
    builder: (_) =>
        MoveFileTopicDialog(state: state, currentTopicId: currentTopicId),
  );
}

class MoveFileTopicDialog extends StatelessWidget {
  const MoveFileTopicDialog({
    super.key,
    required this.state,
    required this.currentTopicId,
  });

  final AppState state;
  final int currentTopicId;

  @override
  Widget build(BuildContext context) {
    final s = state.strings;
    final targets = state.activeTopics
        .where((topic) => topic.id != currentTopicId)
        .toList();

    return TopicPicker<Topic>(
      state: state,
      items: targets,
      title: s['moveFileToTopic'],
      emptyLabel: s['moveFileNoOtherTopics'],
      topicOf: (t) => t,
    );
  }
}
