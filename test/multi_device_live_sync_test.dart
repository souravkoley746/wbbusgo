import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:west_bengal_smart_bus/core/services/stop_arrival_history_service.dart';
import 'package:west_bengal_smart_bus/domain/entities/bus.dart';
import 'package:west_bengal_smart_bus/domain/entities/ride_contribution.dart';
import 'package:west_bengal_smart_bus/domain/entities/route_stop.dart';
import 'package:west_bengal_smart_bus/domain/repositories/ride_tracking_repository.dart';
import 'package:west_bengal_smart_bus/presentation/providers/live_location_provider.dart';

class _InMemoryMultiDeviceRepository implements RideTrackingRepository {
  final Map<String, Map<String, RideContribution>> _store = {};
  final Map<String, StreamController<List<RideContribution>>> _controllers = {};

  StreamController<List<RideContribution>> _ctrl(String busId) =>
      _controllers.putIfAbsent(
        busId,
        () => StreamController<List<RideContribution>>.broadcast(),
      );

  @override
  Stream<List<RideContribution>> watchContributions(String busId) =>
      _ctrl(busId).stream;

  @override
  Future<void> pushContribution({
    required String busId,
    required String sessionId,
    required double latitude,
    required double longitude,
    required double accuracyMeters,
    double? speedKmh,
    double? headingDegrees,
  }) async {
    final map = _store.putIfAbsent(busId, () => {});
    map[sessionId] = RideContribution(
      sessionId: sessionId,
      busId: busId,
      latitude: latitude,
      longitude: longitude,
      accuracyMeters: accuracyMeters,
      speedKmh: speedKmh,
      headingDegrees: headingDegrees,
      updatedAt: DateTime.now(),
    );
    _ctrl(busId).add(map.values.toList());
  }

  @override
  Future<void> endRide({
    required String busId,
    required String sessionId,
  }) async {
    _store[busId]?.remove(sessionId);
    _ctrl(busId).add((_store[busId]?.values ?? const []).toList());
  }
}

void main() {
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('wbbus_multidevice_');
    Hive.init(tempDir.path);
    await StopArrivalHistoryService.init();
  });

  tearDownAll(() async {
    await Hive.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('two-device live bus sync updates waiting passenger and records stop arrival', () async {
    final repo = _InMemoryMultiDeviceRepository();
    final now = DateTime.now();
    final nowHHmm =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final stops = [
      const RouteStop(
        stopId: 'stop_kolkata_esplanade',
        stopName: 'Kolkata (Esplanade)',
        sequence: 1,
        latitude: 22.5626,
        longitude: 88.3529,
        upTime: '05:25',
        downTime: null,
      ),
      RouteStop(
        stopId: 'stop_arambagh',
        stopName: 'Arambagh',
        sequence: 2,
        latitude: 22.8810,
        longitude: 87.7815,
        upTime: nowHHmm,
        downTime: null,
      ),
      const RouteStop(
        stopId: 'stop_purulia',
        stopName: 'Purulia',
        sequence: 3,
        latitude: 23.3321,
        longitude: 86.3645,
        upTime: '12:25',
        downTime: null,
      ),
    ];

    final bus = Bus(
      id: 'bus_multidevice_test',
      name: 'BANERJEE',
      alternateName: null,
      registrationNumber: 'WB41J6203',
      agency: null,
      operator: 'BANERJEE',
      busType: 'Private - NON AC',
      contactNumber: null,
      alternateNumber: null,
      source: 'Kolkata (Esplanade)',
      destination: 'Purulia',
      routeId: 'route_multidevice_test',
      routeStops: stops,
    );

    // Device B: Waiting passenger subscribes to live bus updates
    final passengerViewer = LiveLocationProvider(repo, bus);
    passengerViewer.watchBus(bus.id);

    // Device A: Rider on the bus pushes real GPS fix at Arambagh Bus Stand
    await repo.pushContribution(
      busId: bus.id,
      sessionId: 'device_a_rider_uid',
      latitude: 22.8810,
      longitude: 87.7815,
      accuracyMeters: 12.0,
      speedKmh: 42.0,
      headingDegrees: 285.0,
    );

    // Allow async stream + Hive stop recording to settle
    await Future<void>.delayed(const Duration(milliseconds: 100));

    expect(passengerViewer.resolvedLocation, isNotNull);
    expect(passengerViewer.resolvedLocation!.contributorCount, 1);
    expect(passengerViewer.resolvedLocation!.latitude, closeTo(22.8810, 0.001));
    expect(passengerViewer.resolvedLocation!.longitude, closeTo(87.7815, 0.001));

    // Verify StopArrivalHistoryService recorded today's live arrival at Arambagh
    final summary = StopArrivalHistoryService.getStopSummary(bus, stops[1]);
    expect(summary.last7Days.first.isLive, isTrue);
    expect(summary.last7Days.first.actualTime, isNotNull);

    // Device A ends ride -> Device B sees live contributions cleared
    await repo.endRide(busId: bus.id, sessionId: 'device_a_rider_uid');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(passengerViewer.resolvedLocation, isNull);

    passengerViewer.dispose();
  });
}
