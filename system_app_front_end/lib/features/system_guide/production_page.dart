import 'package:flutter/material.dart';
import '../../app/app_state.dart';
import '../../infrastructure/ui/app_typography.dart';
import '../../infrastructure/ui/note_widgets.dart';
import 'guide_store.dart';

class ProductionPage extends StatelessWidget {
  const ProductionPage(this.app, {super.key});
  final AppState app;

  @override
  Widget build(BuildContext context) => Center(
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
                app.strings.isRtl ? 'הוראות האייג׳נט' : 'Agent instructions',
                style: AppTypography.noteTitleStyle,
              ),
              const Divider(),
              AgentPreferencesEditor(app, showFixed: true),
            ],
          ),
        ),
      ),
    ),
  );
}

class AgentPreferencesEditor extends StatefulWidget {
  const AgentPreferencesEditor(this.app, {super.key, this.showFixed = false});
  final AppState app;
  final bool showFixed;

  @override
  State<AgentPreferencesEditor> createState() => _AgentPreferencesEditorState();
}

class _AgentPreferencesEditorState extends State<AgentPreferencesEditor> {
  AgentPreferences get store => widget.app.guide.preferences;
  String t(String en, String he) => widget.app.strings.isRtl ? he : en;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) store.load();
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (_, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!store.loaded && !store.failed || store.busy)
          const LinearProgressIndicator(),
        if (store.failed)
          TextButton(
            onPressed: store.load,
            child: Text(widget.app.strings['retry']),
          ),
        if (store.loaded) ...[
          field(
            store.chat,
            t('Conversation instructions', 'דגשים אישיים לשיחה'),
          ),
          const Divider(height: 24),
          field(
            store.execution,
            t('Execution instructions', 'דגשים אישיים לביצוע'),
          ),
          if (widget.showFixed)
            for (final entry in {
              t('Conversation', 'שיחה'): store.chat,
              t('Execution', 'ביצוע'): store.execution,
            }.entries)
              ExpansionTile(
                title: Text(
                  '${entry.key} · ${t("Fixed instructions", "הוראות קבועות")}',
                ),
                leading: const Icon(Icons.lock_outline, size: 16),
                children: [
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: SelectableText(
                      entry.value.fixed,
                      style: AppTypography.documentParagraphStyle,
                    ),
                  ),
                ],
              ),
        ],
      ],
    ),
  );

  Widget field(PreferenceField field, String label) {
    final s = widget.app.strings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: AppTypography.blockHeaderStyle),
        const SizedBox(height: 6),
        TextField(
          key: ValueKey(field == store.chat ? 'chat-style' : 'execution-style'),
          controller: field.editor,
          readOnly: store.busy,
          minLines: widget.showFixed ? 3 : 2,
          maxLines: widget.showFixed ? 10 : 4,
          maxLength: 4000,
          style: AppTypography.noteBodyStyle,
          decoration: const InputDecoration(
            isDense: true,
            border: OutlineInputBorder(),
          ),
          onChanged: (_) => store.changed(field),
        ),
        if (field.conflict) ...[
          Text(
            t(
              'Saved version changed. Compare with your draft above.',
              'הגרסה השמורה השתנתה. אפשר להשוות אותה לטיוטה למעלה.',
            ),
          ),
          SelectableText(field.saved),
        ],
        if (field.dirty)
          Wrap(
            alignment: WrapAlignment.end,
            children: [
              TextButton(
                onPressed: store.busy
                    ? null
                    : () => store.resolve(field, keep: false),
                child: Text(
                  field.conflict
                      ? t('Use saved version', 'שימוש בגרסה השמורה')
                      : s['cancel'],
                ),
              ),
              FilledButton(
                onPressed: store.busy
                    ? null
                    : () => field.conflict
                          ? store.resolve(field, keep: true)
                          : store.save(field),
                child: Text(
                  field.conflict
                      ? t('Keep draft', 'המשך עם הטיוטה')
                      : s['save'],
                ),
              ),
            ],
          ),
      ],
    );
  }
}
