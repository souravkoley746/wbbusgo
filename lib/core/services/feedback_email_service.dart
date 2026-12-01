import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../domain/entities/feedback_item.dart';

class FeedbackEmailResult {
  final bool sent;
  final String detail;

  const FeedbackEmailResult({required this.sent, required this.detail});
}

/// Dispatches passenger feedback as a real email to the support inbox
/// (`techveda68@gmail.com` by default) via FormSubmit's HTTPS JSON endpoint
/// (or a custom endpoint passed via `--dart-define=FEEDBACK_EMAIL_ENDPOINT`).
class FeedbackEmailService {
  static const String supportEmail = String.fromEnvironment(
    'SUPPORT_EMAIL',
    defaultValue: 'techveda68@gmail.com',
  );

  static const String _endpoint = String.fromEnvironment(
    'FEEDBACK_EMAIL_ENDPOINT',
    defaultValue: 'https://formsubmit.co/ajax/techveda68@gmail.com',
  );

  static String categoryLabel(FeedbackCategory category) {
    switch (category) {
      case FeedbackCategory.bugReport:
        return 'Bug Report';
      case FeedbackCategory.featureRequest:
        return 'Feature Request';
      case FeedbackCategory.generalFeedback:
        return 'General Feedback';
    }
  }

  static Future<FeedbackEmailResult> sendFeedbackEmail(
    FeedbackItem feedback, {
    http.Client? client,
  }) async {
    final httpClient = client ?? http.Client();
    final shouldClose = client == null;
    try {
      final cat = categoryLabel(feedback.category);
      final replyTo = (feedback.contactEmail ?? '').trim();
      final payload = <String, dynamic>{
        '_subject': '[WBBus Go $cat] ${feedback.title}',
        if (replyTo.isNotEmpty) '_replyto': replyTo,
        '_template': 'table',
        '_captcha': 'false',
        'category': cat,
        'title': feedback.title,
        'message': feedback.description,
        'contactEmail': replyTo.isNotEmpty ? replyTo : 'Not provided',
        'sessionId': feedback.sessionId,
        'submittedAt': feedback.createdAt.toIso8601String(),
      };

      final response = await httpClient
          .post(
            Uri.parse(_endpoint),
            headers: const {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode >= 200 && response.statusCode < 300) {
        try {
          final decoded = jsonDecode(response.body);
          if (decoded is Map<String, dynamic>) {
            final success = decoded['success'];
            if (success == true || success == 'true') {
              return const FeedbackEmailResult(
                sent: true,
                detail: 'Email dispatched to $supportEmail',
              );
            }
            return FeedbackEmailResult(
              sent: false,
              detail: decoded['message']?.toString() ??
                  'Email endpoint returned non-success',
            );
          }
        } catch (_) {}
        return const FeedbackEmailResult(
          sent: true,
          detail: 'Email dispatched to $supportEmail',
        );
      }

      return FeedbackEmailResult(
        sent: false,
        detail: 'HTTP ${response.statusCode}',
      );
    } catch (e) {
      return FeedbackEmailResult(sent: false, detail: e.toString());
    } finally {
      if (shouldClose) {
        httpClient.close();
      }
    }
  }
}
