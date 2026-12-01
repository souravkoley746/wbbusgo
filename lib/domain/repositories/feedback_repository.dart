import '../entities/feedback_item.dart';

abstract class FeedbackRepository {
  Future<void> submitFeedback(FeedbackItem feedback);
  Future<List<FeedbackItem>> getAllFeedback();
}
