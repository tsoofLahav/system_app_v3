import 'package:flutter/material.dart';

import '../app_state.dart';
import '../../features/documents/rich_text/rtl/text_direction_policy.dart';
import '../../features/documents/editor/document_text_size.dart';
import '../../infrastructure/localization/app_language.dart';
import '../../infrastructure/platform/app_form_factor.dart';
import '../../infrastructure/ui/adaptive_dialog.dart';
import '../../infrastructure/ui/app_segmented_toggle.dart';
import '../../infrastructure/ui/dialog_field_style.dart';
import '../../features/topics/topic_types/topic_type_dialog.dart';
import 'shortcut_preferences_dialog.dart';
import 'profile_dialog.dart';

Future<void> showPreferencesDialog({
  required BuildContext context,
  required AppState state,
}) {
  return showAppDialog<void>(
    context: context,
    builder: (ctx) => PreferencesDialog(state: state),
  );
}

class PreferencesDialog extends StatelessWidget {
  const PreferencesDialog({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final s = state.strings;

        return AppAdaptiveDialogShell(
          title: Text(s['preferences']),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(s['ok']),
            ),
          ],
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppDialogField(
                label: s['profiles'],
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    onPressed: () => showProfileDialog(context, state),
                    child: Text(s['switchProfile']),
                  ),
                ),
              ),
              const SizedBox(height: DialogFieldStyle.fieldGap),
              AppDialogChoiceField<AppLanguage>(
                label: s['language'],
                options: [
                  AppSegmentedOption(
                    value: AppLanguage.en,
                    label: s['english'],
                  ),
                  AppSegmentedOption(value: AppLanguage.he, label: s['hebrew']),
                ],
                selected: state.language,
                onSelected: state.setLanguage,
              ),
              const SizedBox(height: DialogFieldStyle.fieldGap),
              AppDialogChoiceField<TextDirectionPolicy>(
                label: s['writingDirection'],
                options: [
                  AppSegmentedOption(
                    value: TextDirectionPolicy.firstStrong,
                    label: s['directionFirstStrong'],
                  ),
                  AppSegmentedOption(
                    value: TextDirectionPolicy.appLanguage,
                    label: s['directionAppLanguage'],
                  ),
                ],
                selected: state.writingDirection,
                onSelected: state.setWritingDirection,
              ),
              const SizedBox(height: DialogFieldStyle.fieldGap),
              AppDialogChoiceField<DocumentTextSize>(
                label: s['documentTextSize'],
                options: [
                  for (final size in DocumentTextSize.values)
                    AppSegmentedOption(value: size, label: size.label),
                ],
                selected: state.documentTextSize,
                onSelected: state.setDocumentTextSize,
              ),
              const SizedBox(height: DialogFieldStyle.fieldGap),
              AppDialogField(
                label: s['topicTypes'],
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FilledButton(
                    onPressed: () => showTopicTypesListDialog(
                      context: context,
                      state: state,
                    ),
                    child: Text(s['manageTopicTypes']),
                  ),
                ),
              ),
              const SizedBox(height: DialogFieldStyle.fieldGap),
              AppDialogField(
                label: s['reorderSidebar'],
                hint: s['reorderSidebarHint'],
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FilledButton(
                    onPressed: () {
                      final turningOn = !state.sidebarReorderMode;
                      state.toggleSidebarReorderMode();
                      if (turningOn && context.mounted) {
                        Navigator.pop(context);
                      }
                    },
                    child: Text(
                      state.sidebarReorderMode
                          ? s['doneReorderSidebar']
                          : s['startReorderSidebar'],
                    ),
                  ),
                ),
              ),
              if (!isPhoneLayout) ...[
                const SizedBox(height: DialogFieldStyle.fieldGap),
                AppDialogField(
                  label: s['shortcuts'],
                  hint: s['shortcutHint'],
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FilledButton(
                      onPressed: () => showShortcutPreferencesDialog(
                        context: context,
                        state: state,
                      ),
                      child: Text(s['shortcutManage']),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
