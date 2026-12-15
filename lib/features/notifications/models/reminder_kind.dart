/// The three local reminders. IDs are stable: scheduling the same kind
/// again replaces the earlier request instead of adding a second one.
enum ReminderKind {
  dailyOutfit(
    id: 1901,
    channelId: 'daily_outfit',
    channelName: 'Günlük kombin hatırlatması',
    title: 'SmartClothes',
    // Generic on purpose: no garment names, place or account details on
    // the lock screen. Weather is evaluated in the app when it opens.
    body: 'Bugünkü kombin önerine göz at.',
  ),
  laundry(
    id: 1902,
    channelId: 'laundry',
    channelName: 'Çamaşır hatırlatması',
    title: 'SmartClothes',
    body: 'Yıkanmayı bekleyen kıyafetlerin var. Çamaşır zamanı olabilir.',
  ),
  unusedGarments(
    id: 1903,
    channelId: 'unused_garments',
    channelName: 'Kullanılmayan parçalar',
    title: 'SmartClothes',
    body: 'Bir süredir giymediğin parçalar var. Bu hafta onlara bir şans ver.',
  );

  const ReminderKind({
    required this.id,
    required this.channelId,
    required this.channelName,
    required this.title,
    required this.body,
  });

  final int id;
  final String channelId;
  final String channelName;
  final String title;
  final String body;

  String get label => channelName;

  static ReminderKind? byId(int id) {
    for (final kind in values) {
      if (kind.id == id) return kind;
    }
    return null;
  }
}

/// Where a tapped notification leads.
enum NotificationTarget { outfits, dirtyLaundry, wardrobe }

extension ReminderTarget on ReminderKind {
  NotificationTarget get target => switch (this) {
        ReminderKind.dailyOutfit => NotificationTarget.outfits,
        ReminderKind.laundry => NotificationTarget.dirtyLaundry,
        ReminderKind.unusedGarments => NotificationTarget.wardrobe,
      };
}
