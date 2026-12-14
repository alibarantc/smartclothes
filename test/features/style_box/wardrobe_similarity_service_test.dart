import 'package:flutter_test/flutter_test.dart';
import 'package:smartclothes/features/onboarding/models/user_preferences.dart';
import 'package:smartclothes/features/style_box/data/clothing_template_catalog.dart';
import 'package:smartclothes/features/style_box/services/wardrobe_similarity_service.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';

import 'style_box_fakes.dart';

void main() {
  const service = WardrobeSimilarityService();
  final whiteTee = clothingTemplatesById['top-white-basic-tee']!;
  final blackTee = clothingTemplatesById['top-black-basic-tee']!;

  test('a fully described identical garment is very similar', () {
    final owned = item('x', ClothingCategory.tops,
        name: 'Beyaz tişört',
        color: 'beyaz',
        subtype: ClothingSubtype.tshirt,
        seasons: {
          ClothingSeason.spring,
          ClothingSeason.summer,
          ClothingSeason.autumn
        },
        occasions: {
          ClothingOccasion.everyday,
          ClothingOccasion.travel
        },
        styles: {
          ClothingStyle.minimal,
          ClothingStyle.casual,
          ClothingStyle.streetwear
        });
    final match = service.compare(whiteTee, owned)!;
    expect(match.score, greaterThanOrEqualTo(SimilarityWeights.verySimilar));
    expect(match.lowConfidence, isFalse);
    expect(WardrobeSimilarityService.isVerySimilar(match), isTrue);
  });

  test('another category never matches', () {
    expect(
        service.compare(
            whiteTee, item('x', ClothingCategory.shoes, color: 'beyaz')),
        isNull);
  });

  test('a black sweater is not an alternative to a black T-shirt', () {
    final sweater = item('x', ClothingCategory.tops,
        name: 'Siyah kazak', subtype: ClothingSubtype.sweater);
    final match = service.compare(blackTee, sweater)!;
    expect(match.score, lessThan(SimilarityWeights.similar));
    expect(service.similarItems(blackTee, [sweater]), isEmpty);
  });

  test('missing metadata lowers confidence instead of matching', () {
    // Only category and color known: not "very similar" with confidence.
    final vague = item('x', ClothingCategory.tops, name: 'Üst', color: 'beyaz');
    final match = service.compare(whiteTee, vague)!;
    expect(match.lowConfidence, isTrue);
    expect(WardrobeSimilarityService.isVerySimilar(match), isFalse);
    // Unknown color word: color is not compared at all.
    final unknownColor = item('y', ClothingCategory.tops,
        name: 'Tişört', color: 'desenli', subtype: ClothingSubtype.tshirt);
    final m2 = service.compare(whiteTee, unknownColor)!;
    expect(m2.lowConfidence, isTrue);
  });

  test('same kind, same color family → similar (priority lowered)', () {
    final cream = item('x', ClothingCategory.tops,
        name: 'Krem tişört',
        color: 'krem',
        subtype: ClothingSubtype.tshirt,
        styles: {ClothingStyle.minimal});
    final match = service.compare(whiteTee, cream)!;
    expect(match.score, inInclusiveRange(SimilarityWeights.similar, 0.99));
    expect(service.similarItems(whiteTee, [cream]).single.item.id, 'x');
  });
}
