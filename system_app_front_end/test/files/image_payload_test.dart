import 'package:flutter_test/flutter_test.dart';
import 'package:system_app_front_end/features/embedded_items/data/image_payload.dart';
import 'package:system_app_front_end/features/documents/rich_text/document_context_menu.dart';
import 'package:system_app_front_end/app/widgets/app_context_menu.dart';
import 'package:system_app_front_end/infrastructure/localization/app_strings.dart';
import 'package:system_app_front_end/infrastructure/localization/app_language.dart';

void main() {
  test('split menu action is available only for a merged image row', () {
    final strings = AppStrings.forLanguage(AppLanguage.he);
    final single = DocumentContextMenu.buildImageEntries(strings);
    expect(
      single.whereType<AppContextMenuItem>().any(
        (e) => e.value == 'image:split',
      ),
      isFalse,
    );
    final merged = DocumentContextMenu.buildImageEntries(
      strings,
      canSplit: true,
    );
    expect(
      merged
          .whereType<AppContextMenuItem>()
          .singleWhere((e) => e.value == 'image:split')
          .label,
      'פצל תמונות',
    );
  });
  group('ImageObjectPayload', () {
    test('split restores separate panes with captions and shared styling', () {
      final original = {
        'images': [
          {'url': '/a.png', 'caption': 'ראשון'},
          {'url': '/b.png', 'caption': 'Second'},
          {'url': '/c.png', 'caption': ''},
        ],
        'width': 0.5,
        'look': 'glass',
        'greyscale': true,
      };
      final parts = ImageObjectPayload.split(original);
      expect(parts.map((p) => p['url']), ['/a.png', '/b.png', '/c.png']);
      expect(parts.map((p) => p['caption']), ['ראשון', 'Second', '']);
      for (final part in parts) {
        expect(part.containsKey('images'), isFalse);
        expect(part['width'], 0.5);
        expect(part['look'], 'glass');
        expect(part['greyscale'], isTrue);
      }
      expect((original['images'] as List).length, 3);
    });

    test('split reverses the pane content of a merge', () {
      final merged = ImageObjectPayload.merge(
        {'url': '/a.png', 'caption': 'A'},
        {
          'images': [
            {'url': '/b.png', 'caption': 'B'},
            {'url': '/c.png', 'caption': 'C'},
          ],
        },
      );
      expect(ImageObjectPayload.split(merged), [
        {'url': '/a.png', 'caption': 'A'},
        {'url': '/b.png', 'caption': 'B'},
        {'url': '/c.png', 'caption': 'C'},
      ]);
    });
    test('single url is one pane', () {
      expect(ImageObjectPayload.panesOf({'url': '/a.png', 'caption': 'A'}), [
        {'url': '/a.png', 'caption': 'A'},
      ]);
    });

    test('merge mirrors first pane on url', () {
      final out = ImageObjectPayload.merge(
        {'url': '/a.png', 'caption': 'A', 'width': 0.5, 'look': 'frame'},
        {'url': '/b.png', 'caption': 'B'},
      );
      expect(out['url'], '/a.png');
      expect(out['width'], 0.5);
      expect(out['look'], 'frame');
      expect((out['images'] as List).length, 2);
      expect(out['images'][1]['url'], '/b.png');
    });
  });
}
