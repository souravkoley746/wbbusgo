import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:west_bengal_smart_bus/core/services/feedback_email_service.dart';
import 'package:west_bengal_smart_bus/domain/entities/feedback_item.dart';

void main() {
  test('FeedbackEmailService dispatches real formatted email payload', () async {
    late Map<String, dynamic> capturedBody;
    final mockClient = MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.headers['Accept'], 'application/json');
      capturedBody = jsonDecode(request.body) as Map<String, dynamic>;
      return http.Response(
        jsonEncode({'success': 'true', 'message': 'Email sent'}),
        200,
      );
    });

    final item = FeedbackItem(
      sessionId: 'sess_123',
      category: FeedbackCategory.bugReport,
      title: 'Stop timing mismatch',
      description: 'Bus arrived 5 mins early at Esplanade.',
      contactEmail: 'passenger@example.com',
      createdAt: DateTime.utc(2026, 11, 27, 6, 0),
    );

    final result = await FeedbackEmailService.sendFeedbackEmail(
      item,
      client: mockClient,
    );

    expect(result.sent, isTrue);
    expect(capturedBody['_subject'], '[WBBus Go Bug Report] Stop timing mismatch');
    expect(capturedBody['_replyto'], 'passenger@example.com');
    expect(capturedBody['category'], 'Bug Report');
    expect(capturedBody['title'], 'Stop timing mismatch');
    expect(capturedBody['message'], 'Bus arrived 5 mins early at Esplanade.');
    expect(capturedBody['contactEmail'], 'passenger@example.com');
    expect(capturedBody['sessionId'], 'sess_123');
  });

  test('FeedbackEmailService reports failure when endpoint returns error', () async {
    final mockClient = MockClient((request) async {
      return http.Response('Service unavailable', 503);
    });

    final item = FeedbackItem(
      sessionId: 'sess_123',
      category: FeedbackCategory.generalFeedback,
      title: 'Great app',
      description: 'Very helpful for daily commute.',
      createdAt: DateTime.utc(2026, 11, 27, 6, 0),
    );

    final result = await FeedbackEmailService.sendFeedbackEmail(
      item,
      client: mockClient,
    );

    expect(result.sent, isFalse);
    expect(result.detail, contains('503'));
  });
}
