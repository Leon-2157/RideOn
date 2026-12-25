import 'package:flutter_test/flutter_test.dart';
import 'package:rideon/core/services/customer_environment.dart';
import 'package:rideon/core/services/customer_policy.dart';

void main() {
  test('QA policy is not available in other environments', () {
    expect(CustomerPolicy.available, CustomerEnvironment.qa);
    expect(CustomerPolicy.version, 'qa-1');
    expect(
      CustomerPolicy.description,
      CustomerEnvironment.qa
          ? 'Ketentuan akses terbatas'
          : CustomerPolicy.unavailable,
    );
  });

  test('email supports aliases and long TLDs, rejects malformed addresses', () {
    expect(isValidCustomerEmail(' a+qa@example.travel '), isTrue);
    expect(isValidCustomerEmail('a@qa.example.technology'), isTrue);
    for (final input in [
      '',
      'a b@example.com',
      'a..b@example.com',
      'a@-qa.test',
      'a@qa',
      'x@@qa.test',
      'a@a.1',
    ]) {
      expect(isValidCustomerEmail(input), isFalse, reason: input);
    }
  });

  test('phone accepts local and international formats, not arbitrary text', () {
    for (final input in [
      '081234567890',
      '6281234567890',
      '+62 812 3456 7890',
      '0812-3456-7890',
    ]) {
      expect(isValidCustomerPhone(input), isTrue, reason: input);
    }
    for (final input in [
      '',
      '08123',
      '+60123456789',
      '+081234567890',
      '+62081234567890',
      'abc081234567890',
      '+628123456789012345',
    ]) {
      expect(isValidCustomerPhone(input), isFalse, reason: input);
    }
  });
}
