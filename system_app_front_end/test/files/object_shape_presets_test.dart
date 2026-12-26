import 'package:system_app_front_end/features/embedded_items/widgets/object_topic_color.dart';
import 'package:system_app_front_end/features/documents/data/app_file.dart';
import 'package:system_app_front_end/features/topics/data/topic.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:system_app_front_end/app/app_state.dart';
import 'package:system_app_front_end/features/embedded_items/widgets/object_look.dart';
import 'package:system_app_front_end/features/embedded_items/widgets/table_embed.dart';
import 'package:system_app_front_end/features/embedded_items/widgets/object_embed_widgets.dart';
import 'package:system_app_front_end/features/embedded_items/data/object_embed.dart';
import 'package:system_app_front_end/features/embedded_items/data/table_payload.dart';
import 'package:system_app_front_end/infrastructure/ui/object_look_preview.dart';

void main() {
  test('frames follow the owning topic color and later color edits', () {
    final state = AppState();
    state.filesById[7] = const AppFile(id: 7, topicId: 2, name: 'Brought file');
    state.allTopics = const [
      Topic(id: 2, workspaceId: 1, name: 'Source', color: '#EF4444'),
    ];
    final red = objectTopicColor(state, 7);
    expect(red, const Color(0xFFEF4444));
    state.allTopics = const [
      Topic(id: 2, workspaceId: 1, name: 'Source', color: '#3B82F6'),
    ];
    final blue = objectTopicColor(state, 7);
    expect(blue, const Color(0xFF3B82F6));
    for (final look in ObjectLook.shapedLooks) {
      expect(
        shapedObjectDecoration(look, accent: red).gradient,
        isNot(shapedObjectDecoration(look, accent: blue).gradient),
      );
      expect(
        shapedObjectDecoration(look, accent: red).shadows!.first.color,
        isNot(shapedObjectDecoration(look, accent: blue).shadows!.first.color),
      );
    }
    state.dispose();
  });

  test('shape presets round-trip through info and chart table payloads', () {
    for (final look in ObjectLook.shapedLooks) {
      expect(ObjectLook.infoOf({'look': look}), look);
      expect(ObjectLook.tableOf({'look': look}), look);
      final payload = TableObjectPayload.normalize({
        'look': look,
        'rows': [
          [
            {'text': 'Label'},
          ],
          [
            {'text': '3'},
          ],
        ],
        'chart': {'enabled': true, 'chartType': 'bar'},
      });
      expect(payload['look'], look);
      expect(TableObjectPayload.chartEnabled(payload), isTrue);
      expect(tableLookHasOuterBox(look), isFalse);
    }
  });

  for (final direction in TextDirection.values) {
    for (final look in ObjectLook.shapedLooks) {
      testWidgets(
        '$look paints info, table, graph and previews in $direction',
        (tester) async {
          final state = AppState();
          await tester.pumpWidget(
            MaterialApp(
              home: Directionality(
                textDirection: direction,
                child: Scaffold(
                  body: SingleChildScrollView(
                    child: Column(
                      children: [
                        InfoEmbed(
                          embed: ObjectEmbed(
                            id: 1,
                            fileId: 1,
                            type: 'info',
                            payload: {'look': look},
                            information: const {
                              'title': 'Info מידע',
                              'body': '☐ Task\n• Note',
                            },
                          ),
                          blockId: 'embed:1',
                          state: state,
                          onRefresh: () {},
                        ),
                        for (final chart in [false, true])
                          TableEmbed(
                            embed: ObjectEmbed(
                              id: chart ? 3 : 2,
                              fileId: 1,
                              type: 'table',
                              payload: {
                                'look': look,
                                'rows': [
                                  [
                                    {'text': 'Value'},
                                  ],
                                  [
                                    {'text': '3'},
                                  ],
                                ],
                                if (chart)
                                  'chart': {
                                    'enabled': true,
                                    'chartType': 'bar',
                                  },
                              },
                            ),
                            blockId: chart ? 'embed:3' : 'embed:2',
                            state: state,
                            onPayloadChanged: (_) {},
                          ),
                        Row(
                          children: [
                            ObjectLookPreview(lookId: look, kind: 'info'),
                            ObjectLookPreview(lookId: look, kind: 'table'),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
          expect(find.byType(TableEmbed), findsNWidgets(2));
          expect(find.byType(ObjectLookPreview), findsNWidgets(2));
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
          state.dispose();
        },
      );
    }
  }
}
