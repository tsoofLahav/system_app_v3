import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_state.dart';
import '../../infrastructure/ui/adaptive_dialog.dart';
import '../../infrastructure/ui/compact_calendar.dart';
import '../../infrastructure/ui/dialog_field_style.dart';
import '../../infrastructure/ui/dialog_metrics.dart';
import '../../infrastructure/ui/time_picker_dialog.dart';
import 'automation.dart';
import 'schedule_format.dart';
import 'schedule_kind_field.dart';

Future<bool> showSectionWindowEditor({
  required BuildContext context,
  required AppState state,
  required Automation automation,
}) async {
  final saved = await showAppDialog<bool>(
    context: context,
    builder: (ctx) =>
        _SectionWindowEditor(state: state, automation: automation),
  );
  return saved ?? false;
}

class _SectionWindowEditor extends StatefulWidget {
  const _SectionWindowEditor({required this.state, required this.automation});

  final AppState state;
  final Automation automation;

  @override
  State<_SectionWindowEditor> createState() => _SectionWindowEditorState();
}

class _SectionWindowEditorState extends State<_SectionWindowEditor> {
  late AutomationSchedule _schedule;
  late final _purpose = TextEditingController(text: widget.automation.purpose);
  late final TextEditingController _hours;
  late final TextEditingController _minutes;
  var _saving = false;

  @override
  void initState() {
    super.initState();
    _schedule = AutomationSchedule.parse(widget.automation.schedule);
    final total = widget.automation.windowDurationMinutes ?? 0;
    _hours = TextEditingController(text: '${total ~/ 60}');
    _minutes = TextEditingController(text: '${total % 60}');
  }

  @override
  void dispose() {
    _purpose.dispose();
    _hours.dispose();
    _minutes.dispose();
    super.dispose();
  }

  int? get _durationMinutes {
    final hours = int.tryParse(_hours.text.trim()) ?? 0;
    final minutes = int.tryParse(_minutes.text.trim()) ?? 0;
    final total = hours * 60 + minutes;
    return total > 0 ? total : null;
  }

  bool get _canSave => _durationMinutes != null;

  Future<void> _save() async {
    final duration = _durationMinutes;
    if (duration == null) return;
    setState(() => _saving = true);
    try {
      await widget.state.updateAutomation(widget.automation, {
        if (_purpose.text.trim() != widget.automation.purpose) ...{
          'purpose': _purpose.text.trim(),
          'purpose_revision': widget.automation.purposeRevision,
        },
        'schedule': _schedule.toDsl(),
        'timezone': AutomationSchedule.defaultTimezone,
        'window_duration_minutes': duration,
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  String _whenCaption() => _schedule.whenCaption(widget.state.strings);

  @override
  Widget build(BuildContext context) {
    final s = widget.state.strings;
    final time = AppCompactTimePicker(
      title: s['time'],
      value: timeOfDayFromHmm(_schedule.time),
      onChanged: (picked) {
        setState(
          () => _schedule = _schedule.copyWith(time: hmmFromTimeOfDay(picked)),
        );
      },
    );

    return AppAdaptiveDialogShell(
      title: Text(widget.state.automationDisplayName(widget.automation)),
      width: AppDialogMetrics.extraWideWidth,
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: Text(s['cancel']),
        ),
        FilledButton(
          onPressed: _canSave && !_saving ? _save : null,
          child: Text(s['save']),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
          AutomationScheduleKindField(
            schedule: _schedule,
            strings: s,
            onChanged: (next) => setState(() => _schedule = next),
          ),
          const SizedBox(height: DialogFieldStyle.fieldGap),
          if (_schedule.uiKind == AutomationSchedule.daily)
            time
          else
            Row(
              children: [
                Expanded(
                  child: AppCompactCalendar(
                    title: s['chooseDays'],
                    weekdayLabels: s.narrowWeekdaysSundayFirst,
                    formatMonth: s.monthYear,
                    isMarked: _schedule.marksDate,
                    caption: _whenCaption(),
                    onDaySelected: (date) {
                      setState(() => _schedule = _schedule.applyingDate(date));
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(child: time),
              ],
            ),
          const SizedBox(height: DialogFieldStyle.fieldGap),
          AppDialogField(
            label: s['windowDuration'],
            child: Row(
              children: [
                Expanded(
                  child: AppDialogField(
                    label: s['durationHours'],
                    child: TextField(
                      controller: _hours,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: DialogFieldStyle.decoration(),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: AppDialogField(
                    label: s['durationMinutes'],
                    child: TextField(
                      controller: _minutes,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: DialogFieldStyle.decoration(),
                      onChanged: (_) => setState(() {}),
                    ),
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
