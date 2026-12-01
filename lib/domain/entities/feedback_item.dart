enum FeedbackCategory {
  bugReport,
  featureRequest,
  generalFeedback,
}

class FeedbackItem {
  final String? id;
  final String sessionId;
  final FeedbackCategory category;
  final String title;
  final String description;
  final String? contactEmail;
  final DateTime createdAt;
  final bool emailDispatched;
  final String? targetEmail;

  const FeedbackItem({
    this.id,
    required this.sessionId,
    required this.category,
    required this.title,
    required this.description,
    this.contactEmail,
    required this.createdAt,
    this.emailDispatched = false,
    this.targetEmail,
  });

  Map<String, dynamic> toJson() => {
        'sessionId': sessionId,
        'category': category.name,
        'title': title,
        'description': description,
        'contactEmail': contactEmail,
        'createdAt': createdAt.toIso8601String(),
        'emailDispatched': emailDispatched,
        'targetEmail': targetEmail,
      };

  factory FeedbackItem.fromJson(Map<String, dynamic> json, {String? id}) {
    return FeedbackItem(
      id: id,
      sessionId: json['sessionId'] as String? ?? 'anonymous',
      category: FeedbackCategory.values.firstWhere(
        (e) => e.name == json['category'],
        orElse: () => FeedbackCategory.generalFeedback,
      ),
      title: json['title'] as String? ?? '',
      description: json['description'] as String? ?? '',
      contactEmail: json['contactEmail'] as String?,
      createdAt: json['createdAt'] != null
          ? DateTime.parse(json['createdAt'] as String)
          : DateTime.now(),
      emailDispatched: json['emailDispatched'] as bool? ?? false,
      targetEmail: json['targetEmail'] as String?,
    );
  }
}
