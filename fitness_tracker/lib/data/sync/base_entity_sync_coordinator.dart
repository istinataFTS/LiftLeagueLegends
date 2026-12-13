import 'dart:async';

import '../../core/enums/sync_status.dart';
import '../../core/logging/app_logger.dart';
import '../../domain/entities/entity_sync_metadata.dart';
import '../../domain/entities/pending_sync_delete.dart';
import '../datasources/local/pending_sync_delete_local_datasource.dart';
import 'entity_sync_batch_failure.dart';
import 'entity_sync_descriptor.dart';

abstract class BaseEntitySyncCoordinator<T> {
  final PendingSyncDeleteLocalDataSource pendingSyncDeleteLocalDataSource;

  const BaseEntitySyncCoordinator({
    required this.pendingSyncDeleteLocalDataSource,
  });

  /// Background write-through uploads, chained so they reach the server in
  /// the order the local writes happened. One chain for every entity type:
  /// an exercise created just before a set that uses it is uploaded first,
  /// which keeps the server's foreign keys satisfied.
  static Future<void> _remoteWrites = Future<void>.value();

  bool get isRemoteSyncEnabled;

  EntitySyncDescriptor get descriptor;

  String getEntityId(T entity);

  EntitySyncMetadata getSyncMetadata(T entity);

  /// When [entity] was last changed locally. Compared before `markAsSynced`
  /// to tell whether the row changed while its upload was in flight.
  DateTime getUpdatedAt(T entity);

  T buildAddedLocalEntity(T entity, DateTime now);

  T buildUpdatedLocalEntity({
    required T entity,
    required T? existingLocal,
    required DateTime now,
  });

  Future<void> insertLocal(T entity);

  Future<void> updateLocal(T entity);

  Future<T?> getLocalById(String id);

  Future<void> deleteLocal(String id);

  Future<List<T>> getPendingSyncEntities();

  Future<T> upsertRemote(T entity);

  Future<void> deleteRemote({
    required String localId,
    required String? serverId,
  });

  Future<void> markAsSynced({
    required String localId,
    required String serverId,
    required DateTime syncedAt,
  });

  Future<void> markAsPendingUpload(
    String localId, {
    required String errorMessage,
  });

  Future<void> markAsPendingUpdate(
    String localId, {
    required String errorMessage,
  });

  Future<void> markAsPendingDelete(String localId);

  EntitySyncMetadata buildAddedSyncMetadata(
    EntitySyncMetadata currentMetadata,
  ) {
    return currentMetadata.copyWith(
      status: isRemoteSyncEnabled
          ? SyncStatus.pendingUpload
          : SyncStatus.localOnly,
      clearLastSyncError: true,
    );
  }

  EntitySyncMetadata buildUpdatedSyncMetadata({
    required EntitySyncMetadata incomingMetadata,
    required EntitySyncMetadata? existingLocalMetadata,
  }) {
    final wasPreviouslySynced = existingLocalMetadata?.isSynced ?? false;

    return EntitySyncMetadata(
      serverId: existingLocalMetadata?.serverId ?? incomingMetadata.serverId,
      status: isRemoteSyncEnabled
          ? (wasPreviouslySynced
                ? SyncStatus.pendingUpdate
                : SyncStatus.pendingUpload)
          : SyncStatus.localOnly,
      lastSyncedAt: existingLocalMetadata?.lastSyncedAt,
    );
  }

  /// Write-through entities whose metadata is `localOnly` (e.g. any write
  /// that intentionally opts out of remote sync) are already in their
  /// terminal state once the local insert lands. Pushing them anyway just
  /// produces an `AuthSyncException: unauthenticated` per row from the
  /// remote DTO's `user_id` check, spamming the logs with a failure that is
  /// by design and that the user has no way to act on. The next legitimate
  /// sync drains any rows that legitimately need to be uploaded.
  bool _shouldAttemptRemotePush(T localEntity) {
    return isRemoteSyncEnabled &&
        getSyncMetadata(localEntity).status != SyncStatus.localOnly;
  }

  /// Writes [entity] locally, then starts its upload in the background.
  /// Returns once the local insert has landed; the row stays
  /// `pendingUpload` until the upload marks it synced.
  Future<void> persistAdded(T entity) async {
    final localEntity = buildAddedLocalEntity(entity, DateTime.now());

    await insertLocal(localEntity);

    if (!_shouldAttemptRemotePush(localEntity)) {
      return;
    }

    final String localId = getEntityId(localEntity);
    _startRemoteWrite(
      () => _pushWrite(
        localEntity,
        operation: 'upload',
        markPending: (errorMessage) =>
            markAsPendingUpload(localId, errorMessage: errorMessage),
      ),
    );
  }

  /// Writes [entity] locally, then starts its upload in the background.
  /// Returns once the local update has landed.
  Future<void> persistUpdated(T entity) async {
    final existingLocal = await getLocalById(getEntityId(entity));
    final wasPreviouslySynced = existingLocal != null
        ? getSyncMetadata(existingLocal).isSynced
        : false;

    final localEntity = buildUpdatedLocalEntity(
      entity: entity,
      existingLocal: existingLocal,
      now: DateTime.now(),
    );

    await updateLocal(localEntity);

    if (!_shouldAttemptRemotePush(localEntity)) {
      return;
    }

    final String localId = getEntityId(localEntity);
    _startRemoteWrite(
      () => _pushWrite(
        localEntity,
        operation: 'update',
        markPending: (errorMessage) => wasPreviouslySynced
            ? markAsPendingUpdate(localId, errorMessage: errorMessage)
            : markAsPendingUpload(localId, errorMessage: errorMessage),
      ),
    );
  }

  /// Marks the row deleted locally (or removes a never-synced row), then
  /// flushes queued remote deletes in the background. Returns once the
  /// local change has landed.
  Future<void> persistDeleted(String id) async {
    final existingLocal = await getLocalById(id);
    if (existingLocal == null) {
      return;
    }

    if (_shouldQueueRemoteDelete(existingLocal)) {
      await pendingSyncDeleteLocalDataSource.enqueue(
        PendingSyncDelete(
          id: _buildDeleteOperationId(id),
          entityType: descriptor.entityType,
          localEntityId: id,
          serverEntityId: getSyncMetadata(existingLocal).serverId,
          createdAt: DateTime.now(),
        ),
      );

      await markAsPendingDelete(id);
    } else {
      await deleteLocal(id);
    }

    if (!isRemoteSyncEnabled) {
      return;
    }

    _startRemoteWrite(_flushPendingDeletesInBackground);
  }

  // ---------------------------------------------------------------------------
  // Pull (remote → local)
  // ---------------------------------------------------------------------------

  /// Fetches all remote rows for [userId] modified after [since] (or all rows
  /// when [since] is null) and upserts them into the local store.
  ///
  /// **Conflict rule — local wins when dirty, remote wins otherwise:**
  /// If the local copy of an entity has a pending sync modification
  /// (`hasPendingSync == true`), that offline change is preserved and the
  /// remote version is skipped.  This prevents a concurrent pull from
  /// silently discarding work the user did while offline.
  ///
  /// > **Single-device limitation (pre-GA):** Conflict detection relies on
  /// > matching the remote entity's ID to the local primary key.  When a
  /// > local entity's primary key differs from its server ID (i.e. it was
  /// > created offline and not yet pushed), a remote copy of the same entity
  /// > arriving via pull would be inserted as a new row rather than merged.
  /// > In practice this scenario only occurs during simultaneous multi-device
  /// > edits, which are out of scope for the current release.
  Future<List<T>> fetchSince({required String userId, DateTime? since});

  Future<void> pullRemoteChanges({
    required String userId,
    DateTime? since,
  }) async {
    if (!isRemoteSyncEnabled) {
      return;
    }

    final remoteEntities = await fetchSince(userId: userId, since: since);

    if (remoteEntities.isEmpty) {
      return;
    }

    AppLogger.info(
      'Pull: fetched ${remoteEntities.length} ${descriptor.entityLabel}(s) '
      'for userId=$userId since=${since?.toIso8601String() ?? 'epoch'}',
      category: 'sync',
    );

    // Build a set of server IDs that have pending local modifications so we
    // can skip them below (local wins over remote for dirty entities).
    final pendingEntities = await getPendingSyncEntities();
    final dirtyServerIds = pendingEntities
        .map((e) => getSyncMetadata(e).serverId)
        .whereType<String>()
        .toSet();

    int inserted = 0;
    int updated = 0;
    int skipped = 0;

    for (final remoteEntity in remoteEntities) {
      final remoteId = getEntityId(remoteEntity);

      // Local wins: preserve pending offline edits.
      if (dirtyServerIds.contains(remoteId)) {
        skipped++;
        continue;
      }

      final wasInserted = await persistRemotePulledRow(remoteEntity);
      if (wasInserted) {
        inserted++;
      } else {
        updated++;
      }
    }

    AppLogger.info(
      'Pull complete for ${descriptor.entityLabel}: '
      'inserted=$inserted updated=$updated skipped=$skipped',
      category: 'sync',
    );
  }

  /// Persists a single remote-pulled entity into local storage.
  ///
  /// Default behaviour: insert if no local row matches by id, otherwise
  /// update by id. Returns `true` when a row was inserted.
  ///
  /// Subclasses can override this hook to add reconciliation for secondary
  /// uniqueness constraints (e.g. `UNIQUE(name, owner)` on exercises and
  /// meals) that the by-id lookup does not detect.
  Future<bool> persistRemotePulledRow(T remote) async {
    final existing = await getLocalById(getEntityId(remote));
    if (existing != null) {
      await updateLocal(remote);
      return false;
    }
    await insertLocal(remote);
    return true;
  }

  Future<void> syncPendingChanges() async {
    if (!isRemoteSyncEnabled) {
      return;
    }

    // Let write-through uploads that are still in flight finish first, so
    // this push never races an older copy of the same row to the server.
    await _remoteWrites;

    final pendingEntities = await getPendingSyncEntities();
    final List<String> failedUpsertEntityIds = <String>[];

    for (final entity in pendingEntities) {
      if (getSyncMetadata(entity).status == SyncStatus.pendingDelete) {
        continue;
      }

      try {
        final remoteEntity = await upsertRemote(entity);
        await _markSyncedIfUnchanged(entity, remoteEntity);
      } catch (error, stackTrace) {
        failedUpsertEntityIds.add(getEntityId(entity));

        _logSyncFailure('push', getEntityId(entity), error, stackTrace);
        await _recordPushFailure(
          'push',
          getEntityId(entity),
          () => _markEntitySyncFailure(entity, errorMessage: error.toString()),
        );
      }
    }

    final List<String> failedDeleteEntityIds = await flushPendingDeletes();

    if (failedUpsertEntityIds.isNotEmpty || failedDeleteEntityIds.isNotEmpty) {
      throw EntitySyncBatchFailure(
        entityLabel: descriptor.entityLabel,
        failedUpsertEntityIds: failedUpsertEntityIds,
        failedDeleteEntityIds: failedDeleteEntityIds,
      );
    }
  }

  Future<List<String>> flushPendingDeletes() async {
    final operations = await pendingSyncDeleteLocalDataSource
        .getPendingByEntityType(descriptor.entityType);
    final List<String> failedDeleteEntityIds = <String>[];

    for (final operation in operations) {
      try {
        await deleteRemote(
          localId: operation.localEntityId,
          serverId: operation.serverEntityId,
        );

        await pendingSyncDeleteLocalDataSource.remove(operation.id);
        await deleteLocal(operation.localEntityId);
      } catch (error, stackTrace) {
        failedDeleteEntityIds.add(operation.localEntityId);

        _logSyncFailure('delete', operation.localEntityId, error, stackTrace);
        await pendingSyncDeleteLocalDataSource.markAttempted(
          operation.id,
          attemptedAt: DateTime.now(),
          errorMessage: error.toString(),
        );
      }
    }

    return failedDeleteEntityIds;
  }

  // ---------------------------------------------------------------------------
  // Background write-through
  // ---------------------------------------------------------------------------

  /// Starts [push] after every write-through upload queued before it,
  /// without making the caller wait: the local write has already landed,
  /// and the row stays pending until [push] marks it synced.
  ///
  /// This is not the startup fire-and-forget that KNOWN_ISSUES.md
  /// `#fire-and-forget-futures-in-startup-cause-race-conditions` forbids:
  /// - it runs after a user write, never during DI bootstrap, so nothing
  ///   reads state that is still being initialised;
  /// - [push] catches every error and leaves the row pending for the next
  ///   sync. The `catchError` below only keeps the chain alive if a later
  ///   change breaks that rule;
  /// - ordering is guarded twice: the chain keeps uploads in write order,
  ///   and [_markSyncedIfUnchanged] skips `markAsSynced` when the row moved
  ///   on while its upload was in flight.
  void _startRemoteWrite(Future<void> Function() push) {
    final Future<void> next = _remoteWrites.then((_) => push()).catchError((
      Object error,
      StackTrace stackTrace,
    ) {
      AppLogger.warning(
        'Background ${descriptor.entityLabel} write threw past its own '
        'error handling; the next sync retries it',
        category: 'sync',
        error: error,
        stackTrace: stackTrace,
      );
    });
    _remoteWrites = next;
    unawaited(next);
  }

  /// Uploads [pushed] and records the outcome. Never throws.
  Future<void> _pushWrite(
    T pushed, {
    required String operation,
    required Future<void> Function(String errorMessage) markPending,
  }) async {
    final String localId = getEntityId(pushed);

    try {
      final T remoteEntity = await upsertRemote(pushed);
      await _markSyncedIfUnchanged(pushed, remoteEntity);
    } catch (error, stackTrace) {
      _logSyncFailure(operation, localId, error, stackTrace);
      await _recordPushFailure(
        operation,
        localId,
        () => markPending(error.toString()),
      );
    }
  }

  /// Marks [pushed] synced unless the local row moved on while it was being
  /// uploaded: edited again (a different `updatedAt`), deleted, or queued
  /// for delete. Such a row keeps its pending status, so the next push
  /// uploads the newer copy.
  Future<void> _markSyncedIfUnchanged(T pushed, T remoteEntity) async {
    final String localId = getEntityId(pushed);
    final T? current = await getLocalById(localId);

    if (current == null ||
        getSyncMetadata(current).status == SyncStatus.pendingDelete ||
        !getUpdatedAt(current).isAtSameMomentAs(getUpdatedAt(pushed))) {
      AppLogger.info(
        'Skipped markAsSynced for ${descriptor.entityLabel} id=$localId: '
        'the row changed while its upload was in flight',
        category: 'sync',
      );
      return;
    }

    final EntitySyncMetadata remoteMetadata = getSyncMetadata(remoteEntity);
    await markAsSynced(
      localId: localId,
      serverId: remoteMetadata.serverId ?? getEntityId(remoteEntity),
      syncedAt: DateTime.now(),
    );
  }

  /// Records a failed upload on the row, unless the row was deleted, or
  /// queued for delete, while the upload was in flight: marking it pending
  /// again would bring it back on screen and upload it again. Never throws.
  Future<void> _recordPushFailure(
    String operation,
    String localId,
    Future<void> Function() markPending,
  ) async {
    try {
      final T? current = await getLocalById(localId);
      if (current == null ||
          getSyncMetadata(current).status == SyncStatus.pendingDelete) {
        return;
      }

      await markPending();
    } catch (error, stackTrace) {
      _logSyncFailure('$operation bookkeeping', localId, error, stackTrace);
    }
  }

  Future<void> _flushPendingDeletesInBackground() async {
    try {
      await flushPendingDeletes();
    } catch (error, stackTrace) {
      AppLogger.warning(
        'Background delete flush for ${descriptor.entityLabel} failed; '
        'the deletes stay queued for the next sync',
        category: 'sync',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// Logs the *underlying* cause of a per-entity sync failure.
  ///
  /// The entity is re-queued for retry (so this is a recoverable warning,
  /// not an error), but without this the only signal that ever surfaced was
  /// the orchestrator's aggregate [EntitySyncBatchFailure], which lists IDs
  /// with no root cause — making server-side rejections (RLS, schema, FK)
  /// effectively undiagnosable from logs.
  void _logSyncFailure(
    String operation,
    String entityId,
    Object error,
    StackTrace stackTrace,
  ) {
    AppLogger.warning(
      'Sync $operation failed for ${descriptor.entityLabel} id=$entityId; '
      'entity re-queued for retry',
      category: 'sync',
      error: error,
      stackTrace: stackTrace,
    );
  }

  Future<void> _markEntitySyncFailure(
    T entity, {
    required String errorMessage,
  }) async {
    final localId = getEntityId(entity);
    final status = getSyncMetadata(entity).status;

    if (status == SyncStatus.pendingUpdate) {
      await markAsPendingUpdate(localId, errorMessage: errorMessage);
      return;
    }

    await markAsPendingUpload(localId, errorMessage: errorMessage);
  }

  bool _shouldQueueRemoteDelete(T entity) {
    final metadata = getSyncMetadata(entity);

    return metadata.serverId != null ||
        metadata.isSynced ||
        metadata.hasPendingSync;
  }

  String _buildDeleteOperationId(String localEntityId) {
    final timestamp = DateTime.now().microsecondsSinceEpoch;
    return '${descriptor.operationKey}_delete_${localEntityId}_$timestamp';
  }
}
