import 'dart:async';

import 'package:flutter/material.dart';
import 'package:smartclothes/core/constants/app_constants.dart';
import 'package:smartclothes/features/auth/services/auth_service.dart';
import 'package:smartclothes/features/onboarding/services/preferences_store.dart';
import 'package:smartclothes/features/outfits/models/outfit_personalization.dart';
import 'package:smartclothes/features/outfits/models/suggested_outfit.dart';
import 'package:smartclothes/features/outfits/services/outfit_recommendation_service.dart';
import 'package:smartclothes/features/saved_outfits/controllers/saved_outfits_controller.dart';
import 'package:smartclothes/features/saved_outfits/models/saved_outfit.dart';
import 'package:smartclothes/features/saved_outfits/presentation/save_outfit_sheet.dart';
import 'package:smartclothes/features/saved_outfits/presentation/saved_outfits_tab.dart';
import 'package:smartclothes/features/saved_outfits/repositories/saved_outfit_repository.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_labels.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository.dart';
import 'package:smartclothes/features/style_box/presentation/style_box_screen.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository_factory.dart';
import 'package:smartclothes/features/wear_history/controllers/wear_history_controller.dart';
import 'package:smartclothes/features/wear_history/models/wear_history_entry.dart';
import 'package:smartclothes/features/wear_history/presentation/wear_history_screen.dart';
import 'package:smartclothes/features/wear_history/presentation/widgets/wear_confirm_sheet.dart';
import 'package:smartclothes/features/wear_history/services/wear_tracking_service.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';
import 'package:smartclothes/features/wardrobe/widgets/garment_photo.dart';
import 'package:smartclothes/features/weather/controllers/weather_controller.dart';
import 'package:smartclothes/features/weather/models/weather_context.dart';
import 'package:smartclothes/features/weather/presentation/weather_card.dart';

/// "Kombinlerim": three tabs — recommendations built from the current user's
/// owned clean garments, saved outfits and favourites. Returns to the latest
/// wardrobe state whenever the Kombinler tab reopens.
class OutfitsScreen extends StatefulWidget {
  const OutfitsScreen({
    super.key,
    this.isActive = true,
    this.ownerId,
    this.repository,
    this.preferencesStore = const PreferencesStore(),
    this.weatherController,
    this.savedOutfitsController,
    this.savedOutfitRepository,
    this.images,
    this.wearHistoryController,
  });

  final bool isActive;
  final String? ownerId;
  final WardrobeRepository? repository;
  final PreferencesStore preferencesStore;

  /// Optional live weather. Defaults to [WeatherController.instance]; when it
  /// has no recent data the #13 ranking is used unchanged.
  final WeatherController? weatherController;

  /// Saved outfits shared with the home screen. Defaults to
  /// [SavedOutfitsController.instance].
  final SavedOutfitsController? savedOutfitsController;

  /// Overrides the session's saved outfit repository (tests).
  final SavedOutfitRepository? savedOutfitRepository;
  final WardrobeImageStore? images;

  /// Wear history used for "Bugün Giydim" and usage-aware ranking.
  /// Defaults to [WearHistoryController.instance].
  final WearHistoryController? wearHistoryController;

  @override
  State<OutfitsScreen> createState() => _OutfitsScreenState();
}

class _OutfitsScreenState extends State<OutfitsScreen>
    with SingleTickerProviderStateMixin {
  static const _engine = OutfitRecommendationService();
  List<ClothingItem> _wardrobe = <ClothingItem>[];
  OutfitPersonalization _personalization = const OutfitPersonalization();
  ClothingSeason? _season;
  ClothingOccasion? _occasion;
  bool _loading = false;
  bool _hasAccount = false;
  String? _error;
  late WeatherController _weather;
  late SavedOutfitsController _saved;
  late WearHistoryController _wear;
  late final TabController _tabs = TabController(length: 3, vsync: this);
  WardrobeImageStore? _images;

  @override
  void initState() {
    super.initState();
    _weather = widget.weatherController ?? WeatherController.instance;
    _weather.addListener(_onWeatherChanged);
    _saved = widget.savedOutfitsController ?? SavedOutfitsController.instance;
    _saved.addListener(_onSavedChanged);
    _saved.requestedTab.addListener(_onTabRequested);
    _wear = widget.wearHistoryController ?? WearHistoryController.instance;
    _wear.addListener(_onSavedChanged);
    _wear.addGarmentListener(_onGarmentsChanged);
    _images = widget.images;
    if (widget.isActive) _reload();
    WidgetsBinding.instance.addPostFrameCallback((_) => _onTabRequested());
  }

  @override
  void dispose() {
    _weather.removeListener(_onWeatherChanged);
    _saved.removeListener(_onSavedChanged);
    _saved.requestedTab.removeListener(_onTabRequested);
    _wear.removeListener(_onSavedChanged);
    _wear.removeGarmentListener(_onGarmentsChanged);
    _tabs.dispose();
    super.dispose();
  }

  void _onSavedChanged() {
    if (mounted) setState(() {});
  }

  /// A wear (or undo) moved garments to/from the laundry: recommendations
  /// and saved-outfit availability follow without another read.
  void _onGarmentsChanged(List<ClothingItem> changed) {
    _saved.applyGarmentUpdates(changed);
    if (!mounted) return;
    final byId = {for (final item in changed) item.id: item};
    setState(() {
      _wardrobe = [for (final item in _wardrobe) byId[item.id] ?? item];
    });
  }

  /// Opens the sub-tab the home screen asked for ("Tümünü Gör").
  void _onTabRequested() {
    final tab = _saved.requestedTab.value;
    if (!mounted || tab == null) return;
    _saved.requestedTab.value = null;
    if (tab >= 0 && tab < _tabs.length) _tabs.animateTo(tab);
  }

  /// A new city, location or refresh re-ranks the current suggestions.
  void _onWeatherChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant OutfitsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final weather = widget.weatherController ?? WeatherController.instance;
    if (!identical(weather, _weather)) {
      _weather.removeListener(_onWeatherChanged);
      _weather = weather;
      _weather.addListener(_onWeatherChanged);
    }
    final saved =
        widget.savedOutfitsController ?? SavedOutfitsController.instance;
    if (!identical(saved, _saved)) {
      _saved.removeListener(_onSavedChanged);
      _saved.requestedTab.removeListener(_onTabRequested);
      _saved = saved;
      _saved.addListener(_onSavedChanged);
      _saved.requestedTab.addListener(_onTabRequested);
    }
    if (widget.isActive && !oldWidget.isActive) _onTabRequested();
    if ((!oldWidget.isActive && widget.isActive) ||
        oldWidget.ownerId != widget.ownerId ||
        oldWidget.repository != widget.repository ||
        oldWidget.preferencesStore != widget.preferencesStore) {
      if (widget.isActive) _reload();
    }
  }

  Future<void> _reload() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final auth = AuthService.instance;
      final owner = widget.ownerId ??
          (auth.isDemoMode.value ? 'demo' : auth.currentUser?.uid);
      final repository = widget.repository ??
          (owner == null
              ? null
              : WardrobeRepositoryFactory.forCurrentSession());
      final garments = owner == null || repository == null
          ? <ClothingItem>[]
          : await repository.listItems(owner);
      // Restores this account's saved weather choice (no request is made if
      // the user never chose one). Runs in the background: recommendations
      // never wait for the network.
      unawaited(_weather.initialize(WeatherController.identityFor(owner)));
      // Saved outfits load once per account (sharing this wardrobe read);
      // later visits only refresh their availability from this wardrobe.
      final ownedGarments =
          garments.where((item) => item.ownerId == owner).toList();
      // Wear history: one bounded read per account, sharing this wardrobe.
      unawaited(_wear.initialize(
        owner,
        wardrobeItems: owner == null ? null : ownedGarments,
      ));
      if (_saved.ownerId == owner && _saved.isReady && owner != null) {
        _saved.updateWardrobe(owner, ownedGarments);
      } else {
        unawaited(_saved.initialize(
          owner,
          repository: widget.savedOutfitRepository,
          wardrobe: widget.repository,
          wardrobeItems: ownedGarments,
        ));
      }
      _images ??= owner == null ? null : currentImageStore();
      // Preference data is optional: an unavailable/corrupt local record must
      // never block access to existing wardrobe recommendations.
      var personalization = const OutfitPersonalization();
      if (owner != null) {
        try {
          final preferences = await widget.preferencesStore.load(owner);
          personalization = OutfitPersonalization.fromPreferences(preferences);
        } catch (_) {
          // Stay with neutral ranking if preference storage is unavailable.
        }
      }
      if (!mounted) return;
      setState(() {
        // Discard any incorrectly attributed records from legacy storage.
        _wardrobe = garments.where((item) => item.ownerId == owner).toList();
        _personalization = personalization;
        _hasAccount = owner != null;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Kombinler hazırlanamadı. Yeniden dene.';
      });
    }
  }

  bool _hasCleanOuterwear(String owner) => _wardrobe.any((item) =>
      item.ownerId == owner &&
      item.category == ClothingCategory.outerwear &&
      item.laundryStatus == LaundryStatus.clean &&
      (_season == null ||
          item.seasons.isEmpty ||
          item.seasons.contains(_season)) &&
      (_occasion == null ||
          item.occasions.isEmpty ||
          item.occasions.contains(_occasion)));

  Widget _weatherStatus(ThemeData theme, WeatherContext? weather) {
    final current = _weather.state.weather;
    final String text;
    if (weather != null && current != null) {
      text = 'Bugünkü hava (${current.description.toLowerCase()}, hissedilen '
          '${formatTemperature(weather.temperature)}) sıralamaya dahil.';
    } else if (_weather.hasStaleWeather) {
      text = 'Hava verisi 6 saatten eski; sıralamada kullanılmıyor. '
          'Ana Sayfa’dan yenileyebilirsin.';
    } else {
      text = 'Havaya göre sıralama için Ana Sayfa’dan konum veya şehir seç.';
    }
    return Text(
      text,
      key: const ValueKey('outfits-weather-status'),
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.primary,
      ),
    );
  }

  Widget _notice(ThemeData theme, String key, String text) {
    return Container(
      key: ValueKey(key),
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: AppRadius.roundedSm,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, size: 18, color: theme.colorScheme.primary),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: Text(text, style: theme.textTheme.bodySmall)),
        ],
      ),
    );
  }

  /// Save (bookmark) and favourite buttons for a recommendation card.
  Widget _suggestionActions(int index, SuggestedOutfit suggested) {
    final colors = Theme.of(context).colorScheme;
    final ids = suggested.items.map((item) => item.id).toList();
    final fingerprint = SavedOutfit.fingerprintOf(ids);
    final saved = _saved.byFingerprint(fingerprint);
    final canSave = _saved.isReady;
    final busy = _saved.isSaving(fingerprint) ||
        (saved != null && _saved.isFavoriteBusy(saved.id));
    if (busy) {
      return const Padding(
        padding: EdgeInsets.all(12),
        child: SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (saved != null)
          Text(
            'Kaydedildi',
            key: ValueKey('suggestion-saved-$index'),
            style: Theme.of(context)
                .textTheme
                .labelSmall
                ?.copyWith(color: colors.primary),
          ),
        IconButton(
          key: ValueKey('save-suggestion-$index'),
          tooltip: saved != null ? 'Kaydedildi' : 'Kombini kaydet',
          onPressed:
              canSave ? () => _saveSuggestion(suggested, saved) : null,
          icon: Icon(
            saved != null ? Icons.bookmark : Icons.bookmark_border,
            color: saved != null ? colors.primary : null,
          ),
        ),
        IconButton(
          key: ValueKey('favorite-suggestion-$index'),
          tooltip: saved?.isFavorite ?? false
              ? 'Favorilerden çıkar'
              : 'Favorilere ekle',
          onPressed: canSave ? () => _favoriteSuggestion(suggested) : null,
          icon: Icon(
            saved?.isFavorite ?? false
                ? Icons.favorite
                : Icons.favorite_border,
            color: saved?.isFavorite ?? false ? colors.error : null,
          ),
        ),
      ],
    );
  }

  Future<void> _saveSuggestion(
    SuggestedOutfit suggested,
    SavedOutfit? alreadySaved,
  ) async {
    final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    if (alreadySaved != null) {
      messenger.showSnackBar(SnackBar(
        content: Text('Bu kombin "${alreadySaved.name}" adıyla kayıtlı.'),
      ));
      return;
    }
    final input = await showSaveOutfitSheet(
      context,
      defaultName: defaultOutfitName(suggested.items.first.name),
    );
    if (input == null || !mounted) return;
    messenger.hideCurrentSnackBar();
    try {
      await _saved.saveOutfit(
        clothingItemIds: suggested.items.map((item) => item.id).toList(),
        name: input.name,
        notes: input.notes,
        isFavorite: input.isFavorite,
        source: SavedOutfitSource.recommended,
        season: _season,
        occasion: _occasion,
      );
      messenger.showSnackBar(
          const SnackBar(content: Text('Kombin kaydedildi.')));
    } catch (error) {
      messenger.showSnackBar(
          SnackBar(content: Text(savedOutfitErrorMessage(error))));
    }
  }

  /// Favouriting an unsaved recommendation saves it automatically;
  /// unfavouriting keeps the saved outfit.
  Future<void> _favoriteSuggestion(SuggestedOutfit suggested) async {
    final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    final ids = suggested.items.map((item) => item.id).toList();
    final before = _saved.byFingerprint(SavedOutfit.fingerprintOf(ids));
    try {
      await _saved.toggleRecommendationFavorite(
        clothingItemIds: ids,
        defaultName: defaultOutfitName(suggested.items.first.name),
        season: _season,
        occasion: _occasion,
      );
      messenger.showSnackBar(SnackBar(
        content: Text(before == null
            ? 'Kombin kaydedildi ve favorilere eklendi.'
            : before.isFavorite
                ? 'Favorilerden çıkarıldı. Kombin kayıtlı kalmaya devam ediyor.'
                : 'Favorilere eklendi.'),
      ));
    } catch (error) {
      messenger.showSnackBar(
          SnackBar(content: Text(savedOutfitErrorMessage(error))));
    }
  }

  bool _wornToday(List<ClothingItem> items) {
    final fingerprint =
        WearHistoryEntry.fingerprintOf(items.map((item) => item.id));
    return _wear.todaysEntries
        .any((entry) => entry.fingerprint == fingerprint);
  }

  Future<void> _wearSuggestion(SuggestedOutfit suggested) async {
    final ids = suggested.items.map((item) => item.id).toList();
    final saved = _saved.byFingerprint(SavedOutfit.fingerprintOf(ids));
    await startWearFlow(
      context,
      controller: _wear,
      images: _images,
      draft: WearDraft(
        items: suggested.items,
        outfitName:
            saved?.name ?? defaultOutfitName(suggested.items.first.name),
        outfitId: saved?.id,
        source: WearSource.recommended,
      ),
    );
  }

  String _missingPieces() {
    final clean = _wardrobe
        .where((item) => item.laundryStatus == LaundryStatus.clean)
        .where((item) =>
            _season == null || item.seasons.isEmpty ||
            item.seasons.contains(_season))
        .where((item) =>
            _occasion == null || item.occasions.isEmpty ||
            item.occasions.contains(_occasion))
        .toList();
    final categories = clean.map((item) => item.category).toSet();
    if (!categories.contains(ClothingCategory.shoes)) {
      return 'En az bir temiz ayakkabı ekle.';
    }
    if (!categories.contains(ClothingCategory.dresses) &&
        !(categories.contains(ClothingCategory.tops) &&
            categories.contains(ClothingCategory.bottoms))) {
      return 'Temiz üst + alt veya elbise ekle.';
    }
    return 'Seçilen filtrelere uygun temiz parçalar bulunamadı.';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final owner = widget.ownerId ??
        (AuthService.instance.isDemoMode.value
            ? 'demo'
            : AuthService.instance.currentUser?.uid);
    // Only recent weather (≤ 6 h) is passed; otherwise ranking is #13's.
    final weather = _weather.weatherContext;
    final results = owner == null
        ? <SuggestedOutfit>[]
        : _engine.recommend(
            ownerId: owner,
            wardrobe: _wardrobe,
            season: _season,
            occasion: _occasion,
            personalization: _personalization,
            weather: weather,
            usage: _wear.ownerId == owner ? _wear.usageContext : null,
          );
    final missingOuterwear = weather != null &&
        owner != null &&
        results.isNotEmpty &&
        _engine.weatherNeedsOuterwear(weather) &&
        !_hasCleanOuterwear(owner);
    final weatherCompromise = weather != null &&
        results.isNotEmpty &&
        results.first.isWeatherCompromise;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Kombinlerim'),
        centerTitle: false,
        actions: [
          IconButton(
            key: const ValueKey('open-style-box'),
            tooltip: 'Stil Kutusu',
            icon: const Icon(Icons.inventory_2_outlined),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => StyleBoxScreen(images: _images),
            )),
          ),
          IconButton(
            key: const ValueKey('open-wear-history'),
            tooltip: 'Kullanım Geçmişi',
            icon: const Icon(Icons.history),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => WearHistoryScreen(
                controller: _wear,
                images: _images,
              ),
            )),
          ),
          IconButton(
            key: const ValueKey('reload-outfit-suggestions'),
            tooltip: 'Kombinleri Yenile',
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : _reload,
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          tabs: const [
            Tab(key: ValueKey('outfits-tab-suggestions'), text: 'Öneriler'),
            Tab(key: ValueKey('outfits-tab-saved'), text: 'Kaydedilenler'),
            Tab(key: ValueKey('outfits-tab-favorites'), text: 'Favoriler'),
          ],
        ),
      ),
      body: SafeArea(
        child: TabBarView(
          controller: _tabs,
          children: [
            _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(
                    child: TextButton.icon(
                      icon: const Icon(Icons.refresh),
                      onPressed: _reload,
                      label: Text(_error!),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    children: [
                      Text('Gerçek kıyafetlerden öneri',
                          style: theme.textTheme.titleLarge),
                      const SizedBox(height: AppSpacing.xs),
                      const Text(
                        'Öneriler yalnızca dolabındaki temiz parçalarla hazırlanır. '
                        'Yapay zekâ kullanılmaz.',
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        _personalization.hasSignals
                            ? 'Stil tercihlerin ve beğendiğin renkler sıralamaya dahil.'
                            : 'Kişiselleştirmek için Profil’de stil tercihi veya 5 referans kombin seç.',
                        key: const ValueKey('personalization-status'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.primary,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      _weatherStatus(theme, weather),
                      const SizedBox(height: AppSpacing.md),
                      if (_wardrobe.isNotEmpty) ...[
                        Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.sm,
                          children: [
                            // Bounded width + isExpanded keeps long labels
                            // from overflowing on narrow (320 pt) screens.
                            ConstrainedBox(
                              constraints:
                                  const BoxConstraints(maxWidth: 220),
                              child: DropdownButton<ClothingSeason?>(
                              key: const ValueKey('outfits-season-filter'),
                              isExpanded: true,
                              value: _season,
                              hint: const Text('Tüm mevsimler'),
                              items: [
                                const DropdownMenuItem<ClothingSeason?>(
                                  value: null,
                                  child: Text('Tüm mevsimler'),
                                ),
                                ...ClothingSeason.values.map((value) =>
                                    DropdownMenuItem<ClothingSeason?>(
                                      value: value,
                                      child: Text(value.label),
                                    )),
                              ],
                              onChanged: (value) =>
                                  setState(() => _season = value),
                            ),
                            ),
                            ConstrainedBox(
                              constraints:
                                  const BoxConstraints(maxWidth: 220),
                              child: DropdownButton<ClothingOccasion?>(
                              key: const ValueKey('outfits-occasion-filter'),
                              isExpanded: true,
                              value: _occasion,
                              hint: const Text('Tüm kullanım alanları'),
                              items: [
                                const DropdownMenuItem<ClothingOccasion?>(
                                  value: null,
                                  child: Text('Tüm kullanım alanları'),
                                ),
                                ...ClothingOccasion.values.map((value) =>
                                    DropdownMenuItem<ClothingOccasion?>(
                                      value: value,
                                      child: Text(value.label),
                                    )),
                              ],
                              onChanged: (value) =>
                                  setState(() => _occasion = value),
                            ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.md),
                      ],
                      if (results.isEmpty) ...[
                        const SizedBox(height: AppSpacing.xl),
                        Center(
                          child: Icon(
                            Icons.auto_awesome_outlined,
                            size: 60,
                            color: colors.primary,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Text(
                          'Henüz oluşturulmuş bir kombin yok',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          !_hasAccount
                              ? 'Kombin oluşturmak için giriş yap veya demo modunu aç.'
                              : _wardrobe.isEmpty
                                  ? 'Önce Dolabım ekranına kıyafetlerini ekle.'
                                  : _missingPieces(),
                          textAlign: TextAlign.center,
                        ),
                      ] else ...[
                        if (weatherCompromise)
                          _notice(
                            theme,
                            'outfits-weather-compromise',
                            'Bugünkü havaya tam uygun parça bulunamadı; '
                                'temiz kıyafetlerinden en uygun alternatifler '
                                'gösteriliyor.',
                          ),
                        if (missingOuterwear)
                          _notice(
                            theme,
                            'outfits-no-outerwear',
                            'Bu hava için dolabında uygun temiz dış giyim '
                                'bulunamadı. Mont, ceket veya yağmurluk '
                                'eklersen kombinlere dahil edilir.',
                          ),
                        Text(
                          '${results.length} kombin önerisi',
                          key: const ValueKey('outfit-suggestion-count'),
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        ...results.asMap().entries.map((entry) {
                          final suggested = entry.value;
                          return Card(
                            key: ValueKey('suggestion-${entry.key}'),
                            margin: const EdgeInsets.only(
                              bottom: AppSpacing.md,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(AppSpacing.md),
                              child: Column(
                                crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          'Kombin ${entry.key + 1}',
                                          style: theme.textTheme.titleMedium,
                                        ),
                                      ),
                                      _suggestionActions(
                                          entry.key, suggested),
                                    ],
                                  ),
                                  const SizedBox(height: AppSpacing.sm),
                                  ...suggested.items.map((item) => Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: AppSpacing.xs,
                                        ),
                                        child: Row(
                                          children: [
                                            Icon(Icons.checkroom_outlined,
                                                color: colors.primary,
                                                size: 20),
                                            const SizedBox(width: AppSpacing.sm),
                                            Expanded(
                                              child: Text(
                                                '${item.name} · ${item.category.label} '
                                                '· ${item.color}',
                                              ),
                                            ),
                                          ],
                                        ),
                                      )),
                                  const SizedBox(height: AppSpacing.sm),
                                  Wrap(
                                    spacing: AppSpacing.sm,
                                    runSpacing: AppSpacing.xs,
                                    children: suggested.reasons.map((reason) =>
                                        Chip(label: Text(reason))).toList(),
                                  ),
                                  Align(
                                    alignment: Alignment.centerRight,
                                    child: WearTodayButton(
                                      key: ValueKey('wear-suggestion-${entry.key}'),
                                      worn: _wornToday(suggested.items),
                                      onPressed: () =>
                                          _wearSuggestion(suggested),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }),
                      ],
                    ],
                  ),
            SavedOutfitsTab(
              controller: _saved,
              images: _images,
              wearHistoryController: _wear,
            ),
            SavedOutfitsTab(
              controller: _saved,
              favoritesOnly: true,
              images: _images,
              wearHistoryController: _wear,
            ),
          ],
        ),
      ),
    );
  }
}
