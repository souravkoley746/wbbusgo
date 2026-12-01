enum LocationTrackingMode {
  live,
  predicted,
  scheduled,
}

class PredictedLocation {
  final String busId;
  final double latitude;
  final double longitude;
  final String? currentStopId;
  final String? nextStopId;
  final double? estimatedDelayMinutes;
  final LocationTrackingMode trackingMode;
  final double confidenceScore;
  final DateTime estimatedAt;

  const PredictedLocation({
    required this.busId,
    required this.latitude,
    required this.longitude,
    this.currentStopId,
    this.nextStopId,
    this.estimatedDelayMinutes,
    required this.trackingMode,
    required this.confidenceScore,
    required this.estimatedAt,
  });

  bool get isLive => trackingMode == LocationTrackingMode.live;
  bool get isPredicted => trackingMode == LocationTrackingMode.predicted;

  String get delayStatusText {
    if (estimatedDelayMinutes == null) return 'ON TIME';
    final delay = estimatedDelayMinutes!.round();
    if (delay > 1) return '$delay MIN LATE';
    if (delay < -1) return '${-delay} MIN EARLY';
    return 'ON TIME';
  }

  String get statusBadgeText {
    switch (trackingMode) {
      case LocationTrackingMode.live:
        return '🟢 LIVE';
      case LocationTrackingMode.predicted:
        return '🔵 PREDICTED';
      case LocationTrackingMode.scheduled:
        return '⚪ NO LIVE DATA';
    }
  }
}
