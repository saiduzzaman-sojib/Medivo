import 'package:flutter/material.dart';

/// Closes the keyboard when the person taps empty space or starts to scroll.
/// The iPhone number pad has no Done key, so without this the keyboard
/// would stay open until another field is tapped.
class KeyboardDismiss extends StatelessWidget {
  const KeyboardDismiss({super.key, required this.child});

  final Widget child;

  void _hide() {
    final focus = FocusManager.instance.primaryFocus;
    if (focus != null && focus.hasFocus) focus.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollStartNotification>(
      onNotification: (n) {
        // Only when the finger drags. Automatic scrolling that brings a field
        // into view must not close the keyboard.
        if (n.dragDetails != null) _hide();
        return false;
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: _hide,
        child: child,
      ),
    );
  }
}