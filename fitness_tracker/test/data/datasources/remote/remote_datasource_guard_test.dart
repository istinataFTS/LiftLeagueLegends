import 'dart:async';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:fitness_tracker/core/constants/app_constants.dart';
import 'package:fitness_tracker/core/errors/sync_exceptions.dart';
import 'package:fitness_tracker/data/datasources/remote/remote_datasource_guard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthException, PostgrestException, StorageException;

void main() {
  group('RemoteDatasourceGuard', () {
    test('returns the action result', () async {
      expect(await RemoteDatasourceGuard.run(() async => 42), 42);
    });

    test('the request time limit is 10 seconds', () {
      expect(AppConstants.remoteRequestTimeout, const Duration(seconds: 10));
    });

    test('the bulk pull time limit is 60 seconds', () {
      expect(
        AppConstants.remoteBulkRequestTimeout,
        const Duration(seconds: 60),
      );
    });

    test(
      'a request that never answers fails as a network error at the time limit',
      () {
        fakeAsync((FakeAsync async) {
          Object? error;
          RemoteDatasourceGuard.run<int>(
            () => Completer<int>().future,
          ).then<void>(
            (_) {},
            onError: (Object e) {
              error = e;
            },
          );

          async.elapse(
            AppConstants.remoteRequestTimeout - const Duration(milliseconds: 1),
          );
          expect(error, isNull);

          async.elapse(const Duration(milliseconds: 1));
          expect(error, isA<NetworkSyncException>());
        });
      },
    );

    test('honours a custom time limit', () {
      fakeAsync((FakeAsync async) {
        int? result;
        Object? error;
        // A bulk pull that takes 30 s: past the 10 s default, inside 60 s.
        RemoteDatasourceGuard.run<int>(
          () => Future<int>.delayed(const Duration(seconds: 30), () => 7),
          timeout: const Duration(seconds: 60),
        ).then<void>(
          (int value) {
            result = value;
          },
          onError: (Object e) {
            error = e;
          },
        );

        async.elapse(const Duration(seconds: 30));

        expect(error, isNull);
        expect(result, 7);
      });
    });

    test('maps SocketException to NetworkSyncException', () async {
      await expectLater(
        RemoteDatasourceGuard.run<void>(
          () async => throw const SocketException('no route to host'),
        ),
        throwsA(isA<NetworkSyncException>()),
      );
    });

    test('maps AuthException to AuthSyncException', () async {
      await expectLater(
        RemoteDatasourceGuard.run<void>(
          () async => throw const AuthException('token expired'),
        ),
        throwsA(isA<AuthSyncException>()),
      );
    });

    test('maps PostgrestException to RemoteSyncException', () async {
      await expectLater(
        RemoteDatasourceGuard.run<void>(
          () async => throw const PostgrestException(message: 'boom'),
        ),
        throwsA(isA<RemoteSyncException>()),
      );
    });

    test('maps StorageException to RemoteSyncException', () async {
      await expectLater(
        RemoteDatasourceGuard.run<void>(
          () async => throw const StorageException('denied', statusCode: '403'),
        ),
        throwsA(
          isA<RemoteSyncException>().having(
            (RemoteSyncException e) => e.message,
            'message',
            'denied',
          ),
        ),
      );
    });

    test('passes sync exceptions through unchanged', () async {
      await expectLater(
        RemoteDatasourceGuard.run<void>(
          () async => throw const RemoteSyncException('username taken'),
        ),
        throwsA(
          isA<RemoteSyncException>().having(
            (RemoteSyncException e) => e.message,
            'message',
            'username taken',
          ),
        ),
      );
    });
  });
}
