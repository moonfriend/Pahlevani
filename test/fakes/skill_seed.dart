import 'package:pahlevani/data/mappers/snapshot_builders.dart';
import 'package:pahlevani/domain/entities/skill/skill.dart';
import 'package:pahlevani/domain/entities/performed_session/performed_session.dart';
import 'package:pahlevani/domain/entities/training_session/movement.dart';
import 'package:pahlevani/domain/entities/training_session/prescription.dart';
import 'package:pahlevani/domain/entities/training_session/training_item.dart';
import 'package:pahlevani/domain/entities/training_session/training_session.dart';

/// "My first push-up": warm-up, Learn, then three sets with other moves in
/// between, on a skill whose first standard has only two sets.

const wallPushUp = Movement(
    id: 201,
    name: 'Wall push-up',
    audioFileUrl: 'https://example.com/wall.mp3',
    repetitionsDefault: 1,
    videoUrl: 'https://example.com/wall-learn.mp4');
const inclinePushUp = Movement(
    id: 202,
    name: 'Incline push-up',
    audioFileUrl: 'https://example.com/incline.mp3',
    repetitionsDefault: 1,
    videoUrl: 'https://example.com/incline-learn.mp4');
const warmUp = Movement(
    id: 203,
    name: 'Warm-up',
    audioFileUrl: 'https://example.com/warm.mp3',
    repetitionsDefault: 1);
const neckWork = Movement(
    id: 204,
    name: 'Neck work',
    audioFileUrl: 'https://example.com/neck.mp3',
    repetitionsDefault: 1);

const pushUpSkill =
    Skill(id: 7, name: 'First push-up', goal: 'full push-up', levels: [
  SkillLevel(id: 71, movementId: 201, standards: [
    [30, 30],
    [50, 50],
    [50, 50, 50],
  ]),
  SkillLevel(id: 72, movementId: 202, standards: [
    [10, 10],
    [20, 20],
  ]),
]);

final pushUpSession = TrainingSession(
    id: 5, title: 'My first push-up', description: '', difficulty: 1);

TrainingItem _item(int position, int movementId,
        {TrainingItemKind kind = TrainingItemKind.exercise, int? skill}) =>
    TrainingItem(
        id: 50000 + position,
        sessionId: 5,
        movementId: movementId,
        position: position,
        prescription: const RepsPresc(2),
        kind: kind,
        skillId: skill);

DomainSnapshot buildSkillSnapshot() => DomainSnapshot(
      sessionsById: {5: pushUpSession},
      itemsBySessionId: {
        5: [
          _item(1, 203),
          _item(2, 201, kind: TrainingItemKind.learn),
          _item(3, 201, skill: 7),
          _item(4, 204),
          _item(5, 201, skill: 7),
          _item(6, 201, skill: 7),
        ],
      },
      movementsById: {
        201: wallPushUp,
        202: inclinePushUp,
        203: warmUp,
        204: neckWork,
      },
    );

/// Sets of [pushUpSkill] and nothing else.
PerformedSession performed(List<int> asked, List<int> done,
    {int level = 71,
    DateTime? at,
    bool completed = true,
    int? node,
    int? session = 5}) {
  final startedAt = at ?? DateTime(2026, 12, 1, 10);
  return PerformedSession(
    sessionId: session,
    pathNodeId: node,
    startedAt: startedAt,
    completedAt: completed ? startedAt.add(const Duration(minutes: 20)) : null,
    items: [
      for (var i = 0; i < asked.length; i++)
        PerformedItem(
            position: i + 1,
            movementId: 201,
            skillLevelId: level,
            asked: asked[i],
            done: done[i]),
    ],
  );
}
