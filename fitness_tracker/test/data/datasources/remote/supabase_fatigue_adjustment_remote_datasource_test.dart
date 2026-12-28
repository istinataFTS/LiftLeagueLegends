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
    // The server got it at 10:00; this phone's clock said 10:30.
    'created_at': '2026-12-20T10:00:00+00:00',
    'made_at': '2026-12-20T10:30:00+00:00',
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
          madeAt: DateTime.utc(2026, 12, 20, 10, 30),
        ),
      );
    },
  );

  test(
    'insert sends the time on the phone; created_at is the server\'s',
    () async {
      server.respond = (_) => row;

      final FatigueAdjustment saved = await sut.insert(
        'user-1',
        muscle: 'chest',
        deltaPoints: -10,
        // Local, as the phone's clock gives it: sent as is, the server would
        // read it hours off.
        madeAt: DateTime.utc(2026, 12, 20, 10, 30).toLocal(),
      );

      final FakeSupabaseRequest request = server.requests.single;
      expect(request.method, 'POST');
      expect(request.uri.path, '/rest/v1/fatigue_adjustments');
      expect(request.json, <String, dynamic>{
        'user_id': 'user-1',
        'muscle': 'chest',
        'delta_points': -10,
        'made_at': '2026-12-20T10:30:00.000Z',
      });
      expect(saved.madeAt, DateTime.utc(2026, 12, 20, 10, 30));
    },
  );
}
