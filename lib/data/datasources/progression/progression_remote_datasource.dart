import 'package:supabase_flutter/supabase_flutter.dart';

/// Ladders and finished workouts on the server (migrations 0055 and 0056).
abstract class ProgressionRemoteDataSource {
  /// Every ladder with its levels embedded as `progression_level`.
  Future<List<Map<String, dynamic>>> fetchLadders();

  /// The signed-in person's latest runs, newest first, with their sets and
  /// ladders embedded.
  Future<List<Map<String, dynamic>>> fetchRuns();

  /// Stores a run once; sending it again changes nothing.
  Future<void> saveRun(Map<String, dynamic> run);
}

class ProgressionRemoteDataSourceImpl implements ProgressionRemoteDataSource {
  ProgressionRemoteDataSourceImpl({SupabaseClient? client})
      : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  /// Far more than the position needs (the latest day per ladder), without
  /// loading years of training.
  static const _latestRuns = 200;

  @override
  Future<List<Map<String, dynamic>>> fetchLadders() =>
      _client.from('progression').select('*, progression_level(*)');

  @override
  Future<List<Map<String, dynamic>>> fetchRuns() => _client
      .from('session_run')
      .select('*, session_run_progression(*), session_run_set(*)')
      .order('completed_at', ascending: false)
      .limit(_latestRuns);

  @override
  Future<void> saveRun(Map<String, dynamic> run) =>
      _client.rpc('save_session_run', params: {'run': run});
}
