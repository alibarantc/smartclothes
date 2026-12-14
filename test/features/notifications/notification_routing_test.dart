import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/core/navigation/app_route_observer.dart';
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
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AuthService.instance = AuthService()..enterDemoMode();
  });

  // Regression (#20): a notification tapped while an editor is open used to
  // pop every route above the main navigation and drop unsaved input.
  testWidgets('a tap never closes an open editor; it opens after going back',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = NotificationRouter();
    await tester.pumpWidget(MaterialApp(
      navigatorObservers: [appRouteObserver],
      home: MainNavigationScreen(router: router, ownerId: 'demo'),
    ));
    await tester.pumpAndSettle();

    final navigator =
        tester.state<NavigatorState>(find.byType(Navigator).first);
    navigator.push(MaterialPageRoute<bool>(
      builder: (_) => ClothingItemEditorScreen(
        ownerId: 'demo',
        repository: const LocalWardrobeRepository(),
        images: _NoImages(),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('garment-name')), 'Kaydedilmemiş ceket');
    await tester.pump();

    router.deliver(payloadFor(ReminderKind.dailyOutfit, 'demo'));
    await tester.pumpAndSettle();

    // The editor and its input are still there.
    expect(find.byType(ClothingItemEditorScreen), findsOneWidget);
    expect(find.text('Kaydedilmemiş ceket'), findsOneWidget);
    expect(find.byKey(const ValueKey('notification-deferred')), findsOneWidget);

    // Leaving the editor (the user's choice) opens the target.
    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.byType(ClothingItemEditorScreen), findsNothing);
    final stack = find.byType(IndexedStack).first;
    expect(tester.widget<IndexedStack>(stack).index, 2);
    expect(router.pending, isNull);
  });
}
