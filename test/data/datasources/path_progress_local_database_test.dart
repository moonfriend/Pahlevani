import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:pahlevani/data/datasources/path/path_progress_local_database.dart';
import 'package:pahlevani/data/models/hive_path_progress_model.dart';

bool _adaptersRegistered = false;
void _ensureAdapters() {
  if (_adaptersRegistered) return;
  _adaptersRegistered = true;
  Hive.registerAdapter(HivePathItemCompletionAdapter());
}

const _ali = 'user-ali';
const _sara = 'user-sara';

void main() {
  late Directory tmpDir;
  late PathProgressLocalDatabase db;

  setUp(() async {
    tmpDir = await Directory.systemTemp.createTemp('pahlevani_hive_test_');
    Hive.init(tmpDir.path);
    _ensureAdapters();
    db = PathProgressLocalDatabase();
  });

  tearDown(() async {
    await Hive.close();
    if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
  });

  group('PathProgressLocalDatabase', () {
    test('returns no counts when nothing is done', () async {
      expect(await db.getCounts(_ali), isEmpty);
    });

    test(
        'a saved count persists and can be changed — settable, not append-only',
        () async {
      await db.setCount(_ali, 42, 1, pending: true);
      await db.setCount(_ali, 42, 2, pending: true);

      expect(await db.getCounts(_ali), {42: 2});
    });

    test('each user has their own progress on a shared device', () async {
      await db.setCount(_ali, 42, 1, pending: true);

      expect(await db.getCounts(_sara), isEmpty);
    });

    test('pending holds only the counts not yet sent to the server', () async {
      await db.setCount(_ali, 1, 1, pending: true);
      await db.setCount(_ali, 2, 3, pending: false);

      expect(await db.getPending(_ali), {1: 1});

      await db.markSent(_ali, 1, 1);
      expect(await db.getPending(_ali), isEmpty);
      expect(await db.getCounts(_ali), {1: 1, 2: 3});
    });

    test('markSent leaves a count that changed again in the meantime pending',
        () async {
      await db.setCount(_ali, 1, 1, pending: true);
      await db.setCount(_ali, 1, 2, pending: true);

      await db.markSent(_ali, 1, 1);

      expect(await db.getPending(_ali), {1: 2});
    });

    test('replaceWithServer takes the server counts but keeps unsent ones',
        () async {
      await db.setCount(_ali, 1, 1, pending: false);
      await db.setCount(_ali, 2, 5, pending: true);

      await db.replaceWithServer(_ali, {3: 1, 2: 4});

      expect(await db.getCounts(_ali), {2: 5, 3: 1});
      expect(await db.getPending(_ali), {2: 5});
    });
  });
}
