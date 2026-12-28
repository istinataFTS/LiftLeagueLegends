import 'package:fitness_tracker/core/errors/sync_exceptions.dart';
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

  group('updateVisibility', () {
    /// The row on the server; every write gives it a new `updated_at`.
    late Map<String, dynamic> row;

    /// What the server does with a write: only a row that matches every
    /// filter changes.
    List<Map<String, dynamic>> write(FakeSupabaseRequest request) {
      final String? expected = request.uri.queryParameters['updated_at'];
      if (expected != null && expected != 'eq.${row['updated_at']}') {
        return <Map<String, dynamic>>[];
      }
      row = <String, dynamic>{
        ...row,
        ...request.json as Map<String, dynamic>,
        'updated_at': '${row['updated_at']}'.replaceFirst('.1', '.2'),
      };
      return <Map<String, dynamic>>[row];
    }

    setUp(() {
      row = <String, dynamic>{
        'user_id': 'user-1',
        'weight_kg': 82,
        'weighed_at': '2026-12-19T10:00:00+00:00',
        'is_visible': false,
        'updated_at': '2026-12-19T10:00:00.123456+00:00',
      };
      server.respond = (FakeSupabaseRequest request) =>
          request.method == 'PATCH'
          ? write(request)
          : <Map<String, dynamic>>[row];
    });

    test('shows the weight', () async {
      expect((await sut.updateVisibility('user-1', true)).isVisible, isTrue);
      expect(row['is_visible'], isTrue);
    });

    test('hides the weight whatever changed since', () async {
      row['is_visible'] = true;
      expect((await sut.updateVisibility('user-1', false)).isVisible, isFalse);

      final FakeSupabaseRequest request = server.requests.single;
      expect(request.method, 'PATCH');
      expect(request.uri.queryParameters['user_id'], 'eq.user-1');
      expect(request.uri.queryParameters, isNot(contains('updated_at')));
    });

    test(
      'a "show" that arrives after a newer "hide" changes nothing',
      () async {
        // The "show" is held up on the network; the player hides the weight
        // meanwhile.
        server.respond = (FakeSupabaseRequest request) {
          if (request.method != 'PATCH') return <Map<String, dynamic>>[row];
          row = <String, dynamic>{
            ...row,
            'is_visible': false,
            'updated_at': '2026-12-19T10:00:09.654321+00:00',
          };
          return write(request);
        };

        await expectLater(
          sut.updateVisibility('user-1', true),
          throwsA(isA<RemoteSyncException>()),
        );
        expect(row['is_visible'], isFalse);
      },
    );
  });
}
