import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../../core/constants/app_colors.dart';
import '../../core/services/google_traffic_service.dart';
import '../../core/services/route_geometry_service.dart';
import '../../core/services/stop_arrival_history_service.dart';
import '../../core/utils/time_utils.dart';
import '../../domain/entities/bus.dart';
import '../../domain/entities/route_geometry.dart';
import '../../domain/entities/route_stop.dart';

/// Interactive transit route map for West Bengal Smart Bus.
///
/// Highlights the complete road-following bus route using a prominent
/// CONTINUOUS GREEN LINE, marks all bus stands and intermediate stoppages
/// from start to destination bus stand, and supports dynamic switching
/// between candidate buses.
class BusRouteMapView extends StatefulWidget {
  final Bus bus;
  final List<Bus>? alternativeBuses;
  final ValueChanged<Bus>? onSelectBus;
  final bool showControls;
  final double? height;

  const BusRouteMapView({
    super.key,
    required this.bus,
    this.alternativeBuses,
    this.onSelectBus,
    this.showControls = true,
    this.height,
  });

  @override
  State<BusRouteMapView> createState() => _BusRouteMapViewState();
}

class _BusRouteMapViewState extends State<BusRouteMapView> {
  final MapController _mapController = MapController();
  List<LatLng> _roadPoints = [];
  bool _isLoading = true;
  bool _geometryError = false;
  bool _tileError = false;
  RouteStop? _selectedStop;
  TrafficIncident? _selectedIncident;
  bool _showPast7Days = false;
  RouteTrafficSummary? _trafficSummary;
  bool _isRefreshingTraffic = false;
  Timer? _agoTicker;

  @override
  void initState() {
    super.initState();
    _loadGeometry();
    _agoTicker = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!mounted) return;
      final updatedAt = _trafficSummary?.updatedAt;
      if (updatedAt != null &&
          !_isRefreshingTraffic &&
          DateTime.now().difference(updatedAt) >= const Duration(minutes: 3)) {
        _isRefreshingTraffic = true;
        GoogleTrafficService.fetchRouteTraffic(widget.bus, forceRefresh: true)
            .then((summary) {
          if (mounted) {
            setState(() {
              _trafficSummary = summary;
              _isRefreshingTraffic = false;
            });
          }
        }).catchError((_) {
          _isRefreshingTraffic = false;
        });
      } else if (updatedAt != null) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _agoTicker?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant BusRouteMapView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bus.id != widget.bus.id) {
      _selectedStop = null;
      _showPast7Days = false;
      _trafficSummary = null;
      _loadGeometry();
    }
  }

  Future<void> _loadGeometry() async {
    setState(() {
      _roadPoints = [];
      _isLoading = true;
      _geometryError = false;
    });
    GoogleTrafficService.fetchRouteTraffic(widget.bus).then((summary) {
      if (mounted) {
        setState(() => _trafficSummary = summary);
      }
    });
    StopArrivalHistoryService.syncBusHistoryFromFirestore(widget.bus).then((_) {
      if (mounted) setState(() {});
    });
    try {
      final points = await RouteGeometryService.getRoadGeometry(widget.bus);
      if (!mounted) return;

      setState(() {
        _roadPoints = points;
        _isLoading = false;
        _geometryError = points.isEmpty && widget.bus.routeStops.length >= 2;
      });

      // Automatically fit bounds once points are loaded
      WidgetsBinding.instance.addPostFrameCallback((_) => _fitRouteBounds());
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _geometryError = true;
      });
    }
  }

  void _selectStop(RouteStop stop) {
    setState(() {
      _selectedStop = stop;
      _selectedIncident = null;
      _showPast7Days = false;
    });
  }

  void _fitRouteBounds() {
    final bounds = _calculateBounds();
    if (bounds != null) {
      try {
        _mapController.fitCamera(
          CameraFit.bounds(
            bounds: bounds,
            padding: const EdgeInsets.only(
              top: 70,
              bottom: 80,
              left: 40,
              right: 40,
            ),
          ),
        );
      } catch (_) {
        // Map not mounted or ready yet
      }
    }
  }

  LatLngBounds? _calculateBounds() {
    if (_roadPoints.isNotEmpty) {
      return LatLngBounds.fromPoints(_roadPoints);
    }
    final stopPoints = widget.bus.routeStops
        .where((s) => s.hasCoordinates)
        .map((s) => LatLng(s.latitude!, s.longitude!))
        .toList();
    if (stopPoints.length >= 2) {
      return LatLngBounds.fromPoints(stopPoints);
    } else if (stopPoints.isNotEmpty) {
      return LatLngBounds.fromPoints([
        stopPoints.first,
        LatLng(stopPoints.first.latitude + 0.05, stopPoints.first.longitude + 0.05),
      ]);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final bounds = _calculateBounds();
    final center = bounds?.center ?? const LatLng(22.5726, 88.3639);

    final stopsWithCoords = widget.bus.routeStops
        .where((s) => s.hasCoordinates)
        .toList()
      ..sort((a, b) => a.sequence.compareTo(b.sequence));

    final sourceStop = stopsWithCoords.isNotEmpty ? stopsWithCoords.first : null;
    final destStop = stopsWithCoords.length > 1 ? stopsWithCoords.last : null;
    final intermediateStops = stopsWithCoords
        .where((s) => s != sourceStop && s != destStop)
        .toList();

    Widget mapWidget = Stack(
      children: [
        FlutterMap(
          mapController: _mapController,
          options: MapOptions(
            initialCenter: center,
            initialZoom: 8,
            onMapReady: _fitRouteBounds,
            initialCameraFit: bounds != null
                ? CameraFit.bounds(
                    bounds: bounds,
                    padding: const EdgeInsets.only(
                      top: 70,
                      bottom: 80,
                      left: 40,
                      right: 40,
                    ),
                  )
                : null,
          ),
          children: [
            // 1. Base Map Layer: OpenStreetMap geographic data with colourful road hierarchy & zero watermarks
            TileLayer(
              urlTemplate: 'https://{s}.tile.openstreetmap.fr/hot/{z}/{x}/{y}.png',
              subdomains: const ['a', 'b'],
              userAgentPackageName: 'com.wbsmartbus.app',
              maxZoom: 19,
              errorTileCallback: (tile, error, stackTrace) {
                if (!_tileError && mounted) {
                  setState(() => _tileError = true);
                }
              },
            ),
            // Bus Stands and Bus Stop Markers (no colored route polyline)
            MarkerLayer(
              markers: [
                // Intermediate stops with sequence numbers
                for (final stop in intermediateStops)
                  Marker(
                    point: LatLng(stop.latitude!, stop.longitude!),
                    width: 36,
                    height: 36,
                    child: Tooltip(
                      message:
                          '${stop.stopName ?? "Stop"} (${stop.upTime ?? "Scheduled"})',
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _selectStop(stop),
                        child: Center(
                          child: Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: _selectedStop == stop
                                  ? AppColors.googleMapsGreenLight
                                  : Colors.white,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: AppColors.googleMapsGreen,
                                width: _selectedStop == stop ? 3 : 2.5,
                              ),
                              boxShadow: const [
                                BoxShadow(
                                  color: Colors.black26,
                                  blurRadius: 4,
                                  offset: Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Center(
                              child: Text(
                                '${stop.sequence}',
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.googleMapsGreenDark,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                // Source Bus Stand (Green "A" / Departure Marker)
                if (sourceStop != null)
                  Marker(
                    point: LatLng(sourceStop.latitude!, sourceStop.longitude!),
                    width: 90,
                    height: 62,
                    alignment: Alignment.topCenter,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _selectStop(sourceStop),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                            decoration: BoxDecoration(
                              color: AppColors.googleMapsGreenDark,
                              borderRadius: BorderRadius.circular(8),
                              boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 4, offset: Offset(0, 2))],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: const Text('A', style: TextStyle(color: AppColors.googleMapsGreenDark, fontSize: 9, fontWeight: FontWeight.bold)),
                                ),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    sourceStop.stopName ?? widget.bus.source,
                                    style: const TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.bold),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(Icons.location_pin, color: AppColors.googleMapsGreen, size: 34),
                        ],
                      ),
                    ),
                  ),

                // Destination Bus Stand (Red "B" / Arrival Marker)
                if (destStop != null)
                  Marker(
                    point: LatLng(destStop.latitude!, destStop.longitude!),
                    width: 90,
                    height: 62,
                    alignment: Alignment.topCenter,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _selectStop(destStop),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xFFC5221F),
                              borderRadius: BorderRadius.circular(8),
                              boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 4, offset: Offset(0, 2))],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: const Text('B', style: TextStyle(color: Color(0xFFC5221F), fontSize: 9, fontWeight: FontWeight.bold)),
                                ),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    destStop.stopName ?? widget.bus.destination,
                                    style: const TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.bold),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(Icons.location_pin, color: Color(0xFFEA4335), size: 34),
                        ],
                      ),
                    ),
                  ),

                // Live Traffic Incident Markers (Accidents, Roadworks, Jams)
                if (_trafficSummary != null)
                  for (final inc in _trafficSummary!.incidents)
                    Marker(
                      point: LatLng(inc.latitude, inc.longitude),
                      width: 30,
                      height: 30,
                      child: GestureDetector(
                        onTap: () => setState(() {
                          _selectedIncident = inc;
                          _selectedStop = null;
                        }),
                        child: Tooltip(
                          message:
                              '${inc.description}${inc.fromRoad != null ? " (${inc.fromRoad})" : ""}',
                          child: Container(
                            decoration: BoxDecoration(
                              color: inc.magnitudeOfDelay >= 3
                                  ? AppColors.staleRed
                                  : Colors.orange.shade700,
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 2),
                              boxShadow: const [
                                BoxShadow(color: Colors.black26, blurRadius: 4),
                              ],
                            ),
                            child: Icon(
                              inc.iconCategory == 9
                                  ? Icons.construction
                                  : Icons.warning_amber_rounded,
                              color: Colors.white,
                              size: 16,
                            ),
                          ),
                        ),
                      ),
                    ),
              ],
            ),
            // Map Attribution: OpenStreetMap contributors & OSM France
            RichAttributionWidget(
              alignment: AttributionAlignment.bottomLeft,
              attributions: [
                TextSourceAttribution(
                  '© OpenStreetMap contributors, © OSM France',
                  onTap: () {},
                ),
              ],
            ),
          ],
        ),

        // TOP HEADER: Route Overview Pill
        Positioned(
          top: 12,
          left: 12,
          right: 12,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Card(
                elevation: 4,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: const BoxDecoration(
                          color: AppColors.googleMapsGreenLight,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.directions_bus, color: AppColors.googleMapsGreen, size: 20),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${widget.bus.name} (${widget.bus.operator})',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              '${widget.bus.source} → ${widget.bus.destination}',
                              style: TextStyle(color: Colors.grey.shade700, fontSize: 12),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      if (_isLoading)
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      else
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: AppColors.googleMapsGreenLight,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: AppColors.googleMapsGreen, width: 1),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.location_on, size: 12, color: AppColors.googleMapsGreen),
                              const SizedBox(width: 4),
                              Text(
                                '${stopsWithCoords.length} STOPS',
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.googleMapsGreenDark,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Builder(
                builder: (context) {
                  final traffic = _trafficSummary;
                  final ago = traffic?.updatedAgoText ?? '';
                  final baseText = traffic?.statusText ?? 'Checking live traffic...';
                  final text = ago.isNotEmpty ? '$baseText • $ago' : baseText;
                  final iconColor = switch (traffic?.overallLevel) {
                    CongestionLevel.freeFlowing => AppColors.liveGreen,
                    CongestionLevel.moderate => Colors.orange,
                    CongestionLevel.heavyCongestion => AppColors.staleRed,
                    _ => Colors.grey,
                  };
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.78),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.traffic, size: 13, color: iconColor),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            text,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),

              // MULTI-BUS ALTERNATIVE SELECTOR
              if (widget.alternativeBuses != null && widget.alternativeBuses!.length > 1) ...[
                const SizedBox(height: 6),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: widget.alternativeBuses!.take(25).map((altBus) {
                      final isSelected = altBus.id == widget.bus.id;
                      final isDark =
                          Theme.of(context).brightness == Brightness.dark;
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text('${altBus.name} • ${altBus.departureTime ?? "Daily"}'),
                          selected: isSelected,
                          selectedColor: AppColors.googleMapsGreen,
                          backgroundColor:
                              isDark ? const Color(0xFF1E2228) : Colors.white,
                          checkmarkColor: Colors.white,
                          labelStyle: TextStyle(
                            color: isSelected
                                ? Colors.white
                                : (isDark ? Colors.white : Colors.black87),
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                          ),
                          onSelected: (selected) {
                            if (selected && widget.onSelectBus != null) {
                              widget.onSelectBus!(altBus);
                            }
                          },
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ],
          ),
        ),

        // FLOATING MAP CONTROLS (Zoom +, Zoom -, Fit Bounds)
        if (widget.showControls)
          Positioned(
            right: 12,
            bottom: 24,
            child: Column(
              children: [
                FloatingActionButton.small(
                  heroTag: 'zoom_in_route',
                  backgroundColor: Colors.white,
                  foregroundColor: Colors.black87,
                  onPressed: () {
                    final zoom = _mapController.camera.zoom + 1;
                    _mapController.move(_mapController.camera.center, zoom);
                  },
                  child: const Icon(Icons.add),
                ),
                const SizedBox(height: 8),
                FloatingActionButton.small(
                  heroTag: 'zoom_out_route',
                  backgroundColor: Colors.white,
                  foregroundColor: Colors.black87,
                  onPressed: () {
                    final zoom = _mapController.camera.zoom - 1;
                    _mapController.move(_mapController.camera.center, zoom);
                  },
                  child: const Icon(Icons.remove),
                ),
                const SizedBox(height: 8),
                FloatingActionButton.small(
                  heroTag: 'fit_bounds_route',
                  backgroundColor: AppColors.googleMapsGreen,
                  foregroundColor: Colors.white,
                  tooltip: 'Fit Complete Route',
                  onPressed: _fitRouteBounds,
                  child: const Icon(Icons.crop_free),
                ),
              ],
            ),
          ),

        // INTERACTIVE STOP POPUP CARD (Scheduled, ETA, Yesterday & View Past 7 Days)
        if (_selectedStop != null)
          Builder(
            builder: (context) {
              final summary = StopArrivalHistoryService.getStopSummary(
                widget.bus,
                _selectedStop!,
                trafficSummary: _trafficSummary,
              );
              final yRec = summary.yesterdayRecord;
              final yText = yRec.actualTime != null
                  ? '${TimeUtils.formatDisplay(yRec.actualTime)}${yRec.delayMinutes != null ? " (${yRec.delayMinutes! >= 0 ? "+${yRec.delayMinutes}" : yRec.delayMinutes}m)" : ""}'
                  : 'No live record yet';

              return Positioned(
                left: 16,
                right: 70,
                bottom: 16,
                child: Card(
                  elevation: 6,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  color: Colors.white,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: const BoxDecoration(
                                color: AppColors.googleMapsGreenLight,
                                shape: BoxShape.circle,
                              ),
                              child: Text(
                                '#${_selectedStop!.sequence}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.googleMapsGreenDark,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _selectedStop!.stopName ?? 'Bus Stand',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                      color: Colors.black87,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Scheduled: ${summary.scheduledDisplay}  •  Expected: ${summary.expectedActualDisplay}',
                                    style: TextStyle(
                                      color: Colors.grey.shade800,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'ETA: ${summary.etaText}  •  ${summary.trafficLabel}',
                                    style: const TextStyle(
                                      color: AppColors.googleMapsGreenDark,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.close, size: 18),
                              onPressed: () => setState(() {
                                _selectedStop = null;
                                _showPast7Days = false;
                              }),
                            ),
                          ],
                        ),
                        const Divider(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: Text(
                                'Yesterday: $yText',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: yRec.isLive ? FontWeight.bold : FontWeight.w500,
                                  color: yRec.isLive ? AppColors.googleMapsGreenDark : Colors.black87,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              onPressed: () => setState(() => _showPast7Days = !_showPast7Days),
                              icon: Icon(
                                _showPast7Days ? Icons.expand_less : Icons.history,
                                size: 14,
                              ),
                              label: Text(
                                _showPast7Days ? 'Hide 7 Days' : 'View Past 7 Days',
                                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ],
                        ),
                        if (_showPast7Days) ...[
                          const SizedBox(height: 6),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: summary.last7Days.map((rec) {
                                final tText = rec.actualTime != null
                                    ? TimeUtils.formatDisplay(rec.actualTime)
                                    : 'No record';
                                return Container(
                                  margin: const EdgeInsets.only(right: 6),
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: rec.isLive
                                        ? AppColors.googleMapsGreenLight
                                        : Colors.grey.shade100,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: rec.isLive
                                          ? AppColors.googleMapsGreen
                                          : Colors.grey.shade300,
                                    ),
                                  ),
                                  child: Text(
                                    '${rec.dayLabel}: $tText${rec.isLive ? " (LIVE)" : ""}',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: rec.isLive ? FontWeight.bold : FontWeight.w500,
                                      color: rec.isLive
                                          ? AppColors.googleMapsGreenDark
                                          : Colors.black87,
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              );
            },
          ),

        // INTERACTIVE TRAFFIC INCIDENT POPUP CARD
        if (_selectedIncident != null)
          Positioned(
            left: 16,
            right: 70,
            bottom: 16,
            child: Card(
              elevation: 6,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              color: Colors.white,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: _selectedIncident!.magnitudeOfDelay >= 3
                          ? AppColors.staleRed
                          : Colors.orange.shade700,
                      child: Icon(
                        _selectedIncident!.iconCategory == 9
                            ? Icons.construction
                            : Icons.warning_amber_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _selectedIncident!.description,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13.5,
                              color: Colors.black87,
                            ),
                          ),
                          if (_selectedIncident!.fromRoad != null ||
                              _selectedIncident!.toRoad != null)
                            Text(
                              '${_selectedIncident!.fromRoad ?? ""}${_selectedIncident!.toRoad != null ? " → ${_selectedIncident!.toRoad}" : ""}',
                              style: TextStyle(fontSize: 11.5, color: Colors.grey.shade700),
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () => setState(() => _selectedIncident = null),
                    ),
                  ],
                ),
              ),
            ),
          ),

        // VISIBLE ERROR HANDLING: Route geometry load failure
        if (_geometryError)
          Positioned(
            top: widget.alternativeBuses != null && widget.alternativeBuses!.length > 1 ? 120 : 80,
            left: 12,
            right: 12,
            child: Material(
              elevation: 4,
              borderRadius: BorderRadius.circular(10),
              color: Colors.amber.shade50,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.amber.shade400),
                ),
                child: Row(
                  children: [
                    Icon(Icons.info_outline, size: 16, color: Colors.amber.shade900),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Detailed road geometry offline. Displaying transit stops.',
                        style: TextStyle(fontSize: 11, color: Colors.amber.shade900, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

        // VISIBLE ERROR HANDLING: Map tile load failure / offline indicator
        if (_tileError && _selectedStop == null && _selectedIncident == null)
          Positioned(
            bottom: 30,
            left: 12,
            child: Material(
              elevation: 2,
              borderRadius: BorderRadius.circular(6),
              color: Colors.white,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: Colors.grey.shade400),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.cloud_off, size: 12, color: Colors.grey),
                    SizedBox(width: 4),
                    Text(
                      'OpenStreetMap tiles offline. Transit route active.',
                      style: TextStyle(fontSize: 9, color: Colors.black87),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );

    if (widget.height != null) {
      return SizedBox(height: widget.height, child: mapWidget);
    }
    return mapWidget;
  }
}
