import 'package:flutter/material.dart';
import 'package:smartclothes/core/constants/app_constants.dart';
import 'package:smartclothes/core/widgets/smart_card.dart';
import 'package:smartclothes/core/widgets/smart_section_header.dart';
import 'package:smartclothes/features/auth/services/auth_service.dart';
import 'package:smartclothes/features/saved_outfits/controllers/saved_outfits_controller.dart';
import 'package:smartclothes/features/saved_outfits/presentation/create_outfit_screen.dart';
import 'package:smartclothes/features/saved_outfits/presentation/saved_outfit_detail_screen.dart';
import 'package:smartclothes/features/saved_outfits/presentation/saved_outfits_tab.dart';
import 'package:smartclothes/features/saved_outfits/presentation/wear_saved_outfit.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';
import 'package:smartclothes/features/wardrobe/widgets/garment_photo.dart';
import 'package:smartclothes/features/wear_history/controllers/wear_history_controller.dart';

/// "Kaydedilen Kombinler" on the home screen: the three newest saved
/// outfits, or a prompt to create or save one. Hidden when there is no
/// signed-in or demo user.
class HomeSavedOutfitsSection extends StatefulWidget {
  const HomeSavedOutfitsSection({
    super.key,
    this.controller,
    this.ownerId,
    this.images,
    this.onOpenOutfitsTab,
    this.wearHistoryController,
  });

  /// Defaults to [WearHistoryController.instance].
  final WearHistoryController? wearHistoryController;

  /// Defaults to [SavedOutfitsController.instance].
  final SavedOutfitsController? controller;

  /// Defaults to the signed-in user or `demo`.
  final String? ownerId;
  final WardrobeImageStore? images;

  /// Switches the bottom navigation to "Kombinler" with the given sub-tab
  /// (0 = Öneriler, 1 = Kaydedilenler).
  final ValueChanged<int>? onOpenOutfitsTab;

  @override
  State<HomeSavedOutfitsSection> createState() =>
      _HomeSavedOutfitsSectionState();
}

class _HomeSavedOutfitsSectionState extends State<HomeSavedOutfitsSection> {
  late SavedOutfitsController _controller;
  late final WearHistoryController _wear =
      widget.wearHistoryController ?? WearHistoryController.instance;
  WardrobeImageStore? _images;

  @override
  void initState() {
    super.initState();
    _controller = widget.controller ?? SavedOutfitsController.instance;
    _controller.addListener(_onChanged);
    _wear.addListener(_onChanged);
    // After the first frame, so loading never notifies during a build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final auth = AuthService.instance;
      final owner = widget.ownerId ??
          (auth.isDemoMode.value ? 'demo' : auth.currentUser?.uid);
      _controller.initialize(owner);
      _images = widget.images ?? currentImageStore();
    });
  }

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    _wear.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  void _create() {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) =>
          CreateOutfitScreen(controller: _controller, images: _images),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final controller = _controller;
    if (controller.status == SavedOutfitsStatus.unavailable) {
      return const SizedBox.shrink();
    }
    final recent = controller.recent(3);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
      child: Column(
        key: const ValueKey('home-saved-outfits'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SmartSectionHeader(
            title: 'Kaydedilen Kombinler',
            subtitle: 'Son kaydettiğin kombinler',
            actionText: recent.isEmpty ? null : 'Tümünü Gör',
            onActionPressed:
                recent.isEmpty ? null : () => widget.onOpenOutfitsTab?.call(1),
          ),
          if (controller.status == SavedOutfitsStatus.loading && recent.isEmpty)
            const SmartCard(
              child: Center(
                child: Padding(
                  padding: EdgeInsets.all(AppSpacing.md),
                  child: CircularProgressIndicator(),
                ),
              ),
            )
          else if (controller.status == SavedOutfitsStatus.error)
            SmartCard(
              child: Row(
                children: [
                  const Expanded(child: Text('Kayıtlı kombinler yüklenemedi.')),
                  TextButton(
                    key: const ValueKey('home-saved-retry'),
                    onPressed: controller.refresh,
                    child: const Text('Tekrar dene'),
                  ),
                ],
              ),
            )
          else if (recent.isEmpty)
            SmartCard(
              key: const ValueKey('home-saved-empty'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Henüz kayıtlı kombinin yok',
                    style: theme.textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Önerilerden beğendiğin kombini kaydet veya kendi '
                    'kombinini oluştur.',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.xs,
                    children: [
                      FilledButton.tonalIcon(
                        key: const ValueKey('home-create-outfit'),
                        onPressed: _create,
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('Kombin oluştur'),
                      ),
                      OutlinedButton.icon(
                        key: const ValueKey('home-open-recommendations'),
                        onPressed: () => widget.onOpenOutfitsTab?.call(0),
                        icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                        label: const Text('Önerilere git'),
                      ),
                    ],
                  ),
                ],
              ),
            )
          else
            for (final outfit in recent)
              SavedOutfitCard(
                key: ValueKey('home-saved-${outfit.id}'),
                controller: controller,
                outfit: outfit,
                images: _images,
                compact: true,
                wornToday: wornToday(_wear, outfit),
                onWear: () => wearSavedOutfit(
                  context,
                  saved: controller,
                  outfit: outfit,
                  images: _images,
                  wear: _wear,
                ),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => SavedOutfitDetailScreen(
                      controller: controller,
                      outfitId: outfit.id,
                      images: _images,
                    ),
                  ),
                ),
              ),
        ],
      ),
    );
  }
}
