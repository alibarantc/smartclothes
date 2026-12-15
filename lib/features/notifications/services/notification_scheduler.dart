import 'package:smartclothes/features/notifications/models/reminder_kind.dart';
import 'package:timezone/timezone.dart' as tz;

enum NotificationPermission {
  /// Notifications may be shown.
  granted,

  /// The user (or the system) turned them off.
  denied,

  /// Not decided yet (iOS before the first prompt, Android 13+ before the
  /// runtime prompt).
  notDetermined,
}

enum ReminderRepeat {
  /// Same wall-clock time every day (the OS repeats it).
  daily,

  /// Shown once; the app plans the next one when it runs again.
  once,
}

/// A request handed to the OS.
class PlannedNotification {
  const PlannedNotification({
    required this.kind,
    required this.when,
    required this.repeat,
    required this.payload,
  });

  final ReminderKind kind;
  final tz.TZDateTime when;
  final ReminderRepeat repeat;
  final String payload;

  int get id => kind.id;
}

/// Everything the app needs from the platform. A fake replaces it in tests.
abstract class NotificationScheduler {
  /// IANA name of the device's current time zone, e.g. `Europe/Istanbul`.
  Future<String> localTimeZoneName();

  Future<NotificationPermission> permission();

  /// Shows the OS prompt when it still can; otherwise returns the current
  /// state (e.g. denied permanently → the user has to use the settings).
  Future<NotificationPermission> requestPermission();

  /// Replaces any pending request with the same ID.
  Future<void> schedule(PlannedNotification notification);

  Future<void> cancel(int id);

  /// IDs of requests still waiting in the OS.
  Future<Set<int>> pendingIds();

  /// Opens the system notification settings of the app.
  Future<void> openSettings();
}

/// Used where the plugin was not set up (tests, unsupported platforms).
class NoopNotificationScheduler implements NotificationScheduler {
  const NoopNotificationScheduler();

  @override
  Future<String> localTimeZoneName() async => 'UTC';

  @override
  Future<NotificationPermission> permission() async =>
      NotificationPermission.denied;

  @override
  Future<NotificationPermission> requestPermission() async =>
      NotificationPermission.denied;

  @override
  Future<void> schedule(PlannedNotification notification) async {}

  @override
  Future<void> cancel(int id) async {}

  @override
  Future<Set<int>> pendingIds() async => const {};

  @override
  Future<void> openSettings() async {}
}
