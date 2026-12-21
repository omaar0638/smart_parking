import 'dart:async';

import 'package:geolocator/geolocator.dart';

import 'user_location_types.dart';

/// Retrieves the real browser location on Flutter Web via `geolocator`
/// (`WebSettings` with `LocationAccuracy.high`, 15s limit, fresh `maximumAge`),
/// retrying once with `LocationAccuracy.medium` if a desktop browser without
/// GPS hardware times out on high accuracy.
///
/// Always returns `isLiveLocation = false` on denial/failure so callers never
/// render a fake user-location dot at Ankara fallback coordinates.
Future<UserLocationOutcome> detectCurrentUserLocation() async {
  try {
    final servicesEnabled = await Geolocator.isLocationServiceEnabled()
        .timeout(const Duration(seconds: 4));
    if (!servicesEnabled) {
      return const UserLocationOutcome.ankaraFallback(
        locationServicesDisabled: true,
        message:
            'Location services are turned off. Please enable GPS to locate yourself.',
      );
    }

    var permission = await Geolocator.checkPermission()
        .timeout(const Duration(seconds: 6));
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission()
          .timeout(const Duration(seconds: 15));
    }
    if (permission == LocationPermission.deniedForever) {
      return const UserLocationOutcome.ankaraFallback(
        permissionDenied: true,
        permissionDeniedForever: true,
        message:
            'Location permission is permanently denied. Enable it in browser settings.',
      );
    }
    if (permission == LocationPermission.denied) {
      return const UserLocationOutcome.ankaraFallback(
        permissionDenied: true,
        message: 'Location permission denied.',
      );
    }

    Position position;
    try {
      position = await Geolocator.getCurrentPosition(
        locationSettings: WebSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: const Duration(seconds: 15),
          maximumAge: Duration.zero,
        ),
      ).timeout(const Duration(seconds: 15));
    } on TimeoutException {
      position = await Geolocator.getCurrentPosition(
        locationSettings: WebSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: const Duration(seconds: 8),
          maximumAge: const Duration(seconds: 30),
        ),
      ).timeout(const Duration(seconds: 8));
    }

    return UserLocationOutcome(
      lat: position.latitude,
      lng: position.longitude,
      isLiveLocation: true,
      accuracyMeters: position.accuracy,
    );
  } on TimeoutException {
    return const UserLocationOutcome.ankaraFallback(
      message: 'Location request timed out. Please try again.',
    );
  } on PermissionDeniedException {
    return const UserLocationOutcome.ankaraFallback(
      permissionDenied: true,
      message: 'Location permission denied.',
    );
  } catch (_) {
    return const UserLocationOutcome.ankaraFallback(
      message: 'Could not determine your location in this browser.',
    );
  }
}
