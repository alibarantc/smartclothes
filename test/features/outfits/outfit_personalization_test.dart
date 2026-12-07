import 'package:flutter_test/flutter_test.dart';
import 'package:smartclothes/features/onboarding/models/user_preferences.dart';
import 'package:smartclothes/features/outfits/models/outfit_personalization.dart';
import 'package:smartclothes/features/outfits/services/outfit_recommendation_service.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';

void main() {
  const engine = OutfitRecommendationService();
  final now = DateTime.utc(2026, 12, 8);

  ClothingItem item(
    String id,
    ClothingCategory category, {
    String color = 'gri',
    Set<ClothingStyle> styles = const <ClothingStyle>{},
    LaundryStatus status = LaundryStatus.clean,
    String ownerId = 'demo',
  }) => ClothingItem(
        id: id,
        ownerId: ownerId,
        name: id,
        category: category,
        color: color,
        styles: styles,
        laundryStatus: status,
        createdAt: now,
        updatedAt: now,
      );

  test('no preferences preserve neutral score and stable order', () {
    final wardrobe = [
      item('top-z', ClothingCategory.tops,
          styles: {ClothingStyle.minimal}),
      item('top-a', ClothingCategory.tops,
          styles: {ClothingStyle.classic}),
      item('pants', ClothingCategory.bottoms),
      item('shoes', ClothingCategory.shoes),
    ];
    final neutral = engine.recommend(ownerId: 'demo', wardrobe: wardrobe);
    final explicitEmpty = engine.recommend(
      ownerId: 'demo',
      wardrobe: wardrobe,
      personalization: OutfitPersonalization.fromPreferences(null),
    );
    expect(neutral.map((e) => e.id).toList(),
        explicitEmpty.map((e) => e.id).toList());
    expect(neutral.first.items.first.id, 'top-a');
    expect(neutral.first.reasons, isNot(contains('Tarz tercihlerinle uyumlu')));
  });

  test('explicit onboarding style changes ranking without adding garments', () {
    final wardrobe = [
      item('top-a', ClothingCategory.tops, styles: {ClothingStyle.classic}),
      item('top-z', ClothingCategory.tops, styles: {ClothingStyle.minimal}),
      item('pants', ClothingCategory.bottoms),
      item('shoes', ClothingCategory.shoes),
    ];
    const prefs = UserPreferences(
      styles: {ClothingStyle.minimal},
      isComplete: true,
    );
    final ranked = engine.recommend(
      ownerId: 'demo',
      wardrobe: wardrobe,
      personalization: OutfitPersonalization.fromPreferences(prefs),
    );
    expect(ranked, hasLength(2));
    expect(ranked.first.items.first.id, 'top-z');
    expect(ranked.first.score, greaterThan(ranked.last.score));
    expect(ranked.first.reasons, contains('Tarz tercihlerinle uyumlu'));
    expect(ranked.last.reasons,
        isNot(contains('Tarz tercihlerinle uyumlu')));
  });

  test('five recognized reference favorites affect preferred colors', () {
    const prefs = UserPreferences(
      favoriteOutfitIds: {
        'minimal-01', 'minimal-02', 'minimal-03',
        'minimal-04', 'minimal-05',
      },
    );
    final personal = OutfitPersonalization.fromPreferences(prefs);
    expect(personal.profileStyles[ClothingStyle.minimal], 1);
    expect(personal.preferredColors['beyaz'], greaterThan(0));

    final options = [
      item('top-a', ClothingCategory.tops, color: 'turuncu'),
      item('top-z', ClothingCategory.tops, color: 'beyaz'),
      item('pants', ClothingCategory.bottoms, color: 'sarı'),
      item('shoes', ClothingCategory.shoes, color: 'sarı'),
    ];
    final results = engine.recommend(
      ownerId: 'demo', wardrobe: options, personalization: personal,
    );
    expect(results.first.items.first.id, 'top-z');
    expect(results.first.reasons, contains('Sevdiğin renkler'));
    expect(results.last.reasons, isNot(contains('Sevdiğin renkler')));
  });

  test('less than five or unknown reference likes do not invent a profile', () {
    const prefs = UserPreferences(
      favoriteOutfitIds: {'minimal-01', 'minimal-02', 'unknown-1', 'unknown-2'},
    );
    final personal = OutfitPersonalization.fromPreferences(prefs);
    expect(personal.profileStyles, isEmpty);
    expect(personal.preferredColors, isEmpty);
    expect(personal.hasSignals, isFalse);
  });

  test('dirty and other-owner garments stay excluded under personalization',
      () {
    final personal = OutfitPersonalization.fromPreferences(
      const UserPreferences(styles: {ClothingStyle.minimal}),
    );
    final result = engine.recommend(
      ownerId: 'demo',
      personalization: personal,
      wardrobe: [
        item('top', ClothingCategory.tops, styles: {ClothingStyle.minimal}),
        item('bottom', ClothingCategory.bottoms),
        item('shoe', ClothingCategory.shoes),
        item('dirty-top', ClothingCategory.tops,
            styles: {ClothingStyle.minimal}, status: LaundryStatus.dirty),
        item('stranger', ClothingCategory.tops,
            styles: {ClothingStyle.minimal}, ownerId: 'other'),
      ],
    );
    expect(result, hasLength(1));
    expect(result.single.items.map((e) => e.id).toSet(),
        {'top', 'bottom', 'shoe'});
  });

  test('stored style tags round-trip and legacy data stays untagged', () {
    final original = item('shirt', ClothingCategory.tops,
        styles: {ClothingStyle.minimal, ClothingStyle.sporty});
    final saved = ClothingItem.fromJson(original.toJson());
    expect(saved.styles, {ClothingStyle.minimal, ClothingStyle.sporty});
    expect(saved.copyWith(styles: {ClothingStyle.classic}).styles,
        {ClothingStyle.classic});

    final legacy = original.toJson()..remove('styles');
    expect(ClothingItem.fromJson(legacy).styles, isEmpty);
    final invalid = original.toJson()..['styles'] = ['minimal', 'alien', 42];
    expect(ClothingItem.fromJson(invalid).styles,
        {ClothingStyle.minimal});
  });

  test('a blank preference cannot change an outfit even with style tags', () {
    final garments = [
      item('shirt', ClothingCategory.tops,
          styles: {ClothingStyle.minimal}),
      item('pants', ClothingCategory.bottoms),
      item('shoes', ClothingCategory.shoes),
    ];
    final result = engine.recommend(
      ownerId: 'demo', wardrobe: garments,
      personalization: OutfitPersonalization.fromPreferences(
          const UserPreferences()),
    );
    expect(result, hasLength(1));
    expect(result.single.reasons,
        isNot(contains('Tarz tercihlerinle uyumlu')));
    expect(result.single.reasons, isNot(contains('Sevdiğin renkler')));
  });
}
