import 'package:flutter/material.dart';

import '../../infrastructure/localization/app_strings.dart';
import '../../infrastructure/ui/app_segmented_toggle.dart';
import '../../infrastructure/ui/dialog_field_style.dart';

class AgentModelField extends StatefulWidget {
  const AgentModelField({
    super.key,
    required this.strings,
    required this.load,
    required this.value,
    required this.onChanged,
  });

  final AppStrings strings;
  final Future<List<String>> Function() load;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  State<AgentModelField> createState() => _AgentModelFieldState();
}

class _AgentModelFieldState extends State<AgentModelField> {
  late Future<List<String>> _models = widget.load();

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final labels = {
      '': s['agentDefaultModel'],
      'gpt-5.6-luna': s['agentModelFast'],
      'gpt-5.6-terra': s['agentModelBalanced'],
      'gpt-5.5': s['agentModelDeep'],
    };
    return FutureBuilder<List<String>>(
      future: _models,
      builder: (context, snapshot) {
        final available = snapshot.data ?? const <String>[];
        final options = [
          for (final entry in labels.entries)
            if (entry.key.isEmpty ||
                available.contains(entry.key) ||
                widget.value == entry.key)
              AppSegmentedOption(value: entry.key, label: entry.value),
          // Keep an older action's model visible until explicitly replaced.
          if (!labels.containsKey(widget.value))
            AppSegmentedOption(value: widget.value, label: widget.value),
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppDialogChoiceField<String>(
              label: s['agentModel'],
              options: options,
              selected: widget.value,
              onSelected: widget.onChanged,
            ),
            if (snapshot.hasError)
              TextButton(
                onPressed: () => setState(() => _models = widget.load()),
                child: Text(s['agentModelsRetry']),
              ),
          ],
        );
      },
    );
  }
}
