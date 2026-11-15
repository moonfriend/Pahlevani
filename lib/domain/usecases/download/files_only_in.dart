import 'package:pahlevani/domain/entities/download/download_plan.dart';

/// [plan]'s files that none of [others] uses. The media cache is shared by
/// URL, so removing one session's download keeps whatever another
/// downloaded session still plays.
DownloadPlan filesOnlyIn(DownloadPlan plan, Iterable<DownloadPlan> others) {
  final needed = {for (final other in others) ...other.urls};
  return DownloadPlan([
    for (final f in plan.files)
      if (!needed.contains(f.url)) f
  ]);
}
