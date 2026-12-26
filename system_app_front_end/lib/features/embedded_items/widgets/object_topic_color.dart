import 'package:flutter/material.dart';
import '../../../app/app_state.dart';
import '../../topics/topic/topic_appearance.dart';

/// Use the object's owning topic, including files brought onto Home.
Color objectTopicColor(AppState state, int fileId) {
  final file =
      state.filesById[fileId] ??
      state.selectedDetail?.files
          .where((file) => file.id == fileId)
          .firstOrNull;
  final topic = state.allTopics
      .where((topic) => topic.id == file?.topicId)
      .firstOrNull;
  return TopicAppearance.colorFromHex(topic?.color);
}
