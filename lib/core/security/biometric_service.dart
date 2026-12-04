import 'package:flutter/services.dart';
import 'package:local_auth/error_codes.dart' as auth_error;
import 'package:local_auth/local_auth.dart';

enum BiometricOutcome { success, cancelled, notAvailable, notEnrolled, lockedOut, failed }

extension BiometricOutcomeText on BiometricOutcome {
  /// Plain words for the person. Null when the check worked.
  String? get message {
    switch (this) {
      case BiometricOutcome.success:
        return null;
      case BiometricOutcome.cancelled:
        return 'The check was cancelled.';
      case BiometricOutcome.notAvailable:
        return 'Face ID or fingerprint is turned off for MEDIVO. Open the phone Settings, find MEDIVO and allow Face ID.';
      case BiometricOutcome.notEnrolled:
        return 'No Face ID, fingerprint or phone passcode is set up on this phone. Set one in the phone Settings first.';
      case BiometricOutcome.lockedOut:
        return 'Too many failed tries. Unlock the phone with its passcode, then try again.';
      case BiometricOutcome.failed:
        return 'The check could not be completed. Please try again.';
    }
  }
}

/// The only place that talks to the phone's Face ID / fingerprint hardware.
class BiometricService {
  BiometricService([LocalAuthentication? auth]) : _auth = auth ?? LocalAuthentication();

  final LocalAuthentication _auth;

  /// True when the phone can check the person (biometrics or at least a passcode).
  /// False on the web.
  Future<bool> isAvailable() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  /// Face ID or fingerprint first. If that fails, the phone passcode is accepted,
  /// so a person is never locked out by a mask or a wet finger.
  Future<BiometricOutcome> authenticate(String reason) async {
    try {
      final ok = await _auth.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(biometricOnly: false, stickyAuth: true),
      );
      return ok ? BiometricOutcome.success : BiometricOutcome.cancelled;
    } on PlatformException catch (e) {
      switch (e.code) {
        case auth_error.notAvailable:
          return BiometricOutcome.notAvailable;
        case auth_error.notEnrolled:
        case auth_error.passcodeNotSet:
          return BiometricOutcome.notEnrolled;
        case auth_error.lockedOut:
        case auth_error.permanentlyLockedOut:
          return BiometricOutcome.lockedOut;
        default:
          return BiometricOutcome.failed;
      }
    } catch (_) {
      return BiometricOutcome.failed;
    }
  }
}