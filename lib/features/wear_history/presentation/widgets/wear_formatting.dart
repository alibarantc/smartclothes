import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wear_history/models/wear_history_entry.dart';

const List<String> turkishMonths = [
  'Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran', //
  'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık',
];

/// Monday first, as in Turkish calendars.
const List<String> turkishWeekdaysShort = [
  'Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz', //
];

const List<String> turkishWeekdays = [
  'Pazartesi',
  'Salı',
  'Çarşamba',
  'Perşembe',
  'Cuma',
  'Cumartesi',
  'Pazar',
];

DateTime dateOnly(DateTime local) =>
    DateTime(local.year, local.month, local.day);

/// `13 Aralık 2026`
String formatLongDate(DateTime date) =>
    '${date.day} ${turkishMonths[date.month - 1]} ${date.year}';

/// `Aralık 2026`
String formatMonth(DateTime date) =>
    '${turkishMonths[date.month - 1]} ${date.year}';

/// "Bugün", "Dün" or `13 Aralık 2026, Pazar` for a stored local date.
String formatDayLabel(String localDate, DateTime now) {
  final day = parseLocalDate(localDate);
  if (day == null) return localDate;
  final today = dateOnly(now.toLocal());
  final diff = DateTime.utc(today.year, today.month, today.day)
      .difference(DateTime.utc(day.year, day.month, day.day))
      .inDays;
  if (diff == 0) return 'Bugün';
  if (diff == 1) return 'Dün';
  return '${formatLongDate(day)}, ${turkishWeekdays[day.weekday - 1]}';
}

/// "bugün", "dün", "5 gün önce", "3 ay önce"…
String formatDaysAgo(int days) {
  if (days <= 0) return 'bugün';
  if (days == 1) return 'dün';
  if (days < 30) return '$days gün önce';
  if (days < 365) return '${days ~/ 30} ay önce';
  return '${days ~/ 365} yıl önce';
}

/// A garment for photo/placeholder widgets built from a history snapshot.
/// Only the stored storage reference is used; nothing is downloaded again.
ClothingItem snapshotAsItem(GarmentSnapshot snapshot, String ownerId) =>
    ClothingItem(
      id: snapshot.clothingItemId,
      ownerId: ownerId,
      name: snapshot.name,
      category: snapshot.category,
      color: snapshot.color,
      photoPath: snapshot.photoReference,
      createdAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
