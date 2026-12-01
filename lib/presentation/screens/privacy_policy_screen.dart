import 'package:flutter/material.dart';
import '../../core/constants/app_colors.dart';

class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          tooltip: 'Back',
          onPressed: () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            } else {
              Navigator.of(context).pushReplacementNamed('/');
            }
          },
        ),
        title: const Text('Privacy Policy & Platform Rules'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 920),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Card(
                  color: AppColors.primary.withValues(alpha: 0.08),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(Icons.policy_outlined,
                                color: AppColors.primary, size: 28),
                            SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'WBBus Go — Privacy Policy, Terms & Rules',
                                style: TextStyle(
                                    fontSize: 20, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Last Updated: November 27, 2026 • Effective for Web & Mobile Platforms',
                          style: TextStyle(
                              fontSize: 12.5,
                              color: isDark
                                  ? Colors.grey.shade400
                                  : Colors.grey.shade700),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const _PolicySection(
                  icon: Icons.location_on_outlined,
                  title: '1. Information We Collect & How It Is Used',
                  points: [
                    'Live GPS Location (Strictly User-Initiated): We collect real-time GPS coordinates only when you explicitly tap "I\'m On This Bus" to share a bus\'s live position or enable proximity viewing on the map. We never track your location silently in the background.',
                    'Anonymous Session Identifier: Searching routes and viewing buses requires no personal name, phone number, or home address. A temporary anonymous session ID is used solely to prevent spam and keep live sharing reliable.',
                    'Feedback & Support: When submitting feedback, your email address and message are used solely to review your report and reply to you.',
                    'Local Browser Cache: Route schedules and display preferences may be cached temporarily on your device for faster loading.',
                  ],
                ),
                const _PolicySection(
                  icon: Icons.schedule_outlined,
                  title: '2. Data Retention & Automatic Expiry',
                  points: [
                    'Live Location Sharing: Active GPS updates automatically expire after brief inactivity or immediately when you tap "End Ride".',
                    '7-Day Stop History: Observed bus arrival times shared by active riders are retained for up to 7 days and automatically removed afterward.',
                  ],
                ),
                const _PolicySection(
                  icon: Icons.gavel_outlined,
                  title: '3. Platform Rules & Acceptable Use',
                  points: [
                    'Honest Crowdsourcing Only: Tap "I\'m On This Bus" only when you are physically traveling on that bus. GPS spoofing, fake location sharing, or misleading route reports are strictly prohibited.',
                    'No Abuse or Automated Access: Automated scraping, unauthorized access attempts, or submitting abusive, defamatory, or fraudulent feedback is not permitted.',
                    'Respectful Communication: Feedback and route correction requests should be accurate and constructive.',
                  ],
                ),
                const _PolicySection(
                  icon: Icons.copyright_outlined,
                  title: '4. Intellectual Property & Strict Anti-Copying Policy',
                  points: [
                    'No Copying of Website, Documents, or Ideas: All website design, UI/UX layouts, features, documentation, policy texts, and curated West Bengal route/timetable compilations on WBBus Go are the exclusive intellectual property of WBBus Go.',
                    'Prohibition of Cloning & Scraping: Copying, cloning, mirroring, automated scraping, bulk downloading, redistributing, or reusing any part of this website, its documents, or its unique platform ideas/concepts for commercial or competing projects without prior written permission is strictly prohibited.',
                    'Legal Notice: Unauthorized reproduction or imitation of WBBus Go content, data compilations, or branding may result in takedown notices and legal action.',
                  ],
                ),
                const _PolicySection(
                  icon: Icons.warning_amber_outlined,
                  title: '5. Disclaimer & Limitation of Liability',
                  points: [
                    'Informational Purpose Only: Bus timetables, stop ETAs, crowdsourced live locations, and traffic alerts are provided on an "AS IS" and "AS AVAILABLE" basis for commuter convenience.',
                    'No Guarantee of Punctuality: Actual bus departures, routes, and arrival times may change due to traffic, weather, road closures, or transport operator decisions.',
                    'Independent Platform: WBBus Go is an independent transit information platform and is not liable for missed buses, travel delays, or service/network interruptions.',
                  ],
                ),
                const _PolicySection(
                  icon: Icons.support_agent_outlined,
                  title: '6. Your Rights & Contact Information',
                  points: [
                    'You can stop sharing GPS anytime by tapping "End Ride" or revoking browser/device location permission.',
                    'For data deletion requests, copyright/route corrections, or licensing inquiries, contact us at: techveda68@gmail.com',
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PolicySection extends StatelessWidget {
  final IconData icon;
  final String title;
  final List<String> points;

  const _PolicySection({
    required this.icon,
    required this.title,
    required this.points,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: AppColors.primary, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ...points.map(
              (p) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('•  ',
                        style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: AppColors.primary)),
                    Expanded(
                      child: Text(
                        p,
                        style: const TextStyle(fontSize: 13.5, height: 1.45),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
