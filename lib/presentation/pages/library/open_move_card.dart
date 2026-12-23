import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';

import '../../../core/di/dependency_injection.dart';
import '../../../domain/entities/training_session/movement.dart';
import '../../../domain/repositories/download_repository.dart';
import '../../../domain/usecases/player/resolve_learning_video.dart';
import '../../../domain/usecases/player/resolve_move_media.dart';
import 'learning_card_page.dart';
import '../../../domain/entities/usage/usage_event.dart';
import '../../usage/usage_scope.dart';

/// Opens [movement]'s learning card with its still, learning video and
/// follow-along video resolved the way the player resolves media (local file
/// when downloaded, streamed on the web).
/// Shared by the Library and the session preview so both show the same card.
///
/// [target] and [minutes] are session details: the reps of a counted move
/// and its estimated length; the Library has neither. [hint] is the line
/// above the card (a session's [learnFirstHint]). [versions]: the easier and
/// harder ones to step through, [movement] among them (see `libraryVersions`).
Future<void> openMoveCard(BuildContext context, Movement movement,
    {required CardSource from,
    int? target,
    int? minutes,
    String? hint,
    List<Movement> versions = const []}) async {
  context.usage.track(LearningCardOpened(movementId: movement.id, from: from));
  final downloads = getIt<DownloadRepository>();
  Future<LearningMove> resolve(Movement m) async {
    final (media, followAlongReady) =
        await ResolveMoveMedia(downloads)(m.media, useRemoteMedia: kIsWeb);
    return LearningMove.fromMovement(
      m,
      media: media,
      learningVideoSrc: await ResolveLearningVideo(downloads)(m.videoUrl,
          useRemoteMedia: kIsWeb),
      followAlongReady: followAlongReady,
      target: target,
      minutes: minutes,
    );
  }

  final move = await resolve(movement);
  final all = await Future.wait([
    for (final v in versions)
      v.id == movement.id ? Future.value(move) : resolve(v)
  ]);
  if (!context.mounted) return;
  await showLearningCard(context, move, versions: all, hint: hint);
}
