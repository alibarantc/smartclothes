import 'package:flutter/material.dart';
import 'package:smartclothes/features/weather/services/weather_gateway.dart';
import 'package:smartclothes/core/constants/app_constants.dart';
import 'package:smartclothes/core/widgets/smart_card.dart';
import 'package:smartclothes/features/auth/services/auth_service.dart';
import 'package:smartclothes/features/weather/controllers/weather_controller.dart';
import 'package:smartclothes/features/weather/models/weather_model.dart';
import 'package:smartclothes/features/weather/presentation/city_search_sheet.dart';
import 'package:smartclothes/features/weather/services/geocoding_service.dart';

/// Formats a temperature without decimals, e.g. `-3°C`.
String formatTemperature(double value) => '${value.round()}°C';

/// `14:05` for today, `12.12 14:05` for older data.
String formatUpdateTime(DateTime time, DateTime now) {
  final local = time.toLocal();
  final current = now.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  final clock = '${two(local.hour)}:${two(local.minute)}';
  final sameDay = local.year == current.year &&
      local.month == current.month &&
      local.day == current.day;
  return sameDay ? clock : '${two(local.day)}.${two(local.month)} $clock';
}

/// Home screen weather card. It never blocks the home screen: it loads on
/// its own and shows nothing invented while the user has not chosen a
/// location.
class WeatherCard extends StatefulWidget {
  const WeatherCard({
    super.key,
    this.controller,
    this.identity,
    this.geocoding,
  });

  /// Defaults to [WeatherController.instance].
  final WeatherController? controller;

  /// Storage identity; defaults to the signed-in user, `demo` or `guest`.
  final String? identity;
  final GeocodingService? geocoding;

  @override
  State<WeatherCard> createState() => _WeatherCardState();
}

class _WeatherCardState extends State<WeatherCard> {
  late WeatherController _controller;

  @override
  void initState() {
    super.initState();
    _controller = widget.controller ?? WeatherController.instance;
    _controller.addListener(_onChanged);
    _scheduleInitialize();
  }

  @override
  void didUpdateWidget(covariant WeatherCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.controller ?? WeatherController.instance;
    if (!identical(next, _controller)) {
      _controller.removeListener(_onChanged);
      _controller = next;
      _controller.addListener(_onChanged);
    }
    if (oldWidget.identity != widget.identity ||
        oldWidget.controller != widget.controller) {
      _scheduleInitialize();
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    super.dispose();
  }

  /// Runs after the frame so that state changes never happen during build.
  void _scheduleInitialize() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _controller.initialize(_identity());
    });
  }

  String _identity() {
    final explicit = widget.identity;
    if (explicit != null) return explicit;
    final auth = AuthService.instance;
    return WeatherController.identityFor(
      auth.isDemoMode.value ? 'demo' : auth.currentUser?.uid,
    );
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _chooseLocation() async {
    final result = await showCitySearchSheet(
      context,
      geocoding: widget.geocoding,
    );
    if (!mounted || result == null) return;
    final city = result.city;
    if (result.useDeviceLocation) {
      await _controller.useDeviceLocation();
    } else if (city != null) {
      await _controller.selectCity(city);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = _controller.state;
    final weather = state.weather;
    final Widget content;
    if (weather != null &&
        (state.status == WeatherStatus.success ||
            state.status == WeatherStatus.offline ||
            state.status == WeatherStatus.loading)) {
      content = _WeatherDetails(
        state: state,
        weather: weather,
        now: _controller.now(),
        isStale: _controller.hasStaleWeather,
        onRefresh: state.isLoading ? null : _controller.refresh,
        onChangeLocation: state.isLoading ? null : _chooseLocation,
      );
    } else {
      content = switch (state.status) {
        WeatherStatus.idle => _Prompt(
            onUseLocation: _controller.useDeviceLocation,
            onChooseCity: _chooseLocation,
          ),
        WeatherStatus.loading => const _Loading(),
        WeatherStatus.permissionDenied => _Problem(
            key: const ValueKey('weather-permission-denied'),
            icon: Icons.location_off_outlined,
            title: 'Konum izni verilmedi',
            message: 'Hava durumunu görmek için konum iznini tekrar '
                'isteyebilir veya bir şehir seçebilirsin.',
            actions: [
              _Action(
                  'Tekrar dene', Icons.refresh, _controller.useDeviceLocation),
              _Action('Şehir seç', Icons.location_city, _chooseLocation),
            ],
          ),
        WeatherStatus.permissionDeniedForever => _Problem(
            key: const ValueKey('weather-permission-denied-forever'),
            icon: Icons.location_disabled_outlined,
            title: 'Konum izni kapalı',
            message: 'Konum izni kalıcı olarak reddedildi. Ayarlardan izin '
                'verebilir veya bir şehir seçebilirsin.',
            actions: [
              _Action('Ayarları aç', Icons.settings_outlined,
                  _controller.openAppSettings),
              _Action('Şehir seç', Icons.location_city, _chooseLocation),
            ],
          ),
        WeatherStatus.locationDisabled => _Problem(
            key: const ValueKey('weather-location-disabled'),
            icon: Icons.gps_off_outlined,
            title: 'Konum servisleri kapalı',
            message: 'Konumu açabilir veya hava durumu için bir şehir '
                'seçebilirsin.',
            actions: [
              _Action('Konum ayarları', Icons.settings_outlined,
                  _controller.openLocationSettings),
              _Action(
                  'Tekrar dene', Icons.refresh, _controller.useDeviceLocation),
              _Action('Şehir seç', Icons.location_city, _chooseLocation),
            ],
          ),
        WeatherStatus.error ||
        WeatherStatus.success ||
        WeatherStatus.offline =>
          _Problem(
            key: const ValueKey('weather-error'),
            icon: Icons.cloud_off_outlined,
            title: 'Hava durumu alınamadı',
            message: state.message ?? 'Bir sorun oluştu. Tekrar dene.',
            actions: [
              _Action('Tekrar dene', Icons.refresh, _controller.refresh),
              _Action('Şehir seç', Icons.location_city, _chooseLocation),
            ],
          ),
      };
    }

    return SmartCard(
      key: const ValueKey('weather-card'),
      child: content,
    );
  }
}

class _Action {
  const _Action(this.label, this.icon, this.onPressed);

  final String label;
  final IconData icon;
  final Future<Object?> Function() onPressed;
}

class _ActionButtons extends StatelessWidget {
  const _ActionButtons({required this.actions});

  final List<_Action> actions;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.xs,
      children: [
        for (var index = 0; index < actions.length; index++)
          index == 0
              ? FilledButton.tonalIcon(
                  onPressed: actions[index].onPressed,
                  icon: Icon(actions[index].icon, size: 18),
                  label: Text(actions[index].label),
                )
              : OutlinedButton.icon(
                  onPressed: actions[index].onPressed,
                  icon: Icon(actions[index].icon, size: 18),
                  label: Text(actions[index].label),
                ),
      ],
    );
  }
}

class _Prompt extends StatelessWidget {
  const _Prompt({required this.onUseLocation, required this.onChooseCity});

  final Future<void> Function() onUseLocation;
  final Future<void> Function() onChooseCity;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      key: const ValueKey('weather-prompt'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.wb_sunny_outlined,
                size: 30, color: theme.colorScheme.primary),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Text(
                'Kombinlerin havaya göre sıralansın',
                style: theme.textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Konum yalnızca uygulama açıkken kullanılır, arka planda takip '
          'edilmez. İstersen şehir seçebilirsin.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        _ActionButtons(actions: [
          _Action('Konumumu kullan', Icons.my_location, onUseLocation),
          _Action('Şehir seç', Icons.location_city, onChooseCity),
        ]),
      ],
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) {
    return const Row(
      key: ValueKey('weather-loading'),
      children: [
        SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        SizedBox(width: AppSpacing.md),
        Expanded(child: Text('Hava durumu alınıyor…')),
      ],
    );
  }
}

class _Problem extends StatelessWidget {
  const _Problem({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    required this.actions,
  });

  final IconData icon;
  final String title;
  final String message;
  final List<_Action> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 28, color: theme.colorScheme.error),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Text(
                title,
                style: theme.textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(message, style: theme.textTheme.bodySmall),
        const SizedBox(height: AppSpacing.md),
        _ActionButtons(actions: actions),
      ],
    );
  }
}

class _WeatherDetails extends StatelessWidget {
  const _WeatherDetails({
    required this.state,
    required this.weather,
    required this.now,
    required this.isStale,
    required this.onRefresh,
    required this.onChangeLocation,
  });

  final WeatherState state;
  final WeatherModel weather;
  final DateTime now;
  final bool isStale;
  final VoidCallback? onRefresh;
  final VoidCallback? onChangeLocation;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final location = state.location;
    final apparent = weather.apparentTemperature;
    final dailyMin = weather.dailyMin;
    final dailyMax = weather.dailyMax;
    final humidity = weather.humidity;
    final wind = weather.windSpeed;
    final precipitation = weather.precipitation;

    return Column(
      key: const ValueKey('weather-success'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: colors.primaryContainer,
                borderRadius: AppRadius.roundedMd,
              ),
              child:
                  Icon(weather.condition.icon, size: 30, color: colors.primary),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    formatTemperature(weather.temperature),
                    key: const ValueKey('weather-temperature'),
                    style: theme.textTheme.headlineSmall
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  Text(
                    weather.description,
                    key: const ValueKey('weather-description'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            if (state.isLoading)
              const Padding(
                padding: EdgeInsets.all(AppSpacing.sm),
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else
              IconButton(
                key: const ValueKey('weather-refresh'),
                tooltip: 'Hava durumunu yenile',
                icon: const Icon(Icons.refresh),
                onPressed: onRefresh,
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Row(
          children: [
            Icon(
              location?.isDeviceLocation ?? false
                  ? Icons.my_location
                  : Icons.location_city_outlined,
              size: 18,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Text(
                location?.fullLabel ?? 'Konum',
                key: const ValueKey('weather-location-label'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            TextButton(
              key: const ValueKey('weather-change-location'),
              onPressed: onChangeLocation,
              child: const Text('Değiştir'),
            ),
          ],
        ),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          children: [
            if (apparent != null)
              _Metric(Icons.thermostat,
                  'Hissedilen ${formatTemperature(apparent)}'),
            if (dailyMin != null && dailyMax != null)
              _Metric(
                Icons.swap_vert,
                'En düşük ${formatTemperature(dailyMin)} · '
                'En yüksek ${formatTemperature(dailyMax)}',
              ),
            if (humidity != null)
              _Metric(Icons.water_drop_outlined, 'Nem %$humidity'),
            if (wind != null)
              _Metric(Icons.air, 'Rüzgar ${wind.round()} km/sa'),
            if (precipitation != null && precipitation > 0)
              _Metric(Icons.umbrella_outlined,
                  'Yağış ${precipitation.toStringAsFixed(1)} mm'),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        if (state.status == WeatherStatus.offline)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.xs),
            child: Text(
              'Çevrimdışı: son başarılı veri gösteriliyor.',
              key: const ValueKey('weather-offline'),
              style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
            ),
          ),
        if (isStale)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.xs),
            child: Text(
              'Veri 6 saatten eski; kombin önerilerinde kullanılmıyor.',
              key: const ValueKey('weather-stale'),
              style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
            ),
          ),
        Text(
          'Son güncelleme: ${formatUpdateTime(weather.fetchedAt, now)}',
          key: const ValueKey('weather-updated-at'),
          style: theme.textTheme.bodySmall
              ?.copyWith(color: colors.onSurfaceVariant),
        ),
        Text(
          useWeatherGateway
              ? 'Hava verisi: WeatherAPI.com'
              : 'Hava verisi: Open-Meteo.com (CC BY 4.0)',
          style: theme.textTheme.labelSmall
              ?.copyWith(color: colors.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: AppRadius.roundedSm,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: theme.colorScheme.primary),
          const SizedBox(width: AppSpacing.xs),
          Flexible(
            child: Text(text, style: theme.textTheme.bodySmall),
          ),
        ],
      ),
    );
  }
}
