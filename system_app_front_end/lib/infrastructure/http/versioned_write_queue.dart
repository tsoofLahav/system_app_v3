import 'dart:math';

/// An immutable request envelope. Retrying an uncertain write reuses it.
class VersionedWrite<T> {
  const VersionedWrite(this.value, this.baseRevision, this.operationId);

  final T value;
  final int baseRevision;
  final String operationId;
}

/// A definitive rejection. The feature supplies the rebase policy.
class VersionedWriteConflict<T> implements Exception {
  const VersionedWriteConflict(this.revision, this.rebase);

  final int revision;
  final T Function(T) rebase;
}

/// Serializes one resource's snapshot updates and coalesces unsent snapshots.
/// Commands that must each execute need a FIFO policy instead.
class VersionedWriteQueue<T extends Object> {
  VersionedWriteQueue({
    required this.send,
    required this.readRevision,
    required this.onAcknowledged,
    this.prepare,
    String Function()? newOperationId,
  }) : _newOperationId = newOperationId ?? _randomId;

  final Future<int> Function(VersionedWrite<T>) send;
  final Future<int> Function() readRevision;
  final void Function(T) onAcknowledged;
  final T Function(T, int)? prepare;
  final String Function() _newOperationId;

  T? _queued;
  VersionedWrite<T>? _active;
  Future<void>? _draining;
  int? _revision;

  int? get revision => _revision;
  bool get hasPending => _active != null || _queued != null;

  void observeRevision(int revision) {
    if (!hasPending && revision > (_revision ?? 0)) _revision = revision;
  }

  Future<void> submit(T value) {
    _queued = value;
    return flush();
  }

  Future<void> flush() {
    if (!hasPending) return Future.value();
    return _draining ??= Future<void>.microtask(_drain).then(
      (_) {
        _draining = null;
        return flush();
      },
      onError: (Object error, StackTrace stack) {
        _draining = null;
        return Future<void>.error(error, stack);
      },
    );
  }

  Future<void> _drain() async {
    var conflicted = false;
    while (hasPending) {
      if (_active == null) {
        _revision ??= await readRevision();
        final value = prepare?.call(_queued!, _revision!) ?? _queued!;
        _active = VersionedWrite(value, _revision!, _newOperationId());
        _queued = null;
      }
      final sent = _active!;
      try {
        final receivedRevision = await send(sent);
        if (receivedRevision < sent.baseRevision) {
          throw StateError(
            'Write acknowledgment is older than its base revision',
          );
        }
        _revision = receivedRevision;
      } on VersionedWriteConflict<T> catch (conflict) {
        _revision = conflict.revision;
        _queued = conflict.rebase(_queued ?? sent.value);
        _active = null;
        if (conflicted) rethrow;
        conflicted = true;
        continue;
      }
      _active = null;
      onAcknowledged(sent.value);
      conflicted = false;
    }
  }

  static String _randomId() {
    final random = Random.secure();
    return List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }
}
