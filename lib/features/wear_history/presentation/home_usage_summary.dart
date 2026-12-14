import 'package:flutter/material.dart';
import 'package:smartclothes/core/constants/app_constants.dart';
import 'package:smartclothes/core/widgets/smart_card.dart';
import 'package:smartclothes/features/auth/services/auth_service.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';
import 'package:smartclothes/features/wear_history/controllers/wear_history_controller.dart';
import 'package:smartclothes/features/wear_history/presentation/wear_history_screen.dart';
import 'package:smartclothes/features/wear_history/presentation/widgets/wear_formatting.dart';

/// Compact usage summary for the home screen: today's outfit (or "Bugün ne
/// giydin?"), this month's outfits, wardrobe usage and the last outfit worn.
/// Hidden without a signed-in or demo user.
class HomeUsageSummary extends StatefulWidget {
  const HomeUsageSummary({
    super.key,
    this.controller,
    this.ownerId,
    this.images,
    this.onOpenOutfits,
  });

  final WearHistoryController? controller;
  final String? ownerId;
  final WardrobeImageStore? images;

  /// Opens the recommendations (for "Bugün ne giydin?").
  final VoidCallback? onOpenOutfits;

  @override
  State<HomeUsageSummary> createState() => _HomeUsageSummaryState();
}

class _HomeUsageSummaryState extends State<HomeUsageSummary> {
  late final WearHistoryController _wear =
      widget.controller ?? WearHistoryController.instance;

  @override
  void initState() {
    super.initState();
    _wear.addListener(_onChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final auth = AuthService.instance;
      final owner = widget.ownerId ??
          (auth.isDemoMode.value ? 'demo' : auth.currentUser?.uid);
      _wear.initialize(owner);
    });
  }

  @override
  void dispose() {
    _wear.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  void _openHistory() => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) =>
            WearHistoryScreen(controller: _wear, images: widget.images),
      ));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (_wear.status == WearHistoryStatus.unavailable) {
      return const SizedBox.shrink();
    }
    final Widget content;
    if (_wear.status == WearHistoryStatus.loading ||
        (_wear.status == WearHistoryStatus.ready &&
            _wear.wardrobeById == null)) {
      content = const Center(
        child: Padding(
          padding: EdgeInsets.all(AppSpacing.sm),
          child: CircularProgressIndicator(),
        ),
      );
    } else if (_wear.status == WearHistoryStatus.error) {
      content = Row(
        children: [
          const Expanded(child: Text('Kullanım bilgileri yüklenemedi.')),
          TextButton(
            key: const ValueKey('home-usage-retry'),
            onPressed: _wear.refresh,
            child: const Text('Tekrar dene'),
          ),
        ],
      );
    } else {
      final stats = _wear.statistics;
      final today = _wear.todaysEntries;
      final latest = _wear.latestEntry;
      Widget metric(String key, String value, String label) => Expanded(
            child: Column(
              children: [
                Text(value,
                    key: ValueKey('home-usage-$key'),
                    style: theme.textTheme.titleLarge
                        ?.copyWith(color: colors.primary)),
                Text(label,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall),
              ],
            ),
          );
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(today.isEmpty ? Icons.help_outline : Icons.check_circle,
                  color: colors.primary),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  today.isEmpty
                      ? 'Bugün ne giydin?'
                      : 'Bugün: ${today.map((e) => e.outfitName).join(', ')}',
                  key: const ValueKey('home-usage-today'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
              ),
            ],
          ),
          if (today.isEmpty && widget.onOpenOutfits != null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                key: const ValueKey('home-usage-pick'),
                onPressed: widget.onOpenOutfits,
                child: const Text('Kombin seç'),
              ),
            ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              metric('month', '${stats.outfitsThisMonth}', 'Bu ay kombin'),
              metric('percent', '%${stats.usagePercent.round()}',
                  'Dolap kullanımı (30 gün)'),
              metric('total', '${stats.totalEntries}', 'Toplam kayıt'),
            ],
          ),
          if (latest != null && today.isEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Son giyilen: ${latest.outfitName} · '
              '${formatDayLabel(latest.localDate, _wear.now())}',
              key: const ValueKey('home-usage-latest'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall,
            ),
          ],
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              key: const ValueKey('home-usage-open-history'),
              onPressed: _openHistory,
              icon: const Icon(Icons.history, size: 18),
              label: const Text('Kullanım Geçmişine Git'),
            ),
          ),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
      child:
          SmartCard(key: const ValueKey('home-usage-summary'), child: content),
    );
  }
}
