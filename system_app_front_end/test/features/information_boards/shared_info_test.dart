import 'package:flutter_test/flutter_test.dart';
import 'package:system_app_front_end/app/app_state.dart';
import 'package:system_app_front_end/features/embedded_items/data/object_embed.dart';
import 'package:system_app_front_end/infrastructure/http/api_service.dart';

const path = '/information-boards/1/windows';

class _Api extends ApiService {
  final info = <String, dynamic>{
    'id': 42,
    'body': 'first',
    'title': 'Notes',
    'metadata': {},
    'content_revision': 1,
  };
  Map<String, dynamic> get window => {
    ...info,
    'id': 2,
    'information_id': 42,
    'board_id': 1,
  };
  bool linked = false;
  @override
  Future<dynamic> get(String url) async => <Map<String, dynamic>>[
    if (url == path && linked) window,
  ];
  @override
  Future<dynamic> post(String url, Map<String, dynamic> data) async {
    expect(url, '$path/from-embed');
    expect(data, {'embed_id': 7, 'base_revision': 1});
    linked = true;
    return window;
  }

  @override
  Future<dynamic> patch(String url, Map<String, dynamic> data) async {
    expect(data['base_revision'], info['content_revision']);
    info.addAll(data);
    info['content_revision']++;
    return url == '/information/42' ? {...info} : window;
  }
}

void main() {
  testWidgets('link and edit the same information from either surface', (
    tester,
  ) async {
    final api = _Api(), state = AppState(api: api);
    final embed = ObjectEmbed(
      id: 7,
      fileId: 1,
      type: 'info',
      informationId: 42,
      information: {...api.info},
    );
    state.embedsByFileId[1] = [embed];
    await state.linkInfoToBoard(1, embed);
    await state.boards.load(path);
    await state.updateInfoObject(embed, title: 'Notes', body: 'from file');
    expect(state.boards.rows(path).single['body'], 'from file');
    state.boards.edit(2, {'body': 'from window'});
    await state.boards.flush();
    expect(state.embedsByFileId[1]!.single.information!['body'], 'from window');
    state.dispose();
  });
}
