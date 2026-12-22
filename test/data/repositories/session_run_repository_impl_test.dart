import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:pahlevani/data/repositories_impl/progression_repository_impl.dart';
import 'package:pahlevani/data/repositories_impl/session_run_repository_impl.dart';
import 'package:pahlevani/domain/entities/auth/app_user.dart';

import '../../fakes/fake_auth_repository.dart';
import '../../fakes/fake_progression.dart';
import '../../fakes/ladder_seed.dart';

class _Auth extends FakeAuthRepository {
  AppUser? user = const AppUser(id: 'sheyda');

  @override
  AppUser? get currentUser => user;
}

void main() {
  late Directory dir;
  late FakeProgressionRemote remote;
  late _Auth auth;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('session_runs');
    Hive.init(dir.path);
    remote = FakeProgressionRemote();
    auth = _Auth();
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
    await dir.delete(recursive: true);
  });

  SessionRunRepositoryImpl repository() =>
      SessionRunRepositoryImpl(remote: remote, auth: auth);

  final first = ladderRun([30, 30], [30, 28],
      at: DateTime.utc(2026, 12, 1, 9, 30, 15, 123, 456));

  test('offline: kept on the phone, sent once with the next sync', () async {
    remote.offline = true;
    await repository().save(first);
    await repository().sync();
    expect(remote.runs, isEmpty);

    remote.offline = false;
    // A new instance: the app was closed in between.
    final reopened = repository();
    expect(await reopened.getRuns(), hasLength(1));
    await reopened.sync();
    await reopened.sync();
    expect(remote.runs, hasLength(1));
    final sent = remote.saveCalls;
    await reopened.sync();
    expect(remote.saveCalls, sent, reason: 'a sent run is not sent again');
    expect(await reopened.getRuns(), hasLength(1));
  });

  test('a run comes back from the server exactly as it was', () async {
    await repository().save(first);
    await repository().sync();
    await Hive.box<String>(SessionRunRepositoryImpl.boxName).clear();
    await repository().sync();
    final runs = await repository().getRuns();
    expect(runs.single.sets, first.sets);
    expect(runs.single.ladders, first.ladders);
    expect(runs.single.completedAt, first.completedAt);
  });

  test('a run the server refuses stays, and does not block the next', () async {
    remote.refused.add('bad');
    final repo = repository();
    await repo
        .save(ladderRun([1], [1], title: 'bad', at: DateTime(2026, 1, 1)));
    await repo.save(first);
    await repo.sync();
    expect(remote.runs, hasLength(1));
    expect(await repo.getRuns(), hasLength(2));
  });

  test('people sharing a phone do not see or send each other\'s runs',
      () async {
    remote.offline = true;
    await repository().save(first);
    await repository().sync();
    remote.offline = false;
    auth.user = const AppUser(id: 'ali');
    await repository().sync();
    expect(await repository().getRuns(), isEmpty);
    expect(remote.runs, isEmpty);
    auth.user = const AppUser(id: 'sheyda');
    await repository().sync();
    expect(remote.runs, hasLength(1));
  });

  test('signed out: nothing to read, and saving fails loudly', () async {
    auth.user = null;
    expect(await repository().getRuns(), isEmpty);
    expect(() => repository().save(first), throwsStateError);
  });

  group('ladders', () {
    final row = {
      'id': 7,
      'name': 'First push-up',
      'goal': 'full push-up',
      'progression_level': [
        for (final (position, level) in pushUpLadder.levels.indexed)
          {
            'id': level.id,
            'position': position + 1,
            'exercise_id': level.exerciseId,
            'standards': level.standards,
            'growth_percent': 12,
            'regress_below_percent': 80,
            'regress_below_set_percent': 70,
          }
      ].reversed.toList(),
    };

    test('are read in level order and kept for offline', () async {
      remote.ladders = [row];
      await ProgressionRepositoryImpl(remote: remote).sync();
      remote.offline = true;
      final reopened = ProgressionRepositoryImpl(remote: remote);
      await reopened.sync();
      expect(await reopened.getLadders(), {7: pushUpLadder});
    });

    test('a ladder deleted on the server goes', () async {
      remote.ladders = [row];
      final repo = ProgressionRepositoryImpl(remote: remote);
      await repo.sync();
      remote.ladders = [];
      await repo.sync();
      expect(await repo.getLadders(), isEmpty);
    });
  });
}
