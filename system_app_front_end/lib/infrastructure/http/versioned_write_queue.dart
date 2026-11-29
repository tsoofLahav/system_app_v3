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

/// A server response that definitively refused the write.
class VersionedWriteRejected implements Exception {
  const VersionedWriteRejected(this.message);

  final String message;

  @override
  String toString() => message;
}

class _Submission {
  VersionedWriteRejected? rejection;
}

/// Serializes one resource's snapshot updates and coalesces unsent snapshots.
/// Commands that must each execute need a FIFO policy instead.
class VersionedWriteQueue<T extends Object> {
  VersionedWriteQueue({
    required this.send,
    required this.readRevision,
    required this.onAcknowledged,
    this.prepare,
    this.onRejected,
    String Function()? newOperationId,
  }) : _newOperationId = newOperationId ?? _randomId;

  final Future<int> Function(VersionedWrite<T>) send;
  final Future<int> Function() readRevision;
  final void Function(T) onAcknowledged;
  final void Function(T, VersionedWriteRejected)? onRejected;
  final T Function(T, int)? prepare;
  final String Function() _newOperationId;

  T? _queued;
  final _queuedSubmissions = <_Submission>[];
  final _activeSubmissions = <_Submission>[];
  VersionedWrite<T>? _active;
  Future<void>? _draining;
  int? _revision;

  int? get revision => _revision;
  bool get hasPending => _active != null || _queued != null;

  void observeRevision(int revision) {
    if (!hasPending && revision > (_revision ?? 0)) _revision = revision;
  }

  Future<void> submit(T value) async {
    final submission = _Submission();
    _queued = value;
    _queuedSubmissions.add(submission);
    try {
      await flush();
    } finally {
      _queuedSubmissions.remove(submission);
      _activeSubmissions.remove(submission);
    }
    final rejection = submission.rejection;
    if (rejection != null) throw rejection;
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
        _activeSubmissions.addAll(_queuedSubmissions);
        _queuedSubmissions.clear();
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
        _queuedSubmissions.addAll(_activeSubmissions);
        _activeSubmissions.clear();
        _active = null;
        if (conflicted) rethrow;
        conflicted = true;
        continue;
      } on VersionedWriteRejected catch (error) {
        _active = null;
        for (final submission in _activeSubmissions) {
          submission.rejection = error;
        }
        _activeSubmissions.clear();
        onRejected?.call(sent.value, error);
        conflicted = false;
        continue;
      }
      _active = null;
      _activeSubmissions.clear();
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
