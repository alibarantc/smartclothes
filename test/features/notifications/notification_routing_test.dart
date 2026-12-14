import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/core/navigation/main_navigation_screen.dart';
import 'package:smartclothes/features/auth/services/auth_service.dart';
import 'package:smartclothes/features/notifications/models/reminder_kind.dart';
import 'package:smartclothes/features/notifications/services/notification_router.dart';
import 'package:smartclothes/features/notifications/services/reminder_planner.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AuthService.instance = AuthService()..enterDemoMode();
  });

  // Screens without an editor (details, lists) are simply closed and the
  // target opens; editors with unsaved input are covered in
  // notification_unsaved_edits_test.dart.
  testWidgets('a plain screen above the tabs is closed for the target',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = NotificationRouter();
    await tester.pumpWidget(MaterialApp(
      home: MainNavigationScreen(router: router, ownerId: 'demo'),
    ));
    await tester.pumpAndSettle();

    final navigator =
        tester.state<NavigatorState>(find.byType(Navigator).first);
    navigator.push(MaterialPageRoute<void>(
      builder: (_) => const Scaffold(body: Text('Detay sayfası')),
    ));
    await tester.pumpAndSettle();

    router.deliver(payloadFor(ReminderKind.laundry, 'demo'));
    await tester.pumpAndSettle();

    expect(find.text('Detay sayfası'), findsNothing);
    expect(find.text('Değişiklikler kaydedilmedi'), findsNothing);
    final stack = find.byType(IndexedStack).first;
    expect(tester.widget<IndexedStack>(stack).index, 1);
    expect(router.pending, isNull);
  });
}
