import 'dart:convert';
import 'dart:math';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;

class EmailValidationResult {
  final bool isValid;
  final String? errorMessage;

  const EmailValidationResult({required this.isValid, this.errorMessage});
}

/// Enforces authentic, real-world email verification:
/// 1. Strict email syntax check
/// 2. Blocks fake/example/disposable domains
/// 3. Live DNS MX record lookup via Google Public DNS (dns.google)
/// 4. Firebase Auth ownership verification (Google Sign-In or Email Verification Link)
class EmailVerificationService {
  static final RegExp _emailRegex = RegExp(
    r'^[a-zA-Z0-9._%+\-]+@[a-zA-Z0-9.\-]+\.[a-zA-Z]{2,}$',
  );

  static const Set<String> _blockedDomains = {
    'example.com',
    'example.org',
    'example.net',
    'test.com',
    'testing.com',
    'invalid.com',
    'localhost',
    'localhost.localdomain',
    'mailinator.com',
    'tempmail.com',
    'temp-mail.org',
    'temp-mail.io',
    'guerrillamail.com',
    'guerrillamailblock.com',
    'yopmail.com',
    '10minutemail.com',
    '10minutemail.net',
    'trashmail.com',
    'sharklasers.com',
    'getnada.com',
    'dispostable.com',
    'fakeinbox.com',
    'maildrop.cc',
    'throwawaymail.com',
    'mintemail.com',
    'mohmal.com',
  };

  static bool isValidSyntax(String email) {
    return _emailRegex.hasMatch(email.trim());
  }

  static bool isBlockedDomain(String email) {
    final parts = email.trim().toLowerCase().split('@');
    if (parts.length != 2) return true;
    final domain = parts[1];
    if (_blockedDomains.contains(domain)) return true;
    for (final blocked in _blockedDomains) {
      if (domain.endsWith('.$blocked')) return true;
    }
    return false;
  }

  /// Checks via Google Public DNS whether the email domain has valid MX records.
  static Future<bool> hasValidMxRecord(
    String email, {
    http.Client? client,
  }) async {
    final parts = email.trim().toLowerCase().split('@');
    if (parts.length != 2) return false;
    final domain = parts[1];

    final httpClient = client ?? http.Client();
    final shouldClose = client == null;
    try {
      final uri = Uri.https('dns.google', '/resolve', {
        'name': domain,
        'type': 'MX',
      });
      final resp = await httpClient.get(uri).timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return false;

      final decoded = jsonDecode(resp.body);
      if (decoded is! Map<String, dynamic>) return false;
      if (decoded['Status'] != 0) return false;

      final answers = decoded['Answer'];
      if (answers is! List || answers.isEmpty) return false;
      // DNS MX record type is 15
      return answers.any((a) => a is Map && a['type'] == 15);
    } catch (_) {
      return false;
    } finally {
      if (shouldClose) httpClient.close();
    }
  }

  static Future<EmailValidationResult> validateAuthenticEmail(
    String email, {
    http.Client? client,
  }) async {
    final trimmed = email.trim().toLowerCase();
    if (trimmed.isEmpty) {
      return const EmailValidationResult(
        isValid: false,
        errorMessage: 'Email is required. Please enter your authentic email.',
      );
    }
    if (!isValidSyntax(trimmed)) {
      return const EmailValidationResult(
        isValid: false,
        errorMessage: 'Please enter a valid email address.',
      );
    }
    if (isBlockedDomain(trimmed)) {
      return const EmailValidationResult(
        isValid: false,
        errorMessage:
            'Fake, example, or disposable temporary emails are not allowed.',
      );
    }
    final hasMx = await hasValidMxRecord(trimmed, client: client);
    if (!hasMx) {
      return const EmailValidationResult(
        isValid: false,
        errorMessage:
            'This email domain cannot receive mail (no valid MX server found).',
      );
    }
    return const EmailValidationResult(isValid: true);
  }

  /// Verifies ownership using Google Sign-In (returns verified email).
  static Future<EmailValidationResult> verifyWithGoogle() async {
    try {
      final provider = GoogleAuthProvider()..addScope('email');
      UserCredential cred;
      if (kIsWeb) {
        cred = await FirebaseAuth.instance.signInWithPopup(provider);
      } else {
        cred = await FirebaseAuth.instance.signInWithProvider(provider);
      }
      final user = cred.user;
      final email = user?.email?.trim();
      if (user != null && email != null && email.isNotEmpty && user.emailVerified) {
        return EmailValidationResult(isValid: true, errorMessage: email);
      }
      return const EmailValidationResult(
        isValid: false,
        errorMessage: 'Google account did not return a verified email.',
      );
    } on FirebaseAuthException catch (e) {
      if (e.code == 'operation-not-allowed') {
        return const EmailValidationResult(
          isValid: false,
          errorMessage:
              'Google Sign-In is not enabled in Firebase Console (Authentication → Sign-in method).',
        );
      }
      if (e.code == 'popup-closed-by-user' || e.code == 'cancelled-popup-request') {
        return const EmailValidationResult(
          isValid: false,
          errorMessage: 'Google verification popup was closed.',
        );
      }
      return EmailValidationResult(
        isValid: false,
        errorMessage: e.message ?? 'Google verification failed (${e.code}).',
      );
    } catch (e) {
      return EmailValidationResult(
        isValid: false,
        errorMessage: 'Google verification failed: $e',
      );
    }
  }

  /// Sends a real Firebase verification link to the user's email inbox.
  static Future<EmailValidationResult> sendVerificationLink(
    String email, {
    http.Client? client,
  }) async {
    final domainCheck = await validateAuthenticEmail(email, client: client);
    if (!domainCheck.isValid) return domainCheck;

    final trimmed = email.trim();
    final tempPassword = _generateStrongPassword();

    try {
      final auth = FirebaseAuth.instance;
      final current = auth.currentUser;

      User? user;
      if (current != null && current.isAnonymous) {
        try {
          final cred = EmailAuthProvider.credential(
            email: trimmed,
            password: tempPassword,
          );
          final linked = await current.linkWithCredential(cred);
          user = linked.user;
        } on FirebaseAuthException catch (e) {
          if (e.code == 'email-already-in-use' ||
              e.code == 'credential-already-in-use') {
            return const EmailValidationResult(
              isValid: false,
              errorMessage:
                  'This email is already registered. Please use "Verify with Google" or check your existing verification.',
            );
          }
          rethrow;
        }
      } else if (current != null &&
          current.email?.toLowerCase() == trimmed.toLowerCase()) {
        user = current;
      } else {
        final created = await auth.createUserWithEmailAndPassword(
          email: trimmed,
          password: tempPassword,
        );
        user = created.user;
      }

      if (user == null) {
        return const EmailValidationResult(
          isValid: false,
          errorMessage: 'Could not initialize email verification.',
        );
      }

      await user.reload();
      user = auth.currentUser;
      if (user != null && user.emailVerified) {
        return const EmailValidationResult(
          isValid: true,
          errorMessage: 'ALREADY_VERIFIED',
        );
      }

      await user?.sendEmailVerification();
      return EmailValidationResult(
        isValid: true,
        errorMessage:
            'Verification link sent to $trimmed! Check Inbox & Spam (from noreply@west-bengal-smart-bus.firebaseapp.com), click the link, then tap "Check Verification".',
      );
    } on FirebaseAuthException catch (e) {
      if (e.code == 'operation-not-allowed') {
        return const EmailValidationResult(
          isValid: false,
          errorMessage:
              'Email/Password verification is not enabled in Firebase Console (Authentication → Sign-in method).',
        );
      }
      if (e.code == 'email-already-in-use' ||
          e.code == 'credential-already-in-use') {
        return const EmailValidationResult(
          isValid: false,
          errorMessage:
              'This email is already registered! Click "Verify with Google (Instant)" above to verify in 1 click and submit unlimited feedback.',
        );
      }
      return EmailValidationResult(
        isValid: false,
        errorMessage: e.message ?? 'Could not send verification link (${e.code}).',
      );
    } catch (e) {
      return EmailValidationResult(
        isValid: false,
        errorMessage: 'Could not send verification link: $e',
      );
    }
  }

  /// Reloads Firebase user and checks whether the email link was clicked.
  static Future<bool> checkEmailVerified(String expectedEmail) async {
    final auth = FirebaseAuth.instance;
    final user = auth.currentUser;
    if (user == null) return false;
    await user.reload();
    final refreshed = auth.currentUser;
    if (refreshed == null) return false;
    return refreshed.emailVerified &&
        (refreshed.email?.toLowerCase() == expectedEmail.trim().toLowerCase());
  }

  static String _generateStrongPassword() {
    const chars =
        'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!@#\$%';
    final rng = Random.secure();
    return List.generate(20, (_) => chars[rng.nextInt(chars.length)]).join();
  }
}
