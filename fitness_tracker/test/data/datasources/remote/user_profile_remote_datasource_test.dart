import 'package:fitness_tracker/data/datasources/remote/noop_user_profile_remote_datasource.dart';
import 'package:fitness_tracker/data/datasources/remote/supabase_user_profile_remote_datasource.dart';
import 'package:fitness_tracker/data/datasources/remote/supabase_client_provider.dart';
import 'package:fitness_tracker/core/errors/sync_exceptions.dart';
import 'package:fitness_tracker/domain/entities/user_profile.dart';
import 'package:fitness_tracker/domain/entities/user_profile_summary.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../support/fake_supabase_server.dart';

class _MockSupabaseClientProvider extends Mock
    implements SupabaseClientProvider {}

void main() {
  // ---------------------------------------------------------------------------
  // NoopUserProfileRemoteDataSource
  // ---------------------------------------------------------------------------
  group('NoopUserProfileRemoteDataSource', () {
    late NoopUserProfileRemoteDataSource sut;

    setUp(() => sut = const NoopUserProfileRemoteDataSource());

    test('isConfigured is false', () => expect(sut.isConfigured, isFalse));

    test('getProfile returns null', () async {
      expect(await sut.getProfile('any-id'), isNull);
    });

    test('upsertProfile throws UnsupportedError', () async {
      final profile = _testProfile();
      expect(() => sut.upsertProfile(profile), throwsUnsupportedError);
    });
  });

  // ---------------------------------------------------------------------------
  // SupabaseUserProfileRemoteDataSource — isConfigured propagation
  // ---------------------------------------------------------------------------
  group('SupabaseUserProfileRemoteDataSource.isConfigured', () {
    test('mirrors clientProvider.isConfigured when false', () {
      final provider = _MockSupabaseClientProvider();
      when(() => provider.isConfigured).thenReturn(false);

      final sut = SupabaseUserProfileRemoteDataSource(clientProvider: provider);

      expect(sut.isConfigured, isFalse);
    });

    test('mirrors clientProvider.isConfigured when true', () {
      final provider = _MockSupabaseClientProvider();
      when(() => provider.isConfigured).thenReturn(true);

      final sut = SupabaseUserProfileRemoteDataSource(clientProvider: provider);

      expect(sut.isConfigured, isTrue);
    });
  });

  // ---------------------------------------------------------------------------
  // SupabaseUserProfileRemoteDataSource — getProfile when not configured
  // ---------------------------------------------------------------------------
  group('SupabaseUserProfileRemoteDataSource.getProfile unconfigured', () {
    test('returns null when not configured', () async {
      final provider = _MockSupabaseClientProvider();
      when(() => provider.isConfigured).thenReturn(false);

      final sut = SupabaseUserProfileRemoteDataSource(clientProvider: provider);

      expect(await sut.getProfile('any-id'), isNull);
    });
  });

  // ---------------------------------------------------------------------------
  // SupabaseUserProfileRemoteDataSource — upsertProfile when not configured
  // ---------------------------------------------------------------------------
  group('SupabaseUserProfileRemoteDataSource.upsertProfile unconfigured', () {
    test('throws RemoteSyncException when not configured', () async {
      final provider = _MockSupabaseClientProvider();
      when(() => provider.isConfigured).thenReturn(false);

      final sut = SupabaseUserProfileRemoteDataSource(clientProvider: provider);

      expect(
        () => sut.upsertProfile(_testProfile()),
        throwsA(isA<RemoteSyncException>()),
      );
    });
  });

  group('escapeLikePattern', () {
    test('matches underscores, percent signs and backslashes literally', () {
      expect(escapeLikePattern('a_b%c\\d'), 'a\\_b\\%c\\\\d');
    });

    test('leaves ordinary usernames alone', () {
      expect(escapeLikePattern('marin99'), 'marin99');
    });
  });

  // ---------------------------------------------------------------------------
  // SupabaseUserProfileRemoteDataSource against a stand-in server: what the
  // real client sends and what the app keeps from the answer.
  // ---------------------------------------------------------------------------
  group('SupabaseUserProfileRemoteDataSource on the wire', () {
    late FakeSupabaseServer server;
    late SupabaseUserProfileRemoteDataSource sut;

    setUp(() async {
      server = await FakeSupabaseServer.start();
      sut = SupabaseUserProfileRemoteDataSource(
        clientProvider: server.clientProvider,
      );
    });

    tearDown(() => server.close());

    String photoOf(String userId) =>
        '${server.url}/storage/v1/object/public/avatars/$userId/avatar.jpg';

    test('search matches "_" and "%" literally', () async {
      await sut.searchByUsername(' bob_1% ');

      final FakeSupabaseRequest request = server.requests.single;
      expect(request.uri.path, '/rest/v1/user_profiles');
      expect(request.uri.queryParameters['username'], r'ilike.%bob\_1\%%');
    });

    test('search keeps only photos stored in the player\'s own slot', () async {
      server.respond = (_) => <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'u1',
          'username': 'own_photo',
          'avatar_url': '${photoOf('u1')}?v=1766100000000',
        },
        <String, dynamic>{
          'id': 'u2',
          'username': 'elsewhere',
          'avatar_url': 'https://tracker.example/pixel.png',
        },
        <String, dynamic>{
          'id': 'u3',
          'username': 'borrowed',
          'avatar_url': photoOf('u1'),
        },
        <String, dynamic>{'id': 'u4', 'username': 'no_photo'},
      ];

      final List<UserProfileSummary> found = await sut.searchByUsername('o');

      expect(found.map((UserProfileSummary p) => p.avatarUrl), <String?>[
        '${photoOf('u1')}?v=1766100000000',
        null,
        null,
        null,
      ]);
    });

    test('a photo change sends only the link, for that one profile', () async {
      server.respond = (_) => <String, dynamic>{
        'id': 'u1',
        'username': 'renamed_elsewhere',
        'avatar_url': photoOf('u1'),
        'is_public': true,
        'created_at': '2026-12-01T00:00:00Z',
        'updated_at': '2026-12-20T00:00:00Z',
      };

      final UserProfile saved = await sut.updateAvatarUrl('u1', photoOf('u1'));

      final FakeSupabaseRequest request = server.requests.single;
      expect(request.method, 'PATCH');
      expect(request.uri.path, '/rest/v1/user_profiles');
      expect(request.uri.queryParameters['id'], 'eq.u1');
      expect(request.json, <String, dynamic>{'avatar_url': photoOf('u1')});
      expect(saved.username, 'renamed_elsewhere');
      expect(saved.avatarUrl, photoOf('u1'));
    });

    test('a profile keeps only a photo stored in its own slot', () async {
      server.respond = (_) => <String, dynamic>{
        'id': 'u2',
        'username': 'elsewhere',
        'avatar_url': 'https://tracker.example/pixel.png',
        'is_public': true,
        'created_at': '2026-12-01T00:00:00Z',
        'updated_at': '2026-12-01T00:00:00Z',
      };

      final UserProfile? profile = await sut.getProfile('u2');

      expect(profile?.username, 'elsewhere');
      expect(profile?.avatarUrl, isNull);
    });
  });
}

UserProfile _testProfile() {
  final now = DateTime(2025, 1, 1);
  return UserProfile(
    id: 'user-1',
    username: 'testuser',
    displayName: 'Test User',
    createdAt: now,
    updatedAt: now,
  );
}
