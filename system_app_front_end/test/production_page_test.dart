import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:system_app_front_end/app/app_state.dart';
import 'package:system_app_front_end/features/system_guide/production_page.dart';
import 'package:system_app_front_end/infrastructure/http/api_service.dart';
import 'package:system_app_front_end/infrastructure/localization/app_language.dart';

class _Api extends ApiService {
  String text = '';
  int revision = 0;
  @override
  Future<dynamic> get(String path) async {
    expect(path, '/system-guide/production');
    return {
      'chat': {'text': '', 'revision': 0, 'fixed': 'Conversation'},
      'fixed': '## Tools\nRead only',
      'text': text,
      'revision': revision,
    };
  }

  @override
  Future<dynamic> patch(String path, Map<String, dynamic> data) async {
    expect(data.keys, unorderedEquals(['base_revision', 'text']));
    if (data['base_revision'] != revision) {
      throw ApiException('changed', statusCode: 409);
    }
    text = data['text'];
    revision++;
    return get(path);
  }
}

void main() {
  for (final he in [false, true]) {
    testWidgets(
      'Production preferences save and preserve conflicting drafts he=$he',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final api = _Api();
        final app = AppState(api: api);
        app.setLanguage(he ? AppLanguage.he : AppLanguage.en);
        await app.selectProduction();
        expect(app.isProduction, isTrue);
        await tester.binding.setSurfaceSize(Size(he ? 360 : 900, 740));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Directionality(
                textDirection: he ? TextDirection.rtl : TextDirection.ltr,
                child: ProductionPage(app),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(TextField), findsNWidgets(2));
        final field = find.byKey(const ValueKey('execution-style'));
        expect(field, findsOneWidget);
        await tester.enterText(field, 'קצר');
        await tester.pump();
        await tester.tap(find.text(app.strings['save']));
        await tester.pumpAndSettle();
        expect(api.text, 'קצר');
        api.text = 'remote';
        api.revision++;
        await tester.enterText(field, 'draft');
        await tester.pump();
        await tester.tap(find.text(app.strings['save']));
        await tester.pumpAndSettle();
        expect(api.text, 'remote');
        expect(tester.widget<TextField>(field).controller!.text, 'draft');
        expect(app.guide.preferences.execution.draftRevision, 1);
        await tester.pumpWidget(const SizedBox());
        app.dispose();
      },
    );
  }
}
