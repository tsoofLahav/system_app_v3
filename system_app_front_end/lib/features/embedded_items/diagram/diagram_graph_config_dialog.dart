import 'package:flutter/material.dart';

import '../../../app/app_state.dart';
import '../../../infrastructure/ui/adaptive_dialog.dart';
import '../../../infrastructure/ui/app_segmented_toggle.dart';
import '../../../infrastructure/ui/app_typography.dart';
import '../../../infrastructure/ui/dialog_field_style.dart';
import '../data/object_service.dart';

Future<void> showDiagramGraphConfigDialog({
  required BuildContext context,
  required AppState state,
}) {
  return showAppDialog<void>(
    context: context,
    builder: (ctx) => DiagramGraphConfigDialog(state: state),
  );
}

class DiagramGraphConfigDialog extends StatelessWidget {
  const DiagramGraphConfigDialog({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final s = state.strings;
        return AppAdaptiveDialogShell(
          title: Text(s['diagramGraphConfig']),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(s['ok']),
            ),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              AppDialogChoiceField<DiagramColorMode>(
                label: s['diagramGraphColors'],
                options: [
                  AppSegmentedOption(
                    value: DiagramColorMode.byTopic,
                    label: s['diagramColorByTopic'],
                  ),
                  AppSegmentedOption(
                    value: DiagramColorMode.byTag,
                    label: s['diagramColorByTag'],
                  ),
                ],
                selected: state.diagramColorMode,
                onSelected: state.setDiagramColorMode,
              ),
              const SizedBox(height: DialogFieldStyle.fieldGap),
              AppDialogChoiceField<bool>(
                label: s['diagramUnconnected'],
                options: [
                  AppSegmentedOption(
                    value: false,
                    label: s['diagramUnconnectedHide'],
                  ),
                  AppSegmentedOption(
                    value: true,
                    label: s['diagramUnconnectedShow'],
                  ),
                ],
                selected: state.diagramShowUnconnected,
                onSelected: state.setDiagramShowUnconnected,
              ),
              const SizedBox(height: DialogFieldStyle.fieldGap),
              Text(
                s['diagramArrangeHint'],
                style: AppTypography.metaStyle,
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: () {
                    state.requestDiagramRelayout();
                    Navigator.pop(context);
                  },
                  child: Text(s['diagramArrangeNow']),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
