import '../automations/schedule_format.dart';
import 'package:flutter/material.dart';
import '../../app/app_state.dart';
import '../../app/layout/file_browse_surface.dart';
import '../../app/layout/file_layouts.dart';
import '../../infrastructure/ui/note_widgets.dart';
import '../../infrastructure/ui/app_typography.dart';
import '../../infrastructure/ui/adaptive_dialog.dart';
import '../documents/editor/editor_key_handoff.dart';
import '../documents/rich_text/dialog_formatted_field.dart';
import '../documents/rich_text/span_text_editing_controller.dart';
import 'guide_store.dart';

const titles = {
  'principles': ['System principles', 'עקרונות המערכת'],
  'types': ['Topic types', 'סוגי נושאים'],
  'structure': ['Topic structure', 'מבנה הנושאים'],
  'actions': ['Management and AI actions', 'ניהול ופעולות AI'],
  'views': ['Views', 'תצוגות'],
  'automations': ['Automations', 'אוטומציות'],
  'rules': ['Working rules', 'כללי עבודה'],
};
const heLabels = {
  'purpose': 'מטרה',
  'file_name': 'שם מסמך',
  'name': 'שם',
  'older_than_days': 'גיל מינימלי בימים',
  'template_slot': 'מזהה בתבנית',
  'task_list_id': 'רשימת משימות',
  'file_ids': 'מסמכים',
  'topic_ids': 'נושאים',
  'ai': 'פעולת AI',
  'fill_file': 'מילוי מסמך',
  'create_file': 'יצירת מסמך',
  'bring_file': 'הבאה לבית',
  'archive_files': 'ארכוב מסמכים',
  'unmark_tasks': 'איפוס משימות',
  'topic_type': 'סוג נושא',
  'mission': 'מהות המערכת',
  'goals': 'מטרות',
  'principles': 'עקרונות',
  'criteria': 'קריטריונים לשיוך',
  'definition': 'הגדרה',
  'boundaries': 'גבולות גזרה',
  'usage': 'אופן השימוש',
  'logic': 'היגיון הפעולה',
  'content': 'סוג התוכן',
  'update': 'עדכון',
  'refine': 'זיקוק',
  'move': 'העברה',
  'archive': 'ארכוב',
  'actions': 'פעולות',
  'automations': 'אוטומציות',
  'topics': 'נושאים',
  'types': 'סוגי נושאים',
  'views': 'עמודי משימות',
  'boards': 'תצוגות מידע',
  'template_files': 'מסמכי תבנית',
  'differences': 'חריגות',
  'topic': 'נושא',
  'missing': 'חסרים',
  'unmatched': 'ללא התאמה ודאית',
  'model': 'מודל',
  'apply_mode': 'מצב החלה',
  'topic_id': 'נושא',
  'topic_type_id': 'סוג נושא',
  'type': 'סוג',
  'requires_user_input': 'נדרש קלט',
  'display_mode': 'קיבוץ',
  'sections': 'מדורים',
  'windows': 'חלונות',
  'title': 'כותרת',
  'enabled': 'פעילה',
  'kind': 'סוג',
  'schedule': 'תזמון',
  'timezone': 'אזור זמן',
  'trigger': 'טריגר',
  'scope': 'תחום',
  'steps': 'שלבים',
  'view_id': 'עמוד משימות',
  'section_key': 'מדור',
  'window_duration_minutes': 'משך בדקות',
  'action_id': 'פעולה',
  'source': 'מקור',
  'target': 'יעד',
  'file_id': 'מסמך',
  'by_topic': 'לפי נושאים',
  'by_section': 'לפי מדורים',
  'direct_apply': 'החלה ישירה',
  'review': 'לאישור',
  'notify_only': 'דיווח בלבד',
  'default': 'ברירת מחדל',
  'standard': 'רגילה',
  'section_window': 'חלון זמן',
  'all': 'הכול',
};

class SystemGuidePage extends StatefulWidget {
  const SystemGuidePage(this.app, {this.phone = false, super.key});
  final AppState app;
  final bool phone;
  @override
  State<SystemGuidePage> createState() => _GuideState();
}

class _GuideState extends State<SystemGuidePage> {
  AppState get app => widget.app;
  GuideStore get store => app.guide;
  bool get he => app.strings.isRtl;
  String t(String en, String heb) => he ? heb : en;
  String label(String key) => heLabels.containsKey(key) && he
      ? heLabels[key]!
      : key.replaceAll('_', ' ');
  String title(String k) => titles[k]![he ? 1 : 0];
  String name(Map m) =>
      he && (m['name_he'] ?? '') != '' ? m['name_he'] : m['name'] ?? '';
  final pager = PageController();
  int start = 0;
  String layout = FileLayouts.split;
  bool browsing = false;
  @override
  void initState() {
    super.initState();
    store.toggleBrowse = toggle;
  }

  @override
  void dispose() {
    store.toggleBrowse = null;
    pager.dispose();
    super.dispose();
  }

  void toggle() {
    if (!widget.phone && layout != FileLayouts.grid && mounted) {
      setState(() => browsing = !browsing);
    }
  }

  String describe(dynamic x, [String key = '']) {
    if (key == 'schedule' &&
        x is String &&
        RegExp(r'^(daily|weekly|monthly) ').hasMatch(x)) {
      final schedule = AutomationSchedule.parse(x);
      final caption = schedule.kind == AutomationSchedule.daily
          ? t('Daily', 'כל יום')
          : schedule.whenCaption(app.strings);
      if (caption.isNotEmpty) return '$caption · ${schedule.time}';
    }
    if (x is Map) {
      return x.entries
          .where((e) => e.value != null && e.key != 'type_he')
          .map(
            (e) =>
                '${label(e.key)} · ${describe(he && e.key == 'type' && x['type_he'] != null ? x['type_he'] : e.value, e.key)}',
          )
          .join('   ');
    }
    if (x is List) {
      return x.isEmpty
          ? '—'
          : x.map((i) => describe(i)).join(x.first is Map ? '\n' : ', ');
    }
    if (x is bool) return x ? t('Yes', 'כן') : t('No', 'לא');
    if (x is int && key.endsWith('_id')) {
      final kind = {
        'topic_type_id': 'type',
        'view_id': 'view',
        'action_id': 'action',
        'ai_action_id': 'action',
        'file_id': 'file',
      }[key];
      if (key.endsWith('topic_id')) {
        return app.allTopics.where((a) => a.id == x).firstOrNull?.name ?? '#$x';
      }
      for (final items in store.docs.values)
        for (final item in items) {
          if (item['id'] == x && item['kind'] == kind) return name(item);
        }
    }
    if (x is String &&
        heLabels.containsKey(x) &&
        ['kind', 'type', 'display_mode', 'apply_mode', 'model'].contains(key)) {
      return label(x);
    }
    return x.toString();
  }

  Future<void> edit(Map e) async {
    final purpose =
        e['field'] == 'purpose' &&
        ['types', 'actions', 'automations'].contains(e['key'].split(':').first);
    final c = SpanTextEditingController(
      text: e['text'],
      spans: ((e['metadata']?['spans'] as List?) ?? [])
          .cast<Map<String, dynamic>>(),
    );
    bool busy = false;
    String? error;
    await showAppDialog<void>(
      context: context,
      isDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AppAdaptiveDialogShell(
          title: Text(label(e['field'])),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(ctx),
              child: Text(app.strings['cancel']),
            ),
            TextButton(
              onPressed: busy
                  ? null
                  : () async {
                      set(() => busy = true);
                      try {
                        await store.save(e, c.text, purpose ? [] : c.spans);
                        await whenKeyboardIdle();
                        if (ctx.mounted) Navigator.pop(ctx);
                      } catch (_) {
                        if (ctx.mounted) {
                          set(() {
                            busy = false;
                            error = t(
                              'Could not save. Copy your draft and reopen to check for changes.',
                              'השמירה נכשלה. ניתן להעתיק את הטיוטה ולפתוח שוב לבדיקת שינויים.',
                            );
                          });
                        }
                      }
                    },
              child: Text(app.strings['save']),
            ),
          ],
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (error != null) Text(error!),
              IgnorePointer(
                ignoring: busy,
                child: purpose
                    ? TextField(controller: c, minLines: 3, maxLines: 7)
                    : DialogFormattedField(
                        controller: c,
                        strings: app.strings,
                        minLines: 4,
                        maxLines: 9,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> reviews() async {
    for (final r in List.of(store.reviews)) {
      if (!mounted) return;
      final parts = (r['entry_key'] as String).split(':');
      final doc = parts.first;
      final item = (store.docs[doc] as List)
          .where((m) => m['kind'] == parts[1] && m['id'].toString() == parts[2])
          .firstOrNull;
      final decision = await showAppDialog<String>(
        context: context,
        builder: (ctx) => AppAdaptiveDialogShell(
          title: Text(
            [
              title(doc),
              if (item != null) name(item),
              label(parts.last),
            ].where((x) => x.isNotEmpty).join(' · '),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'reject'),
              child: Text(t('Reject', 'דחייה')),
            ),
            TextButton(
              onPressed: item == null
                  ? null
                  : () => Navigator.pop(ctx, 'accept'),
              child: Text(t('Approve', 'אישור')),
            ),
          ],
          child: SelectableText(
            [
              t('Original', 'מקור'),
              r['previous'],
              t('Suggestion', 'הצעה'),
              r['proposed'],
              t('Reason', 'נימוק'),
              r['reason'],
            ].join('\n\n'),
          ),
        ),
      );
      if (decision == null) return;
      try {
        await store.decide(r['id'], decision);
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                t(
                  'Could not apply. Check for newer changes.',
                  'לא ניתן להחיל את ההצעה. יש לבדוק אם התוכן השתנה.',
                ),
              ),
            ),
          );
        }
        return;
      }
    }
  }

  Widget pane(int index, {bool preview = false}) {
    final doc = titles.keys.elementAt(index);
    final items = store.docs[doc] as List? ?? [];
    return IgnorePointer(
      ignoring: preview,
      child: NoteCard(
        fileId: index + 1,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title(doc), style: AppTypography.noteTitleStyle),
              const Divider(),
              Expanded(
                child: ListView(
                  key: PageStorageKey(doc),
                  primary: false,
                  padding: EdgeInsets.zero,
                  children: [
                    if (items.isEmpty)
                      Text(
                        t('Nothing configured yet', 'עדיין אין פריטים מוגדרים'),
                      ),
                    for (final item in items) ...[
                      if (name(item).isNotEmpty)
                        Text(
                          [
                            if (doc == 'views')
                              item['kind'] == 'view'
                                  ? t('Tasks', 'משימות')
                                  : t('Board', 'תצוגה'),
                            name(item),
                          ].join(' · '),
                          style: AppTypography.noteTitleStyle,
                        ),
                      for (final fact in (item['facts'] as Map).entries)
                        if (fact.value != null && fact.key != 'type_he')
                          Padding(
                            padding: const EdgeInsets.only(top: 5),
                            child: Text(
                              '${label(fact.key)} · ${describe(he && fact.key == 'type' ? item['facts']['type_he'] ?? fact.value : fact.value, fact.key)}',
                              style: AppTypography.noteBodyStyle,
                            ),
                          ),
                      for (final e in item['fields'])
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Material(
                            color: Theme.of(
                              context,
                            ).colorScheme.primary.withValues(alpha: .045),
                            borderRadius: BorderRadius.circular(10),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => edit(e),
                              child: Padding(
                                padding: const EdgeInsets.all(10),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            label(e['field']),
                                            style: AppTypography.metaStyle,
                                          ),
                                        ),
                                        const Icon(
                                          Icons.edit_outlined,
                                          size: 15,
                                        ),
                                      ],
                                    ),
                                    if (e['text'] != '') _RichNote(e),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      const SizedBox(height: 18),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final def = FileLayouts.byId(layout);
      final hero = layout == FileLayouts.hero;
      final first = hero ? 1 : 0;
      final cap = def.fixedCapacity ?? 7;
      final at = start.clamp(first, 7 - cap + first);
      Widget canvas() {
        if (store.docs.isEmpty) {
          return Center(
            child: store.failed
                ? TextButton(
                    onPressed: store.refresh,
                    child: Text(app.strings['retry']),
                  )
                : const CircularProgressIndicator(),
          );
        }
        if (widget.phone) {
          return PageView.builder(
            controller: pager,
            itemCount: 7,
            itemBuilder: (_, i) => pane(i),
          );
        }
        if (browsing) {
          final strip = FileBrowseSurface(
            vertical: hero,
            capacity: hero ? 2 : cap,
            length: 7 - first,
            initial: at - first,
            builder: (_, i) => pane(i + first, preview: true),
            onVisible: (_) {},
            onCancel: toggle,
            onPin: (i) => setState(() {
              browsing = false;
              start = i + first;
            }),
          );
          return hero ? FileLayouts.heroWithSide(pane(0), strip) : strip;
        }
        final slots = [
          if (hero) pane(0),
          for (int i = at; i < at + cap - first; i++) pane(i),
        ];
        final board = def.builder(context, slots);
        return def.fixedCapacity == null
            ? SingleChildScrollView(child: board)
            : board;
      }

      return SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            12,
            widget.phone ? 56 : 8,
            12,
            widget.phone ? 68 : 72,
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.phone ? t('Guide', 'מדריך') : t('System', 'מערכת'),
                      style: AppTypography.pageTitleStyle,
                    ),
                  ),
                  if (store.failed)
                    IconButton(
                      onPressed: store.refresh,
                      tooltip: app.strings['retry'],
                      icon: const Icon(Icons.refresh),
                    ),
                  if (store.reviews.isNotEmpty)
                    Badge.count(
                      count: store.reviews.length,
                      child: IconButton(
                        onPressed: reviews,
                        tooltip: t('Review suggestions', 'הצעות לאישור'),
                        icon: const Icon(Icons.rate_review_outlined),
                      ),
                    ),
                  if (!widget.phone) ...[
                    if (layout != FileLayouts.grid)
                      IconButton(
                        isSelected: browsing,
                        tooltip: t('Browse files', 'גלילה בין מסמכים'),
                        onPressed: toggle,
                        icon: const Icon(Icons.swap_horiz),
                      ),
                    PopupMenuButton<String>(
                      icon: const Icon(Icons.view_column_outlined),
                      onSelected: (v) => setState(() {
                        layout = v;
                        browsing = false;
                        start = 0;
                      }),
                      itemBuilder: (_) => [
                        for (final x in FileLayouts.all)
                          PopupMenuItem(
                            value: x.id,
                            child: Text(
                              he
                                  ? {
                                          'grid': 'רשת',
                                          'single': 'מסמך אחד',
                                          'split': 'שני מסמכים',
                                          'hero': 'שלושה מסמכים',
                                        }[x.id] ??
                                        x.label
                                  : x.label,
                            ),
                          ),
                      ],
                    ),
                  ],
                  PopupMenuButton<int>(
                    icon: const Icon(Icons.list),
                    onSelected: (i) {
                      if (widget.phone) {
                        pager.jumpToPage(i);
                      } else {
                        setState(() {
                          if (layout == FileLayouts.grid || hero && i == 0) {
                            layout = FileLayouts.single;
                          }
                          start = i;
                          browsing = false;
                        });
                      }
                    },
                    itemBuilder: (_) => [
                      for (int i = 0; i < 7; i++)
                        PopupMenuItem(
                          value: i,
                          child: Text(title(titles.keys.elementAt(i))),
                        ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Expanded(child: canvas()),
            ],
          ),
        ),
      );
    },
  );
}

class _RichNote extends StatefulWidget {
  const _RichNote(this.e);
  final Map e;
  @override
  State<_RichNote> createState() => _RichNoteState();
}

class _RichNoteState extends State<_RichNote> {
  final c = SpanTextEditingController();
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.e;
    c.setRichState(
      text: e['text'],
      spans: ((e['metadata']?['spans'] as List?) ?? [])
          .cast<Map<String, dynamic>>(),
    );
    return Text.rich(
      c.buildTextSpan(
        context: context,
        style: AppTypography.noteBodyStyle,
        withComposing: false,
      ),
    );
  }
}
