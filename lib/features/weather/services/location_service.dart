import 'dart:async';

import 'package:geolocator/geolocator.dart';

/// Why a position could not be obtained.
enum LocationFailure {
  /// Location services (GPS) are switched off on the device.
  servicesDisabled,

  /// The user declined the permission; asking again is possible.
  permissionDenied,

  /// The user declined permanently; only the system settings can change it.
  permissionDeniedForever,

  /// No position arrived within the time limit.
  timeout,

  /// Any other platform error.
  unavailable,
}

/// Result of a single, foreground location request.
sealed class LocationResult {
  const LocationResult();
}

class LocationSuccess extends LocationResult {
  const LocationSuccess({required this.latitude, required this.longitude});

  final double latitude;
  final double longitude;
}

class LocationError extends LocationResult {
  const LocationError(this.failure);

  final LocationFailure failure;
}

/// Gets the device position only while the app is in use.
///
/// There is no background tracking and no position stream: each call asks
/// for one approximate fix and returns.
abstract class LocationService {
  Future<LocationResult> getCurrentLocation();

  /// Opens this app's page in the system settings (for a permanent denial).
  Future<bool> openAppSettings();

  /// Opens the system location settings (for disabled services).
  Future<bool> openLocationSettings();
}

class GeolocatorLocationService implements LocationService {
  const GeolocatorLocationService({
    this.timeLimit = const Duration(seconds: 12),
  });

  final Duration timeLimit;

  @override
  Future<LocationResult> getCurrentLocation() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return const LocationError(LocationFailure.servicesDisabled);
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      switch (permission) {
        case LocationPermission.deniedForever:
          return const LocationError(LocationFailure.permissionDeniedForever);
        case LocationPermission.denied:
          return const LocationError(LocationFailure.permissionDenied);
        case LocationPermission.unableToDetermine:
          return const LocationError(LocationFailure.unavailable);
        case LocationPermission.whileInUse:
        case LocationPermission.always:
          break;
      }
      // City-level accuracy is enough for weather and is kinder to privacy
      // and battery than a precise GPS fix.
      final position = await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
          accuracy: LocationAccuracy.low,
          timeLimit: timeLimit,
        ),
      ).timeout(timeLimit + const Duration(seconds: 3));
      return LocationSuccess(
        latitude: position.latitude,
        longitude: position.longitude,
      );
    } on TimeoutException {
      return const LocationError(LocationFailure.timeout);
    } on LocationServiceDisabledException {
      return const LocationError(LocationFailure.servicesDisabled);
    } on PermissionDeniedException {
      return const LocationError(LocationFailure.permissionDenied);
    } catch (_) {
      // Never log the error object: platform messages can contain positions.
      return const LocationError(LocationFailure.unavailable);
    }
  }

  @override
  Future<bool> openAppSettings() async {
    try {
      return await Geolocator.openAppSettings();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> openLocationSettings() async {
    try {
      return await Geolocator.openLocationSettings();
    } catch (_) {
      return false;
    }
  }
}
