import '../../core/enums/sync_trigger.dart';
import '../../domain/entities/app_session.dart';
import '../network/network_status_service.dart';
import 'remote_sync_runtime_policy.dart';

class RemoteSyncAvailabilityDecision {
  final bool isAllowed;
  final String reason;

  const RemoteSyncAvailabilityDecision({
    required this.isAllowed,
    required this.reason,
  });

  const RemoteSyncAvailabilityDecision.allowed()
    : isAllowed = true,
      reason = 'remote sync allowed';

  const RemoteSyncAvailabilityDecision.denied(this.reason) : isAllowed = false;
}

class RemoteSyncAvailability {
  final RemoteSyncRuntimePolicy runtimePolicy;
  final NetworkStatusService networkStatusService;

  const RemoteSyncAvailability({
    required this.runtimePolicy,
    required this.networkStatusService,
  });

  /// Reason given when the server login is gone
  /// ([AppSession.needsReauthentication]). Checked before the network
  /// probe, so no push or pull ever runs with only the anon key.
  static const String reauthenticationRequiredReason = 'sign in again to sync';

  Future<RemoteSyncAvailabilityDecision> evaluate({
    required AppSession session,
    required SyncTrigger trigger,
  }) async {
    if (!runtimePolicy.isRemoteSyncConfigured) {
      return const RemoteSyncAvailabilityDecision.denied(
        'remote backend not configured',
      );
    }

    if (session.needsReauthentication) {
      return const RemoteSyncAvailabilityDecision.denied(
        reauthenticationRequiredReason,
      );
    }

    final isNetworkAvailable = await networkStatusService.isNetworkAvailable();
    if (!isNetworkAvailable) {
      return const RemoteSyncAvailabilityDecision.denied('network unavailable');
    }

    if (session.requiresInitialCloudMigration &&
        trigger != SyncTrigger.initialSignIn) {
      return const RemoteSyncAvailabilityDecision.denied(
        'initial cloud migration is pending',
      );
    }

    return const RemoteSyncAvailabilityDecision.allowed();
  }
}
