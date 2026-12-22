import 'package:pahlevani/data/datasources/progression/progression_remote_datasource.dart';
import 'package:pahlevani/domain/entities/progression/progression.dart';
import 'package:pahlevani/domain/entities/progression/session_run.dart';
import 'package:pahlevani/domain/repositories/progression_repository.dart';
import 'package:pahlevani/domain/repositories/session_run_repository.dart';

/// The server's side of ladders and runs, in memory. Like
/// `save_session_run`, it recognises a run by its finish time.
class FakeProgressionRemote implements ProgressionRemoteDataSource {
  List<Map<String, dynamic>> ladders = [];
  final Map<String, Map<String, dynamic>> runs = {};
  bool offline = false;
  int saveCalls = 0;

  /// Titles the server refuses.
  final Set<String> refused = {};

  @override
  Future<List<Map<String, dynamic>>> fetchLadders() async {
    if (offline) throw Exception('offline');
    return ladders;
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
          'session_run_progression': r['progressions'],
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

class FakeProgressionRepository implements ProgressionRepository {
  FakeProgressionRepository([List<Progression> ladders = const []])
      : ladders = {for (final l in ladders) l.id: l};

  Map<int, Progression> ladders;
  int syncs = 0;

  @override
  Future<Map<int, Progression>> getLadders() async => ladders;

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
