import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/features/onboarding/models/user_preferences.dart';
import 'package:smartclothes/features/onboarding/services/preferences_store.dart';
import 'package:smartclothes/features/outfits/presentation/outfits_screen.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/repositories/local_wardrobe_repository.dart';

void main() {
  const repo = LocalWardrobeRepository();
  const prefsStore = PreferencesStore();
  final created = DateTime.utc(2026, 12, 8);

  ClothingItem garment(String id, ClothingCategory category, {
    Set<ClothingStyle> styles = const <ClothingStyle>{},
  }) => ClothingItem(
    id: id, ownerId: 'demo', name: id,
    category: category, color: 'gri', styles: styles,
    createdAt: created, updatedAt: created,
  );

  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> show(WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: OutfitsScreen(ownerId: 'demo', repository: repo),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('applies onboarding style to actual wardrobe recommendations',
      (tester) async {
    await prefsStore.save('demo', const UserPreferences(
      styles: {ClothingStyle.minimal}, isComplete: true,
    ));
    await repo.saveItem(garment('classic-top', ClothingCategory.tops,
        styles: {ClothingStyle.classic}));
    await repo.saveItem(garment('minimal-top', ClothingCategory.tops,
        styles: {ClothingStyle.minimal}));
    await repo.saveItem(garment('pants', ClothingCategory.bottoms));
    await repo.saveItem(garment('shoes', ClothingCategory.shoes));

    await show(tester);
    expect(find.text('Stil tercihlerin ve beğendiğin renkler sıralamaya dahil.'),
        findsOneWidget);
    expect(find.text('2 kombin önerisi'), findsOneWidget);
    final first = find.byKey(const ValueKey('suggestion-0'));
    expect(find.descendant(of: first, matching:
        find.textContaining('minimal-top')), findsOneWidget);
    expect(find.descendant(of: first, matching:
        find.text('Tarz tercihlerinle uyumlu')), findsOneWidget);
  });

  testWidgets('refresh uses changed style preferences without app restart',
      (tester) async {
    await prefsStore.save('demo', const UserPreferences(
      styles: {ClothingStyle.classic}, isComplete: true,
    ));
    await repo.saveItem(garment('classic-top', ClothingCategory.tops,
        styles: {ClothingStyle.classic}));
    await repo.saveItem(garment('minimal-top', ClothingCategory.tops,
        styles: {ClothingStyle.minimal}));
    await repo.saveItem(garment('pants', ClothingCategory.bottoms));
    await repo.saveItem(garment('shoes', ClothingCategory.shoes));
    await show(tester);
    final first = find.byKey(const ValueKey('suggestion-0'));
    expect(find.descendant(of: first,
        matching: find.textContaining('classic-top')), findsOneWidget);

    await prefsStore.save('demo', const UserPreferences(
      styles: {ClothingStyle.minimal}, isComplete: true,
    ));
    await tester.tap(find.byKey(const ValueKey('reload-outfit-suggestions')));
    await tester.pumpAndSettle();
    expect(find.descendant(of: first,
        matching: find.textContaining('minimal-top')), findsOneWidget);
  });

  testWidgets('empty style preferences keep suggestions available',
      (tester) async {
    await repo.saveItem(garment('top', ClothingCategory.tops));
    await repo.saveItem(garment('pants', ClothingCategory.bottoms));
    await repo.saveItem(garment('shoes', ClothingCategory.shoes));
    await show(tester);
    expect(find.text('1 kombin önerisi'), findsOneWidget);
    expect(find.textContaining('Kişiselleştirmek için Profil'), findsOneWidget);
  });
}
