import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:west_bengal_smart_bus/core/services/google_traffic_service.dart';
import 'package:west_bengal_smart_bus/core/services/stop_arrival_history_service.dart';
import 'package:west_bengal_smart_bus/domain/entities/bus.dart';
import 'package:west_bengal_smart_bus/domain/entities/live_location.dart';
import 'package:west_bengal_smart_bus/domain/entities/route_geometry.dart';
import 'package:west_bengal_smart_bus/domain/entities/route_stop.dart';

void main() {
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('wbbus_history_test_');
    Hive.init(tempDir.path);
    await StopArrivalHistoryService.init();
  });

  tearDownAll(() async {
    await Hive.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('records live stop arrival timestamp and returns 7-day history', () async {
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
      const RouteStop(
        stopId: 'stop_arambagh',
        stopName: 'Arambagh',
        sequence: 2,
        latitude: 22.8810,
        longitude: 87.7815,
        upTime: '08:20',
        downTime: null,
      ),
    ];

    final bus = Bus(
      id: 'bus_test_history',
      name: 'BANERJEE',
      alternateName: null,
      registrationNumber: null,
      agency: null,
      operator: 'BANERJEE',
      busType: null,
      contactNumber: null,
      alternateNumber: null,
      source: 'Kolkata (Esplanade)',
      destination: 'Arambagh',
      routeId: 'route_test',
      routeStops: stops,
    );

    final now = DateTime.now();
    final arrivalAtArambagh = DateTime(now.year, now.month, now.day, 8, 27);

    // Simulate live bus GPS fix at Arambagh Bus Stand
    final recorded = await StopArrivalHistoryService.recordNearStopArrivals(
      bus,
      22.8811,
      87.7816,
      arrivalAtArambagh,
    );

    expect(recorded.length, 1);
    expect(recorded.first.stopId, 'stop_arambagh');

    final summary = StopArrivalHistoryService.getStopSummary(bus, stops[1]);
    expect(summary.last7Days.length, 7);
    expect(summary.last7Days.first.dayLabel, 'Today');
    expect(summary.last7Days.first.isLive, isTrue);
    expect(summary.last7Days.first.actualTime, '08:27');
    expect(summary.last7Days.first.delayMinutes, 7);
    expect(summary.scheduledDisplay, '8:20 AM');
  });

  test('uses live bus speed when liveLocation is active and TomTom speed otherwise', () {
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
      const RouteStop(
        stopId: 'stop_arambagh',
        stopName: 'Arambagh',
        sequence: 2,
        latitude: 22.8810,
        longitude: 87.7815,
        upTime: '08:20',
        downTime: null,
      ),
    ];

    final bus = Bus(
      id: 'bus_speed_priority_test',
      name: 'BANERJEE',
      alternateName: null,
      registrationNumber: null,
      agency: null,
      operator: 'BANERJEE',
      busType: null,
      contactNumber: null,
      alternateNumber: null,
      source: 'Kolkata (Esplanade)',
      destination: 'Arambagh',
      routeId: 'route_speed_test',
      routeStops: stops,
    );

    const traffic = RouteTrafficSummary(
      isConfigured: true,
      isAvailable: true,
      overallLevel: CongestionLevel.moderate,
      trafficDelayMinutes: 0,
      averageSpeedKmh: 30.0,
      statusText: 'Moderate Traffic',
    );

    // 1. Without liveLocation: uses TomTom averageSpeedKmh (30 km/h)
    final noLiveSummary = StopArrivalHistoryService.getStopSummary(
      bus,
      stops[1],
      trafficSummary: traffic,
    );
    expect(noLiveSummary.etaText, contains('from start'));
    expect(noLiveSummary.etaText, contains('2h 17m')); // ~68.5km / 30kmh = 137m

    // 2. With active liveLocation at 60 km/h: uses live GPS speed (60 km/h)
    final liveLoc = LiveLocation(
      busId: bus.id,
      latitude: 22.5626,
      longitude: 88.3529,
      accuracyMeters: 10,
      speedKmh: 60.0,
      headingDegrees: 300,
      updatedAt: DateTime.now(),
      contributorCount: 1,
      clusteredContributorCount: 1,
      confidenceScore: 0.9,
    );
    final liveSummary = StopArrivalHistoryService.getStopSummary(
      bus,
      stops[1],
      liveLocation: liveLoc,
      trafficSummary: traffic,
    );
    expect(liveSummary.etaText, contains('away'));
    expect(liveSummary.etaText, contains('1h 8m')); // ~68.48km / 60kmh = 68m
  });
}
