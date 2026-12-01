import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../core/services/email_verification_service.dart';
import '../../core/services/feedback_email_service.dart';
import '../../domain/entities/feedback_item.dart';
import '../../domain/repositories/feedback_repository.dart';

class FeedbackRepositoryImpl implements FeedbackRepository {
  final FirebaseFirestore firestore;

  const FeedbackRepositoryImpl({required this.firestore});

  @override
  Future<void> submitFeedback(FeedbackItem feedback) async {
    final email = feedback.contactEmail?.trim() ?? '';
    final domainCheck =
        await EmailVerificationService.validateAuthenticEmail(email);
    if (!domainCheck.isValid) {
      throw StateError(
        domainCheck.errorMessage ?? 'An authentic email address is required.',
      );
    }

    final currentUser = FirebaseAuth.instance.currentUser;
    final isVerified = currentUser != null &&
        currentUser.emailVerified &&
        currentUser.email?.toLowerCase() == email.toLowerCase();
    if (!isVerified) {
      throw StateError(
        'Please verify your email ownership before submitting feedback.',
      );
    }

    final emailResult = await FeedbackEmailService.sendFeedbackEmail(feedback);
    final enriched = FeedbackItem(
      id: feedback.id,
      sessionId: feedback.sessionId,
      category: feedback.category,
      title: feedback.title,
      description: feedback.description,
      contactEmail: feedback.contactEmail,
      createdAt: feedback.createdAt,
      emailDispatched: emailResult.sent,
      targetEmail: FeedbackEmailService.supportEmail,
    );
    await firestore.collection('passenger_feedback').add(enriched.toJson());
    if (!emailResult.sent) {
      throw StateError(
        'Saved to database, but email was not sent: ${emailResult.detail}',
      );
    }
  }

  @override
  Future<List<FeedbackItem>> getAllFeedback() async {
    try {
      final snap = await firestore
          .collection('passenger_feedback')
          .orderBy('createdAt', descending: true)
          .limit(100)
          .get();

      return snap.docs
          .map((doc) => FeedbackItem.fromJson(doc.data(), id: doc.id))
          .toList();
    } catch (_) {
      return [];
    }
  }
}
