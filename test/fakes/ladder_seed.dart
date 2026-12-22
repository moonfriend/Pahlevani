import 'package:pahlevani/data/mappers/snapshot_builders.dart';
import 'package:pahlevani/domain/entities/progression/progression.dart';
import 'package:pahlevani/domain/entities/progression/session_run.dart';
import 'package:pahlevani/domain/entities/training_session/exercise.dart';
import 'package:pahlevani/domain/entities/training_session/prescription.dart';
import 'package:pahlevani/domain/entities/training_session/training_item.dart';
import 'package:pahlevani/domain/entities/training_session/training_session.dart';

/// "My first push-up": warm-up, Learn, then three sets with other moves in
/// between, on a ladder whose first standard has only two sets.

const wallPushUp = Exercise(
    id: 201,
    name: 'Wall push-up',
    audioFileUrl: 'https://example.com/wall.mp3',
    repetitionsDefault: 1,
    videoUrl: 'https://example.com/wall-learn.mp4');
const inclinePushUp = Exercise(
    id: 202,
    name: 'Incline push-up',
    audioFileUrl: 'https://example.com/incline.mp3',
    repetitionsDefault: 1,
    videoUrl: 'https://example.com/incline-learn.mp4');
const warmUp = Exercise(
    id: 203,
    name: 'Warm-up',
    audioFileUrl: 'https://example.com/warm.mp3',
    repetitionsDefault: 1);
const neckWork = Exercise(
    id: 204,
    name: 'Neck work',
    audioFileUrl: 'https://example.com/neck.mp3',
    repetitionsDefault: 1);

const pushUpLadder =
    Progression(id: 7, name: 'First push-up', goal: 'full push-up', levels: [
  ProgressionLevel(id: 71, exerciseId: 201, standards: [
    [30, 30],
    [50, 50],
    [50, 50, 50],
  ]),
  ProgressionLevel(id: 72, exerciseId: 202, standards: [
    [10, 10],
    [20, 20],
  ]),
]);

final pushUpSession = TrainingSession(
    id: 5, title: 'My first push-up', description: '', difficulty: 1);

TrainingItem _item(int position, int exerciseId,
        {TrainingItemKind kind = TrainingItemKind.exercise, int? ladder}) =>
    TrainingItem(
        id: 50000 + position,
        sessionId: 5,
        exerciseId: exerciseId,
        position: position,
        prescription: const RepsPresc(2),
        kind: kind,
        progressionId: ladder);

DomainSnapshot buildLadderSnapshot() => DomainSnapshot(
      sessionsById: {5: pushUpSession},
      itemsBySessionId: {
        5: [
          _item(1, 203),
          _item(2, 201, kind: TrainingItemKind.learn),
          _item(3, 201, ladder: 7),
          _item(4, 204),
          _item(5, 201, ladder: 7),
          _item(6, 201, ladder: 7),
        ],
      },
      exercisesById: {
        201: wallPushUp,
        202: inclinePushUp,
        203: warmUp,
        204: neckWork,
      },
    );

SessionRun ladderRun(List<int> target, List<int> actual,
        {int level = 71, DateTime? at, String title = 'My first push-up'}) =>
    SessionRun(
      sessionId: 5,
      sessionTitle: title,
      completedAt: at ?? DateTime(2026, 12, 1, 10),
      ladders: [RunLadder(progressionId: 7, levelId: level)],
      sets: [
        for (var i = 0; i < target.length; i++)
          RunSet(
              position: i + 1,
              exerciseId: 201,
              progressionId: 7,
              targetReps: target[i],
              actualReps: actual[i]),
      ],
    );
