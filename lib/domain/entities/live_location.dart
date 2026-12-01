enum LiveStatusLabel {
  live,
  recent,
  predicted,
  noLiveData,
}

class LiveLocation {
  final String busId;
  final double latitude;
  final double longitude;
  final double accuracyMeters;
  final double? speedKmh;
  final double? headingDegrees;
  final DateTime updatedAt;

  /// How many valid (non-stale, accurate-enough) contributors fed into
  /// this resolved position overall.
  final int contributorCount;

  /// How many of those contributors were close enough together to be
  /// included in the weighted-average calculation (outliers — e.g. a
  /// stray fix from a different part of a long bus, or a bad GPS
  /// bounce — are excluded from the average but still counted above).
  final int clusteredContributorCount;

  /// 0.0-1.0 confidence in this resolved position: higher with more
  /// clustered contributors and better accuracy among them.
  final double confidenceScore;

  const LiveLocation({
    required this.busId,
    required this.latitude,
    required this.longitude,
    required this.accuracyMeters,
    this.speedKmh,
    this.headingDegrees,
    required this.updatedAt,
    required this.contributorCount,
    required this.clusteredContributorCount,
    required this.confidenceScore,
  });

  bool get isStale =>
      DateTime.now().difference(updatedAt) > const Duration(seconds: 90);

  bool get isRecent =>
      DateTime.now().difference(updatedAt) > const Duration(seconds: 30) && !isStale;

  LiveStatusLabel get statusLabel {
    if (isStale) return LiveStatusLabel.noLiveData;
    if (isRecent) return LiveStatusLabel.recent;
    if (clusteredContributorCount >= 1 && confidenceScore >= 0.4) {
      return LiveStatusLabel.live;
    }
    return LiveStatusLabel.predicted;
  }

  String get statusBadgeText {
    switch (statusLabel) {
      case LiveStatusLabel.live:
        return '🟢 LIVE';
      case LiveStatusLabel.recent:
        return '🟡 RECENT';
      case LiveStatusLabel.predicted:
        return '🔵 PREDICTED';
      case LiveStatusLabel.noLiveData:
        return '⚪ NO LIVE DATA';
    }
  }
}
