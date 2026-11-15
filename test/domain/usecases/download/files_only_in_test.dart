import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/domain/entities/download/download_plan.dart';
import 'package:pahlevani/domain/usecases/download/files_only_in.dart';

/// Removing one session's download must not delete a file another
/// downloaded session still plays (the media cache is shared by URL).
void main() {
  const shared = DownloadFile('https://cdn/shared.mp3', DownloadFileKind.audio);
  const mine =
      DownloadFile('https://cdn/mine.mp4', DownloadFileKind.followAlongVideo);
  const theirs = DownloadFile('https://cdn/theirs.mp3', DownloadFileKind.audio);

  test('keeps the files another plan uses', () {
    final result = filesOnlyIn(const DownloadPlan([shared, mine]), [
      const DownloadPlan([shared, theirs]),
    ]);
    expect(result.files, [mine]);
  });

  test('with no other plans, every file goes', () {
    expect(filesOnlyIn(const DownloadPlan([shared, mine]), const []).files,
        [shared, mine]);
  });
}
