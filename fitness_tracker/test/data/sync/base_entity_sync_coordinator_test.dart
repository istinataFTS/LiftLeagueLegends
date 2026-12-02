import 'dart:async';

import 'package:fitness_tracker/core/enums/sync_entity_type.dart';
import 'package:fitness_tracker/core/enums/sync_status.dart';
import 'package:fitness_tracker/data/datasources/local/pending_sync_delete_local_datasource.dart';
import 'package:fitness_tracker/data/sync/base_entity_sync_coordinator.dart';
import 'package:fitness_tracker/data/sync/entity_sync_batch_failure.dart';
import 'package:fitness_tracker/data/sync/entity_sync_descriptor.dart';
import 'package:fitness_tracker/domain/entities/entity_sync_metadata.dart';
import 'package:fitness_tracker/domain/entities/pending_sync_delete.dart';
import 'package:flutter_test/flutter_test.dart';

class TestSyncEntity {
  final String id;
  final EntitySyncMetadata syncMetadata;
  final DateTime? updatedAt;

  const TestSyncEntity({
    required this.id,
    required this.syncMetadata,
    this.updatedAt,
  });

  TestSyncEntity copyWith({
    String? id,
    EntitySyncMetadata? syncMetadata,
    DateTime? updatedAt,
  }) {
    return TestSyncEntity(
      id: id ?? this.id,
      syncMetadata: syncMetadata ?? this.syncMetadata,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

class InMemoryPendingSyncDeleteLocalDataSource
    implements PendingSyncDeleteLocalDataSource {
  final List<PendingSyncDelete> operations = <PendingSyncDelete>[];
  final List<String> removedIds = <String>[];
  final List<String> attemptedIds = <String>[];

  @override
  Future<void> enqueue(PendingSyncDelete operation) async {
    operations.add(operation);
  }

  @override
  Future<List<PendingSyncDelete>> getPendingByEntityType(
    SyncEntityType entityType,
  ) async {
    return operations
        .where((operation) => operation.entityType == entityType)
        .toList();
  }

  @override
  Future<void> markAttempted(
    String operationId, {
    required DateTime attemptedAt,
    String? errorMessage,
  }) async {
    attemptedIds.add(operationId);
  }

  @override
  Future<void> remove(String operationId) async {
    removedIds.add(operationId);
    operations.removeWhere((operation) => operation.id == operationId);
  }

  @override
  Future<void> clearAll() async {
    operations.clear();
    removedIds.clear();
    attemptedIds.clear();
  }

  @override
  Future<int> countAll() async => operations.length;
}

class TestEntitySyncCoordinator
    extends BaseEntitySyncCoordinator<TestSyncEntity> {
  static const EntitySyncDescriptor _descriptor = EntitySyncDescriptor(
    entityType: SyncEntityType.target,
    operationKey: 'test_entity',
    entityLabel: 'test entity',
  );

  final Map<String, TestSyncEntity> localStore = <String, TestSyncEntity>{};
  final Set<String> remoteUpsertFailures;
  final Set<String> remoteDeleteFailures;
  final List<String> remoteUpsertCalls = <String>[];
  final List<String> remoteDeleteCalls = <String>[];
  final List<String> syncedIds = <String>[];
  final List<String> pendingUploadIds = <String>[];
  final List<String> pendingUpdateIds = <String>[];
  final List<String> pendingDeleteIds = <String>[];

  /// When set, every remote upsert waits for it, so a test can look at the
  /// state while an upload is in flight.
  Completer<void>? upsertGate;

  /// Same as [upsertGate], for remote deletes.
  Completer<void>? deleteGate;

  TestEntitySyncCoordinator({
    required super.pendingSyncDeleteLocalDataSource,
    this.remoteUpsertFailures = const <String>{},
    this.remoteDeleteFailures = const <String>{},
  });

  @override
  bool get isRemoteSyncEnabled => true;

  @override
  EntitySyncDescriptor get descriptor => _descriptor;

  @override
  String getEntityId(TestSyncEntity entity) => entity.id;

  @override
  EntitySyncMetadata getSyncMetadata(TestSyncEntity entity) =>
      entity.syncMetadata;

  @override
  DateTime getUpdatedAt(TestSyncEntity entity) =>
      entity.updatedAt ?? DateTime.utc(2026);

  @override
  TestSyncEntity buildAddedLocalEntity(TestSyncEntity entity, DateTime now) {
    return entity.copyWith(
      syncMetadata: entity.syncMetadata.copyWith(
        status: SyncStatus.pendingUpload,
        clearLastSyncError: true,
      ),
    );
  }

  @override
  TestSyncEntity buildUpdatedLocalEntity({
    required TestSyncEntity entity,
    required TestSyncEntity? existingLocal,
    required DateTime now,
  }) {
    return entity;
  }

  @override
  Future<void> insertLocal(TestSyncEntity entity) async {
    localStore[entity.id] = entity;
  }

  @override
  Future<void> updateLocal(TestSyncEntity entity) async {
    localStore[entity.id] = entity;
  }

  @override
  Future<TestSyncEntity?> getLocalById(String id) async {
    return localStore[id];
  }

  @override
  Future<void> deleteLocal(String id) async {
    localStore.remove(id);
  }

  @override
  Future<List<TestSyncEntity>> getPendingSyncEntities() async {
    return localStore.values.toList();
  }

  @override
  Future<TestSyncEntity> upsertRemote(TestSyncEntity entity) async {
    remoteUpsertCalls.add(entity.id);

    final Completer<void>? gate = upsertGate;
    if (gate != null) {
      await gate.future;
    }

    if (remoteUpsertFailures.contains(entity.id)) {
      throw StateError('remote upsert failed for ${entity.id}');
    }

    return entity.copyWith(
      syncMetadata: entity.syncMetadata.copyWith(
        serverId: 'server-${entity.id}',
        status: SyncStatus.synced,
        clearLastSyncError: true,
      ),
    );
  }

  @override
  Future<List<TestSyncEntity>> fetchSince({
    required String userId,
    DateTime? since,
  }) async {
    // Not exercised in base-coordinator unit tests; pull-path is tested
    // separately via pullRemoteChanges integration tests.
    return const <TestSyncEntity>[];
  }

  @override
  Future<void> deleteRemote({
    required String localId,
    required String? serverId,
  }) async {
    remoteDeleteCalls.add(localId);

    final Completer<void>? gate = deleteGate;
    if (gate != null) {
      await gate.future;
    }

    if (remoteDeleteFailures.contains(localId)) {
      throw StateError('remote delete failed for $localId');
    }
  }

  @override
  Future<void> markAsSynced({
    required String localId,
    required String serverId,
    required DateTime syncedAt,
  }) async {
    syncedIds.add(localId);

    final existing = localStore[localId]!;
    localStore[localId] = existing.copyWith(
      syncMetadata: existing.syncMetadata.copyWith(
        serverId: serverId,
        status: SyncStatus.synced,
        lastSyncedAt: syncedAt,
        clearLastSyncError: true,
      ),
    );
  }

  @override
  Future<void> markAsPendingUpload(
    String localId, {
    required String errorMessage,
  }) async {
    pendingUploadIds.add(localId);

    final existing = localStore[localId]!;
    localStore[localId] = existing.copyWith(
      syncMetadata: existing.syncMetadata.copyWith(
        status: SyncStatus.pendingUpload,
        lastSyncError: errorMessage,
      ),
    );
  }

  @override
  Future<void> markAsPendingUpdate(
    String localId, {
    required String errorMessage,
  }) async {
    pendingUpdateIds.add(localId);

    final existing = localStore[localId]!;
    localStore[localId] = existing.copyWith(
      syncMetadata: existing.syncMetadata.copyWith(
        status: SyncStatus.pendingUpdate,
        lastSyncError: errorMessage,
      ),
    );
  }

  @override
  Future<void> markAsPendingDelete(String localId) async {
    pendingDeleteIds.add(localId);

    final existing = localStore[localId]!;
    localStore[localId] = existing.copyWith(
      syncMetadata: existing.syncMetadata.copyWith(
        status: SyncStatus.pendingDelete,
      ),
    );
  }
}

void main() {
  late InMemoryPendingSyncDeleteLocalDataSource pendingDeleteDataSource;
  late TestEntitySyncCoordinator coordinator;

  setUp(() {
    pendingDeleteDataSource = InMemoryPendingSyncDeleteLocalDataSource();
    coordinator = TestEntitySyncCoordinator(
      pendingSyncDeleteLocalDataSource: pendingDeleteDataSource,
    );
  });

  test(
    'syncPendingChanges continues after entity upsert failure, flushes deletes, and throws structured failure at end',
    () async {
      coordinator = TestEntitySyncCoordinator(
        pendingSyncDeleteLocalDataSource: pendingDeleteDataSource,
        remoteUpsertFailures: const <String>{'entity-1'},
      );

      coordinator.localStore['entity-1'] = const TestSyncEntity(
        id: 'entity-1',
        syncMetadata: EntitySyncMetadata(status: SyncStatus.pendingUpload),
      );
      coordinator.localStore['entity-2'] = const TestSyncEntity(
        id: 'entity-2',
        syncMetadata: EntitySyncMetadata(status: SyncStatus.pendingUpdate),
      );
      coordinator.localStore['entity-3'] = const TestSyncEntity(
        id: 'entity-3',
        syncMetadata: EntitySyncMetadata(
          status: SyncStatus.pendingDelete,
          serverId: 'server-entity-3',
        ),
      );

      await pendingDeleteDataSource.enqueue(
        PendingSyncDelete(
          id: 'delete-1',
          entityType: SyncEntityType.target,
          localEntityId: 'entity-3',
          serverEntityId: 'server-entity-3',
          createdAt: DateTime(2026, 3, 25),
        ),
      );

      await expectLater(
        coordinator.syncPendingChanges(),
        throwsA(
          isA<EntitySyncBatchFailure>()
              .having(
                (error) => error.failedUpsertEntityIds,
                'failedUpsertEntityIds',
                <String>['entity-1'],
              )
              .having(
                (error) => error.failedDeleteEntityIds,
                'failedDeleteEntityIds',
                isEmpty,
              )
              .having(
                (error) => error.message,
                'message',
                contains('failed to upsert 1 test entity entry (entity-1)'),
              ),
        ),
      );

      expect(coordinator.remoteUpsertCalls, <String>['entity-1', 'entity-2']);
      expect(coordinator.syncedIds, <String>['entity-2']);
      expect(coordinator.pendingUploadIds, <String>['entity-1']);
      expect(coordinator.remoteDeleteCalls, <String>['entity-3']);
      expect(pendingDeleteDataSource.removedIds, <String>['delete-1']);
      expect(coordinator.localStore.containsKey('entity-3'), isFalse);
    },
  );

  test(
    'syncPendingChanges preserves pending update status on retry failure',
    () async {
      coordinator = TestEntitySyncCoordinator(
        pendingSyncDeleteLocalDataSource: pendingDeleteDataSource,
        remoteUpsertFailures: const <String>{'entity-1'},
      );

      coordinator.localStore['entity-1'] = const TestSyncEntity(
        id: 'entity-1',
        syncMetadata: EntitySyncMetadata(
          status: SyncStatus.pendingUpdate,
          serverId: 'server-entity-1',
        ),
      );

      await expectLater(
        coordinator.syncPendingChanges(),
        throwsA(
          isA<EntitySyncBatchFailure>().having(
            (error) => error.failedUpsertEntityIds,
            'failedUpsertEntityIds',
            <String>['entity-1'],
          ),
        ),
      );

      expect(coordinator.pendingUpdateIds, <String>['entity-1']);
      expect(
        coordinator.localStore['entity-1']!.syncMetadata.status,
        SyncStatus.pendingUpdate,
      );
      expect(
        coordinator.localStore['entity-1']!.syncMetadata.lastSyncError,
        contains('remote upsert failed for entity-1'),
      );
    },
  );

  test('syncPendingChanges throws when pending deletes fail', () async {
    coordinator = TestEntitySyncCoordinator(
      pendingSyncDeleteLocalDataSource: pendingDeleteDataSource,
      remoteDeleteFailures: const <String>{'entity-3'},
    );

    coordinator.localStore['entity-3'] = const TestSyncEntity(
      id: 'entity-3',
      syncMetadata: EntitySyncMetadata(
        status: SyncStatus.pendingDelete,
        serverId: 'server-entity-3',
      ),
    );

    await pendingDeleteDataSource.enqueue(
      PendingSyncDelete(
        id: 'delete-1',
        entityType: SyncEntityType.target,
        localEntityId: 'entity-3',
        serverEntityId: 'server-entity-3',
        createdAt: DateTime(2026, 3, 25),
      ),
    );

    await expectLater(
      coordinator.syncPendingChanges(),
      throwsA(
        isA<EntitySyncBatchFailure>()
            .having(
              (error) => error.failedUpsertEntityIds,
              'failedUpsertEntityIds',
              isEmpty,
            )
            .having(
              (error) => error.failedDeleteEntityIds,
              'failedDeleteEntityIds',
              <String>['entity-3'],
            )
            .having(
              (error) => error.message,
              'message',
              contains('failed to delete 1 test entity entry (entity-3)'),
            ),
      ),
    );

    expect(coordinator.remoteDeleteCalls, <String>['entity-3']);
    expect(pendingDeleteDataSource.attemptedIds, <String>['delete-1']);
    expect(coordinator.localStore.containsKey('entity-3'), isTrue);
  });

  group('localOnly write-through guard', () {
    // Regression for the boot-time AuthSyncException log spam: rows whose
    // metadata is intentionally `localOnly` (e.g. guest-owned writes via
    // the guest-aware metadata builders) must NOT trigger an upsertRemote
    // call. Pushing them anyway just floods the logs with
    // "unauthenticated" failures that the user cannot act on.
    test('persistAdded skips remote push when metadata is localOnly', () async {
      final localOnlyCoordinator = _LocalOnlyAddedCoordinator(
        pendingSyncDeleteLocalDataSource: pendingDeleteDataSource,
      );

      await localOnlyCoordinator.persistAdded(
        const TestSyncEntity(
          id: 'guest-entity',
          syncMetadata: EntitySyncMetadata(status: SyncStatus.localOnly),
        ),
      );
      // Uploads run in the background; give one the chance to start.
      await pumpEventQueue();

      expect(
        localOnlyCoordinator.remoteUpsertCalls,
        isEmpty,
        reason:
            'localOnly rows are in their terminal state — pushing them just '
            'spams the log with intentional failures',
      );
      expect(localOnlyCoordinator.syncedIds, isEmpty);
      expect(localOnlyCoordinator.pendingUploadIds, isEmpty);
      expect(
        localOnlyCoordinator.localStore['guest-entity']!.syncMetadata.status,
        SyncStatus.localOnly,
      );
    });

    test('persistAdded still pushes when metadata is pendingUpload', () async {
      // Sanity check that the guard only fires on localOnly — normal
      // write-through must keep its existing push behaviour.
      await coordinator.persistAdded(
        const TestSyncEntity(
          id: 'normal-entity',
          syncMetadata: EntitySyncMetadata(status: SyncStatus.localOnly),
        ),
      );
      // The upload runs in the background; let it finish.
      await pumpEventQueue();

      // Base TestCoordinator's buildAddedLocalEntity rewrites status to
      // pendingUpload, so the push should run.
      expect(coordinator.remoteUpsertCalls, <String>['normal-entity']);
      expect(coordinator.syncedIds, <String>['normal-entity']);
    });

    test(
      'persistUpdated skips remote push when metadata is localOnly',
      () async {
        final localOnlyCoordinator = _LocalOnlyUpdatedCoordinator(
          pendingSyncDeleteLocalDataSource: pendingDeleteDataSource,
        );

        localOnlyCoordinator.localStore['guest-entity'] = const TestSyncEntity(
          id: 'guest-entity',
          syncMetadata: EntitySyncMetadata(status: SyncStatus.localOnly),
        );

        await localOnlyCoordinator.persistUpdated(
          const TestSyncEntity(
            id: 'guest-entity',
            syncMetadata: EntitySyncMetadata(status: SyncStatus.localOnly),
          ),
        );
        await pumpEventQueue();

        expect(localOnlyCoordinator.remoteUpsertCalls, isEmpty);
        expect(localOnlyCoordinator.pendingUpdateIds, isEmpty);
        expect(localOnlyCoordinator.pendingUploadIds, isEmpty);
      },
    );
  });

  group('background write-through', () {
    const Duration returnsWithin = Duration(seconds: 1);
    final DateTime firstWrite = DateTime(2026, 12, 2, 9);

    TestSyncEntity entity(String id) => TestSyncEntity(
      id: id,
      syncMetadata: const EntitySyncMetadata(status: SyncStatus.localOnly),
      updatedAt: firstWrite,
    );

    /// A gate the test opens itself; always opened at tear-down so a failed
    /// assertion cannot leave the shared upload queue blocked.
    Completer<void> gate() {
      final Completer<void> completer = Completer<void>();
      addTearDown(() {
        if (!completer.isCompleted) completer.complete();
      });
      return completer;
    }

    test(
      'persistAdded returns once the row is stored, before the upload finishes',
      () async {
        final Completer<void> upload = gate();
        coordinator.upsertGate = upload;

        await coordinator
            .persistAdded(entity('entity-1'))
            .timeout(returnsWithin);

        expect(
          coordinator.localStore['entity-1']!.syncMetadata.status,
          SyncStatus.pendingUpload,
        );
        await pumpEventQueue();
        expect(coordinator.remoteUpsertCalls, <String>['entity-1']);
        expect(coordinator.syncedIds, isEmpty);

        upload.complete();
        await pumpEventQueue();

        expect(coordinator.syncedIds, <String>['entity-1']);
        expect(
          coordinator.localStore['entity-1']!.syncMetadata.status,
          SyncStatus.synced,
        );
      },
    );

    test('persistUpdated returns before the upload finishes', () async {
      coordinator.localStore['entity-1'] = TestSyncEntity(
        id: 'entity-1',
        syncMetadata: const EntitySyncMetadata(
          status: SyncStatus.synced,
          serverId: 'server-entity-1',
        ),
        updatedAt: firstWrite,
      );
      final Completer<void> upload = gate();
      coordinator.upsertGate = upload;

      await coordinator
          .persistUpdated(
            TestSyncEntity(
              id: 'entity-1',
              syncMetadata: const EntitySyncMetadata(
                status: SyncStatus.pendingUpdate,
                serverId: 'server-entity-1',
              ),
              updatedAt: firstWrite.add(const Duration(minutes: 1)),
            ),
          )
          .timeout(returnsWithin);

      expect(coordinator.syncedIds, isEmpty);

      upload.complete();
      await pumpEventQueue();

      expect(coordinator.syncedIds, <String>['entity-1']);
    });

    test('persistDeleted returns before the remote delete finishes', () async {
      coordinator.localStore['entity-1'] = const TestSyncEntity(
        id: 'entity-1',
        syncMetadata: EntitySyncMetadata(
          status: SyncStatus.synced,
          serverId: 'server-entity-1',
        ),
      );
      final Completer<void> remoteDelete = gate();
      coordinator.deleteGate = remoteDelete;

      await coordinator.persistDeleted('entity-1').timeout(returnsWithin);

      expect(
        coordinator.localStore['entity-1']!.syncMetadata.status,
        SyncStatus.pendingDelete,
      );

      remoteDelete.complete();
      await pumpEventQueue();

      expect(coordinator.remoteDeleteCalls, <String>['entity-1']);
      expect(coordinator.localStore.containsKey('entity-1'), isFalse);
    });

    test('a failed upload leaves the row pending with the error', () async {
      coordinator = TestEntitySyncCoordinator(
        pendingSyncDeleteLocalDataSource: pendingDeleteDataSource,
        remoteUpsertFailures: const <String>{'entity-1'},
      );

      await coordinator.persistAdded(entity('entity-1'));
      await pumpEventQueue();

      final EntitySyncMetadata metadata =
          coordinator.localStore['entity-1']!.syncMetadata;
      expect(coordinator.syncedIds, isEmpty);
      expect(coordinator.pendingUploadIds, <String>['entity-1']);
      expect(metadata.status, SyncStatus.pendingUpload);
      expect(metadata.lastSyncError, contains('remote upsert failed'));
    });

    test(
      'markAsSynced is skipped when the row was edited during its upload',
      () async {
        final Completer<void> upload = gate();
        coordinator.upsertGate = upload;

        await coordinator
            .persistAdded(entity('entity-1'))
            .timeout(returnsWithin);
        await pumpEventQueue();

        // The user edits the row while the first upload is in flight.
        coordinator.localStore['entity-1'] = coordinator.localStore['entity-1']!
            .copyWith(updatedAt: firstWrite.add(const Duration(seconds: 5)));

        upload.complete();
        await pumpEventQueue();

        expect(coordinator.remoteUpsertCalls, <String>['entity-1']);
        expect(coordinator.syncedIds, isEmpty);
        expect(
          coordinator.localStore['entity-1']!.syncMetadata.status,
          SyncStatus.pendingUpload,
        );
      },
    );

    test(
      'markAsSynced is skipped when the row was queued for delete during its upload',
      () async {
        final Completer<void> upload = gate();
        coordinator.upsertGate = upload;

        await coordinator
            .persistAdded(entity('entity-1'))
            .timeout(returnsWithin);
        await pumpEventQueue();

        final TestSyncEntity stored = coordinator.localStore['entity-1']!;
        coordinator.localStore['entity-1'] = stored.copyWith(
          syncMetadata: stored.syncMetadata.copyWith(
            status: SyncStatus.pendingDelete,
          ),
        );

        upload.complete();
        await pumpEventQueue();

        expect(coordinator.syncedIds, isEmpty);
        expect(
          coordinator.localStore['entity-1']!.syncMetadata.status,
          SyncStatus.pendingDelete,
        );
      },
    );

    test(
      'a failed upload does not bring back a row queued for delete',
      () async {
        coordinator = TestEntitySyncCoordinator(
          pendingSyncDeleteLocalDataSource: pendingDeleteDataSource,
          remoteUpsertFailures: const <String>{'entity-1'},
        );
        final Completer<void> upload = gate();
        coordinator.upsertGate = upload;

        await coordinator
            .persistAdded(entity('entity-1'))
            .timeout(returnsWithin);
        await pumpEventQueue();

        final TestSyncEntity stored = coordinator.localStore['entity-1']!;
        coordinator.localStore['entity-1'] = stored.copyWith(
          syncMetadata: stored.syncMetadata.copyWith(
            status: SyncStatus.pendingDelete,
          ),
        );

        upload.complete();
        await pumpEventQueue();

        expect(coordinator.pendingUploadIds, isEmpty);
        expect(
          coordinator.localStore['entity-1']!.syncMetadata.status,
          SyncStatus.pendingDelete,
        );
      },
    );

    test(
      'uploads run one at a time, in the order the writes happened',
      () async {
        final Completer<void> first = gate();
        coordinator.upsertGate = first;

        await coordinator
            .persistAdded(entity('entity-1'))
            .timeout(returnsWithin);
        await coordinator
            .persistAdded(entity('entity-2'))
            .timeout(returnsWithin);
        await pumpEventQueue();

        expect(coordinator.remoteUpsertCalls, <String>['entity-1']);

        first.complete();
        await pumpEventQueue();

        expect(coordinator.remoteUpsertCalls, <String>['entity-1', 'entity-2']);
        expect(coordinator.syncedIds, <String>['entity-1', 'entity-2']);
      },
    );

    test(
      'syncPendingChanges waits for in-flight write-through uploads',
      () async {
        final Completer<void> upload = gate();
        coordinator.upsertGate = upload;

        await coordinator
            .persistAdded(entity('entity-1'))
            .timeout(returnsWithin);
        await pumpEventQueue();

        bool syncFinished = false;
        final Future<void> sync = coordinator.syncPendingChanges().whenComplete(
          () => syncFinished = true,
        );
        await pumpEventQueue();

        expect(coordinator.remoteUpsertCalls, <String>['entity-1']);
        expect(syncFinished, isFalse);

        upload.complete();
        await sync;

        expect(syncFinished, isTrue);
      },
    );

    test(
      'syncPendingChanges skips markAsSynced for a row edited during its push',
      () async {
        coordinator.localStore['entity-1'] = TestSyncEntity(
          id: 'entity-1',
          syncMetadata: const EntitySyncMetadata(
            status: SyncStatus.pendingUpload,
          ),
          updatedAt: firstWrite,
        );
        final Completer<void> upload = gate();
        coordinator.upsertGate = upload;

        final Future<void> sync = coordinator.syncPendingChanges();
        await pumpEventQueue();

        coordinator.localStore['entity-1'] = coordinator.localStore['entity-1']!
            .copyWith(updatedAt: firstWrite.add(const Duration(seconds: 5)));

        upload.complete();
        await sync;

        expect(coordinator.syncedIds, isEmpty);
        expect(
          coordinator.localStore['entity-1']!.syncMetadata.status,
          SyncStatus.pendingUpload,
        );
      },
    );
  });
}

/// TestCoordinator variant whose `buildAddedLocalEntity` preserves a
/// `localOnly` status (mirroring `guestAwareAddedSyncMetadata` for a
/// guest-owned write). Used to exercise the localOnly skip branch
/// without coupling the test to a specific entity type's helpers.
class _LocalOnlyAddedCoordinator extends TestEntitySyncCoordinator {
  _LocalOnlyAddedCoordinator({required super.pendingSyncDeleteLocalDataSource});

  @override
  TestSyncEntity buildAddedLocalEntity(TestSyncEntity entity, DateTime now) {
    return entity.copyWith(
      syncMetadata: entity.syncMetadata.copyWith(
        status: SyncStatus.localOnly,
        clearLastSyncError: true,
      ),
    );
  }
}

/// TestCoordinator variant whose `buildUpdatedLocalEntity` preserves a
/// `localOnly` status (mirroring `guestAwareUpdatedSyncMetadata`).
class _LocalOnlyUpdatedCoordinator extends TestEntitySyncCoordinator {
  _LocalOnlyUpdatedCoordinator({
    required super.pendingSyncDeleteLocalDataSource,
  });

  @override
  TestSyncEntity buildUpdatedLocalEntity({
    required TestSyncEntity entity,
    required TestSyncEntity? existingLocal,
    required DateTime now,
  }) {
    return entity.copyWith(
      syncMetadata: entity.syncMetadata.copyWith(
        status: SyncStatus.localOnly,
        clearLastSyncError: true,
      ),
    );
  }
}
