import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/core/navigation/main_navigation_screen.dart';
import 'package:smartclothes/features/auth/services/auth_service.dart';
import 'package:smartclothes/features/outfits/presentation/outfits_screen.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/repositories/local_wardrobe_repository.dart';

void main() {
  const repo = LocalWardrobeRepository();
  final now = DateTime.utc(2026, 11, 26);

  ClothingItem garment(String id, ClothingCategory category, {
    LaundryStatus status = LaundryStatus.clean,
    String? name,
    Set<ClothingSeason> seasons = const <ClothingSeason>{},
    Set<ClothingOccasion> occasions = const <ClothingOccasion>{},
  }) => ClothingItem(
    id: id,
    ownerId: 'demo',
    name: name ?? id,
    category: category,
    color: 'siyah',
    seasons: seasons,
    occasions: occasions,
    laundryStatus: status,
    createdAt: now,
    updatedAt: now,
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AuthService.instance = AuthService();
  });

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: OutfitsScreen(ownerId: 'demo', repository: repo),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('explains missing items without inventing a combination',
      (tester) async {
    await open(tester);
    expect(find.text('Henüz oluşturulmuş bir kombin yok'), findsOneWidget);
    expect(find.text('Önce Dolabım ekranına kıyafetlerini ekle.'),
        findsOneWidget);
    expect(find.byKey(const ValueKey('outfit-suggestion-count')), findsNothing);
  });

  testWidgets('shows only clean owned garments from the local wardrobe',
      (tester) async {
    await repo.saveItem(garment('clean-shirt', ClothingCategory.tops, name: 'Temiz gömlek'));
    await repo.saveItem(garment('dark-pants', ClothingCategory.bottoms, name: 'Koyu pantolon'));
    await repo.saveItem(garment('clean-shoes', ClothingCategory.shoes, name: 'Temiz ayakkabı'));
    await repo.saveItem(garment('dirty-shirt', ClothingCategory.tops,
        name: 'Kirli gömlek', status: LaundryStatus.dirty));
    await open(tester);
    expect(find.text('1 kombin önerisi'), findsOneWidget);
    expect(find.textContaining('Temiz gömlek'), findsOneWidget);
    expect(find.textContaining('Koyu pantolon'), findsOneWidget);
    expect(find.textContaining('Temiz ayakkabı'), findsOneWidget);
    expect(find.textContaining('Kirli gömlek'), findsNothing);
  });

  testWidgets('refresh button reads laundry changes from the repository',
      (tester) async {
    final shirt = garment('shirt', ClothingCategory.tops);
    await repo.saveItem(shirt);
    await repo.saveItem(garment('pants', ClothingCategory.bottoms));
    await repo.saveItem(garment('shoes', ClothingCategory.shoes));
    await open(tester);
    expect(find.text('1 kombin önerisi'), findsOneWidget);

    await repo.saveItem(shirt.copyWith(laundryStatus: LaundryStatus.dirty));
    await tester.tap(find.byKey(const ValueKey('reload-outfit-suggestions')));
    await tester.pumpAndSettle();
    expect(find.text('1 kombin önerisi'), findsNothing);
    expect(find.text('Henüz oluşturulmuş bir kombin yok'), findsOneWidget);
    expect(find.text('Temiz üst + alt veya elbise ekle.'), findsOneWidget);
  });

  testWidgets('season filter removes known incompatible pieces',
      (tester) async {
    await repo.saveItem(garment('summer-shirt', ClothingCategory.tops,
        name: 'Yaz gömleği', seasons: {ClothingSeason.summer}));
    await repo.saveItem(garment('winter-sweater', ClothingCategory.tops,
        name: 'Kış kazağı', seasons: {ClothingSeason.winter}));
    await repo.saveItem(garment('pants2', ClothingCategory.bottoms, name: 'Pantolon'));
    await repo.saveItem(garment('shoes2', ClothingCategory.shoes, name: 'Ayakkabı'));
    await open(tester);
    expect(find.text('2 kombin önerisi'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('outfits-season-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yaz').last);
    await tester.pumpAndSettle();
    expect(find.text('1 kombin önerisi'), findsOneWidget);
    expect(find.textContaining('Yaz gömleği'), findsOneWidget);
    expect(find.textContaining('Kış kazağı'), findsNothing);
  });

  testWidgets('occasion filter removes known incompatible pieces',
      (tester) async {
    await repo.saveItem(garment('work-shirt', ClothingCategory.tops,
        name: 'Ofis gömleği', occasions: {ClothingOccasion.work}));
    await repo.saveItem(garment('sport-tee', ClothingCategory.tops,
        name: 'Spor tişört', occasions: {ClothingOccasion.sport}));
    await repo.saveItem(garment('pants3', ClothingCategory.bottoms, name: 'Pantolon'));
    await repo.saveItem(garment('shoes3', ClothingCategory.shoes, name: 'Ayakkabı'));
    await open(tester);
    expect(find.text('2 kombin önerisi'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('outfits-occasion-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('İş / Okul').last);
    await tester.pumpAndSettle();
    expect(find.text('1 kombin önerisi'), findsOneWidget);
    expect(find.textContaining('Ofis gömleği'), findsOneWidget);
    expect(find.textContaining('Spor tişört'), findsNothing);
  });

  testWidgets('explains missing clean shoes explicitly', (tester) async {
    await repo.saveItem(garment('shirt4', ClothingCategory.tops));
    await repo.saveItem(garment('pants4', ClothingCategory.bottoms));
    await open(tester);
    expect(find.text('Henüz oluşturulmuş bir kombin yok'), findsOneWidget);
    expect(find.text('En az bir temiz ayakkabı ekle.'), findsOneWidget);
  });

  testWidgets('demo mode reloads wardrobe updates across tab transitions and PopScope',
      (tester) async {
    AuthService.instance.enterDemoMode();
    await repo.saveItem(garment('demo-shirt', ClothingCategory.tops, name: 'Demo tişört'));
    await repo.saveItem(garment('demo-pants', ClothingCategory.bottoms, name: 'Demo pantolon'));
    await repo.saveItem(garment('demo-shoes', ClothingCategory.shoes, name: 'Demo ayakkabı'));

    await tester.pumpWidget(const MaterialApp(home: MainNavigationScreen()));
    await tester.pumpAndSettle();

    // Open Kombinler tab -> loads 1 suggestion from demo local wardrobe.
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Kombinler'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('1 kombin önerisi'), findsOneWidget);

    // Return to Ana Sayfa via PopScope back action.
    final dynamic widgetsAppState = tester.state(find.byType(WidgetsApp));
    await widgetsAppState.didPopRoute();
    await tester.pumpAndSettle();

    // Delete shoes in local wardrobe while away from Kombinler.
    await repo.deleteItem('demo', 'demo-shoes');

    // Re-enter Kombinler tab -> must reload and reflect missing shoes.
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Kombinler'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('1 kombin önerisi'), findsNothing);
    expect(find.text('En az bir temiz ayakkabı ekle.'), findsOneWidget);
  });
}
