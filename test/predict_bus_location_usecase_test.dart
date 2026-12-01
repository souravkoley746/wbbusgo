import 'package:flutter_test/flutter_test.dart';
import 'package:west_bengal_smart_bus/domain/entities/bus.dart';
import 'package:west_bengal_smart_bus/domain/entities/live_location.dart';
import 'package:west_bengal_smart_bus/domain/entities/predicted_location.dart';
import 'package:west_bengal_smart_bus/domain/entities/route_stop.dart';
import 'package:west_bengal_smart_bus/domain/usecases/predict_bus_location_usecase.dart';

void main() {
  final usecase = PredictBusLocationUseCase();

  const dummyBus = Bus(
    id: 'bus_test_1',
    name: 'Test Bus',
    alternateName: null,
    registrationNumber: 'WB01A1234',
    agency: null,
    operator: 'WBTC',
    busType: 'Government - NON AC',
    contactNumber: null,
    alternateNumber: null,
    source: 'Howrah Station',
    destination: 'Garia',
    routeId: 'route_1',
    routeStops: [
      RouteStop(sequence: 1, stopId: 'stop_1', stopName: 'Howrah Station', latitude: 22.5830, longitude: 88.3426, upTime: '08:00', downTime: null),
      RouteStop(sequence: 2, stopId: 'stop_2', stopName: 'Kolkata (Esplanade)', latitude: 22.5626, longitude: 88.3529, upTime: '08:30', downTime: null),
      RouteStop(sequence: 3, stopId: 'stop_3', stopName: 'Garia', latitude: 22.4671, longitude: 88.3832, upTime: '09:00', downTime: null),
    ],
  );

  test('returns LIVE tracking mode when a valid live location fix exists', () {
    final live = LiveLocation(
      busId: 'bus_test_1',
      latitude: 22.5500,
      longitude: 88.3500,
      accuracyMeters: 10,
      confidenceScore: 0.9,
      contributorCount: 2,
      clusteredContributorCount: 2,
      updatedAt: DateTime.now(),
    );

    final result = usecase(bus: dummyBus, liveLocation: live);
    expect(result.trackingMode, LocationTrackingMode.live);
    expect(result.latitude, 22.5500);
    expect(result.longitude, 88.3500);
  });

  test('returns PREDICTED tracking mode along polyline when live location is absent', () {
    final fixedTime = DateTime(2026, 8, 20, 8, 15); // Halfway between 08:00 and 08:30
    final result = usecase(bus: dummyBus, liveLocation: null, currentTime: fixedTime);

    expect(result.trackingMode, LocationTrackingMode.predicted);
    expect(result.currentStopId, 'stop_1');
    expect(result.nextStopId, 'stop_2');
    // Interpolated latitude should be midpoint between 22.5830 and 22.5626 -> 22.5728
    expect(result.latitude, closeTo(22.5728, 0.001));
  });
}
