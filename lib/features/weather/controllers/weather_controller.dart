import 'package:flutter/foundation.dart';
import 'package:smartclothes/features/weather/models/weather_context.dart';
import 'package:smartclothes/features/weather/models/weather_location.dart';
import 'package:smartclothes/features/weather/models/weather_model.dart';
import 'package:smartclothes/features/weather/repositories/weather_repository.dart';
import 'package:smartclothes/features/weather/services/location_service.dart';
import 'package:smartclothes/features/weather/services/weather_location_store.dart';
import 'package:smartclothes/features/weather/services/weather_service.dart';

enum WeatherStatus {
  /// No location choice yet: the card asks the user what to do.
  idle,
  loading,
  success,

  /// Showing the last successful data because a refresh failed offline.
  offline,
  permissionDenied,
  permissionDeniedForever,
  locationDisabled,
  error,
}

@immutable
class WeatherState {
  const WeatherState({
    this.status = WeatherStatus.idle,
    this.mode = WeatherLocationMode.none,
    this.weather,
    this.location,
    this.message,
  });

  final WeatherStatus status;
  final WeatherLocationMode mode;

  /// Last weather shown. Kept while a refresh is loading to avoid flicker.
  final WeatherModel? weather;
  final WeatherLocation? location;

  /// Turkish explanation for error states.
  final String? message;

  bool get isLoading => status == WeatherStatus.loading;

  /// Manually selected city, if the user chose one.
  WeatherLocation? get city =>
      mode == WeatherLocationMode.manual ? location : null;
}

/// Shared weather state for the home card and the outfit screen.
///
/// Nothing is requested until the user has chosen device location or a city;
/// that choice is remembered per account identity.
class WeatherController extends ChangeNotifier {
  WeatherController({
    LocationService? locationService,
    WeatherRepository? repository,
    WeatherLocationStore store = const WeatherLocationStore(),
    DateTime Function()? clock,
  })  : _locationService = locationService ?? const GeolocatorLocationService(),
        _repository =
            repository ?? WeatherRepository(service: OpenMeteoWeatherService()),
        _store = store,
        _clock = clock ?? DateTime.now;

  static WeatherController? _instance;

  /// App-wide controller used when screens are not given one explicitly.
  static WeatherController get instance => _instance ??= WeatherController();

  @visibleForTesting
  static set instance(WeatherController controller) => _instance = controller;

  /// Maps the signed-in owner (UID or `demo`) to a storage identity.
  static String identityFor(String? ownerId) =>
      ownerId == null || ownerId.isEmpty ? 'guest' : ownerId;

  final LocationService _locationService;
  final WeatherRepository _repository;
  final WeatherLocationStore _store;
  final DateTime Function() _clock;

  WeatherState _state = const WeatherState();
  String? _identity;
  Future<void>? _initialization;
  int _generation = 0;
  bool _disposed = false;

  WeatherState get state => _state;
  String? get identity => _identity;

  /// Weather that may be used for outfit scoring, or `null` when there is no
  /// data or it is older than [WeatherContext.maxAge].
  WeatherContext? get weatherContext {
    if (_state.status != WeatherStatus.success &&
        _state.status != WeatherStatus.offline &&
        _state.status != WeatherStatus.loading) {
      return null;
    }
    return WeatherContext.fromWeather(_state.weather, now: _clock());
  }

  /// Data is visible but too old to influence recommendations.
  bool get hasStaleWeather => _state.weather != null && weatherContext == null;

  DateTime now() => _clock();

  /// Loads the saved choice for [identity]. Calling it again with the same
  /// identity is a no-op; a different identity resets all state so that
  /// accounts never see each other's city or weather.
  Future<void> initialize(String identity) {
    final pending = _initialization;
    if (_identity == identity && pending != null) return pending;
    _identity = identity;
    final generation = ++_generation;
    _emit(const WeatherState());
    return _initialization = _restore(identity, generation);
  }

  Future<void> _restore(String identity, int generation) async {
    WeatherLocationPreference preference;
    try {
      preference = await _store.load(identity);
    } catch (_) {
      preference = WeatherLocationPreference.none;
    }
    if (generation != _generation) return;
    switch (preference.mode) {
      case WeatherLocationMode.none:
        _emit(const WeatherState());
      case WeatherLocationMode.device:
        await _loadDevice(generation, forceRefresh: false, persist: false);
      case WeatherLocationMode.manual:
        await _loadPlace(
          preference.city!,
          generation,
          mode: WeatherLocationMode.manual,
          forceRefresh: false,
        );
    }
  }

  /// Asks for (foreground) permission and uses the device position.
  Future<void> useDeviceLocation() async {
    if (_identity == null) return;
    final generation = ++_generation;
    await _loadDevice(generation, forceRefresh: false, persist: true);
  }

  /// Uses and remembers a manually selected city.
  Future<void> selectCity(WeatherLocation city) async {
    final identity = _identity;
    if (identity == null || city.isDeviceLocation) return;
    final generation = ++_generation;
    try {
      await _store.saveManual(identity, city);
    } catch (_) {
      // The city still applies for this session even if saving failed.
    }
    if (generation != _generation) return;
    await _loadPlace(
      city,
      generation,
      mode: WeatherLocationMode.manual,
      forceRefresh: false,
    );
  }

  /// Manual refresh: bypasses the 30-minute cache.
  Future<void> refresh() async {
    if (_identity == null) return;
    final generation = ++_generation;
    final current = _state;
    switch (current.mode) {
      case WeatherLocationMode.none:
        return;
      case WeatherLocationMode.device:
        await _loadDevice(generation, forceRefresh: true, persist: false);
      case WeatherLocationMode.manual:
        final city = current.city;
        if (city == null) return;
        await _loadPlace(
          city,
          generation,
          mode: WeatherLocationMode.manual,
          forceRefresh: true,
        );
    }
  }

  Future<bool> openAppSettings() => _locationService.openAppSettings();

  Future<bool> openLocationSettings() =>
      _locationService.openLocationSettings();

  Future<void> _loadDevice(
    int generation, {
    required bool forceRefresh,
    required bool persist,
  }) async {
    final previous = _state.mode == WeatherLocationMode.device ? _state : null;
    _emit(WeatherState(
      status: WeatherStatus.loading,
      mode: WeatherLocationMode.device,
      weather: previous?.weather,
      location: previous?.location,
    ));

    final result = await _locationService.getCurrentLocation();
    if (generation != _generation) return;
    switch (result) {
      case LocationError(:final failure):
        _emit(_locationFailureState(failure));
        return;
      case LocationSuccess(:final latitude, :final longitude):
        final identity = _identity;
        if (persist && identity != null) {
          try {
            await _store.saveDevice(identity);
          } catch (_) {
            // Keep working for this session.
          }
          if (generation != _generation) return;
        }
        await _loadPlace(
          WeatherLocation.device(latitude: latitude, longitude: longitude),
          generation,
          mode: WeatherLocationMode.device,
          forceRefresh: forceRefresh,
        );
    }
  }

  WeatherState _locationFailureState(LocationFailure failure) {
    const mode = WeatherLocationMode.device;
    return switch (failure) {
      LocationFailure.servicesDisabled => const WeatherState(
          status: WeatherStatus.locationDisabled,
          mode: mode,
          message: 'Konum servisleri kapalı.',
        ),
      LocationFailure.permissionDenied => const WeatherState(
          status: WeatherStatus.permissionDenied,
          mode: mode,
          message: 'Konum izni verilmedi.',
        ),
      LocationFailure.permissionDeniedForever => const WeatherState(
          status: WeatherStatus.permissionDeniedForever,
          mode: mode,
          message: 'Konum izni kalıcı olarak reddedildi.',
        ),
      LocationFailure.timeout => const WeatherState(
          status: WeatherStatus.error,
          mode: mode,
          message: 'Konum zamanında alınamadı. Tekrar dene veya şehir seç.',
        ),
      LocationFailure.unavailable => const WeatherState(
          status: WeatherStatus.error,
          mode: mode,
          message: 'Konum alınamadı. Tekrar dene veya şehir seç.',
        ),
    };
  }

  Future<void> _loadPlace(
    WeatherLocation location,
    int generation, {
    required WeatherLocationMode mode,
    required bool forceRefresh,
  }) async {
    final identity = _identity;
    if (identity == null) return;
    final keepPrevious = _state.location?.cacheKey == location.cacheKey;
    _emit(WeatherState(
      status: WeatherStatus.loading,
      mode: mode,
      weather: keepPrevious ? _state.weather : null,
      location: location,
    ));
    try {
      final result = await _repository.getWeather(
        identity: identity,
        location: location,
        forceRefresh: forceRefresh,
      );
      if (generation != _generation) return;
      _emit(WeatherState(
        status:
            result.isOffline ? WeatherStatus.offline : WeatherStatus.success,
        mode: mode,
        weather: result.weather,
        location: location,
      ));
    } on WeatherException catch (error) {
      if (generation != _generation) return;
      _emit(WeatherState(
        status: WeatherStatus.error,
        mode: mode,
        location: location,
        message: error.userMessage,
      ));
    } catch (_) {
      if (generation != _generation) return;
      _emit(WeatherState(
        status: WeatherStatus.error,
        mode: mode,
        location: location,
        message: 'Hava durumu alınamadı. Tekrar dene.',
      ));
    }
  }

  void _emit(WeatherState state) {
    if (_disposed) return;
    _state = state;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
