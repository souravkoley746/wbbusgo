import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:west_bengal_smart_bus/data/datasources/bus_local_datasource.dart';
import 'package:west_bengal_smart_bus/data/repositories/bus_repository_impl.dart';

void main() {
  late Directory tempDir;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempDir = await Directory.systemTemp.createTemp('wbsb_habra_test_');
    Hive.init(tempDir.path);
    await BusLocalDataSource.init();
  });

  tearDownAll(() async {
    await Hive.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('Habra -> Bishnupur returns Going trip (5:45 AM - 12:00 PM) with 17 stops', () async {
    final repo = BusRepositoryImpl(BusLocalDataSource());
    final results = await repo.search(from: 'Habra', to: 'Bishnupur');

    expect(results.any((b) => b.id == 'bus_wbtc_habra_bishnupur'), isTrue);
    expect(results.any((b) => b.id == 'bus_wbtc_bishnupur_habra'), isFalse);
    final bus = results.firstWhere((b) => b.id == 'bus_wbtc_habra_bishnupur');
    expect(bus.source, 'Habra');
    expect(bus.destination, 'Bishnupur');
    expect(bus.departureTime, '05:45');
    expect(bus.arrivalTime, '12:00');
    expect(bus.routeStops.length, 17);
    expect(
      bus.routeStops.take(8).map((s) => s.stopName).toList(),
      [
        'Habra',
        'Ashoknagar Station',
        'Joypul',
        'Bira',
        'Guma',
        'Duttapukur',
        'Bamangachi',
        'Barasat Chapadali',
      ],
    );
    expect(bus.hasVerifiedRoadGeometry, isTrue);
  });

  test('Bishnupur -> Habra returns Return trip (1:50 PM - 7:30 PM) with 17 stops', () async {
    final repo = BusRepositoryImpl(BusLocalDataSource());
    final results = await repo.search(from: 'Bishnupur', to: 'Habra');

    expect(results.any((b) => b.id == 'bus_wbtc_bishnupur_habra'), isTrue);
    expect(results.any((b) => b.id == 'bus_wbtc_habra_bishnupur'), isFalse);
    final bus = results.firstWhere((b) => b.id == 'bus_wbtc_bishnupur_habra');
    expect(bus.source, 'Bishnupur');
    expect(bus.destination, 'Habra');
    expect(bus.departureTime, '13:50');
    expect(bus.arrivalTime, '19:30');
    expect(bus.routeStops.length, 17);
    expect(
      bus.routeStops.skip(9).map((s) => s.stopName).toList(),
      [
        'Barasat Chapadali',
        'Bamangachi',
        'Duttapukur',
        'Guma',
        'Bira',
        'Joypul',
        'Ashoknagar Station',
        'Habra',
      ],
    );
    expect(bus.hasVerifiedRoadGeometry, isTrue);
  });

  test('Intermediate directional search Barasat Chapadali -> Arambagh vs Arambagh -> Barasat Chapadali', () async {
    final repo = BusRepositoryImpl(BusLocalDataSource());

    final going = await repo.search(from: 'Barasat Chapadali', to: 'Arambagh');
    expect(going.any((b) => b.id == 'bus_wbtc_habra_bishnupur'), isTrue);
    expect(going.any((b) => b.id == 'bus_wbtc_bishnupur_habra'), isFalse);

    final ret = await repo.search(from: 'Arambagh', to: 'Barasat Chapadali');
    expect(ret.any((b) => b.id == 'bus_wbtc_bishnupur_habra'), isTrue);
    expect(ret.any((b) => b.id == 'bus_wbtc_habra_bishnupur'), isFalse);
  });
}
