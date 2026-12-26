import 'dart:async';

import 'package:dartz/dartz.dart';
import 'package:fitness_tracker/core/errors/failures.dart';
import 'package:fitness_tracker/core/errors/sync_failures.dart';
import 'package:fitness_tracker/domain/entities/app_session.dart';
import 'package:fitness_tracker/domain/entities/app_user.dart';
import 'package:fitness_tracker/domain/entities/fatigue_adjustment.dart';
import 'package:fitness_tracker/domain/fatigue/adjustment_rules.dart';
import 'package:fitness_tracker/domain/fatigue/muscle_fatigue.dart';
import 'package:fitness_tracker/domain/repositories/app_session_repository.dart';
import 'package:fitness_tracker/domain/repositories/fatigue_adjustment_repository.dart';
import 'package:fitness_tracker/domain/usecases/fatigue/get_muscle_fatigue.dart';
import 'package:fitness_tracker/features/home/application/fatigue_adjustment_cubit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _Session extends Mock implements AppSessionRepository {}

class _Repo extends Mock implements FatigueAdjustmentRepository {}

class _Get extends Mock implements GetMuscleFatigue {}

void main() {
  late _Session session;
  late _Repo repo;
  late _Get getFatigue;
  final DateTime now = DateTime(2026, 12, 20, 12);

  FatigueReport report(double chest, {DateTime? adjustedAt}) => FatigueReport(
    at: now,
    personalSpeed: 1.0,
    muscles: <String, MuscleFatigue>{
      'chest': MuscleFatigue(
        muscle: 'chest',
        shownPercent: chest,
        slowPercent: chest,
        hoursUntilReady: 10,
        isOverreached: false,
        lastWorkedAt: now.subtract(const Duration(days: 1)),
        lastAdjustedAt: adjustedAt,
      ),
    },
  );

  FatigueAdjustmentCubit build() => FatigueAdjustmentCubit(
    sessionRepository: session,
    repository: repo,
    getMuscleFatigue: getFatigue,
  );

  setUp(() {
    session = _Session();
    repo = _Repo();
    getFatigue = _Get();
    when(() => session.getCurrentSession()).thenAnswer(
      (_) async => const Right(
        AppSession(
          user: AppUser(id: 'u1', email: 'a@b.c'),
        ),
      ),
    );
    when(() => getFatigue()).thenAnswer((_) async => Right(report(30)));
    when(
      () => repo.fetch('u1'),
    ).thenAnswer((_) async => const Right(<FatigueAdjustment>[]));
  });

  test('load shows the report with each muscle\'s range, then re-reads '
      'after fetching other phones\' adjustments', () async {
    final FatigueAdjustmentCubit cubit = build();
    await cubit.load();
    expect(cubit.state.report, report(30));
    expect(cubit.state.options['chest']!.maxRemove, 10);
    expect(cubit.state.options['chest']!.maxAdd, 20);
    verify(() => repo.fetch('u1')).called(1);
    verify(() => getFatigue()).called(2);
  });

  FatigueAdjustment saved(int delta) => FatigueAdjustment(
    id: 'a',
    muscle: 'chest',
    deltaPoints: delta,
    createdAt: now,
  );

  test('load tells the sheet when only the range changed', () async {
    // The other phone's adjustment, fetched after the first look, blocks the
    // muscle without moving any percentage.
    int reads = 0;
    when(() => getFatigue()).thenAnswer(
      (_) async => Right(report(30, adjustedAt: reads++ == 0 ? null : now)),
    );
    final FatigueAdjustmentCubit cubit = build();
    await cubit.load();

    expect(cubit.state.options['chest']!.block, AdjustmentBlock.usedRecently);
  });

  test('two states differ when only a range differs', () {
    FatigueAdjustmentState withRange(int maxAdd) => FatigueAdjustmentState(
      options: <String, AdjustmentOption>{
        'chest': AdjustmentOption.allowed(maxRemove: 10, maxAdd: maxAdd),
      },
    );
    expect(withRange(20), isNot(withRange(5)));
    expect(withRange(20), withRange(20));
  });

  test(
    'a first read that failed is forgotten once the next one works',
    () async {
      int reads = 0;
      when(() => getFatigue()).thenAnswer(
        (_) async => reads++ == 0
            ? const Left(DatabaseFailure('locked'))
            : Right(report(30)),
      );
      final FatigueAdjustmentCubit cubit = build();
      await cubit.load();

      expect(cubit.state.report, report(30));
      expect(cubit.state.errorMessage, isNull);
    },
  );

  test('adjust saves, re-reads and marks the sheet changed', () async {
    when(
      () => repo.add('u1', muscle: 'chest', deltaPoints: -10),
    ).thenAnswer((_) async => Right(saved(-10)));
    final FatigueAdjustmentCubit cubit = build();
    await cubit.load();
    when(() => getFatigue()).thenAnswer((_) async => Right(report(20)));

    expect(await cubit.adjust('chest', -10), isTrue);
    expect(cubit.state.changed, isTrue);
    expect(cubit.state.isSaving, isFalse);
    expect(cubit.state.report, report(20));
  });

  test('adjust refuses a change outside the range without calling the '
      'server', () async {
    final FatigueAdjustmentCubit cubit = build();
    await cubit.load();

    expect(await cubit.adjust('chest', -11), isFalse);
    expect(await cubit.adjust('chest', 21), isFalse);
    expect(await cubit.adjust('chest', 0), isFalse);
    verifyNever(
      () => repo.add(
        any(),
        muscle: any(named: 'muscle'),
        deltaPoints: any(named: 'deltaPoints'),
      ),
    );
  });

  test('offline: says it needs a connection', () async {
    when(
      () => repo.add('u1', muscle: 'chest', deltaPoints: 5),
    ).thenAnswer((_) async => const Left(NetworkSyncFailure('offline')));
    final FatigueAdjustmentCubit cubit = build();
    await cubit.load();

    expect(await cubit.adjust('chest', 5), isFalse);
    expect(cubit.state.errorMessage, FatigueMessages.offline);
    expect(cubit.state.changed, isFalse);
    expect(cubit.state.isSaving, isFalse);
  });

  test('a second try that works clears the message from the first', () async {
    when(
      () => repo.add('u1', muscle: 'chest', deltaPoints: 5),
    ).thenAnswer((_) async => const Left(NetworkSyncFailure('offline')));
    final FatigueAdjustmentCubit cubit = build();
    await cubit.load();
    await cubit.adjust('chest', 5);
    expect(cubit.state.errorMessage, FatigueMessages.offline);

    when(
      () => repo.add('u1', muscle: 'chest', deltaPoints: 5),
    ).thenAnswer((_) async => Right(saved(5)));
    expect(await cubit.adjust('chest', 5), isTrue);
    expect(cubit.state.errorMessage, isNull);
  });

  test('signed out while the sheet was open: not saved, and says so', () async {
    final FatigueAdjustmentCubit cubit = build();
    await cubit.load();
    when(
      () => session.getCurrentSession(),
    ).thenAnswer((_) async => const Left(SessionLookupFailure()));

    expect(await cubit.adjust('chest', 5), isFalse);
    expect(cubit.state.errorMessage, FatigueMessages.saveFailed);
    expect(cubit.state.isSaving, isFalse);
  });

  test('saved, but the answer was lost on a slow connection: shows it as '
      'saved', () async {
    when(
      () => repo.add('u1', muscle: 'chest', deltaPoints: 5),
    ).thenAnswer((_) async => const Left(NetworkSyncFailure('timed out')));
    final FatigueAdjustmentCubit cubit = build();
    await cubit.load();
    when(
      () => repo.fetch('u1'),
    ).thenAnswer((_) async => Right(<FatigueAdjustment>[saved(5)]));
    when(
      () => getFatigue(),
    ).thenAnswer((_) async => Right(report(35, adjustedAt: now)));

    expect(await cubit.adjust('chest', 5), isTrue);
    expect(cubit.state.errorMessage, isNull);
    expect(cubit.state.changed, isTrue);
    expect(cubit.state.isSaving, isFalse);
    expect(cubit.state.report, report(35, adjustedAt: now));
  });

  test('refused because another phone used this week\'s change: fetches it, '
      'blocks the muscle and says so', () async {
    when(
      () => repo.add('u1', muscle: 'chest', deltaPoints: 5),
    ).thenAnswer((_) async => const Left(RemoteSyncFailure('refused')));
    final FatigueAdjustmentCubit cubit = build();
    await cubit.load();
    when(
      () => getFatigue(),
    ).thenAnswer((_) async => Right(report(40, adjustedAt: now)));

    expect(await cubit.adjust('chest', 5), isFalse);
    verify(() => repo.fetch('u1')).called(2);
    expect(cubit.state.options['chest']!.isAllowed, isFalse);
    expect(cubit.state.errorMessage, FatigueMessages.usedThisWeek);
    expect(cubit.state.isSaving, isFalse);
  });

  test('a change picked just before another phone\'s arrived is not sent, and '
      'the sheet says why', () async {
    final FatigueAdjustmentCubit cubit = build();
    when(
      () => getFatigue(),
    ).thenAnswer((_) async => Right(report(40, adjustedAt: now)));
    await cubit.load();

    expect(await cubit.adjust('chest', 5), isFalse);
    expect(cubit.state.errorMessage, FatigueMessages.usedThisWeek);
    verifyNever(
      () => repo.add(
        any(),
        muscle: any(named: 'muscle'),
        deltaPoints: any(named: 'deltaPoints'),
      ),
    );
  });

  test('any other refusal: says it could not save', () async {
    when(
      () => repo.add('u1', muscle: 'chest', deltaPoints: 5),
    ).thenAnswer((_) async => const Left(RemoteSyncFailure('down')));
    final FatigueAdjustmentCubit cubit = build();
    await cubit.load();

    expect(await cubit.adjust('chest', 5), isFalse);
    expect(cubit.state.errorMessage, FatigueMessages.saveFailed);
  });

  test('closing the sheet while a change is being saved still reports it '
      'saved', () async {
    final Completer<void> server = Completer<void>();
    when(() => repo.add('u1', muscle: 'chest', deltaPoints: 5)).thenAnswer((
      _,
    ) async {
      await server.future;
      return Right(saved(5));
    });
    final FatigueAdjustmentCubit cubit = build();
    await cubit.load();
    unawaited(cubit.adjust('chest', 5));
    await pumpEventQueue();

    final Future<bool> changed = cubit.finish();
    server.complete();

    expect(await changed, isTrue);
    expect(cubit.isClosed, isTrue);
  });

  test('a change from another phone, found when the sheet opened, counts as '
      'a change for the figure behind it', () async {
    int reads = 0;
    when(() => getFatigue()).thenAnswer(
      (_) async =>
          Right(reads++ == 0 ? report(30) : report(20, adjustedAt: now)),
    );
    final FatigueAdjustmentCubit cubit = build();
    await cubit.load();

    expect(await cubit.finish(), isTrue);
  });

  test('closing the sheet without a change reports none', () async {
    final FatigueAdjustmentCubit cubit = build();
    await cubit.load();
    expect(await cubit.finish(), isFalse);
  });
}
