import 'package:flutter/material.dart';
import 'package:smartclothes/core/constants/app_constants.dart';
import 'package:smartclothes/core/widgets/smart_card.dart';
import 'package:smartclothes/core/widgets/state_views.dart';
import 'package:smartclothes/features/auth/services/auth_service.dart';
import 'package:smartclothes/features/onboarding/services/preferences_store.dart';
import 'package:smartclothes/features/outfits/models/outfit_personalization.dart';
import 'package:smartclothes/features/outfits/models/suggested_outfit.dart';
import 'package:smartclothes/features/outfits/services/outfit_recommendation_service.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository_factory.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';
import 'package:smartclothes/features/wardrobe/widgets/garment_photo.dart';
import 'package:smartclothes/features/weather/controllers/weather_controller.dart';
import 'package:smartclothes/features/weather/presentation/weather_card.dart';
import 'package:smartclothes/features/wear_history/controllers/wear_history_controller.dart';

/// "Günün kombini": the best suggestion of the existing engine for the
/// user's clean garments, style profile and current weather. Shows nothing
/// invented: without data it explains what is missing.
class HomeTodayOutfit extends StatefulWidget {
  const HomeTodayOutfit({
    super.key,
    this.ownerId,
    this.weatherController,
    this.wearHistoryController,
    this.repository,
    this.images,
    this.preferencesStore = const PreferencesStore(),
    this.onOpenOutfits,
    this.onAddClothes,
  });

  final String? ownerId;
  final WeatherController? weatherController;
  final WearHistoryController? wearHistoryController;
  final WardrobeRepository? repository;
  final WardrobeImageStore? images;
  final PreferencesStore preferencesStore;
  final VoidCallback? onOpenOutfits;
  final VoidCallback? onAddClothes;

  @override
  State<HomeTodayOutfit> createState() => _HomeTodayOutfitState();
}

class _HomeTodayOutfitState extends State<HomeTodayOutfit> {
  static const _engine = OutfitRecommendationService();

  late final WeatherController _weather =
      widget.weatherController ?? WeatherController.instance;
  late final WearHistoryController _wear =
      widget.wearHistoryController ?? WearHistoryController.instance;

  String? _owner;
  List<ClothingItem>? _wardrobe;
  OutfitPersonalization _personalization = const OutfitPersonalization();
  WardrobeImageStore? _images;
  bool _failed = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _weather.addListener(_changed);
    _wear.addListener(_onWear);
    _load();
  }

  @override
  void dispose() {
    _weather.removeListener(_changed);
    _wear.removeListener(_onWear);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  /// Wardrobe edits and wears are shared through the wear controller.
  void _onWear() {
    final owner = _owner;
    final shared = _wear.ownerId == owner ? _wear.wardrobeById : null;
    if (!mounted || owner == null || shared == null) return;
    setState(() => _wardrobe = [
          for (final item in shared.values)
            if (item.ownerId == owner) item,
        ]);
  }

  Future<void> _load() async {
    final generation = ++_generation;
    final auth = AuthService.instance;
    final owner = widget.ownerId ??
        (auth.isDemoMode.value ? 'demo' : auth.currentUser?.uid);
    setState(() {
      _owner = owner;
      _failed = false;
      _wardrobe = null;
    });
    if (owner == null) return;
    try {
      final repository =
          widget.repository ?? WardrobeRepositoryFactory.forCurrentSession();
      final items = await repository.listItems(owner);
      var personalization = const OutfitPersonalization();
      try {
        personalization = OutfitPersonalization.fromPreferences(
            await widget.preferencesStore.load(owner));
      } catch (_) {
        // Neutral ranking without a readable style profile.
      }
      if (!mounted || generation != _generation) return;
      setState(() {
        _wardrobe = [
          for (final item in items)
            if (item.ownerId == owner) item,
        ];
        _personalization = personalization;
        _images = widget.images ?? currentImageStore();
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() => _failed = true);
    }
  }

  String _weatherLine() {
    final context = _weather.weatherContext;
    final current = _weather.state.weather;
    if (context != null && current != null) {
      return 'Bugün ${formatTemperature(current.temperature)}, '
          '${current.description.toLowerCase()} · öneri buna göre seçildi.';
    }
    if (_weather.hasStaleWeather) {
      return 'Hava verisi eski; öneri havaya göre sıralanmadı.';
    }
    return 'Konum veya şehir seçersen öneri havaya göre sıralanır.';
  }

  Widget _content(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final owner = _owner;
    if (owner == null) {
      return const SmartEmptyState(
        key: ValueKey('home-today-signed-out'),
        compact: true,
        icon: Icons.auto_awesome_outlined,
        title: 'Kişisel kombin önerisi',
        message: 'Dolabına göre öneri için giriş yap veya demo modunu aç.',
      );
    }
    if (_failed) {
      return Column(
        key: const ValueKey('home-today-error'),
        children: [
          const Text('Günün kombini hazırlanamadı.'),
          TextButton.icon(
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Tekrar dene'),
          ),
        ],
      );
    }
    final wardrobe = _wardrobe;
    if (wardrobe == null) {
      return const SizedBox(
        key: ValueKey('home-today-loading'),
        height: 120,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (wardrobe.isEmpty) {
      return SmartEmptyState(
        key: const ValueKey('home-today-empty'),
        compact: true,
        icon: Icons.checkroom_rounded,
        title: 'Önce dolabını oluştur',
        message: 'Kıyafet ekledikçe günün kombini burada görünür.',
        actionLabel: widget.onAddClothes == null ? null : 'Kıyafet ekle',
        onAction: widget.onAddClothes,
      );
    }
    final List<SuggestedOutfit> results = _engine.recommend(
      ownerId: owner,
      wardrobe: wardrobe,
      limit: 1,
      personalization: _personalization,
      weather: _weather.weatherContext,
      usage: _wear.ownerId == owner ? _wear.usageContext : null,
    );
    if (results.isEmpty) {
      return SmartEmptyState(
        key: const ValueKey('home-today-missing'),
        compact: true,
        icon: Icons.local_laundry_service_outlined,
        title: 'Bugün için kombin çıkmadı',
        message: 'Öneri için en az bir temiz üst, alt giyim (veya elbise) '
            've ayakkabı gerekiyor.',
        actionLabel: widget.onAddClothes == null ? null : 'Dolabı aç',
        actionIcon: Icons.checkroom_rounded,
        onAction: widget.onAddClothes,
      );
    }
    final best = results.first;
    return Column(
      key: const ValueKey('home-today-outfit'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(_weatherLine(),
            key: const ValueKey('home-today-weather'),
            style: theme.textTheme.bodySmall
                ?.copyWith(color: colors.onSurfaceVariant)),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            for (final item in best.items)
              GarmentPhoto(item: item, images: _images, size: 72, radius: 12),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(best.items.map((item) => item.name).join(' · '),
            style: theme.textTheme.titleSmall),
        if (best.reasons.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              for (final reason in best.reasons.take(2))
                SmartTag(label: reason, icon: Icons.check_rounded),
            ],
          ),
        ],
        if (widget.onOpenOutfits != null) ...[
          const SizedBox(height: AppSpacing.md),
          FilledButton.icon(
            key: const ValueKey('home-today-open-outfits'),
            onPressed: widget.onOpenOutfits,
            icon: const Icon(Icons.auto_awesome_rounded),
            label: const Text('Tüm önerileri gör'),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) => SmartCard(
        key: const ValueKey('home-today'),
        padding: const EdgeInsets.all(AppSpacing.md),
        child: _content(context),
      );
}
