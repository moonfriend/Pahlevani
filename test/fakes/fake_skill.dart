import 'package:pahlevani/data/datasources/skill/skill_remote_datasource.dart';
import 'package:pahlevani/domain/entities/skill/skill.dart';
import 'package:pahlevani/domain/entities/skill/session_run.dart';
import 'package:pahlevani/domain/repositories/skill_repository.dart';
import 'package:pahlevani/domain/repositories/session_run_repository.dart';

/// The server's side of skills and runs, in memory. Like
/// `save_session_run`, it recognises a run by its finish time.
class FakeSkillRemote implements SkillRemoteDataSource {
  List<Map<String, dynamic>> skills = [];
  final Map<String, Map<String, dynamic>> runs = {};
  bool offline = false;
  int saveCalls = 0;

  /// Titles the server refuses.
  final Set<String> refused = {};

  @override
  Future<List<Map<String, dynamic>>> fetchSkills() async {
    if (offline) throw Exception('offline');
    return skills;
  }

  @override
  Future<List<Map<String, dynamic>>> fetchRuns() async {
    if (offline) throw Exception('offline');
    return [
      for (final r in runs.values)
        {
          ...r,
          'completed_at':
              (r['completed_at'] as String).replaceFirst('Z', '+00:00'),
          'session_run_progression': r['skills'],
          'session_run_set': r['sets'],
        }
    ];
  }

  @override
  Future<void> saveRun(Map<String, dynamic> run) async {
    saveCalls++;
    if (offline) throw Exception('offline');
    if (refused.contains(run['session_title'])) throw Exception('refused');
    runs.putIfAbsent(run['completed_at'] as String, () => run);
  }
}

class FakeSkillRepository implements SkillRepository {
  FakeSkillRepository([List<Skill> skills = const []])
      : skills = {for (final l in skills) l.id: l};

  Map<int, Skill> skills;
  int syncs = 0;

  @override
  Future<Map<int, Skill>> getSkills() async => skills;

  @override
  Future<void> sync() async => syncs++;
}

class FakeSessionRunRepository implements SessionRunRepository {
  final List<SessionRun> runs = [];
  int syncs = 0;
  bool failSave = false;

  @override
  Future<List<SessionRun>> getRuns() async => List.of(runs);

  @override
  Future<void> save(SessionRun run) async {
    if (failSave) throw Exception('disk full');
    runs.add(run);
  }

  @override
  Future<void> sync() async => syncs++;
}
