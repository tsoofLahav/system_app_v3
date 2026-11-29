import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';

import '../automation.dart';
import '../../topics/data/topic.dart';
import '../../documents/editor/editor_key_handoff.dart';
import '../../documents/rich_text/dialog_formatted_field.dart';
import '../../../infrastructure/ui/adaptive_dialog.dart';
import '../../../infrastructure/ui/app_colors.dart';
import '../../../infrastructure/ui/confirm_dialog.dart';
import '../../../infrastructure/ui/dialog_field_style.dart';
import '../../topics/topic/topic_appearance.dart';
import '../../../infrastructure/localization/app_strings.dart';
import 'automation_input_service.dart';

/// Keep in sync with `COMPLIMENTARY_INPUT_MAX_CHARS` in the automation_input backend.
const complimentaryInputMaxChars = 12000;

/// Opens input from a task and submits only when the dialog returns answers.
Future<void> openAutomationInput({
  required BuildContext context,
  required Automation automation,
  required AppStrings strings,
  required Iterable<Topic> topics,
  required AutomationInputService input,
  required Future<void> Function(int, Map<String, dynamic>) onSubmit,
}) async {
  final body = await _collectInput(
    context: context,
    automation: automation,
    strings: strings,
    topics: topics,
    input: input,
  );
  if (body == null || !context.mounted) return;
  try {
    await onSubmit(automation.id, body);
  } catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          error is TimeoutException
              ? strings['automationInputUnconfirmed']
              : '$error',
        ),
      ),
    );
  }
}

Future<Map<String, dynamic>?> _collectInput({
  required BuildContext context,
  required Automation automation,
  required AppStrings strings,
  required Iterable<Topic> topics,
  required AutomationInputService input,
}) async {
  final Map<String, dynamic> fields;
  try {
    fields = await input.loadFields(automation.id);
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    }
    return null;
  }
  if (!context.mounted) return null;
  final steps = (fields['steps'] as List).cast<Map<String, dynamic>>();
  if (steps.isEmpty) return null;
  final version = fields['steps_version'] as String;
  final localDraft = input.retryDraft(automation.id);
  final savedInput = automation.inputRunFailed
      ? automation.pendingUserInput
      : null;
  final draft = localDraft ?? savedInput;
  return showAppDialog<Map<String, dynamic>>(
    context: context,
    builder: (ctx) => _ComplimentaryInputDialog(
      strings: strings,
      knownTopics: topics,
      topics: (fields['topics'] as List).cast<Map<String, dynamic>>(),
      steps: steps,
      stepsVersion: version,
      draft: draft?['steps_version'] == version ? draft : null,
      retrySubmission: localDraft != null && !automation.inputRunFailed,
    ),
  );
}

class _ComplimentaryInputDialog extends StatefulWidget {
  const _ComplimentaryInputDialog({
    required this.strings,
    required this.knownTopics,
    required this.topics,
    required this.steps,
    required this.stepsVersion,
    required this.draft,
    required this.retrySubmission,
  });

  final AppStrings strings;
  final Iterable<Topic> knownTopics;
  final List<Map<String, dynamic>> topics;
  final List<Map<String, dynamic>> steps;
  final String stepsVersion;
  final Map<String, dynamic>? draft;
  final bool retrySubmission;

  @override
  State<_ComplimentaryInputDialog> createState() =>
      _ComplimentaryInputDialogState();
}

class _ComplimentaryInputDialogState extends State<_ComplimentaryInputDialog> {
  late final List<TextEditingController> _controllers;
  final _firstFocus = FocusNode();
  final _answers = <int, List<String>>{};
  var _index = 0;
  var _closing = false;
  var _confirmingExit = false;

  bool get _perTopic => widget.topics.length > 1;

  Map<String, dynamic>? get _currentTopic =>
      widget.topics.isEmpty ? null : widget.topics[_index];

  Topic? get _resolvedTopic {
    final id = _currentTopic?['id'];
    if (id is! int) return null;
    for (final topic in widget.knownTopics) {
      if (topic.id == id) return topic;
    }
    return null;
  }

  bool get _overLimit => _controllers.any(
    (controller) => controller.text.trim().length > complimentaryInputMaxChars,
  );

  @override
  void initState() {
    super.initState();
    final notes = widget.draft?['by_step'] as Map?;
    for (var page = 0; page < max(1, widget.topics.length); page++) {
      _answers[page] = [
        for (final step in widget.steps)
          _draftText(notes?['${step['position']}'], page),
      ];
    }
    _controllers = [
      for (final text in _answers[0]!)
        TextEditingController(text: text)..addListener(_onTextChanged),
    ];
    runWhenKeyboardIdle(() {
      if (mounted) _firstFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.removeListener(_onTextChanged);
      controller.dispose();
    }
    _firstFocus.dispose();
    super.dispose();
  }

  String _draftText(Object? note, int page) {
    if (note is! Map) return '';
    if (widget.topics.isEmpty) return note['text'] as String? ?? '';
    final topic = widget.topics[page];
    return (note['by_topic'] as Map?)?['${topic['id']}'] as String? ?? '';
  }

  void _onTextChanged() {
    if (mounted) setState(() {});
  }

  bool get _hasUnsavedInput {
    for (final page in _answers.keys) {
      for (final (field, step) in widget.steps.indexed) {
        final text = page == _index
            ? _controllers[field].text.trim()
            : _answers[page]![field];
        final initial =
            (widget.draft?['by_step'] as Map?)?['${step['position']}'];
        if (text != _draftText(initial, page).trim()) return true;
      }
    }
    return false;
  }

  Future<void> _requestExit() async {
    if (_closing || _confirmingExit) return;
    _confirmingExit = true;
    try {
      await whenKeyboardIdle();
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      if (_hasUnsavedInput) {
        final s = widget.strings;
        final confirmed = await showAppConfirmDialog(
          context: context,
          title: s['automationInputExitTitle'],
          message: s['automationInputExitMessage'],
          confirmLabel: s['automationInputExitConfirm'],
          cancelLabel: s['automationInputExitStay'],
          destructive: true,
        );
        if (!confirmed) return;
        await whenKeyboardIdle();
        if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      }
      _closing = true;
      Navigator.pop(context);
    } finally {
      _confirmingExit = false;
    }
  }

  void _storeCurrent() {
    _answers[_index] = [
      for (final controller in _controllers) controller.text.trim(),
    ];
  }

  void _showIndex(int index) {
    final currentIndex = _index;
    runWhenKeyboardIdle(() {
      if (!mounted ||
          _closing ||
          _confirmingExit ||
          _overLimit ||
          _index != currentIndex) {
        return;
      }
      _storeCurrent();
      setState(() => _index = index);
      final answers = _answers[index];
      for (final (field, controller) in _controllers.indexed) {
        final text = answers?[field] ?? '';
        controller.value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        );
      }
      _firstFocus.requestFocus();
    });
  }

  Map<String, dynamic> _body() => {
    'steps_version': widget.stepsVersion,
    'by_step': {
      for (final (field, step) in widget.steps.indexed)
        '${step['position']}': widget.topics.isEmpty
            ? {'text': _answers[0]![field]}
            : {
                'by_topic': {
                  for (final (page, topic) in widget.topics.indexed)
                    '${topic['id']}': _answers[page]![field],
                },
              },
    },
  };

  void _finish() {
    if (_closing || _confirmingExit || _overLimit) return;
    _closing = true;
    runWhenKeyboardIdle(() {
      if (!mounted) return;
      _storeCurrent();
      final body = _body();
      final sameInput =
          jsonEncode(widget.draft?['by_step']) == jsonEncode(body['by_step']);
      body['submission_id'] = widget.retrySubmission && sameInput
          ? (widget.draft?['submission_id'])
          : null;
      if (body['submission_id'] == null) {
        final random = Random.secure();
        body['submission_id'] = List.generate(
          16,
          (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
        ).join();
      }
      Navigator.pop(context, body);
    });
  }

  String _titleLabel() {
    final s = widget.strings;
    final topic = _resolvedTopic;
    if (topic != null) {
      return s.userInputForTopic(s.displayTopicName(topic.name));
    }
    final name = '${_currentTopic?['name'] ?? ''}'.trim();
    if (name.isNotEmpty) return s.userInputForTopic(name);
    return s['userInputTitle'];
  }

  Color? get _headerAccent {
    final topic = _resolvedTopic;
    if (topic != null) return TopicAppearance.accentFor(topic);
    final hex = '${_currentTopic?['color'] ?? ''}'.trim();
    if (hex.isEmpty) return null;
    return TopicAppearance.colorFromHex(hex);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final last = !_perTopic || _index >= widget.topics.length - 1;
    final over = _overLimit;

    return PopScope<Map<String, dynamic>>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _requestExit();
      },
      child: AppAdaptiveDialogShell(
        title: Text(_titleLabel()),
        headerAccent: _headerAccent,
        headerAccentIsMain: false,
        headerAccentTintAlpha: AppColors.topicDialogVeilAlpha,
        actions: [
          TextButton(
            onPressed: _closing ? null : _requestExit,
            child: Text(s['cancel']),
          ),
          if (_perTopic && _index > 0)
            TextButton(
              onPressed: _closing ? null : () => _showIndex(_index - 1),
              child: Text(s['back']),
            ),
          FilledButton(
            onPressed: _closing || over
                ? null
                : (last ? _finish : () => _showIndex(_index + 1)),
            child: Text(last ? s['submitInput'] : s['next']),
          ),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (index, step) in widget.steps.indexed) ...[
              if (index > 0) const SizedBox(height: 16),
              _buildField(index, step, last: last),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildField(
    int index,
    Map<String, dynamic> step, {
    required bool last,
  }) {
    final s = widget.strings;
    final controller = _controllers[index];
    final count = controller.text.trim().length;
    final over = count > complimentaryInputMaxChars;
    final name = (step[s.isRtl ? 'name_he' : 'name'] as String?)?.trim();
    final fallbackName = (step['name'] as String?)?.trim();
    final position = step['position'];
    final label = name != null && name.isNotEmpty
        ? name
        : (fallbackName != null && fallbackName.isNotEmpty
              ? fallbackName
              : (s.isRtl ? 'פעולת AI $position' : 'AI step $position'));
    final prompt = (step['prompt'] as String?)?.trim() ?? '';

    return AppDialogField(
      label: label,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (prompt.isNotEmpty) ...[Text(prompt), const SizedBox(height: 8)],
          DialogFormattedField(
            controller: controller,
            focusNode: index == 0 ? _firstFocus : null,
            strings: s,
            minLines: 3,
            maxLines: 12,
            onEnter: widget.steps.length == 1
                ? () {
                    if (_closing || _confirmingExit || _overLimit) return;
                    if (last) {
                      _finish();
                    } else {
                      _showIndex(_index + 1);
                    }
                  }
                : null,
          ),
          const SizedBox(height: 4),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              over
                  ? s.userInputOverLimit(complimentaryInputMaxChars)
                  : s.userInputCharCount(count, complimentaryInputMaxChars),
              style: DialogFieldStyle.labelStyle.copyWith(
                color: over ? AppColors.destructive : AppColors.textHint,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
