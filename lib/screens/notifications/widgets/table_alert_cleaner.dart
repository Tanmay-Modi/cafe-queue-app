import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Android channel that clears "T2 is free" notifications (see MainActivity).
const tableAlertsChannel = MethodChannel('queueeasy/table_alerts');

/// Clears old "T2 is free" notifications whenever the app comes to the front: the Ready tables panel
/// then shows the tables as they are now, so an alert about a table taken since is never left behind.
class TableAlertCleaner extends StatefulWidget {
  final Widget child;
  const TableAlertCleaner({required this.child, super.key});

  @override
  State<TableAlertCleaner> createState() => _TableAlertCleanerState();
}

class _TableAlertCleanerState extends State<TableAlertCleaner> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_clearTableAlerts());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_clearTableAlerts());
  }

  Future<void> _clearTableAlerts() async {
    try {
      await tableAlertsChannel.invokeMethod<void>('clearTableAlerts');
    } on MissingPluginException {
      // iPhone and tests have no such channel.
    } on PlatformException {
      // Clearing is best-effort.
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
