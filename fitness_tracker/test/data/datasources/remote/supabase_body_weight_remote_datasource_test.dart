import 'package:fitness_tracker/data/datasources/remote/supabase_body_weight_remote_datasource.dart';
import 'package:fitness_tracker/domain/entities/body_weight.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fake_supabase_server.dart';

void main() {
  late FakeSupabaseServer server;
  late SupabaseBodyWeightRemoteDataSource sut;

  setUp(() async {
    server = await FakeSupabaseServer.start(
      respond: (_) => <String, dynamic>{
        'user_id': 'user-1',
        'weight_kg': 82,
        'weighed_at': '2026-12-19T10:00:00+00:00',
        'is_visible': false,
      },
    );
    sut = SupabaseBodyWeightRemoteDataSource(
      clientProvider: server.clientProvider,
    );
  });

  tearDown(() => server.close());

  group('upsert', () {
    test(
      'sends the weight and date but leaves visibility to the server',
      () async {
        await sut.upsert(
          'user-1',
          // Shown by default; the server's hidden setting must survive it.
          BodyWeight(weightKg: 82, weighedAt: DateTime.utc(2026, 12, 19, 10)),
        );

        final FakeSupabaseRequest request = server.requests.single;
        expect(request.method, 'POST');
        expect(request.uri.path, '/rest/v1/player_body_weights');
        expect(
          request.headers.value('prefer'),
          contains('resolution=merge-duplicates'),
        );
        expect(request.json, <String, dynamic>{
          'user_id': 'user-1',
          'weight_kg': 82.0,
          'weighed_at': '2026-12-19T10:00:00.000Z',
        });
      },
    );

    test('returns the visibility the server kept', () async {
      final BodyWeight saved = await sut.upsert(
        'user-1',
        BodyWeight(weightKg: 82, weighedAt: DateTime.utc(2026, 12, 19, 10)),
      );

      expect(saved.isVisible, isFalse);
      expect(saved.weightKg, 82);
    });
  });
}
