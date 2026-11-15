import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pahlevani/data/datasources/training_session/training_session_local_datasource.dart';
import 'package:pahlevani/data/media_cache/media_cache_paths.dart';
import 'package:pahlevani/data/repositories_impl/download_repository_impl.dart';
import 'package:pahlevani/domain/entities/download/download_plan.dart';

class _MockLocalDataSource extends Mock
    implements TrainingSessionLocalDataSource {}

/// "Remove downloads": the files go from the media cache and the session
/// stops counting as downloaded.
void main() {
  late _MockLocalDataSource ds;
  late DownloadRepositoryImpl repo;
  late Directory dir;

  setUp(() async {
    ds = _MockLocalDataSource();
    repo = DownloadRepositoryImpl(localDataSource: ds);
    dir = await Directory.systemTemp.createTemp('pahlevani_remove_');
    when(() => ds.getMediaCacheDirectoryPath())
        .thenAnswer((_) async => dir.path);
  });

  tearDown(() async {
    if (dir.existsSync()) await dir.delete(recursive: true);
  });

  File cached(DownloadFile f) =>
      File('${dir.path}/${mediaCacheFileName(f.url, f.kind)}');

  test('deletes the plan\'s files and leaves the others', () async {
    const gone = DownloadFile('https://cdn/a.mp3', DownloadFileKind.audio);
    const kept =
        DownloadFile('https://cdn/b.mp4', DownloadFileKind.followAlongVideo);
    const missing = DownloadFile('https://cdn/c.jpg', DownloadFileKind.image);
    cached(gone).writeAsStringSync('a');
    cached(kept).writeAsStringSync('b');

    await repo.removeFiles(const DownloadPlan([gone, missing]));

    expect(cached(gone).existsSync(), isFalse);
    expect(cached(kept).existsSync(), isTrue);
  });

  test('a removed session no longer counts as downloaded', () async {
    when(() => ds.getDownloadedTrainingSessionIds())
        .thenAnswer((_) async => ['1', '2']);
    when(() => ds.saveDownloadedTrainingSessionIds(any()))
        .thenAnswer((_) async {});

    await repo.unmarkTrainingSessionDownloaded(1);

    verify(() => ds.saveDownloadedTrainingSessionIds(['2'])).called(1);
  });
}
