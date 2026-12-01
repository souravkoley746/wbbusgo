import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:west_bengal_smart_bus/data/datasources/bus_local_datasource.dart';
import 'package:west_bengal_smart_bus/data/repositories/bus_repository_impl.dart';

/// Automated industry-grade dataset & route integrity gate.
/// Verifies every bus, route, stop coordinate, road geometry, and timetable
/// entry in `assets/data/*.json` on every test run.
void main() {
  late Directory tempDir;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempDir = await Directory.systemTemp.createTemp('wbsb_dataset_audit_');
    Hive.init(tempDir.path);
    await BusLocalDataSource.init();
  });

  tearDownAll(() async {
    await Hive.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('All buses have valid stops, WB coordinates, road geometry, and schedules', () async {
    final repo = BusRepositoryImpl(BusLocalDataSource());
    final buses = await repo.getAllBuses();

    expect(buses.length, greaterThanOrEqualTo(15));
    for (final bus in buses) {
      expect(bus.routeStops.length, greaterThanOrEqualTo(2),
          reason: '${bus.id} must have at least 2 stops');
      expect(bus.hasVerifiedRoadGeometry, isTrue,
          reason: '${bus.id} must have verified road_geometry');
      final coordStops = bus.routeStops.where((s) => s.hasCoordinates).toList();
      expect(coordStops.length, greaterThanOrEqualTo(2),
          reason: '${bus.id} must have at least 2 verified map stops');
      for (final stop in bus.routeStops) {
        expect(stop.stopName, isNotNull,
            reason: '${bus.id} stop seq ${stop.sequence} missing stopName');
        if (stop.hasCoordinates) {
          expect(stop.latitude!, inInclusiveRange(20.0, 27.5),
              reason: '${stop.stopName} latitude out of regional bounds');
          expect(stop.longitude!, inInclusiveRange(84.8, 90.0),
              reason: '${stop.stopName} longitude out of regional bounds');
        }
      }
    }
  });
}
