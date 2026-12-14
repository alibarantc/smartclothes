import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/core/navigation/main_navigation_screen.dart';
import 'package:smartclothes/features/auth/services/auth_service.dart';
import 'package:smartclothes/features/notifications/models/reminder_kind.dart';
import 'package:smartclothes/features/notifications/services/notification_router.dart';
import 'package:smartclothes/features/notifications/services/reminder_planner.dart';
import 'package:smartclothes/features/wardrobe/presentation/clothing_item_editor_screen.dart';
import 'package:smartclothes/features/wardrobe/repositories/local_wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';

class _NoImages implements WardrobeImageStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

void main() {
  late NotificationRouter router;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AuthService.instance = AuthService()..enterDemoMode();
    router = NotificationRouter();
  });

  Future<NavigatorState> openApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: MainNavigationScreen(router: router, ownerId: 'demo'),
    ));
    await tester.pumpAndSettle();
    return tester.state<NavigatorState>(find.byType(Navigator).first);
  }

  Future<void> openEditor(WidgetTester tester, NavigatorState navigator) async {
    navigator.push(MaterialPageRoute<bool>(
      builder: (_) => ClothingItemEditorScreen(
        ownerId: 'demo',
        repository: const LocalWardrobeRepository(),
        images: _NoImages(),
      ),
    ));
    await tester.pumpAndSettle();
  }

  int tabIndex(WidgetTester tester) =>
      tester.widget<IndexedStack>(find.byType(IndexedStack).first).index!;

  Future<void> tapNotification(WidgetTester tester) async {
    router.deliver(payloadFor(ReminderKind.dailyOutfit, 'demo'));
    await tester.pumpAndSettle();
  }

  testWidgets('continue editing: the editor stays with every value',
      (tester) async {
    final navigator = await openApp(tester);
    await openEditor(tester, navigator);
    await tester.enterText(
        find.byKey(const ValueKey('garment-name')), 'Kaydedilmemiş ceket');
    await tester.enterText(
        find.byKey(const ValueKey('garment-color')), 'lacivert');
    await tester.pump();

    await tapNotification(tester);
    // The editor's own exit confirmation is asked.
    expect(find.text('Değişiklikler kaydedilmedi'), findsOneWidget);
    await tester.tap(find.text('Düzenlemeye dön'));
    await tester.pumpAndSettle();

    expect(find.byType(ClothingItemEditorScreen), findsOneWidget);
    expect(find.text('Kaydedilmemiş ceket'), findsOneWidget);
    expect(find.text('lacivert'), findsOneWidget);
    expect(router.pending, isNull);
    // Leaving later does not jump to the dropped target.
    expect(tabIndex(tester), 0);
  });

  testWidgets('confirmed exit opens the notification target', (tester) async {
    final navigator = await openApp(tester);
    await openEditor(tester, navigator);
    await tester.enterText(
        find.byKey(const ValueKey('garment-name')), 'Vazgeçilen ceket');
    await tester.pump();

    await tapNotification(tester);
    await tester.tap(find.byKey(const ValueKey('discard-garment-changes')));
    await tester.pumpAndSettle();

    expect(find.byType(ClothingItemEditorScreen), findsNothing);
    expect(tabIndex(tester), 2);
  });

  testWidgets('without changes the target opens right away', (tester) async {
    final navigator = await openApp(tester);
    await openEditor(tester, navigator);

    await tapNotification(tester);

    expect(find.text('Değişiklikler kaydedilmedi'), findsNothing);
    expect(find.byType(ClothingItemEditorScreen), findsNothing);
    expect(tabIndex(tester), 2);
  });

  testWidgets('repeated taps open a single confirmation', (tester) async {
    final navigator = await openApp(tester);
    await openEditor(tester, navigator);
    await tester.enterText(find.byKey(const ValueKey('garment-name')), 'Ceket');
    await tester.pump();

    router.deliver(payloadFor(ReminderKind.dailyOutfit, 'demo'));
    await tester.pump();
    router.deliver(payloadFor(ReminderKind.laundry, 'demo'));
    await tester.pump();
    router.deliver(payloadFor(ReminderKind.dailyOutfit, 'demo'));
    await tester.pumpAndSettle();
    expect(find.text('Değişiklikler kaydedilmedi'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('discard-garment-changes')));
    await tester.pumpAndSettle();
    expect(find.text('Değişiklikler kaydedilmedi'), findsNothing);
    expect(find.byType(ClothingItemEditorScreen), findsNothing);
    // The latest tap wins.
    expect(tabIndex(tester), 2);
    expect(router.pending, isNull);
  });

  testWidgets('a notification of another account never asks', (tester) async {
    final navigator = await openApp(tester);
    await openEditor(tester, navigator);
    await tester.enterText(find.byKey(const ValueKey('garment-name')), 'Ceket');
    await tester.pump();

    router.deliver(payloadFor(ReminderKind.dailyOutfit, 'someone-else'));
    await tester.pumpAndSettle();

    expect(find.text('Değişiklikler kaydedilmedi'), findsNothing);
    expect(find.text('Ceket'), findsOneWidget);
    expect(router.pending, isNull);
  });

  testWidgets('cold start: a waiting tap opens its target', (tester) async {
    router.deliver(payloadFor(ReminderKind.laundry, 'demo'));
    await openApp(tester);
    expect(tabIndex(tester), 1);
    expect(router.pending, isNull);
  });

  testWidgets('back button asks before dropping garment edits', (tester) async {
    final navigator = await openApp(tester);
    await openEditor(tester, navigator);
    await tester.enterText(find.byKey(const ValueKey('garment-name')), 'Ceket');
    await tester.pump();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Değişiklikler kaydedilmedi'), findsOneWidget);
    await tester.tap(find.text('Düzenlemeye dön'));
    await tester.pumpAndSettle();
    expect(find.text('Ceket'), findsOneWidget);
  });
}
