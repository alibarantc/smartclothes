import 'dart:convert';

import 'package:smartclothes/features/notifications/models/notification_settings.dart';
import 'package:smartclothes/features/notifications/models/reminder_kind.dart';
import 'package:timezone/timezone.dart' as tz;

/// Short, non-reversible tag of the account a notification belongs to, so a
/// tap from an earlier session can be ignored. The account ID itself never
/// goes into the OS.
String ownerTag(String ownerId) {
  var hash = 0x811c9dc5;
  for (final unit in utf8.encode(ownerId)) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash.toRadixString(16).padLeft(8, '0');
}

String payloadFor(ReminderKind kind, String ownerId) =>
    jsonEncode({'v': 1, 'k': kind.id, 'o': ownerTag(ownerId)});

/// Next times in the device's local zone. Wall-clock based, so daylight
/// saving changes keep the chosen hour.
abstract final class ReminderPlanner {
  /// The first [time] strictly after [now].
  static tz.TZDateTime nextDaily(
      tz.Location location, DateTime now, ReminderTime time) {
    final local = tz.TZDateTime.from(now, location);
    var candidate = tz.TZDateTime(
        location, local.year, local.month, local.day, time.hour, time.minute);
    if (!candidate.isAfter(local)) {
      candidate = tz.TZDateTime(location, local.year, local.month,
          local.day + 1, time.hour, time.minute);
    }
    return candidate;
  }

  /// The first [weekday] (1 = Monday) at [time] strictly after [now].
  static tz.TZDateTime nextWeekly(
      tz.Location location, DateTime now, int weekday, ReminderTime time) {
    final local = tz.TZDateTime.from(now, location);
    final days = (weekday - local.weekday) % 7;
    var candidate = tz.TZDateTime(location, local.year, local.month,
        local.day + days, time.hour, time.minute);
    if (!candidate.isAfter(local)) {
      candidate = tz.TZDateTime(location, local.year, local.month,
          local.day + days + 7, time.hour, time.minute);
    }
    return candidate;
  }
}
