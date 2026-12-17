import 'dart:io' show Platform;

import 'package:app_settings/app_settings.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:smartclothes/features/notifications/controllers/notification_controller.dart';
import 'package:smartclothes/features/notifications/services/notification_router.dart';
import 'package:smartclothes/features/notifications/services/notification_scheduler.dart';
import 'package:timezone/data/latest.dart' as tzdata;

/// flutter_local_notifications on Android and iOS.
///
/// Android uses [AndroidScheduleMode.inexactAllowWhileIdle]: no exact alarm
/// permission is needed, and the OS may deliver a few minutes late.
class PluginNotificationScheduler implements NotificationScheduler {
  PluginNotificationScheduler(this._plugin);

  final FlutterLocalNotificationsPlugin _plugin;

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

  IOSFlutterLocalNotificationsPlugin? get _ios =>
      _plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();

  @override
  Future<String> localTimeZoneName() => FlutterTimezone.getLocalTimezone();

  @override
  Future<NotificationPermission> permission() async {
    if (Platform.isAndroid) {
      final enabled = await _android?.areNotificationsEnabled();
      return enabled == true
          ? NotificationPermission.granted
          : NotificationPermission.denied;
    }
    if (Platform.isIOS) {
      final options = await _ios?.checkPermissions();
      if (options == null) return NotificationPermission.notDetermined;
      return options.isEnabled
          ? NotificationPermission.granted
          : NotificationPermission.denied;
    }
    return NotificationPermission.denied;
  }

  @override
  Future<NotificationPermission> requestPermission() async {
    if (Platform.isAndroid) {
      // Android 13+: runtime prompt (not shown again after repeated
      // denials). Older versions: notifications are on unless blocked.
      await _android?.requestNotificationsPermission();
      return permission();
    }
    if (Platform.isIOS) {
      final granted = await _ios?.requestPermissions(
          alert: true, badge: false, sound: true);
      return granted == true
          ? NotificationPermission.granted
          : NotificationPermission.denied;
    }
    return NotificationPermission.denied;
  }

  NotificationDetails _details(PlannedNotification n) => NotificationDetails(
        android: AndroidNotificationDetails(
          n.kind.channelId,
          n.kind.channelName,
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
          // The text is generic; still keep the full message off the lock
          // screen.
          visibility: NotificationVisibility.private,
        ),
        iOS: const DarwinNotificationDetails(),
      );

  @override
  Future<void> schedule(PlannedNotification n) => _plugin.zonedSchedule(
        n.id,
        n.kind.title,
        n.kind.body,
        n.when,
        _details(n),
        payload: n.payload,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        matchDateTimeComponents:
            n.repeat == ReminderRepeat.daily ? DateTimeComponents.time : null,
      );

  @override
  Future<void> cancel(int id) => _plugin.cancel(id);

  @override
  Future<Set<int>> pendingIds() async =>
      {for (final r in await _plugin.pendingNotificationRequests()) r.id};

  @override
  Future<void> openSettings() =>
      AppSettings.openAppSettings(type: AppSettingsType.notification);
}

/// App start: sets up the plugin and routes taps (also the tap that
/// launched the app) to [NotificationRouter].
abstract final class NotificationBootstrap {
  static Future<void> initialize() async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return;
    try {
      tzdata.initializeTimeZones();
      final plugin = FlutterLocalNotificationsPlugin();
      await plugin.initialize(
        const InitializationSettings(
          android:
              AndroidInitializationSettings('@drawable/ic_stat_smartclothes'),
          // Ask only when the user switches a reminder on.
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
        ),
        onDidReceiveNotificationResponse: (response) =>
            NotificationRouter.instance.deliver(response.payload),
      );
      NotificationController.defaultScheduler =
          PluginNotificationScheduler(plugin);
      final launch = await plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp == true) {
        NotificationRouter.instance
            .deliver(launch!.notificationResponse?.payload);
      }
    } catch (error) {
      // The app works without reminders.
      // Only the error type: platform messages may carry device details.
      debugPrint('Bildirimler başlatılamadı (${error.runtimeType}).');
    }
  }
}
