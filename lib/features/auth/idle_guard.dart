import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/security/app_lock.dart';
import '../../shared/widgets/medivo_logo.dart';

/// Key of the cover, so tests can find it.
const ValueKey<String> privacyCoverKey = ValueKey<String>('privacy-cover');

/// Wraps the whole app.
///  - Locks it after idle time or a long time in the background.
///  - Hides the screen while the app is not in the foreground, so the app
///    switcher never shows stock values or reports.
class IdleGuard extends ConsumerStatefulWidget {
  const IdleGuard({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<IdleGuard> createState() => _IdleGuardState();
}

class _IdleGuardState extends ConsumerState<IdleGuard> with WidgetsBindingObserver {
  Timer? _timer;
  DateTime? _pausedAt;
  bool _covered = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ref.read(appLockProvider); // make sure the lock rules are running
    _restart();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  void _restart() {
    _timer?.cancel();
    _timer = Timer(LockConfig.idleTimeout, () {
      ref.read(appLockProvider.notifier).lock();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final away = state != AppLifecycleState.resumed;
    if (away != _covered) setState(() => _covered = away);

    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _pausedAt ??= DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final since = _pausedAt;
      _pausedAt = null;
      if (since != null && DateTime.now().difference(since) > LockConfig.backgroundGrace) {
        ref.read(appLockProvider.notifier).lock();
      }
      _restart();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _restart(),
      onPointerMove: (_) => _restart(),
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          if (_covered)
            Positioned.fill(
              child: ColoredBox(
                key: privacyCoverKey,
                color: Theme.of(context).scaffoldBackgroundColor,
                child: const Center(child: MedivoLogo(size: 96)),
              ),
            ),
        ],
      ),
    );
  }
}