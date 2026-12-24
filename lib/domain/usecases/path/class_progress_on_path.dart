import 'package:pahlevani/data/mappers/snapshot_builders.dart';
import 'package:pahlevani/domain/entities/path/class_progress.dart';
import 'package:pahlevani/domain/entities/path/path_detail.dart';
import 'package:pahlevani/domain/entities/path/path_item.dart';
import 'package:pahlevani/domain/entities/performed_session/performed_session.dart';
import 'package:pahlevani/domain/usecases/skill/skill_progress_of.dart';

/// How far the person is with every class on [path], by path item id.
///
/// Only a session started from a stop counts for that stop; the same class
/// done from Home does not. A skill counts wherever it was trained.
Map<int, ClassProgress> classProgressOnPath(PathDetail path,
        Iterable<PerformedSession> performed, DomainSnapshot snapshot) =>
    {
      for (final node in path.nodes)
        for (final item in node.items.whereType<SessionPathItem>())
          item.id: ClassProgress(
            timesDone: performed
                .where((s) =>
                    s.isCompleted &&
                    s.pathNodeId == node.id &&
                    s.sessionId == item.trainingSessionId)
                .length,
            timesAsked: item.requiredCount,
            skills: sessionSkillProgress(item.trainingSessionId, snapshot),
          ),
    };
