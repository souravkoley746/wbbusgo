import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/constants/app_colors.dart';
import '../../core/services/google_traffic_service.dart';
import '../../core/services/stop_arrival_history_service.dart';
import '../../core/utils/time_utils.dart';
import '../../domain/entities/bus.dart';
import '../../domain/entities/live_location.dart';
import '../../domain/entities/ride_contribution.dart';
import '../../domain/repositories/bus_repository.dart';
import '../../domain/repositories/ride_tracking_repository.dart';
import '../../domain/usecases/resolve_live_location_usecase.dart';
import '../providers/ride_session_provider.dart';
import 'live_map_screen.dart';

class BusDetailsScreen extends StatelessWidget {
  final String busId;
  const BusDetailsScreen({super.key, required this.busId});

  @override
  Widget build(BuildContext context) {
    final repository = context.read<BusRepository>();

    return Scaffold(
      backgroundColor: AppColors.bgLight,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          tooltip: 'Back',
          onPressed: () => Navigator.of(context).canPop()
              ? Navigator.of(context).pop()
              : Navigator.of(context).pushReplacementNamed('/'),
        ),
        title: const Text('Bus Details'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
      ),
      body: FutureBuilder<Bus?>(
        future: repository.getById(busId),
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final bus = snapshot.data;
          if (bus == null) {
            return const Center(child: Text('Bus not found.'));
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _headerCard(bus),
              const SizedBox(height: 16),
              
              // TWO PROMINENT MAIN ACTIONS
              const Text('Actions', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: const Icon(Icons.my_location),
                      label: const Text('I AM ON THIS BUS', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                      onPressed: () => _startRiderTracking(context, bus),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.primary,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        side: const BorderSide(color: AppColors.primary, width: 2),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: const Icon(Icons.map),
                      label: const Text('WHERE IS THIS BUS NOW?', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => LiveMapScreen(bus: bus)),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              FutureBuilder<RouteTrafficSummary>(
                future: GoogleTrafficService.fetchRouteTraffic(bus),
                builder: (context, trafficSnap) {
                  final traffic = trafficSnap.data;
                  final trackingRepo = context.read<RideTrackingRepository>();
                  return StreamBuilder<List<RideContribution>>(
                    stream: trackingRepo.watchContributions(bus.id),
                    builder: (context, contribSnap) {
                      final liveLoc = contribSnap.hasData
                          ? ResolveLiveLocationUseCase()(
                              bus.id,
                              contribSnap.data!,
                            )
                          : null;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (liveLoc != null && !liveLoc.isStale) ...[
                            Container(
                              width: double.infinity,
                              margin: const EdgeInsets.only(bottom: 12),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 10),
                              decoration: BoxDecoration(
                                color: AppColors.googleMapsGreenLight,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                    color: AppColors.googleMapsGreen),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.sensors,
                                      color: AppColors.googleMapsGreenDark,
                                      size: 20),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'LIVE RIDER ACTIVE • ${liveLoc.contributorCount} rider(s)${liveLoc.speedKmh != null ? " • ${liveLoc.speedKmh!.round()} km/h" : ""} — ETAs updated live',
                                      style: const TextStyle(
                                        color: AppColors.googleMapsGreenDark,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          // LAST 7 DAYS OBSERVATIONS
                          const Text('Last 7 Days Arrival Record (1 Week)',
                              style: TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 6),
                          _last7DaysCard(bus, traffic, liveLoc),
                          const SizedBox(height: 20),

                          // ROUTE PROGRESS VISUALIZATION
                          const Text('Route Progress Flow',
                              style: TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 6),
                          _routeProgressWidget(bus),
                          const SizedBox(height: 20),

                          Text('Full Route (${bus.routeStops.length} stops)',
                              style: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 8),
                          _stopsTable(bus, traffic, liveLoc),
                        ],
                      );
                    },
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }

  void _startRiderTracking(BuildContext context, Bus bus) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Share Live Bus Location'),
        content: const Text(
          'Your location helps show nearby buses, nearby stops and your position on the map.\n\n'
          'Background tracking will run only while "I Am On This Bus" is active and can be ended anytime.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              final rideProvider = context.read<RideSessionProvider>();
              Navigator.pop(ctx);
              rideProvider.startRide(bus.id, bus: bus);
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => LiveMapScreen(bus: bus)),
              );
            },
            child: const Text('Start Sharing'),
          ),
        ],
      ),
    );
  }

  Widget _last7DaysCard(
      Bus bus, RouteTrafficSummary? traffic, LiveLocation? liveLoc) {
    if (bus.routeStops.isEmpty) {
      return const SizedBox.shrink();
    }
    final targetStop = bus.routeStops.last;
    final summary = StopArrivalHistoryService.getStopSummary(
      bus,
      targetStop,
      liveLocation: liveLoc,
      trafficSummary: traffic,
    );
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Destination (${targetStop.stopName ?? bus.destination}) • Scheduled: ${summary.scheduledDisplay} • Expected: ${summary.expectedActualDisplay}',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            const Divider(height: 14),
            ...summary.last7Days.map((rec) {
              final actualDisplay = rec.actualTime != null
                  ? TimeUtils.formatDisplay(rec.actualTime)
                  : 'No live record';
              final delayTxt = rec.delayMinutes == null
                  ? ''
                  : (rec.delayMinutes! > 0
                      ? ' (+${rec.delayMinutes}m)'
                      : (rec.delayMinutes! < 0
                          ? ' (${rec.delayMinutes}m)'
                          : ' (On time)'));
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${rec.dayLabel} (${rec.dateKey})',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (rec.isLive)
                          Container(
                            margin: const EdgeInsets.only(right: 6),
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.googleMapsGreenLight,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              'LIVE',
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                                color: AppColors.googleMapsGreenDark,
                              ),
                            ),
                          ),
                        Text(
                          '$actualDisplay$delayTxt',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: rec.isLive ? FontWeight.bold : FontWeight.w500,
                            color: rec.isLive ? AppColors.googleMapsGreenDark : Colors.grey.shade700,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _headerCard(Bus bus) {
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(bus.name,
                      style: const TextStyle(
                          fontSize: 22, fontWeight: FontWeight.bold)),
                ),
                if (bus.alternateName != null)
                  Chip(
                    label: Text(bus.alternateName!,
                        style: const TextStyle(fontSize: 11)),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(bus.operator, style: TextStyle(color: Colors.grey.shade700)),
            if (bus.agency != null)
              Text(bus.agency!,
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
            const Divider(height: 24),
            if (bus.registrationNumber != null)
              _row('Reg No', bus.registrationNumber!),
            if (bus.busType != null) _row('Bus Type', bus.busType!),
            if (bus.contactNumber != null)
              _row('Contact', bus.contactNumber!),
            if (bus.alternateNumber != null)
              _row('Alt. Contact', bus.alternateNumber!),
            const Divider(height: 24),
            _row('Source', bus.source),
            _row('Destination', bus.destination),
            _row('Departure', TimeUtils.formatDisplay(bus.departureTime)),
            _row('Arrival', TimeUtils.formatDisplay(bus.arrivalTime)),
          ],
        ),
      ),
    );
  }

  Widget _stopsTable(
      Bus bus, RouteTrafficSummary? traffic, LiveLocation? liveLoc) {
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Column(
        children: bus.routeStops.map((stop) {
          final name = stop.stopName ?? '(unreadable in source scan)';
          final summary = StopArrivalHistoryService.getStopSummary(
            bus,
            stop,
            liveLocation: liveLoc,
            trafficSummary: traffic,
          );
          final yesterdayRec = summary.yesterdayRecord;
          final prevText = yesterdayRec.actualTime != null
              ? 'Yesterday: ${TimeUtils.formatDisplay(yesterdayRec.actualTime)}'
              : 'Yesterday: No live record';
          return ListTile(
            dense: true,
            leading: CircleAvatar(
              radius: 12,
              backgroundColor:
                  stop.stopName == null ? Colors.orange.shade200 : AppColors.googleMapsGreenLight,
              child: Text('${stop.sequence}',
                  style: const TextStyle(fontSize: 10, color: AppColors.googleMapsGreenDark, fontWeight: FontWeight.bold)),
            ),
            title: Text(name,
                style: stop.stopName == null
                    ? const TextStyle(fontStyle: FontStyle.italic)
                    : const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(
              'ETA: ${summary.etaText}  •  $prevText',
              style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
            ),
            trailing: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  summary.scheduledDisplay,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                ),
                Text(
                  summary.trafficLabel,
                  style: TextStyle(fontSize: 10, color: Colors.grey.shade600),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _routeProgressWidget(Bus bus) {
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              children: [
                const Icon(Icons.circle, color: Colors.green, size: 14),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'SOURCE: ${bus.source}',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            Container(
              margin: const EdgeInsets.only(left: 6, top: 4, bottom: 4),
              height: 24,
              decoration: const BoxDecoration(
                border: Border(left: BorderSide(color: AppColors.primary, width: 2.5)),
              ),
              child: Padding(
                padding: const EdgeInsets.only(left: 12),
                child: Row(
                  children: [
                    const Icon(Icons.directions_bus, size: 16, color: AppColors.primary),
                    const SizedBox(width: 6),
                    Text(
                      '${bus.routeStops.length} verified stops along route',
                      style: const TextStyle(fontSize: 12, color: Colors.grey, fontWeight: FontWeight.w500),
                    ),
                  ],
                ),
              ),
            ),
            Row(
              children: [
                const Icon(Icons.location_on, color: Colors.red, size: 14),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'DESTINATION: ${bus.destination}',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(color: Colors.grey.shade600)),
          Flexible(
            child: Text(value,
                textAlign: TextAlign.end,
                style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }
}
