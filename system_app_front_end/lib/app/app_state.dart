import 'layout/topic_presentation.dart';
import '../features/information_boards/board_store.dart';
import '../features/tasks/tasks/task_zones.dart';
import '../features/tasks/tasks/task_save_queue.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../features/documents/data/app_file.dart';
import 'launch_snapshot_store.dart';
import '../features/documents/editor/document_editor_controller.dart';
import '../features/documents/editor/document_sync.dart';
import '../features/documents/editor/edit_conflict.dart';
import '../features/documents/model/document_codec.dart';
import '../features/documents/model/document_model.dart';
import '../features/documents/editor/document_text_size.dart';
import '../infrastructure/localization/app_language.dart';
import '../features/documents/rich_text/rtl/text_direction_policy.dart';
import '../features/documents/editor/editor_key_handoff.dart';
import '../features/documents/editor/editor_save_registry.dart';
import '../infrastructure/localization/app_strings.dart';
import '../features/automations/input/automation_input_service.dart';
import '../features/automations/automation.dart';
import '../infrastructure/notifications/push_registration.dart';
import '../features/automations/section_attention_notices.dart';
import '../infrastructure/notifications/section_attention_notifications.dart';
import '../features/system_guide/guide_store.dart';
import '../features/tasks/data/app_view.dart';
import '../features/archive/archive_service.dart';
import '../features/archive/archive_index.dart';
import '../features/documents/model/block.dart';
import '../features/embedded_items/data/inner_tasks.dart';
import '../features/embedded_items/data/object_embed.dart';
import '../features/documents/rich_text/text_formatting.dart';
import '../features/topics/tags/tag.dart';
import '../features/tasks/data/task.dart';
import '../features/topics/data/topic.dart';
import '../features/topics/data/topic_type.dart';
import '../features/automations/automation_service.dart';
import '../features/ai_actions/agent_service.dart';
import '../features/ai_actions/ai_action.dart';
import '../features/ai_actions/ai_action_bar.dart';
import '../features/ai_actions/ai_action_service.dart';
import '../features/ai_actions/agent_time_hints.dart';
import '../features/change_review/pending_review_service.dart';
import '../infrastructure/http/api_service.dart';
import '../infrastructure/http/versioned_write_queue.dart';
import 'bootstrap_service.dart';
import '../infrastructure/media/image_service.dart';
import '../infrastructure/platform/hardware_keyboard_guard.dart';
import '../features/documents/data/file_service.dart';
import '../infrastructure/ui/app_typography.dart';
import '../features/embedded_items/data/object_service.dart';
import '../features/embedded_items/tags/object_tag_filter.dart';
import '../features/topics/tags/tag_service.dart';
import '../features/tasks/data/task_service.dart';
import '../features/topics/data/topic_service.dart';
import '../features/topics/data/topic_type_service.dart';
import '../features/tasks/data/view_layout.dart';
import '../features/tasks/data/view_service.dart';
import '../features/home_workspace/bring_file_catalog.dart';
import '../features/home_workspace/brought_file_store.dart';
import '../features/home_workspace/home_visit_service.dart';
import '../features/home_workspace/home_visit_merge.dart';
import 'layout/file_layouts.dart';
import 'layout/grid_layout_toggle.dart';
import 'layout/topic_file_slots.dart';
import 'shortcuts/shortcut_binding.dart';
import 'shortcuts/shortcut_bindings_store.dart';
import '../infrastructure/platform/app_form_factor.dart';
import '../features/topics/topic/topic_appearance.dart';
import '../infrastructure/ui/app_colors.dart';

part 'task_view_store.dart';

class TopicDetail {
  const TopicDetail({required this.topic, required this.files});

  final Topic topic;
  final List<AppFile> files;
}

class _TypeTemplateEdit {
  _TypeTemplateEdit({required this.topicId, required this.files});

  final int topicId;
  final Map<int, Map<String, dynamic>> files;
}

enum ViewDisplayMode { bySection, byTopic, flat }

class AppState extends ChangeNotifier with WidgetsBindingObserver {
  AppState({ApiService? api, DateTime Function()? clock})
      : _api = api ?? ApiService(), _clock = clock ?? DateTime.now {
    _bootstrap = BootstrapService(_api);
    boards = BoardStore(_api, onInformation: _receiveWindow);
    _topics = TopicService(_api);
    _topicTypes = TopicTypeService(_api);
    _files = FileService(_api);
    _archive = ArchiveService(_api);
    _homeVisits = HomeVisitService(_api);
    _objects = ObjectService(_api);
    _views = ViewService(_api);
    _tasks = TaskService(_api);
    _tags = TagService(_api);
    _agent = AgentService(_api);
    _pendingReviews = PendingReviewService(_api);
    _automations = AutomationService(_api);
    automationInput = AutomationInputService(_api);
    _aiActions = AiActionService(_api);
    _images = ImageService(_api);
    _pushRegistration = PushRegistration(_api);
    WidgetsBinding.instance.addObserver(this);
  }

  final ApiService _api;
  late final BoardStore boards;
  final presentation = TopicPresentationController();

  bool get canBrowse {
    final detail = selectedDetail;
    if (detail == null || isPhoneLayout || isViewMode || isArchiveMode ||
        isDiagramMode || topicDetailStale) {
      return false;
    }
    final files = orderedFilesFor(detail.topic, detail.files);
    final layout = effectiveLayoutId(layoutFor(detail.topic), files.length);
    if (presentation.browsing && files.isNotEmpty) return true;
    return shownFileCount(layout, files.length) < files.length ||
        (detail.topic.isMain && layout != FileLayouts.grid &&
          files.any((f) => isBroughtFile(f.id)));
  }

  late final taskViews = TaskViewStore(this);

  Future<void> openInTray(TopicMode mode, int id) async {
    if (selectedDetail?.topic.isMain != true || isViewMode || isDiagramMode || isArchiveMode) await goHome();
    if (selectedDetail?.topic.isMain != true || isViewMode || isDiagramMode || isArchiveMode) return;
    if (presentation.mode == mode && presentation.sourceId == id) return;
    await toggleTopicMode(mode, source: id);
  }

  Future<void> toggleTopicMode(TopicMode mode, {int? source}) async {
    final topic = selectedDetail?.topic;
    if (topic == null || (mode == TopicMode.browse && !canBrowse) ||
        (mode == TopicMode.windows && topic.isMain) ||
        (!topic.isMain && [TopicMode.bring,TopicMode.board,TopicMode.taskView,TopicMode.tasksNow].contains(mode))) {
      return;
    }
    await presentation.toggle(
      topic.id,
      mode,
      source: source,
      flush: _flushEditors,
      current: () => !_retired && selectedDetail?.topic.id == topic.id &&
          !isViewMode && !isArchiveMode && !isDiagramMode,
    );
    if (presentation.mode != mode || presentation.sourceId != source) return;
    if (mode == TopicMode.board) boards.arranging.value = null;
    if (mode == TopicMode.taskView || mode == TopicMode.tasksNow ||
        mode == TopicMode.board || mode == TopicMode.windows) {
      presentation.beforeLeave = () async {
        await _flushEditors();
        if (mode == TopicMode.board) boards.arranging.value = null;
        return true;
      };
    }
    if (mode == TopicMode.tasksNow || mode == TopicMode.taskView) {
      unawaited(taskViews.refresh());
    }
  }

  late final guide = GuideStore(_api, (kind) async {
    if (kind == 'type') await loadTopicTypes();
    if (kind == 'automation') await loadAutomations();
    if (kind == 'action') await loadAiActions();
  });
  bool isGuide = false;

  bool _production = false;
  bool get isProduction => isGuide && _production;

  Future<void> selectProduction() => selectGuide(production: true);

  Future<void> selectGuide({bool production = false}) async {
    if (presentation.hasTray && !await presentation.leave()) return;
    await _flushEditors();
    await whenKeyboardIdle();
    if (_retired) return;
    _gridLayoutPeek.forget();
    _leaveBoard();
    selectedViewType = null;
    selectedView = null;
    selectedDetail = null;
    selectedTopic = null;
    isViewMode = true;
    viewPaneReady = false;
    isDiagramMode = false;
    isArchiveMode = false;
    _production = production;
    isGuide = true;
    notifyListeners();
    if (!production) await guide.refresh();
  }

  int? selectedBoardId;

  Future<void> selectBoard(int id) async {
    if (presentation.hasTray && !await presentation.leave()) return;
    await _flushEditors();
    _gridLayoutPeek.forget();
    presentation.reset();
    isGuide = false;
    selectedBoardId = id;
    boards.activeWindow = null;
    boards.arranging.value = null;
    isViewMode = true;
    isArchiveMode = false;
    isDiagramMode = false;
    selectedViewType = null;
    selectedView = null;
    viewPaneReady = false;
    notifyListeners();
  }

  void _leaveBoard({bool keepPosition = false}) {
    isGuide = false;
    if (!keepPosition) presentation.reset();
    selectedBoardId = null;
    boards.activeWindow = null;
    boards.arranging.value = null;
  }
  final DateTime Function() _clock;
  late final PushRegistration _pushRegistration;
  static const profilePrefsKey = 'selected_workspace_profile';
  Future<void> Function(int workspaceId)? onProfileSelected;
  bool _retired = false;
  bool profileSwitching = false;

  Future<List<Map<String, dynamic>>> profiles() async {
    final rows = await ApiService().get('/workspaces') as List;
    return rows.map((row) => Map<String, dynamic>.from(row as Map)).toList();
  }

  Future<int> createProfile(String name) async {
    final row = await ApiService().post('/workspaces', {'name': name.trim()}) as Map;
    return row['id'] as int;
  }

  Future<void> selectProfile(int id) async {
    if (id == workspaceId || profileSwitching) return;
    profileSwitching = true;
    try {
      await _flushEditors();
      await _writeLaunchSnapshot();
      await ApiService().get('/workspaces/$id');
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(profilePrefsKey, id);
      await onProfileSelected?.call(id);
    } finally {
      profileSwitching = false;
    }
  }

  @override
  void notifyListeners() {
    if (!_retired) super.notifyListeners();
  }

  @override
  void dispose() {
    _retired = true;
    guide.dispose();
    taskViews.dispose();
    presentation.dispose();
    boards.dispose();
    _pushRegistration.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _archiveSearchDebounce?.cancel();
    _launchSnapshotWriteTimer?.cancel();
    _sectionWindowPoll?.cancel();
    _automationStatusExpiry?.cancel();
    refreshing.dispose();
    super.dispose();
  }

  late final BootstrapService _bootstrap;
  late final TopicService _topics;
  late final TopicTypeService _topicTypes;
  late final FileService _files;
  late final ArchiveService _archive;
  late final HomeVisitService _homeVisits;
  late final ObjectService _objects;
  late final ViewService _views;
  late final TaskService _tasks;
  late final TagService _tags;
  late final AgentService _agent;
  late final PendingReviewService _pendingReviews;
  late final AutomationService _automations;
  late final AiActionService _aiActions;
  late final ImageService _images;

  AppLanguage _language = AppLanguage.en;
  DocumentTextSize _documentTextSize = DocumentTextSize.platformDefault;
  bool loading = false;
  String? error;
  bool appReady = false;
  int? workspaceId;

  List<Topic> allTopics = [];
  List<TopicType> topicTypes = [];
  List<AppTag> allTags = [];
  List<AppView> userViews = [];
  List<AiAction> aiActions = [];
  List<Automation> automations = [];
  Topic? selectedTopic;
  TopicDetail? selectedDetail;
  bool topicDetailStale = false;

  bool isViewMode = false;
  bool viewPaneReady = false;

  /// Drag handles on sidebar topics and views — off until ⌘O or Preferences.
  bool sidebarReorderMode = false;
  String? selectedViewType;
  AppView? selectedView;
  List<ViewMembership> viewMemberships = [];
  ViewDisplayMode viewDisplayMode = ViewDisplayMode.bySection;

  /// Live task rows by id. File lists and views both read this map so a title,
  /// done flag, or description link is the same task everywhere.
  final Map<int, Task> tasksById = {};

  bool isArchiveMode = false;
  Topic? selectedArchiveTopic;
  ArchiveIndex archiveIndex = ArchiveIndex.empty;
  static const archivePageSize = 24;
  List<AppFile> archiveFilesForTopic = const [];
  final Map<int, List<String>> archiveHeadingTextsByFileId = {};
  final Map<int, String> archiveAgentTextByFileId = {};
  AppFile? selectedArchiveFile;
  String archiveSearchQuery = '';
  List<AppFile> archiveRemoteSearchResults = const [];
  var archiveBrowseHasMore = false;
  var archiveSearchHasMore = false;
  var archiveLoading = false;
  Timer? _archiveSearchDebounce;

  bool isDiagramMode = false;
  ObjectGraphData? objectGraph;
  final Set<int> diagramFilterTagIds = {};

  /// Objects map node tint: topic wash vs first-tag color.
  DiagramColorMode diagramColorMode = DiagramColorMode.byTopic;

  /// Isolated info objects stay off the map until the user opts in.
  var diagramShowUnconnected = false;
  var diagramLayoutEpoch = 0;
  final Map<int, List<Map<String, dynamic>>> descriptionLinksByFileId = {};
  int? pendingFocusObjectId;
  int? pendingFocusFileId;

  final Map<int, List<ObjectEmbed>> embedsByFileId = {};
  int? editingFileId;
  String? _automationNotice;
  bool aiRunning = false;
  bool aiCancelRequested = false;
  bool archiveDeleteMode = false;
  final Set<int> archiveDeleteSelection = {};
  Map<String, dynamic>? pendingAgentReview;
  final Set<int> complimentaryProcessingIds = {};
  late final AutomationInputService automationInput;
  Timer? _automationStatusExpiry;
  bool automationStatusUnavailable = false;

  void _confirmAutomationStatus() {
    _automationStatusExpiry?.cancel();
    automationStatusUnavailable = false;
    if (!automations.any((automation) => automation.running)) return;
    _automationStatusExpiry = Timer(const Duration(seconds: 60), () {
      automationStatusUnavailable = true;
      runWhenKeyboardIdle(notifyListeners);
    });
  }
  _TypeTemplateEdit? _typeTemplateEdit;

  /// Live file records by id. Topic lists and Home visits are views of this —
  /// a projected file is the same [AppFile] as on its source topic.
  final Map<int, AppFile> filesById = {};

  /// Latest polled server body per file (for 3-way). When the open editor is
  /// dirty, [filesById] keeps the live draft so remount cannot drop blanks;
  /// this map still carries the other device's tip.
  final Map<String, Future<void>> _objectWrites = {};

  Future<void> _serializeObjectWrite(
    String key,
    Future<void> Function() write,
  ) {
    final previous = _objectWrites[key] ?? Future<void>.value();
    final next = previous.then(
      (_) => write(),
      onError: (Object _, StackTrace _) => write(),
    );
    _objectWrites[key] = next;
    return next.whenComplete(() {
      if (identical(_objectWrites[key], next)) _objectWrites.remove(key);
    });
  }

  final Map<int, TaskSaveQueue> _taskSaves = {};
  final Map<int, int> taskDraftDiscardEpochs = {};
  final Map<String, List<PendingTaskOrder>> _pendingOrders = {};
  final Map<String, Future<void>> _orderSaves = {};
  final Map<int, int> _viewOrderVersions = {};

  bool isTaskWritePending(int taskId) =>
      (_taskSaves[taskId]?.dirty ?? false) ||
      (_taskSaves[taskId]?.saving ?? false) ||
      _objectWrites.containsKey('task:$taskId') ||
      _pendingTaskMarks.contains(taskId);

  TaskSaveQueue _saveQueue(Task task) {
    final existing = _taskSaves[task.id];
    if (existing != null) {
      existing.observe(hydrateTask(task));
      return existing;
    }
    return _taskSaves.putIfAbsent(task.id, () =>
    TaskSaveQueue(
      baseline: hydrateTask(task),
      read: () async => Task.fromJson(
        Map<String, dynamic>.from(await _api.get('/tasks/${task.id}') as Map)),
      write: (patch, revision) async {
        Task? saved;
        await _serializeObjectWrite(
          hydrateTask(task).descriptionLinks.isEmpty ? 'task:${task.id}' : 'checklist-marks',
          () async {
            final infoIds = <int>{};
            if (patch.containsKey('status')) {
              for (final link in hydrateTask(task).descriptionLinks) {
                final id = _infoObjectIdFromLink(link);
                if (id != null) {
                  await EditorSaveRegistry.flushObject(id);
                  infoIds.add(id);
                }
              }
              _taskPendingInfoMarks[task.id] = infoIds;
              await applyInnerTasksFromOuter(hydrateTask(task).copyWith(status: patch['status'] as String));
              notifyInfoChecklistChanged();
            }
            final data = await _api.patch('/tasks/${task.id}', {
              ...patch, 'base_revision': revision,
            }) as Map;
            saved = Task.fromJson(Map<String, dynamic>.from(data));
            if (patch.containsKey('status')) {
              await applyInnerTasksFromOuter(saved!);
              _taskPendingInfoMarks.remove(task.id);
            }
          },
        );
        return saved!;
      },
      publish: (draft, fields) {
        _patchCachedTask(task.id,
        title: fields.contains('title') ? draft.title : null,
        titleSpans: fields.contains('title_spans') ? draft.titleSpans : null,
        status: fields.contains('status') ? draft.status : null,
        dueDate: fields.contains('due_date') ? draft.dueDate : null,
        clearDueDate: fields.contains('due_date') && draft.dueDate == null,
        revision: draft.revision);
        if (_taskSaves[task.id]?.dirty == false) _taskPendingInfoMarks.remove(task.id);
      },
    ));
  }

  Future<void> retryTaskSaves() async {
    final hadPending = _pendingOrders.isNotEmpty || _taskSaves.values.any((q) => q.dirty);
    for (final queue in _taskSaves.values.toList()) { await queue.flush(); }
    for (final key in _pendingOrders.keys.toList()) { await _drainOrder(key); }
    if (hadPending) notifyInfoChecklistChanged();
  }

  Future<void> resolveTaskSave(int taskId, {required bool keepLocal}) async {
    await _taskSaves[taskId]?.resolve(keepLocal: keepLocal);
    if (!keepLocal) taskDraftDiscardEpochs.update(taskId, (v) => v + 1, ifAbsent: () => 1);
    final task = tasksById[taskId];
    if (task != null) {
      await applyInnerTasksFromOuter(task);
      _taskPendingInfoMarks.remove(taskId);
    }
    notifyInfoChecklistChanged();
  }

  Future<void> _queueOrder(String key, Future<void> Function() write,
      {required void Function() rebase}) {
    (_pendingOrders[key] ??= []).add(PendingTaskOrder(write, rebase));
    return _drainOrder(key);
  }

  Future<void> _drainOrder(String key) {
    if (_orderSaves[key] != null) return _orderSaves[key]!;
    final done = Completer<void>();
    _orderSaves[key] = done.future;
    () async {
      try {
        while (_pendingOrders.containsKey(key)) {
          final operation = _pendingOrders[key]!.first;
          await operation.write();
          _pendingOrders[key]!.removeAt(0);
          if (_pendingOrders[key]!.isEmpty) _pendingOrders.remove(key);
        }
        done.complete();
      } catch (e, stack) {
        done.completeError(e is ApiException && e.statusCode == 409 ? TaskOrderConflict(key) : e, stack);
      } finally {
        _orderSaves.remove(key);
      }
    }();
    return done.future;
  }

  Future<void> _flushEditors() async {
    await boards.flush();
    await DocumentEditorRegistry.flushAll().timeout(const Duration(seconds: 45));
    await retryTaskSaves();
    while (_objectWrites.isNotEmpty) {
      await Future.wait(List<Future<void>>.from(_objectWrites.values));
    }
  }

  final Map<int, DocumentSync> _documentSyncs = {};

  DocumentSync documentSyncFor(AppFile file) => _documentSyncs.putIfAbsent(
    file.id,
    () =>
        DocumentSync(DocumentVersion(file.documentJson, file.contentRevision)),
  );

  Future<DocumentVersion> readDocumentVersion(int fileId) async {
    final file = await _files.getFile(fileId);
    return DocumentVersion(file.documentJson, file.contentRevision);
  }

  Future<DocumentVersion> writeDocumentVersion(
    int fileId,
    String body,
    int revision,
  ) async {
    try {
      final file = await _files.updateFile(fileId, {
        'document_json': body,
        'base_revision': revision,
      });
      return DocumentVersion(file.documentJson, file.contentRevision);
    } on FileRevisionConflict {
      throw const DocumentWriteConflict();
    }
  }

  final Map<int, String> inboundDocumentJson = {};

  /// Matching [AppFile.contentRevision] for [inboundDocumentJson].
  final Map<int, int> inboundContentRevision = {};

  /// Visit ids on Home, in canvas order among themselves. Bodies live in
  /// [filesById], not a second copy.
  List<int> _broughtFileIds = [];
  final Map<int, Topic> broughtTopics = {};

  /// Files visiting Home — same records as on their source topics.
  List<AppFile> get broughtFiles => [
    for (final id in _broughtFileIds)
      if (filesById[id] != null) filesById[id]!,
  ];

  /// Mixed Home canvas order (visits interleaved with Home files). Empty when
  /// there are no visits.
  List<int> homeCanvasOrderIds = [];

  /// This-session bring/dismiss ops. Replayed on a GET so an in-flight fetch
  /// cannot wipe a visit the user just added, and last-session prefs cannot
  /// PUT themselves back over an empty server.
  final List<HomeVisitOp> _homeVisitSessionOps = [];
  final _homeVisitWriters = <int, VersionedWriteQueue<HomeVisitEdit>>{};
  Object? _homeReorderToken;
  List<int>? _homeOwnedFileOrder;
  final _topicOrderWriters = <int, VersionedWriteQueue<List<int>>>{};
  int _homeVisitGeneration = 0;

  /// ⌘P peek: previous stored layout for this topic page only. Not persisted.
  final GridLayoutPeek _gridLayoutPeek = GridLayoutPeek();
  final BroughtFileStore broughtFileStore = BroughtFileStore();
  final LaunchSnapshotStore launchSnapshotStore = LaunchSnapshotStore();
  Timer? _launchSnapshotWriteTimer;

  /// File id whose lookalike pending dialog is currently open (anti double-open).
  int? _pendingReviewDialogFileId;
  bool complimentaryReviewQueueOpen = false;
  bool get reviewInteractionActive =>
      complimentaryReviewQueueOpen || _pendingReviewDialogFileId != null;


  bool tryBeginPendingReviewDialog(int fileId) {
    if (_pendingReviewDialogFileId == fileId) return false;
    if (_pendingReviewDialogFileId != null) return false;
    _pendingReviewDialogFileId = fileId;
    return true;
  }

  void endPendingReviewDialog(int fileId) {
    if (_pendingReviewDialogFileId == fileId) {
      _pendingReviewDialogFileId = null;
    }
  }

  bool isFileOnScreen(int fileId) {
    final topic = selectedTopic;
    final detail = selectedDetail;
    if (topic == null ||
        detail == null ||
        isViewMode ||
        isArchiveMode ||
        isDiagramMode) {
      return false;
    }
    if (isPhoneLayout) {
      return orderedFilesFor(topic, detail.files).any((f) => f.id == fileId);
    }
    return shownFilesFor(topic, detail.files).any((f) => f.id == fileId);
  }

  void toggleArchiveDeleteMode() {
    archiveDeleteMode = !archiveDeleteMode;
    if (!archiveDeleteMode) archiveDeleteSelection.clear();
    notifyListeners();
  }

  void toggleArchiveDeleteSelection(AppFile file) {
    if (archiveDeleteSelection.contains(file.id)) {
      archiveDeleteSelection.remove(file.id);
    } else {
      archiveDeleteSelection.add(file.id);
    }
    notifyListeners();
  }

  Future<void> deleteSelectedArchiveFiles() async {
    final ids = archiveDeleteSelection.toList();
    for (final id in ids) {
      await _files.deleteFile(id);
      archiveAgentTextByFileId.remove(id);
    }
    archiveDeleteSelection.clear();
    archiveDeleteMode = false;
    final topic = selectedArchiveTopic;
    await loadArchive();
    if (topic != null && _archiveIndexHasTopic(topic.id)) {
      await selectArchiveTopic(topic);
    } else {
      _leaveArchive();
    }
  }

  Future<void> deleteArchiveFile(AppFile file) async {
    archiveDeleteSelection
      ..clear()
      ..add(file.id);
    await deleteSelectedArchiveFiles();
  }

  Future<void> setShortcutBinding(String actionId, dynamic binding) async {
    if (binding is! ShortcutBinding) return;
    await shortcutBindings.setBinding(actionId, binding);
    shortcutRebuildListenable.notifyListeners();
    notifyListeners();
  }

  Future<void> resetShortcut(String actionId) async {
    await shortcutBindings.resetBinding(actionId);
    shortcutRebuildListenable.notifyListeners();
    notifyListeners();
  }

  Future<void> resetAllShortcuts() async {
    await shortcutBindings.resetAll();
    shortcutRebuildListenable.notifyListeners();
    notifyListeners();
  }

  final ChangeNotifier shortcutRebuildListenable = ChangeNotifier();
  final ShortcutBindingsStore shortcutBindings = ShortcutBindingsStore();

  AppStrings get strings => AppStrings.forLanguage(_language);
  AppLanguage get language => _language;
  DocumentTextSize get documentTextSize => _documentTextSize;
  TextDirection get textDirection => strings.textDirection;
  bool get isRtl => strings.isRtl;

  List<Topic> get activeTopics => [
    for (final topic in allTopics)
      if (!topic.isArchived && !topic.isTemplate && !topic.isSystem) topic,
  ];

  List<Topic> get untypedTopics => [
    for (final topic in activeTopics)
      if (!topic.isMain && topic.topicTypeId == null) topic,
  ];

  List<Topic> topicsOfType(int typeId) => [
    for (final topic in activeTopics)
      if (!topic.isMain && topic.topicTypeId == typeId) topic,
  ];

  TopicType? topicTypeById(int? id) {
    if (id == null) return null;
    for (final type in topicTypes) {
      if (type.id == id) return type;
    }
    return null;
  }

  String topicTypeDisplayName(TopicType type) {
    if (language == AppLanguage.he && type.nameHe.trim().isNotEmpty) {
      return type.nameHe.trim();
    }
    return strings.topicTypeLabel(type.name);
  }

  String aiActionDisplayName(AiAction action) {
    if (language == AppLanguage.he && action.nameHe.trim().isNotEmpty) {
      return action.nameHe.trim();
    }
    return action.name;
  }

  String automationDisplayName(Automation automation) {
    if (language == AppLanguage.he && automation.nameHe.trim().isNotEmpty) {
      return automation.nameHe.trim();
    }
    return automation.name;
  }

  /// Origin line for a brought file: `{type} - {topic}{emoji}`, or just
  /// `{topic}{emoji}` when the source topic has no type.
  String broughtFileOriginLabel(Topic topic) {
    final type = topicTypeById(topic.topicTypeId);
    return TopicAppearance.broughtOriginLabel(
      topicName: topicDisplayName(topic),
      icon: topic.icon,
      typeDisplay: type == null ? null : topicTypeDisplayName(type),
    );
  }

  /// Object tags are freeform. Types live on `topic_types`, not as tags.
  List<AppTag> get objectTags =>
      objectTagsExcludingTopicTypes(tags: allTags, topicTypes: topicTypes);

  final refreshing = ValueNotifier<bool>(false);
  bool _initializing = true;
  bool _foreground = true;
  bool _fullRefreshRequested = false;
  DateTime? _lastFullRefresh;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground && workspaceId != null) unawaited(boards.refresh());
    if (!_foreground) unawaited(boards.flush().catchError((Object _) {}));
    if (_foreground) {
      _fullRefreshRequested = true;
      if (!_initializing) unawaited(refreshSectionWindows(full: true));
    }
  }

  Future<void> initialize() async {
    refreshing.value = true;
    loading = true;
    error = null;
    notifyListeners();
    try {
      await _loadLanguage();
      await _loadDocumentTextSize();
      final directionPrefs = await SharedPreferences.getInstance();
      WritingDirection.policy.value =
          directionPrefs.getString('writing_direction') == 'appLanguage'
          ? TextDirectionPolicy.appLanguage
          : TextDirectionPolicy.firstStrong;
      await _loadDiagramPrefs();
      await shortcutBindings.restore();
      shortcutRebuildListenable.notifyListeners();
      final profilePrefs = await SharedPreferences.getInstance();
      workspaceId = profilePrefs.getInt(profilePrefsKey);
      _api.workspaceId = workspaceId;
      // Restore only the selected profile's offline snapshot.
      launchSnapshotStore.workspaceId = workspaceId;
      final paintedFromSnapshot = workspaceId != null && await _hydrateLaunchSnapshot();
      if (paintedFromSnapshot) {
        await settleHardwareKeyboardForLaunch();
        appReady = true;
        loading = false;
        notifyListeners();
      }
      await _bootstrap.bootstrap();
      final status = await _bootstrap.status();
      workspaceId = status['workspace_id'] as int?;
      if (workspaceId == null) throw StateError('Workspace is not ready');
      _api.workspaceId = workspaceId;
      launchSnapshotStore.workspaceId = workspaceId;
      await profilePrefs.setInt(profilePrefsKey, workspaceId!);
      await _reloadAll();
      await _migrateImplicitSingleLayouts();
      await _restoreBroughtFile();
      if (!paintedFromSnapshot) await settleHardwareKeyboardForLaunch();
      appReady = true;
      await loadAiActions();
      unawaited(_registerPush());
      await loadAutomations();

      if (selectedTopic == null && allTopics.isNotEmpty) {
        final home =
            allTopics.where((t) => t.isMain).firstOrNull ??
            activeTopics.firstOrNull ??
            allTopics.first;
        await selectTopic(home);
      } else if (selectedTopic != null) {
        final id = selectedTopic!.id;
        final fresh = allTopics.where((t) => t.id == id).firstOrNull;
        if (fresh != null) {
          await selectTopic(fresh, preservePainted: paintedFromSnapshot);
        } else if (allTopics.isNotEmpty) {
          final home =
              allTopics.where((t) => t.isMain).firstOrNull ??
              activeTopics.firstOrNull ??
              allTopics.first;
          await selectTopic(home);
        }
      }
      await _writeLaunchSnapshot();
    } catch (e) {
      error = e.toString();
    } finally {
      loading = false;
      _initializing = false;
      if (!_retired) refreshing.value = false;
      _lastFullRefresh = _clock();
      _startSectionWindowPoll();
      _syncSectionAttentionNotifications();
      if (_fullRefreshRequested) unawaited(refreshSectionWindows(full: true));
      notifyListeners();
    }
  }

  Future<void> _reloadAll({bool includeArchive = true}) async {
    final wid = workspaceId;
    final result = await Future.wait<dynamic>([
      _topics.listTopics(workspaceId: wid),
      _topicTypes.list(workspaceId: wid),
      _tags.listTags(workspaceId: wid),
      _views.listViews(workspaceId: wid),
    ]);
    if (_retired || workspaceId != wid) return;
    allTopics = result[0] as List<Topic>;
    topicTypes = result[1] as List<TopicType>;
    allTags = result[2] as List<AppTag>;
    userViews = result[3] as List<AppView>;
    unawaited(boards.refresh());
    if (includeArchive) await loadArchive();
  }

  String? takeAutomationNotice() {
    final n = _automationNotice;
    _automationNotice = null;
    return n;
  }

  void setLanguage(AppLanguage language) {
    if (_language == language) return;
    _language = language;
    notifyListeners();
    unawaited(_persistLanguage(language));
  }

  TextDirectionPolicy get writingDirection => WritingDirection.policy.value;

  void setWritingDirection(TextDirectionPolicy policy) {
    runWhenKeyboardIdle(() {
      WritingDirection.policy.value = policy;
      notifyListeners();
      unawaited(_persistWritingDirection(policy));
    });
  }

  Future<void> _persistWritingDirection(TextDirectionPolicy policy) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('writing_direction', policy.name);
  }

  void setDocumentTextSize(DocumentTextSize size) {
    if (_documentTextSize == size) return;
    _documentTextSize = size;
    AppTypography.configure(appLanguage: _language, textSize: size);
    notifyListeners();
    unawaited(_persistDocumentTextSize(size));
  }

  Future<void> toggleLanguage() async {
    setLanguage(_language == AppLanguage.en ? AppLanguage.he : AppLanguage.en);
  }

  void toggleSidebarReorderMode() {
    sidebarReorderMode = !sidebarReorderMode;
    notifyListeners();
  }

  static const _languagePrefsKey = 'app_language';
  static const _documentTextSizePrefsKey = 'document_text_size';
  static const _fileLayoutAutoMigrationKey = 'migrated_file_layout_auto_v1';
  static const _diagramShowUnconnectedKey = 'diagram_show_unconnected';

  /// Old topics stored `single` as the create default. Treat that as [auto]
  /// once so 2/3+ files pick split / large-left until the user chooses.
  Future<void> _migrateImplicitSingleLayouts() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_fileLayoutAutoMigrationKey) == true) return;
    for (final topic in List<Topic>.from(allTopics)) {
      if (topic.fileLayout == FileLayouts.single || topic.fileLayout.isEmpty) {
        await updateTopic(topic, fileLayout: FileLayouts.auto);
      }
    }
    await prefs.setBool(_fileLayoutAutoMigrationKey, true);
  }

  Future<void> _persistLanguage(AppLanguage language) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_languagePrefsKey, language.name);
  }

  Future<void> _loadLanguage() async {
    final prefs = await SharedPreferences.getInstance();
    _language = AppLanguage.fromStorage(prefs.getString(_languagePrefsKey));
  }

  Future<void> _loadDocumentTextSize() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(_documentTextSizePrefsKey);
    _documentTextSize = stored == null
        ? DocumentTextSize.platformDefault
        : DocumentTextSize.fromStorage(stored);
    AppTypography.configure(
      appLanguage: _language,
      textSize: _documentTextSize,
    );
  }

  Future<void> _persistDocumentTextSize(DocumentTextSize size) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_documentTextSizePrefsKey, size.name);
  }

  Future<void> _loadDiagramPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    diagramShowUnconnected = prefs.getBool(_diagramShowUnconnectedKey) ?? false;
  }

  String topicDisplayName(Topic topic) => strings.displayTopicName(topic.name);

  /// Header / phone title. A type template is "Template for {type}", not the
  /// internal topic name.
  String topicHeadline(Topic topic) {
    if (!topic.isTemplate) return topicDisplayName(topic);
    final type = typeForTemplateTopic(topic);
    if (type == null) return strings['template'];
    return strings.templateForType(topicTypeDisplayName(type));
  }

  TopicType? typeForTemplateTopic(Topic topic) {
    if (!topic.isTemplate) return null;
    for (final type in topicTypes) {
      if (type.templateTopicId == topic.id) return type;
    }
    return null;
  }

  /// Opened from Preferences / the types list — Save and Cancel sit on a glass bar.
  bool get isEditingTypeTemplate {
    final id = selectedTopic?.id;
    return id != null && _typeTemplateEdit?.topicId == id;
  }

  String fileDisplayName(String name) => strings.fileNameLabel(name);

  String viewLabel(String type) {
    if (type.startsWith('view_')) {
      final id = int.tryParse(type.substring(5));
      final view = userViews.where((v) => v.id == id).firstOrNull;
      return view?.name ?? type;
    }
    return strings.viewLabel(type);
  }

  Future<void> goHome() async {
    if (presentation.hasTray && !await presentation.leave()) return;
    await boards.flush();
    _leaveBoard();
    isViewMode = false;
    isArchiveMode = false;
    isDiagramMode = false;
    selectedViewType = null;
    selectedView = null;
    final home =
        allTopics.where((t) => t.isMain).firstOrNull ??
        activeTopics.firstOrNull;
    if (home != null) await selectTopic(home);
  }

  Future<void> selectTopic(Topic topic, {bool preservePainted = false}) async {
    if (topic.isSystem) {
      await selectArchiveTopic(topic);
      return;
    }
    final entering = !preservePainted &&
        (selectedDetail?.topic.id != topic.id || isViewMode || isArchiveMode || isDiagramMode);
    if (presentation.hasTray && !await presentation.leave()) return;
    await _flushEditors();
    _gridLayoutPeek.forgetIfLeft(topic.id);
    if (_typeTemplateEdit != null && topic.id != _typeTemplateEdit!.topicId) {
      _typeTemplateEdit = null;
    }
    _leaveBoard(keepPosition: selectedTopic?.id == topic.id &&
        presentation.topicId == topic.id && !presentation.browsing);
    isViewMode = false;
    isArchiveMode = false;
    isDiagramMode = false;
    selectedTopic = topic;
    final keepPainted =
        preservePainted &&
        selectedDetail != null &&
        selectedDetail!.topic.id == topic.id;
    if (!keepPainted) {
      selectedDetail = null;
      topicDetailStale = true;
      notifyListeners();
    }
    try {
      final files = await _files.listFilesForTopic(topic.id);
      if (_retired || selectedTopic?.id != topic.id || isViewMode || isArchiveMode || isDiagramMode) return;
      for (final file in files) {
        _rememberFile(_mergeInboundFile(file));
      }
      selectedDetail = TopicDetail(
        topic: topic,
        files: [for (final file in files) filesById[file.id]!],
      );
      topicDetailStale = false;
      for (final file in files) {
        await _loadEmbedsForFileMergingDirty(file.id);
      }
      if (topic.isMain) await _refreshVisitFiles();
      if (_retired || selectedTopic?.id != topic.id || isViewMode || isArchiveMode || isDiagramMode) return;
      if (entering && pendingFocusFileId == null && selectedDetail != null) {
        final ordered = orderedFilesFor(topic, selectedDetail!.files);
        if (ordered.isNotEmpty) pendingFocusFileId = ordered.first.id;
      }
      _scheduleLaunchSnapshotWrite();
    } catch (e) {
      error = e.toString();
    }
    notifyListeners();
  }

  Future<void> selectView(String viewType) async {
    if (presentation.hasTray && !await presentation.leave()) return;
    await _flushEditors();
    _gridLayoutPeek.forget();
    isViewMode = true;
    isArchiveMode = false;
    isDiagramMode = false;
    _leaveBoard();
    selectedViewType = viewType;
    final next = userViews.where((v) => v.type == viewType).firstOrNull;
    if (next?.id != selectedView?.id) viewMemberships = [];
    selectedView = next;
    viewPaneReady = selectedView != null;
    if (selectedView != null) {
      viewDisplayMode = _displayModeFromConfig(selectedView!.layoutConfig);
    }
    loading = true;
    notifyListeners();
    try {
      if (selectedView != null) {
        await _refreshViewMemberships();
      }
    } catch (e) {
      error = e.toString();
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  ViewDisplayMode _displayModeFromConfig(Map<String, dynamic> config) {
    return ViewLayoutConfig.displayMode(config) == ViewLayoutConfig.modeByTopic
        ? ViewDisplayMode.byTopic
        : ViewDisplayMode.bySection;
  }

  Future<void> _persistViewLayout(Map<String, dynamic> layoutConfig) async {
    if (selectedView == null) return;
    final updated = await _views.updateView(
      selectedView!.id,
      layoutConfig: layoutConfig,
    );
    userViews = [for (final v in userViews) v.id == updated.id ? updated : v];
    // Saving an old view must not change the currently selected view.
    if (selectedView?.id == updated.id) selectedView = updated;
  }

  Future<void> selectArchiveTopic(Topic topic) async {
    if (presentation.hasTray && !await presentation.leave()) return;
    await _flushEditors();
    _gridLayoutPeek.forget();
    isArchiveMode = true;
    _leaveBoard();
    isViewMode = false;
    isDiagramMode = false;
    selectedArchiveTopic = topic;
    _resetArchiveBrowse();
    notifyListeners();
    await _loadArchiveBrowsePage(append: false);
  }

  void _leaveArchive() {
    isArchiveMode = false;
    selectedArchiveTopic = null;
    selectedArchiveFile = null;
    _resetArchiveBrowse();
    notifyListeners();
  }

  void _resetArchiveBrowse() {
    archiveFilesForTopic = const [];
    archiveRemoteSearchResults = const [];
    archiveSearchQuery = '';
    archiveBrowseHasMore = false;
    archiveSearchHasMore = false;
    archiveLoading = false;
    archiveDeleteMode = false;
    archiveDeleteSelection.clear();
    selectedArchiveFile = null;
    _archiveSearchDebounce?.cancel();
  }

  bool _archiveIndexHasTopic(int topicId) {
    if (archiveIndex.daily?.topic.id == topicId) return true;
    return archiveIndex.topics.any((entry) => entry.topic.id == topicId);
  }

  List<AppFile> get displayArchiveFiles {
    final query = archiveSearchQuery.trim();
    if (query.isEmpty) return archiveFilesForTopic;
    final seen = <int>{};
    final out = <AppFile>[];
    for (final file in archiveFilesForTopic) {
      if (_archiveFileMatchesQuery(file, query) && seen.add(file.id)) {
        out.add(file);
      }
    }
    for (final file in archiveRemoteSearchResults) {
      if (seen.add(file.id)) out.add(file);
    }
    return out;
  }

  String archiveFileSearchLabel(AppFile file) {
    final title = fileDisplayName(file.name);
    final headings = archiveHeadingTextsByFileId[file.id] ?? const [];
    if (headings.isEmpty) return title;
    return '$title ${headings.join(' ')}';
  }

  bool _archiveFileMatchesQuery(AppFile file, String query) {
    return archiveFileSearchLabel(
      file,
    ).toLowerCase().contains(query.toLowerCase());
  }

  void onArchiveSearchQueryChanged(String query) {
    archiveSearchQuery = query;
    archiveRemoteSearchResults = const [];
    archiveSearchHasMore = false;
    notifyListeners();
    _archiveSearchDebounce?.cancel();
    if (query.trim().isEmpty) return;
    _archiveSearchDebounce = Timer(const Duration(milliseconds: 350), () {
      unawaited(_fetchArchiveSearchPage(reset: true));
    });
  }

  Future<void> loadMoreArchiveContent() async {
    if (archiveLoading) return;
    if (archiveSearchQuery.trim().isNotEmpty) {
      if (!archiveSearchHasMore) return;
      await _fetchArchiveSearchPage(reset: false);
      return;
    }
    if (!archiveBrowseHasMore) return;
    await _loadArchiveBrowsePage(append: true);
  }

  Future<void> selectArchiveFile(AppFile file) async {
    selectedArchiveFile = file;
    notifyListeners();
    await _loadArchivePreviewForFile(file);
  }

  String? archiveAgentTextFor(int fileId) => archiveAgentTextByFileId[fileId];

  /// Expanded agent text for the shared read-only file preview. Never marker text.
  Future<String> loadPreviewAgentText(int fileId) async {
    try {
      return await _files.agentTextForFile(fileId);
    } catch (e) {
      error = e.toString();
      return '';
    }
  }

  Future<void> openDiagram() async {
    if (presentation.hasTray && !await presentation.leave()) return;
    await _flushEditors();
    _gridLayoutPeek.forget();
    isDiagramMode = true;
    _leaveBoard();
    isViewMode = false;
    isArchiveMode = false;
    selectedViewType = null;
    selectedView = null;
    notifyListeners();
    await loadObjectGraph();
  }

  Future<void> loadObjectGraph({bool notify = true}) async {
    if (workspaceId == null) return;
    try {
      objectGraph = await _objects.loadGraph(workspaceId: workspaceId!);
      _pruneDiagramFilter();
    } catch (e) {
      error = e.toString();
    }
    if (notify) notifyListeners();
  }

  void _pruneDiagramFilter() {
    final allowed = {for (final tag in objectTags) tag.id};
    diagramFilterTagIds.removeWhere((id) => !allowed.contains(id));
  }

  /// Persist map coordinates. Does not [notifyListeners] — the pane owns layout.
  Future<void> saveDiagramPositions(Map<int, Offset> positions) async {
    if (workspaceId == null || positions.isEmpty) return;
    await _objects.saveDiagramPositions(
      workspaceId: workspaceId!,
      positions: [
        for (final entry in positions.entries)
          (objectId: entry.key, x: entry.value.dx, y: entry.value.dy),
      ],
    );
    final graph = objectGraph;
    if (graph == null) return;
    objectGraph = ObjectGraphData(
      nodes: [
        for (final n in graph.nodes)
          if (positions.containsKey(n.objectId))
            n.copyWith(
              diagramX: positions[n.objectId]!.dx,
              diagramY: positions[n.objectId]!.dy,
            )
          else
            n,
      ],
      edges: graph.edges,
    );
  }

  void toggleDiagramFilterTag(int tagId) {
    if (diagramFilterTagIds.contains(tagId)) {
      diagramFilterTagIds.remove(tagId);
    } else {
      diagramFilterTagIds.add(tagId);
    }
    notifyListeners();
  }

  void setDiagramColorMode(DiagramColorMode mode) {
    if (diagramColorMode == mode) return;
    diagramColorMode = mode;
    notifyListeners();
  }

  void setDiagramShowUnconnected(bool value) {
    if (diagramShowUnconnected == value) return;
    diagramShowUnconnected = value;
    notifyListeners();
    unawaited(_persistDiagramShowUnconnected(value));
  }

  /// Ask the objects map to throw away saved spots and arrange from the links.
  void requestDiagramRelayout() {
    diagramLayoutEpoch += 1;
    notifyListeners();
  }

  Future<void> _persistDiagramShowUnconnected(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_diagramShowUnconnectedKey, value);
  }

  /// Patch info content from the objects map without leaving diagram mode.
  ///
  /// Does not [notifyListeners] — the expanded map card owns local controllers,
  /// and a rebuild mid-keystroke desyncs [HardwareKeyboard].
  Future<void> updateInfoFromDiagram({
    required int informationId,
    required int objectId,
    required String title,
    required String body,
  }) async {
    await _saveInformation(objectId, informationId, {
      'title': title,
      'body': body,
    });
    final graph = objectGraph;
    if (graph == null) return;
    objectGraph = ObjectGraphData(
      nodes: [
        for (final n in graph.nodes)
          if (n.objectId == objectId)
            n.copyWith(title: title, body: body)
          else
            n,
      ],
      edges: graph.edges,
    );
  }

  Future<AppTag?> createWorkspaceTag({
    required String name,
    String? color,
    String? icon,
  }) async {
    if (workspaceId == null) return null;
    final tag = await _tags.createTag(
      workspaceId: workspaceId!,
      name: name,
      color: color,
      icon: icon,
    );
    allTags = [...allTags, tag];
    notifyListeners();
    return tag;
  }

  Future<void> setObjectTags(ObjectEmbed embed, List<int> tagIds) async {
    final tags = await _objects.replaceObjectTags(embed.id, tagIds);
    await loadEmbedsForFile(embed.fileId);
    // Keep tags on the cached embed even if list reload races.
    final list = embedsByFileId[embed.fileId];
    if (list != null) {
      final i = list.indexWhere((e) => e.id == embed.id);
      if (i >= 0) {
        embedsByFileId[embed.fileId] = [
          for (var j = 0; j < list.length; j++)
            j == i ? list[j].copyWith(tags: tags) : list[j],
        ];
      }
    }
    notifyListeners();
  }

  Future<void> addRelatedObjectLink(
    ObjectEmbed embed, {
    required int targetObjectId,
  }) async {
    await _objects.createRelatedLink(embed.id, targetObjectId: targetObjectId);
    await loadEmbedsForFile(embed.fileId);
    await loadObjectGraph();
  }

  Future<void> removeObjectLink(ObjectEmbed embed, int linkId) async {
    await _objects.deleteLink(embed.id, linkId);
    await loadEmbedsForFile(embed.fileId);
  }

  Future<void> createDescriptionLink({
    required int hostObjectId,
    required int targetObjectId,
    required Map<String, dynamic> anchor,
    String? label,
  }) async {
    await _objects.createDescriptionLink(
      hostObjectId,
      targetObjectId: targetObjectId,
      anchor: anchor,
      label: label,
    );
    final fileId = anchor['file_id'] as int?;
    if (fileId != null) {
      await loadDescriptionLinksForFile(fileId);
    }
    final hostFileId = embedsByFileId.entries
        .where((e) => e.value.any((o) => o.id == hostObjectId))
        .map((e) => e.key)
        .firstOrNull;
    if (hostFileId != null && hostFileId != fileId) {
      await loadDescriptionLinksForFile(hostFileId);
    }
    if (hostFileId != null) {
      await loadEmbedsForFile(hostFileId);
    }
  }

  Future<void> createTaskDescriptionLink({
    required int taskId,
    required int targetObjectId,
    required Map<String, dynamic> anchor,
    String? label,
  }) async {
    await _tasks.createDescriptionLink(
      taskId,
      targetObjectId: targetObjectId,
      anchor: anchor,
      label: label,
    );
    final fileId = anchor['file_id'] as int?;
    if (fileId != null) {
      await loadDescriptionLinksForFile(fileId);
    }
    await refreshOpenTaskSurfaces(notify: true);
  }

  /// Persist remapped description spans. Silent: do not notify (keystroke path).
  Future<void> patchDescriptionLinkAnchor({
    required Map<String, dynamic> link,
    required int start,
    required int end,
  }) async {
    if (end <= start) return;
    final linkId = _jsonInt(link['id']);
    final sourceId = _jsonInt(link['source_id']);
    if (linkId == null || sourceId == null) return;
    final sourceType = '${link['source_type'] ?? ''}';
    final previous = link['anchor'];
    final previousStart = previous is Map ? _jsonInt(previous['start']) : null;
    final previousEnd = previous is Map ? _jsonInt(previous['end']) : null;
    if (previousStart == start && previousEnd == end) return;
    final anchor = <String, dynamic>{
      if (previous is Map) ...Map<String, dynamic>.from(previous),
      'start': start,
      'end': end,
    };
    try {
      if (sourceType == 'task') {
        await _tasks.patchDescriptionLink(sourceId, linkId, anchor: anchor);
      } else {
        await _objects.patchLinkAnchor(sourceId, linkId, anchor: anchor);
      }
    } catch (_) {
      return;
    }
    _applyDescriptionAnchorLocally(
      linkId: linkId,
      sourceType: sourceType,
      sourceId: sourceId,
      start: start,
      end: end,
    );
  }

  void _applyDescriptionAnchorLocally({
    required int linkId,
    required String sourceType,
    required int sourceId,
    required int start,
    required int end,
  }) {
    Map<String, dynamic> patchLink(Map<String, dynamic> row) {
      if (_jsonInt(row['id']) != linkId) return row;
      final next = Map<String, dynamic>.from(row);
      final anchor = row['anchor'];
      next['anchor'] = {
        if (anchor is Map) ...Map<String, dynamic>.from(anchor),
        'start': start,
        'end': end,
      };
      return next;
    }

    for (final fileId in descriptionLinksByFileId.keys.toList()) {
      final links = descriptionLinksByFileId[fileId];
      if (links == null) continue;
      descriptionLinksByFileId[fileId] = [
        for (final row in links) patchLink(row),
      ];
    }
    if (sourceType == 'task') {
      final task = tasksById[sourceId];
      if (task != null) {
        _patchCachedTask(
          sourceId,
          descriptionLinks: [
            for (final row in task.descriptionLinks) patchLink(row),
          ],
        );
      }
    }
  }

  Future<void> removeDescriptionLink(Map<String, dynamic> link) async {
    final linkId = _jsonInt(link['id']);
    final sourceId = _jsonInt(link['source_id']);
    if (linkId == null || sourceId == null) return;
    final sourceType = '${link['source_type'] ?? ''}';
    if (sourceType == 'task') {
      await _tasks.deleteDescriptionLink(sourceId, linkId);
      await refreshOpenTaskSurfaces(notify: false);
    } else {
      await _objects.deleteLink(sourceId, linkId);
      final hostFileId = embedsByFileId.entries
          .where((e) => e.value.any((o) => o.id == sourceId))
          .map((e) => e.key)
          .firstOrNull;
      if (hostFileId != null) await loadEmbedsForFile(hostFileId);
    }
    final anchor = link['anchor'];
    final fileId = anchor is Map ? _jsonInt(anchor['file_id']) : null;
    if (fileId != null) {
      await loadDescriptionLinksForFile(fileId);
    } else {
      for (final id in descriptionLinksByFileId.keys.toList()) {
        await loadDescriptionLinksForFile(id);
      }
    }
    notifyListeners();
  }

  Future<List<Map<String, dynamic>>> listObjectLinks(int objectId) {
    return _objects.listLinks(objectId);
  }

  Future<void> loadDescriptionLinksForFile(int fileId) async {
    if (fileId <= 0) return;
    try {
      descriptionLinksByFileId[fileId] = await _objects
          .listFileDescriptionLinks(fileId);
    } catch (e) {
      error = e.toString();
    }
    notifyListeners();
  }

  List<Map<String, dynamic>> descriptionLinksForSegment({
    required int fileId,
    required String segmentId,
  }) {
    final links = descriptionLinksByFileId[fileId] ?? const [];
    return [
      for (final link in links)
        if (link['kind'] == 'description' &&
            (link['anchor'] is Map) &&
            '${(link['anchor'] as Map)['segment_id']}' == segmentId)
          link,
    ];
  }

  /// Open the topic/file that hosts [objectId] and focus its embed.
  Future<void> openObjectInFile({required int objectId, int? fileId}) async {
    var resolvedFileId = fileId;
    if (resolvedFileId == null || resolvedFileId <= 0) {
      final embed = await _objects.getObject(objectId);
      resolvedFileId = embed.fileId;
    }
    pendingFocusObjectId = objectId;
    final file = await _files.getFile(resolvedFileId);
    final topic = allTopics.where((t) => t.id == file.topicId).firstOrNull;
    if (topic == null) {
      pendingFocusObjectId = null;
      return;
    }
    await selectTopic(topic);
    setEditingFileId(resolvedFileId);
    notifyListeners();
  }

  int? takePendingFocusObjectId() {
    final id = pendingFocusObjectId;
    pendingFocusObjectId = null;
    return id;
  }

  int? takePendingFocusFileId() {
    final id = pendingFocusFileId;
    pendingFocusFileId = null;
    return id;
  }

  Future<void> loadArchive() async {
    final entries = <ArchiveTopicEntry>[];
    ArchiveTopicEntry? daily;
    try {
      final topics = await _topics.listTopics(
        workspaceId: workspaceId,
        includeArchived: true,
      );
      for (final topic in topics) {
        if (topic.isTemplate) continue;
        final page = await _archive.listArchivedForTopic(topic.id, limit: 0);
        if (page.total == 0 && !topic.isSystem && !topic.isArchived) continue;
        final entry = ArchiveTopicEntry(
          topic: topic,
          archivedFileCount: page.total,
        );
        if (topic.isMain) {
          daily = entry;
        } else {
          entries.add(entry);
        }
      }
      archiveIndex = ArchiveIndex(daily: daily, topics: entries);
    } catch (e) {
      error = e.toString();
    }
    notifyListeners();
  }

  void _mergeArchiveHeadings(Map<int, List<String>> incoming) {
    archiveHeadingTextsByFileId.addAll(incoming);
  }

  Future<void> _loadArchiveBrowsePage({required bool append}) async {
    final topic = selectedArchiveTopic;
    if (topic == null) return;
    archiveLoading = true;
    notifyListeners();
    try {
      final offset = append ? archiveFilesForTopic.length : 0;
      final page = await _archive.listArchivedForTopic(
        topic.id,
        limit: archivePageSize,
        offset: offset,
      );
      archiveFilesForTopic = append
          ? [...archiveFilesForTopic, ...page.files]
          : page.files;
      _mergeArchiveHeadings(page.headerTextsByFileId);
      archiveBrowseHasMore = page.hasMore;
      if (selectedArchiveFile == null && archiveFilesForTopic.isNotEmpty) {
        await selectArchiveFile(archiveFilesForTopic.first);
        return;
      }
    } catch (e) {
      error = e.toString();
    } finally {
      archiveLoading = false;
      notifyListeners();
    }
  }

  Future<void> _fetchArchiveSearchPage({required bool reset}) async {
    final topic = selectedArchiveTopic;
    final query = archiveSearchQuery.trim();
    if (topic == null || query.isEmpty) return;
    archiveLoading = true;
    notifyListeners();
    try {
      final offset = reset ? 0 : archiveRemoteSearchResults.length;
      final page = await _archive.listArchivedForTopic(
        topic.id,
        limit: archivePageSize,
        offset: offset,
        query: query,
      );
      _mergeArchiveHeadings(page.headerTextsByFileId);
      archiveRemoteSearchResults = reset
          ? page.files
          : [...archiveRemoteSearchResults, ...page.files];
      archiveSearchHasMore = page.hasMore;
    } catch (e) {
      error = e.toString();
    } finally {
      archiveLoading = false;
      notifyListeners();
    }
  }

  Future<void> _loadArchivePreviewForFile(AppFile file) async {
    if (archiveAgentTextByFileId.containsKey(file.id)) return;
    final text = await loadPreviewAgentText(file.id);
    archiveAgentTextByFileId[file.id] = text;
    if (selectedArchiveFile?.id == file.id) notifyListeners();
  }

  Future<void> unarchiveFile(AppFile file) async {
    final host = allTopics.where((t) => t.id == file.topicId).firstOrNull;
    if (host != null && host.isSystem) return;
    await _files.updateFile(file.id, {'archived_at': null});
    if (host == null || host.isArchived) {
      allTopics = await _topics.listTopics(workspaceId: workspaceId);
    }
    archiveAgentTextByFileId.remove(file.id);
    final topic = selectedArchiveTopic;
    if (selectedDetail?.topic.id == file.topicId) {
      await _refreshTopicFiles(selectedDetail!.topic);
    }
    await loadArchive();
    if (topic != null && _archiveIndexHasTopic(topic.id)) {
      await selectArchiveTopic(allTopics.where((t) => t.id == topic.id).firstOrNull ?? topic);
    } else {
      _leaveArchive();
    }
  }

  /// Every file of the topic in the one order that decides placement.
  /// On Home this includes visiting files, interleaved with Home's own.
  List<AppFile> orderedFilesFor(Topic topic, List<AppFile> files) {
    if (!topic.isMain || broughtFiles.isEmpty) return orderedFiles(files);
    return mergeHomeCanvasFiles(
      homeFiles: files,
      visits: broughtFiles,
      storedOrder: homeCanvasOrderIds,
    );
  }

  /// The files the topic's layout has room for.
  List<AppFile> shownFilesFor(Topic topic, List<AppFile> files) =>
      presentation.topicId == topic.id
          ? presentation.visible(orderedFilesFor(topic, files), layoutFor(topic))
          : shownFiles(orderedFilesFor(topic, files), layoutFor(topic));

  /// The files past the last slot — off screen until the topic is rearranged.
  List<AppFile> hiddenFilesFor(Topic topic, List<AppFile> files) {
    final visible = shownFilesFor(topic, files).map((f) => f.id).toSet();
    return orderedFilesFor(topic, files).where((f) => !visible.contains(f.id)).toList();
  }

  bool isBroughtFile(int fileId) => _broughtFileIds.contains(fileId);

  /// Visiting panes only exist on Home. The same file on its own topic is not a visit.
  bool isBroughtFileOnCanvas(Topic topic, int fileId) =>
      topic.isMain && isBroughtFile(fileId);

  Topic canvasTopicFor(Topic openTopic, AppFile file) =>
      broughtTopics[file.id] ?? openTopic;

  AppFile? fileById(int fileId) => filesById[fileId];

  AppFile? broughtFileById(int fileId) =>
      isBroughtFile(fileId) ? filesById[fileId] : null;

  String layoutFor(Topic topic) => topic.fileLayout;

  /// Picker / explicit pick. Forgets the ⌘P peek so a chosen tile is the layout.
  Future<void> setLayoutForTopic(Topic topic, String layoutId) async {
    _gridLayoutPeek.forget();
    await _applyFileLayout(topic, layoutId);
  }

  /// Grid if another layout is showing; otherwise the layout this shortcut
  /// left, or the count default when there is no peek (left the page, or
  /// grid was picked from the picker).
  Future<void> toggleGridFileLayout() async {
    if (isPhoneLayout) return;
    final topic = selectedTopic;
    if (topic == null) return;
    if (isViewMode || isArchiveMode || isDiagramMode) return;
    final files = selectedDetail?.topic.id == topic.id
        ? selectedDetail!.files
        : const <AppFile>[];
    final fileCount = orderedFilesFor(topic, files).length;
    if (fileCount < 1) return;
    final stored = topic.fileLayout;
    final shown = effectiveLayoutId(stored, fileCount);
    final next = _gridLayoutPeek.take(
      topicId: topic.id,
      storedLayout: stored,
      shownLayout: shown,
    );
    await _applyFileLayout(topic, next);
  }

  Future<void> _applyFileLayout(Topic topic, String layoutId) async {
    final fileCount = orderedFilesFor(
      topic,
      selectedDetail?.topic.id == topic.id
          ? selectedDetail!.files
          : const <AppFile>[],
    ).length;
    final stored = FileLayouts.storedLayoutId(layoutId, fileCount);
    if (topic.fileLayout == stored) return;
    presentation.reset();
    await updateTopic(topic, fileLayout: stored);
  }

  Future<void> createTopic({
    required String name,
    int? topicTypeId,
    int? cloneFromTopicId,
    String? icon,
    String? color,
    List<int>? tagIds,
  }) async {
    if (workspaceId == null) return;
    final topic = await _topics.createTopic(
      name: name,
      workspaceId: workspaceId!,
      icon: icon,
      color: color,
      topicTypeId: topicTypeId,
      cloneFromTopicId: cloneFromTopicId,
      tagIds: tagIds,
    );
    allTopics = [...allTopics, topic];
    await selectTopic(topic);
  }

  Future<void> updateTopic(
    Topic topic, {
    String? name,
    String? icon,
    String? color,
    String? fileLayout,
    int? topicTypeId,
    bool clearTopicType = false,
  }) async {
    final body = <String, dynamic>{};
    if (name != null) body['name'] = name;
    if (icon != null) body['icon'] = icon;
    if (color != null) body['color'] = color;
    if (fileLayout != null) body['file_layout'] = fileLayout;
    if (clearTopicType) {
      body['topic_type_id'] = null;
    } else if (topicTypeId != null) {
      body['topic_type_id'] = topicTypeId;
    }
    final updated = await _topics.updateTopic(topic.id, body);
    allTopics = allTopics.map((t) => t.id == updated.id ? updated : t).toList();
    _sortTopics();
    if (selectedTopic?.id == updated.id) selectedTopic = updated;
    if (selectedDetail?.topic.id == updated.id) {
      selectedDetail = TopicDetail(
        topic: updated,
        files: selectedDetail!.files,
      );
    }
    notifyListeners();
  }

  Future<void> archiveTopic(Topic topic) async {
    await _flushEditors();
    await _topics.archiveTopic(topic.id);
    allTopics = allTopics.where((t) => t.id != topic.id).toList();
    final wasOpen = selectedTopic?.id == topic.id;
    if (wasOpen) {
      selectedTopic = null;
      selectedDetail = null;
    }
    for (final file in broughtFiles.where((f) => f.topicId == topic.id)) {
      await dismissBroughtFile(file.id);
    }
    filesById.removeWhere((_, file) => file.topicId == topic.id);
    notifyListeners();
    if (wasOpen && !isArchiveMode && !isViewMode && !isDiagramMode) {
      final home = activeTopics.where((t) => t.isMain).firstOrNull;
      if (home != null) await selectTopic(home);
    }
    await loadArchive();
  }

  Future<void> restoreTopic(Topic topic) async {
    await _topics.updateTopic(topic.id, {'archived_at': null});
    allTopics = await _topics.listTopics(workspaceId: workspaceId);
    await loadArchive();
    if (selectedArchiveTopic?.id == topic.id) _leaveArchive();
  }

  Future<void> deleteTopic(Topic topic) async {
    await _topics.deleteTopic(topic.id);
    allTopics = allTopics.where((t) => t.id != topic.id).toList();
    if (selectedTopic?.id == topic.id) {
      selectedTopic = null;
      selectedDetail = null;
    }
    notifyListeners();
  }

  Future<void> reorderTopics(List<Topic> ordered) async {
    await Future.wait([
      for (var i = 0; i < ordered.length; i++)
        _topics.updateTopic(ordered[i].id, {'order_index': i}),
    ]);
    final nextIndex = <int, int>{
      for (var i = 0; i < ordered.length; i++) ordered[i].id: i,
    };
    allTopics = [
      for (final topic in allTopics)
        if (nextIndex.containsKey(topic.id))
          topic.copyWith(orderIndex: nextIndex[topic.id])
        else
          topic,
    ];
    _sortTopics();
    notifyListeners();
  }

  void _sortTopics() {
    allTopics.sort((a, b) {
      final byOrder = a.orderIndex.compareTo(b.orderIndex);
      return byOrder != 0 ? byOrder : a.id.compareTo(b.id);
    });
  }

  Future<void> duplicateTopic(Topic topic) async {
    await createTopic(
      name: '${topic.name} copy',
      topicTypeId: topic.topicTypeId,
      cloneFromTopicId: topic.id,
      icon: topic.icon,
      color: topic.color,
      tagIds: [for (final tag in topic.tags) tag.id],
    );
  }

  Future<List<AppFile>> filesForTopic(int topicId) =>
      _files.listFilesForTopic(topicId);

  Future<List<AppFile>> listLiveFiles() => _files.listAllFiles();

  Future<Topic> loadTopic(int id) => _topics.getTopic(id);

  Future<List<TopicTaskList>> listTaskListsForTopic(int topicId) =>
      _topics.listTaskLists(topicId);

  Future<List<AppFile>> templateFilesForType(TopicType type) async {
    final templateId = type.templateTopicId;
    if (templateId == null) return const [];
    return filesForTopic(templateId);
  }

  // --- Topic types ----------------------------------------------------------

  Future<void> loadTopicTypes() async {
    if (workspaceId == null) return;
    topicTypes = await _topicTypes.list(workspaceId: workspaceId);
    notifyListeners();
  }

  Future<TopicType> createTopicType({
    required String name,
    required String nameHe,
    String purpose = '',
  }) async {
    if (workspaceId == null) {
      throw StateError('workspace not ready');
    }
    final type = await _topicTypes.create(
      workspaceId: workspaceId!,
      name: name,
      nameHe: nameHe,
      purpose: purpose,
    );
    topicTypes = [...topicTypes, type];
    notifyListeners();
    return type;
  }

  Future<void> updateTopicType(
    TopicType type,
    Map<String, dynamic> changes,
  ) async {
    if (changes.isEmpty) return;
    final updated = await _topicTypes.update(type.id, changes);
    topicTypes = [
      for (final row in topicTypes)
        if (row.id == updated.id) updated else row,
    ];
    _sortTopicTypes();
    notifyListeners();
  }

  Future<void> openTypeTemplate(TopicType type) async {
    final topic = await _topicTypes.ensureTemplate(type.id);
    await loadTopicTypes();
    if (!allTopics.any((row) => row.id == topic.id)) {
      allTopics = [...allTopics, topic];
    } else {
      allTopics = [
        for (final row in allTopics)
          if (row.id == topic.id) topic else row,
      ];
    }
    await selectTopic(topic);
    _typeTemplateEdit = _TypeTemplateEdit(
      topicId: topic.id,
      files: await _snapshotTypeTemplateFiles(topic.id),
    );
    notifyListeners();
  }

  Future<void> saveTypeTemplateEdit() async {
    await DocumentEditorRegistry.flushActive();
    _typeTemplateEdit = null;
    await goHome();
  }

  Future<void> cancelTypeTemplateEdit() async {
    await DocumentEditorRegistry.flushActive();
    final session = _typeTemplateEdit;
    if (session != null) {
      await _restoreTypeTemplateFiles(session);
      _typeTemplateEdit = null;
    }
    await goHome();
  }

  Future<Map<int, Map<String, dynamic>>> _snapshotTypeTemplateFiles(
    int topicId,
  ) async {
    final files = await filesForTopic(topicId);
    final snaps = <int, Map<String, dynamic>>{};
    for (final file in files) {
      final snap = await snapshotFileForAutomation(file.id);
      snap['name'] = file.name;
      snap['order_index'] = file.orderIndex;
      snaps[file.id] = snap;
    }
    return snaps;
  }

  Future<void> _restoreTypeTemplateFiles(_TypeTemplateEdit session) async {
    final live = await filesForTopic(session.topicId);
    for (final file in live) {
      final snap = session.files[file.id];
      if (snap == null) {
        await _files.deleteFile(file.id);
        embedsByFileId.remove(file.id);
        continue;
      }
      final restored = await applyFileSnippet(file.id, snap);
      await updateFile(restored, {
        'name': snap['name'],
        'order_index': snap['order_index'],
      }, notify: false);
    }
  }

  Future<void> reorderTopicTypes(List<TopicType> ordered) async {
    topicTypes = [
      for (var i = 0; i < ordered.length; i++)
        ordered[i].copyWith(orderIndex: i),
    ];
    notifyListeners();
    await Future.wait([
      for (var i = 0; i < ordered.length; i++)
        _topicTypes.update(ordered[i].id, {'order_index': i}),
    ]);
  }

  void _sortTopicTypes() {
    topicTypes.sort((a, b) {
      final byOrder = a.orderIndex.compareTo(b.orderIndex);
      return byOrder != 0 ? byOrder : a.id.compareTo(b.id);
    });
  }

  Future<void> deleteTopicType(TopicType type) async {
    await _topicTypes.delete(type.id);
    topicTypes = topicTypes.where((t) => t.id != type.id).toList();
    notifyListeners();
  }

  List<Automation> automationsForType(int typeId) => [
    for (final automation in automations)
      if (AutomationScope.kindOf(automation.scope) ==
              AutomationScope.topicType &&
          AutomationScope.typeIdOf(automation.scope) == typeId)
        automation,
  ];

  List<AiAction> aiActionsForType(int? typeId) => [
    for (final action in aiActions)
      if (action.topicTypeId == typeId) action,
  ];

  // --- Saved AI actions: prompts on buttons ---------------------------------

  /// Actions with a seat on the AI bar, in slot order, for what is open.
  List<AiAction> get barAiActions {
    final visits = _aiActionVisitIds;
    return composeBarAiActions(
      actions: aiActions,
      openTopicId: selectedTopic?.id,
      openTypeId: selectedTopic?.topicTypeId,
      visitingTopicIds: visits.topicIds,
      visitingTypeIds: visits.typeIds,
    );
  }

  /// Globals, type-scoped, and topic-scoped — the ⋯ menu lists every saved
  /// action. Scope only decides what sits on the bar.
  List<AiAction> get visibleAiActions => List<AiAction>.from(aiActions);

  ({Set<int> topicIds, Set<int> typeIds}) get _aiActionVisitIds {
    final open = selectedTopic;
    if (open == null || !open.isMain) {
      return (topicIds: <int>{}, typeIds: <int>{});
    }
    final topicIds = <int>{};
    final typeIds = <int>{};
    for (final file in broughtFiles) {
      final source = canvasTopicFor(open, file);
      topicIds.add(source.id);
      final typeId = source.topicTypeId;
      if (typeId != null) typeIds.add(typeId);
    }
    return (topicIds: topicIds, typeIds: typeIds);
  }

  AiAction? aiActionInSlot(int slot) {
    for (final action in barAiActions) {
      if (action.barSlot == slot) return action;
    }
    return null;
  }

  /// Workspace-wide holder of a fixed 1–7 seat (not the per-topic extras).
  AiAction? aiActionInFixedSlot(int slot) {
    for (final action in aiActions) {
      if (action.topicId == null && action.barSlot == slot) return action;
    }
    return null;
  }

  /// The lowest fixed bar slot nobody holds, or null when all seven are taken.
  int? get firstFreeAiBarSlot => firstFreeFixedAiBarSlot(aiActions);

  bool topicAiActionsFull(int topicId, {int? excludeId}) =>
      topicAiActionSlotsFull(aiActions, topicId, excludeId: excludeId);

  Future<void> loadAiActions() async {
    if (workspaceId == null) return;
    aiActions = await _aiActions.list(workspaceId: workspaceId);
    notifyListeners();
  }

  Future<AiAction> createAiAction({
    required String name,
    required String nameHe,
    String purpose = '',
    required String prompt,
    required String applyMode,
    String model = '',
    String icon = '',
    int? barSlot,
    int? topicTypeId,
    int? topicId,
    bool requiresUserInput = false,
    String userInputPrompt = '',
  }) async {
    if (workspaceId == null) {
      throw StateError('workspace not ready');
    }
    final action = await _aiActions.create(
      workspaceId: workspaceId!,
      name: name,
      nameHe: nameHe,
      purpose: purpose,
      prompt: prompt,
      applyMode: applyMode,
      model: model,
      icon: icon,
      barSlot: barSlot,
      topicTypeId: topicTypeId,
      topicId: topicId,
      requiresUserInput: requiresUserInput,
      userInputPrompt: userInputPrompt,
    );
    // A new pin takes its slot from whoever had it, so reload rather than
    // append — the other rows changed too.
    if (barSlot != null) {
      await loadAiActions();
      return aiActions.firstWhere(
        (a) => a.id == action.id,
        orElse: () => action,
      );
    }
    aiActions = [...aiActions, action];
    notifyListeners();
    return action;
  }

  /// Reloads rather than patching the list, because a change of seat moves
  /// whoever held it too.
  Future<void> updateAiAction(
    AiAction action,
    Map<String, dynamic> changes,
  ) async {
    if (changes.isEmpty) return;
    await _aiActions.update(action.id, changes);
    await loadAiActions();
  }

  /// Gives an action a bar slot, or takes it off the bar with `slot: null`.
  /// Whoever held that slot goes back to the menu (the server decides).
  Future<void> setAiActionSlot(AiAction action, {int? slot}) async {
    await _aiActions.update(action.id, {'bar_slot': slot});
    await loadAiActions();
  }

  Future<void> setAiActionBarOrder(List<int> orderedIds) async {
    if (workspaceId == null) return;
    aiActions = await _aiActions.setBarOrder(
      workspaceId: workspaceId!,
      orderedIds: orderedIds,
    );
    notifyListeners();
  }

  Future<void> deleteAiAction(AiAction action) async {
    await _aiActions.delete(action.id);
    aiActions = aiActions.where((a) => a.id != action.id).toList();
    notifyListeners();
  }

  void _beginAiRun() {
    aiRunning = true;
    aiCancelRequested = false;
    notifyListeners();
  }

  /// Keep the spinner until the HTTP call returns, then drop the result.
  void requestCancelAiRun() {
    if (!aiRunning || aiCancelRequested) return;
    aiCancelRequested = true;
    notifyListeners();
  }

  void endAiRun() {
    if (!aiRunning && !aiCancelRequested) return;
    aiRunning = false;
    aiCancelRequested = false;
    notifyListeners();
  }

  void _endAiRunUnlessCanceling() {
    unawaited(boards.refresh());
    if (!aiCancelRequested) endAiRun();
  }

  /// Runs a saved action on what is open right now — the same scope and hints
  /// the agent dialog sends.
  Future<Map<String, dynamic>> runAiAction(
    AiAction action, {
    String? selectedText,
  }) async {
    _beginAiRun();
    try {
      await _flushEditors();
      final result = await _aiActions.run(
        action.id,
        scope: agentRunScope(),
        hints: agentRunHints(selectedText: selectedText),
      );
      final changes = result['proposed_changes'];
      if (!aiCancelRequested &&
          changes is List &&
          changes.any((c) => c is Map && c['review'] != null)) {
        pendingAgentReview = Map<String, dynamic>.from(result);
      }
      return result;
    } finally {
      _endAiRunUnlessCanceling();
    }
  }

  // --- Automations: scope, trigger, a series of steps -----------------------

  Timer? _sectionWindowPoll;
  bool _sectionRefreshRunning = false;

  List<Automation> get standardAutomations => [
    for (final a in automations)
      if (!a.isSectionWindow) a,
  ];

  List<Automation> get sectionWindowAutomations => [
    for (final a in automations)
      if (a.isSectionWindow) a,
  ];

  List<Automation> get pendingClearWindows => [
    for (final a in sectionWindowAutomations)
      if (a.hasPendingClear) a,
  ];

  Automation? sectionWindowFor({
    required int viewId,
    required String sectionKey,
  }) {
    for (final a in sectionWindowAutomations) {
      if (a.viewId == viewId && a.sectionKey == sectionKey) return a;
    }
    return null;
  }

  bool viewHasAttention(int viewId) => sectionWindowAutomations.any(
    (a) =>
        a.viewId == viewId &&
        a.attention &&
        _sectionStillHasActiveWork(viewId: viewId, sectionKey: a.sectionKey),
  );

  bool sectionHasAttention({required int viewId, String? sectionKey}) {
    if (sectionKey == null || sectionKey.isEmpty) return false;
    final window = sectionWindowFor(viewId: viewId, sectionKey: sectionKey);
    if (window == null || !window.attention) return false;
    return _sectionStillHasActiveWork(viewId: viewId, sectionKey: sectionKey);
  }

  /// Hide the attention dot as soon as the last active task is marked done,
  /// without waiting for the next automations poll.
  bool _sectionStillHasActiveWork({required int viewId, String? sectionKey}) {
    if (sectionKey == null || sectionKey.isEmpty) return true;
    if (selectedView?.id != viewId) return true;
    final name = ViewLayoutConfig.sections(
      selectedView!.layoutConfig,
    ).where((s) => s.key == sectionKey).map((s) => s.name).firstOrNull;
    if (name == null || name.isEmpty) return true;
    var sawSection = false;
    for (final membership in viewMemberships) {
      if (membership.viewId != viewId) continue;
      if (membership.sectionName != name) continue;
      sawSection = true;
      final id = membership.taskId;
      if (id == null) continue;
      final task = tasksById[id];
      if (task == null || task.status == 'active') return true;
    }
    if (!sawSection) return true;
    return false;
  }

  void _startSectionWindowPoll() {
    if (_retired) return;
    _sectionWindowPoll?.cancel();
    _sectionWindowPoll = Timer.periodic(const Duration(seconds: 5), (_) {
      unawaited(refreshSectionWindows(notifyIfChanged: true));
    });
  }

  Future<void> refreshSectionWindows({bool notifyIfChanged = false, bool full = false}) async {
    if (_retired || workspaceId == null) return;
    _fullRefreshRequested |= full;
    if (_initializing || !_foreground || _sectionRefreshRunning) return;
    _sectionRefreshRunning = true;
    final refreshAll = _fullRefreshRequested || _lastFullRefresh == null ||
        _clock().difference(_lastFullRefresh!) >= const Duration(minutes: 1);
    _fullRefreshRequested = false;
    if (refreshAll) refreshing.value = true;
    try {
      if (refreshAll) {
        await _reloadAll(includeArchive: isArchiveMode);
        if (_retired) return;
        final topic = allTopics.where((t) => t.id == selectedTopic?.id).firstOrNull;
        if (topic != null) {
          selectedTopic = topic;
          if (selectedDetail?.topic.id == topic.id) {
            selectedDetail = TopicDetail(topic: topic, files: selectedDetail!.files);
          }
        }
        final view = userViews.where((v) => v.id == selectedView?.id).firstOrNull;
        if (view != null) selectedView = view;
        await loadAiActions();
        unawaited(_registerPush());
      }
      final next = await _automations.list(workspaceId: workspaceId);
      if (_retired) return;
      var changed = refreshAll || automationStatusUnavailable ||
          _automationAttentionSignature(next) != _automationAttentionSignature(automations);
      // Memberships also change on another device without an attention transition.
      if (isViewMode && selectedBoardId == null) {
        await _refreshViewMemberships();
        changed = true;
      }
      if (isGuide && !isProduction) unawaited(guide.refresh());
      automations = next;
      unawaited(taskViews.refresh(poll: true));
      _confirmAutomationStatus();
      changed = await _refreshSharedFileOrder() || changed;
      if (_retired) return;
      await DocumentEditorRegistry.synchronizeAll();
      if (_retired) return;
      _syncSectionAttentionNotifications();
      if (refreshAll) {
        _lastFullRefresh = _clock();
        _scheduleLaunchSnapshotWrite();
      }
      if (changed || !notifyIfChanged) runWhenKeyboardIdle(notifyListeners);
    } catch (e) {
      // Keep cached content/drafts usable offline; retry on the next tick.
      if (!_retired) error = e.toString();
    } finally {
      _sectionRefreshRunning = false;
      if (!_retired) refreshing.value = false;
      if (!_retired && _foreground && _fullRefreshRequested) {
        unawaited(refreshSectionWindows(full: true));
      }
    }
  }

  Future<void> _registerPush() async {
    await _pushRegistration.register(language.name);
    if (!_retired) _syncSectionAttentionNotifications();
  }

  void _syncSectionAttentionNotifications() {
    if (_retired || !_foreground || _initializing || !_pushRegistration.ready) return;
    unawaited(
      sectionAttentionNotifications.sync(
        remoteEnabled: _pushRegistration.enabled,
        notices: sectionAttentionNotices(
          automations: automations,
          titleOf: automationDisplayName,
          stillHasWork: (automation) {
            final viewId = automation.viewId;
            if (viewId == null) return automation.attention;
            return _sectionStillHasActiveWork(
              viewId: viewId,
              sectionKey: automation.sectionKey,
            );
          },
        ),
        body: strings['sectionAttention'],
      ),
    );
  }

  /// Pull open-topic / Home placement and open file bodies so the other
  /// device's writes show up without a manual refresh. Bodies land on
  /// `filesById`; open Super Editors decide take / lookalike themselves
  /// (keyboard-idle). Does not rewrite `file_layout`.
  Future<bool> _refreshSharedFileOrder() async {
    var changed = false;
    try {
      if (selectedDetail != null) {
        changed = await _refreshOpenTopicFilePlacement() || changed;
      }
      changed = await _refreshHomeCanvasOrder() || changed;
      changed = await _refreshBroughtFileBodies() || changed;
    } catch (_) {}
    return changed;
  }

  Future<bool> _refreshOpenTopicFilePlacement() async {
    final detail = selectedDetail;
    if (detail == null) return false;
    final inbound = await _files.listFilesForTopic(detail.topic.id);
    if (_retired || selectedDetail?.topic.id != detail.topic.id) return false;
    var changed = false;
    for (final file in inbound) {
      final local = filesById[file.id];
      if (local == null) {
        _rememberFile(file);
        inboundDocumentJson.remove(file.id);
        inboundContentRevision.remove(file.id);
        await loadEmbedsForFile(file.id, notify: false);
        changed = true;
        continue;
      }
      final prevInbound = inboundDocumentJson[file.id];
      inboundDocumentJson[file.id] = file.documentJson;
      inboundContentRevision[file.id] = file.contentRevision;
      final merged = _mergeInboundFile(file);
      final bodyChanged = local.documentJson != merged.documentJson;
      final metaChanged =
          local.orderIndex != merged.orderIndex || local.name != merged.name;
      final inboundMoved = prevInbound != file.documentJson;
      if (bodyChanged || metaChanged) {
        _rememberFile(merged);
        changed = true;
      } else if (inboundMoved) {
        // Dirty editor kept its draft in filesById; still wake SE for 3-way.
        changed = true;
      }
      // Payload-only edits (tasks / info / table) may leave document_json alone.
      if (await _refreshEmbedsIfChanged(file.id)) changed = true;
    }
    final nextFiles = [for (final file in inbound) filesById[file.id]!];
    if (_retired || selectedDetail?.topic.id != detail.topic.id) return false;
    if (!_sameFilePlacement(detail.files, nextFiles)) {
      selectedDetail = TopicDetail(topic: detail.topic, files: nextFiles);
      changed = true;
    }
    return changed;
  }

  /// Visit cards that are not in the open topic still need body/embed sync.
  Future<bool> _refreshBroughtFileBodies() async {
    if (_broughtFileIds.isEmpty) return false;
    final openTopicIds = {
      for (final file in selectedDetail?.files ?? const <AppFile>[]) file.id,
    };
    var changed = false;
    for (final fileId in List<int>.from(_broughtFileIds)) {
      if (openTopicIds.contains(fileId)) continue;
      try {
        final file = await _files.getFile(fileId);
        final local = filesById[fileId];
        if (local == null) {
          await _hydrateVisitFile(fileId);
          changed = true;
          continue;
        }
        final prevInbound = inboundDocumentJson[file.id];
        inboundDocumentJson[file.id] = file.documentJson;
        inboundContentRevision[file.id] = file.contentRevision;
        final merged = _mergeInboundFile(file);
        if (local.documentJson != merged.documentJson ||
            local.name != merged.name) {
          _rememberFile(merged);
          changed = true;
        } else if (prevInbound != file.documentJson) {
          changed = true;
        }
        if (await _refreshEmbedsIfChanged(fileId)) changed = true;
      } catch (_) {}
    }
    return changed;
  }

  /// Returns true when the cached embed list identity/payload moved.
  Future<bool> _refreshEmbedsIfChanged(int fileId) async {
    final before = embedsByFileId[fileId];
    final beforeSig = before == null ? null : _embedsSyncSignature(before);
    await _loadEmbedsForFileMergingDirty(fileId);
    final after = embedsByFileId[fileId];
    if (after == null) return before != null;
    return beforeSig != _embedsSyncSignature(after);
  }

  static String _embedsSyncSignature(List<ObjectEmbed> embeds) {
    return [
      for (final embed in embeds)
        '${embed.id}:${embed.type}:${embed.taskListTitle}:'
            '${embedConflictKey(embed)}:'
            '${[for (final task in embed.tasks ?? const <Task>[]) '${task.id}:${task.title}:${task.status}:'
                  '${task.dueDate}:${task.listOrderIndex}'].join(',')}',
    ].join('|');
  }

  Future<bool> _refreshHomeCanvasOrder() async {
    final payload = await _fetchHomeVisits();
    if (_retired || payload == null) return false;
    final beforeVisits = List<int>.from(_broughtFileIds);
    final beforeCanvas = List<int>.from(homeCanvasOrderIds);
    _applyServerVisitIds(payload.fileIds, serverCanvas: payload.canvasOrder);
    for (final fileId in _broughtFileIds) {
      if (beforeVisits.contains(fileId) && filesById[fileId] != null) continue;
      await _hydrateVisitFile(fileId);
    }
    for (final id in beforeVisits) {
      if (!_broughtFileIds.contains(id)) broughtTopics.remove(id);
    }
    final changed =
        !_sameIds(beforeVisits, _broughtFileIds) ||
        !_sameIds(beforeCanvas, homeCanvasOrderIds);
    final seedCanvas =
        payload.canvasOrder.isEmpty &&
        homeCanvasOrderIds.isNotEmpty &&
        _broughtFileIds.isNotEmpty;
    if (changed || seedCanvas) {
      await _persistBroughtFileLayout(send: seedCanvas, reorder: seedCanvas);
    }
    return changed;
  }

  String _automationAttentionSignature(List<Automation> rows) {
    return [
      for (final a in rows)
        '${a.id}:${a.running}:${a.inputRunFailed}:${a.attention}:${a.windowOpen}:${a.hasPendingClear}:${a.hasPendingReview}:${a.enabled}:${a.schedule}',
    ].join('|');
  }

  Future<void> loadAutomations() async {
    if (workspaceId == null) return;
    automations = await _automations.list(workspaceId: workspaceId);
    unawaited(taskViews.refresh());
    if (_retired) return;
    _confirmAutomationStatus();
    _syncSectionAttentionNotifications();
    notifyListeners();
  }

  Future<Automation> createAutomation({
    required String name,
    required String nameHe,
    String purpose = '',
    required Map<String, dynamic> scope,
    required Map<String, dynamic> trigger,
    required List<Map<String, dynamic>> steps,
    String? schedule,
    String timezone = 'UTC',
    bool enabled = true,
    String kind = AutomationKinds.standard,
    int? viewId,
    String? sectionKey,
    int? windowDurationMinutes,
  }) async {
    if (workspaceId == null) {
      throw StateError('workspace not ready');
    }
    final automation = await _automations.create(
      workspaceId: workspaceId!,
      name: name,
      nameHe: nameHe,
      purpose: purpose,
      scope: scope,
      trigger: trigger,
      steps: steps,
      schedule: schedule,
      timezone: timezone,
      enabled: enabled,
      kind: kind,
      viewId: viewId,
      sectionKey: sectionKey,
      windowDurationMinutes: windowDurationMinutes,
    );
    automations = [...automations, automation];
    notifyListeners();
    return automation;
  }

  Future<void> updateAutomation(
    Automation automation,
    Map<String, dynamic> changes,
  ) async {
    if (changes.isEmpty) return;
    final saved = await _automations.update(automation.id, changes);
    automations = [for (final a in automations) a.id == saved.id ? saved : a];
    notifyListeners();
  }

  Future<void> deleteAutomation(Automation automation) async {
    await _automations.delete(automation.id);
    automations = automations.where((a) => a.id != automation.id).toList();
    notifyListeners();
  }

  /// Run it now, on its stored scope — what the clock would have done.
  Future<Map<String, dynamic>> runAutomationNow(Automation automation) async {
    _beginAiRun();
    try {
      await _flushEditors();
      return await _automations.run(automation.id);
    } finally {
      _endAiRunUnlessCanceling();
    }
  }

  /// Adds a file at the front of the topic.
  ///
  /// A file you just created should be on screen, and every layout has at least
  /// one slot, so first is the only position that guarantees it.
  Future<AppFile> addFile({required Topic topic, required String name}) async {
    final existing = orderedFiles(selectedDetail?.files ?? const <AppFile>[]);
    final file = await _files.createFile(
      topicId: topic.id,
      name: name,
      orderIndex: 0,
    );
    _rememberFile(file);
    for (var i = 0; i < existing.length; i++) {
      await _files.updateFile(existing[i].id, {'order_index': i + 1});
    }
    if (topic.isMain && broughtFiles.isNotEmpty) {
      final canvas = orderedFilesFor(topic, existing);
      homeCanvasOrderIds = [file.id, for (final placed in canvas) placed.id];
      await _persistBroughtFileLayout(send: true, reorder: true);
    }
    await _refreshTopicFiles(topic);
    pendingFocusFileId = file.id;
    notifyListeners();
    return file;
  }

  Future<void> updateFile(
    AppFile file,
    Map<String, dynamic> body, {
    bool notify = true,
  }) async {
    final payload = Map<String, dynamic>.from(body);
    if (payload.containsKey('document_json') &&
        !payload.containsKey('base_revision')) {
      payload['base_revision'] = (filesById[file.id] ?? file).contentRevision;
    }
    try {
      final updated = await _files.updateFile(file.id, payload);
      _putFile(updated);
      if (payload.containsKey('document_json')) {
        inboundDocumentJson[updated.id] = updated.documentJson;
        inboundContentRevision[updated.id] = updated.contentRevision;
      }
      // Silent document autosaves must not notify — MaterialApp's Consumer and
      // other listeners rebuilding mid-keystroke desync HardwareKeyboard.
      if (notify) notifyListeners();
      _scheduleLaunchSnapshotWrite();
    } on FileRevisionConflict catch (e) {
      // Keep the server copy visible for 3-way / lookalike. Caller (usually SE)
      // still owns the live local text and handles the exception.
      inboundDocumentJson[e.server.id] = e.server.documentJson;
      inboundContentRevision[e.server.id] = e.server.contentRevision;
      final local = filesById[e.server.id];
      final dirty =
          DocumentEditorRegistry.controllerFor(e.server.id)?.isDirty?.call() ==
          true;
      if (dirty && local != null) {
        _rememberFile(
          e.server.copyWith(
            documentJson: local.documentJson,
            contentRevision: local.contentRevision,
          ),
        );
      } else {
        _putFile(e.server);
      }
      if (notify) notifyListeners();
      rethrow;
    }
  }

  /// Move the existing document, keeping its body, embeds, and identity.
  Future<void> moveFileToTopic(AppFile file, Topic target) async {
    if (file.topicId == target.id) return;
    await _flushEditors();
    final destination = await _files.listFilesForTopic(target.id);
    final lastIndex = destination.fold<int>(
      -1,
      (last, item) => item.orderIndex > last ? item.orderIndex : last,
    );
    final updated = await _files.updateFile(file.id, {
      'topic_id': target.id,
      'order_index': lastIndex + 1,
    });
    await whenKeyboardIdle();
    _putFile(updated);
    if (isBroughtFile(file.id) && !target.isMain) {
      broughtTopics[file.id] = target;
    }
    final detail = selectedDetail;
    if (detail != null) {
      selectedDetail = TopicDetail(
        topic: detail.topic,
        files: [
          for (final item in detail.files)
            if (item.id != file.id) item,
          if (detail.topic.id == target.id) updated,
        ],
      );
    }
    if (target.isMain) {
      final canvas = orderedFilesFor(target, destination);
      if (isBroughtFile(file.id)) await dismissBroughtFile(file.id);
      homeCanvasOrderIds = [
        for (final item in canvas)
          if (item.id != file.id) item.id,
        file.id,
      ];
      await _persistBroughtFileLayout();
    }
    await whenKeyboardIdle();
    notifyListeners();
    _scheduleLaunchSnapshotWrite();
  }

  Future<void> archiveFile(AppFile file) async {
    await _files.updateFile(file.id, {
      'archived_at': DateTime.now().toUtc().toIso8601String(),
    });
    if (isBroughtFile(file.id)) {
      await dismissBroughtFile(file.id);
    }
    if (selectedDetail != null) {
      await _refreshTopicFiles(selectedDetail!.topic);
    }
    await loadArchive();
  }

  Future<void> deleteFile(AppFile file) async {
    await _files.deleteFile(file.id);
    filesById.remove(file.id);
    if (isBroughtFile(file.id)) {
      await dismissBroughtFile(file.id);
    }
    if (selectedDetail != null) {
      await _refreshTopicFiles(selectedDetail!.topic);
    }
    await loadArchive();
  }

  /// A throwaway file for the fill-file snippet editor. Not added to the open topic.
  Future<AppFile> createScratchFile({
    required int topicId,
    required String name,
  }) async {
    final file = await _files.createFile(
      topicId: topicId,
      name: name,
      orderIndex: 9999,
      meta: const {'automation_scratch': true},
    );
    _rememberFile(file);
    await loadEmbedsForFile(file.id, notify: false);
    pendingFocusFileId = file.id;
    return file;
  }

  Future<AppFile> applyFileSnippet(
    int fileId,
    Map<String, dynamic> snapshot, {
    bool append = false,
  }) async {
    final objects = snapshot['objects'];
    final file = await _files.applySnippet(
      fileId,
      documentJson: snapshot['document_json'] as String? ?? '',
      objects: [
        if (objects is List)
          for (final row in objects)
            if (row is Map) Map<String, dynamic>.from(row),
      ],
      append: append,
    );
    await loadEmbedsForFile(file.id, notify: false);
    _putFile(file);
    return file;
  }

  Future<Map<String, dynamic>> snapshotFileForAutomation(int fileId) async {
    await DocumentEditorRegistry.flushActive();
    final file = await _files.getFile(fileId);
    final embeds = await loadEmbedsForFile(fileId, notify: false);
    return {
      'document_json': file.documentJson,
      'objects': [for (final embed in embeds) _automationObjectSnapshot(embed)],
    };
  }

  Future<void> discardScratchFile(int fileId) async {
    try {
      await _files.deleteFile(fileId);
    } catch (_) {}
    embedsByFileId.remove(fileId);
    descriptionLinksByFileId.remove(fileId);
    filesById.remove(fileId);
  }

  Map<String, dynamic> _automationObjectSnapshot(ObjectEmbed embed) {
    return {
      'id': embed.id,
      'type': embed.type,
      'sort_key': embed.sortKey,
      if (embed.payload != null) 'payload': embed.payload,
      if (embed.information != null) 'information': embed.information,
      if (embed.type == 'task_list')
        'task_list': {
          'title': embed.taskListTitle,
          'tasks': [
            for (final task in embed.tasks ?? const <Task>[])
              {
                'title': task.title,
                'status': task.status,
                if (task.dueDate != null) 'due_date': task.dueDate,
                'list_order_index': task.listOrderIndex,
              },
          ],
        },
    };
  }

  Future<void> _refreshTopicFiles(Topic topic) async {
    final files = await _files.listFilesForTopic(topic.id);
    if (_retired || selectedDetail?.topic.id != topic.id) return;
    // Prefer the topic already in state. Callers often hand in a snapshot from
    // when a dialog opened; using that here would undo a layout (or rename)
    // that finished just before this refresh.
    final fresh =
        allTopics.where((t) => t.id == topic.id).firstOrNull ??
        (selectedDetail?.topic.id == topic.id ? selectedDetail!.topic : null) ??
        topic;
    for (final file in files) {
      _rememberFile(_mergeInboundFile(file));
    }
    selectedDetail = TopicDetail(
      topic: fresh,
      files: [for (final file in files) filesById[file.id]!],
    );
    if (selectedTopic?.id == fresh.id) selectedTopic = fresh;
    notifyListeners();
    _scheduleLaunchSnapshotWrite();
  }

  void _rememberFile(AppFile file) {
    filesById[file.id] = file;
  }

  /// Mirror the open editor body into [filesById] without notify — poll/remount
  /// must not resurrect a pre-keystroke body while the file is dirty.
  void putOpenDocumentDraft(int fileId, String documentJson) {
    final local = filesById[fileId];
    if (local == null || local.documentJson == documentJson) return;
    filesById[fileId] = local.copyWith(documentJson: documentJson);
  }

  /// After taking inbound into the open editor, align cache + poll stash.
  void applyOpenDocumentFromRemote(
    int fileId,
    String documentJson,
    int contentRevision,
  ) {
    final local = filesById[fileId];
    if (local == null) return;
    filesById[fileId] = local.copyWith(
      documentJson: documentJson,
      contentRevision: contentRevision,
    );
    inboundDocumentJson[fileId] = documentJson;
    inboundContentRevision[fileId] = contentRevision;
    _scheduleLaunchSnapshotWrite();
  }

  void publishDocumentSync(int fileId, DocumentSync sync) {
    final local = filesById[fileId];
    if (local != null) {
      filesById[fileId] = local.copyWith(
        documentJson: sync.draft,
        contentRevision: sync.baseline.revision,
      );
    }
    inboundDocumentJson[fileId] = sync.baseline.body;
    inboundContentRevision[fileId] = sync.baseline.revision;
    _scheduleLaunchSnapshotWrite();
  }

  /// Server tip from the last poll, if any (for Super Editor 3-way).
  String? polledInboundDocument(int fileId) => inboundDocumentJson[fileId];

  int? polledInboundRevision(int fileId) => inboundContentRevision[fileId];

  void clearPolledInbound(int fileId) {
    inboundDocumentJson.remove(fileId);
    inboundContentRevision.remove(fileId);
  }

  AppFile _mergeInboundFile(AppFile inbound) {
    final local = filesById[inbound.id];
    if (local == null) return inbound;
    final dirty =
        _documentSyncs[inbound.id]?.dirty == true ||
        DocumentEditorRegistry.controllerFor(inbound.id)?.isDirty?.call() ==
            true;
    return mergeTopicFileForRefresh(
      local: local,
      inbound: inbound,
      bodyDirty: dirty,
    );
  }

  /// Refresh embeds for [fileId], keeping any still-dirty local payloads so a
  /// poll cannot wipe in-progress object edits. Clean embeds take inbound.
  Future<void> _loadEmbedsForFileMergingDirty(int fileId) async {
    final infoVersions = Map<int, int>.of(_infoCacheVersions);
    final taskVersions = Map<int, int>.of(_taskCacheVersions);
    final inbound = await _objects.listForFile(fileId);
    try {
      descriptionLinksByFileId[fileId] = await _objects
          .listFileDescriptionLinks(fileId);
    } catch (_) {}
    // Consult the current cache after awaits: a checkbox or editor save may
    // have started while the poll was reading the previous server state.
    final merged = _mergePendingEmbedMarks(
      fileId,
      inbound,
      infoVersions,
      taskVersions,
    );
    embedsByFileId[fileId] = merged;
    _ingestTasks([for (final embed in merged) ...?embed.tasks]);
    _restorePendingDescriptionBodies(infoVersions: infoVersions);
  }

  Future<bool> _hydrateLaunchSnapshot() async {
    final snap = await launchSnapshotStore.load();
    if (snap == null || snap.workspaceId != workspaceId) return false;
    workspaceId = snap.workspaceId;
    allTopics = snap.topics;
    filesById
      ..clear()
      ..addAll({for (final file in snap.files) file.id: file});
    embedsByFileId
      ..clear()
      ..addAll({
        for (final entry in snap.embedsByFileId.entries)
          entry.key: List<ObjectEmbed>.from(entry.value),
      });
    for (final embeds in embedsByFileId.values) {
      _ingestTasks([for (final embed in embeds) ...?embed.tasks]);
    }
    final topic = allTopics
        .where((t) => t.id == snap.selectedTopicId)
        .firstOrNull;
    if (topic == null) return false;
    selectedTopic = topic;
    selectedDetail = TopicDetail(
      topic: topic,
      files: [
        for (final file in snap.files)
          if (file.topicId == topic.id) filesById[file.id]!,
      ],
    );
    _broughtFileIds = List<int>.from(snap.homeVisitFileIds);
    homeCanvasOrderIds = List<int>.from(snap.homeCanvasOrderIds);
    broughtTopics.clear();
    for (final id in _broughtFileIds) {
      final file = filesById[id];
      if (file == null) continue;
      final source = allTopics.where((t) => t.id == file.topicId).firstOrNull;
      if (source != null) broughtTopics[id] = source;
    }
    topicDetailStale = false;
    return true;
  }

  void _scheduleLaunchSnapshotWrite() {
    if (_retired) return;
    _launchSnapshotWriteTimer?.cancel();
    _launchSnapshotWriteTimer = Timer(const Duration(milliseconds: 450), () {
      unawaited(_writeLaunchSnapshot());
    });
  }

  Future<void> _writeLaunchSnapshot() async {
    _launchSnapshotWriteTimer?.cancel();
    final snap = _captureLaunchSnapshot();
    if (snap == null) return;
    await launchSnapshotStore.save(snap);
  }

  LaunchSnapshot? _captureLaunchSnapshot() {
    final wid = workspaceId;
    final topic = selectedTopic;
    final detail = selectedDetail;
    if (wid == null || topic == null || detail == null) return null;
    final topics = [
      ...activeTopics,
      if (!activeTopics.any((t) => t.id == topic.id)) topic,
    ];
    final seen = <int>{};
    final files = <AppFile>[];
    void addFile(AppFile file) {
      if (isScratchFile(file) || !seen.add(file.id)) return;
      files.add(filesById[file.id] ?? file);
    }

    for (final file in detail.files) {
      addFile(file);
    }
    if (topic.isMain) {
      for (final file in broughtFiles) {
        addFile(file);
      }
    }
    if (files.isEmpty) return null;
    return LaunchSnapshot(
      workspaceId: wid,
      selectedTopicId: topic.id,
      topics: topics,
      files: files,
      embedsByFileId: {
        for (final file in files)
          if (embedsByFileId[file.id] != null)
            file.id: embedsByFileId[file.id]!,
      },
      homeVisitFileIds: topic.isMain
          ? List<int>.from(_broughtFileIds)
          : const [],
      homeCanvasOrderIds: topic.isMain
          ? List<int>.from(homeCanvasOrderIds)
          : const [],
    );
  }

  /// Point every in-memory view of this file at [file].
  void _putFile(AppFile file) {
    _rememberFile(file);
    _patchFileInDetail(file);
  }

  void _patchFileInDetail(AppFile file) {
    if (selectedDetail == null) return;
    selectedDetail = TopicDetail(
      topic: selectedDetail!.topic,
      files: selectedDetail!.files
          .map((f) => f.id == file.id ? filesById[file.id]! : f)
          .toList(),
    );
  }

  /// Files on the open canvas, including Home visits.
  List<AppFile> get _openCanvasFiles {
    final detail = selectedDetail;
    if (detail == null) return const [];
    return orderedFilesFor(detail.topic, detail.files);
  }

  /// Re-read visiting files so Home shows the same bodies as their topics.
  Future<void> _refreshVisitFiles({bool notify = false}) async {
    final generation = _homeVisitGeneration;
    final payload = await _fetchHomeVisits();
    if (generation != _homeVisitGeneration) return;
    final serverIds = payload?.fileIds;
    if (payload != null) {
      _applyServerVisitIds(payload.fileIds, serverCanvas: payload.canvasOrder);
    }
    if (_broughtFileIds.isEmpty) {
      if (serverIds != null) await _persistBroughtFileLayout();
      if (notify) notifyListeners();
      return;
    }
    final nextIds = <int>[];
    for (final fileId in List<int>.from(_broughtFileIds)) {
      try {
        final file = await _files.getFile(fileId);
        final topic = allTopics.where((t) => t.id == file.topicId).firstOrNull;
        if (file.isArchived ||
            topic == null ||
            topic.isArchived ||
            topic.isMain) {
          broughtTopics.remove(fileId);
          continue;
        }
        _rememberFile(_mergeInboundFile(file));
        broughtTopics[file.id] = topic;
        await _loadEmbedsForFileMergingDirty(file.id);
        nextIds.add(file.id);
      } catch (_) {
        nextIds.add(fileId);
      }
    }
    if (generation != _homeVisitGeneration) return;
    if (nextIds.length != _broughtFileIds.length ||
        !_sameIds(nextIds, _broughtFileIds)) {
      _broughtFileIds = nextIds;
      if (_broughtFileIds.isEmpty) homeCanvasOrderIds = [];
    }
    if (serverIds != null) await _persistBroughtFileLayout();
    if (notify) notifyListeners();
  }

  void setEditingFileId(int? fileId, {bool notify = true}) {
    if (editingFileId == fileId) return;
    editingFileId = fileId;
    if (notify) notifyListeners();
  }

  Future<List<ObjectEmbed>> loadEmbedsForFile(
    int fileId, {
    bool notify = true,
  }) async {
    final infoVersions = Map<int, int>.of(_infoCacheVersions);
    final taskVersions = Map<int, int>.of(_taskCacheVersions);
    final inbound = await _objects.listForFile(fileId);
    try {
      descriptionLinksByFileId[fileId] = await _objects
          .listFileDescriptionLinks(fileId);
    } catch (_) {
      // Older backends without description-links still load embeds.
    }
    final embeds = _mergePendingEmbedMarks(
      fileId,
      inbound,
      infoVersions,
      taskVersions,
    );
    embedsByFileId[fileId] = embeds;
    _ingestTasks([for (final embed in embeds) ...?embed.tasks]);
    _restorePendingDescriptionBodies(infoVersions: infoVersions);
    if (notify) notifyListeners();
    return embeds;
  }

  Future<AppFile> reloadFile(int fileId, {bool notify = true}) async {
    final updated = await _files.getFile(fileId);
    _putFile(updated);
    if (notify) notifyListeners();
    return updated;
  }

  /// Reload only the files an agent/automation touched — no topic canvas wipe.
  ///
  /// [selectTopic] blanks the pane (`topicDetailStale`) and remounts every
  /// editor; that interrupts typing in untouched files. Open Super Editors
  /// pick up the new tip via [_onAppStateChanged] when clean.
  Future<void> reloadAgentTouchedFiles(Iterable<int> fileIds) async {
    final ids = {
      for (final id in fileIds)
        if (id != 0) id,
    };
    if (ids.isEmpty) return;
    for (final id in ids) {
      try {
        await reloadFile(id, notify: false);
        await _loadEmbedsForFileMergingDirty(id);
      } catch (_) {}
    }
    notifyListeners();
  }

  /// Soft-refresh open-topic membership (create/archive) without MainPaneLoader.
  Future<void> softRefreshOpenTopicFiles() async {
    final detail = selectedDetail;
    if (detail == null) return;
    await _refreshTopicFiles(detail.topic);
  }

  Future<void> deleteObjectEmbed(int objectId) async {
    try {
      await _objects.deleteEmbed(objectId);
    } on ApiException catch (e) {
      // Already gone (e.g. file PATCH purged the orphan first).
      if (e.statusCode != 404) rethrow;
    }
    await _reloadEmbedsForOpenFiles();
    // Diagram lists every info row — refresh so deleted nodes disappear.
    if (objectGraph != null) {
      await loadObjectGraph();
    }
    notifyListeners();
  }

  Future<Map<String, dynamic>> uploadImageBytes(
    String filename,
    List<int> bytes,
  ) {
    return _images.uploadBytes(filename, bytes);
  }

  Future<void> updateObjectPayload(
    int objectId,
    Map<String, dynamic> payload, {
    bool notify = false,
  }) async {
    return _serializeObjectWrite('object:$objectId', () async {
      // Patch cache first so a remount never re-seeds from a stale payload while
      // the network round-trip is in flight (same pattern as [updateInfoObject]).
      for (final entry in embedsByFileId.entries) {
        final list = entry.value;
        final index = list.indexWhere((e) => e.id == objectId);
        if (index < 0) continue;
        final current = list[index];
        embedsByFileId[entry.key] = [
          for (var i = 0; i < list.length; i++)
            if (i == index) current.copyWith(payload: payload) else list[i],
        ];
        break;
      }
      try {
        await _api.patch('/objects/$objectId', {'payload': payload});
      } on ApiException catch (e) {
        // Late write after delete (empty graph exit, prune, etc.).
        if (e.statusCode == 404) return;
        rethrow;
      }
      if (notify) notifyListeners();
      _scheduleLaunchSnapshotWrite();
    });
  }

  Future<ObjectEmbed> cloneObjectInDocument(
    AppFile file, {
    required int sourceObjectId,
    required int blockIndex,
  }) async {
    await EditorSaveRegistry.flushObject(sourceObjectId);
    final embed = await _objects.cloneObject(
      fileId: file.id,
      sourceObjectId: sourceObjectId,
      baseRevision: (filesById[file.id] ?? file).contentRevision,
      blockIndex: blockIndex,
    );
    _putFile(await _files.getFile(file.id));
    await loadEmbedsForFile(file.id, notify: false);
    return embed;
  }

  Future<ObjectEmbed> createObjectInDocument(
    AppFile file, {
    required String type,
    String? title,
    String? body,
    Map<String, dynamic>? metadata,
    Map<String, dynamic>? payload,
    int? blockIndex,
    int? index,
    int? offset,
  }) async {
    final embed = await _objects.createObject(
      fileId: file.id,
      type: type,
      title: title,
      body: body,
      metadata: metadata,
      payload: payload,
      blockIndex: blockIndex ?? index ?? offset,
    );
    final updated = await _files.getFile(file.id);
    _putFile(updated);
    // Silent — the file editor reloads the document and focuses the new
    // object itself. Notifying here rebuilds Super Editor mid-handoff and
    // breaks the IME (one letter then stuck).
    await loadEmbedsForFile(file.id, notify: false);
    return embed;
  }

  Future<void> convertSelectionToTaskList(
    AppFile file, {
    required RichDocument document,
    required ListNode listBlock,
  }) async {
    final blockIndex = document.blocks.indexWhere((b) => b.id == listBlock.id);
    if (blockIndex < 0) return;
    final cleared = document.copyWith(
      blocks: [...document.blocks]..removeAt(blockIndex),
    );
    await updateFile(file, {'document_json': DocumentCodec.serialize(cleared)});

    final embed = await createObjectInDocument(
      file,
      type: 'task_list',
      blockIndex: blockIndex,
    );
    if (embed.taskListId != null) {
      for (final item in listBlock.items) {
        if (item.text.trim().isNotEmpty) {
          await createTaskInList(embed.taskListId!, title: item.text.trim());
        }
      }
    }
    await reloadFile(file.id);
  }

  Future<void> convertSelectionToInfo(
    AppFile file, {
    required RichDocument document,
    required String slice,
    required List<Map<String, dynamic>> spans,
    required int blockIndex,
  }) async {
    final titleLine = slice.split('\n').first.trim();
    await createObjectInDocument(
      file,
      type: 'info',
      title: titleLine.isEmpty ? 'Info' : titleLine,
      body: slice,
      metadata: {'spans': spans},
      blockIndex: blockIndex + 1,
    );
    await reloadFile(file.id);
  }

  Future<Task> createTaskInList(
    int taskListId, {
    String title = '',
    String? creationKey,
    int? afterTaskId,
    String status = 'active',
    bool notify = true,
  }) async {
    final task = await _tasks.createInList(
      taskListId: taskListId,
      title: title,
      creationKey: creationKey,
      status: status,
    );
    _ingestTask(task);
    final existing = await _tasks.listForTaskList(taskListId);
    final others = existing.where((t) => t.id != task.id).toList()
      ..sort((a, b) {
        final order = a.listOrderIndex.compareTo(b.listOrderIndex);
        return order != 0 ? order : a.id.compareTo(b.id);
      });
    final ordered = others.map((t) => t.id).toList();
    final after = afterTaskId == null ? -1 : ordered.indexOf(afterTaskId);
    ordered.insert(after < 0 ? ordered.length : after + 1, task.id);
    _ingestTasks(existing);
    await reorderTasksInList(taskListId, ordered, notify: notify);
    return task;
  }

  final Map<String, Object> _confirmedOrders = {};

  Future<void> resolveOrderSave(String key, {required bool keepLocal}) async {
    if (keepLocal) {
      _pendingOrders[key]?.first.rebase();
      await _drainOrder(key);
    } else {
      _pendingOrders.remove(key);
    }
    await refreshOpenTaskSurfaces();
  }

  Future<void> reorderTasksInList(
    int taskListId, List<int> orderedIds, {bool notify = true}
  ) async {
    final key = 'list-order:$taskListId';
    final cached = tasksById.values.where((t) => t.taskListId == taskListId).toList()
      ..sort((a, b) => a.listOrderIndex.compareTo(b.listOrderIndex));
    List<int>? base = cached.isEmpty ? null : cached.map((t) => t.id).toList();
    final desired = List<int>.of(orderedIds);
    await _queueOrder(key, () async {
      final rows = await _tasks.listForTaskList(taskListId);
      final current = rows.map((t) => t.id).toList();
      if (sameTaskValue(current, desired)) {
        _ingestTasks(rows);
        return;
      }
      if ((base != null && !sameTaskValue(base, current) &&
          !sameTaskValue(_confirmedOrders[key], current)) ||
          current.length != desired.length || !current.toSet().containsAll(desired)) {
        throw TaskOrderConflict(key);
      }
      final saved = await _tasks.reorderInList(taskListId, desired, baseOrder: current);
      _confirmedOrders[key] = desired;
      _ingestTasks(saved);
    }, rebase: () { base = null; });
    await _reloadEmbedsForOpenFiles(notify: notify);
  }

  /// Patch only changed membership fields; never replace the whole view.
  Future<void> reorderViewMemberships(
    List<Map<String, dynamic>> memberships, {bool notify = true, int? source}
  ) async {
    final viewId = source ?? selectedView?.id;
    if (viewId == null) return;
    final key = 'view:$viewId';
    final currentRows = source == null ? viewMemberships : taskViews.rows[source]!;
    final original = {for (final row in currentRows) row.taskId: row.toReplaceJson()};
    const fields = ['section_name', 'section_flag', 'topic_key', 'order_index', 'topic_order_index'];
    final changes = <Map<String, dynamic>>[];
    for (final next in memberships) {
      final previous = original[next['task_id']];
      if (previous == null) throw TaskOrderConflict(key);
      final patch = {for (final field in fields)
        if (!sameTaskValue(previous[field], next[field])) field: next[field]};
      if (patch.isNotEmpty) changes.add({
        'task_id': next['task_id'], 'patch': patch,
        'base': {for (final field in patch.keys) field: previous[field]},
      });
    }
    if (changes.isEmpty) return;
    var allowRebase = false;
    _viewOrderVersions.update(viewId, (v) => v + 1, ifAbsent: () => 1);
    await _queueOrder(key, () async {
      final taskVersions = Map<int, int>.of(_taskCacheVersions);
      final rows = await _views.listMemberships(viewId);
      final current = {for (final row in rows) row.taskId: row.toReplaceJson()};
      final pending = <Map<String, dynamic>>[];
      for (final change in changes) {
        final row = current[change['task_id']];
        if (row == null) throw TaskOrderConflict(key);
        final patch = change['patch'] as Map<String, dynamic>;
        final base = change['base'] as Map<String, dynamic>;
        final own = (_confirmedOrders[key] as Map?)?[change['task_id']] as Map?;
        if (patch.keys.every((f) => sameTaskValue(row[f], patch[f]))) continue;
        if (!allowRebase && patch.keys.any((f) =>
            !sameTaskValue(row[f], base[f]) && !sameTaskValue(row[f], patch[f]) &&
            !(own != null && sameTaskValue(row[f], own[f])))) {
          throw TaskOrderConflict(key);
        }
        pending.add({...change, 'base': {for (final f in patch.keys) f: row[f]}});
      }
      final saved = pending.isEmpty ? rows : await _views.patchMemberships(viewId, pending);
      _confirmedOrders[key] = {for (final row in saved) row.taskId: row.toReplaceJson()};
      _viewOrderVersions.update(viewId, (v) => v + 1, ifAbsent: () => 1);
      if (selectedView?.id == viewId) _applyViewMemberships(saved, taskVersions: taskVersions);
      if (source != null) taskViews.rows[source] = saved;
    }, rebase: () { allowRebase = true; });
    if (notify) notifyInfoChecklistChanged();
  }

  /// Update one view membership's section and/or topic placement.
  Future<void> updateViewTaskPlacement({
    required int taskId,
    String? sectionName,
    String? sectionFlag,
    String? topicKey,
    bool clearSection = false,
    bool clearTopic = false,
    bool notify = true,
  }) async {
    if (selectedView == null) return;
    final memberships = <Map<String, dynamic>>[];
    for (final m in viewMemberships) {
      final isTarget = m.taskId == taskId;
      memberships.add(
        (isTarget
                ? m.copyWith(
                    sectionName: sectionName,
                    sectionFlag: sectionFlag,
                    topicKey: topicKey,
                    clearSection: clearSection,
                    clearTopic: clearTopic,
                  )
                : m)
            .toReplaceJson(),
      );
    }
    await reorderViewMemberships(memberships, notify: notify);
  }

  Future<List<ViewMembership>> loadTaskMemberships(int taskId) async {
    final rows = await _tasks.getTaskMemberships(taskId);
    return rows.map((e) => ViewMembership.fromJson(e)).toList();
  }

  /// A task belongs to at most one view — [viewId] replaces any previous one.
  /// New memberships inherit the task's home topic (topics mode) and the
  /// view's default section when one is set.
  Future<void> setTaskView(int taskId, int? viewId) =>
      setTaskViewPlacement(taskIds: [taskId], viewId: viewId);

  /// Same as [setTaskView] for every id; one notify at the end.
  Future<void> setTaskViews(Iterable<int> taskIds, int? viewId) =>
      setTaskViewPlacement(taskIds: [...taskIds], viewId: viewId);

  /// View + section only. Each task keeps its own topic and home list.
  Future<void> setTaskViewPlacement({
    required List<int> taskIds,
    required int? viewId,
    String? sectionName,
    String? sectionFlag,
    bool uncategorized = false,
    bool sectionChosen = false,
  }) async {
    final ids = <int>{...taskIds};
    if (ids.isEmpty) return;
    final previousIds = <int>{};
    var wrote = false;
    AppView? targetView;
    if (viewId != null) {
      targetView = userViews.where((v) => v.id == viewId).firstOrNull;
    }
    final defaultSection = targetView == null
        ? null
        : ViewLayoutConfig.defaultSection(targetView.layoutConfig);

    for (final taskId in ids) {
      final existing = await loadTaskMemberships(taskId);
      previousIds.addAll(existing.map((m) => m.viewId));
      if (viewId == null) {
        if (existing.isEmpty) continue;
        await _tasks.replaceTaskMemberships(taskId, const []);
        wrote = true;
        continue;
      }
      final keep =
          existing.where((m) => m.viewId == viewId).firstOrNull ??
          existing.firstOrNull;
      final topicKey = ViewLayoutConfig.topicKeyForAssign(
        existingMembershipKey: keep?.topicKey,
        homeTopicKey: homeTopicKeyForTask(taskId),
        homeTopicId: tasksById[taskId]?.topicId,
      );
      String? nextSection = keep?.sectionName;
      String? nextFlag = keep?.sectionFlag;
      if (sectionChosen) {
        nextSection = uncategorized ? null : sectionName;
        nextFlag = uncategorized ? null : sectionFlag;
      } else if (keep == null || keep.viewId != viewId) {
        nextSection = defaultSection?.name;
        nextFlag = defaultSection?.flag;
      }
      await _tasks.replaceTaskMemberships(taskId, [
        {
          'view_id': viewId,
          'section_name': nextSection,
          'order_index': keep?.orderIndex ?? 0,
          'topic_order_index': keep?.topicOrderIndex ?? 0,
          'section_flag': nextFlag,
          'topic_key': topicKey,
        },
      ]);
      previousIds.add(viewId);
      wrote = true;
    }
    if (!wrote) return;
    if (isViewMode &&
        selectedView != null &&
        previousIds.contains(selectedView!.id)) {
      await _refreshViewMemberships();
    }
    notifyListeners();
  }

  String? homeTopicKeyForTask(int taskId) {
    final task = tasksById[taskId];
    if (task == null) return null;
    if (task.topicId != null) return 'topic_${task.topicId}';
    final fromTask = task.topicKey?.trim();
    if (fromTask != null && fromTask.isNotEmpty) return fromTask;
    final listId = task.taskListId;
    if (listId == null) return null;
    for (final entry in embedsByFileId.entries) {
      if (!entry.value.any((e) => e.taskListId == listId)) continue;
      final file = filesById[entry.key];
      if (file != null) return 'topic_${file.topicId}';
    }
    return null;
  }

  /// Topic + list only. Each task keeps its own view and section.
  Future<void> setTaskTopicAndList({
    required List<int> taskIds,
    String? topicKey,
    bool noTopic = false,
    int? taskListId,
    bool noList = false,
  }) async {
    final ids = [...taskIds];
    if (ids.isEmpty) return;
    final nextKey = noTopic ? null : topicKey;

    for (final taskId in ids) {
      final existing = await loadTaskMemberships(taskId);
      if (existing.isEmpty) continue;
      final keep = existing.first;
      await _tasks.replaceTaskMemberships(taskId, [
        {
          'view_id': keep.viewId,
          'section_name': keep.sectionName,
          'order_index': keep.orderIndex,
          'topic_order_index': keep.topicOrderIndex,
          'section_flag': keep.sectionFlag,
          'topic_key': nextKey,
        },
      ]);
    }

    for (final taskId in ids) {
      final current =
          tasksById[taskId] ??
          viewTasks.where((t) => t.id == taskId).firstOrNull;
      if (noList || noTopic) {
        if (current?.taskListId != null) {
          await clearTaskHomeList(taskId);
        }
        continue;
      }
      if (taskListId == null) continue;
      if (current?.taskListId == taskListId) continue;
      await assignViewTaskToList(
        current ?? Task(id: taskId, title: '', status: 'active'),
        taskListId,
      );
    }

    if (isViewMode && selectedView != null) {
      await _refreshViewMemberships();
    }
    notifyListeners();
  }

  /// Apply view → section → topic → list. Prefer the split helpers.
  Future<void> placeViewTasks({
    required List<int> taskIds,
    required int? viewId,
    String? sectionName,
    String? sectionFlag,
    bool uncategorized = false,
    String? topicKey,
    bool noTopic = false,
    int? taskListId,
    bool noList = false,
  }) async {
    await setTaskViewPlacement(
      taskIds: taskIds,
      viewId: viewId,
      sectionName: sectionName,
      sectionFlag: sectionFlag,
      uncategorized: uncategorized,
      sectionChosen: true,
    );
    await setTaskTopicAndList(
      taskIds: taskIds,
      topicKey: topicKey,
      noTopic: noTopic,
      taskListId: taskListId,
      noList: noList,
    );
  }

  Future<void> assignTaskToView(int taskId, int viewId) =>
      setTaskView(taskId, viewId);

  Future<void> removeTaskFromView(int taskId, int viewId) async {
    final existing = await loadTaskMemberships(taskId);
    if (!existing.any((m) => m.viewId == viewId)) return;
    // One-view rule: removing the current view clears membership entirely.
    await setTaskView(taskId, null);
  }

  /// Clears home-list membership (orphan). Used when a view topic change
  /// leaves the original list.
  Future<void> clearTaskHomeList(int taskId) async {
    await _tasks.updateTask(taskId, {'task_list_id': null});
    await _reloadEmbedsForOpenFiles(notify: true);
  }

  void _receiveWindow(BoardData row) {
    final iid = row['information_id'];
    if (_retired || iid == null) return;
    for (final list in embedsByFileId.values) {
      final index = list.indexWhere((e) => e.informationId == iid);
      if (index < 0) continue;
      final embed = list[index];
      if (_keepLocalEmbed(embed)) continue;
      final old = embed.information ?? const <String,dynamic>{};
      if ((old['content_revision'] ?? 0) >= row['content_revision']) continue;
      _infoCacheVersions.update(embed.id, (v) => v+1, ifAbsent: () => 1);
      embedsByFileId[embed.fileId] = [...list]..[index] = embed.copyWith(information: {
        ...old, 'id': iid,
        for (final k in ['title','body','metadata','content_revision']) k:row[k],
      });
      _patchDescriptionPeerBody(embed.id, row['body']);
      notifyInfoChecklistChanged();
      return;
    }
  }

  Future<void> linkInfoToBoard(int boardId, ObjectEmbed embed) async {
    final revision = _embedById(embed.id)?.information?['content_revision'];
    await boards.change('/information-boards/$boardId/windows/from-embed', {
      'embed_id': embed.id,
      if (revision != null) 'base_revision': revision,
    });
  }

  Future<void> _saveInformation(int objectId, int informationId, BoardData data) async {
    final revision = _embedById(objectId)?.information?['content_revision'];
    final saved = await _api.patch('/information/$informationId', {
      ...data, if (revision != null) 'base_revision': revision,
    });
    if (_retired || saved is! BoardData || saved['content_revision'] is! int) return;
    final current = _embedById(objectId);
    if (current != null) {
      final updated = current.copyWith(information: {
        ...?current.information, 'content_revision': saved['content_revision'],
      });
      final list = embedsByFileId[current.fileId];
      if (list != null && list.any((e) => e.id == objectId)) {
        embedsByFileId[current.fileId] = [for (final e in list) e.id == objectId ? updated : e];
      } else {
        _descriptionInfos[objectId] = updated;
      }
    }
    boards.applyDocumentSave(saved);
  }

  Future<void> updateInfoObject(
    ObjectEmbed embed, {
    required String title,
    required String body,
    List<Map<String, dynamic>>? spans,
    List<Map<String, dynamic>>? titleSpans,
    bool notify = false,
  }) async {
    if (embed.informationId == null) return;
    // Patch cache *before* the network round-trip so a remount during drag/drop
    // never re-seeds from stale empty title/body.
    patchInfoObjectCache(
      embed,
      title: title,
      body: body,
      spans: spans,
      titleSpans: titleSpans,
    );
    _patchDescriptionPeerBody(embed.id, body);
    applyOuterTaskMarksFromInfo(infoObjectId: embed.id, body: body);
    return _serializeObjectWrite('info:${embed.id}', () async {
      await _saveInformation(embed.id, embed.informationId!, {
        'title': title,
        'body': body,
        'metadata': {'spans': spans ?? [], 'title_spans': titleSpans ?? []},
      });
      if (notify) {
        await loadEmbedsForFile(embed.fileId);
      }
      _scheduleLaunchSnapshotWrite();
    });
  }

  /// Synchronous in-memory update used by info editors before structural rebuild.
  void patchInfoObjectCache(
    ObjectEmbed embed, {
    required String title,
    required String body,
    List<Map<String, dynamic>>? spans,
    List<Map<String, dynamic>>? titleSpans,
  }) {
    _infoCacheVersions.update(
      embed.id,
      (value) => value + 1,
      ifAbsent: () => 1,
    );
    final list = embedsByFileId[embed.fileId] ?? const <ObjectEmbed>[];
    final i = list.indexWhere((e) => e.id == embed.id);
    final current = i < 0 ? (_descriptionInfos[embed.id] ?? embed) : list[i];
    final prevInfo = current.information ?? const <String, dynamic>{};
    final prevMeta = prevInfo['metadata'];
    final meta = prevMeta is Map
        ? Map<String, dynamic>.from(prevMeta)
        : <String, dynamic>{};
    meta['spans'] = spans ?? [];
    if (titleSpans != null) {
      meta['title_spans'] = titleSpans;
    }
    if (i < 0) {
      _descriptionInfos[embed.id] = current.copyWith(
        information: {
          ...prevInfo,
          'title': title,
          'body': body,
          'metadata': meta,
        },
      );
      return;
    }
    embedsByFileId[embed.fileId] = [
      for (var j = 0; j < list.length; j++)
        j == i
            ? current.copyWith(
                information: {
                  ...prevInfo,
                  'title': title,
                  'body': body,
                  'metadata': meta,
                },
              )
            : list[j],
    ];
  }

  final Map<int, ObjectEmbed> _descriptionInfos = {};
  final Map<int, int> _infoCacheVersions = {};
  final Map<int, int> _taskCacheVersions = {};
  final Set<int> _pendingInfoMarks = {};
  final Map<int, Set<int>> _taskPendingInfoMarks = {};
  final Set<int> _pendingTaskMarks = {};

  bool _keepLocalEmbed(ObjectEmbed embed) =>
      UnsavedEmbedEdits.isDirty(embed.id) ||
      _objectWrites.containsKey('info:${embed.id}') ||
      _pendingInfoMarks.contains(embed.id) ||
      _taskPendingInfoMarks.values.any((ids) => ids.contains(embed.id));

  List<ObjectEmbed> _mergePendingEmbedMarks(
    int fileId,
    List<ObjectEmbed> incoming,
    Map<int, int> infoVersions,
    Map<int, int> taskVersions,
  ) {
    final local = {
      for (final embed in embedsByFileId[fileId] ?? <ObjectEmbed>[])
        embed.id: embed,
    };
    return [
      for (final embed in incoming)
        if (local[embed.id] != null &&
            (_keepLocalEmbed(local[embed.id]!) ||
                _infoCacheVersions[embed.id] != infoVersions[embed.id]))
          local[embed.id]!
        else if (embed.tasks != null)
          embed.copyWith(
            tasks: [
              for (final task in embed.tasks!)
                (isTaskWritePending(task.id) ||
                        _taskCacheVersions[task.id] != taskVersions[task.id])
                    ? (tasksById[task.id] ?? task)
                    : task,
            ],
          )
        else
          embed,
    ];
  }

  /// Pointer actions may refresh task marks without rebuilding the editor on keys.
  void notifyInfoChecklistChanged() {
    runWhenKeyboardIdle(() {
      if (!_retired) notifyListeners();
    });
  }

  ObjectEmbed? _embedById(int objectId) {
    for (final list in embedsByFileId.values) {
      for (final embed in list) {
        if (embed.id == objectId) return embed;
      }
    }
    return _descriptionInfos[objectId];
  }

  int? _infoObjectIdFromLink(Map<String, dynamic> link) {
    final target = link['target_id'];
    if (target is int) return target;
    final peer = link['peer'];
    if (peer is Map && peer['id'] is int) return peer['id'] as int;
    return null;
  }

  bool _taskDescribesInfo(Task task, int infoObjectId) {
    for (final link in task.descriptionLinks) {
      if (_infoObjectIdFromLink(link) == infoObjectId) return true;
    }
    return false;
  }

  /// Unanimous inner checkboxes update connected outer tasks in cache only.
  void applyOuterTaskMarksFromInfo({
    required int infoObjectId,
    required String body,
  }) {
    final verdict = innerTasksUnanimous(body);
    if (verdict == null) return;
    for (final task in tasksById.values.toList()) {
      if (!_taskDescribesInfo(task, infoObjectId)) continue;
      if (!task.isActive && !task.isDone) continue;
      if (verdict && !task.isDone) {
        _patchCachedTask(task.id, status: 'done');
      } else if (!verdict && task.isDone) {
        _patchCachedTask(task.id, status: 'active');
      }
    }
  }

  /// Mirror outer marks locally; the task endpoint persists the inner marks.
  Future<void> applyInnerTasksFromOuter(Task task) async {
    if (!task.isActive && !task.isDone) return;
    for (final link in task.descriptionLinks) {
      final objectId = _infoObjectIdFromLink(link);
      if (objectId == null) continue;
      final embed = _embedById(objectId);
      if (embed == null) {
        final peer = link['peer'];
        if (peer is Map && peer['body'] is String) {
          _patchDescriptionPeerBody(
            objectId,
            setAllInnerTasks(peer['body'] as String, done: task.isDone),
          );
        }
        continue;
      }
      if (embed.type != 'info') continue;
      if (UnsavedEmbedEdits.isDirty(embed.id)) continue;
      final info = embed.information ?? const <String, dynamic>{};
      final title = info['title'] as String? ?? '';
      final body = info['body'] as String? ?? '';
      final next = setAllInnerTasks(body, done: task.isDone);
      if (next == body) continue;
      final meta = info['metadata'];
      final spans = meta is Map && meta['spans'] is List
          ? [
              for (final s in meta['spans'])
                if (s is Map) Map<String, dynamic>.from(s),
            ]
          : <Map<String, dynamic>>[];
      // `setAllInnerTasks` rewrites each checkbox line from its parsed parts,
      // which shortens a legacy `- [ ] ` line to `☐ ` — remap so connected
      // spans after it don't drift onto the wrong text.
      final remappedSpans = remapSpansForTextEdit(spans, body, next);
      final titleSpans = meta is Map && meta['title_spans'] is List
          ? [
              for (final s in meta['title_spans'])
                if (s is Map) Map<String, dynamic>.from(s),
            ]
          : <Map<String, dynamic>>[];
      patchInfoObjectCache(
        embed,
        title: title,
        body: next,
        spans: remappedSpans,
        titleSpans: titleSpans,
      );
      _patchDescriptionPeerBody(objectId, next);
    }
  }

  /// Toggle one inner checkbox on a description-linked info (bubble / modal).
  Future<String?> toggleInnerTaskOnInfo({
    required int infoObjectId,
    required String body,
    required int markOffset,
  }) async {
    final requested = parseInnerTaskLines(body);
    final index = requested.indexWhere(
      (item) => markOffset >= item.markStart && markOffset < item.markEnd,
    );
    if (index < 0) return null;
    // Flush an open info's draft before reading its body. Never overwrite typing
    // with the older text captured when the hover bubble opened.
    await EditorSaveRegistry.flushObject(infoObjectId);
    String? result;
    await _serializeObjectWrite(
      'checklist-marks',
      () => _serializeObjectWrite('info:$infoObjectId', () async {
        final embed =
            embedsByFileId.values
                .expand((list) => list)
                .where((e) => e.id == infoObjectId)
                .firstOrNull ??
            await _objects.getObject(infoObjectId);
        if (embed.type != 'info' || embed.informationId == null) return;
        if (UnsavedEmbedEdits.isDirty(infoObjectId)) return;
        final info = embed.information ?? const <String, dynamic>{};
        final currentBody = info['body'] as String? ?? '';
        final items = parseInnerTaskLines(currentBody);
        // Offsets can change after legacy normalization. Match by position and
        // text, and refuse a stale preview if its checklist structure changed.
        if (items.length != requested.length ||
            !List.generate(
              items.length,
              (i) => items[i].title == requested[i].title,
            ).every((same) => same)) {
          return;
        }
        final item = items[index];
        final done = !requested[index].done;
        final next = item.done == done
            ? currentBody
            : toggleInnerTaskAt(currentBody, item.markStart)!;
        final title = info['title'] as String? ?? '';
        final rawMeta = info['metadata'];
        final metadata = rawMeta is Map
            ? Map<String, dynamic>.from(rawMeta)
            : <String, dynamic>{};
        final spans = <Map<String, dynamic>>[
          for (final span in (metadata['spans'] as List? ?? const []))
            if (span is Map) Map<String, dynamic>.from(span),
        ];
        final remapped = remapSpansForTextEdit(spans, currentBody, next);
        final titleSpans = <Map<String, dynamic>>[
          for (final span in (metadata['title_spans'] as List? ?? const []))
            if (span is Map) Map<String, dynamic>.from(span),
        ];
        final outerStatuses = {
          for (final task in tasksById.values)
            if (_taskDescribesInfo(task, infoObjectId)) task.id: task.status,
        };
        _pendingInfoMarks.add(infoObjectId);
        _pendingTaskMarks.addAll(outerStatuses.keys);
        patchInfoObjectCache(
          embed,
          title: title,
          body: next,
          spans: remapped,
          titleSpans: titleSpans,
        );
        _patchDescriptionPeerBody(infoObjectId, next);
        applyOuterTaskMarksFromInfo(infoObjectId: infoObjectId, body: next);
        notifyInfoChecklistChanged();
        try {
          await _saveInformation(embed.id, embed.informationId!, {
            'body': next,
            'metadata': {...metadata, 'spans': remapped},
          });
          result = next;
          _scheduleLaunchSnapshotWrite();
        } catch (e) {
          if (!UnsavedEmbedEdits.isDirty(infoObjectId)) {
            patchInfoObjectCache(
              embed,
              title: title,
              body: currentBody,
              spans: spans,
              titleSpans: titleSpans,
            );
            _patchDescriptionPeerBody(infoObjectId, currentBody);
            for (final entry in outerStatuses.entries) {
              _patchCachedTask(entry.key, status: entry.value);
            }
          }
          error = e.toString();
          notifyInfoChecklistChanged();
          rethrow;
        } finally {
          _pendingInfoMarks.remove(infoObjectId);
          _pendingTaskMarks.removeAll(outerStatuses.keys);
        }
      }),
    );
    return result;
  }

  void _restorePendingDescriptionBodies({
    Map<int, int> infoVersions = const {},
  }) {
    for (final id in {
      ..._pendingInfoMarks,
      for (final ids in _taskPendingInfoMarks.values) ...ids,
      for (final entry in _infoCacheVersions.entries)
        if (entry.value != infoVersions[entry.key]) entry.key,
    }) {
      final body = _embedById(id)?.information?['body'];
      if (body is String) _patchDescriptionPeerBody(id, body);
    }
  }

  void _patchDescriptionPeerBody(int infoObjectId, String body) {
    for (final entry in descriptionLinksByFileId.entries) {
      var changed = false;
      final next = <Map<String, dynamic>>[];
      for (final link in entry.value) {
        final peer = link['peer'];
        if (peer is Map && peer['id'] == infoObjectId) {
          next.add({
            ...link,
            'peer': {...Map<String, dynamic>.from(peer), 'body': body},
          });
          changed = true;
        } else {
          next.add(link);
        }
      }
      if (changed) descriptionLinksByFileId[entry.key] = next;
    }
    for (final task in tasksById.values.toList()) {
      if (task.descriptionLinks.isEmpty) continue;
      var changed = false;
      final nextLinks = <Map<String, dynamic>>[];
      for (final link in task.descriptionLinks) {
        final peer = link['peer'];
        if (peer is Map && peer['id'] == infoObjectId) {
          nextLinks.add({
            ...link,
            'peer': {...Map<String, dynamic>.from(peer), 'body': body},
          });
          changed = true;
        } else {
          nextLinks.add(link);
        }
      }
      if (changed) {
        _patchCachedTask(task.id, descriptionLinks: nextLinks);
      }
    }
  }

  Future<void> addInfoLink(
    ObjectEmbed embed,
    String targetType,
    int targetId,
  ) async {
    await addRelatedObjectLink(embed, targetObjectId: targetId);
  }

  Future<void> toggleTaskStatus(Task task, {bool notify = true}) async {
    final current = hydrateTask(task);
    if (!current.canToggleMark) return;
    await _saveQueue(current).edit({'status': current.isDone ? 'active' : 'done'});
    if (notify) notifyInfoChecklistChanged();
  }

  Future<void> setTaskActive(Task task, bool active) async {
    await _saveQueue(hydrateTask(task)).edit({
      'status': active ? 'active' : 'inactive',
      if (task.isPending) 'due_date': null,
    });
    if (isViewMode && selectedView != null) await _refreshViewMemberships();
    await _reloadEmbedsForOpenFiles(notify: true);
  }

  Future<void> setTasksPending(
    List<int> taskIds, {
    required DateTime activateOn,
  }) async {
    final day = DateTime(activateOn.year, activateOn.month, activateOn.day);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final iso =
        '${day.year.toString().padLeft(4, '0')}-'
        '${day.month.toString().padLeft(2, '0')}-'
        '${day.day.toString().padLeft(2, '0')}';
    final status = day.isAfter(today) ? 'pending' : 'active';
    for (final id in taskIds) {
      final task = tasksById[id] ?? Task.fromJson(
          Map<String, dynamic>.from(await _api.get('/tasks/$id') as Map));
      await _saveQueue(task).edit({
        'status': status,
        'due_date': '${iso}T00:00:00',
      });
    }
    if (isViewMode && selectedView != null) {
      await _refreshViewMemberships();
    }
    await _reloadEmbedsForOpenFiles(notify: true);
  }

  /// Place [task] at [insertIndexInZone] in the Active/Done zone of its list.
  Future<void> moveTaskInListZone({
    required Task task, required bool targetDone,
    required int insertIndexInZone, bool notify = true,
  }) async {
    final listId = task.taskListId;
    if (listId == null) return;
    final current = hydrateTask(task);
    final zones = TaskZones.fromTasks(tasksById.values.where((t) => t.taskListId == listId));
    final desired = zones.moved(taskId: task.id, targetDone: targetDone,
        indexInZone: insertIndexInZone).orderedIds;
    if (current.isDone != targetDone) {
      await _saveQueue(current).edit({'status': targetDone ? 'done' : 'active'});
    }
    await reorderTasksInList(listId, desired, notify: notify);
  }

  Future<void> updateTaskTitle(
    Task task, String title, {
    List<Map<String, dynamic>>? titleSpans, bool notify = false,
  }) async {
    await _saveQueue(task).edit({
      'title': title, if (titleSpans != null) 'title_spans': titleSpans,
    });
    if (notify) notifyInfoChecklistChanged();
  }

  Task? taskById(int id) => tasksById[id];

  Task hydrateTask(Task task) => tasksById[task.id] ?? task;

  Task? taskForMembership(ViewMembership membership) {
    final id = membership.taskId;
    if (id != null) {
      final cached = tasksById[id];
      if (cached != null) return cached;
    }
    if (membership.task != null) return Task.fromJson(membership.task!);
    return null;
  }

  void _ingestTask(Task task) {
    final current = tasksById[task.id];
    if (current != null && task.revision < current.revision) return;
    _taskSaves[task.id]?.observe(task);
    tasksById[task.id] = task;
  }

  void _ingestTasks(Iterable<Task> tasks) {
    for (final task in tasks) {
      if (!isTaskWritePending(task.id)) _ingestTask(task);
    }
  }

  void _dropCachedTask(int taskId) {
    _taskSaves.remove(taskId);
    tasksById.remove(taskId);
  }

  void _ingestMembershipTasks({Map<int, int>? taskVersions}) {
    for (final membership in viewMemberships) {
      if (membership.task == null) continue;
      final task = Task.fromJson(membership.task!);
      if (!isTaskWritePending(task.id) &&
          (taskVersions == null || taskVersions[task.id] == _taskCacheVersions[task.id])) {
        _ingestTask(task);
      }
    }
  }

  void _applyViewMemberships(List<ViewMembership> rows, {Map<int, int>? taskVersions}) {
    if (selectedView == null || rows.any((row) => row.viewId != selectedView!.id)) return;
    viewMemberships = rows;
    _ingestMembershipTasks(taskVersions: taskVersions);
  }

  Future<void> _refreshViewMemberships() async {
    final id = selectedView?.id;
    if (id == null) return;
    final versions = Map<int, int>.of(_taskCacheVersions);
    final orderVersion = _viewOrderVersions[id];
    final rows = await _views.listMemberships(id);
    if (_retired || selectedView?.id != id ||
        orderVersion != _viewOrderVersions[id] || _pendingOrders.containsKey('view:$id')) return;
    _applyViewMemberships(rows, taskVersions: versions);
  }

  void _patchCachedTask(
    int taskId, {
    int? revision,
    bool clearDueDate = false,
    String? title,
    String? status,
    String? dueDate,
    List<Map<String, dynamic>>? descriptionLinks,
    List<Map<String, dynamic>>? titleSpans,
    int? taskListId,
    String? taskListTitle,
  }) {
    _taskCacheVersions.update(taskId, (value) => value + 1, ifAbsent: () => 1);
    final prev = tasksById[taskId];
    final next =
        (prev ??
                Task(
                  id: taskId,
                  title: title ?? '',
                  status: status ?? 'active',
                ))
            .copyWith(
              revision: revision,
              clearDueDate: clearDueDate,
              title: title,
              status: status,
              dueDate: dueDate,
              descriptionLinks: descriptionLinks,
              titleSpans: titleSpans,
              taskListId: taskListId,
              taskListTitle: taskListTitle,
            );
    tasksById[taskId] = next;
    for (final entry in embedsByFileId.entries.toList()) {
      final embeds = entry.value;
      var changed = false;
      final patched = <ObjectEmbed>[];
      for (final embed in embeds) {
        final tasks = embed.tasks;
        if (tasks == null) {
          patched.add(embed);
          continue;
        }
        var taskChanged = false;
        final newTasks = <Task>[];
        for (final t in tasks) {
          if (t.id == taskId) {
            newTasks.add(hydrateTask(t));
            taskChanged = true;
          } else {
            newTasks.add(t);
          }
        }
        if (taskChanged) {
          changed = true;
          patched.add(embed.copyWith(tasks: newTasks));
        } else {
          patched.add(embed);
        }
      }
      if (changed) embedsByFileId[entry.key] = patched;
    }
    viewMemberships = [
      for (final m in viewMemberships)
        if (m.taskId == taskId && m.task != null)
          m.copyWith(
            task: {
              ...m.task!,
              if (title != null) 'title': title,
              if (status != null) 'status': status,
              if (taskListId != null) 'task_list_id': taskListId,
              if (taskListTitle != null) 'task_list_title': taskListTitle,
              if (descriptionLinks != null)
                'description_links': descriptionLinks,
            },
          )
        else
          m,
    ];
  }

  Future<void> deleteTask(Task task, {bool notify = true}) async {
    await _taskSaves[task.id]?.flush();
    try {
      await _tasks.deleteTask(task.id);
    } on ApiException catch (e) {
      // Already gone (empty Backspace can fire twice; object cascade
      // also deletes remaining tasks).
      if (e.statusCode != 404) rethrow;
    }
    _dropCachedTask(task.id);
    if (selectedView != null) {
      await _refreshViewMemberships();
    }
    await _reloadEmbedsForOpenFiles(notify: notify);
  }

  /// Create a task and membership in the open view (after optional sibling).
  ///
  /// Defaults to an orphan (`task_list_id` null). Pass [taskListId] only when
  /// placing into a home list that already appears in the same frame.
  Future<Task> createTaskInView({
    String title = '',
    String? creationKey,
    String status = 'active',
    int? afterTaskId,
    int? taskListId,
    String? sectionName,
    String? sectionFlag,
    String? topicKey,
    int? source,
    bool notify = true,
  }) async {
    if (selectedView == null && source == null) throw StateError('No view selected');
    final task = await _views.createTaskInView(
      source ?? selectedView!.id,
      title: title,
      creationKey: creationKey,
      status: status,
      afterTaskId: afterTaskId,
      taskListId: taskListId,
      sectionName: sectionName,
      sectionFlag: sectionFlag,
      topicKey: topicKey,
    );
    _ingestTask(task);
    await _refreshViewMemberships();
    await _reloadEmbedsForOpenFiles(notify: notify);
    return task;
  }

  Future<void> updateTaskListTitle(
    int taskListId,
    String title, {
    bool notify = false,
  }) async {
    return _serializeObjectWrite('list:$taskListId', () async {
      await _api.patch('/task-lists/$taskListId', {'title': title});
      for (final entry in embedsByFileId.entries.toList()) {
        final embeds = entry.value;
        embedsByFileId[entry.key] = [
          for (final e in embeds)
            e.taskListId == taskListId ? e.copyWith(taskListTitle: title) : e,
        ];
      }
      for (final task in tasksById.values.toList()) {
        if (task.taskListId == taskListId) {
          _patchCachedTask(task.id, taskListTitle: title);
        }
      }
      if (notify) notifyListeners();
    });
  }

  /// Place an orphan (or any) view task into a home list.
  Future<void> assignViewTaskToList(Task task, int taskListId) async {
    await _tasks.moveToListZone(
      taskId: task.id,
      targetTaskListId: taskListId,
      insertIndexInZone: 0,
      targetDone: task.isDone,
    );
    await _reloadEmbedsForOpenFiles(notify: true);
  }

  Future<void> refreshTraySource(int id) => _reloadEmbedsForOpenFiles(source: id);

  Future<void> _reloadEmbedsForOpenFiles({bool notify = true, int? source}) async {
    for (final file in _openCanvasFiles) {
      await loadEmbedsForFile(file.id, notify: false);
    }
    if (isViewMode && selectedView != null) {
      await _refreshViewMemberships();
    }
    if (presentation.mode == TopicMode.tasksNow || presentation.mode == TopicMode.taskView) {
      await taskViews.refresh(only: source);
    }
    if (notify) notifyListeners();
  }

  /// Reload open-file embeds and the selected view's memberships.
  Future<void> refreshOpenTaskSurfaces({bool notify = true}) =>
      _reloadEmbedsForOpenFiles(notify: notify);

  /// Writes the topic's file order. The layout then decides how far down that
  /// order the screen reaches. Order is shared; `file_layout` is desktop-only
  /// and is not written here.
  ///
  /// Visiting files on Home are not Home's files — their `order_index` on the
  /// source topic is left alone. The mixed canvas order is shared on the
  /// workspace (`home_canvas_file_ids`).
  Future<String?> reorderTopicFiles(
    Topic topic, {
    required List<AppFile> ordered,
  }) async {
    try {
      final order = ordered.map((file) => file.id).toList(growable: false);
      if (topic.isMain) {
        _applyHomeVisitLayout(_currentHomeVisitLayout.reorder(order));
        await _persistBroughtFileLayout(
          send: true,
          reorder: true,
          ownedFileOrder: [
            for (final file in ordered)
              if (file.topicId == topic.id) file.id,
          ],
        );
      } else {
        await _topicOrderWriters
            .putIfAbsent(topic.id, () => _files.topicOrderWriter(topic.id))
            .submit(order);
      }
      await _refreshTopicFiles(topic);
      presentation.anchor = null;
      notifyListeners();
      return null;
    } catch (failure) {
      return failure.toString();
    }
  }

  Future<List<AppFile>> loadBringFilePreviews(List<AppFile> files) async =>
      files;

  Future<List<BrowseFileEntry>> loadBringFileCatalog() async {
    final files = await _files.listAllFiles();
    return buildBringFileCatalog(
      topics: allTopics,
      files: files,
      mainTopic: allTopics.where((t) => t.isMain).firstOrNull,
      excludeFileIds: {for (final id in _broughtFileIds) id},
    );
  }

  Future<void> setBroughtFile(BrowseFileEntry entry) => _bringFile(entry);

  Future<void> placeBroughtFile(BrowseFileEntry entry, int targetId) =>
      _bringFile(entry, targetId: targetId);

  Future<void> _bringFile(BrowseFileEntry entry, {int? targetId}) async {
    if (targetId != null) await _flushEditors();
    final live = await _files.getFile(entry.file.id);
    _putFile(live);
    final topic =
        allTopics.where((t) => t.id == live.topicId).firstOrNull ?? entry.topic;
    final home = allTopics.where((t) => t.isMain).firstOrNull;
    final homeFiles = home != null && selectedDetail?.topic.id == home.id
        ? selectedDetail!.files
        : const <AppFile>[];
    final canvas = home == null
        ? <AppFile>[live]
        : orderedFilesFor(home, homeFiles);
    if (targetId != null && (home == null || selectedDetail?.topic.id != home.id ||
        isBroughtFile(live.id) || live.topicId == home.id ||
        !canvas.any((file) => file.id == targetId))) {
      throw StateError(strings['orderChanged']);
    }
    final layout = _currentHomeVisitLayout.addVisit(live.id,
        canvas.map((file) => file.id), targetId: targetId);
    if (targetId == null) {
      presentation.anchor = null;
    } else if (presentation.anchor == targetId) {
      presentation.anchor = live.id;
    }
    _homeVisitSessionOps.add(HomeVisitOp.add(live.id));
    _applyHomeVisitLayout(layout);
    broughtTopics
      ..removeWhere((id, _) => id == live.id)
      ..[live.id] = topic;
    final saving = _persistBroughtFileLayout(send: true, reorder: targetId != null);
    await loadEmbedsForFile(live.id, notify: false);
    await whenKeyboardIdle();
    if (!_retired) notifyListeners();
    await saving;
  }

  Future<void> dismissBroughtFile(int fileId) async {
    if (presentation.browsing) {
      await _flushEditors();
      if (!presentation.browsing || !isBroughtFile(fileId)) return;
    }
    final home = allTopics.where((t) => t.isMain).firstOrNull;
    final homeFiles = home != null && selectedDetail?.topic.id == home.id
        ? selectedDetail!.files
        : const <AppFile>[];
    final canvas = home == null
        ? broughtFiles
        : orderedFilesFor(home, homeFiles);
    if (presentation.browsing && home != null && presentation.topicId == home.id) {
      final layout = layoutFor(home);
      final start = presentation.start(canvas, layout);
      final remaining = canvas.where((f) => f.id != fileId).toList();
      final visible = shownFileCount(layout, remaining.length);
      final offset = effectiveLayoutId(layout, remaining.length) == FileLayouts.hero ? 1 : 0;
      if (remaining.isEmpty) {
        presentation.reset();
      } else {
        presentation.anchor = remaining[start.clamp(offset, remaining.length - visible + offset)].id;
      }
    }
    _homeVisitSessionOps.add(HomeVisitOp.remove(fileId));
    _applyHomeVisitLayout(
      _currentHomeVisitLayout.removeVisit(fileId, canvas.map((file) => file.id)),
    );
    broughtTopics.remove(fileId);
    final saving = _persistBroughtFileLayout(send: true);
    await whenKeyboardIdle();
    if (!_retired) notifyListeners();
    await saving;
  }

  BroughtFileLayout get _currentHomeVisitLayout => BroughtFileLayout(
    visitIds: _broughtFileIds,
    order: homeCanvasOrderIds,
  );

  void _applyHomeVisitLayout(BroughtFileLayout layout) {
    _broughtFileIds = layout.visitIds;
    homeCanvasOrderIds = layout.order;
  }

  Future<void> _persistBroughtFileLayout({
    bool send = false,
    bool reorder = false,
    List<int>? ownedFileOrder,
  }) async {
    final id = workspaceId;
    if (id == null) return;
    if (send) _homeVisitGeneration++;
    if (reorder) _homeReorderToken = Object();
    if (ownedFileOrder != null) _homeOwnedFileOrder = ownedFileOrder;
    final layout = BroughtFileLayout(
      visitIds: List<int>.from(_broughtFileIds),
      order: List<int>.from(homeCanvasOrderIds),
    );
    final write = send
        ? _submitHomeLayout(
            id,
            HomeVisitEdit(
              fileIds: layout.visitIds,
              canvasOrder: layout.order,
              ops: _homeVisitSessionOps,
              reorder: _homeReorderToken != null,
              reorderToken: _homeReorderToken,
              ownedFileOrder: _homeOwnedFileOrder,
            ),
            reportFailure: ownedFileOrder != null,
          )
        : null;
    await Future.wait([
      broughtFileStore.save(id, layout),
      if (write != null) write,
    ]);
    _scheduleLaunchSnapshotWrite();
  }

  VersionedWriteQueue<HomeVisitEdit> _homeVisitWriter(int id) =>
      _homeVisitWriters.putIfAbsent(
        id,
        () => _homeVisits.writerFor(
          id,
          (sent) {
            if (_retired || workspaceId != id) return;
            _homeVisitSessionOps.removeWhere(sent.ops.contains);
            if (identical(_homeReorderToken, sent.reorderToken)) {
              _homeReorderToken = null;
              _homeOwnedFileOrder = null;
            }
          },
          onRejected: (sent, rejection) {
            if (_retired || workspaceId != id) return;
            _homeVisitSessionOps.removeWhere(sent.ops.contains);
            if (identical(_homeReorderToken, sent.reorderToken)) {
              _homeReorderToken = null;
              _homeOwnedFileOrder = null;
            }
            error = rejection.message;
            runWhenKeyboardIdle(() {
              if (!_retired && workspaceId == id) notifyListeners();
            });
          },
          isPending: _homeVisitSessionOps.contains,
          isReorderPending: (token) => identical(_homeReorderToken, token),
        ),
      );

  Future<void> _submitHomeLayout(
    int id,
    HomeVisitEdit edit, {
    bool reportFailure = false,
  }) async {
    try {
      await _homeVisitWriter(id).submit(edit);
    } catch (_) {
      if (reportFailure) rethrow;
      // The queue retains uncertain writes for the next Home refresh.
    }
  }

  Future<HomeVisitsPayload?> _fetchHomeVisits() async {
    final id = workspaceId;
    if (id == null) return null;
    final writer = _homeVisitWriter(id);
    final generation = _homeVisitGeneration;
    try {
      await writer.flush();
      final payload = await _homeVisits.listHomeVisits(workspaceId: id);
      if (_retired || workspaceId != id || writer.hasPending ||
          generation != _homeVisitGeneration ||
          payload.revision < (writer.revision ?? 0)) {
        return null;
      }
      writer.observeRevision(payload.revision);
      return payload;
    } catch (_) {
      return null;
    }
  }

  void _ackHomeVisitOps(List<int> serverIds) {
    final pending = List<HomeVisitOp>.from(_homeVisitSessionOps);
    _homeVisitSessionOps
      ..clear()
      ..addAll(ackHomeVisitOps(serverIds, pending));
  }

  void _applyServerVisitIds(List<int> serverIds, {List<int>? serverCanvas}) {
    final previous = List<int>.from(_broughtFileIds);
    _ackHomeVisitOps(serverIds);
    final next = applyHomeVisitOps(serverIds, _homeVisitSessionOps);
    _broughtFileIds = next;
    if (next.isEmpty) {
      homeCanvasOrderIds = [];
      return;
    }
    final previousVisits = {for (final id in previous) id};
    final added = [
      for (final id in next)
        if (!previous.contains(id)) id,
    ];
    final merged = mergeHomeCanvasOrder(
      serverOrder: serverCanvas,
      pendingOps: _homeVisitSessionOps,
      fallback: [...added, ...homeCanvasOrderIds],
    );
    final kept = <int>[];
    final seen = <int>{};
    for (final id in merged) {
      if (!seen.add(id)) continue;
      if (next.contains(id) || !previousVisits.contains(id)) kept.add(id);
    }
    for (final id in next) {
      if (seen.add(id)) kept.insert(0, id);
    }
    homeCanvasOrderIds = kept;
  }

  Future<void> _restoreBroughtFile() async {
    final id = workspaceId;
    if (id == null) return;
    final stored = await broughtFileStore.load(id);
    final payload = await _fetchHomeVisits();
    final serverIds = payload?.fileIds;
    if (serverIds != null) _ackHomeVisitOps(serverIds);
    final visitIds = mergeHomeVisitIds(
      serverIds: serverIds,
      pendingOps: _homeVisitSessionOps,
      fallback: serverIds == null ? stored.visitIds : const [],
    );
    if (visitIds.isEmpty) {
      _broughtFileIds = [];
      broughtTopics.clear();
      homeCanvasOrderIds = [];
      if (serverIds != null) await _persistBroughtFileLayout();
      return;
    }
    final home = allTopics.where((t) => t.isMain).firstOrNull;
    final byId = <int, AppFile>{};
    final nextTopics = <int, Topic>{};
    for (final fileId in visitIds) {
      try {
        final file = await _files.getFile(fileId);
        final topic = allTopics.where((t) => t.id == file.topicId).firstOrNull;
        if (file.isArchived ||
            topic == null ||
            topic.isArchived ||
            topic.isMain ||
            (home != null && file.topicId == home.id)) {
          continue;
        }
        _rememberFile(_mergeInboundFile(file));
        byId[file.id] = filesById[file.id]!;
        nextTopics[file.id] = topic;
        await _loadEmbedsForFileMergingDirty(file.id);
      } catch (_) {
        continue;
      }
    }
    final homeFiles = home == null
        ? const <AppFile>[]
        : selectedDetail?.topic.id == home.id
        ? selectedDetail!.files
        : await _files.listFilesForTopic(home.id);
    for (final file in homeFiles) {
      _rememberFile(file);
    }
    final visits = [
      for (final fileId in visitIds)
        if (byId[fileId] != null) byId[fileId]!,
    ];
    final canvas = mergeHomeCanvasFiles(
      homeFiles: homeFiles,
      visits: visits,
      storedOrder: mergeHomeCanvasOrder(
        serverOrder: payload?.canvasOrder,
        pendingOps: _homeVisitSessionOps,
        fallback: stored.order,
      ),
    );
    _broughtFileIds = [
      for (final file in canvas)
        if (byId.containsKey(file.id)) file.id,
    ];
    broughtTopics
      ..clear()
      ..addAll(nextTopics);
    homeCanvasOrderIds = _broughtFileIds.isEmpty
        ? const []
        : [for (final file in canvas) file.id];
    if (serverIds != null) {
      final seed = payload!.canvasOrder.isEmpty && homeCanvasOrderIds.isNotEmpty;
      await _persistBroughtFileLayout(send: seed, reorder: seed);
    }
  }

  static bool _sameIds(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static bool _sameFilePlacement(List<AppFile> a, List<AppFile> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id ||
          a[i].orderIndex != b[i].orderIndex ||
          a[i].name != b[i].name) {
        return false;
      }
    }
    return true;
  }

  Future<void> _hydrateVisitFile(int fileId) async {
    try {
      final file = await _files.getFile(fileId);
      final topic = allTopics.where((t) => t.id == file.topicId).firstOrNull;
      if (file.isArchived ||
          topic == null ||
          topic.isArchived ||
          topic.isMain) {
        _broughtFileIds = [
          for (final id in _broughtFileIds)
            if (id != fileId) id,
        ];
        broughtTopics.remove(fileId);
        return;
      }
      _rememberFile(_mergeInboundFile(file));
      broughtTopics[file.id] = topic;
      await _loadEmbedsForFileMergingDirty(file.id);
    } catch (_) {
      _broughtFileIds = [
        for (final id in _broughtFileIds)
          if (id != fileId) id,
      ];
      broughtTopics.remove(fileId);
    }
  }

  List<Task> get viewTasks {
    return [
      for (final m in viewMemberships)
        if (taskForMembership(m) case final task?) task,
    ];
  }

  List<ViewSectionDef> sectionsForSelectedView([AppView? source]) {
    final view = source ?? selectedView;
    if (view == null) return const [];
    final defined = ViewLayoutConfig.sections(view.layoutConfig);
    final known = {for (final s in defined) s.name};
    final extras = <ViewSectionDef>[];
    var order = defined.length;
    final members = source == null ? viewMemberships : taskViews.rows[source.id] ?? <ViewMembership>[];
    for (final m in members) {
      final name = m.sectionName?.trim();
      if (name == null || name.isEmpty || known.contains(name)) continue;
      known.add(name);
      extras.add(
        ViewSectionDef(name: name, flag: m.sectionFlag, orderIndex: order++),
      );
    }
    return [...defined, ...extras];
  }

  /// Legacy helper — section names only.
  List<String> sectionsForViewType(String viewType) => [
    for (final s in sectionsForSelectedView()) s.name,
  ];

  Future<void> setViewDisplayMode(ViewDisplayMode mode) async {
    if (mode == ViewDisplayMode.flat) mode = ViewDisplayMode.bySection;
    viewDisplayMode = mode;
    if (selectedView != null) {
      final next = ViewLayoutConfig.withDisplayMode(
        selectedView!.layoutConfig,
        mode == ViewDisplayMode.byTopic
            ? ViewLayoutConfig.modeByTopic
            : ViewLayoutConfig.modeBySection,
      );
      await _persistViewLayout(next);
    }
    notifyListeners();
  }

  Future<void> createViewSection(
    String viewType,
    String name, {
    String? flag,
    String? colorHex,
    String? key,
    String? cadence,
    bool isDefault = false,
  }) async {
    final trimmed = name.trim();
    if (selectedView == null || trimmed.isEmpty) return;
    final sections = [...sectionsForSelectedView()];
    if (sections.any((s) => s.name == trimmed)) return;
    sections.add(
      ViewSectionDef(
        name: trimmed,
        key: key,
        flag: flag,
        colorHex: colorHex,
        orderIndex: sections.length,
        cadence:
            cadence ?? ViewLayoutConfig.cadence(selectedView!.layoutConfig),
        isDefault: isDefault,
      ),
    );
    final next = isDefault
        ? ViewLayoutConfig.withSingleDefault(sections, defaultName: trimmed)
        : sections;
    await _persistViewLayout(
      ViewLayoutConfig.withSections(selectedView!.layoutConfig, next),
    );
    await loadAutomations();
    notifyListeners();
  }

  Future<void> updateViewSection({
    required String oldName,
    required ViewSectionDef next,
  }) async {
    final view = selectedView;
    if (view == null) return;
    final originalMemberships = List<ViewMembership>.of(viewMemberships);
    final sections = [
      for (final s in sectionsForSelectedView())
        s.name == oldName
            ? next
            : (next.isDefault ? s.copyWith(isDefault: false) : s),
    ];
    await _persistViewLayout(
      ViewLayoutConfig.withSections(view.layoutConfig, sections),
    );

    final flag = next.flag;
    final memberships = [
      for (final m in originalMemberships)
        {
          ...m.toReplaceJson(),
          'section_name': m.sectionName == oldName ? next.name : m.sectionName,
          'section_flag': m.sectionName == oldName || m.sectionName == next.name
              ? flag
              : m.sectionFlag,
        },
    ];
    final rows = await _views.replaceMemberships(view.id, memberships);
    if (selectedView?.id == view.id) _applyViewMemberships(rows);
    await loadAutomations();
    notifyListeners();
  }

  Future<void> deleteViewSection(String section) async {
    final view = selectedView;
    if (view == null) return;
    final originalMemberships = List<ViewMembership>.of(viewMemberships);
    final sections = [
      for (final s in sectionsForSelectedView())
        if (s.name != section) s,
    ];
    final removedKey = 'section:$section';
    final order = [
      for (final key in ViewLayoutConfig.sectionOrder(
        view.layoutConfig,
      ))
        if (key != removedKey) key,
    ];
    var layout = ViewLayoutConfig.withSections(
      view.layoutConfig,
      sections,
    );
    layout = ViewLayoutConfig.withSectionOrder(layout, order);
    await _persistViewLayout(layout);
    final memberships = [
      for (final m in originalMemberships)
        m.copyWith(clearSection: m.sectionName == section).toReplaceJson(),
    ];
    final rows = await _views.replaceMemberships(view.id, memberships);
    if (selectedView?.id == view.id) _applyViewMemberships(rows);
    await loadAutomations();
    notifyListeners();
  }

  Future<void> setViewSectionImportance(String section, bool important) async {
    final current = sectionsForSelectedView()
        .where((s) => s.name == section)
        .firstOrNull;
    if (current == null) {
      await updateViewSection(
        oldName: section,
        next: ViewSectionDef(
          name: section,
          flag: important ? 'important' : null,
        ),
      );
      return;
    }
    await updateViewSection(
      oldName: section,
      next: current.copyWith(
        flag: important ? 'important' : null,
        clearFlag: !important,
      ),
    );
  }

  Future<void> reorderViewSections(String viewType, int from, int to) async {
    if (selectedView == null) return;
    final sections = [...sectionsForSelectedView()];
    if (from < 0 || from >= sections.length) return;
    var target = to;
    if (target < 0) target = 0;
    if (target > sections.length) target = sections.length;
    final item = sections.removeAt(from);
    if (target > from) target -= 1;
    if (target < 0 || target > sections.length) return;
    sections.insert(target, item);
    await replaceViewSections(sections);
  }

  Future<void> replaceViewSections(List<ViewSectionDef> sections) async {
    if (selectedView == null) return;
    await _persistViewLayout(
      ViewLayoutConfig.withSections(selectedView!.layoutConfig, sections),
    );
    notifyListeners();
  }

  Future<void> reorderViewTopicKeys(List<String> keys) async {
    if (selectedView == null) return;
    await _persistViewLayout(
      ViewLayoutConfig.withTopicOrder(selectedView!.layoutConfig, keys),
    );
    notifyListeners();
  }

  Future<void> reorderViewSectionKeys(List<String> keys) async {
    if (selectedView == null) return;
    // Keep section defs in sync with the new frame order (metadata preserved).
    final byName = {for (final s in sectionsForSelectedView()) s.name: s};
    final defs = <ViewSectionDef>[];
    for (final key in keys) {
      if (!key.startsWith('section:')) continue;
      final name = key.substring('section:'.length);
      if (name.isEmpty) continue;
      final existing = byName[name];
      defs.add(
        (existing ?? ViewSectionDef(name: name)).copyWith(
          orderIndex: defs.length,
        ),
      );
    }
    var layout = ViewLayoutConfig.withSectionOrder(
      selectedView!.layoutConfig,
      keys,
    );
    if (defs.isNotEmpty) {
      layout = ViewLayoutConfig.withSections(layout, defs);
    }
    await _persistViewLayout(layout);
    notifyListeners();
  }

  Color? topicAccentForTask(Task task) {
    final hex = task.topicColor;
    if (hex == null || hex.isEmpty) return null;
    return TopicAppearance.colorFromHex(hex);
  }

  bool topicIsMain(Task task) => false;

  Color? sectionAccent(ViewSectionDef section) {
    final hex = section.colorHex;
    if (hex == null || hex.isEmpty) return null;
    return AppColors.tryParseHex(hex) ?? AppColors.colorFromHex(hex);
  }

  Future<void> createView({
    required String name,
    String cadence = ViewSectionCadence.routine,
  }) async {
    if (workspaceId == null) return;
    final view = await _views.createView(
      workspaceId: workspaceId!,
      name: name,
      layoutConfig: ViewLayoutConfig.withCadence({}, cadence),
    );
    userViews = [...userViews, view];
    notifyListeners();
  }

  Future<void> renameView(
    AppView view, {
    required String name,
    String? cadence,
  }) async {
    final trimmed = name.trim();
    Map<String, dynamic>? layout;
    if (cadence != null &&
        ViewLayoutConfig.cadence(view.layoutConfig) != cadence) {
      layout = ViewLayoutConfig.withCadence(view.layoutConfig, cadence);
    }
    if ((trimmed.isEmpty || trimmed == view.name) && layout == null) return;
    final updated = await _views.updateView(
      view.id,
      name: trimmed.isEmpty ? null : trimmed,
      layoutConfig: layout,
    );
    userViews = [for (final v in userViews) v.id == updated.id ? updated : v];
    if (selectedView?.id == updated.id) {
      selectedView = updated;
    }
    notifyListeners();
  }

  Future<void> reorderViews(List<AppView> ordered) async {
    await Future.wait([
      for (var i = 0; i < ordered.length; i++)
        _views.updateView(ordered[i].id, orderIndex: i),
    ]);
    userViews = [
      for (var i = 0; i < ordered.length; i++)
        ordered[i].copyWith(orderIndex: i),
    ];
    notifyListeners();
  }

  Future<void> deleteView(AppView view) async {
    await _views.deleteView(view.id);
    userViews = userViews.where((v) => v.id != view.id).toList();
    if (selectedView?.id == view.id || selectedViewType == view.type) {
      await goHome();
      return;
    }
    notifyListeners();
  }

  bool get hasAiContext => workspaceId != null;
  bool get canUseAiTools => hasAiContext;
  bool canRunAiTool(String tool) => hasAiContext && !aiRunning;

  int get archiveTotalCount {
    final index = archiveIndex;
    var count = index.daily?.archivedFileCount ?? 0;
    for (final entry in index.topics) {
      count += entry.archivedFileCount;
    }
    return count;
  }

  /// The topic and files the run should look at first.
  Map<String, dynamic> agentRunScope() {
    if (selectedBoardId != null) return {'board_id': selectedBoardId};
    final topic = selectedTopic;
    final detail = selectedDetail;
    final files = !isPhoneLayout && detail != null && !isViewMode &&
            !isArchiveMode && !isDiagramMode
        ? shownFilesFor(detail.topic, detail.files)
        : _openCanvasFiles;
    return {
      if (topic != null) 'topic_ids': [topic.id],
      if (files.isNotEmpty) 'file_ids': [for (final file in files) file.id],
    };
  }

  /// Pointers into what is open: the clock, the file being edited, the mark.
  ///
  /// [selectedText] is the mark captured **before** a dialog stole focus.
  /// Call after flushing the editor when reading the live mark instead.
  Map<String, dynamic> agentRunHints({String? selectedText}) {
    final mark =
        (selectedText ??
                DocumentEditorRegistry.activeMarkedTextForAgent()?.text)
            ?.trim();
    return {
      ...agentTimeHints(),
      if (isProduction) 'agent_instructions': true else if (isGuide) 'system_guide': true,
      'active_board_id': ?(presentation.mode == TopicMode.board ? presentation.sourceId : selectedBoardId),
      if(presentation.hasTray) 'tray_mode':presentation.mode.name,
      if(presentation.mode==TopicMode.taskView) 'tray_view_id':presentation.sourceId,
      if (presentation.mode == TopicMode.tasksNow)
        'tray_sections': [
          for (final w in taskViews.active)
            {'view_id': w.viewId, 'section_key': w.sectionKey},
        ],
      'active_window_id': ?boards.activeWindow,
      if (selectedBoardId == null && boards.activeWindow == null) 'focused_file_id': ?DocumentEditorRegistry.activeFileId,
      if (mark != null && mark.isNotEmpty) 'selected_text': mark,
    };
  }

  Future<List<String>> agentModels() => _agent.models();

  Future<Map<String, dynamic>?> runAgentPrompt(
    String prompt, {
    List<Map<String, String>>? history,
    String? applyMode,
    String model = '',
    String? selectedText,
  }) async {
    if (workspaceId == null) return null;
    _beginAiRun();
    try {
      // Persist the open editor first so open_file matches what the user sees,
      // and so a later apply reload is not racing a stale debounce save.
      await _flushEditors();
      final result = await _agent.run(
        prompt: prompt,
        history: history,
        workspaceId: workspaceId!,
        scope: agentRunScope(),
        hints: agentRunHints(selectedText: selectedText),
        applyMode: applyMode,
        model: model,
      );
      return result;
    } finally {
      _endAiRunUnlessCanceling();
    }
  }

  Future<Map<String, dynamic>> topicPendingReviews(int topicId) async =>
      Map<String, dynamic>.from(await _api.get('/topics/$topicId/pending-reviews') as Map);

  Future<void> acknowledgeTopicReview(int topicId, List<int> runIds) async {
    await _api.post('/topics/$topicId/review-complete', {'run_ids': runIds});
  }

  Future<PendingReview?> documentLifecycleReview(int reviewId) =>
      _pendingReviews.getLifecycle(reviewId);

  Future<void> finishDocumentLifecycleReview(
    int reviewId,
    List<Map<String, String>> decisions,
  ) async {
    await _pendingReviews.finishLifecycle(reviewId, decisions);
  }

  Future<void> refreshAfterLifecycleReview(PendingReview pending) async {
    if (pending.operation == 'archived') {
      final id = pending.fileId;
      if (isBroughtFile(id)) await dismissBroughtFile(id);
      if (pendingFocusFileId == id) pendingFocusFileId = null;
      if (presentation.anchor == id) presentation.anchor = null;
    }
    await softRefreshOpenTopicFiles();
    await loadArchive();
  }

  Future<void> discardDocumentLifecycleReview(int reviewId) =>
      _pendingReviews.discardLifecycle(reviewId);

  Future<PendingReview?> pendingReviewForFile(int fileId) {
    return _pendingReviews.getForFile(fileId);
  }

  Future<void> finishPendingReview(
    int fileId,
    List<Map<String, String>> decisions,
  ) async {
    await _pendingReviews.finish(fileId, decisions: decisions);
    await reloadAgentTouchedFiles([fileId]);
    await loadArchive();
  }

  Future<void> discardPendingReview(int fileId) async {
    await _pendingReviews.discard(fileId);
  }

  /// Restore a file after a direct_apply using the pre-apply document snapshot.
  Future<void> undoDirectApply({
    required int fileId,
    required String oldDocumentJson,
    int? topicId,
    bool reloadTopic = true,
  }) async {
    await _files.applyAgentText(
      fileId,
      documentJson: oldDocumentJson,
      tool: 'undo',
    );
    if (reloadTopic &&
        selectedTopic != null &&
        (topicId == null || selectedTopic!.id == topicId)) {
      await reloadAgentTouchedFiles([fileId]);
    }
  }

  Future<void> applyAgentReview() async {
    final changes = pendingAgentReview?['proposed_changes'] as List?;
    if (changes == null || selectedDetail == null) return;
    final touched = <int>[];
    for (final change in changes) {
      if (change is! Map) continue;
      final fileId = change['file_id'] as int?;
      final newBody =
          change['new_document_json'] as String? ??
          change['new_body'] as String?;
      if (fileId == null || newBody == null) continue;
      final objectUpdates = change['object_updates'];
      await _files.applyAgentText(
        fileId,
        documentJson: newBody,
        objectUpdates: objectUpdates is Map
            ? Map<String, dynamic>.from(objectUpdates)
            : null,
        tool: change['tool'] as String?,
      );
      touched.add(fileId);
    }
    pendingAgentReview = null;
    await reloadAgentTouchedFiles(touched);
  }

  void dismissAgentReview() {
    pendingAgentReview = null;
    notifyListeners();
  }

  Automation? get pendingTaskResetAcknowledgement =>
      pendingClearWindows.firstOrNull;

  Future<void> approveTaskResetAcknowledgement({bool approve = true}) async {
    if (!approve) return;
    await resolveLeftoverClear(disposition: 'report');
  }

  Future<void> resolveLeftoverClear({required String disposition, int? windowId}) async {
    final id = windowId ?? pendingTaskResetAcknowledgement?.id;
    if (id == null) return;
    await _automations.clearLeftovers(id, disposition: disposition);
    await loadAutomations();
    if (isViewMode) await refreshCurrentView();
    await _reloadEmbedsForOpenFiles();
  }

  Automation? activeWindowForTask(Task task,{int? source}) {
    if (!task.isActive) return null;
    final view = source == null ? selectedView : taskViews.view(source);
    if (view == null) return null;
    final members = source == null ? viewMemberships : taskViews.rows[source] ?? <ViewMembership>[];
    final membership = members.where((m) => m.taskId == task.id && m.viewId == view.id).firstOrNull;
    if (membership == null) return null;
    final section = ViewLayoutConfig.sections(view.layoutConfig)
        .where((s) => s.name == membership.sectionName).firstOrNull;
    if (section?.key == null) return null;
    return sectionWindowAutomations.where((w) =>
        w.viewId == view.id && w.sectionKey == section!.key &&
        w.enabled && w.windowOpen && !w.hasPendingClear &&
        (w.windowClosesAt?.isAfter(_clock()) ?? true)).firstOrNull;
  }

  Future<void> skipTaskInActiveSection(Task task,{int? source}) async {
    final window = activeWindowForTask(task,source:source);
    if (window == null) return;
    final data = await _api.post('/tasks/${task.id}/skip', {
      'automation_id': window.id,
    }) as Map<String, dynamic>;
    final next = Task.fromJson(data);
    _patchCachedTask(task.id, status: next.status);
    await refreshSectionWindows(notifyIfChanged: true);
    await _reloadEmbedsForOpenFiles();
  }

  Future<void> refreshCurrentView() async {
    if (selectedViewType != null) await selectView(selectedViewType!);
  }

  void setAiFocus({int? fileId, int? blockId, String? field}) {}
  AppFile? get aiFocusedFile => selectedDetail?.files.firstOrNull;
  Block? taskRowBlockInFile(AppFile file, Task task) => null;
  Future<void> applyTaskDrop({
    required AppFile file,
    required Task task,
    required int index,
  }) async {}
  Future<Task> createTaskInViewZoneAfter({
    required String viewType,
    required String section,
    required int afterOrder,
  }) async {
    return createTaskInView(sectionName: section, title: '');
  }

  Future<void> deleteTaskInView(Task task) async {
    await deleteTask(task, notify: true);
  }

  Future<void> pasteTasksInViewAfter({
    required List<String> lines,
    required String viewType,
    required String section,
    required int afterOrder,
  }) async {
    int? afterId;
    for (final line in lines) {
      final created = await createTaskInView(
        title: line,
        sectionName: section,
        afterTaskId: afterId,
        notify: false,
      );
      afterId = created.id;
    }
    notifyListeners();
  }

  Future<Map<String, dynamic>> complimentaryReviewStatus(int automationId) {
    return _automations.reviewStatus(automationId);
  }

  bool isComplimentaryProcessing(int automationId) =>
      complimentaryProcessingIds.contains(automationId) ||
      (!automationStatusUnavailable &&
          automations.any((a) => a.id == automationId && a.running));

  Future<void> submitComplimentaryInput(
    int automationId,
    Map<String, dynamic> body,
  ) async {
    complimentaryProcessingIds.add(automationId);
    notifyListeners();
    try {
      await automationInput.submit(automationId, body);
      unawaited(refreshSectionWindows());
    } finally {
      complimentaryProcessingIds.remove(automationId);
      notifyListeners();
    }
  }

  Future<Map<String, dynamic>> completeComplimentaryReview(
    int automationId,
  ) async {
    final result = await _automations.completeReview(automationId);
    if (isViewMode) await refreshCurrentView();
    return result;
  }

  Future<void> completeAutomationCompanion(int id) async {
    await completeComplimentaryReview(id);
  }

  Future<void> submitProcessDocumentationInput({
    required int id,
    required String text,
  }) async {}
  Future<void> finalizeProcessUpdate(
    dynamic proposal,
    dynamic decisions,
  ) async {}
}

extension _FirstOrNull<E> on Iterable<E> {
  E? get firstOrNull {
    final iterator = this.iterator;
    if (!iterator.moveNext()) return null;
    return iterator.current;
  }
}

int? _jsonInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse('$value');
}
