import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:pahlevani/core/utils/app_logger.dart';
import 'package:pahlevani/domain/entities/path/path_detail.dart';
import 'package:pahlevani/domain/entities/path/path_progress.dart';
import 'package:pahlevani/domain/repositories/path/path_progress_repository.dart';
import 'package:pahlevani/domain/repositories/path_repository.dart';
import 'package:pahlevani/domain/repositories/performed_session_repository.dart';
import 'package:pahlevani/domain/repositories/training_session_repository.dart';
import 'package:pahlevani/domain/usecases/path/class_progress_on_path.dart';
import 'package:pahlevani/domain/usecases/path/path_node_status.dart';
import 'package:pahlevani/domain/usecases/path/path_position.dart';
import 'package:pahlevani/presentation/bloc/path/path_ui_model.dart';

export 'package:pahlevani/presentation/bloc/path/path_ui_model.dart';

part 'path_state.dart';

/// The path and the user's progress on it: the ticks on videos and quotes,
/// and the classes, worked out from the performed sessions. Shows the
/// device's copy first, then the server's.
class PathCubit extends Cubit<PathState> {
  final PathRepository _pathRepository;
  final PathProgressRepository _progressRepository;
  final PerformedSessionRepository _performed;
  final TrainingSessionRepository _sessions;

  PathDetail? _currentPath;
  PathProgress _progress = PathProgress.empty;

  PathCubit({
    required PathRepository pathRepository,
    required PathProgressRepository progressRepository,
    required PerformedSessionRepository performedSessions,
    required TrainingSessionRepository sessions,
  })  : _pathRepository = pathRepository,
        _progressRepository = progressRepository,
        _performed = performedSessions,
        _sessions = sessions,
        super(PathInitial());

  /// Loads the cached path and this device's progress (fast, Hive-first),
  /// then syncs both from Supabase in the background and re-emits.
  Future<void> initialize() async {
    emit(PathLoading(uiModel: _buildPathUiModel()));
    try {
      _currentPath = await _pathRepository.getPath();
      _progress = await _withClasses(await _progressRepository.getProgress());
      emit(PathLoaded(uiModel: _buildPathUiModel()));
    } catch (e) {
      emit(PathError(
          message: 'Failed to load path: $e', uiModel: _buildPathUiModel()));
    }
    unawaited(_syncInBackground());
  }

  Future<void> _syncInBackground() async {
    try {
      _currentPath = await _pathRepository.syncFromRemote();
    } catch (e) {
      AppLogger.w('Path content sync failed; showing the cached path: $e');
    }
    try {
      await _performed.sync();
      _progress =
          await _withClasses(await _progressRepository.syncFromRemote());
    } catch (e) {
      AppLogger.w('Path progress sync failed; showing this device\'s: $e');
    }
    if (!isClosed && _currentPath != null) {
      emit(PathLoaded(uiModel: _buildPathUiModel()));
    }
  }

  /// Ticks a video or quote item done, or un-ticks it.
  Future<void> toggleItemDone(int itemId) async {
    final newCount = _progress.doneCount(itemId) > 0 ? 0 : 1;
    await _progressRepository.setDoneCount(itemId, newCount);
    _progress = _progress.withCount(itemId, newCount);
    if (!isClosed) emit(PathLoaded(uiModel: _buildPathUiModel()));
  }

  /// Re-reads progress saved outside this cubit, e.g. a finished session.
  Future<void> reloadProgress() async {
    _progress = await _withClasses(await _progressRepository.getProgress());
    if (!isClosed && _currentPath != null) {
      emit(PathLoaded(uiModel: _buildPathUiModel()));
    }
  }

  Future<PathProgress> _withClasses(PathProgress ticks) async {
    final path = _currentPath;
    if (path == null) return ticks;
    return ticks.withClasses(classProgressOnPath(path,
        await _performed.getSessions(), await _sessions.getTrainingSessions()));
  }

  PathUiModel _buildPathUiModel() {
    final path = _currentPath;
    if (path == null) return PathUiModel(progress: _progress);
    return PathUiModel(
      path: path,
      progress: _progress,
      nodeStatuses: {
        for (final node in path.nodes)
          node.id: derivePathNodeStatus(node, _progress),
      },
      currentNodeId: deriveCurrentNode(path, _progress)?.id,
    );
  }
}
