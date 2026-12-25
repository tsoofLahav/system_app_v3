/// Files visiting Home, plus the mixed Home canvas order.
///
/// Visiting files stay on their own topics. Home and the source topic show
/// the same `AppFile` record (`AppState.filesById`). The shared canvas order
/// lives on the server (`workspaces.home_canvas_file_ids`); this store is
/// paint / offline only. `topics.file_layout` is not stored here.
class BroughtFileLayout {
  const BroughtFileLayout({this.visitIds = const [], this.order = const []});

  /// Files currently visiting Home, in canvas order.
  final List<int> visitIds;

  /// Full Home canvas order (visits and Home files interleaved). Empty means
  /// the default: visits first, then Home files by `order_index`.
  final List<int> order;

  BroughtFileLayout addVisit(int id, Iterable<int> canvas, {int? targetId}) {
    if (targetId != null) {
      final ids = canvas.where((f) => f != id).toList();
      final index = ids.indexOf(targetId);
      if (index < 0) throw StateError('Destination file no longer on Home');
      ids.insert(index, id);
      return BroughtFileLayout(visitIds: [...visitIds, id]).reorder(ids);
    }
    return BroughtFileLayout(
      visitIds: [id, ...visitIds.where((visit) => visit != id)],
      order: [id, ...canvas.where((file) => file != id)],
    );
  }

  BroughtFileLayout removeVisit(int id, Iterable<int> canvas) {
    final remaining = visitIds.where((visit) => visit != id).toList();
    return BroughtFileLayout(
      visitIds: remaining,
      order: remaining.isEmpty
          ? const []
          : canvas.where((file) => file != id).toList(),
    );
  }

  BroughtFileLayout reorder(Iterable<int> canvas) {
    final order = canvas.toList();
    final visits = visitIds.toSet();
    final orderedVisits = order.where(visits.contains).toList();
    return BroughtFileLayout(
      visitIds: orderedVisits,
      order: orderedVisits.isEmpty ? const [] : order,
    );
  }

  bool get isEmpty => visitIds.isEmpty;
}
