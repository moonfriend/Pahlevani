import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:pahlevani/data/datasources/path/path_progress_local_database.dart';
import 'package:pahlevani/data/datasources/path/path_progress_remote_datasource.dart';
import 'package:pahlevani/data/models/hive_path_progress_model.dart';
import 'package:pahlevani/data/repositories_impl/path/path_progress_repository_impl.dart';
import 'package:pahlevani/domain/entities/path/path_progress.dart';

/// In-memory stand-in for the `path_item_progress` table.
class _FakeRemote implements PathProgressRemoteDataSource {
  final Map<int, int> rows = {};
  bool offline = false;
  int upsertCalls = 0;

  @override
  Future<Map<int, int>> fetchMyCounts() async {
    if (offline) throw Exception('offline');
    return Map.of(rows);
  }

  @override
  Future<void> upsertCount(int itemId, int count) async {
    upsertCalls++;
    if (offline) throw Exception('offline');
    rows[itemId] = count;
  }
}

bool _adaptersRegistered = false;

void main() {
  late Directory tmpDir;
  late PathProgressLocalDatabase local;
  late _FakeRemote remote;
  String? userId;
  late PathProgressRepositoryImpl repo;

  setUp(() async {
    tmpDir = await Directory.systemTemp.createTemp('pahlevani_hive_test_');
    Hive.init(tmpDir.path);
    if (!_adaptersRegistered) {
      _adaptersRegistered = true;
      Hive.registerAdapter(HivePathItemCompletionAdapter());
    }
    local = PathProgressLocalDatabase();
    remote = _FakeRemote();
    userId = 'user-ali';
    repo = PathProgressRepositoryImpl(
      localDatabase: local,
      remoteDataSource: remote,
      currentUserId: () => userId,
    );
  });

  tearDown(() async {
    await Hive.close();
    if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
  });

  test('setDoneCount saves on the server and on the device', () async {
    await repo.setDoneCount(7, 2);

    expect(remote.rows, {7: 2});
    expect(await repo.getProgress(), PathProgress(const {7: 2}));
    expect(await local.getPending('user-ali'), isEmpty);
  });

  test('offline, the count is kept on the device and sent on the next sync',
      () async {
    remote.offline = true;
    await repo.setDoneCount(7, 1);

    expect(await repo.getProgress(), PathProgress(const {7: 1}));
    expect(await local.getPending('user-ali'), {7: 1});

    remote.offline = false;
    final synced = await repo.syncFromRemote();

    expect(remote.rows, {7: 1});
    expect(synced, PathProgress(const {7: 1}));
    expect(await local.getPending('user-ali'), isEmpty);
  });

  test('sync brings progress made on another device (e.g. the web app)',
      () async {
    remote.rows.addAll({1: 1, 2: 3});

    final synced = await repo.syncFromRemote();

    expect(synced, PathProgress(const {1: 1, 2: 3}));
    expect(await repo.getProgress(), PathProgress(const {1: 1, 2: 3}));
  });

  test('a failed sync throws, so the caller knows the server was not reached',
      () async {
    remote.offline = true;

    expect(repo.syncFromRemote(), throwsException);
  });

  test('signed out: no progress, nothing saved, nothing sent', () async {
    userId = null;

    await repo.setDoneCount(7, 1);

    expect(await repo.getProgress(), PathProgress.empty);
    expect(await repo.syncFromRemote(), PathProgress.empty);
    expect(remote.upsertCalls, 0);
  });
}
