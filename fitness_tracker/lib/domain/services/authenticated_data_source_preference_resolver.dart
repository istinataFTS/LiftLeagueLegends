import '../../core/enums/data_source_preference.dart';

/// Decides where use cases read user data from.
///
/// Always the phone's SQLite copy ([DataSourcePreference.localOnly]). A
/// screen never waits on the server and works with no connection at all.
/// Remote changes reach SQLite through sync (launch, resume, pull-to-refresh),
/// and the app's sync-completion listener refreshes the blocs afterwards.
///
/// The `remoteThenLocal` branches in the repositories stay for explicit
/// callers; this resolver no longer selects them. It also no longer reads
/// the session, which saves an `app_metadata` lookup on every screen read.
class AuthenticatedDataSourcePreferenceResolver {
  const AuthenticatedDataSourcePreferenceResolver();

  Future<DataSourcePreference> resolveReadPreference() async {
    return DataSourcePreference.localOnly;
  }
}
