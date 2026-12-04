import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../auth/auth_controller.dart';
import 'biometric_service.dart';

class LockConfig {
  const LockConfig._();

  /// Lock after this long without touching the screen.
  static const Duration idleTimeout = Duration(minutes: 5);

  /// Lock when the app was in the background longer than this.
  static const Duration backgroundGrace = Duration(seconds: 60);
}

class AppLockState {
  const AppLockState({
    this.locked = false,
    this.checked = false,
    this.available = false,
    this.enabled = false,
    this.offer = false,
    this.error,
  });

  /// The screen is hidden behind the lock page.
  final bool locked;

  /// The biometric check at start-up has finished.
  final bool checked;

  /// The phone can check the person (Face ID, fingerprint or passcode).
  final bool available;

  /// The person turned biometric unlock on.
  final bool enabled;

  /// Ask the person once whether to turn biometric unlock on.
  final bool offer;

  /// The reason the last check failed, in plain words.
  final String? error;

  bool get canUnlockWithBiometric => available && enabled;

  AppLockState copyWith({
    bool? locked,
    bool? checked,
    bool? available,
    bool? enabled,
    bool? offer,
    String? error,
    bool clearError = false,
  }) {
    return AppLockState(
      locked: locked ?? this.locked,
      checked: checked ?? this.checked,
      available: available ?? this.available,
      enabled: enabled ?? this.enabled,
      offer: offer ?? this.offer,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

final biometricServiceProvider = Provider<BiometricService>((ref) => BiometricService());

/// Rules:
///  - A saved session found at start-up is locked until the person unlocks it.
///  - Idle time and long background time lock the app.
///  - Without a working biometric, the only way back in is a full sign-in.
///
/// The "biometric is on" choice is not a secret, so it is kept in plain app
/// preferences. (The Keychain refused to save it on some phones.)
class AppLockController extends Notifier<AppLockState> {
  String? _userId;

  String _enabledKey(String id) => 'medivo_biometric_$id';
  String _declinedKey(String id) => 'medivo_biometric_declined_$id';

  Future<bool> _flag(String key) async {
    try {
      final p = await SharedPreferences.getInstance();
      return p.getBool(key) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _setFlag(String key, bool value) async {
    try {
      final p = await SharedPreferences.getInstance();
      return await p.setBool(key, value);
    } catch (_) {
      return false;
    }
  }

  @override
  AppLockState build() {
    ref.listen<AuthState>(authControllerProvider, (prev, next) {
      final wasReady = prev?.stage == AuthStage.ready;
      if (next.stage == AuthStage.ready && !wasReady) {
        _onReady(next);
      } else if (next.stage != AuthStage.ready && wasReady) {
        _userId = null;
        state = const AppLockState();
      }
    });
    return const AppLockState();
  }

  Future<void> _onReady(AuthState auth) async {
    final user = auth.user!;
    _userId = user.id;
    final restored = auth.restored;

    // Lock at once on a cold start, before anything is shown.
    state = AppLockState(locked: restored);

    final available = await ref.read(biometricServiceProvider).isAvailable();
    var enabled = false;
    var declined = false;
    if (available) {
      enabled = await _flag(_enabledKey(user.id));
      declined = await _flag(_declinedKey(user.id));
    }
    if (_userId != user.id) return; // signed out in the meantime
    state = state.copyWith(
      checked: true,
      available: available,
      enabled: enabled,
      // Ask only on a fresh sign-in, and never again after "Not now".
      offer: !restored && available && !enabled && !declined,
    );
  }

  void lock() {
    if (ref.read(authControllerProvider).stage != AuthStage.ready) return;
    if (state.locked) return;
    state = state.copyWith(locked: true);
  }

  Future<BiometricOutcome> unlockWithBiometric() async {
    if (!state.canUnlockWithBiometric) return BiometricOutcome.failed;
    final r = await ref.read(biometricServiceProvider).authenticate('Unlock MEDIVO');
    if (r == BiometricOutcome.success) {
      state = state.copyWith(locked: false, clearError: true);
    } else if (r != BiometricOutcome.cancelled) {
      state = state.copyWith(error: r.message);
    }
    return r;
  }

  /// Turning it on needs one successful check first. Returns what happened,
  /// so the screen can tell the person why it did not work.
  Future<BiometricOutcome> setEnabled(bool value) async {
    final id = _userId;
    if (id == null) return BiometricOutcome.failed;
    if (value) {
      final r = await ref
          .read(biometricServiceProvider)
          .authenticate('Turn on biometric unlock for MEDIVO');
      if (r != BiometricOutcome.success) {
        state = state.copyWith(error: r.message);
        return r;
      }
    }
    final saved = await _setFlag(_enabledKey(id), value);
    if (!saved) {
      state = state.copyWith(error: BiometricOutcome.failed.message);
      return BiometricOutcome.failed;
    }
    state = state.copyWith(enabled: value, offer: false, clearError: true);
    return BiometricOutcome.success;
  }

  /// [remember] true means "do not ask me again" (the person said Not now).
  void dismissOffer({bool remember = true}) {
    final id = _userId;
    state = state.copyWith(offer: false);
    if (remember && id != null) unawaited(_setFlag(_declinedKey(id), true));
  }

  /// Only for development on simulators and the web.
  void debugUnlock() {
    if (kDebugMode) state = state.copyWith(locked: false);
  }
}

final appLockProvider =
    NotifierProvider<AppLockController, AppLockState>(AppLockController.new);