import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:system_app_front_end/infrastructure/ui/bilingual_layout.dart';

void main() {
  for (final direction in TextDirection.values) {
    testWidgets('wrapped actions align to the trailing edge in $direction', (
      tester,
    ) async {
      const footer = Key('footer');
      const first = Key('first');
      const last = Key('last');
      await tester.pumpWidget(
        Directionality(
          textDirection: direction,
          child: const Center(
            child: SizedBox(
              key: footer,
              width: 100,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DialogActionsRow(
                    children: [
                      SizedBox(key: first, width: 60, height: 20),
                      SizedBox(key: last, width: 60, height: 20),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      final footerRect = tester.getRect(find.byKey(footer));
      final firstRect = tester.getRect(find.byKey(first));
      final lastRect = tester.getRect(find.byKey(last));
      expect(lastRect.top, greaterThan(firstRect.top));
      final trailing = direction == TextDirection.ltr
          ? (footerRect.right, firstRect.right, lastRect.right)
          : (footerRect.left, firstRect.left, lastRect.left);
      expect(trailing.$2, trailing.$1);
      expect(trailing.$3, trailing.$1);
    });
  }
}
