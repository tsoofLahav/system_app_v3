import 'package:flutter/material.dart';
import '../../app/app_state.dart';
import '../../infrastructure/http/api_service.dart';
import '../../infrastructure/ui/app_typography.dart';
import '../../infrastructure/ui/note_widgets.dart';
import '../documents/editor/editor_key_handoff.dart';

class ProductionPage extends StatefulWidget {
  const ProductionPage(this.app, {super.key});
  final AppState app;

  @override
  State<ProductionPage> createState() => _ProductionPageState();
}

class _ProductionPageState extends State<ProductionPage> {
  static const path = '/system-guide/production';
  final editor = TextEditingController();
  String? fixed;
  String saved = '';
  int revision = 0;
  bool busy = false, failed = false, conflict = false;

  String t(String en, String he) => widget.app.strings.isRtl ? he : en;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    editor.dispose();
    super.dispose();
  }

  Future<void> load() async {
    final store = widget.app.guide;
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      final data = await store.api.get(path);
      await whenKeyboardIdle();
      if (!mounted) return;
      fixed = data['fixed'] as String;
      saved = data['text'] as String;
      revision = data['revision'] as int;
      if (store.responseDraft?.text == saved) store.responseDraft = null;
      final draft = store.responseDraft;
      conflict = draft != null && draft.revision != revision;
      editor.text = draft?.text ?? saved;
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    final store = widget.app.guide;
    final draft = store.responseDraft;
    if (draft == null || busy || conflict) return;
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      final data = await store.api.patch(path, {
        'text': draft.text,
        'base_revision': draft.revision,
      });
      if (store.responseDraft == draft) store.responseDraft = null;
      if (!mounted) return;
      saved = data['text'];
      revision = data['revision'];
    } on ApiException catch (e) {
      if (mounted && e.statusCode == 409) {
        await load();
      } else {
        failed = true;
      }
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.app.guide;
    final dirty = store.responseDraft != null;
    final s = widget.app.strings;
    if (fixed == null) {
      return Center(
        child: failed
            ? TextButton(onPressed: load, child: Text(s['retry']))
            : const CircularProgressIndicator(),
      );
    }
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 880),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: NoteCard(
            fileId: -1,
            child: ListView(
              primary: false,
              padding: const EdgeInsets.all(18),
              children: [
                Text(
                  t('Agent instructions', 'הוראות האייג׳נט'),
                  style: AppTypography.noteTitleStyle,
                ),
                const Divider(),
                Text(
                  t('Personal response preferences', 'דגשים אישיים למענה'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  t(
                    'Shared by the built-in agent and MCP clients that load your preferences.',
                    'הדגשים משותפים לאייג׳נט המובנה וללקוחות MCP שטוענים אותם.',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: editor,
                  readOnly: busy,
                  minLines: 3,
                  maxLines: 10,
                  maxLength: 4000,
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    hintText: t(
                      'For example, lead with the answer and keep examples brief.',
                      'למשל, להתחיל בשורה התחתונה ולתת דוגמאות קצרות.',
                    ),
                  ),
                  onChanged: (value) => setState(() {
                    store.responseDraft = value == saved
                        ? null
                        : (
                            text: value,
                            revision: store.responseDraft?.revision ?? revision,
                          );
                    if (value == saved) conflict = false;
                  }),
                ),
                if (busy) const LinearProgressIndicator(),
                if (failed)
                  Text(
                    t(
                      'Could not save. Your draft is still here.',
                      'השמירה נכשלה. הטיוטה נשמרה בעמוד.',
                    ),
                  ),
                if (conflict) ...[
                  Text(
                    t(
                      'The saved version changed. Compare it with your draft above.',
                      'הגרסה השמורה השתנתה. אפשר להשוות אותה לטיוטה למעלה.',
                    ),
                  ),
                  SelectableText(saved),
                ],
                if (dirty)
                  Wrap(
                    alignment: WrapAlignment.end,
                    children: [
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => setState(() {
                                editor.text = saved;
                                store.responseDraft = null;
                                conflict = false;
                                failed = false;
                              }),
                        child: Text(
                          conflict
                              ? t('Use saved version', 'שימוש בגרסה השמורה')
                              : s['cancel'],
                        ),
                      ),
                      FilledButton(
                        onPressed: busy
                            ? null
                            : conflict
                            ? () => setState(() {
                                store.responseDraft = (
                                  text: editor.text,
                                  revision: revision,
                                );
                                conflict = false;
                              })
                            : save,
                        child: Text(
                          conflict
                              ? t('Keep draft', 'המשך עם הטיוטה')
                              : s['save'],
                        ),
                      ),
                    ],
                  ),
                const Divider(height: 32),
                Row(
                  children: [
                    const Icon(Icons.lock_outline, size: 16),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        t(
                          'Fixed instructions · Read only',
                          'הוראות קבועות · לקריאה בלבד',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: SelectionArea(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final line in fixed!.split('\n'))
                          if (line.trim().isNotEmpty)
                            Padding(
                              padding: EdgeInsets.only(
                                top: line.startsWith('#') ? 14 : 6,
                              ),
                              child: Text(
                                line.replaceFirst(RegExp(r'^#{1,3} '), ''),
                                style: line.startsWith('#')
                                    ? Theme.of(context).textTheme.titleMedium
                                    : AppTypography.documentParagraphStyle,
                              ),
                            ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
