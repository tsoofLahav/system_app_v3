import 'package:flutter/material.dart';
import 'package:system_app_front_end/app/shell/app_bottom_bar.dart';
import 'package:system_app_front_end/infrastructure/ui/app_icons.dart';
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
          key: key == 'structure'
              ? [
                  for (final id in [1, 2]) ...[
                    {
                      'kind': 'type',
                      'id': id,
                      'name': 'Group $id',
                      'facts': {},
                      'fields': [],
                    },
                    {
                      'kind': 'file',
                      'id': id,
                      'name': 'Template $id',
                      'refs': ['topic:4', 'type:$id'],
                      'facts': {},
                      'fields': [],
                    },
                  ],
                ]
              : key != 'principles'
              ? []
              : [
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
  for (final phone in [true, false]) {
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
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    SystemGuidePage(app, phone: phone),
                    if (!phone)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: AppBottomBar(state: app),
                      ),
                  ],
                ),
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
        expect(find.byType(Dialog), findsNothing);
        await tester.enterText(find.byType(EditableText).first, 'edited');
        await app.guide.refresh();
        await tester.pumpAndSettle();
        expect(find.text('edited'), findsOneWidget);
        for (final heading in [
          'Group 2',
          he ? 'עקרונות המערכת' : 'System principles',
        ]) {
          await tester.tap(find.byIcon(Icons.list));
          await tester.pumpAndSettle();
          await tester.tap(find.textContaining(heading).last);
          await tester.pumpAndSettle();
        }
        expect(find.text('edited'), findsOneWidget);
        await tester.ensureVisible(find.text(app.strings['save']));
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
          expect(find.byIcon(AppIcons.layout), findsOneWidget);
          await tester.tap(find.byIcon(AppIcons.swap));
          await tester.pumpAndSettle();
          expect(find.byType(FileBrowseSurface), findsOneWidget);
        }
        await tester.tap(find.byIcon(Icons.list));
        await tester.pumpAndSettle();
        for (final i in [1, 2]) {
          expect(find.textContaining('Group $i'), findsOneWidget);
        }
        await tester.tap(find.textContaining('Group 2'));
        await tester.pumpAndSettle();
        expect(find.text('Template 2'), findsOneWidget);
        expect(find.text('Template 1'), findsNothing);
        await tester.pumpWidget(const SizedBox());
        app.dispose();
      });
    }
  }
}
