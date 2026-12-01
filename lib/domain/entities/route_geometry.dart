import 'package:flutter/material.dart';

enum CongestionLevel {
  freeFlowing,
  moderate,
  heavyCongestion,
  unknown,
}

class RouteGeometryPoint {
  final double latitude;
  final double longitude;

  const RouteGeometryPoint({
    required this.latitude,
    required this.longitude,
  });
}

class RouteSegmentTraffic {
  final double startLatitude;
  final double startLongitude;
  final double endLatitude;
  final double endLongitude;
  final double distanceMeters;
  final double? trafficSpeedKmh;
  final double? normalSpeedKmh;
  final CongestionLevel congestionLevel;

  const RouteSegmentTraffic({
    required this.startLatitude,
    required this.startLongitude,
    required this.endLatitude,
    required this.endLongitude,
    required this.distanceMeters,
    this.trafficSpeedKmh,
    this.normalSpeedKmh,
    required this.congestionLevel,
  });

  Color get color {
    switch (congestionLevel) {
      case CongestionLevel.freeFlowing:
        return const Color(0xFF4CAF50); // Green
      case CongestionLevel.moderate:
        return const Color(0xFFFF9800); // Orange/Yellow
      case CongestionLevel.heavyCongestion:
        return const Color(0xFFF44336); // Red
      case CongestionLevel.unknown:
        return const Color(0xFF2196F3); // Default Blue
    }
  }

  static CongestionLevel calculateCongestion(double? trafficSpeed, double? normalSpeed) {
    if (trafficSpeed == null || normalSpeed == null || normalSpeed <= 0) {
      return CongestionLevel.unknown;
    }
    final ratio = trafficSpeed / normalSpeed;
    if (ratio >= 0.75) return CongestionLevel.freeFlowing;
    if (ratio >= 0.45) return CongestionLevel.moderate;
    return CongestionLevel.heavyCongestion;
  }
}
