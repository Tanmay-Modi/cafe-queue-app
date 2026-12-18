// A screen paused under a pushed page refreshes again when that page is removed by context.go.
import 'package:cafe_queue_app/screens/widgets/live_refresh.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Records what the observer tells the screen below.
class _ScreenBelow with RouteAware {
  final events = <String>[];

  @override
  void didPushNext() => events.add('covered');

  @override
  void didPopNext() => events.add('uncovered');
}

void main() {
  test('removing the page on top uncovers the screen below, like a pop', () {
    final observer = UncoverOnRemoveRouteObserver();
    final queueRoute = MaterialPageRoute<void>(builder: (_) => const SizedBox());
    final addRoute = MaterialPageRoute<void>(builder: (_) => const SizedBox());
    final screen = _ScreenBelow();
    observer.subscribe(screen, queueRoute);

    observer.didPush(addRoute, queueRoute);
    observer.didRemove(addRoute, queueRoute);

    expect(screen.events, ['covered', 'uncovered']);
  });
}
