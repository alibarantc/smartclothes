import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:smartclothes/features/notifications/controllers/notification_controller.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wear_history/controllers/wear_history_controller.dart';

/// Tells the reminders which account is active (`null` = signed out) and
/// re-plans when the app returns to the foreground or garments change
/// (laundry status after "Bugün Giydim", wear counters…).
class NotificationSession extends StatefulWidget {
  const NotificationSession({
    super.key,
    required this.ownerId,
    required this.child,
    this.controller,
    this.wearHistory,
  });

  final String? ownerId;
  final Widget child;
  final NotificationController? controller;
  final WearHistoryController? wearHistory;

  @override
  State<NotificationSession> createState() => _NotificationSessionState();
}

class _NotificationSessionState extends State<NotificationSession> {
  late final NotificationController _controller =
      widget.controller ?? NotificationController.instance;
  late final WearHistoryController _wear =
      widget.wearHistory ?? WearHistoryController.instance;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _onResume);
    _wear.addGarmentListener(_onGarments);
    _report();
  }

  @override
  void didUpdateWidget(covariant NotificationSession oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ownerId != widget.ownerId) _report();
  }

  void _report() {
    final owner = widget.ownerId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || owner != widget.ownerId) return;
      unawaited(_controller.setSession(owner).catchError((Object _) {}));
    });
  }

  void _onResume() =>
      unawaited(_controller.refresh().catchError((Object _) {}));

  void _onGarments(List<ClothingItem> _) => _controller.dataChanged();

  @override
  void dispose() {
    _lifecycle.dispose();
    _wear.removeGarmentListener(_onGarments);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
