import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import '../../domain/entities/bus.dart';

/// Service responsible for providing authentic, road-following transit
/// geometries for bus services in West Bengal.
///
/// Adheres strictly to the transit visualization rules:
/// 1. Follows actual roads, not straight lines between stops.
/// 2. Prioritizes verified bus route geometry from the database.
/// 3. Dynamically queries OpenStreetMap / OSRM when geometry is missing.
/// 4. Never draws straight-line connections pretending to be roads.
/// 5. Caches geometry in memory to avoid duplicate network roundtrips.
/// 6. Handles missing coordinates and network timeouts gracefully.
class RouteGeometryService {
  static final Map<String, List<LatLng>> _cache = {};

  /// Fetches or resolves the continuous road-following geometry for [bus].
  static Future<List<LatLng>> getRoadGeometry(Bus bus) async {
    // 1. In-memory cache check
    if (_cache.containsKey(bus.routeId) && _cache[bus.routeId]!.isNotEmpty) {
      return _cache[bus.routeId]!;
    }

    // 2. Prioritize authentic road geometry from the dataset
    if (bus.hasVerifiedRoadGeometry) {
      try {
        final points = (bus.roadGeometry as List)
            .map((p) => LatLng(
                  (p['latitude'] as num).toDouble(),
                  (p['longitude'] as num).toDouble(),
                ))
            .toList();
        if (points.isNotEmpty) {
          _cache[bus.routeId] = points;
          return points;
        }
      } catch (_) {
        // Fall through to dynamic resolution
      }
    }

    // 3. Dynamic resolution via OpenStreetMap / OSRM using sequential stops
    final stopsWithCoords = bus.routeStops
        .where((s) => s.hasCoordinates)
        .toList()
      ..sort((a, b) => a.sequence.compareTo(b.sequence));

    if (stopsWithCoords.length < 2) {
      // Insufficient coordinates to compute an authentic highway route.
      // Strict rule: NEVER fabricate straight lines.
      return const [];
    }

    try {
      final coordString = stopsWithCoords
          .map((s) =>
              '${s.longitude!.toStringAsFixed(5)},${s.latitude!.toStringAsFixed(5)}')
          .join(';');

      final url = Uri.parse(
        'https://router.project-osrm.org/route/v1/driving/$coordString?overview=full&geometries=geojson',
      );

      final response = await http.get(
        url,
        headers: {'User-Agent': 'KolkataSmartBusApp/1.0 (wbsmartbus@wb.gov.in)'},
      ).timeout(const Duration(seconds: 8));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        if (data['code'] == 'Ok' && (data['routes'] as List).isNotEmpty) {
          final coords = data['routes'][0]['geometry']['coordinates'] as List;
          final pts = coords
              .map((c) => LatLng(
                    (c[1] as num).toDouble(),
                    (c[0] as num).toDouble(),
                  ))
              .toList();
          if (pts.isNotEmpty) {
            _cache[bus.routeId] = pts;
            return pts;
          }
        }
      }
    } catch (_) {
      // Network failure or timeout: handled gracefully without crashing
    }

    // Rule: if road geometry unavailable, do not invent straight lines
    return const [];
  }

  /// Clears the in-memory cache (e.g. for testing or refresh)
  static void clearCache() => _cache.clear();
}
