import 'package:flutter/material.dart';

import '../../../app/app_state.dart';
import '../../../infrastructure/http/api_service.dart';
import '../../documents/data/app_file.dart';
import '../data/topic_type.dart';
import '../../automations/automation.dart';
import '../../automations/automation_builder_dialog.dart';
import '../../ai_actions/ai_action_edit_dialog.dart';
import '../../../infrastructure/ui/adaptive_dialog.dart';
import '../../../infrastructure/ui/app_colors.dart';
import '../../../infrastructure/ui/app_icons.dart';
import '../../../infrastructure/ui/app_typography.dart';
import '../../../infrastructure/ui/confirm_dialog.dart';
import '../../../infrastructure/ui/dialog_field_style.dart';
import '../../../infrastructure/ui/dialog_metrics.dart';
import '../../../infrastructure/ui/dialog_choice_list.dart';
import '../../../app/shell/chrome_anchors.dart';
import '../../../app/widgets/app_context_menu.dart';

Future<void> showTopicTypesListDialog({
  required BuildContext context,
  required AppState state,
}) {
  return showAppDialog<void>(
    context: context,
    builder: (_) => _TopicTypesListDialog(state: state),
  );
}

/// Name-only create. Config is in Preferences, not opened automatically.
Future<void> createTopicTypeFromDialog({
  required BuildContext context,
  required AppState state,
  bool showConfigHint = true,
}) async {
  final names = await showAppDialog<_TypeNames>(
    context: context,
    builder: (_) => _TopicTypeNameDialog(state: state),
  );
  if (names == null || !context.mounted) return;
  try {
    await state.createTopicType(
      name: names.name,
      nameHe: names.nameHe,
      purpose: names.purpose,
    );
    if (!context.mounted || !showConfigHint) return;
    showTopicTypeConfigHint(context, state);
  } on ApiException catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(error.message)));
  }
}

Future<void> showTopicTypeDialog({
  required BuildContext context,
  required AppState state,
  required TopicType type,
}) {
  return showAppDialog<void>(
    context: context,
    builder: (_) => _TopicTypeDialog(state: state, typeId: type.id),
  );
}

/// Open the type's template and close Preferences plus every type dialog.
Future<void> openTypeTemplateAndDismiss({
  required BuildContext context,
  required AppState state,
  required TopicType type,
}) async {
  try {
    await state.openTypeTemplate(type);
    if (!context.mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
  } on ApiException catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(error.message)));
  }
}

void showTopicTypeConfigHint(BuildContext context, AppState state) {
  final box =
      ChromeAnchors.preferencesButton.currentContext?.findRenderObject()
          as RenderBox?;
  if (box == null || !box.hasSize) return;
  final anchor = box.localToGlobal(Offset(box.size.width / 2, 0));
  AppContextMenu.showHint(
    context: context,
    globalPosition: anchor,
    text: state.strings['topicTypeConfigHint'],
    isRtl: state.strings.isRtl,
  );
}

class _TypeNames {
  const _TypeNames({
    required this.name,
    required this.nameHe,
    this.purpose = '',
  });

  final String name;
  final String nameHe;
  final String purpose;
}

class _TopicTypeNameDialog extends StatefulWidget {
  const _TopicTypeNameDialog({required this.state});

  final AppState state;

  @override
  State<_TopicTypeNameDialog> createState() => _TopicTypeNameDialogState();
}

class _TopicTypeNameDialogState extends State<_TopicTypeNameDialog> {
  late final TextEditingController _name;
  late final TextEditingController _nameHe;
  final _purpose = TextEditingController();

  @override
  void initState() {
    super.initState();
    _name = TextEditingController();
    _nameHe = TextEditingController();
  }

  @override
  void dispose() {
    _name.dispose();
    _purpose.dispose();
    _nameHe.dispose();
    super.dispose();
  }

  bool get _ready =>
      _name.text.trim().isNotEmpty && _nameHe.text.trim().isNotEmpty;

  void _submit() {
    if (!_ready) return;
    Navigator.pop(
      context,
      _TypeNames(
        name: _name.text.trim(),
        nameHe: _nameHe.text.trim(),
        purpose: _purpose.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state.strings;
    return AppAdaptiveDialogShell(
      title: Text(s['newTopicType']),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(s['cancel']),
        ),
        ListenableBuilder(
          listenable: Listenable.merge([_name, _nameHe]),
          builder: (context, _) {
            return FilledButton(
              onPressed: _ready ? _submit : null,
              child: Text(s['create']),
            );
          },
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppDialogField(
            label: s['nameEnglish'],
            child: TextField(
              controller: _name,
              autofocus: true,
              textInputAction: TextInputAction.next,
              decoration: DialogFieldStyle.decoration(),
            ),
          ),
          const SizedBox(height: DialogFieldStyle.fieldGap),
          AppDialogField(
            label: s['nameHebrew'],
            child: TextField(
              controller: _nameHe,
              textDirection: TextDirection.rtl,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              decoration: DialogFieldStyle.decoration(),
            ),
          ),
          const SizedBox(height: DialogFieldStyle.fieldGap),
          AppDialogField(
            label: s.isRtl ? 'מטרה' : 'Purpose',
            child: TextField(
              controller: _purpose,
              minLines: 2,
              maxLines: 4,
              decoration: DialogFieldStyle.decoration(),
            ),
          ),
        ],
      ),
    );
  }
}

class _TopicTypesListDialog extends StatefulWidget {
  const _TopicTypesListDialog({required this.state});

  final AppState state;

  @override
  State<_TopicTypesListDialog> createState() => _TopicTypesListDialogState();
}

class _TopicTypesListDialogState extends State<_TopicTypesListDialog> {
  AppState get state => widget.state;
  var _reordering = false;

  Future<void> _create() async {
    await createTopicTypeFromDialog(
      context: context,
      state: state,
      showConfigHint: false,
    );
    if (mounted) setState(() {});
  }

  Future<void> _open(TopicType type) async {
    await showTopicTypeDialog(context: context, state: state, type: type);
    if (mounted) setState(() {});
  }

  Future<void> _openTemplate(TopicType type) {
    return openTypeTemplateAndDismiss(
      context: context,
      state: state,
      type: type,
    );
  }

  Future<void> _delete(TopicType type) async {
    final s = state.strings;
    final confirmed = await showAppConfirmDialog(
      context: context,
      title: s['deleteTopicTypeTitle'],
      message: s.deleteTopicTypeMessage(state.topicTypeDisplayName(type)),
      confirmLabel: s['delete'],
      cancelLabel: s['cancel'],
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    try {
      await state.deleteTopicType(type);
      if (mounted) setState(() {});
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.message.isEmpty ? s['typeInUse'] : error.message),
        ),
      );
    }
  }

  Widget _rowActions(TopicType type, {Widget? leading}) {
    final s = state.strings;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ?leading,
        IconButton(
          tooltip: s['editTemplate'],
          icon: const AppIcon(AppIcons.edit, size: 16),
          onPressed: () => _openTemplate(type),
        ),
        IconButton(
          tooltip: s['delete'],
          icon: const AppIcon(AppIcons.trash, size: 16),
          onPressed: () => _delete(type),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final s = state.strings;
        final types = state.topicTypes;

        return AppAdaptiveDialogShell(
          title: Text(s['topicTypes']),
          width: AppDialogMetrics.wideWidth,
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(s['close']),
            ),
            if (types.length >= 2)
              TextButton(
                onPressed: () => setState(() => _reordering = !_reordering),
                child: Text(_reordering ? s['arrangeDone'] : s['reorderTypes']),
              ),
            FilledButton(onPressed: _create, child: Text(s['newTopicType'])),
          ],
          child: SizedBox(
            height: 260,
            child: types.isEmpty
                ? Center(
                    child: Text(
                      s['noTopicTypes'],
                      textAlign: TextAlign.center,
                      style: AppTypography.metaStyle,
                    ),
                  )
                : _reordering
                ? Material(
                    color: Colors.transparent,
                    child: ReorderableListView.builder(
                      itemCount: types.length,
                      buildDefaultDragHandles: false,
                      proxyDecorator: (child, index, animation) {
                        return Material(
                          color: AppColors.noteTop.withValues(alpha: 0.94),
                          borderRadius: BorderRadius.circular(8),
                          child: child,
                        );
                      },
                      onReorder: (oldIndex, newIndex) {
                        if (newIndex > oldIndex) newIndex -= 1;
                        final next = List<TopicType>.from(types);
                        next.insert(newIndex, next.removeAt(oldIndex));
                        state.reorderTopicTypes(next);
                      },
                      itemBuilder: (context, index) {
                        final type = types[index];
                        return Material(
                          key: ValueKey(type.id),
                          color: Colors.transparent,
                          child: ListTile(
                            dense: true,
                            title: Text(state.topicTypeDisplayName(type)),
                            onTap: () => _open(type),
                            trailing: _rowActions(
                              type,
                              leading: ReorderableDragStartListener(
                                index: index,
                                child: const Padding(
                                  padding: EdgeInsetsDirectional.only(end: 4),
                                  child: AppIcon(AppIcons.menu, size: 16),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  )
                : ListView.builder(
                    itemCount: types.length,
                    itemBuilder: (context, index) {
                      final type = types[index];
                      return ListTile(
                        dense: true,
                        title: Text(state.topicTypeDisplayName(type)),
                        onTap: () => _open(type),
                        trailing: _rowActions(type),
                      );
                    },
                  ),
          ),
        );
      },
    );
  }
}

class _TopicTypeDialog extends StatefulWidget {
  const _TopicTypeDialog({required this.state, required this.typeId});

  final AppState state;
  final int typeId;

  @override
  State<_TopicTypeDialog> createState() => _TopicTypeDialogState();
}

class _TopicTypeDialogState extends State<_TopicTypeDialog> {
  AppState get state => widget.state;
  late final TextEditingController _name;
  late final TextEditingController _nameHe;
  final _purpose = TextEditingController();
  List<AppFile> _templateFiles = const [];
  var _loadingFiles = false;

  late final TopicType? _originalType;
  TopicType? get _type => state.topicTypeById(widget.typeId);

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: _type?.name ?? '');
    _originalType = _type;
    _purpose.text = _originalType?.purpose ?? '';
    _nameHe = TextEditingController(text: _type?.nameHe ?? '');
    state.loadAutomations();
    state.loadAiActions();
    _loadTemplate();
  }

  @override
  void dispose() {
    _name.dispose();
    _purpose.dispose();
    _nameHe.dispose();
    super.dispose();
  }

  Future<void> _loadTemplate() async {
    final type = _type;
    final templateId = type?.templateTopicId;
    if (templateId == null) {
      setState(() {
        _templateFiles = const [];
      });
      return;
    }
    setState(() => _loadingFiles = true);
    try {
      final files = await state.filesForTopic(templateId);
      if (!mounted) return;
      setState(() {
        _templateFiles = files;
        _loadingFiles = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingFiles = false);
    }
  }

  Future<void> _saveAndClose() async {
    final type = _originalType;
    final name = _name.text.trim();
    final nameHe = _nameHe.text.trim();
    if (type == null) return;
    if (name.isEmpty || nameHe.isEmpty) return;
    if (name != type.name ||
        nameHe != type.nameHe ||
        _purpose.text.trim() != type.purpose) {
      try {
        await state.updateTopicType(type, {
          'name': name,
          if (_purpose.text.trim() != type.purpose) ...{
            'purpose': _purpose.text.trim(),
            'purpose_revision': type.purposeRevision,
          },
          'name_he': nameHe,
        });
      } on ApiException catch (error) {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
        return;
      }
    }
    if (mounted) Navigator.pop(context);
  }

  Future<void> _openTemplate() async {
    final type = _type;
    if (type == null) return;
    await openTypeTemplateAndDismiss(
      context: context,
      state: state,
      type: type,
    );
  }

  Future<void> _addExistingAction() async {
    final type = _type;
    if (type == null) return;
    final s = state.strings;
    final globals = [
      for (final action in state.aiActions)
        if (action.topicTypeId == null) action,
    ];
    if (globals.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(s['noGlobalActionsToAdd'])));
      return;
    }
    final picked = await showAppChoiceDialog(
      context: context,
      title: s['addExistingAction'],
      cancelLabel: s['cancel'],
      items: globals,
      itemBuilder: (context, action, _) =>
          DialogChoiceText(state.aiActionDisplayName(action)),
    );
    if (picked == null || !mounted) return;
    await state.updateAiAction(picked, {'topic_type_id': type.id});
    if (mounted) setState(() {});
  }

  Future<void> _createAction() async {
    final type = _type;
    if (type == null) return;
    final saved = await showAiActionEditDialog(
      context: context,
      state: state,
      initialTopicTypeId: type.id,
    );
    if (saved != null && mounted) setState(() {});
  }

  Future<void> _createAutomation() async {
    final type = _type;
    if (type == null) return;
    final saved = await showAutomationBuilderDialog(
      context: context,
      state: state,
      initialScope: AutomationScope.ofType(type.id),
    );
    if (saved && mounted) setState(() {});
  }

  Future<void> _editAutomation(Automation automation) async {
    final saved = await showAutomationBuilderDialog(
      context: context,
      state: state,
      automation: automation,
    );
    if (saved && mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final s = state.strings;
    final type = _type;
    if (type == null) {
      return AppAdaptiveDialogShell(
        title: Text(s['topicType']),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(s['close']),
          ),
        ],
        child: Text(s['noTopicTypes'], style: AppTypography.metaStyle),
      );
    }

    final actions = state.aiActionsForType(type.id);
    final automations = state.automationsForType(type.id);

    return AppAdaptiveDialogShell(
      title: Text(s['editTopicType']),
      width: AppDialogMetrics.wideWidth,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(s['close']),
        ),
        ListenableBuilder(
          listenable: Listenable.merge([_name, _nameHe]),
          builder: (context, _) {
            final ready =
                _name.text.trim().isNotEmpty && _nameHe.text.trim().isNotEmpty;
            return FilledButton(
              onPressed: ready ? _saveAndClose : null,
              child: Text(s['save']),
            );
          },
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppDialogField(
            label: s['nameEnglish'],
            child: TextField(
              controller: _name,
              decoration: DialogFieldStyle.decoration(),
            ),
          ),
          const SizedBox(height: DialogFieldStyle.fieldGap),
          AppDialogField(
            label: s['nameHebrew'],
            child: TextField(
              controller: _nameHe,
              textDirection: TextDirection.rtl,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _saveAndClose(),
              decoration: DialogFieldStyle.decoration(),
            ),
          ),
          const SizedBox(height: DialogFieldStyle.fieldGap),
          AppDialogField(
            label: s.isRtl ? 'מטרה' : 'Purpose',
            child: TextField(
              controller: _purpose,
              minLines: 2,
              maxLines: 4,
              decoration: DialogFieldStyle.decoration(),
            ),
          ),
          const SizedBox(height: DialogFieldStyle.fieldGap),
          _TypeSection(
            label: s['template'],
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    onPressed: _openTemplate,
                    child: Text(s['editTemplate']),
                  ),
                ),
                if (_loadingFiles) ...[
                  const SizedBox(height: 8),
                  const LinearProgressIndicator(minHeight: 2),
                ] else if (_templateFiles.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(s['templateFiles'], style: DialogFieldStyle.labelStyle),
                  for (final file in _templateFiles)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(file.name, style: AppTypography.metaStyle),
                    ),
                ] else ...[
                  const SizedBox(height: 6),
                  Text(s['noTemplateFiles'], style: AppTypography.metaStyle),
                ],
              ],
            ),
          ),
          const SizedBox(height: DialogFieldStyle.fieldGap),
          _TypeSection(
            label: s['typeAiActions'],
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (actions.isEmpty)
                  Text(s['noTypeActions'], style: AppTypography.metaStyle)
                else
                  for (final action in actions)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(state.aiActionDisplayName(action)),
                      onTap: () async {
                        await showAiActionEditDialog(
                          context: context,
                          state: state,
                          action: action,
                        );
                        if (mounted) setState(() {});
                      },
                    ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Wrap(
                    spacing: 8,
                    children: [
                      TextButton(
                        onPressed: _addExistingAction,
                        child: Text(s['addExistingAction']),
                      ),
                      TextButton(
                        onPressed: _createAction,
                        child: Text(s['createAiAction']),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: DialogFieldStyle.fieldGap),
          _TypeSection(
            label: s['typeAutomations'],
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (automations.isEmpty)
                  Text(s['noTypeAutomations'], style: AppTypography.metaStyle)
                else
                  for (final automation in automations)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(state.automationDisplayName(automation)),
                      onTap: () => _editAutomation(automation),
                    ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    onPressed: _createAutomation,
                    child: Text(s['createAutomation']),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TypeSection extends StatelessWidget {
  const _TypeSection({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        color: AppColors.noteTop.withValues(alpha: 0.55),
        border: Border.all(
          color: AppColors.noteBorder.withValues(alpha: 0.68),
          width: 0.85,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(label, style: DialogFieldStyle.labelStyle),
            const SizedBox(height: DialogFieldStyle.fieldGap),
            child,
          ],
        ),
      ),
    );
  }
}
