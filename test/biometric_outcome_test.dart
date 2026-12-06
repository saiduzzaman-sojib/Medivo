import 'package:flutter_test/flutter_test.dart';
import 'package:medivo/core/security/biometric_service.dart';

void main() {
  test('only a successful check has no message', () {
    expect(BiometricOutcome.success.message, isNull);
    for (final o in BiometricOutcome.values.where((o) => o != BiometricOutcome.success)) {
      expect(o.message, isNotNull, reason: o.name);
      expect(o.message!.isNotEmpty, isTrue);
    }
  });

  test('the messages say what to do', () {
    expect(BiometricOutcome.notAvailable.message, contains('Settings'));
    expect(BiometricOutcome.notEnrolled.message, contains('passcode'));
    expect(BiometricOutcome.lockedOut.message, contains('passcode'));
  });
}