import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/constants/app_colors.dart';
import '../../core/services/email_verification_service.dart';
import '../../domain/entities/feedback_item.dart';
import '../../domain/repositories/feedback_repository.dart';

class FeedbackScreen extends StatefulWidget {
  final String sessionId;

  const FeedbackScreen({super.key, required this.sessionId});

  @override
  State<FeedbackScreen> createState() => _FeedbackScreenState();
}

class _FeedbackScreenState extends State<FeedbackScreen> {
  final _formKey = GlobalKey<FormState>();
  FeedbackCategory _category = FeedbackCategory.generalFeedback;
  final _titleController = TextEditingController();
  final _descController = TextEditingController();
  final _emailController = TextEditingController();
  bool _isSubmitting = false;
  bool _isVerifying = false;
  bool _isEmailVerified = false;
  bool _verificationLinkSent = false;
  String? _verificationStatus;
  String? _verificationError;

  @override
  void initState() {
    super.initState();
    final user = FirebaseAuth.instance.currentUser;
    if (user != null &&
        user.emailVerified &&
        user.email != null &&
        user.email!.isNotEmpty) {
      _emailController.text = user.email!;
      _isEmailVerified = true;
      _verificationStatus = 'Verified authentic email: ${user.email}';
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _verifyWithGoogle() async {
    setState(() {
      _isVerifying = true;
      _verificationError = null;
      _verificationStatus = null;
    });
    final res = await EmailVerificationService.verifyWithGoogle();
    if (!mounted) return;
    setState(() {
      _isVerifying = false;
      if (res.isValid && res.errorMessage != null) {
        _emailController.text = res.errorMessage!;
        _isEmailVerified = true;
        _verificationLinkSent = false;
        _verificationStatus = 'Verified authentic email: ${res.errorMessage}';
      } else {
        _verificationError = res.errorMessage ?? 'Google verification failed.';
      }
    });
  }

  Future<void> _sendVerificationLink() async {
    final email = _emailController.text.trim();
    setState(() {
      _isVerifying = true;
      _verificationError = null;
      _verificationStatus = null;
    });
    final res = await EmailVerificationService.sendVerificationLink(email);
    if (!mounted) return;
    setState(() {
      _isVerifying = false;
      if (res.isValid) {
        if (res.errorMessage == 'ALREADY_VERIFIED') {
          _isEmailVerified = true;
          _verificationLinkSent = false;
          _verificationStatus = 'Verified authentic email: $email';
        } else {
          _verificationLinkSent = true;
          _verificationStatus = res.errorMessage;
        }
      } else {
        _verificationError = res.errorMessage;
      }
    });
  }

  Future<void> _checkVerification() async {
    final email = _emailController.text.trim();
    setState(() {
      _isVerifying = true;
      _verificationError = null;
    });
    final verified = await EmailVerificationService.checkEmailVerified(email);
    if (!mounted) return;
    setState(() {
      _isVerifying = false;
      if (verified) {
        _isEmailVerified = true;
        _verificationLinkSent = false;
        _verificationStatus = 'Verified authentic email: $email';
      } else {
        _verificationError =
            'Not verified yet. Please click the verification link sent to $email first.';
      }
    });
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (!_isEmailVerified) {
      setState(() {
        _verificationError =
            'You must verify your authentic email before sending feedback.';
      });
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      final repo = context.read<FeedbackRepository>();
      final item = FeedbackItem(
        sessionId: widget.sessionId,
        category: _category,
        title: _titleController.text.trim(),
        description: _descController.text.trim(),
        contactEmail: _emailController.text.trim().isNotEmpty
            ? _emailController.text.trim()
            : null,
        createdAt: DateTime.now(),
      );

      await repo.submitFeedback(item);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Thank you! Feedback saved & emailed to techveda68@gmail.com.',
          ),
          backgroundColor: Colors.green,
        ),
      );
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not submit feedback: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          tooltip: 'Back',
          onPressed: () => Navigator.of(context).canPop()
              ? Navigator.of(context).pop()
              : Navigator.of(context).pushReplacementNamed('/'),
        ),
        title: const Text('Passenger Feedback'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Card(
                color: Color(0x0D00A859),
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Column(
                    children: [
                      Icon(Icons.support_agent, size: 36, color: AppColors.primary),
                      SizedBox(height: 8),
                      Text(
                        'We value your input!',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Direct Technical Support & Inquiries:\ntechveda68@gmail.com',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.grey, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              DropdownButtonFormField<FeedbackCategory>(
                initialValue: _category,
                decoration: const InputDecoration(
                  labelText: 'Feedback Type',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(
                    value: FeedbackCategory.bugReport,
                    child: Text('Bug Report'),
                  ),
                  DropdownMenuItem(
                    value: FeedbackCategory.featureRequest,
                    child: Text('Feature Request'),
                  ),
                  DropdownMenuItem(
                    value: FeedbackCategory.generalFeedback,
                    child: Text('General Feedback'),
                  ),
                ],
                onChanged: (val) {
                  if (val != null) setState(() => _category = val);
                },
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _titleController,
                decoration: const InputDecoration(
                  labelText: 'Title',
                  hintText: 'e.g. Inaccurate stop timing or missing bus',
                  border: OutlineInputBorder(),
                ),
                validator: (val) =>
                    val == null || val.trim().isEmpty ? 'Please enter a title' : null,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _descController,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: 'Description',
                  hintText: 'Please share details to help us improve WBBus Go...',
                  border: OutlineInputBorder(),
                ),
                validator: (val) => val == null || val.trim().isEmpty
                    ? 'Please enter a description'
                    : null,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _emailController,
                readOnly: _isEmailVerified,
                keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(
                  labelText: 'Your Authentic Email (Required)',
                  hintText: 'Enter a real email and verify ownership below',
                  border: const OutlineInputBorder(),
                  suffixIcon: _isEmailVerified
                      ? const Icon(Icons.verified, color: Colors.green)
                      : null,
                ),
                onChanged: (_) {
                  if (_verificationError != null || _verificationLinkSent) {
                    setState(() {
                      _verificationError = null;
                      _verificationLinkSent = false;
                      _verificationStatus = null;
                    });
                  }
                },
                validator: (val) {
                  final trimmed = val?.trim() ?? '';
                  if (trimmed.isEmpty) {
                    return 'Authentic email is required';
                  }
                  if (!EmailVerificationService.isValidSyntax(trimmed)) {
                    return 'Please enter a valid email address';
                  }
                  if (EmailVerificationService.isBlockedDomain(trimmed)) {
                    return 'Fake or disposable email domains are not allowed';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              if (!_isEmailVerified) ...[
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.googleMapsGreen,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: _isVerifying ? null : _verifyWithGoogle,
                      icon: const Icon(Icons.g_mobiledata, size: 22),
                      label: const Text('Verify with Google (Instant)'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _isVerifying ? null : _sendVerificationLink,
                      icon: const Icon(Icons.mark_email_read_outlined, size: 18),
                      label: const Text('Send Verification Link'),
                    ),
                    if (_verificationLinkSent)
                      ElevatedButton.icon(
                        onPressed: _isVerifying ? null : _checkVerification,
                        icon: const Icon(Icons.refresh, size: 18),
                        label: const Text('Check Verification'),
                      ),
                  ],
                ),
              ],
              if (_verificationStatus != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.green.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.green),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.verified_user, color: Colors.green, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _verificationStatus!,
                          style: const TextStyle(
                            color: Colors.green,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (_verificationError != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.red.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.red),
                  ),
                  child: Text(
                    _verificationError!,
                    style: const TextStyle(
                      color: Colors.red,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 24),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onPressed: (_isSubmitting || !_isEmailVerified) ? null : _submit,
                icon: _isSubmitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : Icon(_isEmailVerified ? Icons.send : Icons.lock_outline),
                label: Text(
                  _isSubmitting
                      ? 'Submitting...'
                      : (_isEmailVerified
                          ? 'Submit Feedback'
                          : 'Verify Authentic Email to Submit'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
