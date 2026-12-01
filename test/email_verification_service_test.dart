import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:west_bengal_smart_bus/core/services/email_verification_service.dart';

void main() {
  test('Blocks fake, example, and disposable email domains', () async {
    final res1 =
        await EmailVerificationService.validateAuthenticEmail('user@example.com');
    expect(res1.isValid, isFalse);

    final res2 =
        await EmailVerificationService.validateAuthenticEmail('abc@mailinator.com');
    expect(res2.isValid, isFalse);

    final res3 =
        await EmailVerificationService.validateAuthenticEmail('not-an-email');
    expect(res3.isValid, isFalse);
  });

  test('Rejects domain with no valid MX record via DNS lookup', () async {
    final mockClient = MockClient((request) async {
      return http.Response(jsonEncode({'Status': 3, 'Answer': []}), 200);
    });

    final res = await EmailVerificationService.validateAuthenticEmail(
      'user@nonexistent-domain-xyz123.com',
      client: mockClient,
    );
    expect(res.isValid, isFalse);
    expect(res.errorMessage, contains('MX'));
  });

  test('Accepts real domain when DNS returns valid MX record', () async {
    final mockClient = MockClient((request) async {
      return http.Response(
        jsonEncode({
          'Status': 0,
          'Answer': [
            {'name': 'gmail.com.', 'type': 15, 'data': '5 gmail-smtp-in.l.google.com.'}
          ],
        }),
        200,
      );
    });

    final res = await EmailVerificationService.validateAuthenticEmail(
      'realuser@gmail.com',
      client: mockClient,
    );
    expect(res.isValid, isTrue);
  });
}
