import 'dart:convert';
import 'dart:io';

import 'package:fitness_tracker/data/datasources/remote/supabase_client_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// One request a [FakeSupabaseServer] received.
class FakeSupabaseRequest {
  const FakeSupabaseRequest({
    required this.method,
    required this.uri,
    required this.headers,
    required this.body,
  });

  final String method;
  final Uri uri;
  final HttpHeaders headers;
  final String body;

  /// The request body read as JSON.
  dynamic get json => jsonDecode(body);
}

/// A local HTTP server standing in for a Supabase project, so a Supabase
/// datasource test checks the request the real client sends (path, filters,
/// body) instead of a mocked call chain.
///
/// Every request gets [respond]'s JSON with status 200 (201 for a POST).
///
/// Use it from `test`, not `testWidgets`: widget tests swap in an HTTP client
/// that answers every request with 400, so the request never arrives here.
class FakeSupabaseServer {
  FakeSupabaseServer._(this._server, this.respond);

  final HttpServer _server;

  /// The JSON body to answer [FakeSupabaseRequest] with.
  dynamic Function(FakeSupabaseRequest request) respond;

  final List<FakeSupabaseRequest> requests = <FakeSupabaseRequest>[];

  SupabaseClient? _client;

  static Future<FakeSupabaseServer> start({
    dynamic Function(FakeSupabaseRequest request)? respond,
  }) async {
    final HttpServer server = await HttpServer.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    final FakeSupabaseServer fake = FakeSupabaseServer._(
      server,
      respond ?? (_) => <dynamic>[],
    );
    server.listen(fake._handle);
    return fake;
  }

  String get url => 'http://${_server.address.host}:${_server.port}';

  /// A client provider whose client talks to this server.
  SupabaseClientProvider get clientProvider =>
      _FixedClientProvider(_client ??= _newClient());

  SupabaseClient _newClient() => SupabaseClient(
    url,
    'test-anon-key',
    authOptions: const AuthClientOptions(autoRefreshToken: false),
  );

  Future<void> close() async {
    await _client?.dispose();
    await _server.close(force: true);
  }

  Future<void> _handle(HttpRequest request) async {
    final String body = await utf8.decoder.bind(request).join();
    final FakeSupabaseRequest received = FakeSupabaseRequest(
      method: request.method,
      uri: request.uri,
      headers: request.headers,
      body: body,
    );
    requests.add(received);

    request.response
      ..statusCode = request.method == 'POST' ? 201 : 200
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(respond(received)));
    await request.response.close();
  }
}

class _FixedClientProvider extends SupabaseClientProvider {
  _FixedClientProvider(this.client) : super(isConfigured: true);

  @override
  final SupabaseClient client;
}
