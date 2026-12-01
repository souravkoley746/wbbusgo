import 'package:flutter/material.dart';
import '../../core/services/stop_arrival_history_service.dart';
import '../../core/utils/time_utils.dart';
import '../../domain/entities/bus.dart';

class BusCard extends StatelessWidget {
  final Bus bus;
  final VoidCallback onTap;
  final VoidCallback? onDetailsTap;
  final String? fromQuery;
  final String? toQuery;

  const BusCard({
    super.key,
    required this.bus,
    required this.onTap,
    this.onDetailsTap,
    this.fromQuery,
    this.toQuery,
  });

  @override
  Widget build(BuildContext context) {
    final duration =
        TimeUtils.durationBetween(bus.departureTime, bus.arrivalTime);
    final seg = StopArrivalHistoryService.getSegmentTiming(
      bus,
      fromQuery: fromQuery,
      toQuery: toQuery,
    );

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      bus.alternateName != null
                          ? '${bus.name} · ${bus.alternateName}'
                          : bus.name,
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.bold),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade200,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Text(
                      '⚪ NO LIVE DATA',
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.black87),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                [bus.operator, bus.busType]
                    .where((s) => s != null && s.isNotEmpty)
                    .join(' · '),
                style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  _timeBlock(seg.fromName, seg.fromTime),
                  Expanded(
                    child: Column(
                      children: [
                        const Icon(Icons.directions_bus, size: 18),
                        if (duration != null)
                          Text(duration, style: const TextStyle(fontSize: 11)),
                        if (bus.routeStops.length > 2)
                          Text('${bus.routeStops.length} stops',
                              style: TextStyle(
                                  fontSize: 10, color: Colors.grey.shade500)),
                      ],
                    ),
                  ),
                  _timeBlock(seg.toName, seg.toTime, alignEnd: true),
                ],
              ),
              if (onDetailsTap != null) ...[
                const SizedBox(height: 6),
                const Divider(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      ),
                      icon: const Icon(Icons.arrow_forward, size: 14),
                      label: const Text('View Full Details', style: TextStyle(fontSize: 12)),
                      onPressed: onDetailsTap,
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _timeBlock(String place, String time, {bool alignEnd = false}) {
    return Column(
      crossAxisAlignment:
          alignEnd ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Text(time,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        Text(place,
            style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
            overflow: TextOverflow.ellipsis),
      ],
    );
  }
}
