import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:west_bengal_smart_bus/domain/entities/admin_user.dart';
import 'package:west_bengal_smart_bus/domain/entities/bus.dart';
import 'package:west_bengal_smart_bus/domain/entities/feedback_item.dart';
import 'package:west_bengal_smart_bus/domain/entities/ride_contribution.dart';
import 'package:west_bengal_smart_bus/domain/repositories/admin_repository.dart';
import 'package:west_bengal_smart_bus/domain/repositories/bus_repository.dart';
import 'package:west_bengal_smart_bus/domain/repositories/feedback_repository.dart';
import 'package:west_bengal_smart_bus/domain/repositories/ride_tracking_repository.dart';
import 'package:west_bengal_smart_bus/main.dart';

class MockBusRepository implements BusRepository {
  @override
  Future<List<Bus>> getAllBuses() async => [];
  @override
  Future<Bus?> getById(String id) async => null;
  @override
  Future<List<Bus>> search({String? from, String? to}) async => [];
  @override
  Future<List<Bus>> searchByQuery(String query) async => [];
}

class MockRideTrackingRepository implements RideTrackingRepository {
  @override
  Stream<List<RideContribution>> watchContributions(String busId) => const Stream.empty();
  @override
  Future<void> pushContribution({
    required String busId,
    required String sessionId,
    required double latitude,
    required double longitude,
    required double accuracyMeters,
    double? speedKmh,
    double? headingDegrees,
  }) async {}
  @override
  Future<void> endRide({required String busId, required String sessionId}) async {}
}

class MockFeedbackRepository implements FeedbackRepository {
  @override
  Future<void> submitFeedback(FeedbackItem feedback) async {}
  @override
  Future<List<FeedbackItem>> getAllFeedback() async => [];
}

class MockAdminRepository implements AdminRepository {
  @override
  Future<AdminUser?> verifyAdminStatus(String uid) async => const AdminUser(uid: 'admin', email: 'admin@wbbusgo.com', role: 'admin', isActive: true);
  @override
  Future<Map<String, dynamic>> getSystemAnalytics() async => {};
  @override
  Future<void> toggleRouteActiveStatus(String routeId, bool isActive) async {}
}

void main() {
  testWidgets('WestBengalSmartBusApp loads successfully', (WidgetTester tester) async {
    final busRepo = MockBusRepository();
    final trackingRepo = MockRideTrackingRepository();
    final feedbackRepo = MockFeedbackRepository();
    final adminRepo = MockAdminRepository();

    await tester.pumpWidget(
      WestBengalSmartBusApp(
        busRepository: busRepo,
        rideTrackingRepository: trackingRepo,
        feedbackRepository: feedbackRepo,
        adminRepository: adminRepo,
        sessionId: 'test_session',
      ),
    );

    expect(find.byType(MaterialApp), findsOneWidget);
  });
}

