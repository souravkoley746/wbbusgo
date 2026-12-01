import 'package:flutter/foundation.dart';
import '../../domain/entities/bus.dart';
import '../../domain/repositories/bus_repository.dart';

class BusSearchProvider extends ChangeNotifier {
  final BusRepository _repository;

  BusSearchProvider(this._repository);

  bool isLoading = false;
  String? error;
  List<Bus> allBuses = [];
  List<Bus> results = [];
  String fromQuery = '';
  String toQuery = '';
  bool hasSearched = false;

  List<String> _cachedSources = [];
  List<String> _cachedDestinations = [];
  List<_PlaceEntry> _cachedPlaces = [];
  List<_PlaceEntry> _cachedBusNames = [];
  List<MapEntry<String, String>> _cachedPopularRoutes = [];

  List<String> get sources => _cachedSources;
  List<String> get destinations => _cachedDestinations;

  /// Returns up to [limit] matching stop/city names in < 0.2ms (prefix matches first).
  List<String> suggestPlaces(String query, {int limit = 12}) {
    return _suggestFrom(_cachedPlaces, query, limit: limit);
  }

  /// Returns up to [limit] matching bus names / numbers in < 0.2ms.
  List<String> suggestBusNames(String query, {int limit = 12}) {
    return _suggestFrom(_cachedBusNames, query, limit: limit);
  }

  List<String> _suggestFrom(List<_PlaceEntry> entries, String query, {int limit = 12}) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty || entries.isEmpty) return const [];
    final prefix = <String>[];
    final contains = <String>[];
    for (final p in entries) {
      if (p.lower.startsWith(q)) {
        prefix.add(p.name);
        if (prefix.length >= limit) return prefix;
      } else if (prefix.length + contains.length < limit &&
          p.lower.contains(q)) {
        contains.add(p.name);
      }
    }
    return [...prefix, ...contains].take(limit).toList();
  }

  void clearSearch() {
    fromQuery = '';
    toQuery = '';
    hasSearched = false;
    results = List.from(allBuses);
    notifyListeners();
  }

  /// Distinct source/destination pairs, used to render "Popular Routes"
  /// directly from the real dataset instead of a hardcoded list.
  List<MapEntry<String, String>> get popularRoutes => _cachedPopularRoutes;

  void _rebuildSearchIndexes() {
    final srcSet = <String>{};
    final dstSet = <String>{};
    final placeMap = <String, String>{};
    final busNameMap = <String, String>{};
    final seenRoutes = <String>{};
    final routes = <MapEntry<String, String>>[];

    for (final b in allBuses) {
      srcSet.add(b.source);
      dstSet.add(b.destination);
      placeMap.putIfAbsent(b.source.toLowerCase(), () => b.source);
      placeMap.putIfAbsent(b.destination.toLowerCase(), () => b.destination);
      final bn = b.name.trim();
      if (bn.isNotEmpty) {
        busNameMap.putIfAbsent(bn.toLowerCase(), () => bn);
      }
      final alt = b.alternateName?.trim();
      if (alt != null && alt.isNotEmpty) {
        busNameMap.putIfAbsent(alt.toLowerCase(), () => alt);
      }
      for (final s in b.routeStops) {
        final nm = s.stopName?.trim();
        if (nm != null && nm.isNotEmpty) {
          placeMap.putIfAbsent(nm.toLowerCase(), () => nm);
        }
      }
      final key = '${b.source}=>${b.destination}';
      if (seenRoutes.add(key)) {
        routes.add(MapEntry(b.source, b.destination));
      }
    }

    _cachedSources = srcSet.toList()..sort();
    _cachedDestinations = dstSet.toList()..sort();
    _cachedPlaces = placeMap.entries
        .map((e) => _PlaceEntry(e.value, e.key))
        .toList()
      ..sort((a, b) => a.lower.compareTo(b.lower));
    _cachedBusNames = busNameMap.entries
        .map((e) => _PlaceEntry(e.value, e.key))
        .toList()
      ..sort((a, b) => a.lower.compareTo(b.lower));
    _cachedPopularRoutes = routes;
  }

  Future<void> loadInitialData() async {
    isLoading = true;
    error = null;
    notifyListeners();
    try {
      allBuses = await _repository.getAllBuses();
      _rebuildSearchIndexes();
      if (!hasSearched || results.isEmpty) {
        results = List.from(allBuses);
      }
    } catch (e) {
      error = e.toString();
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<void> search(String from, String to) async {
    final f = from.trim();
    final t = to.trim();
    if (hasSearched && fromQuery == f && toQuery == t && !isLoading && results.isNotEmpty) {
      return; // Avoid duplicate execution when already holding matching results
    }
    fromQuery = f;
    toQuery = t;
    isLoading = true;
    hasSearched = true;
    error = null;
    notifyListeners();
    try {
      results = await _repository.search(from: f, to: t);
    } catch (e) {
      error = e.toString();
      results = [];
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  /// General search across bus name, alternate name, registration
  /// number, operator, agency, source, destination, and every
  /// intermediate stop — for the "search by anything" bar.
  Future<void> searchByQuery(String query) async {
    fromQuery = '';
    toQuery = '';
    isLoading = true;
    hasSearched = true;
    error = null;
    notifyListeners();
    try {
      results = await _repository.searchByQuery(query);
    } catch (e) {
      error = e.toString();
      results = [];
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }
}

class _PlaceEntry {
  final String name;
  final String lower;
  const _PlaceEntry(this.name, this.lower);
}
