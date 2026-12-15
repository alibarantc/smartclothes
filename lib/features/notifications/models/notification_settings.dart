import 'package:flutter/foundation.dart';

/// Wall-clock time of day (device local time).
@immutable
class ReminderTime {
  const ReminderTime(this.hour, this.minute)
      : assert(hour >= 0 && hour < 24),
        assert(minute >= 0 && minute < 60);

  final int hour;
  final int minute;

  String get label =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  int get _minutes => hour * 60 + minute;

  static ReminderTime? tryParse(Object? value) {
    if (value is! int || value < 0 || value >= 24 * 60) return null;
    return ReminderTime(value ~/ 60, value % 60);
  }

  @override
  bool operator ==(Object other) =>
      other is ReminderTime && other.hour == hour && other.minute == minute;

  @override
  int get hashCode => _minutes;

  int toJson() => _minutes;
}

/// Turkish weekday names, Monday = 1 (as [DateTime.weekday]).
const List<String> turkishWeekdays = [
  'Pazartesi',
  'Salı',
  'Çarşamba',
  'Perşembe',
  'Cuma',
  'Cumartesi',
  'Pazar',
];

String weekdayLabel(int weekday) => turkishWeekdays[weekday - 1];

/// Per-account reminder choices, stored on the device. Everything starts
/// switched off.
@immutable
class NotificationSettings {
  const NotificationSettings({
    this.dailyEnabled = false,
    this.dailyTime = const ReminderTime(8, 0),
    this.laundryEnabled = false,
    this.laundryWeekday = DateTime.saturday,
    this.laundryTime = const ReminderTime(10, 0),
    this.unusedEnabled = false,
    this.unusedWeekday = DateTime.sunday,
    this.unusedTime = const ReminderTime(18, 0),
  })  : assert(laundryWeekday >= 1 && laundryWeekday <= 7),
        assert(unusedWeekday >= 1 && unusedWeekday <= 7);

  final bool dailyEnabled;
  final ReminderTime dailyTime;
  final bool laundryEnabled;
  final int laundryWeekday;
  final ReminderTime laundryTime;
  final bool unusedEnabled;
  final int unusedWeekday;
  final ReminderTime unusedTime;

  bool get anyEnabled => dailyEnabled || laundryEnabled || unusedEnabled;

  NotificationSettings copyWith({
    bool? dailyEnabled,
    ReminderTime? dailyTime,
    bool? laundryEnabled,
    int? laundryWeekday,
    ReminderTime? laundryTime,
    bool? unusedEnabled,
    int? unusedWeekday,
    ReminderTime? unusedTime,
  }) =>
      NotificationSettings(
        dailyEnabled: dailyEnabled ?? this.dailyEnabled,
        dailyTime: dailyTime ?? this.dailyTime,
        laundryEnabled: laundryEnabled ?? this.laundryEnabled,
        laundryWeekday: laundryWeekday ?? this.laundryWeekday,
        laundryTime: laundryTime ?? this.laundryTime,
        unusedEnabled: unusedEnabled ?? this.unusedEnabled,
        unusedWeekday: unusedWeekday ?? this.unusedWeekday,
        unusedTime: unusedTime ?? this.unusedTime,
      );

  Map<String, Object> toJson() => {
        'dailyEnabled': dailyEnabled,
        'dailyTime': dailyTime.toJson(),
        'laundryEnabled': laundryEnabled,
        'laundryWeekday': laundryWeekday,
        'laundryTime': laundryTime.toJson(),
        'unusedEnabled': unusedEnabled,
        'unusedWeekday': unusedWeekday,
        'unusedTime': unusedTime.toJson(),
      };

  /// Unknown or broken values fall back to the (off) defaults.
  static NotificationSettings fromJson(Object? json) {
    if (json is! Map) return const NotificationSettings();
    const d = NotificationSettings();
    bool flag(String key) => json[key] == true;
    int day(String key, int fallback) {
      final value = json[key];
      return value is int && value >= 1 && value <= 7 ? value : fallback;
    }

    return NotificationSettings(
      dailyEnabled: flag('dailyEnabled'),
      dailyTime: ReminderTime.tryParse(json['dailyTime']) ?? d.dailyTime,
      laundryEnabled: flag('laundryEnabled'),
      laundryWeekday: day('laundryWeekday', d.laundryWeekday),
      laundryTime: ReminderTime.tryParse(json['laundryTime']) ?? d.laundryTime,
      unusedEnabled: flag('unusedEnabled'),
      unusedWeekday: day('unusedWeekday', d.unusedWeekday),
      unusedTime: ReminderTime.tryParse(json['unusedTime']) ?? d.unusedTime,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is NotificationSettings && mapEquals(other.toJson(), toJson());

  @override
  int get hashCode => Object.hashAll(toJson().values);
}
