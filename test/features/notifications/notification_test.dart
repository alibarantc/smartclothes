import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/core/navigation/main_navigation_screen.dart';
import 'package:smartclothes/features/auth/services/auth_service.dart';
import 'package:smartclothes/features/notifications/controllers/notification_controller.dart';
import 'package:smartclothes/features/notifications/models/notification_settings.dart';
import 'package:smartclothes/features/notifications/models/reminder_kind.dart';
import 'package:smartclothes/features/notifications/presentation/notification_settings_screen.dart';
import 'package:smartclothes/features/notifications/services/notification_router.dart';
import 'package:smartclothes/features/notifications/services/notification_scheduler.dart';
import 'package:smartclothes/features/notifications/services/reminder_data_source.dart';
import 'package:smartclothes/features/notifications/services/reminder_planner.dart';
import 'package:smartclothes/features/outfits/presentation/outfits_screen.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/presentation/wardrobe_screen.dart';
import 'package:smartclothes/features/wardrobe/repositories/local_wardrobe_repository.dart';
import 'package:smartclothes/features/wear_history/models/wear_history_entry.dart';
import 'package:smartclothes/features/wear_history/repositories/wear_history_repository.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// Records requests like the OS would: one pending request per ID.
class FakeScheduler implements NotificationScheduler {
  FakeScheduler({
    this.zone = 'Europe/Istanbul',
    this.current = NotificationPermission.notDetermined,
    this.answer = NotificationPermission.granted,
  });

  String zone;
  NotificationPermission current;

  /// What the OS prompt returns.
  NotificationPermission answer;
  final Map<int, PlannedNotification> pending = {};
  int scheduleCalls = 0;
  int requests = 0;
  int settingsOpened = 0;

  @override
  Future<String> localTimeZoneName() async => zone;

  @override
  Future<NotificationPermission> permission() async => current;

  @override
  Future<NotificationPermission> requestPermission() async {
    requests++;
    current = answer;
    return current;
  }

  @override
  Future<void> schedule(PlannedNotification n) async {
    scheduleCalls++;
    pending[n.id] = n;
  }

  @override
  Future<void> cancel(int id) async => pending.remove(id);

  @override
  Future<Set<int>> pendingIds() async => pending.keys.toSet();

  @override
  Future<void> openSettings() async => settingsOpened++;
}

class FakeData implements ReminderDataSource {
  int dirty = 0;
  UnusedCheck unused =
      const UnusedCheck.insufficient('Kullanım geçmişin 30 günden kısa.');
  bool fail = false;
  final Set<String> owners = {};

  @override
  Future<int> dirtyCount(String ownerId) async {
    owners.add(ownerId);
    if (fail) throw StateError('offline');
    return dirty;
  }

  @override
  Future<UnusedCheck> unusedGarments(String ownerId, DateTime now) async {
    owners.add(ownerId);
    if (fail) throw StateError('offline');
    return unused;
  }
}

class _FakeWear implements WearHistoryRepository {
  _FakeWear(this.recent, this.total);

  final List<WearHistoryEntry> recent;
  final int total;
  String? from;

  @override
  Future<List<WearHistoryEntry>> getWearHistoryByDate(String ownerId,
      {required String fromLocalDate, required String toLocalDate}) async {
    from = fromLocalDate;
    return recent;
  }

  @override
  Future<int> countWearEntries(String ownerId) async => total;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

ClothingItem garment(String id,
        {LaundryStatus status = LaundryStatus.clean, DateTime? created}) =>
    ClothingItem(
      id: id,
      ownerId: 'demo',
      name: 'Parça $id',
      category: ClothingCategory.tops,
      color: 'siyah',
      laundryStatus: status,
      createdAt: created ?? DateTime.utc(2026, 1, 1),
      updatedAt: created ?? DateTime.utc(2026, 1, 1),
    );

WearHistoryEntry wear(String id, List<String> garmentIds, DateTime day) =>
    WearHistoryEntry(
      id: id,
      ownerId: 'demo',
      outfitName: 'Kombin',
      garmentSnapshots: [
        for (final g in garmentIds)
          GarmentSnapshot(
              clothingItemId: g,
              name: g,
              category: ClothingCategory.tops,
              color: 'siyah'),
      ],
      wornAt: day.toUtc(),
      localDate: localDateOf(day),
      timeZoneOffsetMinutes: 180,
      source:
          garmentIds.length == 1 ? WearSource.singleItem : WearSource.manual,
      createdAt: day.toUtc(),
      updatedAt: day.toUtc(),
    );

void main() {
  setUpAll(tzdata.initializeTimeZones);

  group('next reminder time', () {
    test('daily: later today, otherwise tomorrow (local wall clock)', () {
      final ist = tz.getLocation('Europe/Istanbul');
      final now = tz.TZDateTime(ist, 2026, 12, 14, 7, 30);
      expect(ReminderPlanner.nextDaily(ist, now, const ReminderTime(8, 0)),
          tz.TZDateTime(ist, 2026, 12, 14, 8));
      final later = tz.TZDateTime(ist, 2026, 12, 14, 8, 0);
      expect(ReminderPlanner.nextDaily(ist, later, const ReminderTime(8, 0)),
          tz.TZDateTime(ist, 2026, 12, 15, 8));
      final yearEnd = tz.TZDateTime(ist, 2026, 12, 31, 23, 0);
      expect(ReminderPlanner.nextDaily(ist, yearEnd, const ReminderTime(8, 0)),
          tz.TZDateTime(ist, 2027, 1, 1, 8));
    });

    test('weekly: the chosen weekday, next week when it already passed', () {
      final ist = tz.getLocation('Europe/Istanbul');
      // Monday 14 Dec 2026.
      final now = tz.TZDateTime(ist, 2026, 12, 14, 12);
      final sat = ReminderPlanner.nextWeekly(
          ist, now, DateTime.saturday, const ReminderTime(10, 0));
      expect(sat, tz.TZDateTime(ist, 2026, 12, 19, 10));
      final monEarlier = ReminderPlanner.nextWeekly(
          ist, now, DateTime.monday, const ReminderTime(9, 0));
      expect(monEarlier, tz.TZDateTime(ist, 2026, 12, 21, 9));
      final monLater = ReminderPlanner.nextWeekly(
          ist, now, DateTime.monday, const ReminderTime(18, 0));
      expect(monLater, tz.TZDateTime(ist, 2026, 12, 14, 18));
    });

    test('daylight saving: the wall-clock hour stays, the offset changes', () {
      final berlin = tz.getLocation('Europe/Berlin');
      // Night before the spring change (29 Mar 2026, 02:00 → 03:00).
      final before = tz.TZDateTime(berlin, 2026, 3, 28, 21);
      final next =
          ReminderPlanner.nextDaily(berlin, before, const ReminderTime(8, 0));
      expect(next.hour, 8);
      expect(next.day, 29);
      expect(next.timeZoneOffset, const Duration(hours: 2));
      expect(before.timeZoneOffset, const Duration(hours: 1));
      // Autumn change (25 Oct 2026).
      final autumn = tz.TZDateTime(berlin, 2026, 10, 24, 21);
      final afterBack =
          ReminderPlanner.nextDaily(berlin, autumn, const ReminderTime(8, 0));
      expect(afterBack.hour, 8);
      expect(afterBack.timeZoneOffset, const Duration(hours: 1));
      // A time inside the skipped hour still lands on that day.
      final gap =
          ReminderPlanner.nextDaily(berlin, before, const ReminderTime(2, 30));
      expect(gap.day, 29);
      expect(gap.isAfter(before), isTrue);
    });
  });

  group('settings and payloads', () {
    test('everything is off by default; storage round-trips', () {
      const d = NotificationSettings();
      expect(d.anyEnabled, isFalse);
      final s = d.copyWith(
          dailyEnabled: true,
          dailyTime: const ReminderTime(7, 45),
          laundryWeekday: DateTime.wednesday);
      expect(
          NotificationSettings.fromJson(jsonDecode(jsonEncode(s.toJson()))), s);
      expect(NotificationSettings.fromJson({'dailyTime': 9999}).dailyTime,
          d.dailyTime);
      expect(NotificationSettings.fromJson('broken'), d);
    });

    test('payload carries no account ID; foreign taps are dropped', () {
      final payload = payloadFor(ReminderKind.laundry, 'uid-alice-123');
      expect(payload, isNot(contains('uid-alice')));
      final router = NotificationRouter(clock: () => DateTime(2026, 12, 14));
      router.deliver(payload);
      expect(router.takeFor('uid-bob'), isNull);
      expect(router.pending, isNull);
      router.deliver(payload);
      expect(router.takeFor('uid-alice-123'), NotificationTarget.dirtyLaundry);
      router.deliver('not json');
      router.deliver(jsonEncode({'v': 1, 'k': 42, 'o': 'x'}));
      expect(router.pending, isNull);
    });

    test('a tap that waited too long is ignored', () {
      var now = DateTime(2026, 12, 14, 8);
      final router = NotificationRouter(clock: () => now);
      router.deliver(payloadFor(ReminderKind.dailyOutfit, 'demo'));
      now = now.add(const Duration(hours: 2));
      expect(router.takeFor('demo'), isNull);
    });

    test('notification texts never contain personal details', () {
      for (final kind in ReminderKind.values) {
        expect(kind.body, isNot(contains(RegExp(r'\d'))));
        expect(kind.title, 'SmartClothes');
      }
      expect(ReminderKind.values.map((k) => k.id).toSet().length, 3);
    });
  });

  group('NotificationController', () {
    late FakeScheduler os;
    late FakeData data;
    var now = DateTime.utc(2026, 12, 14, 9); // Mon 12:00 in Istanbul

    NotificationController build() => NotificationController(
          scheduler: os,
          dataSource: () => data,
          clock: () => now,
        );

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      os = FakeScheduler();
      data = FakeData();
      now = DateTime.utc(2026, 12, 14, 9);
    });

    test('nothing is scheduled or asked until a reminder is switched on',
        () async {
      final c = build();
      await c.setSession('demo');
      expect(os.pending, isEmpty);
      expect(os.requests, 0);
      final result = await c.update(c.settings.copyWith(dailyEnabled: true));
      expect(result, NotificationPermission.granted);
      expect(os.requests, 1);
      final daily = os.pending[ReminderKind.dailyOutfit.id]!;
      expect(daily.repeat, ReminderRepeat.daily);
      expect(daily.when.location.name, 'Europe/Istanbul');
      expect(daily.when.hour, 8);
      expect(daily.when.day, 15);
      expect(
          c.statusOf(ReminderKind.dailyOutfit).state, ReminderState.scheduled);
    });

    test('saving the same setting again keeps one request', () async {
      final c = build();
      await c.setSession('demo');
      final on = c.settings.copyWith(dailyEnabled: true);
      await c.update(on);
      await c.update(on);
      await c.refresh();
      expect(os.pending.keys, [ReminderKind.dailyOutfit.id]);
    });

    test('changing the time replaces the plan', () async {
      final c = build();
      await c.setSession('demo');
      await c.update(c.settings.copyWith(dailyEnabled: true));
      await c
          .update(c.settings.copyWith(dailyTime: const ReminderTime(21, 30)));
      final daily = os.pending[ReminderKind.dailyOutfit.id]!;
      expect(os.pending, hasLength(1));
      expect((daily.when.hour, daily.when.minute), (21, 30));
      expect(daily.when.day, 14);
    });

    test('denied permission: nothing planned; granted later → planned',
        () async {
      os.answer = NotificationPermission.denied;
      final c = build();
      await c.setSession('demo');
      final result = await c.update(c.settings.copyWith(dailyEnabled: true));
      expect(result, NotificationPermission.denied);
      expect(os.pending, isEmpty);
      expect(c.settings.dailyEnabled, isTrue);
      expect(c.statusOf(ReminderKind.dailyOutfit).state,
          ReminderState.waitingForPermission);
      // The user enables it in the system settings and comes back.
      os.current = NotificationPermission.granted;
      await c.refresh();
      expect(os.pending.keys, [ReminderKind.dailyOutfit.id]);
      // Revoked again → cancelled on the next resume.
      os.current = NotificationPermission.denied;
      await c.refresh();
      expect(os.pending, isEmpty);
    });

    test('switching one kind off cancels only that kind', () async {
      data.dirty = 2;
      final c = build();
      await c.setSession('demo');
      await c.update(
          c.settings.copyWith(dailyEnabled: true, laundryEnabled: true));
      expect(os.pending.keys.toSet(),
          {ReminderKind.dailyOutfit.id, ReminderKind.laundry.id});
      await c.update(c.settings.copyWith(dailyEnabled: false));
      expect(os.pending.keys, [ReminderKind.laundry.id]);
    });

    test('laundry: one-off on the chosen day, only with dirty garments',
        () async {
      data.dirty = 3;
      final c = build();
      await c.setSession('demo');
      await c.update(c.settings.copyWith(
          laundryEnabled: true,
          laundryWeekday: DateTime.saturday,
          laundryTime: const ReminderTime(10, 0)));
      final laundry = os.pending[ReminderKind.laundry.id]!;
      expect(laundry.repeat, ReminderRepeat.once);
      expect(laundry.when.weekday, DateTime.saturday);
      expect(laundry.when.day, 19);
      // Everything washed → the pending reminder is cancelled.
      data.dirty = 0;
      await c.refresh();
      expect(os.pending, isEmpty);
      expect(c.statusOf(ReminderKind.laundry).state, ReminderState.skipped);
      // Unreadable data → nothing is guessed.
      data.dirty = 4;
      data.fail = true;
      await c.refresh();
      expect(os.pending, isEmpty);
      expect(c.statusOf(ReminderKind.laundry).state, ReminderState.error);
    });

    test('unused: skipped with insufficient history, planned with enough',
        () async {
      final c = build();
      await c.setSession('demo');
      await c.update(c.settings.copyWith(unusedEnabled: true));
      expect(os.pending, isEmpty);
      expect(
          c.statusOf(ReminderKind.unusedGarments).state, ReminderState.skipped);
      data.unused = const UnusedCheck(sufficient: true, unusedCount: 0);
      await c.refresh();
      expect(os.pending, isEmpty);
      data.unused = const UnusedCheck(sufficient: true, unusedCount: 4);
      await c.refresh();
      final unused = os.pending[ReminderKind.unusedGarments.id]!;
      expect(unused.repeat, ReminderRepeat.once);
      expect(unused.when.weekday, DateTime.sunday);
    });

    test('time zone change re-plans in the new zone', () async {
      final c = build();
      await c.setSession('demo');
      await c.update(c.settings.copyWith(dailyEnabled: true));
      expect(os.pending.values.single.when.location.name, 'Europe/Istanbul');
      os.zone = 'America/New_York';
      await c.refresh();
      final daily = os.pending.values.single;
      expect(daily.when.location.name, 'America/New_York');
      expect(daily.when.hour, 8);
      expect(c.timeZone, 'America/New_York');
      // Unknown zone names fall back to UTC instead of failing.
      os.zone = 'Mars/Base';
      await c.refresh();
      expect(os.pending.values.single.when.location.name, 'UTC');
    });

    test('account switch cancels the previous account, settings are separate',
        () async {
      data.dirty = 1;
      final c = build();
      await c.setSession('alice');
      await c.update(
          c.settings.copyWith(dailyEnabled: true, laundryEnabled: true));
      expect(os.pending, hasLength(2));
      await c.setSession('bob');
      expect(os.pending, isEmpty);
      expect(c.settings.anyEnabled, isFalse);
      await c.setSession('demo');
      expect(c.settings.anyEnabled, isFalse);
      await c.setSession(null);
      expect(os.pending, isEmpty);
      // Alice's choices are kept on the device and come back.
      await c.setSession('alice');
      expect(c.settings.dailyEnabled, isTrue);
      expect(os.pending, hasLength(2));
      final payload = os.pending.values.first.payload;
      expect(payload, contains(ownerTag('alice')));
    });

    test('pending reminders of an earlier app run are cancelled on sign-out',
        () async {
      SharedPreferences.setMockInitialValues(
          {NotificationController.lastOwnerKey: 'alice'});
      os.pending[ReminderKind.dailyOutfit.id] = PlannedNotification(
        kind: ReminderKind.dailyOutfit,
        when: tz.TZDateTime.now(tz.UTC),
        repeat: ReminderRepeat.daily,
        payload: '',
      );
      final c = build();
      await c.setSession(null);
      expect(os.pending, isEmpty);
    });

    test('a stale planning run never schedules for the old account', () async {
      data.dirty = 1;
      final slow = _SlowData();
      final c = NotificationController(
          scheduler: os, dataSource: () => slow, clock: () => now);
      SharedPreferences.setMockInitialValues({
        NotificationController.settingsKey('alice'): jsonEncode(
            const NotificationSettings(laundryEnabled: true).toJson()),
      });
      os.current = NotificationPermission.granted;
      final first = c.setSession('alice');
      await Future<void>.delayed(Duration.zero);
      final second = c.setSession('bob');
      slow.release();
      await first;
      await second;
      expect(os.pending, isEmpty);
      expect(c.ownerId, 'bob');
    });
  });

  group('verified data', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));
    const wardrobe = LocalWardrobeRepository();
    final now = DateTime(2026, 12, 14, 12);

    RepositoryReminderDataSource source(_FakeWear wearRepo) =>
        RepositoryReminderDataSource(
            wardrobe: () => wardrobe, wearHistory: () => wearRepo);

    test('dirty garments are counted from the wardrobe', () async {
      await wardrobe.saveItem(garment('a', status: LaundryStatus.dirty));
      await wardrobe.saveItem(garment('b'));
      expect(await source(_FakeWear(const [], 0)).dirtyCount('demo'), 1);
    });

    test('history shorter than 30 days is insufficient', () async {
      await wardrobe.saveItem(garment('a'));
      final recent = [
        wear('w1', ['a'], now.subtract(const Duration(days: 3)))
      ];
      final none =
          await source(_FakeWear(const [], 0)).unusedGarments('demo', now);
      expect(none.sufficient, isFalse);
      final young =
          await source(_FakeWear(recent, 1)).unusedGarments('demo', now);
      expect(young.sufficient, isFalse);
      expect(young.hasUnused, isFalse);
    });

    test('long history: unworn existing garments count, new ones do not',
        () async {
      await wardrobe.saveItem(garment('worn'));
      await wardrobe.saveItem(garment('idle'));
      await wardrobe
          .saveItem(garment('new', created: DateTime.utc(2026, 12, 10)));
      final repo = _FakeWear([
        wear('w1', ['worn'], now.subtract(const Duration(days: 2)))
      ], 5);
      final check = await source(repo).unusedGarments('demo', now);
      expect(check.sufficient, isTrue);
      expect(check.unusedCount, 1); // only "idle"
      expect(repo.from, '2026-11-15');
    });

    test('an empty wardrobe is insufficient', () async {
      final check =
          await source(_FakeWear(const [], 3)).unusedGarments('demo', now);
      expect(check.sufficient, isFalse);
    });
  });

  group('screens', () {
    late FakeScheduler os;
    late FakeData data;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      AuthService.instance = AuthService();
      os = FakeScheduler();
      data = FakeData();
    });

    testWidgets('settings: all off; enabling asks; denied shows settings link',
        (tester) async {
      os.answer = NotificationPermission.denied;
      final c = NotificationController(
          scheduler: os,
          dataSource: () => data,
          clock: () => DateTime.utc(2026, 12, 14, 9));
      await tester.runAsync(() => c.setSession('demo'));
      await tester.pumpWidget(
          MaterialApp(home: NotificationSettingsScreen(controller: c)));
      await tester.pumpAndSettle();
      for (final kind in ReminderKind.values) {
        final tile = tester.widget<SwitchListTile>(
            find.byKey(ValueKey('notifications-switch-${kind.name}')));
        expect(tile.value, isFalse);
      }
      expect(find.byKey(const ValueKey('notifications-permission-info')),
          findsOneWidget);
      await tester
          .tap(find.byKey(const ValueKey('notifications-switch-dailyOutfit')));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(os.requests, 1);
      expect(find.byKey(const ValueKey('notifications-permission-denied')),
          findsOneWidget);
      expect(find.text('Bildirim izni kapalı; hatırlatma planlanmadı.'),
          findsOneWidget);
      await tester
          .tap(find.byKey(const ValueKey('notifications-open-settings')));
      expect(os.settingsOpened, 1);
      // Back from the system settings with the permission on.
      os.current = NotificationPermission.granted;
      await tester.runAsync(c.refresh);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('notifications-permission-denied')),
          findsNothing);
      expect(find.textContaining('Sonraki: 15.12.2026 Salı 08:00'),
          findsOneWidget);
    });

    testWidgets('settings: weekday and status for laundry', (tester) async {
      data.dirty = 2;
      os.current = NotificationPermission.granted;
      final c = NotificationController(
          scheduler: os,
          dataSource: () => data,
          clock: () => DateTime.utc(2026, 12, 14, 9));
      await tester.runAsync(() => c.setSession('demo'));
      await tester.pumpWidget(
          MaterialApp(home: NotificationSettingsScreen(controller: c)));
      await tester.pumpAndSettle();
      await tester
          .tap(find.byKey(const ValueKey('notifications-switch-laundry')));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('notifications-day-laundry')),
          findsOneWidget);
      expect(find.textContaining('Cumartesi 10:00'), findsOneWidget);
      expect(find.textContaining('2 kirli parça bulundu.'), findsOneWidget);
    });

    testWidgets('signed out: the screen explains why', (tester) async {
      final c = NotificationController(scheduler: os, dataSource: () => data);
      await tester.pumpWidget(
          MaterialApp(home: NotificationSettingsScreen(controller: c)));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('notifications-signed-out')),
          findsOneWidget);
    });

    testWidgets('tap routing: outfits tab, dirty filter, other account',
        (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      AuthService.instance.enterDemoMode();
      await tester.runAsync(() async {
        await const LocalWardrobeRepository()
            .saveItem(garment('d1', status: LaundryStatus.dirty));
        await const LocalWardrobeRepository().saveItem(garment('c1'));
      });
      final router = NotificationRouter();
      // A cold-start tap waits until the navigation exists.
      router.deliver(payloadFor(ReminderKind.dailyOutfit, 'demo'));
      await tester.pumpWidget(MaterialApp(
          home: MainNavigationScreen(router: router, ownerId: 'demo')));
      await tester.pumpAndSettle();
      final stack = find.byType(IndexedStack).first;
      expect(tester.widget<IndexedStack>(stack).index, 2);
      expect(router.pending, isNull);
      expect(find.byType(OutfitsScreen), findsOneWidget);

      // Laundry reminder while the app is open → wardrobe, dirty filter.
      router.deliver(payloadFor(ReminderKind.laundry, 'demo'));
      await tester.pumpAndSettle();
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(tester.widget<IndexedStack>(stack).index, 1);
      final wardrobe =
          tester.widget<WardrobeScreen>(find.byType(WardrobeScreen));
      expect(wardrobe.laundryFilterRequest?.status, LaundryStatus.dirty);
      final chip = tester.widget<ChoiceChip>(
          find.byKey(const ValueKey('laundry-filter-dirty')));
      expect(chip.selected, isTrue);
      expect(find.text('Parça d1'), findsOneWidget);
      expect(find.text('Parça c1'), findsNothing);

      // A notification of another account is ignored.
      router.deliver(payloadFor(ReminderKind.dailyOutfit, 'someone-else'));
      await tester.pumpAndSettle();
      expect(tester.widget<IndexedStack>(stack).index, 1);
      expect(router.pending, isNull);
    });
  });
}

/// Data that answers only after [release] (stale run test).
class _SlowData implements ReminderDataSource {
  final List<void Function()> _waiting = [];
  bool _released = false;

  void release() {
    _released = true;
    for (final done in _waiting) {
      done();
    }
  }

  Future<void> _wait() {
    if (_released) return Future.value();
    final completer = Future<void>.delayed(Duration.zero);
    return Future(() async {
      while (!_released) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      await completer;
    });
  }

  @override
  Future<int> dirtyCount(String ownerId) async {
    await _wait();
    return 3;
  }

  @override
  Future<UnusedCheck> unusedGarments(String ownerId, DateTime now) async {
    await _wait();
    return const UnusedCheck(sufficient: true, unusedCount: 2);
  }
}
