import '../../core/utils/text_match.dart';
import '../../domain/entities/bus.dart';
import '../../domain/repositories/bus_repository.dart';
import '../datasources/bus_local_datasource.dart';

class BusRepositoryImpl implements BusRepository {
  final BusLocalDataSource _localDataSource;
  List<Bus>? _allBusesCache;

  BusRepositoryImpl(this._localDataSource);

  @override
  Future<List<Bus>> getAllBuses() async {
    if (_allBusesCache != null) return _allBusesCache!;
    final hydrated = await _localDataSource.loadAllHydrated();
    _allBusesCache = hydrated
        .map((h) => h.model.toEntity(h.routeStops, roadGeometry: h.roadGeometry))
        .toList();
    return _allBusesCache!;
  }

  @override
  Future<Bus?> getById(String id) async {
    final all = await getAllBuses();
    for (final b in all) {
      if (b.id == id) return b;
    }
    return null;
  }

  @override
  Future<List<Bus>> search({String? from, String? to}) async {
    final all = await getAllBuses();
    final f = from?.trim();
    final t = to?.trim();

    if ((f == null || f.isEmpty) && (t == null || t.isEmpty)) {
      return all;
    }

    // 0. Fast-path exact/substring directional match (avoids Levenshtein DP over 40k+ stops)
    final fLow = f?.toLowerCase() ?? '';
    final tLow = t?.toLowerCase() ?? '';
    final fastMatches = all.where((bus) {
      if (fLow.isNotEmpty && tLow.isNotEmpty) {
        final fromIdx = _fastStopIndex(bus, fLow, fromStart: true);
        final toIdx = _fastStopIndex(bus, tLow, fromStart: false);
        if (fromIdx != -1 && toIdx != -1 && fromIdx < toIdx) {
          return true;
        }
        return bus.source.toLowerCase().contains(fLow) &&
            bus.destination.toLowerCase().contains(tLow);
      }
      final qLow = fLow.isNotEmpty ? fLow : tLow;
      if (bus.source.toLowerCase().contains(qLow) ||
          bus.destination.toLowerCase().contains(qLow)) {
        return true;
      }
      return bus.routeStops.any(
        (s) => s.stopName != null && s.stopName!.toLowerCase().contains(qLow),
      );
    }).toList();
    if (fastMatches.isNotEmpty) return fastMatches;

    // 1. Directional forward fuzzy matches (typo tolerance)
    final forwardMatches = all.where((bus) {
      if (f != null && f.isNotEmpty && t != null && t.isNotEmpty) {
        final fromIdx = _findStopIndex(bus, f, fromStart: true);
        final toIdx = _findStopIndex(bus, t, fromStart: false);
        if (fromIdx != -1 && toIdx != -1 && fromIdx < toIdx) {
          return true;
        }
        // Also check direct source -> destination endpoints
        return TextMatch.fuzzyContains(bus.source, f) &&
            TextMatch.fuzzyContains(bus.destination, t);
      }

      // Single-field search (only 'from' OR only 'to')
      final query = (f != null && f.isNotEmpty) ? f : t!;
      if (TextMatch.fuzzyContains(bus.source, query) ||
          TextMatch.fuzzyContains(bus.destination, query)) {
        return true;
      }
      return bus.routeStops.any(
        (s) => s.stopName != null && TextMatch.fuzzyContains(s.stopName!, query),
      );
    }).toList();

    if (forwardMatches.isNotEmpty ||
        f == null ||
        f.isEmpty ||
        t == null ||
        t.isEmpty) {
      return forwardMatches;
    }

    // Do not return unrelated reverse or cross-district routes when no forward match exists.
    return const [];
  }

  int _fastStopIndex(Bus bus, String qLow, {required bool fromStart}) {
    if (bus.routeStops.isEmpty) {
      if (fromStart && bus.source.toLowerCase().contains(qLow)) return 0;
      if (!fromStart && bus.destination.toLowerCase().contains(qLow)) return 1;
      return -1;
    }
    if (fromStart) {
      for (var i = 0; i < bus.routeStops.length; i++) {
        final name = bus.routeStops[i].stopName;
        if (name != null && name.toLowerCase().contains(qLow)) return i;
      }
    } else {
      for (var i = bus.routeStops.length - 1; i >= 0; i--) {
        final name = bus.routeStops[i].stopName;
        if (name != null && name.toLowerCase().contains(qLow)) return i;
      }
    }
    return -1;
  }

  int _findStopIndex(Bus bus, String query, {required bool fromStart}) {
    if (bus.routeStops.isEmpty) {
      if (fromStart && TextMatch.fuzzyContains(bus.source, query)) return 0;
      if (!fromStart && TextMatch.fuzzyContains(bus.destination, query)) {
        return 1;
      }
      return -1;
    }
    if (fromStart) {
      for (var i = 0; i < bus.routeStops.length; i++) {
        final name = bus.routeStops[i].stopName;
        if (name != null && TextMatch.fuzzyContains(name, query)) return i;
      }
    } else {
      for (var i = bus.routeStops.length - 1; i >= 0; i--) {
        final name = bus.routeStops[i].stopName;
        if (name != null && TextMatch.fuzzyContains(name, query)) return i;
      }
    }
    return -1;
  }

  @override
  Future<List<Bus>> searchByQuery(String query) async {
    if (query.trim().isEmpty) return getAllBuses();
    final all = await getAllBuses();
    return all
        .where((bus) => TextMatch.fuzzyContains(bus.searchBlob, query))
        .toList();
  }
}
