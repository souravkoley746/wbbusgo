import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:west_bengal_smart_bus/data/datasources/bus_local_datasource.dart';
import 'package:west_bengal_smart_bus/data/repositories/bus_repository_impl.dart';

void main() {
  late Directory tempDir;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempDir = await Directory.systemTemp.createTemp('wbsb_sbstc_digha_');
    Hive.init(tempDir.path);
    await BusLocalDataSource.init();
  });

  tearDownAll(() async {
    await Hive.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('Barasat -> Digha returns 11+ Going trips with ~4h15m arrival', () async {
    final repo = BusRepositoryImpl(BusLocalDataSource());
    final res = await repo.search(from: 'Barasat', to: 'Digha');
    expect(res.length, greaterThanOrEqualTo(11));
    final firstSbstc = res.firstWhere((b) => b.id == 'bus_sbstc_bst_dgh_0400');
    expect(firstSbstc.source, 'Barasat');
    expect(firstSbstc.departureTime, '04:00');
    expect(firstSbstc.arrivalTime, '08:15');
    expect(firstSbstc.hasVerifiedRoadGeometry, isTrue);
  });

  test('Digha -> Barasat returns 11+ Return trips with ~4h15m arrival', () async {
    final repo = BusRepositoryImpl(BusLocalDataSource());
    final res = await repo.search(from: 'Digha', to: 'Barasat');
    expect(res.length, greaterThanOrEqualTo(11));
    final firstSbstc = res.firstWhere((b) => b.id == 'bus_sbstc_dgh_bst_0600');
    expect(firstSbstc.destination, 'Barasat');
    expect(firstSbstc.departureTime, '06:00');
    expect(firstSbstc.arrivalTime, '10:15');
  });

  test('Asansol -> Digha returns Day and Night SBSTC trips', () async {
    final repo = BusRepositoryImpl(BusLocalDataSource());
    final res = await repo.search(from: 'Asansol', to: 'Digha');
    expect(res.any((b) => b.id == 'bus_sbstc_asn_dgh_day'), isTrue);
    expect(res.any((b) => b.id == 'bus_sbstc_asn_dgh_night'), isTrue);
  });
}
