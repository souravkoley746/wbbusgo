import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import '../../core/constants/app_colors.dart';
import '../../core/services/google_traffic_service.dart';
import '../../core/services/stop_arrival_history_service.dart';
import '../../core/utils/time_utils.dart';
import '../../domain/entities/bus.dart';
import '../../domain/entities/route_geometry.dart';
import '../../domain/entities/route_stop.dart';
import '../../domain/repositories/ride_tracking_repository.dart';
import '../providers/live_location_provider.dart';
import '../providers/ride_session_provider.dart';

class LiveMapScreen extends StatelessWidget {
  final Bus bus;
  const LiveMapScreen({super.key, required this.bus});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (context) => LiveLocationProvider(
        context.read<RideTrackingRepository>(),
        bus,
      )
        ..watchBus(bus.id)
        ..startViewerLocation(),
      child: _LiveMapBody(bus: bus),
    );
  }
}

class _LiveMapBody extends StatefulWidget {
  final Bus bus;
  const _LiveMapBody({required this.bus});

  @override
  State<_LiveMapBody> createState() => _LiveMapBodyState();
}

class _LiveMapBodyState extends State<_LiveMapBody> {
  final MapController _mapController = MapController();
  RouteStop? _selectedStop;
  bool _showPast7Days = false;
  RouteTrafficSummary? _trafficSummary;
  bool _isRefreshingTraffic = false;
  bool _centeredOnLiveBus = false;
  Timer? _agoTicker;

  @override
  void initState() {
    super.initState();
    _refreshTraffic();
    _agoTicker = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!mounted) return;
      final updatedAt = _trafficSummary?.updatedAt;
      if (updatedAt != null &&
          !_isRefreshingTraffic &&
          DateTime.now().difference(updatedAt) >= const Duration(minutes: 3)) {
        _refreshTraffic(forceRefresh: true);
      } else if (updatedAt != null) {
        setState(() {});
      }
    });
    StopArrivalHistoryService.syncBusHistoryFromFirestore(widget.bus).then((_) {
      if (mounted) setState(() {});
    });
  }

  void _refreshTraffic({bool forceRefresh = false}) {
    _isRefreshingTraffic = true;
    GoogleTrafficService.fetchRouteTraffic(
      widget.bus,
      forceRefresh: forceRefresh,
    ).then((summary) {
      if (mounted) {
        setState(() {
          _trafficSummary = summary;
          _isRefreshingTraffic = false;
        });
      }
    }).catchError((_) {
      _isRefreshingTraffic = false;
    });
  }

  @override
  void dispose() {
    _agoTicker?.cancel();
    super.dispose();
  }

  void _selectStop(RouteStop stop) {
    setState(() {
      _selectedStop = stop;
      _showPast7Days = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bus = widget.bus;
    final liveProvider = context.watch<LiveLocationProvider>();
    final rideProvider = context.watch<RideSessionProvider>();

    final firstCoordStop =
        bus.routeStops.where((s) => s.hasCoordinates).isEmpty
            ? null
            : bus.routeStops.where((s) => s.hasCoordinates).first;
    final lastCoordStop =
        bus.routeStops.where((s) => s.hasCoordinates).isEmpty
            ? null
            : bus.routeStops.where((s) => s.hasCoordinates).last;
    final sourceLatLng = firstCoordStop != null
        ? LatLng(firstCoordStop.latitude!, firstCoordStop.longitude!)
        : null;
    final destLatLng = lastCoordStop != null
        ? LatLng(lastCoordStop.latitude!, lastCoordStop.longitude!)
        : null;

    final busLatLng = liveProvider.resolvedLocation != null
        ? LatLng(liveProvider.resolvedLocation!.latitude,
            liveProvider.resolvedLocation!.longitude)
        : null;
    final viewerLatLng = liveProvider.viewerPosition != null
        ? LatLng(liveProvider.viewerPosition!.latitude,
            liveProvider.viewerPosition!.longitude)
        : null;

    final roadPoints = bus.hasVerifiedRoadGeometry
        ? (bus.roadGeometry as List)
            .map((p) => LatLng(p['latitude'] as double, p['longitude'] as double))
            .toList()
        : <LatLng>[];

    final LatLngBounds? routeBounds = roadPoints.isNotEmpty
        ? LatLngBounds.fromPoints(roadPoints)
        : (sourceLatLng != null && destLatLng != null)
            ? LatLngBounds.fromPoints([sourceLatLng, destLatLng])
            : null;

    final center = busLatLng ??
        viewerLatLng ??
        (routeBounds != null ? routeBounds.center : sourceLatLng) ??
        const LatLng(22.9, 87.5);

    final isRidingThisBus =
        rideProvider.isActive && rideProvider.activeBusId == bus.id;
    final isRidingAnotherBus =
        rideProvider.isActive && rideProvider.activeBusId != bus.id;

    final effectiveBusLatLng = busLatLng ??
        (isRidingThisBus && rideProvider.lastPushedPosition != null
            ? LatLng(rideProvider.lastPushedPosition!.latitude,
                rideProvider.lastPushedPosition!.longitude)
            : (isRidingThisBus ? viewerLatLng : null));

    if (effectiveBusLatLng != null && !_centeredOnLiveBus) {
      _centeredOnLiveBus = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        try {
          _mapController.move(effectiveBusLatLng, 14);
        } catch (_) {}
      });
    } else if (effectiveBusLatLng == null) {
      _centeredOnLiveBus = false;
    }

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          tooltip: 'Back',
          onPressed: () => Navigator.of(context).canPop()
              ? Navigator.of(context).pop()
              : Navigator.of(context).pushReplacementNamed('/'),
        ),
        title: Text('${bus.name} — Live Map'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: isRidingThisBus ? AppColors.staleRed : AppColors.liveGreen,
        icon: Icon(isRidingThisBus
            ? Icons.stop_circle_outlined
            : Icons.directions_bus_filled_outlined),
        label: Text(isRidingThisBus ? 'End Ride' : "I'm On This Bus"),
        onPressed: rideProvider.status == RideSessionStatus.requestingPermission
            ? null
            : () async {
                if (isRidingThisBus) {
                  await rideProvider.endRide();
                } else {
                  if (isRidingAnotherBus) {
                    final confirmed = await _confirmSwitchRide(context);
                    if (confirmed != true) return;
                  }
                  await rideProvider.startRide(bus.id, bus: bus);
                }
              },
      ),
      body: Stack(
        children: [
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: center,
              initialZoom: 8,
              initialCameraFit: routeBounds != null
                  ? CameraFit.bounds(
                      bounds: routeBounds,
                      padding: const EdgeInsets.only(
                        top: 70,
                        bottom: 120,
                        left: 30,
                        right: 30,
                      ),
                    )
                  : null,
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://{s}.tile.openstreetmap.fr/hot/{z}/{x}/{y}.png',
                subdomains: const ['a', 'b'],
                userAgentPackageName: 'com.wbsmartbus.app',
                maxZoom: 19,
              ),
              MarkerLayer(
                markers: [
                  // Intermediate stops with coordinates
                  ...bus.routeStops
                      .where((s) =>
                          s.hasCoordinates &&
                          s != firstCoordStop &&
                          s != lastCoordStop)
                      .map((s) => Marker(
                            point: LatLng(s.latitude!, s.longitude!),
                            width: 34,
                            height: 34,
                            child: Tooltip(
                              message:
                                  '${s.stopName ?? "Stop"}${s.upTime != null ? " • Up: ${s.upTime}" : ""}',
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => _selectStop(s),
                                child: Center(
                                  child: Container(
                                    width: 28,
                                    height: 28,
                                    decoration: BoxDecoration(
                                      color: _selectedStop == s
                                          ? AppColors.googleMapsGreenLight
                                          : Colors.white,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                          color: AppColors.googleMapsGreen,
                                          width: _selectedStop == s ? 2.5 : 2),
                                      boxShadow: const [
                                        BoxShadow(
                                            color: Colors.black26, blurRadius: 3),
                                      ],
                                    ),
                                    child: Center(
                                      child: Text(
                                        '${s.sequence}',
                                        style: const TextStyle(
                                          fontSize: 9,
                                          fontWeight: FontWeight.bold,
                                          color: AppColors.googleMapsGreenDark,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          )),
                  if (sourceLatLng != null && firstCoordStop != null)
                    Marker(
                      point: sourceLatLng,
                      width: 44,
                      height: 44,
                      child: Tooltip(
                        message: 'Source: ${bus.source}',
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _selectStop(firstCoordStop),
                          child: const Icon(Icons.trip_origin,
                              color: Colors.green, size: 28),
                        ),
                      ),
                    ),
                  if (destLatLng != null && lastCoordStop != null)
                    Marker(
                      point: destLatLng,
                      width: 44,
                      height: 44,
                      child: Tooltip(
                        message: 'Destination: ${bus.destination}',
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _selectStop(lastCoordStop),
                          child: const Icon(Icons.location_on,
                            color: Colors.red, size: 32),
                        ),
                      ),
                    ),
                  if (viewerLatLng != null && !isRidingThisBus)
                    Marker(
                      point: viewerLatLng,
                      width: 44,
                      height: 44,
                      child: const Icon(Icons.person_pin_circle,
                          color: Colors.blue, size: 36),
                    ),
                  if (effectiveBusLatLng != null)
                    Marker(
                      point: effectiveBusLatLng,
                      width: 92,
                      height: 62,
                      alignment: Alignment.topCenter,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: liveProvider.resolvedLocation?.isStale ==
                                      true
                                  ? AppColors.staleRed
                                  : AppColors.googleMapsGreenDark,
                              borderRadius: BorderRadius.circular(8),
                              boxShadow: const [
                                BoxShadow(
                                    color: Colors.black38,
                                    blurRadius: 4,
                                    offset: Offset(0, 2)),
                              ],
                            ),
                            child: const Text(
                              'LIVE BUS',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: liveProvider.resolvedLocation?.isStale ==
                                      true
                                  ? AppColors.staleRed
                                  : AppColors.googleMapsGreen,
                              shape: BoxShape.circle,
                              border:
                                  Border.all(color: Colors.white, width: 2.5),
                              boxShadow: const [
                                BoxShadow(
                                    color: Colors.black38,
                                    blurRadius: 6,
                                    offset: Offset(0, 2)),
                              ],
                            ),
                            child: const Icon(
                              Icons.directions_bus,
                              color: Colors.white,
                              size: 20,
                            ),
                          ),
                        ],
                      ),
                    ),
                  // Live Traffic Incident Markers (Roadworks, Closures, Jams)
                  if (_trafficSummary != null)
                    for (final inc in _trafficSummary!.incidents)
                      Marker(
                        point: LatLng(inc.latitude, inc.longitude),
                        width: 30,
                        height: 30,
                        child: GestureDetector(
                          onTap: () {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  '${inc.description}${inc.fromRoad != null ? " • ${inc.fromRoad}" : ""}${inc.toRoad != null ? " → ${inc.toRoad}" : ""}',
                                ),
                                duration: const Duration(seconds: 4),
                              ),
                            );
                          },
                          child: Tooltip(
                            message:
                                '${inc.description}${inc.fromRoad != null ? " (${inc.fromRoad})" : ""}',
                            child: Container(
                              decoration: BoxDecoration(
                                color: inc.magnitudeOfDelay >= 3
                                    ? AppColors.staleRed
                                    : Colors.orange.shade700,
                                shape: BoxShape.circle,
                                border:
                                    Border.all(color: Colors.white, width: 2),
                                boxShadow: const [
                                  BoxShadow(
                                      color: Colors.black26, blurRadius: 4),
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
          Positioned(
            top: 12,
            left: 12,
            right: 12,
            child: Column(
              children: [
                if (isRidingThisBus)
                  Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(
                      color: AppColors.googleMapsGreenDark,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4)],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.sensors, size: 14, color: Colors.white),
                        const SizedBox(width: 6),
                        Flexible(
                          child: FutureBuilder<String?>(
                            future: rideProvider.lastPushedPosition != null
                                ? GoogleTrafficService.reverseGeocodePlace(
                                    rideProvider.lastPushedPosition!.latitude,
                                    rideProvider.lastPushedPosition!.longitude,
                                  )
                                : null,
                            builder: (context, snap) {
                              if (rideProvider.lastPushedPosition == null) {
                                return const Text(
                                  'Sharing Live Location — acquiring GPS fix...',
                                  style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                                );
                              }
                              final p = rideProvider.lastPushedPosition!;
                              final place = snap.data;
                              final placePrefix = (place != null && place.isNotEmpty) ? '$place ' : '';
                              return Text(
                                'Sharing Live: $placePrefix(${p.latitude.toStringAsFixed(4)}, ${p.longitude.toStringAsFixed(4)})${rideProvider.lastRecordedStopName != null ? " • Recorded: ${rideProvider.lastRecordedStopName}" : ""}',
                                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                if (rideProvider.errorMessage != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(
                      color: AppColors.staleRed,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      rideProvider.errorMessage!,
                      style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                Builder(
                  builder: (context) {
                    final traffic = _trafficSummary;
                    final ago = traffic?.updatedAgoText ?? '';
                    final baseText = traffic?.statusText ?? 'Checking traffic status...';
                    final text = ago.isNotEmpty ? '$baseText • $ago' : baseText;
                    final iconColor = switch (traffic?.overallLevel) {
                      CongestionLevel.freeFlowing => AppColors.liveGreen,
                      CongestionLevel.moderate => Colors.orange,
                      CongestionLevel.heavyCongestion => AppColors.staleRed,
                      _ => Colors.orange,
                    };
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.78),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.traffic, size: 14, color: iconColor),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              text,
                              style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
                const SizedBox(height: 6),
                Builder(
                  builder: (context) {
                    final journey = StopArrivalHistoryService.getJourneyStatus(
                      bus,
                      liveLocation: liveProvider.resolvedLocation,
                      trafficSummary: _trafficSummary,
                    );
                    if (journey == null) return const SizedBox.shrink();
                    return Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 5),
                      decoration: BoxDecoration(
                        color: journey.reachedDestination
                            ? AppColors.googleMapsGreenDark.withValues(alpha: 0.92)
                            : Colors.black.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: journey.reachedDestination
                              ? Colors.white70
                              : AppColors.googleMapsGreen.withValues(alpha: 0.7),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            journey.reachedDestination
                                ? Icons.flag_rounded
                                : Icons.check_circle_outline_rounded,
                            size: 13,
                            color: AppColors.liveGreen,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              journey.label,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: _selectedStop != null
                ? _buildStopDetailsCard(bus, liveProvider)
                : Card(
                    elevation: 4,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: _statusContent(liveProvider, rideProvider, bus.id),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildStopDetailsCard(Bus bus, LiveLocationProvider liveProvider) {
    final stop = _selectedStop!;
    final summary = StopArrivalHistoryService.getStopSummary(
      bus,
      stop,
      liveLocation: liveProvider.resolvedLocation,
      trafficSummary: _trafficSummary,
    );
    final yRec = summary.yesterdayRecord;
    final yText = yRec.actualTime != null
        ? '${TimeUtils.formatDisplay(yRec.actualTime)}${yRec.delayMinutes != null ? " (${yRec.delayMinutes! >= 0 ? "+${yRec.delayMinutes}" : yRec.delayMinutes}m)" : ""}'
        : 'No live record yet';

    return Card(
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
                    '#${stop.sequence}',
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
                        stop.stopName ?? 'Bus Stand',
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
                  icon: const Icon(Icons.close, size: 18, color: Colors.black54),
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
                      color: yRec.isLive
                          ? AppColors.googleMapsGreenDark
                          : Colors.black87,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () =>
                      setState(() => _showPast7Days = !_showPast7Days),
                  icon: Icon(
                    _showPast7Days ? Icons.expand_less : Icons.history,
                    size: 14,
                  ),
                  label: Text(
                    _showPast7Days ? 'Hide 7 Days' : 'View Past 7 Days',
                    style: const TextStyle(
                        fontSize: 11, fontWeight: FontWeight.bold),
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
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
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
                          fontWeight:
                              rec.isLive ? FontWeight.bold : FontWeight.w500,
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
    );
  }

  Future<bool?> _confirmSwitchRide(BuildContext context) {
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Switch ride?'),
        content: const Text(
          "You're currently sharing location for another bus. Starting a "
          'new ride will end that one first.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Switch')),
        ],
      ),
    );
  }

  Widget _statusContent(
    LiveLocationProvider liveProvider,
    RideSessionProvider rideProvider,
    String busId,
  ) {
    final children = <Widget>[];

    if (liveProvider.resolvedLocation == null &&
        rideProvider.isActive &&
        rideProvider.activeBusId == busId &&
        rideProvider.lastPushedPosition != null) {
      final pos = rideProvider.lastPushedPosition!;
      children.addAll([
        Row(
          children: [
            const Text('🟢 LIVE NOW', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppColors.googleMapsGreenDark)),
            const Spacer(),
            Text('1 rider sharing (You)',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
          ],
        ),
        const SizedBox(height: 4),
        FutureBuilder<String?>(
          future: GoogleTrafficService.reverseGeocodePlace(
            pos.latitude,
            pos.longitude,
          ),
          builder: (context, snap) {
            final place = snap.data;
            final placePrefix = (place != null && place.isNotEmpty) ? '$place ' : '';
            return Text(
              'Location: $placePrefix(${pos.latitude.toStringAsFixed(4)}, ${pos.longitude.toStringAsFixed(4)}) • Accuracy: ~${pos.accuracy.toStringAsFixed(0)} m',
              style: const TextStyle(fontSize: 12),
            );
          },
        ),
      ]);
    } else if (liveProvider.resolvedLocation == null) {
      children.add(const Row(
        children: [
          Icon(Icons.info_outline, color: Colors.grey),
          SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('⚪ NO LIVE DATA', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.grey)),
                SizedBox(height: 2),
                Text('No passengers are currently sharing location for this bus. Tap "I\'m On This Bus" to share.'),
              ],
            ),
          ),
        ],
      ));
    } else {
      final loc = liveProvider.resolvedLocation!;
      children.addAll([
        Row(
          children: [
            Text(loc.statusBadgeText, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
            const Spacer(),
            Text('${loc.contributorCount} rider(s) sharing',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
          ],
        ),
        const SizedBox(height: 4),
        FutureBuilder<String?>(
          future: GoogleTrafficService.reverseGeocodePlace(
            loc.latitude,
            loc.longitude,
          ),
          builder: (context, snap) {
            final place = snap.data;
            final placeText = (place != null && place.isNotEmpty)
                ? '$place (${loc.latitude.toStringAsFixed(4)}, ${loc.longitude.toStringAsFixed(4)})'
                : '${loc.latitude.toStringAsFixed(4)}, ${loc.longitude.toStringAsFixed(4)}';
            return Text(
              'Location: $placeText • Accuracy: ~${loc.accuracyMeters.toStringAsFixed(0)} m (Confidence ${(loc.confidenceScore * 100).round()}%)',
              style: const TextStyle(fontSize: 12),
            );
          },
        ),
        if (loc.speedKmh != null)
          Text('Speed: ${loc.speedKmh!.toStringAsFixed(0)} km/h',
              style: const TextStyle(fontSize: 12)),
      ]);

      if (liveProvider.tripProgress.hasSufficientData) {
        final progress = liveProvider.tripProgress;
        children.add(const SizedBox(height: 6));
        if (progress.tripCompleted) {
          children.add(const Text('Trip completed — arrived at destination.',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)));
        } else {
          if (progress.currentStopName != null) {
            children.add(Text('Near: ${progress.currentStopName}',
                style: const TextStyle(fontSize: 12)));
          }
          if (progress.nextStopName != null) {
            children.add(Text('Next stop: ${progress.nextStopName}',
                style: const TextStyle(fontSize: 12)));
          }
          if (progress.remainingStopsCount != null) {
            children.add(Text('${progress.remainingStopsCount} stops remaining',
                style: const TextStyle(fontSize: 12)));
          }
          if (progress.remainingDistanceKm != null) {
            children.add(Text(
                'Remaining Road Distance: ${progress.remainingDistanceKm!.toStringAsFixed(1)} km',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)));
          }
          if (progress.etaMinutes != null) {
            children.add(Text('ETA: ~${progress.etaMinutes} min',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)));
          }
          if (progress.delayMinutes != null) {
            final d = progress.delayMinutes!;
            final label = d > 0
                ? 'Running ~$d min late'
                : (d < 0 ? 'Running ~${-d} min early' : 'On schedule');
            children.add(Text(label,
                style: TextStyle(
                    fontSize: 12,
                    color: d > 5 ? AppColors.staleRed : Colors.grey.shade700)));
          }
        }
      }
    }

    if (rideProvider.isActive && rideProvider.activeBusId == busId) {
      children.add(const Divider(height: 16));
      children.add(const Row(
        children: [
          Icon(Icons.wifi_tethering, color: AppColors.liveGreen, size: 18),
          SizedBox(width: 6),
          Text('You are sharing your location for this bus',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        ],
      ));
    }

    if (rideProvider.errorMessage != null) {
      children.add(Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(rideProvider.errorMessage!,
            style: const TextStyle(color: Colors.red, fontSize: 12)),
      ));
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: children);
  }
}
