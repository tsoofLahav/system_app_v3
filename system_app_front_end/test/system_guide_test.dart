import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:system_app_front_end/app/app_state.dart';
import 'package:system_app_front_end/features/system_guide/system_guide_page.dart';
import 'package:system_app_front_end/infrastructure/http/api_service.dart';
import 'package:system_app_front_end/infrastructure/localization/app_language.dart';
import 'package:system_app_front_end/app/layout/file_browse_surface.dart';

class _Api extends ApiService {
  String text = 'hello';
  @override
  Future<dynamic> get(String path) async {
    if (path.endsWith('/reviews')) return [];
    return <String, dynamic>{
      'documents': <String, dynamic>{
        for (final key in titles.keys)
          key: [
            {
              'kind': 'workspace',
              'id': 0,
              'facts': {'topics': 2},
              'fields': [
                {
                  'key': 'principles:workspace:0:mission',
                  'field': 'mission',
                  'revision': 1,
                  'text': text,
                  'metadata': {},
                },
              ],
            },
          ],
      },
    };
  }

  @override
  Future<dynamic> patch(String path, Map<String, dynamic> data) async {
    expect(path, '/system-guide/entries/principles:workspace:0:mission');
    expect(data['base_revision'], 1);
    text = data['text'];
    return {};
  }
}

void main() {
  for (final phone in [true, false])
    for (final he in [true, false]) {
      testWidgets('System guide reads and edits phone=$phone he=$he', (
        tester,
      ) async {
        SharedPreferences.setMockInitialValues({});
        final api = _Api();
        final app = AppState(api: api);
        if (he) app.setLanguage(AppLanguage.he);
        await app.selectGuide();
        expect(app.isGuide, isTrue);
        if (phone) await tester.binding.setSurfaceSize(const Size(360, 700));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Directionality(
                textDirection: he ? TextDirection.rtl : TextDirection.ltr,
                child: SystemGuidePage(app, phone: phone),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text(he ? 'עקרונות המערכת' : 'System principles'),
          findsOneWidget,
        );
        await tester.tap(find.byIcon(Icons.edit_outlined).first);
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(EditableText).first, 'edited');
        await tester.tap(find.text(app.strings['save']));
        await tester.pumpAndSettle();
        expect(api.text, 'edited');
        if (phone) {
          await tester.fling(
            find.byType(PageView),
            Offset(he ? 330 : -330, 0),
            800,
          );
          await tester.pumpAndSettle();
          expect(find.text(he ? 'סוגי נושאים' : 'Topic types'), findsOneWidget);
        } else {
          await tester.tap(find.byIcon(Icons.swap_horiz));
          await tester.pumpAndSettle();
          expect(find.byType(FileBrowseSurface), findsOneWidget);
        }
        await tester.pumpWidget(const SizedBox());
        app.dispose();
      });
    }
}
