import 'object_topic_color.dart';
import '../../documents/editor/object_clipboard.dart';
import '../../documents/editor/editor_save_registry.dart';
import '../../documents/editor/object_save_queue.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../app/app_state.dart';
import '../../../infrastructure/localization/app_strings.dart';
import '../data/object_embed.dart';
import '../data/table_payload.dart';
import '../../../infrastructure/ui/app_color_palettes.dart';
import '../../topics/topic/topic_appearance.dart';
import '../../documents/model/document_model.dart';
import '../../documents/rich_text/connect_info.dart';
import '../../documents/rich_text/document_context_menu.dart';
import '../../documents/rich_text/rich_table_editor.dart';
import '../../documents/editor/document_secondary_tap.dart';
import '../../documents/editor/document_text_flow.dart';
import '../../documents/editor/edit_conflict.dart';
import '../../documents/editor/editor_key_handoff.dart';
import '../../documents/editor/embed_caret_bridge.dart';
import 'object_design_dialog.dart';
import 'object_look.dart';
import 'table_chart.dart';

/// Table object embed — [RichTableEditor] (+ optional chart chrome).
class TableEmbed extends StatefulWidget {
  const TableEmbed({
    super.key,
    required this.embed,
    required this.blockId,
    required this.state,
    required this.onPayloadChanged,
    this.onFocus,
    this.onDeleteObject,
  });

  final ObjectEmbed embed;
  final String blockId;
  final AppState state;
  AppStrings get strings => state.strings;
  final ValueChanged<Map<String, dynamic>> onPayloadChanged;
  final VoidCallback? onFocus;
  final VoidCallback? onDeleteObject;

  @override
  State<TableEmbed> createState() => TableEmbedState();
}

class TableEmbedState extends State<TableEmbed>
    with EmbedLineGatewayMixin
    implements EmbedCaretGateway {
  final _editorKey = GlobalKey<RichTableEditorState>();
  EmbedCaretRegistry? _registry;
  late Map<String, dynamic> _payload;
  late Map<String, dynamic> _baseline;
  var _dirty = false;
  var _conflictOpen = false;
  Timer? _saveTimer;
  final _saveQueue = ObjectSaveQueue();

  @override
  String get nodeId => widget.blockId;

  @override
  int get lineCount => _editorKey.currentState?.lineCount ?? 0;

  @override
  void focusLine(int index, {required bool fromAbove}) {
    _editorKey.currentState?.focusLine(index, fromAbove: fromAbove);
  }

  @override
  void nudgeInner(AxisDirection direction) {
    _editorKey.currentState?.nudge(direction);
  }

  bool get _chartOn => TableObjectPayload.chartEnabled(_payload);

  @override
  void initState() {
    super.initState();
    _payload = TableObjectPayload.normalize(widget.embed.payload);
    _baseline = _payload;
    EditorSaveRegistry.register(this, _flushPayload);
    widget.state.addListener(_onAppState);
  }

  @override
  void didUpdateWidget(TableEmbed oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.embed.id != widget.embed.id) {
      _setDirty(false);
      _payload = TableObjectPayload.normalize(widget.embed.payload);
      _baseline = _payload;
      return;
    }
    _considerInbound(TableObjectPayload.normalize(widget.embed.payload));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = EmbedCaretScope.maybeOf(context)?.registry;
    if (!identical(next, _registry)) {
      _registry?.unregister(nodeId);
      _registry = next;
      _registry?.register(this);
    }
  }

  @override
  void dispose() {
    EditorSaveRegistry.unregister(this);
    widget.state.removeListener(_onAppState);
    _saveTimer?.cancel();
    if (_shouldFlushOnDispose()) {
      widget.onPayloadChanged(_payload);
    }
    UnsavedEmbedEdits.mark(widget.embed.id, false);
    _registry?.unregister(nodeId);
    _registry = null;
    super.dispose();
  }

  ObjectEmbed? get _cachedEmbed {
    final list = widget.state.embedsByFileId[widget.embed.fileId];
    if (list == null) return null;
    for (final embed in list) {
      if (embed.id == widget.embed.id) return embed;
    }
    return null;
  }

  void _onAppState() {
    if (!mounted) return;
    final cached = _cachedEmbed;
    if (cached == null) return;
    _considerInbound(TableObjectPayload.normalize(cached.payload));
  }

  void _setDirty(bool value) {
    _dirty = value;
    UnsavedEmbedEdits.mark(
      widget.embed.id,
      value,
      baselineKey: value ? jsonEncode(_baseline) : null,
    );
  }

  bool _shouldFlushOnDispose() {
    if (!_dirty) return false;
    final cached = TableObjectPayload.normalize(_cachedEmbed?.payload);
    if (jsonEquals(cached, _payload)) return false;
    // Cache moved to something that is not our last save — agent wrote.
    if (!jsonEquals(cached, _baseline)) return false;
    return true;
  }

  void _considerInbound(Map<String, dynamic> inbound) {
    if (_saveQueue.isLocalEcho(jsonEncode(inbound))) return;
    if (UnsavedEmbedEdits.takeLocalOverInbound && _dirty) {
      UnsavedEmbedEdits.takeLocalOverInbound = false;
      _persistNow();
      return;
    }
    final decision = decideRemoteEdit(
      localDirty: _dirty,
      inboundEqualsLocal: jsonEquals(inbound, _payload),
      inboundEqualsBaseline: jsonEquals(inbound, _baseline),
    );
    switch (decision) {
      case RemoteEditDecision.ignore:
        return;
      case RemoteEditDecision.takeRemote:
        _applyRemote(inbound);
        return;
      case RemoteEditDecision.ask:
        if (UnsavedEmbedEdits.fileConflictPending) return;
        _askConflict(inbound);
        return;
    }
  }

  void _applyRemote(Map<String, dynamic> inbound) {
    _saveTimer?.cancel();
    _setDirty(false);
    _payload = inbound;
    _baseline = inbound;
    void paint() {
      if (!mounted) return;
      runWhenKeyboardIdle(() {
        if (!mounted) return;
        setState(() {});
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _editorKey.currentState?.syncFromNode(force: true);
        });
      });
    }

    paint();
  }

  void _askConflict(Map<String, dynamic> inbound) {
    if (_conflictOpen) return;
    void run() async {
      if (!mounted || _conflictOpen) return;
      // The save may have completed while waiting for keyboard/frame idle.
      if (_saveQueue.isLocalEcho(jsonEncode(inbound)) ||
          decideRemoteEdit(
                localDirty: _dirty,
                inboundEqualsLocal: jsonEquals(inbound, _payload),
                inboundEqualsBaseline: jsonEquals(inbound, _baseline),
              ) !=
              RemoteEditDecision.ask) {
        return;
      }
      _conflictOpen = true;
      final choice = await showEditConflictDialog(
        context: context,
        strings: widget.strings,
      );
      _conflictOpen = false;
      if (!mounted) return;
      if (choice == EditConflictChoice.keepYours) {
        _persistNow();
        return;
      }
      _applyRemote(inbound);
    }

    runWhenKeyboardIdle(() {
      WidgetsBinding.instance.addPostFrameCallback((_) => run());
    });
  }

  TableNode _nodeFromPayload() {
    final rows = TableObjectPayload.rowsOf(_payload);
    return TableNode(
      id: widget.blockId,
      foldedColumns: List<int>.from(_payload['folded_columns'] ?? const []),
      rows: [
        for (final row in rows)
          [for (final cell in row) DocumentTableCell.fromJson(cell)],
      ],
    );
  }

  void _scheduleSave() {
    widget.onFocus?.call();
    _setDirty(true);
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      _persistNow();
    });
  }

  void _persistNow() {
    _setDirty(true);
    unawaited(
      _flushPayload().catchError((Object e) {
        widget.state.error = e.toString();
      }),
    );
  }

  Future<void> _flushPayload() {
    _saveTimer?.cancel();
    return _saveQueue.flush(
      needsSave: () => mounted && _dirty,
      capture: () => jsonEncode(TableObjectPayload.normalize(_payload)),
      write: (snapshot) => widget.state.updateObjectPayload(
        widget.embed.id,
        Map<String, dynamic>.from(jsonDecode(snapshot) as Map),
      ),
      acknowledge: (snapshot) {
        _baseline = Map<String, dynamic>.from(jsonDecode(snapshot) as Map);
        if (mounted) _setDirty(jsonEncode(_payload) != snapshot);
      },
    );
  }

  void _onRowsChanged(TableNode node) {
    final rows = [
      for (final row in node.rows) [for (final cell in row) cell.toJson()],
    ];
    final next = Map<String, dynamic>.from(_payload)..['rows'] = rows;
    if (!_chartOn) next['folded_columns'] = node.foldedColumns;
    if (_chartOn) {
      final chart = Map<String, dynamic>.from(
        TableObjectPayload.chartOf(_payload) ?? {},
      );
      final cols = rows.isEmpty ? 0 : rows.first.length;
      final colors = List<String>.from(
        (chart['colors'] as List?)?.map((e) => '$e') ?? const [],
      );
      final hexes = AppColorPalettes.defaultChart.hexes;
      while (colors.length < cols) {
        colors.add(hexes[colors.length % hexes.length]);
      }
      if (colors.length > cols) {
        colors.removeRange(cols, colors.length);
      }
      chart['colors'] = colors;
      chart['enabled'] = true;
      next['chart'] = chart;
    }
    final oldRows = TableObjectPayload.rowsOf(_payload);
    _payload = TableObjectPayload.normalize(next);
    _scheduleSave();
    // Text-only emits must not rebuild the editor — that remounts cells and
    // drops the IME (language switch, clearing a cell). Chart chrome can wait
    // until the grid shape changes or the typing session ends.
    final shapeChanged =
        oldRows.length != rows.length ||
        (oldRows.isNotEmpty &&
            rows.isNotEmpty &&
            oldRows.first.length != rows.first.length);
    if (!shapeChanged || !mounted) return;
    runWhenKeyboardIdle(() {
      if (mounted) setState(() {});
    });
  }

  /// Add column after the right-clicked / focused cell.
  @override
  void addColumnAfterCurrent() {
    _editorKey.currentState?.addColumnAfterCurrent();
  }

  @override
  void addRowAfterCurrent() {
    _editorKey.currentState?.addRowAfterCurrent();
  }

  @override
  void beginTableReorderRows() {
    _editorKey.currentState?.beginReorderRows();
  }

  @override
  void beginTableReorderColumns() {
    _editorKey.currentState?.beginReorderColumns();
  }

  /// Keep chart series colors aligned when a column is dragged.
  void _onReorderColumn(int from, int to) {
    if (!_chartOn || from == to) return;
    final chart = Map<String, dynamic>.from(
      TableObjectPayload.chartOf(_payload) ?? {'enabled': true},
    );
    final rows = TableObjectPayload.rowsOf(_payload);
    final cols = rows.isEmpty ? 0 : rows.first.length;
    final colors = List<String>.from(
      (chart['colors'] as List?)?.map((e) => '$e') ?? const [],
    );
    final hexes = AppColorPalettes.defaultChart.hexes;
    while (colors.length < cols) {
      colors.add(hexes[colors.length % hexes.length]);
    }
    if (from < 0 || to < 0 || from >= colors.length || to >= colors.length) {
      return;
    }
    final moved = colors.removeAt(from);
    colors.insert(to, moved);
    chart['colors'] = colors;
    chart['enabled'] = true;
    _payload = TableObjectPayload.normalize({..._payload, 'chart': chart});
  }

  /// Persist first. Design… stays open while a payload save remounts this
  /// embed; `setState` on that defunct State is the crash.
  void _commitDesignPayload(Map<String, dynamic> next) {
    _payload = next;
    _persistNow();
    if (!mounted) return;
    setState(() {});
  }

  void _setChartType(String type) {
    final chart = Map<String, dynamic>.from(
      TableObjectPayload.chartOf(_payload) ?? {'enabled': true},
    );
    chart['chartType'] = type;
    chart['enabled'] = true;
    _commitDesignPayload(
      TableObjectPayload.normalize({..._payload, 'chart': chart}),
    );
  }

  void _applyPalette(String paletteId) {
    final palette = AppColorPalettes.byId(paletteId);
    if (palette == null) return;
    final rows = TableObjectPayload.rowsOf(_payload);
    final cols = rows.isEmpty ? 0 : rows.first.length;
    final chart = Map<String, dynamic>.from(
      TableObjectPayload.chartOf(_payload) ?? {'enabled': true},
    );
    chart['colors'] = palette.colorsForCount(cols);
    chart['enabled'] = true;
    _commitDesignPayload(
      TableObjectPayload.normalize({..._payload, 'chart': chart}),
    );
  }

  Future<void> _onChartMenuAction(String action) async {
    if (action == 'object:design') {
      await _openDesign();
      return;
    }
    if (action.startsWith('look:')) {
      _setLook(action.substring('look:'.length));
      return;
    }
    if (action.startsWith('chart:type:')) {
      _setChartType(action.substring('chart:type:'.length));
      return;
    }
    if (action.startsWith('chart:palette:')) {
      _applyPalette(action.substring('chart:palette:'.length));
    }
  }

  void _setLook(String look) {
    if (!ObjectLook.tableLooks.contains(look)) return;
    _commitDesignPayload(
      TableObjectPayload.normalize(ObjectLook.withLook(_payload, look)),
    );
  }

  Future<void> _openDesign() async {
    final chart = TableObjectPayload.chartOf(_payload);
    final colors = List<String>.from(
      (chart?['colors'] as List?)?.map((e) => '$e') ?? const [],
    );
    await showObjectDesignDialog(
      accent: objectTopicColor(widget.state, widget.embed.fileId),
      context: context,
      strings: widget.strings,
      kind: 'table',
      look: ObjectLook.tableOf(_payload),
      isChart: _chartOn,
      chartType: '${chart?['chartType'] ?? 'bar'}',
      paletteId: AppColorPalettes.matchingId(colors),
      onLook: _setLook,
      onChartType: _chartOn ? _setChartType : null,
      onPalette: _chartOn ? _applyPalette : null,
    );
  }

  Future<void> _showChartMenu(TapDownDetails details) async {
    DocumentSecondaryTap.markEmbedHandled();
    await DocumentContextMenu.showChartMenu(
      onCopyObject: () => copyObjectPointer(widget.embed.id, 'graph'),
      context: context,
      globalPosition: details.globalPosition,
      strings: widget.strings,
      onAction: (action) async {
        if (action == 'table:reorder_columns') {
          beginTableReorderColumns();
          return;
        }
        if (action == 'object:design') {
          await _openDesign();
          return;
        }
        await _onChartMenuAction(action);
      },
    );
  }

  void _onExitTable(int _) {
    // Escape leaves via EmbedExitScope; empty Enter exits via host leave path.
    // Shift+Enter / ⌘Enter / Ctrl+Enter inserts a newline in the cell.
  }

  @override
  Widget build(BuildContext context) {
    final chart = TableObjectPayload.chartOf(_payload);
    final chartOn = _chartOn;
    final rows = TableObjectPayload.rowsOf(_payload);
    final labels = rows.isNotEmpty
        ? [for (final c in rows[0]) '${c['text'] ?? ''}']
        : <String>[];
    final valueTexts = rows.length > 1
        ? [for (final c in rows[1]) '${c['text'] ?? ''}']
        : <String>[];
    final values = [for (final t in valueTexts) double.tryParse(t.trim()) ?? 0];
    final colorHexes = List<String>.from(
      (chart?['colors'] as List?)?.map((e) => '$e') ?? const [],
    );
    final colors = [
      for (var i = 0; i < values.length; i++)
        TopicAppearance.colorFromHex(
          i < colorHexes.length && colorHexes[i].isNotEmpty
              ? colorHexes[i]
              : AppColorPalettes.defaultChart.hexes[i %
                    AppColorPalettes.defaultChart.hexes.length],
        ),
    ];

    final chartType = '${chart?['chartType'] ?? 'bar'}';
    final plot = TableChartView(
      key: const ValueKey('table-chart'),
      type: chartType,
      values: values,
      labels: labels,
      colors: colors,
      textDirection: Directionality.of(context),
      onSecondaryTapDown: _showChartMenu,
    );
    final editor = RichTableEditor(
      key: _editorKey,
      node: _nodeFromPayload(),
      strings: widget.strings,
      mode: chartOn ? TableEditorMode.chartSeries : TableEditorMode.grid,
      onChanged: _onRowsChanged,
      onFocus: widget.onFocus,
      onExitTable: _onExitTable,
      onDeleteTable: widget.onDeleteObject,
      onReorderColumn: chartOn ? _onReorderColumn : null,
      look: ObjectLook.tableOf(_payload),
      onExtraMenuAction: _onChartMenuAction,
      onConnectInfo: () async {
        await connectInfoFromMark(
          context: context,
          state: widget.state,
          host: widget.embed,
        );
        if (mounted) setState(() {});
      },
      onDisconnectInfo: (r, c) async {
        await disconnectInfoAtMark(
          state: widget.state,
          ranges: descriptionRangesForSegment(
            state: widget.state,
            fileId: widget.embed.fileId,
            segmentId: tableCellSegmentId(widget.blockId, r, c),
          ),
        );
        if (mounted) setState(() {});
      },
      descriptionRangesForCell: (r, c) => descriptionRangesForSegment(
        state: widget.state,
        fileId: widget.embed.fileId,
        segmentId: tableCellSegmentId(widget.blockId, r, c),
      ),
      onDescriptionActivate: (range) =>
          openDescriptionTarget(state: widget.state, link: range.link),
      onDescriptionAnchorsChanged: (ranges) {
        unawaited(persistRemappedDescriptionAnchors(widget.state, ranges));
      },
    );

    if (!chartOn) {
      return wrapTableLook(
        accent: objectTopicColor(widget.state, widget.embed.fileId),
        look: ObjectLook.tableOf(_payload),
        child: editor,
      );
    }
    final isPie = chartType == 'pie';
    return wrapTableLook(
      accent: objectTopicColor(widget.state, widget.embed.fileId),
      look: ObjectLook.tableOf(_payload),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isPie) ...[plot, const SizedBox(height: 6)],
          TableChartViewport(
            key: const ValueKey('table-chart-viewport'),
            columnCount: labels.length,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                isPie ? const SizedBox.shrink() : plot,
                if (isPie)
                  const SizedBox.shrink()
                else
                  const SizedBox(height: 6),
                editor,
              ],
            ),
          ),
        ],
      ),
    );
  }
}
