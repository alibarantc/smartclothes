import 'dart:async';

import 'package:flutter/material.dart';
import 'package:smartclothes/features/weather/services/weather_gateway.dart';
import 'package:smartclothes/core/constants/app_constants.dart';
import 'package:smartclothes/features/weather/models/weather_location.dart';
import 'package:smartclothes/features/weather/services/geocoding_service.dart';
import 'package:smartclothes/features/weather/services/weather_service.dart';

/// What the user picked in the city sheet.
class CitySearchResult {
  const CitySearchResult.city(WeatherLocation this.city)
      : useDeviceLocation = false;

  const CitySearchResult.deviceLocation()
      : city = null,
        useDeviceLocation = true;

  final WeatherLocation? city;
  final bool useDeviceLocation;
}

Future<CitySearchResult?> showCitySearchSheet(
  BuildContext context, {
  GeocodingService? geocoding,
  bool offerDeviceLocation = true,
}) {
  return showModalBottomSheet<CitySearchResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => CitySearchSheet(
      geocoding: geocoding ?? OpenMeteoGeocodingService(),
      offerDeviceLocation: offerDeviceLocation,
    ),
  );
}

/// City search with debounce. Results of an older query can never replace
/// the results of a newer one.
class CitySearchSheet extends StatefulWidget {
  const CitySearchSheet({
    super.key,
    required this.geocoding,
    this.offerDeviceLocation = true,
    this.debounce = const Duration(milliseconds: 400),
  });

  final GeocodingService geocoding;
  final bool offerDeviceLocation;
  final Duration debounce;

  @override
  State<CitySearchSheet> createState() => _CitySearchSheetState();
}

class _CitySearchSheetState extends State<CitySearchSheet> {
  final _queryController = TextEditingController();
  Timer? _debounceTimer;
  int _latestRequest = 0;
  bool _loading = false;
  String? _error;
  String _searchedQuery = '';
  List<WeatherLocation> _results = const <WeatherLocation>[];

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _queryController.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounceTimer?.cancel();
    final requestId = ++_latestRequest;
    final query = value.trim();
    if (query.length < OpenMeteoGeocodingService.minimumQueryLength) {
      setState(() {
        _loading = false;
        _error = null;
        _searchedQuery = '';
        _results = const <WeatherLocation>[];
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    _debounceTimer = Timer(widget.debounce, () => _search(query, requestId));
  }

  Future<void> _search(String query, int requestId) async {
    try {
      final results = await widget.geocoding.searchCities(query);
      if (!mounted || requestId != _latestRequest) return;
      setState(() {
        _loading = false;
        _searchedQuery = query;
        _results = results;
      });
    } on WeatherException catch (error) {
      if (!mounted || requestId != _latestRequest) return;
      setState(() {
        _loading = false;
        _searchedQuery = query;
        _results = const <WeatherLocation>[];
        _error = error.userMessage;
      });
    } catch (_) {
      if (!mounted || requestId != _latestRequest) return;
      setState(() {
        _loading = false;
        _searchedQuery = query;
        _results = const <WeatherLocation>[];
        _error = 'Şehir araması yapılamadı. Tekrar dene.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.only(
        left: AppSpacing.md,
        right: AppSpacing.md,
        bottom: bottomInset + AppSpacing.md,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Konum seç', style: theme.textTheme.titleMedium),
          const SizedBox(height: AppSpacing.sm),
          if (widget.offerDeviceLocation)
            ListTile(
              key: const ValueKey('city-sheet-use-device'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.my_location),
              title: const Text('Mevcut konumumu kullan'),
              subtitle: const Text(
                'Konum yalnızca uygulama açıkken hava durumu için kullanılır.',
              ),
              onTap: () => Navigator.of(context)
                  .pop(const CitySearchResult.deviceLocation()),
            ),
          TextField(
            key: const ValueKey('city-search-field'),
            controller: _queryController,
            autofocus: true,
            textInputAction: TextInputAction.search,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Şehir ara',
              hintText: 'Örn. İstanbul, Muğla, Şanlıurfa',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: _onQueryChanged,
          ),
          const SizedBox(height: AppSpacing.sm),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(AppSpacing.md),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_error != null)
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Text(
                _error!,
                key: const ValueKey('city-search-error'),
                textAlign: TextAlign.center,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            )
          else if (_searchedQuery.isNotEmpty && _results.isEmpty)
            const Padding(
              padding: EdgeInsets.all(AppSpacing.md),
              child: Text(
                'Sonuç bulunamadı.',
                key: ValueKey('city-search-empty'),
                textAlign: TextAlign.center,
              ),
            )
          else
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 360),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: _results.length,
                  itemBuilder: (context, index) {
                    final city = _results[index];
                    return ListTile(
                      key: ValueKey('city-result-$index'),
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.location_city_outlined),
                      title: Text(city.label),
                      subtitle: city.detail.isEmpty ? null : Text(city.detail),
                      onTap: () => Navigator.of(context)
                          .pop(CitySearchResult.city(city)),
                    );
                  },
                ),
              ),
            ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            useWeatherGateway
                ? 'Şehir araması: WeatherAPI.com'
                : 'Şehir araması: Open-Meteo Geocoding API',
            style: theme.textTheme.labelSmall,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
