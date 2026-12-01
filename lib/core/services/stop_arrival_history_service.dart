import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/intl.dart';
import '../../domain/entities/bus.dart';
import '../../domain/entities/live_location.dart';
import '../../domain/entities/route_geometry.dart';
import '../../domain/entities/route_stop.dart';
import '../utils/geo_utils.dart';
import '../utils/time_utils.dart';
import 'google_traffic_service.dart';

class SegmentTiming {
  final String fromName;
  final String fromTime;
  final String toName;
  final String toTime;
  final bool isSubSegment;

  const SegmentTiming({
    required this.fromName,
    required this.fromTime,
    required this.toName,
    required this.toTime,
    required this.isSubSegment,
  });
}

class BusJourneyStatus {
  final String label;
  final bool reachedDestination;
  final bool isLiveBased;

  const BusJourneyStatus({
    required this.label,
    required this.reachedDestination,
    required this.isLiveBased,
  });
}

class StopArrivalRecord {
  final String dateKey; // yyyy-MM-dd
  final String dayLabel; // e.g., Today, Yesterday, Wed 25/11
  final String? scheduledTime; // HH:mm
  final String? actualTime; // HH:mm (null if no real live record)
  final int? delayMinutes;
  final bool isLive; // true only when recorded from real live GPS

  const StopArrivalRecord({
    required this.dateKey,
    required this.dayLabel,
    this.scheduledTime,
    this.actualTime,
    this.delayMinutes,
    this.isLive = false,
  });
}

class StopArrivalSummary {
  final String scheduledDisplay;
  final String expectedActualDisplay;
  final String etaText;
  final double? remainingDistanceKm;
  final int trafficDelayMinutes;
  final String trafficLabel;
  final StopArrivalRecord yesterdayRecord;
  final List<StopArrivalRecord> last7Days;
  final bool hasAnyLiveRecord;

  const StopArrivalSummary({
    required this.scheduledDisplay,
    required this.expectedActualDisplay,
    required this.etaText,
    required this.remainingDistanceKm,
    required this.trafficDelayMinutes,
    required this.trafficLabel,
    required this.yesterdayRecord,
    required this.last7Days,
    required this.hasAnyLiveRecord,
  });
}

/// Manages real-only 1-week (7-day) stop arrival records (persisted in Hive
/// and synced with Firestore `stop_arrival_history/{busId}/stops/{stopId}/days`)
/// plus per-stop remaining distance, live traffic delay, and ETA.
class StopArrivalHistoryService {
  static const String _boxName = 'stop_arrival_history_v1';
  static Box<dynamic>? _box;
  static const double _stopProximityMeters = 500.0;
  static const double _fallbackBusSpeedKmh = 32.0;

  static Future<void> init() async {
    if (_box != null && _box!.isOpen) return;
    _box = await Hive.openBox<dynamic>(_boxName);
  }

  static String _stopKey(RouteStop stop) =>
      stop.stopId ?? 'seq_${stop.sequence}';

  static String _storageKey(String busId, RouteStop stop) =>
      '$busId::${_stopKey(stop)}';

  static String _dateKey(DateTime dt) => DateFormat('yyyy-MM-dd').format(dt);

  static String _dayLabel(DateTime dt, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(dt.year, dt.month, dt.day);
    final diff = today.difference(target).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    return DateFormat('EEE d/M').format(dt);
  }

  static bool get _firebaseReady {
    try {
      return Firebase.apps.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Syncs the past 7 days of real arrival records from Firestore for [bus]
  /// into local Hive storage so all passengers see shared rider observations.
  static Future<void> syncBusHistoryFromFirestore(Bus bus) async {
    await init();
    if (!_firebaseReady) return;
    final cutoff = _dateKey(DateTime.now().subtract(const Duration(days: 7)));

    try {
      final db = FirebaseFirestore.instance;
      await Future.wait(bus.routeStops.map((stop) async {
        final sKey = _stopKey(stop);
        final snap = await db
            .collection('stop_arrival_history')
            .doc(bus.id)
            .collection('stops')
            .doc(sKey)
            .collection('days')
            .where('dateKey', isGreaterThanOrEqualTo: cutoff)
            .get();
        if (snap.docs.isEmpty) return;

        final key = _storageKey(bus.id, stop);
        final local = _readRawRecords(key);
        for (final doc in snap.docs) {
          final d = doc.data();
          final dKey = d['dateKey'] as String? ?? doc.id;
          local[dKey] = {
            'dateKey': dKey,
            'scheduledTime': d['scheduledTime'],
            'actualTime': d['actualTime'],
            'delayMinutes': d['delayMinutes'],
            'isLive': true,
          };
        }
        local.removeWhere((k, _) => k.compareTo(cutoff) < 0);
        await _box?.put(key, jsonEncode(local));
      }));
    } catch (_) {
      // Offline or Firestore unavailable: continue with local Hive records
    }
  }

  /// Records a real arrival timestamp when a live bus reaches within 500m of
  /// [stop], saving to both local Hive and shared Firestore with 7-day retention.
  static Future<void> recordStopArrival({
    required Bus bus,
    required RouteStop stop,
    required DateTime timestamp,
  }) async {
    await init();
    final key = _storageKey(bus.id, stop);
    final existing = _readRawRecords(key);
    final dKey = _dateKey(timestamp);
    final actualHHmm = TimeUtils.formatHHmm(timestamp);
    final schedHHmm = stop.upTime;

    int? delayMins;
    final schedM = TimeUtils.toMinutes(schedHHmm);
    final actM = TimeUtils.toMinutes(actualHHmm);
    if (schedM != null && actM != null) {
      var diff = actM - schedM;
      if (diff < -720) diff += 24 * 60;
      if (diff > 720) diff -= 24 * 60;
      delayMins = diff;
    }

    final recordMap = <String, dynamic>{
      'dateKey': dKey,
      'scheduledTime': schedHHmm,
      'actualTime': actualHHmm,
      'delayMinutes': delayMins,
      'isLive': true,
    };

    existing[dKey] = recordMap;

    // Strictly retain 1 week (7 days)
    final cutoff = _dateKey(timestamp.subtract(const Duration(days: 7)));
    existing.removeWhere((k, _) => k.compareTo(cutoff) < 0);
    await _box?.put(key, jsonEncode(existing));

    // Persist to shared Firestore database if initialized
    if (_firebaseReady) {
      try {
        await FirebaseFirestore.instance
            .collection('stop_arrival_history')
            .doc(bus.id)
            .collection('stops')
            .doc(_stopKey(stop))
            .collection('days')
            .doc(dKey)
            .set({
          ...recordMap,
          'recordedAt': FieldValue.serverTimestamp(),
          'expireAt': Timestamp.fromDate(timestamp.add(const Duration(days: 7))),
        }, SetOptions(merge: true));
      } catch (_) {
        // Local Hive record is preserved even if offline
      }
    }
  }

  /// Checks all stops of [bus] against a live GPS coordinate and records any
  /// stop within 500m, ONLY if [timestamp] falls within the bus's scheduled/expected
  /// time window (±120 minutes) for that stop.
  static Future<List<RouteStop>> recordNearStopArrivals(
    Bus bus,
    double latitude,
    double longitude,
    DateTime timestamp,
  ) async {
    final matched = <RouteStop>[];
    final actM = timestamp.hour * 60 + timestamp.minute;
    for (final stop in bus.routeStops) {
      if (!stop.hasCoordinates) continue;
      final distMeters = GeoUtils.haversineKm(
            latitude,
            longitude,
            stop.latitude!,
            stop.longitude!,
          ) *
          1000.0;
      if (distMeters <= _stopProximityMeters) {
        // Verify timestamp matches this bus's time window (±120 min) before storing
        var targetHHmm = stop.upTime;
        if (TimeUtils.toMinutes(targetHHmm) == null) {
          final summary = getStopSummary(bus, stop);
          targetHHmm = TimeUtils.addMinutes(
            bus.routeStops.map((s) => s.upTime).where((t) => TimeUtils.toMinutes(t) != null).firstOrNull,
            _estimatedMinutesFromStart(bus, stop, null),
          );
          if (targetHHmm == null && summary.scheduledDisplay != '--:--') {
            targetHHmm = stop.upTime;
          }
        }
        final schedM = TimeUtils.toMinutes(targetHHmm);
        if (schedM != null) {
          var diff = (actM - schedM).abs();
          if (diff > 720) diff = 1440 - diff;
          if (diff > 120) continue; // Outside this bus's scheduled time window
        }
        await recordStopArrival(bus: bus, stop: stop, timestamp: timestamp);
        matched.add(stop);
      }
    }
    return matched;
  }

  static int _estimatedMinutesFromStart(
    Bus bus,
    RouteStop stop,
    RouteTrafficSummary? trafficSummary,
  ) {
    final firstCoord = bus.routeStops.where((s) => s.hasCoordinates).firstOrNull;
    if (firstCoord == null) return 0;
    final speed = (trafficSummary?.averageSpeedKmh != null &&
            trafficSummary!.averageSpeedKmh! >= 5)
        ? trafficSummary.averageSpeedKmh!
        : _fallbackBusSpeedKmh;
    if (stop.hasCoordinates) {
      final km = GeoUtils.haversineKm(
        firstCoord.latitude!,
        firstCoord.longitude!,
        stop.latitude!,
        stop.longitude!,
      );
      return ((km / speed) * 60).round();
    }
    final lastCoord = bus.routeStops.where((s) => s.hasCoordinates).lastOrNull;
    if (lastCoord == null) return 0;
    final totalKm = GeoUtils.haversineKm(
      firstCoord.latitude!,
      firstCoord.longitude!,
      lastCoord.latitude!,
      lastCoord.longitude!,
    );
    final ratio = bus.routeStops.length > 1
        ? ((stop.sequence - 1) / (bus.routeStops.length - 1)).clamp(0.0, 1.0)
        : 1.0;
    return (((totalKm * ratio) / speed) * 60).round();
  }

  static Map<String, dynamic> _readRawRecords(String key) {
    if (_box == null || !_box!.isOpen) return {};
    final raw = _box!.get(key);
    if (raw is String && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          return Map<String, dynamic>.from(decoded);
        }
      } catch (_) {}
    }
    return {};
  }

  /// Computes real-only 7-day history (no fake data), remaining distance,
  /// live traffic delay, and ETA for [stop] on [bus].
  static StopArrivalSummary getStopSummary(
    Bus bus,
    RouteStop stop, {
    LiveLocation? liveLocation,
    int? liveDelayMinutes,
    RouteTrafficSummary? trafficSummary,
  }) {
    final now = DateTime.now();
    final key = _storageKey(bus.id, stop);
    final stored = _readRawRecords(key);
    final schedHHmm = stop.upTime;
    final schedDisplay = TimeUtils.formatDisplay(schedHHmm);

    final records = <StopArrivalRecord>[];
    final liveDelays = <int>[];
    var hasAnyLive = false;

    for (var offset = 0; offset < 7; offset++) {
      final day = now.subtract(Duration(days: offset));
      final dKey = _dateKey(day);
      final label = _dayLabel(day, now);
      final liveEntry = stored[dKey];

      if (liveEntry is Map && liveEntry['isLive'] == true) {
        hasAnyLive = true;
        final act = liveEntry['actualTime'] as String?;
        final del = liveEntry['delayMinutes'] as int?;
        if (del != null) liveDelays.add(del);
        records.add(StopArrivalRecord(
          dateKey: dKey,
          dayLabel: label,
          scheduledTime: (liveEntry['scheduledTime'] as String?) ?? schedHHmm,
          actualTime: act,
          delayMinutes: del,
          isLive: true,
        ));
      } else {
        // Real-only: never fabricate synthetic arrival times
        records.add(StopArrivalRecord(
          dateKey: dKey,
          dayLabel: label,
          scheduledTime: schedHHmm,
          actualTime: null,
          delayMinutes: null,
          isLive: false,
        ));
      }
    }

    // Remaining distance to this stop (from live bus if active, else from start A)
    double? remainingKm;
    final firstCoordStop =
        bus.routeStops.where((s) => s.hasCoordinates).firstOrNull;
    if (stop.hasCoordinates) {
      if (liveLocation != null && !liveLocation.isStale) {
        remainingKm = GeoUtils.haversineKm(
          liveLocation.latitude,
          liveLocation.longitude,
          stop.latitude!,
          stop.longitude!,
        );
      } else if (firstCoordStop != null) {
        remainingKm = GeoUtils.haversineKm(
          firstCoordStop.latitude!,
          firstCoordStop.longitude!,
          stop.latitude!,
          stop.longitude!,
        );
      }
    }

    // Traffic delay scaled proportionally along the route
    final totalRouteDelay = trafficSummary?.trafficDelayMinutes ?? 0;
    final totalStops = bus.routeStops.length;
    final progressRatio = totalStops > 1
        ? ((stop.sequence - 1) / (totalStops - 1)).clamp(0.0, 1.0)
        : 1.0;
    final stopTrafficDelay = (totalRouteDelay * progressRatio).round();

    final trafficLabel = trafficSummary != null && trafficSummary.isAvailable
        ? switch (trafficSummary.overallLevel) {
            CongestionLevel.heavyCongestion =>
              'Heavy jam (+${stopTrafficDelay}m)',
            CongestionLevel.moderate => stopTrafficDelay > 0
                ? 'Moderate traffic (+${stopTrafficDelay}m)'
                : 'Moderate traffic',
            CongestionLevel.freeFlowing => 'Clear road (0m jam)',
            CongestionLevel.unknown => 'Traffic unavailable',
          }
        : 'Checking traffic...';

    // Combine live delay (or recorded average delay) + traffic delay
    final baseDelay = (liveLocation != null &&
            !liveLocation.isStale &&
            liveDelayMinutes != null)
        ? liveDelayMinutes
        : (liveDelays.isNotEmpty
            ? (liveDelays.reduce((a, b) => a + b) / liveDelays.length).round()
            : 0);
    final totalDelay = baseDelay + stopTrafficDelay;

    final expectedHHmm = TimeUtils.addMinutes(schedHHmm, totalDelay);
    var expectedDisplay = TimeUtils.formatDisplay(expectedHHmm);
    final routeStartHHmm = bus.routeStops
        .map((s) => s.upTime)
        .where((t) => TimeUtils.toMinutes(t) != null)
        .firstOrNull;
    final hasActiveLive = liveLocation != null && !liveLocation.isStale;

    String? computeClockTime(int travelMins) {
      if (hasActiveLive) {
        return TimeUtils.formatDisplay(
          TimeUtils.formatHHmm(now.add(Duration(minutes: travelMins))),
        );
      }
      if (expectedDisplay != '--:--') {
        return expectedDisplay;
      }
      if (routeStartHHmm != null) {
        final stopIdx = bus.routeStops.indexOf(stop);
        final routeMins = _computeRouteStopMinutes(bus, trafficSummary);
        final startM = TimeUtils.toMinutes(routeStartHHmm);
        if (stopIdx >= 0 &&
            stopIdx < routeMins.length &&
            startM != null) {
          final hhmm = TimeUtils.addMinutes(
            routeStartHHmm,
            (routeMins[stopIdx] - startM) + baseDelay,
          );
          final formatted = TimeUtils.formatDisplay(hhmm);
          if (formatted != '--:--') return formatted;
        }
        final hhmm = TimeUtils.addMinutes(routeStartHHmm, travelMins + baseDelay);
        final formatted = TimeUtils.formatDisplay(hhmm);
        return formatted != '--:--' ? formatted : null;
      }
      return null;
    }

    // ETA text to reach this stop (duration + exact crossing clock time)
    String etaText;
    if (remainingKm != null && remainingKm < 0.5 && hasActiveLive) {
      final nowClock = TimeUtils.formatDisplay(TimeUtils.formatHHmm(now));
      etaText = 'Arrived / At stop now ($nowClock)';
      if (expectedDisplay == '--:--') expectedDisplay = nowClock;
    } else if (remainingKm != null) {
      final hasLiveSpeed = hasActiveLive &&
          liveLocation.speedKmh != null &&
          liveLocation.speedKmh! >= 5;
      final hasTomTomSpeed = trafficSummary?.averageSpeedKmh != null &&
          trafficSummary!.averageSpeedKmh! >= 5;
      final speed = hasLiveSpeed
          ? liveLocation.speedKmh!
          : (hasTomTomSpeed
              ? trafficSummary.averageSpeedKmh!
              : _fallbackBusSpeedKmh);
      // When live GPS is active, combine live speed with upcoming TomTom traffic jam delay.
      // When using TomTom averageSpeedKmh, congestion is already reflected; only add stopTrafficDelay on static fallback.
      final extraDelay = hasLiveSpeed
          ? stopTrafficDelay
          : (hasTomTomSpeed ? 0 : stopTrafficDelay);
      final travelMins = ((remainingKm / speed) * 60).round() + extraDelay;
      final hrs = travelMins ~/ 60;
      final mins = travelMins % 60;
      final dur = hrs > 0 ? '${hrs}h ${mins}m' : '${mins}m';
      final clockTime = computeClockTime(travelMins);
      if (expectedDisplay == '--:--' && clockTime != null) {
        expectedDisplay = '~$clockTime';
      }
      final timePart = clockTime != null ? ' • ~$clockTime' : '';
      etaText = hasActiveLive
          ? '~$dur away$timePart (${remainingKm.toStringAsFixed(1)} km left)'
          : '~$dur from start$timePart (${remainingKm.toStringAsFixed(1)} km)';
    } else if (firstCoordStop != null) {
      final lastCoordStop =
          bus.routeStops.where((s) => s.hasCoordinates).lastOrNull;
      if (lastCoordStop != null && lastCoordStop != firstCoordStop) {
        final routeKm = GeoUtils.haversineKm(
          firstCoordStop.latitude!,
          firstCoordStop.longitude!,
          lastCoordStop.latitude!,
          lastCoordStop.longitude!,
        );
        final estKm = routeKm * progressRatio;
        final hasLiveSpeed = hasActiveLive &&
            liveLocation.speedKmh != null &&
            liveLocation.speedKmh! >= 5;
        final hasTomTomSpeed = trafficSummary?.averageSpeedKmh != null &&
            trafficSummary!.averageSpeedKmh! >= 5;
        final speed = hasLiveSpeed
            ? liveLocation.speedKmh!
            : (hasTomTomSpeed
                ? trafficSummary.averageSpeedKmh!
                : _fallbackBusSpeedKmh);
        final extraDelay = hasLiveSpeed
            ? stopTrafficDelay
            : (hasTomTomSpeed ? 0 : stopTrafficDelay);
        final estMins = ((estKm / speed) * 60).round() + extraDelay;
        final hrs = estMins ~/ 60;
        final mins = estMins % 60;
        final dur = hrs > 0 ? '${hrs}h ${mins}m' : '${mins}m';
        final clockTime = computeClockTime(estMins);
        if (expectedDisplay == '--:--' && clockTime != null) {
          expectedDisplay = '~$clockTime';
        }
        final timePart = clockTime != null ? ' • ~$clockTime' : '';
        etaText = hasActiveLive
            ? '~$dur away$timePart (est. ${estKm.toStringAsFixed(1)} km)'
            : '~$dur from start$timePart (est. ${estKm.toStringAsFixed(1)} km)';
      } else {
        etaText = expectedDisplay != '--:--'
            ? 'Expected $expectedDisplay'
            : 'Scheduled stop';
      }
    } else {
      etaText = expectedDisplay != '--:--'
          ? 'Expected $expectedDisplay'
          : 'Scheduled stop';
    }

    return StopArrivalSummary(
      scheduledDisplay: schedDisplay,
      expectedActualDisplay: expectedDisplay,
      etaText: etaText,
      remainingDistanceKm: remainingKm,
      trafficDelayMinutes: stopTrafficDelay,
      trafficLabel: trafficLabel,
      yesterdayRecord: records[1],
      last7Days: records,
      hasAnyLiveRecord: hasAnyLive,
    );
  }

  /// Resolves the arrival/departure clock times for the exact [fromQuery] → [toQuery]
  /// segment on [bus] (supports first→last, first→middle, middle→middle, and middle→last).
  static SegmentTiming getSegmentTiming(
    Bus bus, {
    String? fromQuery,
    String? toQuery,
  }) {
    final stops = bus.routeStops;
    if (stops.isEmpty) {
      return SegmentTiming(
        fromName: bus.source,
        fromTime: TimeUtils.formatDisplay(bus.departureTime),
        toName: bus.destination,
        toTime: TimeUtils.formatDisplay(bus.arrivalTime),
        isSubSegment: false,
      );
    }

    int findStopIndex(String? query, {int startAt = 0}) {
      final q = query?.trim() ?? '';
      if (q.isEmpty) return -1;
      final ql = q.toLowerCase();
      for (var i = startAt; i < stops.length; i++) {
        final nm = (stops[i].stopName ?? '').toLowerCase();
        if (nm == ql || nm.startsWith(ql) || nm.contains(ql)) return i;
      }
      return -1;
    }

    final fIdx = findStopIndex(fromQuery);
    final resolvedFromIdx = fIdx >= 0 ? fIdx : 0;
    var tIdx = findStopIndex(toQuery, startAt: resolvedFromIdx + 1);
    if (tIdx < 0 && fIdx >= 0) {
      tIdx = findStopIndex(toQuery, startAt: 0);
    }
    final resolvedToIdx = tIdx >= 0 ? tIdx : stops.length - 1;

    final fromStop = stops[resolvedFromIdx];
    final toStop = stops[resolvedToIdx];
    final fromSum = getStopSummary(bus, fromStop);
    final toSum = getStopSummary(bus, toStop);

    final fromTime = fromSum.scheduledDisplay != '--:--'
        ? fromSum.scheduledDisplay
        : fromSum.expectedActualDisplay;
    final toTime = toSum.scheduledDisplay != '--:--'
        ? toSum.scheduledDisplay
        : toSum.expectedActualDisplay;

    return SegmentTiming(
      fromName: fromStop.stopName ?? bus.source,
      fromTime: fromTime,
      toName: toStop.stopName ?? bus.destination,
      toTime: toTime,
      isSubSegment: resolvedFromIdx > 0 || resolvedToIdx < stops.length - 1,
    );
  }

  /// Returns the current stop progress status ("Reached <Stop>" or
  /// "Reached Destination") for [bus] using live GPS when active, or
  /// TomTom live traffic + schedule times otherwise. Automatically resets after midnight.
  static BusJourneyStatus? getJourneyStatus(
    Bus bus, {
    LiveLocation? liveLocation,
    RouteTrafficSummary? trafficSummary,
    DateTime? now,
  }) {
    final stops = bus.routeStops;
    if (stops.isEmpty) return null;
    final current = now ?? DateTime.now();
    final hasActiveLive = liveLocation != null && !liveLocation.isStale;

    if (hasActiveLive) {
      // Find closest stop to live GPS
      RouteStop? nearest;
      var bestDistM = double.infinity;
      for (final s in stops) {
        if (!s.hasCoordinates) continue;
        final dM = GeoUtils.haversineKm(
              liveLocation.latitude,
              liveLocation.longitude,
              s.latitude!,
              s.longitude!,
            ) *
            1000.0;
        if (dM < bestDistM) {
          bestDistM = dM;
          nearest = s;
        }
      }
      if (nearest != null) {
        final isLast = nearest == stops.last || nearest.sequence == stops.last.sequence;
        if (isLast && bestDistM <= 800) {
          return BusJourneyStatus(
            label: 'Reached Destination (${bus.destination})',
            reachedDestination: true,
            isLiveBased: true,
          );
        }
        final idx = stops.indexOf(nearest);
        final next = (idx >= 0 && idx + 1 < stops.length) ? stops[idx + 1] : null;
        final nextPart = next != null ? ' • Next: ${next.stopName ?? ""}' : '';
        return BusJourneyStatus(
          label: 'Reached ${nearest.stopName ?? bus.source}$nextPart',
          reachedDestination: false,
          isLiveBased: true,
        );
      }
    }

    // Traffic + schedule-based progression for today (resets automatically after 12:00 AM)
    final routeStartHHmm = stops
        .map((s) => s.upTime)
        .where((t) => TimeUtils.toMinutes(t) != null)
        .firstOrNull;
    final startM = TimeUtils.toMinutes(routeStartHHmm);
    if (startM == null) return null;

    final stopMins = _computeRouteStopMinutes(bus, trafficSummary);
    if (stopMins.isEmpty) return null;

    var nowM = current.hour * 60 + current.minute;
    if (nowM < startM) {
      if (stopMins.last > 1440 && nowM + 1440 <= stopMins.last) {
        nowM += 1440; // active overnight journey past midnight
      } else {
        return BusJourneyStatus(
          label: 'Starts at ${TimeUtils.formatDisplay(routeStartHHmm)}',
          reachedDestination: false,
          isLiveBased: false,
        );
      }
    }

    if (nowM >= stopMins.last) {
      return BusJourneyStatus(
        label: 'Reached Destination (${bus.destination})',
        reachedDestination: true,
        isLiveBased: false,
      );
    }

    var reachedIdx = 0;
    for (var i = 0; i < stopMins.length; i++) {
      if (nowM >= stopMins[i]) {
        reachedIdx = i;
      }
    }
    final reachedStop = stops[reachedIdx];
    final nextStop = reachedIdx + 1 < stops.length ? stops[reachedIdx + 1] : null;
    final nextTime = nextStop != null
        ? TimeUtils.formatDisplay(
            TimeUtils.addMinutes(
              routeStartHHmm,
              stopMins[reachedIdx + 1] - startM,
            ),
          )
        : null;
    final nextPart = nextStop != null
        ? ' • Next: ${nextStop.stopName ?? ""}${nextTime != null && nextTime != "--:--" ? " ($nextTime)" : ""}'
        : '';

    return BusJourneyStatus(
      label: 'Reached ${reachedStop.stopName ?? bus.source}$nextPart',
      reachedDestination: false,
      isLiveBased: false,
    );
  }

  /// Computes monotonically non-decreasing minute-of-day timestamps for every
  /// stop on [bus], interpolating unscheduled stops between scheduled anchors
  /// and applying proportional TomTom traffic delay.
  static List<int> _computeRouteStopMinutes(
    Bus bus,
    RouteTrafficSummary? trafficSummary,
  ) {
    final stops = bus.routeStops;
    if (stops.isEmpty) return const [];
    final routeStartHHmm = stops
        .map((s) => s.upTime)
        .where((t) => TimeUtils.toMinutes(t) != null)
        .firstOrNull;
    final startM = TimeUtils.toMinutes(routeStartHHmm);
    if (startM == null) return const [];

    final totalRouteDelay = trafficSummary?.trafficDelayMinutes ?? 0;
    final raw = List<int?>.filled(stops.length, null);
    for (var i = 0; i < stops.length; i++) {
      var m = TimeUtils.toMinutes(stops[i].upTime);
      if (m != null) {
        if (m < startM) m += 24 * 60;
        final ratio = stops.length > 1 ? i / (stops.length - 1) : 1.0;
        raw[i] = m + (totalRouteDelay * ratio).round();
      }
    }

    final result = List<int>.filled(stops.length, startM);
    for (var i = 0; i < stops.length; i++) {
      if (raw[i] != null) {
        result[i] = raw[i]!;
        continue;
      }
      var prevIdx = -1;
      for (var p = i - 1; p >= 0; p--) {
        if (raw[p] != null) {
          prevIdx = p;
          break;
        }
      }
      var nextIdx = -1;
      for (var n = i + 1; n < stops.length; n++) {
        if (raw[n] != null) {
          nextIdx = n;
          break;
        }
      }
      if (prevIdx != -1 && nextIdx != -1) {
        final frac = (i - prevIdx) / (nextIdx - prevIdx);
        result[i] = (raw[prevIdx]! + frac * (raw[nextIdx]! - raw[prevIdx]!)).round();
      } else {
        result[i] = startM + _estimatedMinutesFromStart(bus, stops[i], trafficSummary);
      }
      if (i > 0 && result[i] < result[i - 1]) {
        result[i] = result[i - 1];
      }
    }
    return result;
  }
}
