import 'package:flutter/material.dart';
import 'package:smartclothes/core/constants/app_constants.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';
import 'package:smartclothes/features/wear_history/controllers/wear_history_controller.dart';
import 'package:smartclothes/features/wear_history/models/wear_history_entry.dart';
import 'package:smartclothes/features/wear_history/presentation/wear_entry_detail_screen.dart';
import 'package:smartclothes/features/wear_history/presentation/widgets/wear_confirm_sheet.dart';
import 'package:smartclothes/features/wear_history/presentation/widgets/wear_formatting.dart';
import 'package:smartclothes/features/wear_history/services/wardrobe_usage_statistics_service.dart';
import 'package:smartclothes/features/wear_history/services/wear_tracking_service.dart';

/// "Kullanım Bilgileri" on a garment's detail: counters from the garment
/// itself, last-30-day count from the loaded window, and its latest records
/// (one query, cached). Includes the single-item "Bugün Giydim".
class GarmentUsageSection extends StatefulWidget {
  const GarmentUsageSection({
    super.key,
    required this.item,
    this.controller,
    this.images,
    this.enabled = true,
  });

  /// The garment as currently stored.
  final ClothingItem item;
  final WearHistoryController? controller;
  final WardrobeImageStore? images;
  final bool enabled;

  @override
  State<GarmentUsageSection> createState() => _GarmentUsageSectionState();
}

class _GarmentUsageSectionState extends State<GarmentUsageSection> {
  static const _statistics = WardrobeUsageStatisticsService();
  late final WearHistoryController _wear =
      widget.controller ?? WearHistoryController.instance;
  Future<List<WearHistoryEntry>>? _recent;
  int _seenTotal = -1;

  @override
  void initState() {
    super.initState();
    _wear.addListener(_onChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      if (_wear.ownerId != widget.item.ownerId || !_wear.isReady) {
        await _wear.initialize(widget.item.ownerId);
      }
      if (mounted) _loadRecent();
    });
  }

  @override
  void dispose() {
    _wear.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (!mounted) return;
    if (_seenTotal != _wear.totalEntries && _wear.isReady) _loadRecent();
    setState(() {});
  }

  void _loadRecent() {
    if (_wear.ownerId != widget.item.ownerId) return;
    _seenTotal = _wear.totalEntries;
    setState(() {
      _recent = _wear.entriesForGarment(widget.item.id, limit: 5);
    });
  }

  Future<void> _wearToday() => startWearFlow(
        context,
        controller: _wear,
        images: widget.images,
        draft: WearDraft(
          items: [widget.item],
          outfitName: widget.item.name,
          source: WearSource.singleItem,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final now = _wear.now();
    final usage = _statistics.compute(
      wardrobe: [widget.item],
      recentEntries:
          _wear.ownerId == widget.item.ownerId ? _wear.recentEntries : [],
      totalEntries: 0,
      now: now,
    ).garments[widget.item.id]!;
    final last = usage.lastWornAt;

    Widget stat(String key, String label, String value) => Expanded(
          child: Column(
            children: [
              Text(value,
                  key: ValueKey('garment-usage-$key'),
                  style: theme.textTheme.titleMedium,
                  textAlign: TextAlign.center),
              Text(label,
                  style: theme.textTheme.bodySmall,
                  textAlign: TextAlign.center),
            ],
          ),
        );

    return Card(
      key: const ValueKey('garment-usage-section'),
      margin: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Kullanım Bilgileri',
                      style: theme.textTheme.titleMedium),
                ),
                FilledButton.tonalIcon(
                  key: const ValueKey('garment-wear-today'),
                  onPressed: widget.enabled ? _wearToday : null,
                  icon: const Icon(Icons.checkroom, size: 18),
                  label: const Text('Bugün Giydim'),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            if (usage.neverWorn)
              Text(
                'Bu parçayı henüz giymedin.',
                key: const ValueKey('garment-usage-never'),
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: colors.onSurfaceVariant),
              )
            else ...[
              Row(
                children: [
                  stat('total', 'Toplam giyilme', '${usage.wearCount}'),
                  stat('last30', 'Son 30 gün', '${usage.wornLast30Days}'),
                  stat(
                    'since',
                    'Son giyilme',
                    usage.daysSinceLastWorn == null
                        ? '—'
                        : formatDaysAgo(usage.daysSinceLastWorn!),
                  ),
                ],
              ),
              if (last != null)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: Text(
                    'Son giyildiği tarih: '
                    '${formatLongDate(last.toLocal())}',
                    key: const ValueKey('garment-usage-last-date'),
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              const SizedBox(height: AppSpacing.sm),
              Text('Son kayıtlar', style: theme.textTheme.titleSmall),
              FutureBuilder<List<WearHistoryEntry>>(
                future: _recent,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Padding(
                      padding: EdgeInsets.all(AppSpacing.sm),
                      child: LinearProgressIndicator(),
                    );
                  }
                  if (snapshot.hasError) {
                    return TextButton(
                      onPressed: _loadRecent,
                      child: const Text('Kayıtlar yüklenemedi. Tekrar dene'),
                    );
                  }
                  final entries = snapshot.data ?? const [];
                  if (entries.isEmpty) {
                    return Text('Kayıt bulunamadı.',
                        style: theme.textTheme.bodySmall);
                  }
                  return Column(
                    children: [
                      for (final entry in entries)
                        ListTile(
                          key: ValueKey('garment-usage-entry-${entry.id}'),
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.history, size: 20),
                          title: Text(entry.outfitName,
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(formatDayLabel(entry.localDate, now)),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => WearEntryDetailScreen(
                                controller: _wear,
                                entry: entry,
                                images: widget.images,
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}
