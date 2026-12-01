import 'dart:convert';
import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:http/http.dart' as http;
import '../../domain/entities/bus.dart';
import '../../domain/entities/route_geometry.dart';

class TrafficIncident {
  final double latitude;
  final double longitude;
  final int iconCategory; // e.g., 1=Accident, 6=Jam, 8=RoadClosed, 9=RoadWorks
  final int magnitudeOfDelay; // 0=Unknown, 1=Minor, 2=Moderate, 3=Major, 4=Undefined
  final String description;
  final String? fromRoad;
  final String? toRoad;

  const TrafficIncident({
    required this.latitude,
    required this.longitude,
    required this.iconCategory,
    required this.magnitudeOfDelay,
    required this.description,
    this.fromRoad,
    this.toRoad,
  });
}

class RouteTrafficSummary {
  final bool isConfigured;
  final bool isAvailable;
  final CongestionLevel overallLevel;
  final int? trafficDelayMinutes;
  final double? averageSpeedKmh;
  final String statusText;
  final List<TrafficIncident> incidents;
  final DateTime? updatedAt;

  const RouteTrafficSummary({
    required this.isConfigured,
    required this.isAvailable,
    required this.overallLevel,
    this.trafficDelayMinutes,
    this.averageSpeedKmh,
    required this.statusText,
    this.incidents = const [],
    this.updatedAt,
  });

  String get updatedAgoText {
    if (updatedAt == null) return '';
    final diff = DateTime.now().difference(updatedAt!);
    if (diff.inSeconds < 15) return 'Updated just now';
    if (diff.inSeconds < 60) return 'Updated ${diff.inSeconds}s ago';
    if (diff.inMinutes < 60) return 'Updated ${diff.inMinutes}m ago';
    return 'Updated ${diff.inHours}h ago';
  }
}

class _CachedTraffic {
  final DateTime fetchedAt;
  final RouteTrafficSummary summary;
  const _CachedTraffic(this.fetchedAt, this.summary);
}

/// Fetches real-time route traffic and incidents via:
/// 1. Backend proxy (`TRAFFIC_PROXY_URL`, with 3-min shared Firestore cache), or
/// 2. Google Routes API v2 (`GOOGLE_MAPS_API_KEY`), or
/// 3. TomTom Live Traffic + Incidents v5 (`TOMTOM_API_KEY`).
class GoogleTrafficService {
  static const String trafficProxyUrl = String.fromEnvironment('TRAFFIC_PROXY_URL');
  static const String apiKey = String.fromEnvironment('GOOGLE_MAPS_API_KEY');
  static const String tomtomApiKey = String.fromEnvironment(
    'TOMTOM_API_KEY',
    defaultValue: 'XpgKAR4zYW7u8oCuIXYiy7WAAVHdj6zw',
  );
  static const Duration _cacheTtl = Duration(minutes: 3);
  static final Map<String, _CachedTraffic> _cache = {};
  static final Map<String, String> _placeCache = {};

  static bool get isConfigured =>
      trafficProxyUrl.isNotEmpty || apiKey.isNotEmpty || tomtomApiKey.isNotEmpty;

  /// Resolves a human-readable place name (e.g. "Kazipara, Barasat-I") for
  /// [lat], [lon] using TomTom Reverse Geocode API, cached by ~110m grid cell.
  static Future<String?> reverseGeocodePlace(double lat, double lon) async {
    if (tomtomApiKey.isEmpty) return null;
    final cacheKey = '${lat.toStringAsFixed(3)},${lon.toStringAsFixed(3)}';
    if (_placeCache.containsKey(cacheKey)) {
      return _placeCache[cacheKey];
    }
    try {
      final url = Uri.parse(
        'https://api.tomtom.com/search/2/reverseGeocode/$lat,$lon.json?key=$tomtomApiKey',
      );
      final resp = await http.get(url).timeout(const Duration(seconds: 6));
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final addresses = data['addresses'] as List?;
        if (addresses != null && addresses.isNotEmpty) {
          final addr =
              (addresses.first as Map<String, dynamic>)['address']
                  as Map<String, dynamic>?;
          if (addr != null) {
            final sub = (addr['municipalitySubdivision'] as String?)?.trim();
            final muni = (addr['municipality'] as String?)?.trim();
            final street = (addr['streetName'] as String?)?.trim();
            final freeform = (addr['freeformAddress'] as String?)?.trim();

            final parts = <String>[
              if (sub != null && sub.isNotEmpty) sub,
              if (muni != null && muni.isNotEmpty && muni != sub) muni,
            ];
            final place = parts.isNotEmpty
                ? parts.join(', ')
                : (street != null && street.isNotEmpty
                    ? street
                    : (freeform ?? ''));
            if (place.isNotEmpty) {
              _placeCache[cacheKey] = place;
              return place;
            }
          }
        }
      }
    } catch (_) {}
    return null;
  }

  static Future<RouteTrafficSummary> fetchRouteTraffic(
    Bus bus, {
    bool forceRefresh = false,
  }) async {
    if (!isConfigured) {
      return const RouteTrafficSummary(
        isConfigured: false,
        isAvailable: false,
        overallLevel: CongestionLevel.unknown,
        statusText: 'Traffic API key required for live traffic',
      );
    }

    final existing = _cache[bus.routeId];
    if (!forceRefresh &&
        existing != null &&
        DateTime.now().difference(existing.fetchedAt) < _cacheTtl) {
      return existing.summary;
    }

    // Check shared Firestore 3-minute cache so multiple public users share 1 TomTom call.
    // On periodic forceRefresh, allow a 10s grace window so the 3-minute timer
    // refreshes stale >= 2m50s entries while still sharing recent updates from other users.
    final shared = await _readSharedFirestoreCache(
      bus.routeId,
      maxAgeMs: forceRefresh
          ? _cacheTtl.inMilliseconds - 10000
          : _cacheTtl.inMilliseconds,
    );
    if (shared != null) {
      return shared;
    }

    final stops = bus.routeStops.where((s) => s.hasCoordinates).toList()
      ..sort((a, b) => a.sequence.compareTo(b.sequence));
    if (stops.length < 2) {
      return const RouteTrafficSummary(
        isConfigured: true,
        isAvailable: false,
        overallLevel: CongestionLevel.unknown,
        statusText: 'Insufficient stop coordinates for traffic check',
      );
    }

    final origin = stops.first;
    final dest = stops.last;

    var minLat = origin.latitude!;
    var maxLat = origin.latitude!;
    var minLon = origin.longitude!;
    var maxLon = origin.longitude!;
    for (final s in stops) {
      minLat = math.min(minLat, s.latitude!);
      maxLat = math.max(maxLat, s.latitude!);
      minLon = math.min(minLon, s.longitude!);
      maxLon = math.max(maxLon, s.longitude!);
    }
    final bbox =
        '${(minLon - 0.05).toStringAsFixed(4)},${(minLat - 0.05).toStringAsFixed(4)},${(maxLon + 0.05).toStringAsFixed(4)},${(maxLat + 0.05).toStringAsFixed(4)}';

    if (trafficProxyUrl.isNotEmpty) {
      final proxyResult = await _fetchFromProxy(
        bus.routeId,
        origin.latitude!,
        origin.longitude!,
        dest.latitude!,
        dest.longitude!,
        bbox,
      );
      if (proxyResult != null) return proxyResult;
    }

    if (apiKey.isNotEmpty) {
      final googleResult = await _fetchGoogleTraffic(
        bus.routeId,
        origin.latitude!,
        origin.longitude!,
        dest.latitude!,
        dest.longitude!,
      );
      if (googleResult != null) return googleResult;
    }

    if (tomtomApiKey.isNotEmpty) {
      final tomtomResult = await _fetchTomTomTraffic(
        bus.routeId,
        origin.latitude!,
        origin.longitude!,
        dest.latitude!,
        dest.longitude!,
        bbox,
      );
      if (tomtomResult != null) return tomtomResult;
    }

    return const RouteTrafficSummary(
      isConfigured: true,
      isAvailable: false,
      overallLevel: CongestionLevel.unknown,
      statusText: 'Live traffic temporarily unavailable',
    );
  }

  static Future<RouteTrafficSummary?> _fetchFromProxy(
    String routeId,
    double origLat,
    double origLon,
    double destLat,
    double destLon,
    String bbox,
  ) async {
    try {
      final uri = Uri.parse(trafficProxyUrl).replace(queryParameters: {
        'routeId': routeId,
        'origLat': '$origLat',
        'origLon': '$origLon',
        'destLat': '$destLat',
        'destLon': '$destLon',
        'bbox': bbox,
      });
      final resp = await http.get(uri).timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final travelSec = (data['travelTimeInSeconds'] as num?)?.toInt() ?? 0;
        final delaySec = (data['trafficDelayInSeconds'] as num?)?.toInt() ?? 0;
        final lengthMeters = (data['lengthInMeters'] as num?)?.toDouble() ?? 0;
        final rawIncidents = (data['incidents'] as List?) ?? const [];
        final incidents = _parseTomTomIncidents(rawIncidents);
        final summary = _buildSummary(
          travelSec,
          travelSec - delaySec,
          delaySec,
          lengthMeters,
          incidents,
        );
        _cache[routeId] = _CachedTraffic(DateTime.now(), summary);
        return summary;
      }
    } catch (_) {}
    return null;
  }

  static Future<RouteTrafficSummary?> _fetchTomTomTraffic(
    String routeId,
    double origLat,
    double origLon,
    double destLat,
    double destLon,
    String bbox,
  ) async {
    try {
      final routeUrl = Uri.parse(
        'https://api.tomtom.com/routing/1/calculateRoute/$origLat,$origLon:$destLat,$destLon/json'
        '?traffic=true&computeTravelTimeFor=all&travelMode=bus&key=$tomtomApiKey',
      );
      final incUrl = Uri.parse(
        'https://api.tomtom.com/traffic/services/5/incidentDetails'
        '?bbox=$bbox&fields=${Uri.encodeComponent('{incidents{type,geometry{type,coordinates},properties{iconCategory,magnitudeOfDelay,events{description},from,to}}}')}'
        '&language=en-GB&key=$tomtomApiKey',
      );

      var responses = await Future.wait([
        http.get(routeUrl).timeout(const Duration(seconds: 8)),
        http.get(incUrl).timeout(const Duration(seconds: 8)),
      ]);

      // Retry once after 1.1s if TomTom free-tier QPS limit (HTTP 429) triggers
      if (responses[0].statusCode == 429) {
        await Future<void>.delayed(const Duration(milliseconds: 1100));
        responses = await Future.wait([
          http.get(routeUrl).timeout(const Duration(seconds: 8)),
          http.get(incUrl).timeout(const Duration(seconds: 8)),
        ]);
      }

      final routeResp = responses[0];
      final incResp = responses[1];
      if (routeResp.statusCode == 200) {
        final data = jsonDecode(routeResp.body) as Map<String, dynamic>;
        final routes = data['routes'] as List?;
        if (routes != null && routes.isNotEmpty) {
          final summaryMap =
              (routes.first as Map<String, dynamic>)['summary']
                  as Map<String, dynamic>;
          final lengthMeters =
              (summaryMap['lengthInMeters'] as num?)?.toDouble() ?? 0;
          final travelSec =
              (summaryMap['liveTrafficIncidentsTravelTimeInSeconds'] as num?)
                      ?.toInt() ??
                  (summaryMap['travelTimeInSeconds'] as num?)?.toInt() ??
                  0;
          final noTrafficSec =
              (summaryMap['noTrafficTravelTimeInSeconds'] as num?)?.toInt() ??
                  travelSec;
          final hasExplicitDelay = summaryMap.containsKey('trafficDelayInSeconds');
          final rawDelaySec =
              (summaryMap['trafficDelayInSeconds'] as num?)?.toInt() ?? 0;
          final delaySec = hasExplicitDelay
              ? math.max(0, rawDelaySec)
              : math.max(0, travelSec - noTrafficSec);

          var incidents = <TrafficIncident>[];
          var rawIncidentsList = <dynamic>[];
          if (incResp.statusCode == 200) {
            final incData = jsonDecode(incResp.body) as Map<String, dynamic>;
            rawIncidentsList =
                ((incData['incidents'] as List?) ?? const []).take(20).toList();
            incidents = _parseTomTomIncidents(rawIncidentsList);
          }

          final summary = _buildSummary(
            travelSec,
            noTrafficSec,
            delaySec,
            lengthMeters,
            incidents,
          );
          _cache[routeId] = _CachedTraffic(DateTime.now(), summary);
          _writeSharedFirestoreCache(
            routeId: routeId,
            lengthInMeters: lengthMeters.round(),
            travelTimeInSeconds: travelSec,
            noTrafficTravelTimeInSeconds: noTrafficSec,
            trafficDelayInSeconds: delaySec,
            incidents: rawIncidentsList,
          );
          return summary;
        }
      }
    } catch (_) {}
    return null;
  }

  static bool get _firebaseReady {
    try {
      return Firebase.apps.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  static Future<RouteTrafficSummary?> _readSharedFirestoreCache(
    String routeId, {
    int? maxAgeMs,
  }) async {
    if (!_firebaseReady) return null;
    try {
      final doc = await FirebaseFirestore.instance
          .collection('traffic_cache')
          .doc(routeId)
          .get();
      if (!doc.exists) return null;
      final data = doc.data();
      if (data == null) return null;
      final cachedAtMs = (data['cachedAtMs'] as num?)?.toInt();
      final payload = data['payload'] as Map<String, dynamic>?;
      if (cachedAtMs == null || payload == null) return null;

      final limitMs = maxAgeMs ?? _cacheTtl.inMilliseconds;
      final ageMs = DateTime.now().millisecondsSinceEpoch - cachedAtMs;
      if (ageMs < 0 || ageMs >= limitMs) return null;

      final travelSec = (payload['travelTimeInSeconds'] as num?)?.toInt() ?? 0;
      final noTrafficSec =
          (payload['noTrafficTravelTimeInSeconds'] as num?)?.toInt() ??
              travelSec;
      final delaySec = (payload['trafficDelayInSeconds'] as num?)?.toInt() ?? 0;
      final lengthMeters =
          (payload['lengthInMeters'] as num?)?.toDouble() ?? 0;
      final rawIncidents = (payload['incidents'] as List?) ?? const [];
      final incidents = _parseTomTomIncidents(rawIncidents);
      final fetchedAt = DateTime.fromMillisecondsSinceEpoch(cachedAtMs);

      final summary = _buildSummary(
        travelSec,
        noTrafficSec,
        delaySec,
        lengthMeters,
        incidents,
        updatedAt: fetchedAt,
      );
      _cache[routeId] = _CachedTraffic(fetchedAt, summary);
      return summary;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _writeSharedFirestoreCache({
    required String routeId,
    required int lengthInMeters,
    required int travelTimeInSeconds,
    required int noTrafficTravelTimeInSeconds,
    required int trafficDelayInSeconds,
    required List<dynamic> incidents,
  }) async {
    if (!_firebaseReady) return;
    try {
      await FirebaseFirestore.instance
          .collection('traffic_cache')
          .doc(routeId)
          .set({
        'cachedAtMs': DateTime.now().millisecondsSinceEpoch,
        'payload': {
          'lengthInMeters': lengthInMeters,
          'travelTimeInSeconds': travelTimeInSeconds,
          'noTrafficTravelTimeInSeconds': noTrafficTravelTimeInSeconds,
          'trafficDelayInSeconds': trafficDelayInSeconds,
          'incidents': incidents.take(20).toList(),
        },
      });
    } catch (_) {
      // Ignore Firestore write error if offline or unauthenticated
    }
  }

  static RouteTrafficSummary _buildSummary(
    int travelSec,
    int noTrafficSec,
    int delaySec,
    double lengthMeters,
    List<TrafficIncident> incidents, {
    DateTime? updatedAt,
  }) {
    final delayMins = math.max(0, (delaySec / 60.0).round());
    final totalMins = (travelSec / 60.0).round();
    final hrs = totalMins ~/ 60;
    final remMins = totalMins % 60;
    final etaStr = hrs > 0 ? '${hrs}h ${remMins}m' : '${remMins}m';

    final lengthKm = lengthMeters / 1000.0;
    final avgSpeedKmh =
        (travelSec > 0 && lengthKm > 0) ? lengthKm / (travelSec / 3600.0) : null;
    final delayRatio =
        noTrafficSec > 0 ? (delaySec / noTrafficSec).clamp(0.0, 10.0) : 0.0;

    final level = (delayRatio >= 0.25 ||
            delayMins >= 15 ||
            (avgSpeedKmh != null && avgSpeedKmh < 12))
        ? CongestionLevel.heavyCongestion
        : ((delayRatio >= 0.08 ||
                delayMins >= 5 ||
                (avgSpeedKmh != null && avgSpeedKmh < 18))
            ? CongestionLevel.moderate
            : CongestionLevel.freeFlowing);

    final delayPart = delayMins > 0 ? '+${delayMins}m delay' : 'Slow flow';
    final speedPart =
        avgSpeedKmh != null ? ' • ${avgSpeedKmh.round()} km/h' : '';
    final incSuffix =
        incidents.isNotEmpty ? ' • ${incidents.length} alert(s)' : '';

    final label = switch (level) {
      CongestionLevel.heavyCongestion =>
        'Heavy Traffic ($delayPart) • Est. $etaStr$speedPart$incSuffix',
      CongestionLevel.moderate =>
        'Moderate Traffic ($delayPart) • Est. $etaStr$speedPart$incSuffix',
      CongestionLevel.freeFlowing =>
        'Clear Traffic${delayMins > 0 ? " (+${delayMins}m)" : ""} • Est. $etaStr (Live)$speedPart$incSuffix',
      CongestionLevel.unknown => 'Traffic status unavailable',
    };

    return RouteTrafficSummary(
      isConfigured: true,
      isAvailable: true,
      overallLevel: level,
      trafficDelayMinutes: delayMins,
      averageSpeedKmh: avgSpeedKmh,
      statusText: label,
      incidents: incidents,
      updatedAt: updatedAt ?? DateTime.now(),
    );
  }

  static List<TrafficIncident> _parseTomTomIncidents(List<dynamic> raw) {
    final result = <TrafficIncident>[];
    for (final item in raw.take(20)) {
      if (item is! Map<String, dynamic>) continue;
      final geom = item['geometry'] as Map<String, dynamic>?;
      final props = item['properties'] as Map<String, dynamic>?;
      if (geom == null || props == null) continue;

      final coords = geom['coordinates'];
      double? lat;
      double? lon;
      if (geom['type'] == 'Point' && coords is List && coords.length >= 2) {
        lon = (coords[0] as num).toDouble();
        lat = (coords[1] as num).toDouble();
      } else if (geom['type'] == 'LineString' &&
          coords is List &&
          coords.isNotEmpty &&
          coords.first is List) {
        final firstPt = coords.first as List;
        if (firstPt.length >= 2) {
          lon = (firstPt[0] as num).toDouble();
          lat = (firstPt[1] as num).toDouble();
        }
      }
      if (lat == null || lon == null) continue;

      final events = (props['events'] as List?) ?? const [];
      final desc = events.isNotEmpty
          ? ((events.first as Map<String, dynamic>)['description'] as String? ??
              'Traffic Incident')
          : 'Traffic Incident';

      result.add(TrafficIncident(
        latitude: lat,
        longitude: lon,
        iconCategory: (props['iconCategory'] as num?)?.toInt() ?? 0,
        magnitudeOfDelay: (props['magnitudeOfDelay'] as num?)?.toInt() ?? 0,
        description: desc,
        fromRoad: props['from'] as String?,
        toRoad: props['to'] as String?,
      ));
    }
    return result;
  }

  static Future<RouteTrafficSummary?> _fetchGoogleTraffic(
    String routeId,
    double origLat,
    double origLon,
    double destLat,
    double destLon,
  ) async {
    try {
      final response = await http
          .post(
            Uri.parse(
              'https://routes.googleapis.com/directions/v2:computeRoutes',
            ),
            headers: {
              'Content-Type': 'application/json',
              'X-Goog-Api-Key': apiKey,
              'X-Goog-FieldMask':
                  'routes.duration,routes.staticDuration,routes.travelAdvisory.speedReadingIntervals',
            },
            body: jsonEncode({
              'origin': {
                'location': {
                  'latLng': {'latitude': origLat, 'longitude': origLon}
                }
              },
              'destination': {
                'location': {
                  'latLng': {'latitude': destLat, 'longitude': destLon}
                }
              },
              'travelMode': 'DRIVE',
              'routingPreference': 'TRAFFIC_AWARE_OPTIMAL',
              'extraComputations': ['TRAFFIC_ON_POLYLINE'],
            }),
          )
          .timeout(const Duration(seconds: 8));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final routes = data['routes'] as List?;
        if (routes != null && routes.isNotEmpty) {
          final route = routes.first as Map<String, dynamic>;
          final durSec = _parseDurationSeconds(route['duration'] as String?);
          final staticSec =
              _parseDurationSeconds(route['staticDuration'] as String?);
          final delayMins = (durSec != null && staticSec != null)
              ? ((durSec - staticSec) / 60.0).round()
              : 0;

          final advisory =
              route['travelAdvisory'] as Map<String, dynamic>? ?? {};
          final intervals =
              (advisory['speedReadingIntervals'] as List?) ?? const [];

          var jamCount = 0;
          var slowCount = 0;
          for (final item in intervals) {
            final speed = (item as Map<String, dynamic>)['speed'] as String?;
            if (speed == 'TRAFFIC_JAM') jamCount++;
            if (speed == 'SLOW') slowCount++;
          }

          final level = jamCount > 0 || delayMins >= 15
              ? CongestionLevel.heavyCongestion
              : (slowCount > 0 || delayMins >= 5
                  ? CongestionLevel.moderate
                  : CongestionLevel.freeFlowing);

          final label = switch (level) {
            CongestionLevel.heavyCongestion =>
              'Heavy Google Traffic (+${delayMins}m)',
            CongestionLevel.moderate =>
              'Moderate Google Traffic (+${delayMins}m)',
            CongestionLevel.freeFlowing => 'Clear Traffic (Google Maps Live)',
            CongestionLevel.unknown => 'Traffic status unavailable',
          };

          final summary = RouteTrafficSummary(
            isConfigured: true,
            isAvailable: true,
            overallLevel: level,
            trafficDelayMinutes: delayMins,
            statusText: label,
            updatedAt: DateTime.now(),
          );
          _cache[routeId] = _CachedTraffic(DateTime.now(), summary);
          return summary;
        }
      }
    } catch (_) {}
    return null;
  }

  static int? _parseDurationSeconds(String? raw) {
    if (raw == null || !raw.endsWith('s')) return null;
    return int.tryParse(raw.substring(0, raw.length - 1));
  }
}
