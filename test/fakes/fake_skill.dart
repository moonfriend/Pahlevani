import 'package:pahlevani/data/datasources/skill/skill_remote_datasource.dart';
import 'package:pahlevani/domain/entities/performed_session/performed_session.dart';
import 'package:pahlevani/domain/entities/skill/skill.dart';
import 'package:pahlevani/domain/repositories/performed_session_repository.dart';
import 'package:pahlevani/domain/repositories/skill_repository.dart';

/// The server's side of skills and performed sessions, in memory. Like
/// `save_performed_session`, it recognises a session by its start time.
class FakeSkillRemote implements SkillRemoteDataSource {
  List<Map<String, dynamic>> skills = [];
  final Map<String, Map<String, dynamic>> performed = {};
  bool offline = false;
  int saveCalls = 0;
  final List<int> fetchedPages = [];

  /// The page whose fetch breaks off.
  int? brokenPage;

  /// Class ids the server refuses.
  final Set<int> refused = {};

  static String _asServerTime(String time) => time.replaceFirst('Z', '+00:00');

  @override
  Future<List<Map<String, dynamic>>> fetchSkills() async {
    if (offline) throw Exception('offline');
    return skills;
  }

  @override
  Future<List<Map<String, dynamic>>> fetchPerformedSessions(int page) async {
    if (offline || page == brokenPage) throw Exception('offline');
    fetchedPages.add(page);
    final newestFirst = performed.values.toList()
      ..sort((a, b) =>
          (b['started_at'] as String).compareTo(a['started_at'] as String));
    return [
      for (final s
          in newestFirst.skip(page * performedPageSize).take(performedPageSize))
        {
          ...s,
          'started_at': _asServerTime(s['started_at'] as String),
          'completed_at': s['completed_at'] == null
              ? null
              : _asServerTime(s['completed_at'] as String),
          'performed_session_item': s['items'],
        }
    ];
  }

  @override
  Future<void> savePerformedSession(Map<String, dynamic> session) async {
    saveCalls++;
    if (offline) throw Exception('offline');
    if (refused.contains(session['training_session_id'])) {
      throw Exception('refused');
    }
    performed.putIfAbsent(session['started_at'] as String, () => session);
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

class FakePerformedSessionRepository implements PerformedSessionRepository {
  FakePerformedSessionRepository([List<PerformedSession> sessions = const []])
      : sessions = [...sessions];

  final List<PerformedSession> sessions;
  int syncs = 0;
  bool failSave = false;

  /// What the next [sync] brings from another device.
  final List<PerformedSession> onServer = [];

  @override
  Future<List<PerformedSession>> getSessions() async => List.of(sessions);

  @override
  Future<void> save(PerformedSession session) async {
    if (failSave) throw Exception('disk full');
    sessions.add(session);
  }

  @override
  Future<void> sync() async {
    syncs++;
    sessions.addAll(onServer);
    onServer.clear();
  }
}
