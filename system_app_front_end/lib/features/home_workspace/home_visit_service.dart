import '../../infrastructure/http/api_service.dart';
import '../../infrastructure/http/versioned_write_queue.dart';
import 'home_visit_merge.dart';

class HomeVisitService {
  HomeVisitService(this._api);

  final ApiService _api;

  Future<HomeVisitsPayload> listHomeVisits({int? workspaceId}) async {
    final path = workspaceId != null
        ? '/home-visits?workspace_id=$workspaceId'
        : '/home-visits';
    final data = await _api.get(path) as Map<String, dynamic>;
    return HomeVisitsPayload.fromJson(data);
  }

  VersionedWriteQueue<HomeVisitEdit> writerFor(
    int workspaceId,
    void Function(HomeVisitEdit) onAcknowledged, {
    void Function(HomeVisitEdit, VersionedWriteRejected)? onRejected,
    required bool Function(HomeVisitOp) isPending,
    required bool Function(Object?) isReorderPending,
  }) {
    HomeVisitsPayload? confirmed;
    return VersionedWriteQueue(
      readRevision: () async {
        final remote = await listHomeVisits(workspaceId: workspaceId);
        confirmed = remote;
        return remote.revision;
      },
      prepare: (edit, revision) {
        final remote = confirmed;
        return remote != null && remote.revision == revision
            ? _rebase(edit, remote, isPending, isReorderPending)
            : edit;
      },
      send: (write) async {
        try {
          final saved = await _save(workspaceId, write);
          confirmed = saved;
          return saved.revision;
        } on ApiException catch (error) {
          final current = error.body?['current'];
          if (error.statusCode != 409 || current is! Map<String, dynamic>) {
            if (error.isDefinitiveWriteRejection) {
              throw VersionedWriteRejected(error.message);
            }
            rethrow;
          }
          final remote = HomeVisitsPayload.fromJson(current);
          confirmed = remote;
          throw VersionedWriteConflict<HomeVisitEdit>(
            remote.revision,
            (edit) => edit,
          );
        }
      },
      onAcknowledged: onAcknowledged,
      onRejected: onRejected,
    );
  }

  Future<HomeVisitsPayload> _save(
    int workspaceId,
    VersionedWrite<HomeVisitEdit> write,
  ) async {
    final edit = write.value;
    final data =
        await _api
                .put('/home-visits', {
                  'file_ids': edit.fileIds,
                  'canvas_order': edit.canvasOrder,
                  if (edit.ownedFileOrder != null)
                    'owned_file_order': edit.ownedFileOrder,
                  'workspace_id': workspaceId,
                  'operation_id': write.operationId,
                  'base_revision': write.baseRevision,
                })
                .timeout(const Duration(seconds: 20))
            as Map<String, dynamic>;
    if (data['operation_id'] != write.operationId || data['revision'] is! int) {
      throw StateError('Invalid acknowledgment for Home visit update');
    }
    return HomeVisitsPayload.fromJson(data);
  }

  HomeVisitEdit _rebase(
    HomeVisitEdit edit,
    HomeVisitsPayload remote,
    bool Function(HomeVisitOp) isPending,
    bool Function(Object?) isReorderPending,
  ) {
    final ops = edit.ops.where(isPending).toList();
    final reorder = edit.reorder && isReorderPending(edit.reorderToken);
    final visits = applyHomeVisitOps(remote.fileIds, ops);
    final removed = remote.fileIds.toSet().difference(visits.toSet());
    final remoteOrder = remote.canvasOrder.isEmpty
        ? edit.canvasOrder
        : remote.canvasOrder;
    final merged = applyHomeVisitOps(remoteOrder, ops);
    final available = {...merged, ...visits}.difference(removed);
    final order = visits.isEmpty
        ? <int>[]
        : <int>{
            if (reorder) ...edit.canvasOrder.where(available.contains),
            ...available,
          }.toList();
    return HomeVisitEdit(
      fileIds: reorder ? order.where(visits.contains).toList() : visits,
      canvasOrder: order,
      ops: ops,
      reorder: reorder,
      reorderToken: reorder ? edit.reorderToken : null,
      ownedFileOrder: reorder ? edit.ownedFileOrder : null,
    );
  }
}

class HomeVisitEdit {
  HomeVisitEdit({
    required List<int> fileIds,
    required List<int> canvasOrder,
    required List<HomeVisitOp> ops,
    this.reorder = false,
    this.reorderToken,
    List<int>? ownedFileOrder,
  }) : fileIds = List.unmodifiable(fileIds),
       canvasOrder = List.unmodifiable(canvasOrder),
       ops = List.unmodifiable(ops),
       ownedFileOrder = ownedFileOrder == null
           ? null
           : List.unmodifiable(ownedFileOrder);

  final List<int> fileIds;
  final List<int> canvasOrder;
  final List<HomeVisitOp> ops;
  final bool reorder;
  final Object? reorderToken;
  final List<int>? ownedFileOrder;
}

/// Membership and mixed Home canvas order from GET /home-visits.
class HomeVisitsPayload {
  const HomeVisitsPayload({
    this.fileIds = const [],
    this.canvasOrder = const [],
    this.revision = 1,
  });

  final List<int> fileIds;
  final List<int> canvasOrder;
  final int revision;

  factory HomeVisitsPayload.fromJson(Map<String, dynamic> data) {
    return HomeVisitsPayload(
      fileIds: _intIds(data['file_ids']),
      canvasOrder: _intIds(data['canvas_order']),
      revision: data['revision'] as int? ?? 1,
    );
  }
}

List<int> _intIds(Object? raw) {
  if (raw is! List) return const [];
  return [
    for (final item in raw)
      if (item is int) item else int.tryParse('$item'),
  ].whereType<int>().toList();
}
