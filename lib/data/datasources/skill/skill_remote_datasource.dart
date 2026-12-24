import 'package:supabase_flutter/supabase_flutter.dart';

/// Skills and performed sessions on the server (migration 0060).
abstract class SkillRemoteDataSource {
  /// Every skill with its levels embedded as `skill_level`.
  Future<List<Map<String, dynamic>>> fetchSkills();

  /// Part [page] of the signed-in person's sessions, newest first, with their
  /// items embedded. Shorter than [performedPageSize] means the last one.
  Future<List<Map<String, dynamic>>> fetchPerformedSessions(int page);

  /// Stores a session once; sending it again changes nothing.
  Future<void> savePerformedSession(Map<String, dynamic> session);
}

const performedPageSize = 200;

class SkillRemoteDataSourceImpl implements SkillRemoteDataSource {
  SkillRemoteDataSourceImpl({SupabaseClient? client})
      : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  @override
  Future<List<Map<String, dynamic>>> fetchSkills() =>
      _client.from('skill').select('*, skill_level(*)');

  @override
  Future<List<Map<String, dynamic>>> fetchPerformedSessions(int page) => _client
      .from('performed_session')
      .select('*, performed_session_item(*)')
      .order('started_at', ascending: false)
      .range(page * performedPageSize, (page + 1) * performedPageSize - 1);

  @override
  Future<void> savePerformedSession(Map<String, dynamic> session) =>
      _client.rpc('save_performed_session', params: {'session': session});
}
