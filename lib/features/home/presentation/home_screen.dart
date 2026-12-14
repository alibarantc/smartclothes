import 'package:flutter/material.dart';
import 'package:smartclothes/core/constants/app_constants.dart';
import 'package:smartclothes/core/widgets/smart_card.dart';
import 'package:smartclothes/core/widgets/smart_section_header.dart';
import 'package:smartclothes/features/home/presentation/home_today_outfit.dart';
import 'package:smartclothes/features/notifications/presentation/notification_settings_screen.dart';
import 'package:smartclothes/features/style_box/controllers/style_box_controller.dart';
import 'package:smartclothes/features/style_box/presentation/home_style_box_section.dart';
import 'package:smartclothes/features/wear_history/controllers/wear_history_controller.dart';
import 'package:smartclothes/features/wear_history/presentation/home_usage_summary.dart';
import 'package:smartclothes/features/saved_outfits/controllers/saved_outfits_controller.dart';
import 'package:smartclothes/features/saved_outfits/presentation/home_saved_outfits_section.dart';
import 'package:smartclothes/features/weather/controllers/weather_controller.dart';
import 'package:smartclothes/features/weather/presentation/weather_card.dart';

/// Home: today's suggested outfit and the weather first, then short
/// sections (usage, saved outfits, Stil Kutusu) and shortcuts.
class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    this.onNavigateToTab,
    this.weatherController,
    this.savedOutfitsController,
    this.wearHistoryController,
    this.styleBoxController,
  });

  /// Optional callback to navigate to a specific tab index in the main shell.
  final ValueChanged<int>? onNavigateToTab;

  /// Weather state shared with the outfit screen; defaults to the app-wide
  /// [WeatherController.instance].
  final WeatherController? weatherController;

  /// Saved outfits shared with the Kombinler tab; defaults to
  /// [SavedOutfitsController.instance].
  final SavedOutfitsController? savedOutfitsController;

  /// Defaults to [WearHistoryController.instance].
  final WearHistoryController? wearHistoryController;

  /// Defaults to [StyleBoxController.instance].
  final StyleBoxController? styleBoxController;

  static const _months = [
    'Ocak',
    'Şubat',
    'Mart',
    'Nisan',
    'Mayıs',
    'Haziran',
    'Temmuz',
    'Ağustos',
    'Eylül',
    'Ekim',
    'Kasım',
    'Aralık',
  ];
  static const _days = [
    'Pazartesi',
    'Salı',
    'Çarşamba',
    'Perşembe',
    'Cuma',
    'Cumartesi',
    'Pazar',
  ];

  void _openOutfits(int tab) {
    (savedOutfitsController ?? SavedOutfitsController.instance)
        .requestedTab
        .value = tab;
    onNavigateToTab?.call(2);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final now = DateTime.now();
    final date =
        '${now.day} ${_months[now.month - 1]}, ${_days[now.weekday - 1]}';

    return Scaffold(
      appBar: AppBar(
        title: const Text(AppConstants.appName),
        actions: [
          IconButton(
            key: const ValueKey('home-open-notifications'),
            icon: const Icon(Icons.notifications_none_rounded),
            tooltip: 'Bildirimler',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const NotificationSettingsScreen(),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.md, 0, AppSpacing.md, AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Today: date, question, the suggested outfit (with the
              //    weather it was ranked for) and the weather itself.
              Text(date,
                  style: theme.textTheme.labelLarge
                      ?.copyWith(color: colorScheme.onSurfaceVariant)),
              const SizedBox(height: 2),
              Semantics(
                header: true,
                child: Text('Bugün ne giysem?',
                    style: theme.textTheme.headlineMedium),
              ),
              const SizedBox(height: AppSpacing.md),
              const SmartSectionHeader(
                title: 'Günün Kombin Önerisi',
                subtitle: 'Temiz kıyafetlerin, tarzın ve hava durumuna göre',
              ),
              HomeTodayOutfit(
                weatherController: weatherController,
                wearHistoryController: wearHistoryController,
                onOpenOutfits: () => _openOutfits(0),
                onAddClothes: () => onNavigateToTab?.call(1),
              ),
              const SizedBox(height: AppSpacing.lg),
              const SmartSectionHeader(
                title: 'Hava Durumu',
                subtitle: 'Konumuna veya seçtiğin şehre göre',
              ),
              WeatherCard(controller: weatherController),
              const SizedBox(height: AppSpacing.lg),

              // 2. Short sections (each appears only with a session).
              HomeUsageSummary(
                controller: wearHistoryController,
                onOpenOutfits: () => _openOutfits(0),
              ),
              HomeSavedOutfitsSection(
                controller: savedOutfitsController,
                onOpenOutfitsTab: _openOutfits,
              ),
              HomeStyleBoxSection(
                controller: styleBoxController,
                onAddClothes: () => onNavigateToTab?.call(1),
              ),
              const SizedBox(height: AppSpacing.lg),

              // 3. Shortcuts.
              const SmartSectionHeader(
                title: 'Hızlı Erişim',
                subtitle: 'Dolabına ve kombinlerine hızlıca göz at',
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _Shortcut(
                      icon: Icons.checkroom_rounded,
                      title: 'Dolabım',
                      subtitle: 'Kıyafetlerini yönet',
                      onTap: () => onNavigateToTab?.call(1),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: _Shortcut(
                      icon: Icons.auto_awesome_rounded,
                      title: 'Kombinler',
                      subtitle: 'Koleksiyonunu keşfet',
                      onTap: () => onNavigateToTab?.call(2),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Shortcut extends StatelessWidget {
  const _Shortcut({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return SmartCard(
      onTap: onTap,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: colors.primary),
          const SizedBox(height: AppSpacing.sm),
          Text(title, style: theme.textTheme.titleSmall),
          Text(subtitle,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: colors.onSurfaceVariant)),
        ],
      ),
    );
  }
}
