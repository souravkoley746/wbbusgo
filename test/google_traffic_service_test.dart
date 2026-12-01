import 'package:flutter_test/flutter_test.dart';
import 'package:west_bengal_smart_bus/core/services/google_traffic_service.dart';
import 'package:west_bengal_smart_bus/domain/entities/bus.dart';
import 'package:west_bengal_smart_bus/domain/entities/route_stop.dart';

void main() {
  test('GoogleTrafficService reports configured TomTom live traffic', () async {
    expect(GoogleTrafficService.isConfigured, isTrue);
    expect(GoogleTrafficService.tomtomApiKey.isNotEmpty, isTrue);

    const bus = Bus(
      id: 'bus_test_traffic',
      name: 'BANERJEE',
      alternateName: null,
      registrationNumber: null,
      agency: null,
      operator: 'BANERJEE',
      busType: null,
      contactNumber: null,
      alternateNumber: null,
      source: 'Kolkata (Esplanade)',
      destination: 'Purulia',
      routeId: 'route_test_tomtom',
      routeStops: [
        RouteStop(
          stopId: 'stop_1',
          stopName: 'Kolkata',
          sequence: 1,
          latitude: 22.5626,
          longitude: 88.3529,
          upTime: '05:25',
          downTime: null,
        ),
        RouteStop(
          stopId: 'stop_2',
          stopName: 'Purulia',
          sequence: 2,
          latitude: 23.3321,
          longitude: 86.3645,
          upTime: '12:25',
          downTime: null,
        ),
      ],
    );

    final summary = await GoogleTrafficService.fetchRouteTraffic(bus);
    expect(summary.isConfigured, isTrue);
    expect(summary.statusText.isNotEmpty, isTrue);
  });
}
