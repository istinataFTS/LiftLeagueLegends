import 'dart:async';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/errors/sync_exceptions.dart';

class RemoteDatasourceGuard {
  const RemoteDatasourceGuard._();

  /// Runs one server request with a time limit ([timeout], by default
  /// [AppConstants.remoteRequestTimeout]) and maps transport errors to the
  /// sync exception types. A request that hits the limit becomes a
  /// [NetworkSyncException], which every offline-tolerant caller already
  /// treats as "use the phone's data". A timed-out write stays
  /// `pendingUpload` and is re-pushed by id on the next sync. Sync pulls
  /// that can download a whole table pass
  /// [AppConstants.remoteBulkRequestTimeout].
  static Future<T> run<T>(
    Future<T> Function() action, {
    Duration timeout = AppConstants.remoteRequestTimeout,
  }) async {
    try {
      return await action().timeout(timeout);
    } on AuthSyncException {
      rethrow;
    } on NetworkSyncException {
      rethrow;
    } on RemoteSyncException {
      rethrow;
    } on AuthException catch (e) {
      throw AuthSyncException(e.message, cause: e);
    } on PostgrestException catch (e) {
      throw RemoteSyncException(e.message, cause: e);
    } on StorageException catch (e) {
      throw RemoteSyncException(e.message, cause: e);
    } on SocketException catch (e) {
      throw NetworkSyncException(e.message, cause: e);
    } on TimeoutException catch (e) {
      throw NetworkSyncException(
        e.message ?? 'remote request timed out',
        cause: e,
      );
    }
  }
}
