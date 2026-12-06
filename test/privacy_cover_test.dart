import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medivo/core/auth/auth_controller.dart';
import 'package:medivo/features/auth/idle_guard.dart';

/// A sign-in state that never touches the network.
class _FakeAuth extends AuthController {
  @override
  AuthState build() => const AuthState();
}

void main() {
  testWidgets('the screen is hidden as soon as the app leaves the foreground', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [authControllerProvider.overrideWith(_FakeAuth.new)],
        child: const MaterialApp(
          home: IdleGuard(child: Scaffold(body: Text('Stock values'))),
        ),
      ),
    );
    expect(find.byKey(privacyCoverKey), findsNothing);
    expect(find.text('Stock values'), findsOneWidget);

    // The phone sends "inactive" first, before it takes the app-switcher picture.
    // (Once the app is fully paused Flutter stops drawing frames, so a test cannot
    // look at the screen in that state. The cover is already up by then.)
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(find.byKey(privacyCoverKey), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(find.byKey(privacyCoverKey), findsNothing);
    expect(find.text('Stock values'), findsOneWidget);

    // And again, to be sure it works every time.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(find.byKey(privacyCoverKey), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(find.byKey(privacyCoverKey), findsNothing);

    // Remove the guard so its idle timer is cancelled before the test ends.
    await tester.pumpWidget(const SizedBox());
  });
}