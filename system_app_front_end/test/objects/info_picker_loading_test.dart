import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:system_app_front_end/app/app_state.dart';
import 'package:system_app_front_end/features/embedded_items/data/object_service.dart';
import 'package:system_app_front_end/features/embedded_items/links/add_connection_dialog.dart';

ObjectGraphData graph(String title) => ObjectGraphData(
  nodes: [
    ObjectGraphNode(
      objectId: 1,
      type: 'info',
      title: title,
      fileId: 2,
      tagIds: const [],
    ),
  ],
  edges: const [],
);

class SlowGraphState extends AppState {
  final pending = Completer<void>();
  bool? notified;
  @override
  Future<void> loadObjectGraph({bool notify = true}) async {
    notified = notify;
    await pending.future;
    objectGraph = graph('Fresh info');
  }
}

void main() {
  Future<void> open(
    WidgetTester tester,
    SlowGraphState state, {
    ValueChanged<InfoConnectionPick?>? onPick,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                final picked = await showPickInfoObjectDialog(
                  context: context,
                  state: state,
                );
                onPick?.call(picked);
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets(
    'cold picker opens before the network and preserves typed search',
    (tester) async {
      final state = SlowGraphState();
      await open(tester, state);
      expect(find.byType(TextField), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(state.notified, isFalse);
      await tester.enterText(find.byType(TextField), 'Fresh');
      state.pending.complete();
      await tester.pump();
      await tester.pump();
      expect(find.text('Fresh info'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Fresh',
      );
      await tester.pumpWidget(const SizedBox.shrink());
      state.dispose();
    },
  );

  testWidgets('cached choice is selectable while refresh is pending', (
    tester,
  ) async {
    final state = SlowGraphState()..objectGraph = graph('Cached info');
    InfoConnectionPick? picked;
    await open(tester, state, onPick: (value) => picked = value);
    expect(find.text('Cached info'), findsOneWidget);
    await tester.tap(find.text('Cached info'));
    await tester.pumpAndSettle();
    expect(picked?.objectId, 1);
    state.pending.complete();
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    state.dispose();
  });
}
