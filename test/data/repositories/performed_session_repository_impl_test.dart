import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:pahlevani/data/repositories_impl/skill_repository_impl.dart';
import 'package:pahlevani/data/repositories_impl/performed_session_repository_impl.dart';
import 'package:pahlevani/data/datasources/skill/skill_remote_datasource.dart';
import 'package:pahlevani/data/mappers/skill_mapper.dart';
import 'package:pahlevani/domain/entities/auth/app_user.dart';

import '../../fakes/fake_auth_repository.dart';
import '../../fakes/fake_skill.dart';
import '../../fakes/skill_seed.dart';

class _Auth extends FakeAuthRepository {
  AppUser? user = const AppUser(id: 'sheyda');

  @override
  AppUser? get currentUser => user;
}

void main() {
  late Directory dir;
  late FakeSkillRemote remote;
  late _Auth auth;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('performed_sessions');
    Hive.init(dir.path);
    remote = FakeSkillRemote();
    auth = _Auth();
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
    await dir.delete(recursive: true);
  });

  PerformedSessionRepositoryImpl repository() =>
      PerformedSessionRepositoryImpl(remote: remote, auth: auth);

  final first = performed([30, 30], [30, 28],
      node: 10, at: DateTime.utc(2026, 12, 1, 9, 30, 15, 123, 456));

  test('offline: kept on the phone, sent once with the next sync', () async {
    remote.offline = true;
    await repository().save(first);
    await repository().sync();
    expect(remote.performed, isEmpty);

    remote.offline = false;
    // A new instance: the app was closed in between.
    final reopened = repository();
    expect(await reopened.getSessions(), hasLength(1));
    await reopened.sync();
    await reopened.sync();
    expect(remote.performed, hasLength(1));
    final sent = remote.saveCalls;
    await reopened.sync();
    expect(remote.saveCalls, sent, reason: 'a sent session is not sent again');
    expect(await reopened.getSessions(), hasLength(1));
  });

  test('a session comes back from the server exactly as it was', () async {
    await repository().save(first);
    await repository().sync();
    await Hive.box<String>(PerformedSessionRepositoryImpl.boxName).clear();
    await repository().sync();
    final sessions = await repository().getSessions();
    expect(sessions.single.items, first.items);
    expect(sessions.single.pathNodeId, 10);
    expect(sessions.single.startedAt, first.startedAt);
    expect(sessions.single.completedAt, first.completedAt);
  });

  test('a session the server refuses stays, and does not block the next',
      () async {
    remote.refused.add(99);
    final repo = repository();
    await repo.save(performed([1], [1], session: 99, at: DateTime(2026, 1, 1)));
    await repo.save(first);
    await repo.sync();
    expect(remote.performed, hasLength(1));
    expect(await repo.getSessions(), hasLength(2));
  });

  test('people sharing a phone do not see or send each other\'s sessions',
      () async {
    remote.offline = true;
    await repository().save(first);
    await repository().sync();
    remote.offline = false;
    auth.user = const AppUser(id: 'ali');
    await repository().sync();
    expect(await repository().getSessions(), isEmpty);
    expect(remote.performed, isEmpty);
    auth.user = const AppUser(id: 'sheyda');
    await repository().sync();
    expect(remote.performed, hasLength(1));
  });

  test('left in the middle comes back as left in the middle', () async {
    await repository().save(performed([30, 30], [12, 0], completed: false));
    await repository().sync();
    await Hive.box<String>(PerformedSessionRepositoryImpl.boxName).clear();
    await repository().sync();
    expect((await repository().getSessions()).single.isCompleted, isFalse);
  });

  group('a long history on the server', () {
    const count = performedPageSize * 2 + 5;

    setUp(() {
      for (var i = 0; i < count; i++) {
        final json = performedSessionToJson(
            performed([1], [1], at: DateTime.utc(2024).add(Duration(days: i))));
        remote.performed[json['started_at'] as String] = json;
      }
    });

    test('comes over completely, later only the newest part', () async {
      await repository().sync();
      expect(await repository().getSessions(), hasLength(count));
      expect(remote.fetchedPages, [0, 1, 2]);
      remote.fetchedPages.clear();
      await repository().sync();
      expect(remote.fetchedPages, [0]);
    });

    test('broken off halfway leaves no gap behind', () async {
      remote.brokenPage = 1;
      await repository().sync();
      remote.brokenPage = null;
      await repository().sync();
      expect(await repository().getSessions(), hasLength(count));
    });
  });

  test('signed out: nothing to read, and saving fails loudly', () async {
    auth.user = null;
    expect(await repository().getSessions(), isEmpty);
    expect(() => repository().save(first), throwsStateError);
  });

  group('skills', () {
    final row = {
      'id': 7,
      'name': 'First push-up',
      'goal': 'full push-up',
      'skill_level': [
        for (final (position, level) in pushUpSkill.levels.indexed)
          {
            'id': level.id,
            'position': position + 1,
            'movement_id': level.movementId,
            'standards': level.standards,
            'growth_percent': 12,
            'regress_below_percent': 80,
            'regress_below_set_percent': 70,
          }
      ].reversed.toList(),
    };

    test('are read in level order and kept for offline', () async {
      remote.skills = [row];
      await SkillRepositoryImpl(remote: remote).sync();
      remote.offline = true;
      final reopened = SkillRepositoryImpl(remote: remote);
      await reopened.sync();
      expect(await reopened.getSkills(), {7: pushUpSkill});
    });

    test('a skill deleted on the server goes', () async {
      remote.skills = [row];
      final repo = SkillRepositoryImpl(remote: remote);
      await repo.sync();
      remote.skills = [];
      await repo.sync();
      expect(await repo.getSkills(), isEmpty);
    });
  });
}
