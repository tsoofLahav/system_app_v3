import 'package:flutter/material.dart';

import '../../infrastructure/localization/app_strings.dart';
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
    return AppDialogField(
      label: s['agentModel'],
      child: FutureBuilder<List<String>>(
        future: _models,
        builder: (context, snapshot) {
          final values = {'', ...?snapshot.data, widget.value};
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                initialValue: widget.value,
                isExpanded: true,
                decoration: DialogFieldStyle.decoration(),
                items: [
                  for (final model in values)
                    DropdownMenuItem(
                      value: model,
                      child: Text(
                        model.isEmpty ? s['agentDefaultModel'] : model,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (value) => widget.onChanged(value ?? ''),
              ),
              if (snapshot.hasError)
                TextButton(
                  onPressed: () => setState(() => _models = widget.load()),
                  child: Text(s['agentModelsRetry']),
                ),
            ],
          );
        },
      ),
    );
  }
}
