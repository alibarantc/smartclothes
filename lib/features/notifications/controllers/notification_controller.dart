import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/features/notifications/models/notification_settings.dart';
import 'package:smartclothes/features/notifications/models/reminder_kind.dart';
import 'package:smartclothes/features/notifications/services/notification_scheduler.dart';
import 'package:smartclothes/features/notifications/services/reminder_data_source.dart';
import 'package:smartclothes/features/notifications/services/reminder_planner.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

enum ReminderState { off, scheduled, waitingForPermission, skipped, error }

/// What is known about one reminder after the last planning run.
class ReminderStatus {
  const ReminderStatus(this.state, {this.message, this.nextAt, this.checkedAt});

  static const ReminderStatus off = ReminderStatus(ReminderState.off);

  final ReminderState state;
  final String? message;
  final tz.TZDateTime? nextAt;

  /// When the data behind it (dirty garments, wear history) was verified.
  final DateTime? checkedAt;
}

/// Plans the account's local reminders.
///
/// Re-planning happens when the app starts, comes back to the foreground,
/// the session changes, a setting changes, and when laundry or wear data
/// changes in the app. Laundry and unused reminders are one-off requests:
/// while the app is closed their data cannot be checked, so they are never
/// repeated indefinitely.
class NotificationController extends ChangeNotifier {
  NotificationController({
    NotificationScheduler? scheduler,
    ReminderDataSource Function()? dataSource,
    DateTime Function()? clock,
  })  : scheduler = scheduler ?? const NoopNotificationScheduler(),
        _dataSource = dataSource ?? RepositoryReminderDataSource.new,
        _clock = clock ?? DateTime.now;

  static NotificationController? _instance;

  /// Uses the plugin once `NotificationBootstrap.initialize` ran (app
  /// start); otherwise a no-op scheduler (tests, unsupported platforms).
  static NotificationController get instance =>
      _instance ??= NotificationController(scheduler: defaultScheduler);

  @visibleForTesting
  static set instance(NotificationController controller) =>
      _instance = controller;

  /// Set by the bootstrap after the plugin is ready.
  static NotificationScheduler? defaultScheduler;

  final NotificationScheduler scheduler;
  final ReminderDataSource Function() _dataSource;
  final DateTime Function() _clock;

  static const String lastOwnerKey = 'smartclothes.notifications.lastOwner';

  static String settingsKey(String ownerId) =>
      'smartclothes.notifications.v1.${Uri.encodeComponent(ownerId)}';

  String? _ownerId;
  bool _sessionKnown = false;
  int _generation = 0;
  NotificationSettings _settings = const NotificationSettings();
  NotificationPermission? _permission;
  String? _timeZone;
  bool _busy = false;
  bool _disposed = false;
  Future<void> _queue = Future<void>.value();
  final Map<ReminderKind, ReminderStatus> _status = {
    for (final kind in ReminderKind.values) kind: ReminderStatus.off,
  };

  String? get ownerId => _ownerId;
  NotificationSettings get settings => _settings;
  NotificationPermission? get permission => _permission;
  String? get timeZone => _timeZone;
  bool get isBusy => _busy;
  ReminderStatus statusOf(ReminderKind kind) => _status[kind]!;

  static bool _tzReady = false;

  static void _ensureTimeZones() {
    if (_tzReady) return;
    tzdata.initializeTimeZones();
    _tzReady = true;
  }

  // Session -------------------------------------------------------------------

  /// Called whenever the signed-in identity is known ('demo', a UID, or
  /// `null` when signed out). A different account first cancels every
  /// pending reminder, including ones left by an earlier app run.
  Future<void> setSession(String? ownerId) {
    if (_sessionKnown && ownerId == _ownerId) return Future<void>.value();
    _sessionKnown = true;
    final generation = ++_generation;
    _ownerId = ownerId;
    _settings = const NotificationSettings();
    for (final kind in ReminderKind.values) {
      _status[kind] = ReminderStatus.off;
    }
    _notify();
    return _enqueue(() async {
      final prefs = await SharedPreferences.getInstance();
      final previous = prefs.getString(lastOwnerKey);
      if (previous != ownerId) {
        await _cancelAll();
        if (ownerId == null) {
          await prefs.remove(lastOwnerKey);
        } else {
          await prefs.setString(lastOwnerKey, ownerId);
        }
      }
      if (ownerId == null || generation != _generation) return;
      _settings = _readSettings(prefs, ownerId);
      _notify();
      await _plan(generation);
    });
  }

  NotificationSettings _readSettings(SharedPreferences prefs, String owner) {
    final raw = prefs.getString(settingsKey(owner));
    if (raw == null) return const NotificationSettings();
    try {
      return NotificationSettings.fromJson(jsonDecode(raw));
    } on FormatException {
      return const NotificationSettings();
    }
  }

  // Triggers ------------------------------------------------------------------

  /// App start / back in the foreground (e.g. from the system settings):
  /// permission, time zone and data are read again.
  Future<void> refresh() {
    if (_ownerId == null) return Future<void>.value();
    final generation = ++_generation;
    return _enqueue(() => _plan(generation));
  }

  Timer? _debounce;

  /// Laundry or wear data changed somewhere in the app.
  void dataChanged() {
    if (_ownerId == null ||
        !(_settings.laundryEnabled || _settings.unusedEnabled)) {
      return;
    }
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), refresh);
  }

  /// Saves [next]; when it switches a reminder on, asks for the permission
  /// first. Returns the permission state after the change.
  Future<NotificationPermission?> update(NotificationSettings next) async {
    final owner = _ownerId;
    if (owner == null) return _permission;
    final enabling = (next.dailyEnabled && !_settings.dailyEnabled) ||
        (next.laundryEnabled && !_settings.laundryEnabled) ||
        (next.unusedEnabled && !_settings.unusedEnabled);
    _settings = next;
    _notify();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(settingsKey(owner), jsonEncode(next.toJson()));
    if (enabling && _permission != NotificationPermission.granted) {
      try {
        _permission = await scheduler.requestPermission();
      } catch (_) {
        _permission = NotificationPermission.denied;
      }
      _notify();
    }
    await refresh();
    return _permission;
  }

  Future<void> openSystemSettings() => scheduler.openSettings();

  // Planning ------------------------------------------------------------------

  Future<void> _enqueue(Future<void> Function() action) {
    final next = _queue.then((_) => action());
    _queue = next.catchError((Object _) {});
    return next;
  }

  Future<void> _cancelAll() async {
    for (final kind in ReminderKind.values) {
      try {
        await scheduler.cancel(kind.id);
      } catch (_) {}
    }
  }

  Future<void> _plan(int generation) async {
    final owner = _ownerId;
    if (owner == null) return;
    _busy = true;
    _notify();
    try {
      _ensureTimeZones();
      final zoneName = await scheduler.localTimeZoneName();
      final permission = await scheduler.permission();
      if (generation != _generation) return;
      tz.Location location;
      try {
        location = tz.getLocation(zoneName);
      } catch (_) {
        location = tz.UTC;
      }
      _timeZone = location.name;
      _permission = permission;
      final s = _settings;
      final now = _clock();
      for (final kind in ReminderKind.values) {
        if (generation != _generation) return;
        final enabled = switch (kind) {
          ReminderKind.dailyOutfit => s.dailyEnabled,
          ReminderKind.laundry => s.laundryEnabled,
          ReminderKind.unusedGarments => s.unusedEnabled,
        };
        if (!enabled) {
          await scheduler.cancel(kind.id);
          _status[kind] = ReminderStatus.off;
          continue;
        }
        if (permission != NotificationPermission.granted) {
          await scheduler.cancel(kind.id);
          _status[kind] = const ReminderStatus(
              ReminderState.waitingForPermission,
              message: 'Bildirim izni kapalı; hatırlatma planlanmadı.');
          continue;
        }
        _status[kind] = await _planOne(kind, owner, location, now, generation);
      }
    } catch (_) {
      if (generation == _generation) {
        for (final kind in ReminderKind.values) {
          if (_status[kind]!.state == ReminderState.scheduled) continue;
          if (_status[kind]!.state == ReminderState.off) continue;
          _status[kind] = const ReminderStatus(ReminderState.error,
              message: 'Hatırlatma planlanamadı; uygulama açıldığında '
                  'yeniden denenecek.');
        }
      }
    } finally {
      if (generation == _generation) {
        _busy = false;
        _notify();
      }
    }
  }

  Future<ReminderStatus> _planOne(ReminderKind kind, String owner,
      tz.Location location, DateTime now, int generation) async {
    final s = _settings;
    final payload = payloadFor(kind, owner);
    switch (kind) {
      case ReminderKind.dailyOutfit:
        final when = ReminderPlanner.nextDaily(location, now, s.dailyTime);
        await scheduler.schedule(PlannedNotification(
            kind: kind,
            when: when,
            repeat: ReminderRepeat.daily,
            payload: payload));
        return ReminderStatus(ReminderState.scheduled, nextAt: when);
      case ReminderKind.laundry:
        int dirty;
        try {
          dirty = await _dataSource().dirtyCount(owner);
        } catch (_) {
          if (generation == _generation) await scheduler.cancel(kind.id);
          return const ReminderStatus(ReminderState.error,
              message: 'Kirli kayıtlar okunamadı; hatırlatma planlanmadı. '
                  'Uygulama açıldığında yeniden denenecek.');
        }
        if (generation != _generation) return _status[kind]!;
        if (dirty == 0) {
          await scheduler.cancel(kind.id);
          return ReminderStatus(ReminderState.skipped,
              message: 'Kirli parça yok; hatırlatma gerekmiyor.',
              checkedAt: now);
        }
        final when = ReminderPlanner.nextWeekly(
            location, now, s.laundryWeekday, s.laundryTime);
        await scheduler.schedule(PlannedNotification(
            kind: kind,
            when: when,
            repeat: ReminderRepeat.once,
            payload: payload));
        return ReminderStatus(ReminderState.scheduled,
            nextAt: when,
            checkedAt: now,
            message: '$dirty kirli parça bulundu.');
      case ReminderKind.unusedGarments:
        UnusedCheck check;
        try {
          check = await _dataSource().unusedGarments(owner, now);
        } catch (_) {
          if (generation == _generation) await scheduler.cancel(kind.id);
          return const ReminderStatus(ReminderState.error,
              message: 'Kullanım geçmişi okunamadı; hatırlatma planlanmadı.');
        }
        if (generation != _generation) return _status[kind]!;
        if (!check.sufficient) {
          await scheduler.cancel(kind.id);
          return ReminderStatus(ReminderState.skipped,
              message: check.reason, checkedAt: now);
        }
        if (check.unusedCount == 0) {
          await scheduler.cancel(kind.id);
          return ReminderStatus(ReminderState.skipped,
              message: 'Son 30 günde tüm parçalarını giymişsin.',
              checkedAt: now);
        }
        final when = ReminderPlanner.nextWeekly(
            location, now, s.unusedWeekday, s.unusedTime);
        await scheduler.schedule(PlannedNotification(
            kind: kind,
            when: when,
            repeat: ReminderRepeat.once,
            payload: payload));
        return ReminderStatus(ReminderState.scheduled,
            nextAt: when,
            checkedAt: now,
            message: '${check.unusedCount} parça 30 gündür giyilmedi.');
    }
  }

  // Notifications ---------------------------------------------------------------

  bool _notifyScheduled = false;

  void _notify() {
    if (_disposed) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      if (_notifyScheduled) return;
      _notifyScheduled = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _notifyScheduled = false;
        if (!_disposed) notifyListeners();
      });
      return;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _debounce?.cancel();
    super.dispose();
  }
}
