import 'package:flutter_test/flutter_test.dart';
import 'package:smartclothes/features/style_box/models/style_box_preferences.dart';
import 'package:smartclothes/features/style_box/services/style_box_scoring_service.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';

import 'style_box_fakes.dart';

/// Synthetic wardrobes of 50/100/250/500 garments. Prints the measured
/// times (see docs/style-box.md); the bound is generous so slow CI machines
/// do not fail, it only catches accidental combinatorial blow-ups.
void main() {
  const colors = [
    'siyah',
    'beyaz',
    'gri',
    'mavi',
    'kırmızı',
    'bej',
    'yeşil',
    'lacivert'
  ];
  const categories = [
    ClothingCategory.tops,
    ClothingCategory.tops,
    ClothingCategory.bottoms,
    ClothingCategory.shoes,
    ClothingCategory.outerwear,
    ClothingCategory.dresses,
    ClothingCategory.accessories,
  ];
  List<ClothingItem> synthetic(int n) => [
        for (var i = 0; i < n; i++)
          item('g$i', categories[i % categories.length],
              name: 'Parça $i',
              color: colors[i % colors.length],
              status: i % 5 == 0 ? LaundryStatus.dirty : LaundryStatus.clean,
              wearCount: i % 3,
              seasons: {ClothingSeason.values[i % 4]}),
      ];

  for (final n in [50, 100, 250, 500]) {
    test('analysis of $n garments', () {
      final wardrobe = synthetic(n);
      const service = StyleBoxScoringService();
      // Warm-up, then the median of 5 runs.
      service.run(StyleBoxInput(
          ownerId: 'demo',
          wardrobe: wardrobe,
          preferences: const StyleBoxPreferences(),
          now: styleNow));
      final times = <int>[];
      late StyleBoxResult result;
      for (var i = 0; i < 5; i++) {
        final watch = Stopwatch()..start();
        result = service.run(StyleBoxInput(
            ownerId: 'demo',
            wardrobe: wardrobe,
            preferences: const StyleBoxPreferences(),
            now: styleNow));
        times.add(watch.elapsedMilliseconds);
      }
      times.sort();
      // ignore: avoid_print
      print('STYLEBOX_PERF n=$n median_ms=${times[2]} '
          'base_outfits=${result.analysis.baseOutfits} '
          'ranked=${result.ranked.length}');
      expect(times[2], lessThan(3000));
      expect(result.analysis.totalItems, n);
    });
  }
}
