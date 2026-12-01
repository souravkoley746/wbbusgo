import '../entities/bus.dart';
import '../entities/live_location.dart';
import '../entities/predicted_location.dart';
import '../../core/utils/time_utils.dart';

class PredictBusLocationUseCase {
  PredictedLocation call({
    required Bus bus,
    LiveLocation? liveLocation,
    DateTime? currentTime,
  }) {
    final now = currentTime ?? DateTime.now();

    // 1. If active live crowdsourced fix exists, return LIVE tracking mode
    if (liveLocation != null && !liveLocation.isStale) {
      return PredictedLocation(
        busId: bus.id,
        latitude: liveLocation.latitude,
        longitude: liveLocation.longitude,
        trackingMode: LocationTrackingMode.live,
        confidenceScore: liveLocation.confidenceScore,
        estimatedAt: liveLocation.updatedAt,
      );
    }

    // 2. If no live location exists, calculate PREDICTED location from schedule
    final routeStops = bus.routeStops;
    if (routeStops.isEmpty) {
      return PredictedLocation(
        busId: bus.id,
        latitude: 22.5626, // Default fallback hub (Kolkata Esplanade)
        longitude: 88.3529,
        trackingMode: LocationTrackingMode.scheduled,
        confidenceScore: 0.2,
        estimatedAt: now,
      );
    }

    final timeOfDay = '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final nowMinutes = TimeUtils.toMinutes(timeOfDay);

    if (nowMinutes == null) {
      final firstWithCoord = routeStops.firstWhere(
        (s) => s.hasCoordinates,
        orElse: () => routeStops.first,
      );
      return PredictedLocation(
        busId: bus.id,
        latitude: firstWithCoord.latitude ?? 22.5626,
        longitude: firstWithCoord.longitude ?? 88.3529,
        currentStopId: firstWithCoord.stopId,
        trackingMode: LocationTrackingMode.scheduled,
        confidenceScore: 0.3,
        estimatedAt: now,
      );
    }

    // Find bounding stops based on scheduled up_time
    for (int i = 0; i < routeStops.length - 1; i++) {
      final current = routeStops[i];
      final next = routeStops[i + 1];

      final currentMin = TimeUtils.toMinutes(current.upTime);
      final nextMin = TimeUtils.toMinutes(next.upTime);

      if (currentMin != null && nextMin != null && currentMin <= nextMin) {
        if (nowMinutes >= currentMin && nowMinutes <= nextMin) {
          final fraction = (nextMin == currentMin)
              ? 0.0
              : (nowMinutes - currentMin) / (nextMin - currentMin);

          final cLat = current.latitude;
          final cLng = current.longitude;
          final nLat = next.latitude;
          final nLng = next.longitude;

          if (cLat != null && cLng != null && nLat != null && nLng != null) {
            final pLat = cLat + (nLat - cLat) * fraction;
            final pLng = cLng + (nLng - cLng) * fraction;

            return PredictedLocation(
              busId: bus.id,
              latitude: pLat,
              longitude: pLng,
              currentStopId: current.stopId,
              nextStopId: next.stopId,
              trackingMode: LocationTrackingMode.predicted,
              confidenceScore: 0.75,
              estimatedAt: now,
            );
          }
        }
      }
    }

    // Fallback: nearest stop with valid coordinates
    final firstCoord = routeStops.firstWhere(
      (s) => s.hasCoordinates,
      orElse: () => routeStops.first,
    );

    return PredictedLocation(
      busId: bus.id,
      latitude: firstCoord.latitude ?? 22.5626,
      longitude: firstCoord.longitude ?? 88.3529,
      currentStopId: firstCoord.stopId,
      trackingMode: LocationTrackingMode.scheduled,
      confidenceScore: 0.4,
      estimatedAt: now,
    );
  }
}
