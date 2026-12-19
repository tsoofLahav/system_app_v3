import 'package:flutter/material.dart';

import 'app_language.dart';

/// UI strings and English DB-key → display label maps.
/// Database values stay in English; only on-screen labels are translated.
class AppStrings {
  const AppStrings._(
    this.language,
    this._ui,
    this._views,
    this._topicTypes,
    this._fileNames,
    this._fileTypes,
    this._layouts,
    this._automationNames,
    this._automationDescriptions,
  );

  final AppLanguage language;

  bool get isRtl => language == AppLanguage.he;
  TextDirection get textDirection =>
      isRtl ? TextDirection.rtl : TextDirection.ltr;

  final Map<String, String> _ui;
  final Map<String, String> _views;
  final Map<String, String> _topicTypes;
  final Map<String, String> _fileNames;
  final Map<String, String> _fileTypes;
  final Map<String, String> _layouts;
  final Map<String, String> _automationNames;
  final Map<String, String> _automationDescriptions;

  static AppStrings forLanguage(AppLanguage language) =>
      language == AppLanguage.he ? he : en;

  static const AppStrings en = AppStrings._(
    AppLanguage.en,
    _uiEn,
    _viewsEn,
    _topicTypesEn,
    _fileNamesEn,
    _fileTypesEn,
    _layoutsEn,
    _automationNamesEn,
    _automationDescriptionsEn,
  );

  static const AppStrings he = AppStrings._(
    AppLanguage.he,
    _uiHe,
    _viewsHe,
    _topicTypesHe,
    _fileNamesHe,
    _fileTypesHe,
    _layoutsHe,
    _automationNamesHe,
    _automationDescriptionsHe,
  );

  String operator [](String key) => _ui[key] ?? key;

  String viewLabel(String type) => _views[type] ?? type;
  String topicTypeLabel(String type) => _topicTypes[type] ?? type;
  String fileNameLabel(String englishName) =>
      _fileNames[englishName] ?? englishName;
  String fileTypeLabel(String type) => _fileTypes[type] ?? type;
  String layoutLabel(String id) => _layouts[id] ?? id;

  /// Built-in automation name by English definition [key] (from backend).
  String automationNameLabel(String key, {String? fallback}) =>
      _automationNames[key] ?? fallback ?? key;

  /// Built-in automation description by English definition [key].
  String automationDescriptionLabel(String key, {String? fallback}) =>
      _automationDescriptions[key] ?? fallback ?? '';

  String displayTopicName(String? topicName) {
    if (topicName == 'automations') return _views['automations'] ?? topicName!;
    if (topicName == 'Reports') return this['reportsTopic'];
    if (topicName == null || topicName == 'main') return this['main'];
    return topicName;
  }

  String deleteTopicMessage(String name) =>
      this['deleteTopicBody'].replaceAll('{name}', name);

  String deleteViewMessage(String name) =>
      this['deleteViewBody'].replaceAll('{name}', name);

  String deleteTopicTypeMessage(String name) =>
      this['deleteTopicTypeBody'].replaceAll('{name}', name);

  String deletePartMessage(String name) =>
      this['deletePartBody'].replaceAll('{name}', name);

  String deleteFileMessage(String name) =>
      this['deleteFileBody'].replaceAll('{name}', name);

  String archiveFileMessage(String name) =>
      this['archiveFileBody'].replaceAll('{name}', name);

  String unarchiveFileMessage(String name) =>
      this['unarchiveFileBody'].replaceAll('{name}', name);

  String archiveTopicHeadline(String name) =>
      this['archiveTopicHeadline'].replaceAll('{name}', name);

  String templateForType(String name) =>
      this['templateForType'].replaceAll('{name}', name);

  String compactUndoInFile(String file, String topic) =>
      this['compactUndoInFile']
          .replaceAll('{file}', file)
          .replaceAll('{topic}', topic);

  String compactUndoOneAdded(String text) =>
      this['compactUndoOneAdded'].replaceAll('{text}', text);

  String compactUndoOneEdited(String text) =>
      this['compactUndoOneEdited'].replaceAll('{text}', text);

  String compactUndoOneRemoved(String text) =>
      this['compactUndoOneRemoved'].replaceAll('{text}', text);

  String compactUndoManyChanges(int count) =>
      this['compactUndoManyChanges'].replaceAll('{count}', '$count');

  String reviewCounter(int index, int total) => '$index / $total';

  /// The action that has to leave the bar for this one to take its seat.
  String actionReplaces(String name) =>
      this['actionReplacesBody'].replaceAll('{name}', name);

  String editActionTitle(String name) =>
      this['editActionTitle'].replaceAll('{name}', name);

  String deleteActionMessage(String name) =>
      this['deleteActionBody'].replaceAll('{name}', name);

  String editAutomationTitle(String name) =>
      this['editAutomationTitle'].replaceAll('{name}', name);

  String deleteAutomationMessage(String name) =>
      this['deleteAutomationBody'].replaceAll('{name}', name);

  String weeklyScheduleCaption(String dayKey) =>
      this['weeklyScheduleCaption'].replaceAll('{day}', this[dayKey]);

  String weeklyMultiCaption(List<String> dayKeys) => this['weeklyMultiCaption']
      .replaceAll('{days}', joinList([for (final key in dayKeys) this[key]]));

  String monthlyScheduleCaption(String placementKey, String dayKey) {
    return this['monthlyScheduleCaption']
        .replaceAll('{placement}', _placementWord(placementKey))
        .replaceAll('{day}', this[dayKey]);
  }

  String monthlyMultiCaption(
    List<({String placementKey, String dayKey})> slots,
  ) => this['monthlyMultiCaption'].replaceAll(
    '{slots}',
    _monthlySlotsPhrase(slots),
  );

  String everyNMonthsCaption(int n, String placementKey, String dayKey) {
    return this['everyNMonthsCaption']
        .replaceAll('{n}', '$n')
        .replaceAll('{placement}', _placementWord(placementKey))
        .replaceAll('{day}', this[dayKey]);
  }

  String everyNMonthsMultiCaption(
    int n,
    List<({String placementKey, String dayKey})> slots,
  ) => this['everyNMonthsMultiCaption']
      .replaceAll('{n}', '$n')
      .replaceAll('{slots}', _monthlySlotsPhrase(slots));

  String joinList(List<String> items) {
    if (items.isEmpty) return '';
    if (items.length == 1) return items.first;
    final last = items.last;
    final rest = items.sublist(0, items.length - 1).join(this['listComma']);
    return this['listAnd']
        .replaceAll('{rest}', rest)
        .replaceAll('{last}', last);
  }

  String _placementWord(String placementKey) {
    var placement = this[placementKey];
    if (language == AppLanguage.en) placement = placement.toLowerCase();
    return placement;
  }

  String monthlySlotLabel(String placementKey, String dayKey) =>
      this['monthlySlotLabel']
          .replaceAll('{placement}', _placementWord(placementKey))
          .replaceAll('{day}', this[dayKey]);

  String _monthlySlotsPhrase(
    List<({String placementKey, String dayKey})> slots,
  ) {
    final phrases = [
      for (final slot in slots)
        monthlySlotLabel(slot.placementKey, slot.dayKey),
    ];
    if (language == AppLanguage.en && phrases.length > 1) {
      return joinList([
        phrases.first,
        ...phrases.skip(1).map((phrase) => 'the $phrase'),
      ]);
    }
    return joinList(phrases);
  }

  static const _monthKeys = [
    'monthJan',
    'monthFeb',
    'monthMar',
    'monthApr',
    'monthMay',
    'monthJun',
    'monthJul',
    'monthAug',
    'monthSep',
    'monthOct',
    'monthNov',
    'monthDec',
  ];

  String monthYear(DateTime date) {
    final month = this[_monthKeys[date.month - 1]];
    if (language == AppLanguage.en) return '$month, ${date.year}';
    return '$month ${date.year}';
  }

  List<String> get narrowWeekdaysSundayFirst => [
    this['narrowSun'],
    this['narrowMon'],
    this['narrowTue'],
    this['narrowWed'],
    this['narrowThu'],
    this['narrowFri'],
    this['narrowSat'],
  ];

  String reviewDecidedCount(int decided, int total) =>
      this['reviewDecidedCount']
          .replaceAll('{decided}', '$decided')
          .replaceAll('{total}', '$total');

  String archiveDeleteBody(int count) =>
      this['archiveDeleteBody'].replaceAll('{count}', '$count');

  String shortcutConflict(String actionLabel) =>
      this['shortcutConflict'].replaceAll('{action}', actionLabel);

  String moreFiles(int count) =>
      this['moreFiles'].replaceAll('{count}', count.toString());

  String arrangePosition(int current, int total) => this['arrangePosition']
      .replaceAll('{current}', current.toString())
      .replaceAll('{total}', total.toString());

  String bringFileFromTopicNamed(String topic) =>
      this['bringFileFromTopicNamed'].replaceAll('{topic}', topic);

  String complimentaryInputTitle(String name) =>
      this['complimentaryInputTitle'].replaceAll('{name}', name);

  String complimentaryReviewTitle(String name) =>
      this['complimentaryReviewTitle'].replaceAll('{name}', name);

  String leftoverClearMessage(String view, String section) =>
      this['leftoverClearBody']
          .replaceAll('{view}', view)
          .replaceAll('{section}', section);

  String userInputForTopic(String topic) =>
      this['userInputForTopic'].replaceAll('{topic}', topic);

  String userInputCharCount(int count, int max) => this['userInputCharCount']
      .replaceAll('{count}', '$count')
      .replaceAll('{max}', '$max');

  String userInputOverLimit(int max) =>
      this['userInputOverLimit'].replaceAll('{max}', '$max');

  String markedTextTruncated(int max) =>
      this['markedTextTruncated'].replaceAll('{max}', '$max');

  String newSectionTitle(String viewLabel) =>
      this['newSectionTitle'].replaceAll('{view}', viewLabel);

  String sectionWithDefault(String name) =>
      this['sectionWithDefault'].replaceAll('{name}', name);

  String noTasksInView(String viewLabel) =>
      this['noTasksInView'].replaceAll('{view}', viewLabel);

  String tableRows(int count) =>
      this['tableRows'].replaceAll('{count}', count.toString());

  String unsupportedBlock(String type) =>
      this['unsupportedBlock'].replaceAll('{type}', type);

  String unknownBlock(String type) =>
      this['unknownBlock'].replaceAll('{type}', type);

  String fileTypeOption(String name, String type) => fileTypeLabel(type);

  String processUpdateProgress(int current, int total) =>
      this['processUpdateProgress']
          .replaceAll('{current}', '$current')
          .replaceAll('{total}', '$total');

  String projectUpdateProgress(int current, int total) =>
      this['projectUpdateProgress']
          .replaceAll('{current}', '$current')
          .replaceAll('{total}', '$total');

  String docRowsAdded(int count) =>
      this['docRowsAdded'].replaceAll('{count}', '$count');

  String automationScopeLabel(String scope) =>
      this['automationScope'].replaceAll('{scope}', scope);

  String automationScopeForDefinition(Map<String, dynamic> scopeFixed) {
    final kind = scopeFixed['kind'] as String? ?? 'all';
    final scope = switch (kind) {
      'topic_type' => topicTypeLabel(
        scopeFixed['topic_type'] as String? ?? 'process',
      ),
      'topic' => displayTopicName(scopeFixed['topic_name'] as String?),
      _ => this['allTopics'],
    };
    return automationScopeLabel(scope);
  }

  String taskResetAckTitle(String viewLabel) =>
      this['taskResetAckTitle'].replaceAll('{view}', viewLabel);

  String taskResetAckBody({
    required int resetCount,
    required int missedCount,
  }) => this['taskResetAckBody']
      .replaceAll('{reset}', '$resetCount')
      .replaceAll('{missed}', '$missedCount');

  String taskResetScheduleSummary(int enabledCount) =>
      this['taskResetScheduleSummary'].replaceAll('{count}', '$enabledCount');

  // --- UI keys (use strings['key']) ---

  static const _uiEn = {
    'main': 'Main',
    'views': 'Views',
    'projects': 'Projects',
    'processes': 'Processes',
    'areas': 'Areas',
    'others': 'Others',
    'newTopic': 'New topic',
    'newView': 'New view',
    'newTag': 'New tag',
    'createWhat': 'Create',
    'topic': 'Topic',
    'view': 'View',
    'tag': 'Tag',
    'tags': 'Tags',
    'addTag': 'Add tag…',
    'noTagsYet': 'No tags yet — create one from the sidebar.',
    'diagram': 'Objects map',
    'objectsMap': 'Objects map',
    'diagramEmpty': 'No info objects to show.',
    'diagramEmptyUnconnected':
        'No connected objects to show. Graph configuration can include objects without links.',
    'diagramColorByTopic': 'Topic colors',
    'diagramColorByTag': 'Tag colors',
    'diagramGraphConfig': 'Graph configuration',
    'diagramGraphColors': 'Node colors',
    'diagramUnconnected': 'Unconnected objects',
    'diagramUnconnectedHide': 'Hide',
    'diagramUnconnectedShow': 'Show',
    'diagramCloseAll': 'Close all',
    'diagramArrange': 'Arrange by links',
    'diagramArrangeNow': 'Arrange now',
    'diagramArrangeHint':
        'Places every object from the connections and forgets saved spots. Dragging a chip after that saves the new spot until you arrange again.',
    'addConnection': 'Add connection…',
    'connection': 'Connection',
    'noObjectsToConnect': 'No other objects to connect yet.',
    'connectInfo': 'Connect info…',
    'connectWithout': 'Without',
    'removeConnection': 'Remove connection',
    'searchInfo': 'Search',
    'noInfoObjects': 'No info objects yet.',
    'goToSource': 'Go to source',
    'descriptionInFile': 'In file',
    'editView': 'Edit view',
    'newViewHint': 'View name',
    'viewCadence': 'View type',
    'viewCadenceRepeating': 'Repeating',
    'viewCadenceOneTime': 'One-time',
    'assignTaskViews': 'Choose view…',
    'assignTaskViewsTitle': 'Choose view',
    'chooseViewHint':
        'A task belongs to one view. After you pick a view, pick a section. Marked tasks all get that view and section; each keeps its own topic and list.',
    'taskPending': 'Pending…',
    'taskPendingTitle': 'Pending',
    'taskPendingDate': 'Activate on',
    'taskPendingHint':
        'Keeps its view, but stays off that page until this date.',
    'noViewsYet': 'No views yet — create one from the sidebar.',
    'noView': 'No view',
    'mixedValues': 'Mixed',
    'placeTask': 'Place…',
    'placeTaskTitle': 'Place',
    'placeTopicList': 'Topic and list…',
    'placeTopicListTitle': 'Topic and list',
    'topicField': 'Topic',
    'listField': 'List',
    'viewField': 'View',
    'sectionField': 'Section',
    'defaultSection': 'Default section',
    'defaultSectionHint':
        'Tasks added to this view go here unless another section is chosen.',
    'sectionWithDefault': '{name} (default)',
    'noList': 'No list',
    'searchTopics': 'Search',
    'leaveHomeListTitle': 'Leave original list?',
    'leaveHomeListForListBody':
        'Moving this task to another list removes it from its current list.',
    'leaveHomeListForTopicBody':
        'Changing the topic removes this task from its original list.',
    'leaveHomeListConfirm': 'Continue',
    'edit': 'Edit',
    'delete': 'Delete',
    'retry': 'Retry',
    'taskSaving': 'Saving changes before switching…',
    'taskSaveFailed': 'Changes are still unsaved. Check your connection and retry.',
    'taskSaveConflict': 'This task list changed elsewhere',
    'taskSaveConflictBody': 'Keep your pending changes or use the latest saved version?',
    'taskKeepMine': 'Keep my changes',
    'taskUseServer': 'Use saved version',
    'selectTopic': 'Select a topic',
    'noFilesYet': 'No files yet. Add a file to get started.',
    'topicNoFiles': 'No files on screen. Use + above to add one.',
    'moreFiles': 'More files ({count})',
    'layout': 'Layout',
    'arrangeFiles': 'Arrange files',
    'arrangeDone': 'Done',
    'done': 'Done',
    'arrangeOnScreen': 'On screen',
    'arrangeOffScreen': 'Not on screen',
    'moveFileEarlier': 'Move file earlier',
    'moveFileLater': 'Move file later',
    'arrangePosition': '{current} / {total}',
    'paneDrag': 'Reorder panes',
    'paneDragOn': 'Reorder panes — drag any pane',
    'reorderMode': 'Reorder mode',
    'showFileOnScreen': 'Bring on screen',
    'takeFileOffScreen': 'Take off screen',
    'moveFileToTopic': 'Move file to topic',
    'duplicateFile': 'Duplicate file',
    'duplicateTopic': 'Duplicate topic',
    'moveFileNoOtherTopics': 'No other topics to move this file to.',
    'aiMoveFile': 'Move file to topic (AI)',
    'aiNoFileFocus': 'Place the caret in the file you want to move.',
    'addFile': 'Add file',
    'openMenu': 'Open menu',
    'fileName': 'File name',
    'created': 'Created',
    'close': 'Close',
    'run': 'Run',
    'aiAgent': 'Agent',
    'aiAgentPromptHint': 'What should the agent do?',
    'aiActions': 'AI actions',
    'createAiAction': 'New AI action',
    'createAutomation': 'New automation',
    'scheduledAutomations': 'Scheduled',
    'automationName': 'Name',
    'automationPrompt': 'Prompt',
    'applyMode': 'Apply mode',
    'applyModeReview': 'Review before apply',
    'applyModeDirect': 'Apply directly',
    'applyModeNotify': 'Notify only',
    'noAiActions': 'No AI actions yet.',
    'scheduleCronHint': 'Cron schedule (e.g. 0 8 * * *)',
    'reviewChanges': 'Review changes',
    'aiReviewOpenFile': 'Open the file to review changes',
    'agentModel': 'Model',
    'agentDefaultModel': 'Default',
    'agentModelsRetry': 'Could not load models. Retry',
    'consultApplyMode': 'How to apply',
    'consultApplyModeReview': 'Review changes (diff)',
    'consultApplyModeDirect': 'Apply directly',
    'consultApplyModeHint':
        'For testing — review stores a pending diff on the file',
    'saveAsAction': 'Save as action…',
    'saveAction': 'Save',
    'saveAndRunAction': 'Save and run',
    'actionName': 'Action name',
    'actionNameHint': 'Shown on hover and in the actions menu',
    'actionIcon': 'Icon',
    'actionIconChoose': 'Choose an icon',
    'actionPlace': 'Where it lives',
    'actionPlaceMenu': 'In the menu',
    'actionPlaceHint':
        'The bar holds the agent and 12 saved actions. Existing shortcuts stay; a topic can add two more on ⌘9 and ⌘0.',
    'actionPlaceTopicHint':
        'Shows on this topic — one of two extra spots, only while you are here.',
    'actionTopicSlotsFull': 'This topic already has two specific actions.',
    'actionReplacesBody': 'Takes the seat of {name}.',
    'editActionTitle': 'Editing {name}',
    'deleteActionBody': 'Delete "{name}"?',
    'saved': 'Saved',
    'actionSaved': 'Action saved',
    'manageAiActions': 'AI actions…',
    'noAiActionsHint':
        'No saved actions yet.\nSave one from the agent when a prompt is worth keeping.',
    'putOnBar': 'Put on the bar',
    'takeOffBar': 'Take off the bar',
    'aiBarFull': 'The bar is full — take one off first.',
    'automationScopeKind': 'Scope',
    'scopeAll': 'All topics',
    'scopeOneTopic': 'One topic',
    'scopeTopicType': 'Topic type',
    'pickTopic': 'Choose a topic',
    'automationSteps': 'Steps',
    'builderSectionBasics': 'Details',
    'builderSectionWhen': 'When',
    'addStep': 'Add a step',
    'addStepHint':
        'Add at least one step — a file, a task reset, or an AI run.',
    'stepAi': 'Run AI',
    'stepCreateFile': 'Create a file',
    'stepUnmarkTasks': 'Unmark tasks',
    'stepArchiveFiles': 'Archive files',
    'stepFillFile': 'Add to a file',
    'stepBringFile': 'Project to Home',
    'bringFileNeedScope': 'No files in this scope to project onto Home.',
    'archiveThisFile': 'This file',
    'pickTopicFile': 'Choose a file',
    'editFillFileContent': 'Edit the text',
    'fillFileNeedScope': 'Set the scope to a topic or a type first.',
    'stepAiSource': 'Which prompt',
    'stepAiSaved': 'A saved action',
    'stepAiWrite': 'Write one',
    'pickAiAction': 'Choose an action',
    'noSavedActionsForStep': 'Save an AI action first, then pick it here.',
    'fileNamePattern': 'File name',
    'fileNamePatternHint':
        '{date}, {weekday}, {month}, {year} move with the calendar.',
    'archiveAllInScope': 'Everything in scope',
    'archiveOlderThan': 'Older than',
    'days': 'Days',
    'unmarkAllInScope': 'Every done task in this scope goes back to active.',
    'noAutomationsHint':
        'No automations yet.\nCreate one: a scope, a time, and the steps to run.',
    'sectionWindows': 'Section windows',
    'automationList': 'Which list',
    'searchByName': 'Search by name',
    'searchByNameHint': 'Name',
    'noMatchingAutomations': 'No names match that search.',
    'noSectionWindowsHint':
        'Section windows appear when you add a section to a view.',
    'windowDuration': 'Duration after start',
    'durationHours': 'Hours',
    'durationMinutes': 'Minutes',
    'sectionCadence': 'Section type',
    'sectionCadenceRoutine': 'Routine',
    'sectionCadenceOneTime': 'One-time',
    'requiresUserInput': 'Needs user input',
    'requiresUserInputYes': 'Yes',
    'requiresUserInputNo': 'No',
    'userInputPrompt': 'Input prompt',
    'userInputPromptHint': 'Shown above the text the user types',
    'placeInSection': 'Place complimentary tasks',
    'pickView': 'Choose a view',
    'pickRoutineSection': 'Choose a routine section',
    'scheduleLockedToSection':
        'This clock follows the section window. Change it there.',
    'sectionWindowOffHint':
        'The section window is off, so this automation will not fire on the clock.',
    'complimentaryInputTitle': '{name} automation task',
    'complimentaryReviewTitle': '{name} review task',
    'inputAlreadyReceived': 'User input was already received',
    'automationInputFailed': 'The automation did not finish. Open the task to try again.',
    'automationStatusUnavailable': 'Unable to verify the automation status.',
    'automationInputUnconfirmed': 'No confirmation received. Your input is available when you reopen the task.',
    'reviewInProcess': 'Review is in process',
    'leftoverClearTitle': 'Unfinished tasks',
    'leftoverClearBody':
        '{view} / {section} has unfinished tasks. Choose what to do. “I will do it” keeps this section open until you finish.',
    'leftoverClearApprove': 'Approve',
    'leftoverClearReport': 'Skip and report',
    'leftoverClearDismiss': 'Was done',
    'leftoverClearContinue': 'I will do it',
    'userInputTitle': 'Automation input',
    'userInputForTopic': 'Input for {topic}',
    'userInputCharCount': '{count} / {max}',
    'userInputOverLimit':
        'This note is too long. Shorten it to {max} characters.',
    'submitInput': 'Submit and run',
    'automationInputExitTitle': 'Leave without submitting?',
    'automationInputExitMessage': 'The input you entered will be lost if you leave.',
    'automationInputExitConfirm': 'Leave',
    'automationInputExitStay': 'Keep editing',
    'next': 'Next',
    'back': 'Back',
    'sectionAttention': 'This section still has unfinished tasks',
    'viewAttention': 'A section window still has unfinished tasks',
    'editAutomationTitle': 'Editing {name}',
    'deleteAutomationBody': 'Delete "{name}"?',
    'automationFailed': 'The automation did not finish.',
    'moveStepUp': 'Move up',
    'moveStepDown': 'Move down',
    'aiAgentApplied': 'Changes applied.',
    'undo': 'Undo',
    'compactUndoInFile': 'In file {file}, of {topic}',
    'compactUndoOneAdded': '1 line was added: {text}',
    'compactUndoOneEdited': '1 line was edited: {text}',
    'compactUndoOneRemoved': '1 line was removed: {text}',
    'compactUndoManyChanges': '{count} changes were made',
    'compactUndoShow': 'Show details',
    'compactUndoHide': 'Hide details',
    'undoAgentEdit': 'Undo last AI edit',
    'aiAgentNoChanges': 'No file changes.',
    'bringFile': 'Bring file',
    'bringFileSearchHint': 'topic file name',
    'bringFileEmpty': 'No matching files from other topics.',
    'bringFileFromTopic': 'Tap to bring',
    'bringFileFromTopicNamed': 'From {topic}',
    'bringFileDismiss': 'Dismiss brought file',
    'bringFilePreviewLoading': 'Loading preview…',
    'bringFilePreviewEmpty': 'No content yet',
    'selectView': 'Select a view',
    'bySection': 'By section',
    'byTopic': 'By topic',
    'addSection': 'Add section',
    'sections': 'Sections',
    'reorderSections': 'Reorder sections',
    'reorderTopics': 'Reorder topics',
    'switchToTopics': 'Show by topic',
    'switchToSections': 'Show by section',
    'deleteTaskTitle': 'Delete task?',
    'deleteTaskFromViewBody':
        'This deletes the task from its original list as well, not only from this view.',
    'untitledTaskList': 'Untitled list',
    'addToHomeList': 'Choose list…',
    'changeHomeList': 'Choose list…',
    'createInHomeList': 'Create in list…',
    'changeSection': 'Choose section…',
    'changeTopic': 'Choose topic…',
    'sectionImportant': 'Important',
    'editSection': 'Edit section',
    'openSectionAutomation': 'Open automation',
    'sectionAutomationMissing': 'This section has no automation yet.',
    'deleteSection': 'Delete section',
    'deleteSectionTitle': 'Delete section?',
    'deleteSectionBody':
        'Tasks in this section move to Uncategorized. The section itself is removed.',
    'sectionColor': 'Section color',
    'clearSectionColor': 'Clear color',
    'noColor': 'None',
    'assignToTopic': 'Assign to topic',
    'newSectionTitle': 'New section — {view}',
    'sectionName': 'Section name',
    'markSectionImportant': 'Mark section as important',
    'unmarkSectionImportant': 'Remove important mark',
    'cancel': 'Cancel',
    'add': 'Add',
    'noTasksInView':
        'No tasks in {view} yet.\nRight-click a task and choose Add to…',
    'uncategorized': 'Uncategorized',
    'noTopic': 'No topic',
    'noTasks': 'No tasks',
    'addTo': 'Add to…',
    'addToViewLabel': 'Add to {view}',
    'removeFromView': 'Remove from view',
    'assignedToView': 'Assigned',
    'flipByView': 'Flip by view',
    'flipBack': 'Show blocks',
    'unassignedView': 'Unassigned',
    'copyAllTasks': 'Copy all tasks',
    'editTopic': 'Edit topic',
    'name': 'Name',
    'nameEnglish': 'English name',
    'nameHebrew': 'Hebrew name',
    'type': 'Type',
    'topicType': 'Topic type',
    'topicTypes': 'Topic types',
    'newTopicType': 'New topic type',
    'editTopicType': 'Topic type',
    'deleteTopicTypeTitle': 'Delete this type?',
    'deleteTopicTypeBody':
        'Delete "{name}"? Topics that still use it must be retyped first.',
    'typeInUse': 'This type is still used.',
    'noTopicTypes': 'No topic types yet.',
    'untyped': 'None',
    'template': 'Template',
    'editTemplate': 'Edit template',
    'templateForType': 'Template for {name}',
    'templateFiles': 'Files copied into new topics',
    'noTemplateFiles': 'No files yet. Open the template to add some.',
    'typeAiActions': 'AI actions',
    'typeAutomations': 'Automations',
    'addExistingAction': 'Add an existing action',
    'noTypeActions': 'No actions for this type yet.',
    'noTypeAutomations': 'No automations for this type yet.',
    'noGlobalActionsToAdd': 'Every saved action is already typed.',
    'actionAppliesTo': 'Shown on',
    'actionAppliesEveryTopic': 'Every topic',
    'actionAppliesThisTopic': 'This topic',
    'templateSlot': 'Template file',
    'pickTemplateSlot': 'Choose a file from the template',
    'createFromSlot': 'From the template',
    'createNamedFile': 'Named file',
    'archiveBySlot': 'Template file',
    'archiveAllOrSlot': 'Which files',
    'emoji': 'Emoji',
    'color': 'Color',
    'filesToInclude': 'Files to include',
    'create': 'Create',
    'save': 'Save',
    'deleteTopicTitle': 'Delete topic?',
    'deleteTopicBody': 'Delete "{name}" and its files?',
    'deleteViewTitle': 'Delete view?',
    'deleteViewBody': 'Delete "{name}"? Tasks stay in their files.',
    'deleteFileTitle': 'Delete file?',
    'deleteFileBody': 'Delete "{name}"?',
    'taskSavePending':
        'The task list is still updating. Please try again shortly.',
    'aiSyncConflict': 'Resolve this conflict before using the AI action',
    'editConflictTitle': 'You and the agent both changed this file',
    'editConflictBody':
        'Choose which version to keep. The other will be discarded.',
    'editConflictUseAgent': "Keep the agent's",
    'editConflictKeepYours': 'Keep yours',
    'fileMenu': 'File actions',
    'archiveTopic': 'Archive topic',
    'archiveTopicBody': 'Move “{name}” and all its files to Archive and remove it from the main menu?',
    'restoreTopic': 'Restore topic',
    'restoreTopicBody': 'Return “{name}” to the main menu? Its files will stay in Archive.',
    'archiveFile': 'Archive file',
    'archiveFileTitle': 'Archive file?',
    'archiveFileBody':
        'Move "{name}" to Archive? You can browse it later from the sidebar.',
    'unarchiveFile': 'Unarchive',
    'unarchiveFileTitle': 'Unarchive file?',
    'unarchiveFileBody':
        'Restore "{name}" to its topic? It will appear first on the page.',
    'allFilesExist': 'All available files already exist for this topic.',
    'ok': 'OK',
    'addBlock': 'Add block',
    'addPart': 'Add part',
    'addNewPart': 'New part…',
    'addExistingPart': 'Existing part…',
    'partName': 'Part name',
    'partNameHint': 'e.g. Auth flow',
    'editPart': 'Rename part',
    'deletePart': 'Delete part',
    'deletePartBody':
        'Delete "{name}"? It will be removed from the part list. Placed headers in files are kept.',
    'partAlreadyInFile': 'Already in this file',
    'noPartsAvailable': 'No other parts to add',
    'addText': 'Add text',
    'addHeader': 'Add header',
    'addSummary': 'Add summary',
    'addChecklist': 'Add checklist',
    'addInnerList': 'Add list',
    'checklistSaveFailed': 'Could not save the checkbox. Please try again.',
    'addTask': 'Add task',
    'addImage': 'Add image',
    'addTable': 'Add table',
    'addList': 'Add points',
    'addDetails': 'Add details',
    'addGraph': 'Add graph',
    'addTaskList': 'Add task list',
    'addRow': 'Add row',
    'addColumn': 'Add column',
    'addRowAbove': 'Add row above',
    'addRowBelow': 'Add row below',
    'addRowAfter': 'Add row after',
    'addColumnBefore': 'Add column before',
    'addColumnAfter': 'Add column after',
    'deleteBlock': 'Delete block',
    'detailsUntitled': 'Untitled details',
    'detailsInsertAtCursor': 'Insert at cursor',
    'detailsCopyText': 'Copy details text',
    'attachDetails': 'Attach details…',
    'attachDetailsTitle': 'Attach details',
    'attachDetailsPrompt': 'Link details to “{task}”',
    'attachDetailsConfirm': 'Attach',
    'detachDetails': 'Detach details',
    'noDetailsInTopic': 'No details blocks in this topic yet.',
    'bulletList': 'Bullet list',
    'numberedList': 'Numbered list',
    'list': 'List',
    'table': 'Table',
    'switchToNumbers': 'Switch to numbers',
    'switchToPoints': 'Switch to points',
    'cut': 'Cut',
    'copy': 'Copy',
    'copyObject': 'Copy object',
    'objectPasteFailed':
        'Could not paste the object. Check your connection and that the source still exists, then try again.',
    'paste': 'Paste',
    'more': 'More',
    'info': 'Info',
    'bold': 'Bold',
    'italic': 'Italic',
    'underline': 'Underline',
    'strikethrough': 'Strikethrough',
    'makeLink': 'Make link',
    'makeList': 'Make list',
    'moveObject': 'Move object',
    'look': 'Look',
    'design': 'Design',
    'lookCard': 'Card',
    'lookPlain': 'Plain',
    'lookRuled': 'Ruled',
    'lookGrid': 'Grid',
    'lookOpen': 'Open',
    'lookLined': 'Lined',
    'lookNone': 'None',
    'lookFrame': 'Frame',
    'lookGlass': 'Glass',
    'lookOutline': 'Lines',
    'lookFill': 'Fill',
    'lookGreyscale': 'Greyscale',
    'lookFrameGreyscale': 'Frame + greyscale',
    'mergeWithNext': 'Merge with next',
    'textSizeUp': 'Larger text',
    'textSizeDown': 'Smaller text',
    'graphBar': 'Bar chart',
    'graphLine': 'Line chart',
    'graphPie': 'Pie chart',
    'graphType': 'Chart',
    'graphRemoveVariable': 'Remove variable',
    'graphChangeColors': 'Change colors',
    'paletteTeal': 'Teal',
    'paletteWarm': 'Warm',
    'paletteCool': 'Cool',
    'paletteBright': 'Bright',
    'paletteMuted': 'Muted',
    'paletteForest': 'Forest',
    'paletteSunset': 'Sunset',
    'graphVariable': 'Variable',
    'editGraph': 'Edit graph data',
    'replaceImage': 'Replace image',
    'resetImageWidth': 'Reset image width',
    'imageMakeSmaller': 'Make smaller',
    'imageMakeLarger': 'Make larger',
    'imageSizeTiny': 'Tiny',
    'imageSizeQuarter': 'Quarter',
    'imageSizeHalf': 'Half',
    'imageSizeFull': 'Full size',
    'addPoint': 'Add point',
    'deleteFile': 'Delete file',
    'tasksActive': 'Active',
    'tasksDone': 'Done',
    'reorderTasks': 'Reorder tasks',
    'objectEnter': 'Open object',
    'objectLeave': 'Leave object',
    'objectArrowUp': 'Up',
    'objectArrowDown': 'Down',
    'objectArrowLeft': 'Left',
    'objectArrowRight': 'Right',
    'reorderRows': 'Reorder rows…',
    'reorderColumns': 'Reorder columns…',
    'doneReorder': 'Done',
    'markAllDone': 'Mark all done',
    'markAllActive': 'Mark all active',
    'reorderFailed': 'Could not reorder',
    'dropHere': 'Drop here',
    'emptySlot': 'Empty slot',
    'writeHere': '...',
    'addItem': 'Add item',
    'unsupportedBlock': 'Unsupported block: {type}',
    'noImage': 'No image',
    'boardAddImage': 'Add image',
    'boardEmptyHint': 'Add images and drag them anywhere on the board',
    'boardDeleteImage': 'Remove',
    'boardCrop': 'Crop image',
    'boardAiPromptTitle': 'Describe the image',
    'boardAiPromptHint': 'Write what you want the AI to generate…',
    'boardCopyImage': 'Copy image',
    'boardPasteImage': 'Paste image',
    'boardBackground': 'Background',
    'boardBackgroundCustom': 'Custom color…',
    'boardBgWhite': 'White',
    'boardBgLightGray': 'Light gray',
    'boardBgSky': 'Sky',
    'boardBgCream': 'Cream',
    'measurement': 'Measurement',
    'tableRows': 'Table: {count} rows',
    'graphPlaceholder': 'Enter values below',
    'graphDuplicateDay': 'Only one grade per day is allowed',
    'unknownBlock': 'Unknown block: {type}',
    'searchEmoji': 'Search emoji',
    'insertEmoji': 'Insert emoji…',
    'chooseEmoji': 'Choose an emoji',
    'chooseColor': 'Choose color',
    'emojiPickerKeyboardHint':
        'Tab: emojis ↔ sections · arrows move · Enter chooses',
    'colorPickerKeyboardHint':
        'Tab: presets · spectrum · hex · arrows move · Enter chooses',
    'moreColors': 'More colors',
    'clearColor': 'Clear color',
    'choose': 'Choose',
    'language': 'Language',
    'writingDirection': 'Writing direction',
    'directionRtl': 'Right to left',
    'directionLtr': 'Left to right',
    'directionDefault': 'Use default direction',
    'directionFirstStrong': 'First letter',
    'directionAppLanguage': 'App language',
    'documentTextSize': 'Text size',
    'documentTextSizeSmall': 'Small',
    'documentTextSizeMedium': 'Medium',
    'documentTextSizeLarge': 'Large',
    'preferences': 'Preferences',
    'profiles': 'Profiles',
    'switchProfile': 'Switch profile',
    'personalProfile': 'Personal',
    'demoProfile': 'Demo',
    'profileName': 'New profile name',
    'createBlankProfile': 'Create blank profile',
    'profilesHint': 'Separate journals for personal use and demos. No login or password.',
    'manageTopicTypes': 'Manage types…',
    'reorderSidebar': 'Sidebar order',
    'reorderSidebarHint':
        'Drag handles on topics and views until you turn this off.',
    'startReorderSidebar': 'Reorder',
    'doneReorderSidebar': 'Stop reordering',
    'reorderTypes': 'Reorder',
    'topicTypeConfigHint': 'Type settings are managed from here.',
    'shortcuts': 'Shortcuts',
    'shortcutHint':
        'Text shortcuts need a caret. The rest work anywhere except inside a dialog.',
    'shortcutPressKeys': 'Press shortcut…',
    'shortcutConflict': 'Already used by {action}',
    'shortcutChange': 'Change',
    'shortcutReset': 'Reset',
    'shortcutResetAll': 'Reset all defaults',
    'shortcutManage': 'Manage shortcuts…',
    'shortcutGoHome': 'Go home',
    'shortcutInsertEmoji': 'Insert emoji',
    'shortcutBringFile': 'Bring file',
    'shortcutOpenArrange': 'Arrange files',
    'shortcutOpenFileLayout': 'File layout',
    'shortcutToggleGridFileLayout': 'Toggle grid layout',
    'shortcutCycleMainFiles': 'Cycle files',
    'shortcutCycleMainFilesBack': 'Cycle files backward',
    'shortcutAddFile': 'Add file',
    'shortcutAddTopic': 'Add topic',
    'shortcutAddView': 'Add view',
    'shortcutAssignTaskView': 'Choose view and section',
    'shortcutToggleLayoutMode': 'Toggle flip / view layout',
    'shortcutToggleLanguage': 'Switch language',
    'shortcutAddConnection': 'List',
    'shortcutReorderMode': 'Reorder mode',
    'shortcutMoveObject': 'Move object',
    'shortcutCategoryNavigation': 'Navigation',
    'shortcutCategoryAi': 'AI tools',
    'shortcutCategoryText': 'Text formatting',
    'shortcutCategoryObjects': 'Insert object',
    'shortcutCategoryBlocks': 'Insert object',
    'english': 'English',
    'hebrew': 'עברית',
    'ai': 'AI',
    'aiConsult': 'Consult',
    'aiActionSlot1': 'AI action 1',
    'aiActionSlot2': 'AI action 2',
    'aiActionSlot3': 'AI action 3',
    'aiActionSlot4': 'AI action 4',
    'aiActionSlot5': 'AI action 5',
    'aiActionSlot6': 'AI action 6',
    'aiActionSlot7': 'AI action 7',
    'aiActionSlot9': 'Topic AI action 1',
    'aiActionSlot10': 'Topic AI action 2',
    'aiSuggestEmojiNeedSelection': 'Select text to suggest an emoji.',
    'aiSuggestEmojiFailed': 'Could not suggest an emoji.',
    'aiReview': 'Review',
    'aiNoContext':
        'Select text or place the caret on a line, task, or list item.',
    'markedTextTruncated':
        'Only the first {max} characters of the marked text were sent to the agent.',
    'aiRunning': 'Running…',
    'aiCanceling': 'Canceling the action…',
    'aiDone': 'Done',
    'archive': 'Archive',
    'reportsTopic': 'Reports',
    'archiveTopicHeadline': '{name} - Archive',
    'automations': 'Automations',
    'dailyRotation': 'Daily rotation',
    'updateAllProcesses': 'Update all processes',
    'enabled': 'Enabled',
    'disabled': 'Disabled',
    'schedule': 'Schedule',
    'frequency': 'Frequency',
    'mainAutomations': 'Main automations',
    'noAutomations': 'No main automations yet.',
    'editTime': 'Edit time',
    'runNow': 'Run now',
    'automationRan': 'Automation started.',
    'automationUncheckToRun': 'Uncheck this task to run the automation.',
    'automationNotTriggerTask': 'This is not the automation trigger task.',
    'automationCompleted': 'Automation finished.',
    'automationRunning': 'Running…',
    'automationRunFailed': 'Automation failed.',
    'summaryTasksReadOnly': 'Summary tasks are not editable, only markable.',
    'onceADay': 'Once a day',
    'onceAWeek': 'Once a week',
    'fewTimesAWeek': 'A few times a week',
    'onceAMonth': 'Once a month',
    'fewTimesAMonth': 'A few times a month',
    'onceInMonths': 'Once in months',
    'scheduleDay': 'Day',
    'scheduleWeek': 'Week',
    'scheduleMonth': 'Month',
    'onceInMonthsCount': 'Every how many months',
    'lockMonthInterval': 'Every month',
    'unlockMonthInterval': 'Every few months',
    'time': 'Time',
    'chooseDay': 'Choose day',
    'chooseDays': 'Choose days',
    'weeklyScheduleCaption': 'Every {day}',
    'weeklyMultiCaption': 'Every {days}',
    'monthlyScheduleCaption': 'The {placement} {day} of each month',
    'monthlyMultiCaption': 'The {slots} of each month',
    'everyNMonthsCaption': 'Every {n} months, the {placement} {day}',
    'everyNMonthsMultiCaption': 'Every {n} months, the {slots}',
    'monthlySlotLabel': '{placement} {day}',
    'listComma': ', ',
    'listAnd': '{rest} and {last}',
    'narrowSun': 'S',
    'narrowMon': 'M',
    'narrowTue': 'T',
    'narrowWed': 'W',
    'narrowThu': 'T',
    'narrowFri': 'F',
    'narrowSat': 'S',
    'monthJan': 'January',
    'monthFeb': 'February',
    'monthMar': 'March',
    'monthApr': 'April',
    'monthMay': 'May',
    'monthJun': 'June',
    'monthJul': 'July',
    'monthAug': 'August',
    'monthSep': 'September',
    'monthOct': 'October',
    'monthNov': 'November',
    'monthDec': 'December',
    'dayOfWeek': 'Day of week',
    'placementInMonth': 'Placement in month',
    'first': 'First',
    'second': 'Second',
    'third': 'Third',
    'last': 'Last',
    'monday': 'Monday',
    'tuesday': 'Tuesday',
    'wednesday': 'Wednesday',
    'thursday': 'Thursday',
    'friday': 'Friday',
    'saturday': 'Saturday',
    'sunday': 'Sunday',
    'automationTimeHelp': 'HH:MM',
    'triggerByTime': 'By time',
    'triggerByChanges': 'By changes',
    'triggerByTask': 'By task',
    'automationScope': 'Scope: {scope}',
    'allTopics': 'All topics',
    'automationTrigger': 'Activation',
    'automationTriggerView': 'View',
    'automationTriggerSection': 'Section',
    'automationTriggerSectionHelp':
        'Create a section in this view if none exist.',
    'automationTaskPlacement': 'Task placement',
    'automationResetTargetView': 'View to reset',
    'automationResetGroupedHelp':
        'Manage reset schedules per task view inside this automation.',
    'automationResetQuarterly': 'Quarterly',
    'automationResetQuarterlyInterval': 'Quarterly jump',
    'automationResetEvery3Months': 'Every 3 months',
    'automationResetEvery4Months': 'Every 4 months',
    'automationResetSyncMonthly': 'Sync with monthly timing',
    'automationResetSyncedMonthlyTime':
        'Uses the monthly placement, day, and time.',
    'taskResetScheduleSummary': '{count} view schedules configured',
    'createSection': 'Create section',
    'aiProposals': 'AI suggestions',
    'approve': 'Approve',
    'reject': 'Reject',
    'pendingSuggestions': 'Pending suggestions',
    'processUpdateReview': 'Review process update',
    'projectUpdateReview': 'Review project update',
    'reviewPlan': 'Plan',
    'reviewExecution': 'Execution',
    'reviewTasks': 'Tasks',
    'reviewPart': 'Part',
    'reviewNewPart': 'New part',
    'reviewProjectUpdate': 'Review project update',
    'planReviewComplete': 'Plan review complete',
    'continueToTasks': 'Continue to tasks',
    'applySuggestion': 'Apply',
    'finishReview': 'Finish refresh',
    'finishUpdate': 'Finish update',
    'approveAll': 'Approve all',
    'suggestedNewPoint': 'New point',
    'replaceWith': 'Replace with',
    'reviewContextNote':
        'Unchanged lines are shown for context. Review suggested changes only.',
    'reviewPaneCurrent': 'Current',
    'reviewPaneSuggested': 'Suggested',
    'reviewAccept': 'Accept',
    'reviewReject': 'Reject',
    'reviewFinish': 'Finish',
    'reviewDocumentAdded': 'Added',
    'reviewDocumentArchived': 'Archived',
    'reviewDocumentMoved': 'Moved',
    'reviewDiscard': 'Discard',
    'reviewSaving': 'Saving…',
    'reviewNoChanges': 'Nothing to review.',
    'reviewTopicNoChanges': 'This topic has no changes pending.',
    'reviewFilesPending': 'Files to review',
    'reviewDecidedCount': '{decided} of {total} decided',
    'previousProcess': 'Previous process',
    'nextProcess': 'Next process',
    'previousProject': 'Previous project',
    'nextProject': 'Next project',
    'processUpdateProgress': 'Process {current} of {total}',
    'projectUpdateProgress': 'Project {current} of {total}',
    'processRefreshSkipped': 'Automatic process update skipped',
    'projectUpdateSkipped': 'Automatic project update skipped',
    'logForProject': 'Log for project…',
    'attachToProject': 'Attach to project…',
    'noProjectsAvailable': 'No projects available.',
    'docRowsAdded': 'Added {count} documentation row(s)',
    'processDocumentationInputLabel': 'Daily input',
    'processDocumentationInputHint': 'What happened in this process today?',
    'processDocumentationGradeLabel': 'Progress grade (1–10)',
    'processDocumentationInputRequired':
        'Enter daily input and choose a grade before saving.',
    'processDocumentationMissingDoc':
        'This process has no documentation file. Skip to continue.',
    'processDocumentationDuplicateGrade':
        'A grade already exists for this date. Change it in the graph.',
    'skip': 'Skip',
    'dismiss': 'Dismiss',
    'unchanged': 'Unchanged',
    'suggestedChange': 'Suggested change',
    'automationAbandonTitle': 'Discard suggested changes?',
    'automationAbandonBody':
        'Marking this task done will discard all pending updates from this automation run.',
    'automationAbandonConfirm': 'Discard changes',
    'archiveSearchHint': 'Search archived files…',
    'archiveNoFiles': 'No archived files in this topic.',
    'archiveNoSearchResults': 'No archived files match your search.',
    'archiveSelectFile': 'Select a file to preview',
    'archiveDeleteSelect': 'Select archived files to delete',
    'archiveDeleteConfirm': 'Delete selected files',
    'archiveDeleteTitle': 'Delete archived files?',
    'archiveDeleteBody': 'Delete {count} archived files permanently?',
    'archiveDeleteDone': 'Cancel selection',
    'taskResetAckTitle': '{view} tasks reset',
    'taskResetAckBody':
        '{reset} completed tasks were unchecked. {missed} tasks were already unchecked and were recorded as missed.',
    'taskResetMissedTitle': 'Missed tasks',
    'taskResetReportArchived': 'A detailed report was saved in Archive.',
  };

  static const _uiHe = {
    'main': 'ראשי',
    'views': 'תצוגות',
    'projects': 'פרויקטים',
    'processes': 'תהליכים',
    'areas': 'תחומים',
    'others': 'שונות',
    'newTopic': 'נושא חדש',
    'newView': 'תצוגה חדשה',
    'newTag': 'תג חדש',
    'createWhat': 'יצירה',
    'topic': 'נושא',
    'view': 'תצוגה',
    'tag': 'תג',
    'tags': 'תגים',
    'addTag': 'הוסף תג…',
    'noTagsYet': 'אין תגים עדיין — צרו אחד מהסרגל הצדדי.',
    'diagram': 'מפת אובייקטים',
    'objectsMap': 'מפת אובייקטים',
    'diagramEmpty': 'אין אובייקטי מידע להצגה.',
    'diagramEmptyUnconnected':
        'אין אובייקטים מחוברים להצגה. בהגדרות הגרף אפשר לכלול גם אובייקטים בלי חיבורים.',
    'diagramColorByTopic': 'צבעי נושא',
    'diagramColorByTag': 'צבעי תג',
    'diagramGraphConfig': 'הגדרות גרף',
    'diagramGraphColors': 'צבעי צמתים',
    'diagramUnconnected': 'אובייקטים בלי חיבור',
    'diagramUnconnectedHide': 'הסתר',
    'diagramUnconnectedShow': 'הצג',
    'diagramCloseAll': 'סגור הכל',
    'diagramArrange': 'סדר לפי חיבורים',
    'diagramArrangeNow': 'סדר עכשיו',
    'diagramArrangeHint':
        'מציב את כל האובייקטים לפי החיבורים ושוכח את המיקומים השמורים. גרירת צומת אחרי זה שומרת את הנקודה החדשה עד הסידור הבא.',
    'addConnection': 'הוסף חיבור…',
    'connection': 'חיבור',
    'noObjectsToConnect': 'אין אובייקטים אחרים לחיבור.',
    'connectInfo': 'חבר למידע…',
    'connectWithout': 'ללא',
    'removeConnection': 'הסר חיבור',
    'searchInfo': 'חיפוש',
    'noInfoObjects': 'אין אובייקטי מידע עדיין.',
    'goToSource': 'עבור למקור',
    'descriptionInFile': 'בקובץ',
    'editView': 'עריכת תצוגה',
    'newViewHint': 'שם התצוגה',
    'viewCadence': 'סוג תצוגה',
    'viewCadenceRepeating': 'חוזרת',
    'viewCadenceOneTime': 'חד־פעמית',
    'assignTaskViews': 'בחר תצוגה…',
    'assignTaskViewsTitle': 'בחירת תצוגה',
    'chooseViewHint':
        'משימה שייכת לתצוגה אחת. אחרי בחירת תצוגה יש לבחור מדור. משימות מסומנות מקבלות כולן את אותה תצוגה ומדור; כל אחת שומרת על הנושא והרשימה שלה.',
    'taskPending': 'ממתין…',
    'taskPendingTitle': 'ממתין',
    'taskPendingDate': 'הפעלה בתאריך',
    'taskPendingHint': 'נשארת בתצוגה, אבל לא מופיעה שם עד לתאריך זה.',
    'noViewsYet': 'אין תצוגות עדיין — צרו אחת מהתפריט הצדדי.',
    'noView': 'ללא תצוגה',
    'mixedValues': 'מעורב',
    'placeTask': 'מקם…',
    'placeTaskTitle': 'מיקום',
    'placeTopicList': 'נושא ורשימה…',
    'placeTopicListTitle': 'נושא ורשימה',
    'topicField': 'נושא',
    'listField': 'רשימה',
    'viewField': 'תצוגה',
    'sectionField': 'מדור',
    'defaultSection': 'מדור ברירת מחדל',
    'defaultSectionHint':
        'משימות שנוספות לתצוגה זו נכנסות לכאן אלא אם נבחר מדור אחר.',
    'sectionWithDefault': '{name} (ברירת מחדל)',
    'noList': 'ללא רשימה',
    'searchTopics': 'חיפוש',
    'leaveHomeListTitle': 'לעזוב את הרשימה המקורית?',
    'leaveHomeListForListBody':
        'העברת המשימה לרשימה אחרת מסירה אותה מהרשימה הנוכחית.',
    'leaveHomeListForTopicBody':
        'שינוי הנושא מסיר את המשימה מהרשימה המקורית שלה.',
    'leaveHomeListConfirm': 'המשך',
    'edit': 'עריכה',
    'delete': 'מחיקה',
    'retry': 'נסה שוב',
    'taskSaving': 'שומר שינויים לפני המעבר…',
    'taskSaveFailed': 'השינויים עדיין לא נשמרו. בדקו את החיבור ונסו שוב.',
    'taskSaveConflict': 'רשימת המשימות השתנתה במקום אחר',
    'taskSaveConflictBody': 'לשמור את השינויים שלך או להשתמש בגרסה השמורה העדכנית?',
    'taskKeepMine': 'שמור את השינויים שלי',
    'taskUseServer': 'השתמש בגרסה השמורה',
    'selectTopic': 'בחר נושא',
    'noFilesYet': 'אין קבצים עדיין. הוסף קובץ כדי להתחיל.',
    'topicNoFiles': 'אין קבצים על המסך. השתמש ב־+ למעלה כדי להוסיף.',
    'moreFiles': 'קבצים נוספים ({count})',
    'layout': 'פריסה',
    'arrangeFiles': 'סידור קבצים',
    'arrangeDone': 'סיום',
    'done': 'סיום',
    'arrangeOnScreen': 'על המסך',
    'arrangeOffScreen': 'לא על המסך',
    'moveFileEarlier': 'הזז קובץ קדימה',
    'moveFileLater': 'הזז קובץ אחורה',
    'arrangePosition': '{current} / {total}',
    'paneDrag': 'סידור חלוניות',
    'paneDragOn': 'סידור חלוניות — גרור חלונית',
    'reorderMode': 'סידור קבצים',
    'showFileOnScreen': 'הצג על המסך',
    'takeFileOffScreen': 'הסר מהמסך',
    'moveFileToTopic': 'העבר קובץ לנושא',
    'duplicateFile': 'שכפל קובץ',
    'duplicateTopic': 'שכפל נושא',
    'moveFileNoOtherTopics': 'אין נושאים אחרים להעברת הקובץ.',
    'aiMoveFile': 'העבר קובץ לנושא (AI)',
    'aiNoFileFocus': 'מקם את הסמן בקובץ שברצונך להעביר.',
    'addFile': 'הוסף קובץ',
    'openMenu': 'פתח תפריט',
    'fileName': 'שם קובץ',
    'created': 'נוצר',
    'close': 'סגור',
    'run': 'הרץ',
    'aiAgent': 'סוכן',
    'aiAgentPromptHint': 'מה הסוכן צריך לעשות?',
    'aiActions': 'פעולות AI',
    'createAiAction': 'פעולת AI חדשה',
    'createAutomation': 'אוטומציה חדשה',
    'scheduledAutomations': 'מתוזמנות',
    'automationName': 'שם',
    'automationPrompt': 'פרומпт',
    'applyMode': 'מצב החלה',
    'applyModeReview': 'סקירה לפני החלה',
    'applyModeDirect': 'החלה ישירה',
    'applyModeNotify': 'הודעה בלבד',
    'noAiActions': 'אין עדיין פעולות AI.',
    'scheduleCronHint': 'תזמון cron (למשל 0 8 * * *)',
    'reviewChanges': 'סקירת שינויים',
    'aiReviewOpenFile': 'פתח את הקובץ כדי לסקור שינויים',
    'agentModel': 'מודל',
    'agentDefaultModel': 'ברירת מחדל',
    'agentModelsRetry': 'טעינת המודלים נכשלה. נסו שוב',
    'consultApplyMode': 'אופן החלה',
    'consultApplyModeReview': 'סקירת שינויים (diff)',
    'consultApplyModeDirect': 'החלה ישירה',
    'consultApplyModeHint': 'לבדיקות — סקירה שומרת diff ממתין על הקובץ',
    'saveAsAction': 'שמור כפעולה…',
    'saveAction': 'שמור',
    'saveAndRunAction': 'שמור והרץ',
    'actionName': 'שם הפעולה',
    'actionNameHint': 'מוצג בריחוף ובתפריט הפעולות',
    'actionIcon': 'אייקון',
    'actionIconChoose': 'בחר אייקון',
    'actionPlace': 'איפה היא תשב',
    'actionPlaceMenu': 'בתפריט',
    'actionPlaceHint':
        'בסרגל יש מקום לסוכן ול־12 פעולות שמורות. הקיצורים הקיימים נשמרים; לנושא אפשר להוסיף עוד שתיים ב־⌘9 וב־⌘0.',
    'actionPlaceTopicHint':
        'מוצג בנושא הזה — אחד משני מקומות נוספים, רק כל עוד אתה כאן.',
    'actionTopicSlotsFull': 'לנושא הזה כבר יש שתי פעולות ייעודיות.',
    'actionReplacesBody': 'תופסת את מקומה של {name}.',
    'editActionTitle': 'עריכת {name}',
    'deleteActionBody': 'למחוק את "{name}"?',
    'saved': 'נשמר',
    'actionSaved': 'הפעולה נשמרה',
    'manageAiActions': 'פעולות AI…',
    'noAiActionsHint':
        'אין עדיין פעולות שמורות.\nשמור אחת מהסוכן כשפרומפט שווה לשמור.',
    'putOnBar': 'הוסף לסרגל',
    'takeOffBar': 'הסר מהסרגל',
    'aiBarFull': 'הסרגל מלא — הסר פעולה קודם.',
    'automationScopeKind': 'היקף',
    'scopeAll': 'כל הנושאים',
    'scopeOneTopic': 'נושא אחד',
    'scopeTopicType': 'סוג נושא',
    'pickTopic': 'בחר נושא',
    'automationSteps': 'שלבים',
    'builderSectionBasics': 'פרטים',
    'builderSectionWhen': 'מתי',
    'addStep': 'הוסף שלב',
    'addStepHint': 'הוסף לפחות שלב אחד — קובץ, איפוס משימות, או הרצת AI.',
    'stepAi': 'הרץ AI',
    'stepCreateFile': 'צור קובץ',
    'stepUnmarkTasks': 'בטל סימון משימות',
    'stepArchiveFiles': 'העבר קבצים לארכיון',
    'stepFillFile': 'הוסף לקובץ',
    'stepBringFile': 'הקרן לדף הבית',
    'bringFileNeedScope': 'אין קבצים בהיקף הזה להקרנה לדף הבית.',
    'archiveThisFile': 'הקובץ הזה',
    'pickTopicFile': 'בחרו קובץ',
    'editFillFileContent': 'עריכת הטקסט',
    'fillFileNeedScope': 'קבעו את ההיקף לנושא או לסוג קודם.',
    'stepAiSource': 'איזה פרומפט',
    'stepAiSaved': 'פעולה שמורה',
    'stepAiWrite': 'כתוב אחד',
    'pickAiAction': 'בחר פעולה',
    'noSavedActionsForStep': 'שמור פעולת AI קודם, ואז בחר אותה כאן.',
    'fileNamePattern': 'שם הקובץ',
    'fileNamePatternHint':
        '{date}, {weekday}, {month}, {year} זזים עם הלוח שנה.',
    'archiveAllInScope': 'הכול בהיקף',
    'archiveOlderThan': 'ישנים מ',
    'days': 'ימים',
    'unmarkAllInScope': 'כל משימה שסומנה בהיקף חוזרת לפעיל.',
    'noAutomationsHint':
        'אין עדיין אוטומציות.\nצרי אחת: היקף, זמן, והשלבים להרצה.',
    'sectionWindows': 'חלונות מדור',
    'automationList': 'איזה רשימה',
    'searchByName': 'חיפוש לפי שם',
    'searchByNameHint': 'שם',
    'noMatchingAutomations': 'אין שמות שמתאימים לחיפוש.',
    'noSectionWindowsHint': 'חלונות מדור נוצרים כשמוסיפים מדור לתצוגה.',
    'windowDuration': 'משך אחרי ההתחלה',
    'durationHours': 'שעות',
    'durationMinutes': 'דקות',
    'sectionCadence': 'סוג מדור',
    'sectionCadenceRoutine': 'שגרתי',
    'sectionCadenceOneTime': 'חד־פעמי',
    'requiresUserInput': 'דורש קלט מהמשתמש',
    'requiresUserInputYes': 'כן',
    'requiresUserInputNo': 'לא',
    'userInputPrompt': 'הנחיית קלט',
    'userInputPromptHint': 'מוצג מעל הטקסט שהמשתמש מקליד',
    'placeInSection': 'מקם משימות משלימות',
    'pickView': 'בחר תצוגה',
    'pickRoutineSection': 'בחר מדור שגרתי',
    'scheduleLockedToSection': 'השעון הזה עוקב אחרי חלון המדור. שנו אותו שם.',
    'sectionWindowOffHint':
        'חלון המדור כבוי, ולכן האוטומציה לא תירוץ לפי השעון.',
    'complimentaryInputTitle': '{name} משימת אוטומציה',
    'complimentaryReviewTitle': '{name} משימת סקירה',
    'inputAlreadyReceived': 'הקלט מהמשתמש כבר התקבל',
    'automationInputFailed': 'האוטומציה לא הסתיימה. אפשר לפתוח את המשימה ולנסות שוב.',
    'automationStatusUnavailable': 'לא ניתן לבדוק את מצב האוטומציה.',
    'automationInputUnconfirmed': 'לא התקבל אישור מהשרת. הקלט זמין בפתיחה חוזרת של המשימה.',
    'reviewInProcess': 'הסקירה בתהליך',
    'leftoverClearTitle': 'משימות שלא הסתיימו',
    'leftoverClearBody':
        'ב־{view} / {section} נשארו משימות פתוחות. בחרו מה לעשות. ״אבצע את זה״ משאיר את המקטע פתוח עד לסיום.',
    'leftoverClearApprove': 'אשר',
    'leftoverClearReport': 'דלג ודווח',
    'leftoverClearDismiss': 'בוצע',
    'leftoverClearContinue': 'אבצע את זה',
    'userInputTitle': 'קלט לאוטומציה',
    'userInputForTopic': 'קלט עבור {topic}',
    'userInputCharCount': '{count} / {max}',
    'userInputOverLimit': 'ההערה ארוכה מדי. קצרו אותה ל־{max} תווים.',
    'submitInput': 'שלח והרץ',
    'automationInputExitTitle': 'לצאת בלי לשלוח?',
    'automationInputExitMessage': 'הקלט שהזנת יאבד אם תצא מהחלון.',
    'automationInputExitConfirm': 'יציאה',
    'automationInputExitStay': 'המשך עריכה',
    'next': 'הבא',
    'back': 'חזרה',
    'sectionAttention': 'במדור הזה נשארו משימות פתוחות',
    'viewAttention': 'בחלון מדור נשארו משימות פתוחות',
    'editAutomationTitle': 'עריכת {name}',
    'deleteAutomationBody': 'למחוק את "{name}"?',
    'automationFailed': 'האוטומציה לא הסתיימה.',
    'moveStepUp': 'הזז למעלה',
    'moveStepDown': 'הזז למטה',
    'aiAgentApplied': 'השינויים הוחלו.',
    'undo': 'בטל',
    'compactUndoInFile': 'בקובץ {file}, בנושא {topic}',
    'compactUndoOneAdded': 'נוספה שורה אחת: {text}',
    'compactUndoOneEdited': 'נערכה שורה אחת: {text}',
    'compactUndoOneRemoved': 'הוסרה שורה אחת: {text}',
    'compactUndoManyChanges': 'בוצעו {count} שינויים',
    'compactUndoShow': 'הצג פרטים',
    'compactUndoHide': 'הסתר פרטים',
    'undoAgentEdit': 'בטל עריכת AI אחרונה',
    'aiAgentNoChanges': 'אין שינויים בקובץ.',
    'bringFile': 'הבא קובץ',
    'bringFileSearchHint': 'נושא שם קובץ',
    'bringFileEmpty': 'לא נמצאו קבצים תואמים מנושאים אחרים.',
    'bringFileFromTopic': 'לחץ להבאה',
    'bringFileFromTopicNamed': 'מ{topic}',
    'bringFileDismiss': 'הסר קובץ מובא',
    'bringFilePreviewLoading': 'טוען תצוגה מקדימה…',
    'bringFilePreviewEmpty': 'אין עדיין תוכן לתצוגה',
    'selectView': 'בחר תצוגה',
    'bySection': 'לפי מדור',
    'byTopic': 'לפי נושא',
    'addSection': 'הוסף מדור',
    'sections': 'מדורים',
    'reorderSections': 'סדר מדורים',
    'reorderTopics': 'סדר נושאים',
    'switchToTopics': 'הצג לפי נושא',
    'switchToSections': 'הצג לפי מדור',
    'deleteTaskTitle': 'למחוק משימה?',
    'deleteTaskFromViewBody':
        'המשימה תימחק גם מהרשימה המקורית שלה, לא רק מהתצוגה הזו.',
    'untitledTaskList': 'רשימה ללא שם',
    'addToHomeList': 'בחר רשימה…',
    'changeHomeList': 'בחר רשימה…',
    'createInHomeList': 'צור ברשימה…',
    'changeSection': 'בחר מדור…',
    'changeTopic': 'בחר נושא…',
    'sectionImportant': 'חשוב',
    'editSection': 'עריכת מדור',
    'openSectionAutomation': 'פתח אוטומציה',
    'sectionAutomationMissing': 'למדור הזה אין עדיין אוטומציה.',
    'deleteSection': 'מחק מדור',
    'deleteSectionTitle': 'למחוק את המדור?',
    'deleteSectionBody':
        'המשימות במדור זה יעברו אל ללא קטגוריה. המדור עצמו יוסר.',
    'sectionColor': 'צבע מדור',
    'clearSectionColor': 'נקה צבע',
    'noColor': 'ללא',
    'assignToTopic': 'שייך לנושא',
    'newSectionTitle': 'מדור חדש — {view}',
    'sectionName': 'שם מדור',
    'markSectionImportant': 'סמן מדור כחשוב',
    'unmarkSectionImportant': 'הסר סימון חשוב',
    'cancel': 'ביטול',
    'add': 'הוסף',
    'noTasksInView':
        'אין משימות ב-{view} עדיין.\nלחץ לחיצה ימנית על משימה ובחר הוסף ל…',
    'uncategorized': 'ללא קטגוריה',
    'noTopic': 'ללא נושא',
    'noTasks': 'אין משימות',
    'addTo': 'הוסף ל…',
    'addToViewLabel': 'הוסף ל{view}',
    'removeFromView': 'הסר מהתצוגה',
    'assignedToView': 'משויך',
    'flipByView': 'הצג לפי תצוגה',
    'flipBack': 'הצג בלוקים',
    'unassignedView': 'לא משויך',
    'copyAllTasks': 'העתק את כל המשימות',
    'editTopic': 'עריכת נושא',
    'name': 'שם',
    'nameEnglish': 'שם באנגלית',
    'nameHebrew': 'שם בעברית',
    'type': 'סוג',
    'topicType': 'סוג נושא',
    'topicTypes': 'סוגי נושאים',
    'newTopicType': 'סוג נושא חדש',
    'editTopicType': 'סוג נושא',
    'deleteTopicTypeTitle': 'למחוק את הסוג?',
    'deleteTopicTypeBody':
        'למחוק את "{name}"? נושאים שעדיין משתמשים בו צריכים סוג אחר קודם.',
    'typeInUse': 'הסוג עדיין בשימוש.',
    'noTopicTypes': 'אין עדיין סוגי נושאים.',
    'untyped': 'ללא',
    'template': 'תבנית',
    'editTemplate': 'עריכת תבנית',
    'templateForType': 'תבנית עבור {name}',
    'templateFiles': 'קבצים שמועתקים לנושאים חדשים',
    'noTemplateFiles': 'אין עדיין קבצים. פתחו את התבנית כדי להוסיף.',
    'typeAiActions': 'פעולות AI',
    'typeAutomations': 'אוטומציות',
    'addExistingAction': 'הוסיפו פעולה קיימת',
    'noTypeActions': 'אין עדיין פעולות לסוג הזה.',
    'noTypeAutomations': 'אין עדיין אוטומציות לסוג הזה.',
    'noGlobalActionsToAdd': 'כל הפעולות השמורות כבר משויכות לסוג.',
    'actionAppliesTo': 'מוצג ב',
    'actionAppliesEveryTopic': 'כל נושא',
    'actionAppliesThisTopic': 'הנושא הזה',
    'templateSlot': 'קובץ תבנית',
    'pickTemplateSlot': 'בחרו קובץ מהתבנית',
    'createFromSlot': 'מהתבנית',
    'createNamedFile': 'קובץ בשם',
    'archiveBySlot': 'קובץ תבנית',
    'archiveAllOrSlot': 'אילו קבצים',
    'emoji': 'אמוג\'י',
    'color': 'צבע',
    'filesToInclude': 'קבצים לכלול',
    'create': 'צור',
    'save': 'שמור',
    'deleteTopicTitle': 'למחוק נושא?',
    'deleteTopicBody': 'למחוק את "{name}" ואת הקבצים שלו?',
    'deleteViewTitle': 'למחוק תצוגה?',
    'deleteViewBody': 'למחוק את "{name}"? המשימות נשארות בקבצים.',
    'deleteFileTitle': 'למחוק קובץ?',
    'deleteFileBody': 'למחוק את "{name}"?',
    'taskSavePending': 'רשימת המשימות עדיין מתעדכנת. נסו שוב בעוד רגע.',
    'aiSyncConflict': 'יש לפתור את ההתנגשות לפני הפעלת פעולת הבינה המלאכותית',
    'editConflictTitle': 'גם אתם וגם הסוכן שיניתם את הקובץ',
    'editConflictBody': 'בחרו איזו גרסה לשמור. הגרסה השנייה תימחק.',
    'editConflictUseAgent': 'גרסת הסוכן',
    'editConflictKeepYours': 'הגרסה שלכם',
    'fileMenu': 'פעולות על הקובץ',
    'archiveTopic': 'העבר נושא לארכיון',
    'archiveTopicBody': 'להעביר את ״{name}״ וכל הקבצים שלו לארכיון ולהסיר אותו מהתפריט הראשי?',
    'restoreTopic': 'שחזר נושא',
    'restoreTopicBody': 'להחזיר את ״{name}״ לתפריט הראשי? הקבצים יישארו בארכיון.',
    'archiveFile': 'העבר לארכיון',
    'archiveFileTitle': 'להעביר לארכיון?',
    'archiveFileBody':
        'להעביר את "{name}" לארכיון? אפשר לצפות בו מאוחר יותר מהתפריט בצד.',
    'unarchiveFile': 'שחזר מהארכיון',
    'unarchiveFileTitle': 'לשחזר מהארכיון?',
    'unarchiveFileBody': 'להחזיר את "{name}" לנושא? הוא יופיע ראשון בעמוד.',
    'allFilesExist': 'כל הקבצים הזמינים כבר קיימים לנושא זה.',
    'ok': 'אישור',
    'addBlock': 'הוסף בלוק',
    'addPart': 'הוסף חלק',
    'addNewPart': 'חלק חדש…',
    'addExistingPart': 'חלק קיים…',
    'partName': 'שם החלק',
    'partNameHint': 'לדוגמה: זרימת הרשמה',
    'editPart': 'שנה שם חלק',
    'deletePart': 'מחק חלק',
    'deletePartBody':
        'למחוק את "{name}"? החלק יוסר מהרשימה. כותרות שכבר הוצבו בקבצים יישארו.',
    'partAlreadyInFile': 'כבר בקובץ זה',
    'noPartsAvailable': 'אין חלקים נוספים להוספה',
    'addText': 'הוסף טקסט',
    'addHeader': 'הוסף כותרת',
    'addSummary': 'הוסף תקציר',
    'addChecklist': 'הוסף רשימת סימון',
    'addInnerList': 'הוסף רשימה',
    'checklistSaveFailed': 'לא ניתן לשמור את הסימון. נסו שוב.',
    'addTask': 'הוסף משימה',
    'addImage': 'הוסף תמונה',
    'addTable': 'הוסף טבלה',
    'addList': 'הוסף נקודות',
    'addDetails': 'הוסף פרטים',
    'addGraph': 'הוסף גרף',
    'addTaskList': 'הוסף רשימת משימות',
    'addRow': 'הוסף שורה',
    'addColumn': 'הוסף עמודה',
    'addRowAbove': 'הוסף שורה מעל',
    'addRowBelow': 'הוסף שורה מתחת',
    'addRowAfter': 'הוסף שורה אחרי',
    'addColumnBefore': 'הוסף עמודה לפני',
    'addColumnAfter': 'הוסף עמודה אחרי',
    'deleteBlock': 'מחק בלוק',
    'detailsUntitled': 'פרטים ללא כותרת',
    'detailsInsertAtCursor': 'הוסף במיקום הסמן',
    'detailsCopyText': 'העתק טקסט פרטים',
    'attachDetails': 'צרף פרטים…',
    'attachDetailsTitle': 'צרף פרטים',
    'attachDetailsPrompt': 'קשר פרטים ל“{task}”',
    'attachDetailsConfirm': 'צרף',
    'detachDetails': 'נתק פרטים',
    'noDetailsInTopic': 'אין עדיין בלוקי פרטים בנושא זה.',
    'bulletList': 'רשימת נקודות',
    'numberedList': 'רשימה ממוספרת',
    'list': 'רשימה',
    'table': 'טבלה',
    'switchToNumbers': 'החלף למספרים',
    'switchToPoints': 'החלף לנקודות',
    'cut': 'גזור',
    'copy': 'העתק',
    'copyObject': 'העתק אובייקט',
    'objectPasteFailed':
        'לא ניתן להדביק את האובייקט. יש לבדוק את החיבור ושהמקור עדיין קיים, ולנסות שוב.',
    'paste': 'הדבק',
    'more': 'עוד',
    'info': 'מידע',
    'bold': 'מודגש',
    'italic': 'נטוי',
    'underline': 'קו תחתון',
    'strikethrough': 'קו חוצה',
    'makeLink': 'הפוך לקישור',
    'makeList': 'הפוך לרשימה',
    'moveObject': 'הזז אובייקט',
    'look': 'מראה',
    'design': 'עיצוב',
    'lookCard': 'כרטיס',
    'lookPlain': 'פשוט',
    'lookRuled': 'קו',
    'lookGrid': 'רשת',
    'lookOpen': 'פתוח',
    'lookLined': 'שורות',
    'lookNone': 'ללא',
    'lookFrame': 'מסגרת',
    'lookGlass': 'זכוכית',
    'lookOutline': 'קווים',
    'lookFill': 'מילוי',
    'lookGreyscale': 'גווני אפור',
    'lookFrameGreyscale': 'מסגרת + אפור',
    'mergeWithNext': 'מזג עם הבא',
    'textSizeUp': 'טקסט גדול יותר',
    'textSizeDown': 'טקסט קטן יותר',
    'graphBar': 'גרף עמודות',
    'graphLine': 'גרף קו',
    'graphPie': 'גרף עוגה',
    'graphType': 'גרף',
    'graphRemoveVariable': 'הסר משתנה',
    'graphChangeColors': 'שנה צבעים',
    'paletteTeal': 'טורקיז',
    'paletteWarm': 'חם',
    'paletteCool': 'קר',
    'paletteBright': 'בהיר',
    'paletteMuted': 'עמום',
    'paletteForest': 'יער',
    'paletteSunset': 'שקיעה',
    'graphVariable': 'משתנה',
    'editGraph': 'ערוך נתוני גרף',
    'replaceImage': 'החלף תמונה',
    'resetImageWidth': 'אפס רוחב תמונה',
    'imageMakeSmaller': 'הקטן',
    'imageMakeLarger': 'הגדל',
    'imageSizeTiny': 'זעיר',
    'imageSizeQuarter': 'רבע',
    'imageSizeHalf': 'חצי',
    'imageSizeFull': 'מלא',
    'addPoint': 'הוסף נקודה',
    'deleteFile': 'מחק קובץ',
    'tasksActive': 'פעיל',
    'tasksDone': 'בוצע',
    'reorderTasks': 'סדר משימות',
    'objectEnter': 'כניסה לאובייקט',
    'objectLeave': 'יציאה מהאובייקט',
    'objectArrowUp': 'למעלה',
    'objectArrowDown': 'למטה',
    'objectArrowLeft': 'שמאלה',
    'objectArrowRight': 'ימינה',
    'reorderRows': 'סדר שורות…',
    'reorderColumns': 'סדר עמודות…',
    'doneReorder': 'סיום',
    'markAllDone': 'סמן הכל כבוצע',
    'markAllActive': 'סמן הכל כפעיל',
    'reorderFailed': 'לא ניתן לשנות סדר',
    'dropHere': 'שחרר כאן',
    'emptySlot': 'מקום ריק',
    'writeHere': '...',
    'addItem': 'הוסף פריט',
    'unsupportedBlock': 'בלוק לא נתמך: {type}',
    'noImage': 'אין תמונה',
    'boardAddImage': 'הוסף תמונה',
    'boardEmptyHint': 'הוסף תמונות וגרור אותן לכל מקום על הלוח',
    'boardDeleteImage': 'הסר',
    'boardCrop': 'חתוך תמונה',
    'boardAiPromptTitle': 'תאר את התמונה',
    'boardAiPromptHint': 'כתוב מה תרצה שה-AI ייצור…',
    'boardCopyImage': 'העתק תמונה',
    'boardPasteImage': 'הדבק תמונה',
    'boardBackground': 'רקע',
    'boardBackgroundCustom': 'צבע מותאם…',
    'boardBgWhite': 'לבן',
    'boardBgLightGray': 'אפור בהיר',
    'boardBgSky': 'תכלת',
    'boardBgCream': 'קרם',
    'measurement': 'מדידה',
    'tableRows': 'טבלה: {count} שורות',
    'graphPlaceholder': 'הזן ערכים למטה',
    'graphDuplicateDay': 'מותר ציון אחד בלבד ליום',
    'unknownBlock': 'בלוק לא ידוע: {type}',
    'searchEmoji': 'חפש אמוג\'י',
    'insertEmoji': 'הוסף אמוג\'י…',
    'chooseEmoji': 'בחר אמוג\'י',
    'chooseColor': 'בחר צבע',
    'emojiPickerKeyboardHint':
        'Tab: אמוג\'ים ↔ קטגוריות · חצים לשינוי · Enter לבחירה',
    'colorPickerKeyboardHint':
        'Tab: דוגמאות · ספקטרום · Hex · חצים לשינוי · Enter לבחירה',
    'moreColors': 'עוד צבעים',
    'clearColor': 'נקה צבע',
    'choose': 'בחר',
    'language': 'שפה',
    'writingDirection': 'כיוון כתיבה',
    'directionRtl': 'מימין לשמאל',
    'directionLtr': 'משמאל לימין',
    'directionDefault': 'כיוון ברירת מחדל',
    'directionFirstStrong': 'לפי האות הראשונה',
    'directionAppLanguage': 'לפי שפת האפליקציה',
    'documentTextSize': 'גודל טקסט',
    'documentTextSizeSmall': 'קטן',
    'documentTextSizeMedium': 'בינוני',
    'documentTextSizeLarge': 'גדול',
    'preferences': 'העדפות',
    'profiles': 'פרופילים',
    'switchProfile': 'החלפת פרופיל',
    'personalProfile': 'אישי',
    'demoProfile': 'הדגמה',
    'profileName': 'שם הפרופיל החדש',
    'createBlankProfile': 'יצירת פרופיל ריק',
    'profilesHint': 'יומנים נפרדים לשימוש אישי ולהדגמה. ללא התחברות או סיסמה.',
    'manageTopicTypes': 'ניהול סוגים…',
    'reorderSidebar': 'סדר סרגל הצד',
    'reorderSidebarHint': 'ידיות גרירה בנושאים ובתצוגות עד שמכבים את זה.',
    'startReorderSidebar': 'סדר מחדש',
    'doneReorderSidebar': 'סיום סידור',
    'reorderTypes': 'סדר מחדש',
    'topicTypeConfigHint': 'הגדרות הסוג מנוהלות מכאן.',
    'shortcuts': 'קיצורי מקלדת',
    'shortcutHint':
        'קיצורי טקסט דורשים סמן. השאר פועלים בכל מקום, חוץ מבתוך דו-שיח.',
    'shortcutPressKeys': 'הקש קיצור…',
    'shortcutConflict': 'כבר בשימוש עבור {action}',
    'shortcutChange': 'שנה',
    'shortcutReset': 'איפוס',
    'shortcutResetAll': 'איפוס לברירת מחדל',
    'shortcutManage': 'ניהול קיצורי מקלדת…',
    'shortcutGoHome': 'חזרה לבית',
    'shortcutInsertEmoji': 'הוסף אמוג\'י',
    'shortcutBringFile': 'הבא קובץ',
    'shortcutOpenArrange': 'סידור קבצים',
    'shortcutOpenFileLayout': 'פריסת קבצים',
    'shortcutToggleGridFileLayout': 'החלפת פריסת רשת',
    'shortcutCycleMainFiles': 'מעבר בין הקבצים',
    'shortcutCycleMainFilesBack': 'מעבר בין הקבצים אחורה',
    'shortcutAddFile': 'הוסף קובץ',
    'shortcutAddTopic': 'נושא חדש',
    'shortcutAddView': 'תצוגה חדשה',
    'shortcutAssignTaskView': 'בחר תצוגה ומדור',
    'shortcutToggleLayoutMode': 'החלפת תצוגת משימות / מדורים',
    'shortcutToggleLanguage': 'החלפת שפה',
    'shortcutAddConnection': 'רשימה',
    'shortcutReorderMode': 'מצב סידור',
    'shortcutMoveObject': 'הזז אובייקט',
    'shortcutCategoryNavigation': 'ניווט',
    'shortcutCategoryAi': 'כלי AI',
    'shortcutCategoryText': 'עיצוב טקסט',
    'shortcutCategoryObjects': 'הוספת אובייקט',
    'shortcutCategoryBlocks': 'הוספת אובייקט',
    'english': 'English',
    'hebrew': 'עברית',
    'ai': 'AI',
    'aiConsult': 'ייעוץ',
    'aiActionSlot1': 'פעולת AI 1',
    'aiActionSlot2': 'פעולת AI 2',
    'aiActionSlot3': 'פעולת AI 3',
    'aiActionSlot4': 'פעולת AI 4',
    'aiActionSlot5': 'פעולת AI 5',
    'aiActionSlot6': 'פעולת AI 6',
    'aiActionSlot7': 'פעולת AI 7',
    'aiActionSlot9': 'פעולת AI לנושא 1',
    'aiActionSlot10': 'פעולת AI לנושא 2',
    'aiSuggestEmojiNeedSelection': 'בחר טקסט כדי להציע אמוג\'י.',
    'aiSuggestEmojiFailed': 'לא ניתן להציע אמוג\'י.',
    'aiReview': 'סקירה',
    'aiNoContext': 'בחר טקסט או מקם את הסמן בשורה, משימה או פריט רשימה.',
    'markedTextTruncated':
        'רק {max} התווים הראשונים של הטקסט המסומן נשלחו לסוכן.',
    'aiRunning': 'מריץ…',
    'aiCanceling': 'מבטל את הפעולה…',
    'aiDone': 'בוצע',
    'archive': 'ארכיון',
    'reportsTopic': 'דיווחים',
    'archiveTopicHeadline': '{name} - ארכיון',
    'automations': 'אוטומציות',
    'dailyRotation': 'החלפת מסמך יומי',
    'updateAllProcesses': 'עדכון כל התהליכים',
    'enabled': 'פעיל',
    'disabled': 'כבוי',
    'schedule': 'תזמון',
    'frequency': 'תדירות',
    'mainAutomations': 'אוטומציות ראשיות',
    'noAutomations': 'אין עדיין אוטומציות ראשיות.',
    'editTime': 'ערוך זמן',
    'runNow': 'הרץ עכשיו',
    'automationRan': 'האוטומציה הופעלה.',
    'automationUncheckToRun': 'בטל סימון של משימה זו כדי להפעיל את האוטומציה.',
    'automationNotTriggerTask': 'זו לא משימת ההפעלה של האוטומציה.',
    'automationCompleted': 'האוטומציה הסתיימה.',
    'automationRunning': 'רצה…',
    'automationRunFailed': 'האוטומציה נכשלה.',
    'summaryTasksReadOnly': 'משימות בסיכום אינן ניתנות לעריכה, רק לסימון.',
    'onceADay': 'פעם ביום',
    'onceAWeek': 'פעם בשבוע',
    'fewTimesAWeek': 'כמה פעמים בשבוע',
    'onceAMonth': 'פעם בחודש',
    'fewTimesAMonth': 'כמה פעמים בחודש',
    'onceInMonths': 'פעם בכמה חודשים',
    'scheduleDay': 'יום',
    'scheduleWeek': 'שבוע',
    'scheduleMonth': 'חודש',
    'onceInMonthsCount': 'כל כמה חודשים',
    'lockMonthInterval': 'כל חודש',
    'unlockMonthInterval': 'כל כמה חודשים',
    'time': 'שעה',
    'chooseDay': 'בחר יום',
    'chooseDays': 'בחר ימים',
    'weeklyScheduleCaption': 'כל {day}',
    'weeklyMultiCaption': 'כל {days}',
    'monthlyScheduleCaption': 'יום {day} ה{placement} בכל חודש',
    'monthlyMultiCaption': '{slots} בכל חודש',
    'everyNMonthsCaption': 'כל {n} חודשים, יום {day} ה{placement}',
    'everyNMonthsMultiCaption': 'כל {n} חודשים, {slots}',
    'monthlySlotLabel': 'יום {day} ה{placement}',
    'listComma': ', ',
    'listAnd': '{rest} ו{last}',
    'narrowSun': 'א',
    'narrowMon': 'ב',
    'narrowTue': 'ג',
    'narrowWed': 'ד',
    'narrowThu': 'ה',
    'narrowFri': 'ו',
    'narrowSat': 'ש',
    'monthJan': 'ינואר',
    'monthFeb': 'פברואר',
    'monthMar': 'מרץ',
    'monthApr': 'אפריל',
    'monthMay': 'מאי',
    'monthJun': 'יוני',
    'monthJul': 'יולי',
    'monthAug': 'אוגוסט',
    'monthSep': 'ספטמבר',
    'monthOct': 'אוקטובר',
    'monthNov': 'נובמבר',
    'monthDec': 'דצמבר',
    'dayOfWeek': 'יום בשבוע',
    'placementInMonth': 'מיקום בחודש',
    'first': 'ראשון',
    'second': 'שני',
    'third': 'שלישי',
    'last': 'אחרון',
    'monday': 'שני',
    'tuesday': 'שלישי',
    'wednesday': 'רביעי',
    'thursday': 'חמישי',
    'friday': 'שישי',
    'saturday': 'שבת',
    'sunday': 'ראשון',
    'automationTimeHelp': 'HH:MM',
    'triggerByTime': 'לפי זמן',
    'triggerByChanges': 'לפי שינויים',
    'triggerByTask': 'לפי משימה',
    'automationScope': 'היקף: {scope}',
    'allTopics': 'כל הנושאים',
    'automationTrigger': 'הפעלה',
    'automationTriggerView': 'תצוגה',
    'automationTriggerSection': 'מדור',
    'automationTriggerSectionHelp': 'צור מדור בתצוגה זו אם אין.',
    'automationTaskPlacement': 'מיקום המשימה',
    'automationResetTargetView': 'תצוגה לאיפוס',
    'automationResetGroupedHelp':
        'נהל תזמוני איפוס לכל תצוגת משימות בתוך האוטומציה הזו.',
    'automationResetQuarterly': 'רבעוני',
    'automationResetQuarterlyInterval': 'קפיצה רבעונית',
    'automationResetEvery3Months': 'כל 3 חודשים',
    'automationResetEvery4Months': 'כל 4 חודשים',
    'automationResetSyncMonthly': 'סנכרן עם התזמון החודשי',
    'automationResetSyncedMonthlyTime':
        'משתמש במיקום, ביום ובשעה של התזמון החודשי.',
    'taskResetScheduleSummary': '{count} תזמוני תצוגות מוגדרים',
    'createSection': 'צור מדור',
    'aiProposals': 'הצעות AI',
    'approve': 'אשר',
    'reject': 'דחה',
    'pendingSuggestions': 'הצעות ממתינות',
    'processUpdateReview': 'סקירת עדכון תהליך',
    'projectUpdateReview': 'סקירת עדכון פרויקט',
    'reviewPlan': 'תכנית',
    'reviewExecution': 'ביצוע',
    'reviewTasks': 'משימות',
    'reviewPart': 'חלק',
    'reviewNewPart': 'חלק חדש',
    'reviewProjectUpdate': 'סקירת עדכון פרויקט',
    'planReviewComplete': 'סקירת התכנית הושלמה',
    'continueToTasks': 'המשך למשימות',
    'applySuggestion': 'החל',
    'finishReview': 'סיים רענון',
    'finishUpdate': 'סיים עדכון',
    'approveAll': 'אשר הכל',
    'suggestedNewPoint': 'נקודה חדשה',
    'replaceWith': 'החלף ב',
    'reviewContextNote':
        'שורות שלא השתנו מוצגות להקשר. סקור רק את השינויים המוצעים.',
    'reviewPaneCurrent': 'נוכחי',
    'reviewPaneSuggested': 'מוצע',
    'reviewAccept': 'אשר',
    'reviewReject': 'דחה',
    'reviewFinish': 'סיום',
    'reviewDocumentAdded': 'נוסף',
    'reviewDocumentArchived': 'הועבר לארכיון',
    'reviewDocumentMoved': 'הועבר',
    'reviewDiscard': 'בטל',
    'reviewSaving': 'שומר…',
    'reviewNoChanges': 'אין מה לסקור.',
    'reviewTopicNoChanges': 'אין שינויים ממתינים בנושא הזה.',
    'reviewFilesPending': 'קבצים לסקירה',
    'reviewDecidedCount': 'הוכרעו {decided} מתוך {total}',
    'previousProcess': 'תהליך קודם',
    'nextProcess': 'תהליך הבא',
    'previousProject': 'פרויקט קודם',
    'nextProject': 'פרויקט הבא',
    'processUpdateProgress': 'תהליך {current} מתוך {total}',
    'projectUpdateProgress': 'פרויקט {current} מתוך {total}',
    'processRefreshSkipped': 'עדכון תהליך אוטומטי דולג',
    'projectUpdateSkipped': 'עדכון פרויקט אוטומטי דולג',
    'logForProject': 'יומן לפרויקט…',
    'attachToProject': 'שייך לפרויקט…',
    'noProjectsAvailable': 'אין פרויקטים זמינים.',
    'docRowsAdded': 'נוספו {count} שורות תיעוד',
    'processDocumentationInputLabel': 'קלט יומי',
    'processDocumentationInputHint': 'מה קרה בתהליך הזה היום?',
    'processDocumentationGradeLabel': 'ציון התקדמות (1–10)',
    'processDocumentationInputRequired':
        'יש להזין קלט יומי ולבחור ציון לפני השמירה.',
    'processDocumentationMissingDoc':
        'לתהליך זה אין קובץ תיעוד. דלג כדי להמשיך.',
    'processDocumentationDuplicateGrade':
        'כבר קיים ציון לתאריך הזה. עדכן אותו בגרף.',
    'skip': 'דלג',
    'dismiss': 'סגור',
    'unchanged': 'ללא שינוי',
    'suggestedChange': 'שינוי מוצע',
    'automationAbandonTitle': 'לבטל את השינויים שהוצעו?',
    'automationAbandonBody':
        'סימון המשימה כבוצעה יבטל את כל העדכונים הממתינים מהרצת האוטומציה.',
    'automationAbandonConfirm': 'בטל שינויים',
    'archiveSearchHint': 'חיפוש קבצים בארכיון…',
    'archiveNoFiles': 'אין קבצים בארכיון בנושא זה.',
    'archiveNoSearchResults': 'לא נמצאו קבצים בארכיון התואמים לחיפוש.',
    'archiveSelectFile': 'בחר קובץ לתצוגה מקדימה',
    'archiveDeleteSelect': 'בחר קבצים בארכיון למחיקה',
    'archiveDeleteConfirm': 'מחק קבצים שנבחרו',
    'archiveDeleteTitle': 'למחוק קבצים מהארכיון?',
    'archiveDeleteBody': 'למחוק {count} קבצים מהארכיון לצמיתות?',
    'archiveDeleteDone': 'ביטול בחירה',
    'taskResetAckTitle': 'משימות {view} אופסו',
    'taskResetAckBody':
        '{reset} משימות שהושלמו סומנו שוב כפעילות. {missed} משימות כבר היו פעילות ונרשמו כמשימות שפוספסו.',
    'taskResetMissedTitle': 'משימות שפוספסו',
    'taskResetReportArchived': 'דוח מפורט נשמר בארכיון.',
  };

  static const _viewsEn = {
    'daily': 'Daily',
    'weekly': 'Weekly',
    'monthly': 'Monthly',
    'quarterly': 'Quarterly',
    'arrangements': 'Arrangements',
    'missions': 'Missions',
    'automations': 'Automations',
  };

  static const _viewsHe = {
    'daily': 'יומי',
    'weekly': 'שבועי',
    'monthly': 'חודשי',
    'quarterly': 'רבעוני',
    'arrangements': 'סידורים',
    'missions': 'משימות',
    'automations': 'אוטומציות',
  };

  static const _topicTypesEn = {
    'project': 'Project',
    'process': 'Process',
    'area': 'Area',
    'others': 'Others',
  };

  static const _topicTypesHe = {
    'project': 'פרויקט',
    'process': 'תהליך',
    'area': 'תחום',
    'others': 'שונות',
  };

  static const _automationNamesEn = {
    'daily_rotation': 'Daily rotation',
    'process_refresh': 'Update all processes',
    'process_recap_update': 'Update process recap',
    'project_summary_update': 'Update project summary',
    'project_update': 'Project update from log',
    'view_task_reset': 'Reset view tasks',
    'process_documentation_input': 'Process documentation input',
  };

  static const _automationNamesHe = {
    'daily_rotation': 'החלפת מסמך יומי',
    'process_refresh': 'עדכון כל התהליכים',
    'process_recap_update': 'עדכון סיכום תהליך',
    'project_summary_update': 'עדכון סיכום פרויקט',
    'project_update': 'עדכון פרויקט מיומן',
    'view_task_reset': 'איפוס משימות בתצוגה',
    'process_documentation_input': 'קלט תיעוד תהליכים',
  };

  static const _automationDescriptionsEn = {
    'daily_rotation':
        'Archive the current main Daily file and create a fresh one.',
    'process_refresh':
        'For each process topic, run a smart update on plan, doc, and tasks files.',
    'process_recap_update':
        'When plan, documentation, or tasks change, regenerate the process '
        'recap with an AI summary and recent update notes.',
    'project_summary_update':
        'When project plan, execution, documentation, or tasks change, regenerate the project summary from its current structure.',
    'project_update':
        'When a log file is moved into a project, propose per-part updates to plan, execution, and tasks from the log content.',
    'view_task_reset':
        'Manage daily, weekly, monthly, and quarterly schedules that uncheck completed tasks and record active tasks as missed.',
    'process_documentation_input':
        'For each process topic, collect daily documentation text and a progress grade on schedule or via a trigger task, then write them into the doc table and graph.',
  };

  static const _automationDescriptionsHe = {
    'daily_rotation': 'ארכב את קובץ היומי הראשי הנוכחי וצור אחד חדש.',
    'process_refresh':
        'עבור כל תהליך, הרץ עדכון חכם על קבצי התוכנית, התיעוד והמשימות.',
    'process_recap_update':
        'כשהתוכנית, התיעוד או המשימות משתנים, צור מחדש את סיכום התהליך '
        'עם סיכום AI והערות עדכון אחרונות.',
    'project_summary_update':
        'כשהתוכנית, הביצוע, התיעוד או המשימות של פרויקט משתנים, צור מחדש את סיכום הפרויקט לפי המבנה הנוכחי.',
    'project_update':
        'כשקובץ יומן מועבר לפרויקט, הצע עדכונים לכל חלק בתוכנית, ביצוע ומשימות לפי תוכן היומן.',
    'view_task_reset':
        'נהל תזמונים יומיים, שבועיים, חודשיים ורבעוניים שמבטלים סימון משימות שהושלמו ורושמים משימות פעילות כמשימות שפוספסו.',
    'process_documentation_input':
        'עבור כל תהליך, אסוף קלט תיעוד יומי וציון התקדמות לפי תזמון או משימת טריגר, וכתוב אותם לטבלת התיעוד ולגרף.',
  };

  static const _fileNamesEn = {
    'Daily': 'Daily',
    'Text': 'Text',
    'Overview': 'Recap',
    'Recap': 'Recap',
    'Summary': 'Summary',
    'Plan': 'Plan',
    'Tasks': 'Tasks',
    'Documentation': 'Documentation',
    'Board': 'Board',
    'Execution': 'Execution',
    'Log': 'Log',
    'Data': 'Data',
    'Protocol': 'Protocol',
  };

  static const _fileNamesHe = {
    'Daily': 'יומי',
    'Text': 'טקסט',
    'Overview': 'סיכום',
    'Recap': 'סיכום',
    'Summary': 'סיכום',
    'Plan': 'תכנית',
    'Tasks': 'משימות',
    'Documentation': 'תיעוד',
    'Board': 'לוח',
    'Execution': 'ביצוע',
    'Log': 'יומן',
    'Data': 'נתונים',
    'Protocol': 'פרוטוקול',
  };

  static const _fileTypesEn = {
    'main': 'Daily',
    'text': 'text',
    'overview': 'recap',
    'plan': 'plan',
    'tasks': 'tasks',
    'doc': 'doc',
    'board': 'board',
    'execution': 'execution',
    'log': 'log',
    'data': 'data',
    'protocol': 'protocol',
  };

  static const _fileTypesHe = {
    'main': 'יומי',
    'text': 'טקסט',
    'overview': 'סיכום',
    'plan': 'תכנית',
    'tasks': 'משימות',
    'doc': 'תיעוד',
    'board': 'לוח',
    'execution': 'ביצוע',
    'log': 'יומן',
    'data': 'נתונים',
    'protocol': 'פרוטוקול',
  };

  static const _layoutsEn = {
    'single': 'One file',
    'split': 'Two files',
    'hero': 'Three files',
    'hero_left': 'Three files',
    'hero_right': 'Three files',
    'grid': 'Grid',
    'row': 'Grid',
  };

  static const _layoutsHe = {
    'single': 'קובץ אחד',
    'split': 'שני קבצים',
    'hero': 'שלושה קבצים',
    'hero_left': 'שלושה קבצים',
    'hero_right': 'שלושה קבצים',
    'grid': 'רשת',
    'row': 'רשת',
  };
}
