import 'package:flutter/material.dart';
import 'package:smartclothes/features/saved_outfits/controllers/saved_outfits_controller.dart';
import 'package:smartclothes/features/saved_outfits/models/saved_outfit.dart';
import 'package:smartclothes/features/saved_outfits/services/outfit_availability_service.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';
import 'package:smartclothes/features/wear_history/controllers/wear_history_controller.dart';
import 'package:smartclothes/features/wear_history/models/wear_history_entry.dart';
import 'package:smartclothes/features/wear_history/presentation/widgets/wear_confirm_sheet.dart';
import 'package:smartclothes/features/wear_history/services/wear_tracking_service.dart';

/// Whether a saved outfit can open the "Bugün Giydim" sheet at all.
/// Missing or unverifiable garments never can; dirty ones are explained in
/// the sheet (only today is blocked).
bool canStartWear(OutfitAvailability status) =>
    status == OutfitAvailability.ready || status == OutfitAvailability.dirty;

/// Whether these garments were already recorded for today.
bool wornToday(WearHistoryController wear, SavedOutfit outfit) {
  final fingerprint = WearHistoryEntry.fingerprintOf(outfit.clothingItemIds);
  return wear.todaysEntries.any((entry) => entry.fingerprint == fingerprint);
}

Future<void> wearSavedOutfit(
  BuildContext context, {
  required SavedOutfitsController saved,
  required SavedOutfit outfit,
  WardrobeImageStore? images,
  WearHistoryController? wear,
}) async {
  final report = saved.availabilityOf(outfit);
  if (!canStartWear(report.status)) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(report.status == OutfitAvailability.missing
            ? 'Kombindeki bazı parçalar dolabında yok; kayıt yapılamaz. '
                'Kombini düzenleyebilirsin.'
            : 'Parçaların durumu doğrulanamadı; kayıt yapılamaz.'),
      ));
    return;
  }
  await startWearFlow(
    context,
    controller: wear,
    images: images,
    draft: WearDraft(
      items: report.items,
      outfitName: outfit.name,
      outfitId: outfit.id,
      source: WearSource.saved,
    ),
  );
}
