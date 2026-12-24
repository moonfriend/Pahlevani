import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../domain/entities/training_session/training_session.dart';
import '../../bloc/download/media_download_cubit.dart';
import '../../bloc/player/player_mode.dart';
import '../../bloc/training_session/training_session_cubit.dart';
import '../../widgets/download/media_download_dialog.dart';
import '../player/training_session_player_page.dart';
import '../training_session/download_status.dart';
import '../../usage/app_routes.dart';

const _downloadQuestion =
    'Are you ready to download all the data of this training session?';

/// Asks to download [session] when its media isn't on the device yet.
/// True when it is there now (or on web, which streams instead).
///
/// Media is downloaded completely before a session is first played — no
/// streaming. Asked when a session is chosen, and again at Start if the
/// athlete said "Not now". Afterwards the download statuses are refreshed
/// so the list's badges follow.
Future<bool> downloadSessionIfNeeded(
    BuildContext context, TrainingSession session) async {
  final sessions = context.read<TrainingSessionCubit>();
  if (kIsWeb ||
      sessions.downloadStatusOf(session.id) == DownloadStatus.downloaded) {
    return true;
  }
  final done = await showMediaDownloadDialog(
    context,
    target: SessionDownloadTarget(session.id),
    title: session.title,
    message: _downloadQuestion,
  );
  if (done) await sessions.loadInitialStatuses();
  return done;
}

/// Starts [session] in [mode]: the one way into the player. An
/// undownloaded session asks first ([downloadSessionIfNeeded]).
/// [pathNodeId]: the stop on the Path it is done for.
Future<void> startSession(
    BuildContext context, TrainingSession session, PlayerMode mode,
    {int? pathNodeId}) async {
  final sessions = context.read<TrainingSessionCubit>();
  if (!await downloadSessionIfNeeded(context, session) || !context.mounted) {
    return;
  }
  await Navigator.push(
    context,
    MaterialPageRoute(
      settings: AppRoutes.settings(AppRoutes.player),
      builder: (_) => AudioPlayerPage(
          trainingSession: session, mode: mode, pathNodeId: pathNodeId),
    ),
  );
  // The workout may have moved a skill or taught an exercise.
  unawaited(sessions.reload());
  unawaited(sessions.loadInitialStatuses());
}

/// The hidden way into Zoorkhaneh mode: a long-press on a session card asks
/// whether to start the session there (each move loops until you go on).
Future<void> showSessionPlayMenu(
    BuildContext context, TrainingSession session) async {
  final zoorkhaneh = await showDialog<bool>(
    context: context,
    routeSettings: AppRoutes.settings(AppRoutes.zoorkhanehConfirm),
    builder: (dialogContext) => AlertDialog(
      title: const Text('Start in Zoorkhaneh mode?'),
      content: Text('${session.title}: each move loops until you go on, '
          'like a class in the Zoorkhaneh.'),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel')),
        FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Start')),
      ],
    ),
  );
  if (zoorkhaneh == true && context.mounted) {
    await startSession(context, session, PlayerMode.zoorkhaneh);
  }
}
