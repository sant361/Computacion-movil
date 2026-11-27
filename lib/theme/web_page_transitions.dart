import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// Handles the in-app edge swipe without starting a browser transition.
class WebPageTransitions extends PageTransitionsBuilder {
  const WebPageTransitions();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return _BackSwipe(route: route, child: child);
  }
}

class _BackSwipe extends StatefulWidget {
  const _BackSwipe({required this.route, required this.child});
  final PageRoute<dynamic> route;
  final Widget child;

  @override
  State<_BackSwipe> createState() => _BackSwipeState();
}

class _BackSwipeState extends State<_BackSwipe> {
  int? _pointer;
  Offset _start = Offset.zero;

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        if (_pointer != null) {
          _pointer = null;
        } else if (widget.route.isCurrent &&
            widget.route.navigator?.canPop() == true &&
            event.kind == PointerDeviceKind.touch &&
            event.localPosition.dx <= 28) {
          _pointer = event.pointer;
          _start = event.localPosition;
        }
      },
      onPointerCancel: (event) {
        if (event.pointer == _pointer) _pointer = null;
      },
      onPointerUp: (event) {
        if (event.pointer != _pointer) return;
        _pointer = null;
        final distance = event.localPosition - _start;
        if (widget.route.isCurrent &&
            distance.dx >= 64 &&
            distance.dx > 2 * distance.dy.abs()) {
          unawaited(widget.route.navigator!.maybePop());
        }
      },
      child: widget.child,
    );
  }
}
