import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:system_app_front_end/app/app_state.dart';
import 'package:system_app_front_end/features/embedded_items/data/object_embed.dart';
import 'package:system_app_front_end/features/embedded_items/widgets/table_embed.dart';
import 'package:system_app_front_end/features/embedded_items/widgets/table_chart.dart';

class DelayedState extends AppState {
  final gates = <Completer<void>>[];
  final writes = <Map<String, dynamic>>[];

  @override
  Future<void> updateObjectPayload(
    int id,
    Map<String, dynamic> payload, {
    bool notify = false,
  }) {
    writes.add(payload);
    final old = embedsByFileId[1]!.single;
    embedsByFileId[1] = [old.copyWith(payload: payload)];
    final gate = Completer<void>();
    gates.add(gate);
    return gate.future;
  }

  void poll() => notifyListeners();
}

void main() {
  testWidgets('column fold survives an embedded table save and reopen', (
    tester,
  ) async {
    final state = DelayedState();
    state.embedsByFileId[1] = [
      const ObjectEmbed(
        id: 1,
        fileId: 1,
        type: 'table',
        payload: {
          'rows': [
            [
              {'text': 'base'},
              {'text': 'keep'},
            ],
          ],
        },
      ),
    ];
    Future<void> open() => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TableEmbed(
            embed: state.embedsByFileId[1]!.single,
            blockId: 'embed:1',
            state: state,
            onPayloadChanged: (_) {},
          ),
        ),
      ),
    );
    await open();
    await tester.tap(find.byType(TextField).first, buttons: 2);
    await tester.pumpAndSettle();
    final action = find.text(
      state.strings.isRtl ? 'כיווץ עמודה' : 'Collapse column',
    );
    await tester.ensureVisible(action);
    await tester.tap(action);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 500));
    expect(state.writes.single['folded_columns'], [0]);
    state.gates.single.complete();
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await open();
    expect(find.byType(TextField), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('expand-0-0')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(state.writes.last.containsKey('folded_columns'), isFalse);
    expect(state.writes.last['rows'][0][0]['text'], 'base');
    state.gates.last.complete();
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });
  for (final direction in TextDirection.values) {
    testWidgets(
      'wide graph keeps all columns and reveals a new cell ($direction)',
      (tester) async {
        final state = DelayedState();
        final embed = ObjectEmbed(
          id: 1,
          fileId: 1,
          type: 'table',
          payload: {
            'rows': [
              [
                for (var i = 0; i < 9; i++) {'text': 'Label ${i + 1}'},
              ],
              [
                for (var i = 0; i < 9; i++) {'text': '${i + 1}'},
              ],
            ],
            'chart': {'enabled': true, 'chartType': 'bar'},
          },
        );
        state.embedsByFileId[1] = [embed];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Directionality(
                textDirection: direction,
                child: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: 320,
                    child: TableEmbed(
                      embed: embed,
                      blockId: 'embed:1',
                      state: state,
                      onPayloadChanged: (_) {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        final fields = find.byType(TextField);
        final plot = find.byType(TableChartView);
        final viewport = find.byType(TableChartViewport);
        expect(fields, findsNWidgets(18));
        expect(tester.getSize(plot).width, greaterThan(320));

        final lastLabel = fields.at(8);
        tester.widget<TextField>(lastLabel).focusNode!.requestFocus();
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(fields, findsNWidgets(20));
        final newLabel = fields.at(9);
        expect(tester.widget<TextField>(newLabel).focusNode!.hasFocus, isTrue);
        expect(
          tester.getRect(viewport).contains(tester.getCenter(newLabel)),
          isTrue,
        );
        expect(tester.getSize(plot).width, greaterThanOrEqualTo(640));

        await tester.pump(const Duration(milliseconds: 400));
        expect(state.writes.single['rows'][0][8]['text'], 'Label 9');
        expect(state.writes.single['rows'][0], hasLength(10));
        state.gates.single.complete();
        await tester.pumpWidget(const SizedBox());
        state.dispose();
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('own pending table save never opens a conflict while typing', (
    tester,
  ) async {
    final state = DelayedState();
    const embed = ObjectEmbed(
      id: 1,
      fileId: 1,
      type: 'table',
      payload: {
        'rows': [
          [
            {'text': 'base'},
          ],
        ],
      },
    );
    state.embedsByFileId[1] = [embed];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TableEmbed(
            embed: embed,
            blockId: 'embed:1',
            state: state,
            onPayloadChanged: (_) {},
          ),
        ),
      ),
    );
    final field = find.byType(TextField).first;
    await tester.enterText(field, 'first');
    await tester.pump(const Duration(milliseconds: 450));
    expect(state.writes, hasLength(1));
    await tester.enterText(field, 'second');
    state.poll();
    await tester.pump();
    await tester.pump();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text(state.strings['editConflictTitle']), findsNothing);
    expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
    state.gates.first.complete();
    await tester.pump();
    expect(state.writes, hasLength(2));
    expect(state.writes.last['rows'][0][0]['text'], 'second');
    state.gates.last.complete();
    await tester.pump(const Duration(milliseconds: 500));
    state.poll();
    await tester.pump();
    expect(tester.widget<TextField>(field).controller!.text, 'second');
    expect(find.text(state.strings['editConflictTitle']), findsNothing);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
    expect(tester.takeException(), isNull);
  });
}
