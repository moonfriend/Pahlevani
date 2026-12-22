import 'package:pahlevani/domain/entities/download/download_plan.dart';

/// The largest tier whose files are all on the device, or null.
///
/// Tiers build on each other, so a tier only counts when every smaller one
/// is complete too. Answered from the files themselves (not a stored flag),
/// so it can't drift from what is really downloaded.
DownloadTier? tierOnDevice(
    Map<DownloadTier, DownloadPlan> plans, Set<String> localUrls) {
  DownloadTier? best;
  for (final tier in DownloadTier.values) {
    final plan = plans[tier];
    if (plan == null) continue;
    if (!localUrls.containsAll(plan.urls)) break;
    best = tier;
  }
  return best;
}
