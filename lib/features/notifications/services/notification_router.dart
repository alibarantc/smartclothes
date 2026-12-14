import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:smartclothes/features/notifications/models/reminder_kind.dart';
import 'package:smartclothes/features/notifications/services/reminder_planner.dart';

/// A tapped notification waiting to be opened.
class NotificationRouteRequest {
  const NotificationRouteRequest({
    required this.target,
    required this.ownerTag,
    required this.receivedAt,
  });

  final NotificationTarget target;
  final String ownerTag;
  final DateTime receivedAt;
}

/// Holds a tapped notification until the session and the main navigation
/// are ready (cold start, background or foreground tap alike). A request of
/// another account is dropped.
class NotificationRouter extends ChangeNotifier {
  NotificationRouter({DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  static NotificationRouter? _instance;
  static NotificationRouter get instance => _instance ??= NotificationRouter();

  @visibleForTesting
  static set instance(NotificationRouter router) => _instance = router;

  final DateTime Function() _clock;

  /// A tap that waited this long (e.g. signed out meanwhile) is dropped.
  static const Duration maxWait = Duration(minutes: 30);

  NotificationRouteRequest? _pending;
  NotificationRouteRequest? get pending => _pending;

  /// Parses an app payload; foreign or broken payloads are ignored.
  void deliver(String? payload) {
    final request = parse(payload, _clock());
    if (request == null) return;
    _pending = request;
    notifyListeners();
  }

  static NotificationRouteRequest? parse(String? payload, DateTime now) {
    if (payload == null) return null;
    try {
      final json = jsonDecode(payload);
      if (json is! Map || json['v'] != 1) return null;
      final kind =
          json['k'] is int ? ReminderKind.byId(json['k'] as int) : null;
      final owner = json['o'];
      if (kind == null || owner is! String) return null;
      return NotificationRouteRequest(
          target: kind.target, ownerTag: owner, receivedAt: now);
    } on FormatException {
      return null;
    }
  }

  /// Returns the pending target for [ownerId] and clears it. A request of
  /// another account or an old one is cleared without a target.
  NotificationTarget? takeFor(String ownerId) {
    final request = _pending;
    if (request == null) return null;
    _pending = null;
    if (request.ownerTag != ownerTag(ownerId)) return null;
    if (_clock().difference(request.receivedAt) > maxWait) return null;
    return request.target;
  }

  void clear() => _pending = null;
}
