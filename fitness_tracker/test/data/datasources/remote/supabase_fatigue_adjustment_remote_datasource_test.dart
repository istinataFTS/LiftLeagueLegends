import 'package:fitness_tracker/data/datasources/remote/supabase_fatigue_adjustment_remote_datasource.dart';
import 'package:fitness_tracker/domain/entities/fatigue_adjustment.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fake_supabase_server.dart';

void main() {
  late FakeSupabaseServer server;
  late SupabaseFatigueAdjustmentRemoteDataSource sut;

  final Map<String, dynamic> row = <String, dynamic>{
    'id': 'a-1',
    'user_id': 'user-1',
    'muscle': 'chest',
    'delta_points': -10,
    'created_at': '2026-12-20T10:00:00+00:00',
  };

  setUp(() async {
    server = await FakeSupabaseServer.start();
    sut = SupabaseFatigueAdjustmentRemoteDataSource(
      clientProvider: server.clientProvider,
    );
  });

  tearDown(() => server.close());

  test(
    'fetchSince asks for the user\'s rows since a time, oldest first',
    () async {
      server.respond = (_) => <dynamic>[row];

      final List<FatigueAdjustment> list = await sut.fetchSince(
        'user-1',
        DateTime.utc(2026, 6, 23),
      );

      final FakeSupabaseRequest request = server.requests.single;
      expect(request.method, 'GET');
      expect(request.uri.path, '/rest/v1/fatigue_adjustments');
      expect(request.uri.queryParameters['user_id'], 'eq.user-1');
      expect(
        request.uri.queryParameters['created_at'],
        'gte.2026-06-23T00:00:00.000Z',
      );
      expect(request.uri.queryParameters['order'], 'created_at.asc.nullslast');
      expect(
        list.single,
        FatigueAdjustment(
          id: 'a-1',
          muscle: 'chest',
          deltaPoints: -10,
          createdAt: DateTime.utc(2026, 12, 20, 10),
        ),
      );
    },
  );

  test(
    'insert sends muscle and points only; the server sets the time',
    () async {
      server.respond = (_) => row;

      final FatigueAdjustment saved = await sut.insert(
        'user-1',
        muscle: 'chest',
        deltaPoints: -10,
      );

      final FakeSupabaseRequest request = server.requests.single;
      expect(request.method, 'POST');
      expect(request.uri.path, '/rest/v1/fatigue_adjustments');
      expect(request.json, <String, dynamic>{
        'user_id': 'user-1',
        'muscle': 'chest',
        'delta_points': -10,
      });
      expect(saved.createdAt, DateTime.utc(2026, 12, 20, 10));
    },
  );
}
