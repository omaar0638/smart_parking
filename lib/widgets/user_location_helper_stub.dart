import 'dart:async';

import 'package:geolocator/geolocator.dart';

import 'user_location_types.dart';

/// Retrieves the device location on mobile/desktop via `geolocator`, falling back
/// cleanly to Ankara center (`39.9334, 32.8597`) if permission is denied or unavailable.
Future<UserLocationOutcome> detectCurrentUserLocation() async {
  try {
    final servicesEnabled = await Geolocator.isLocationServiceEnabled()
        .timeout(const Duration(seconds: 3));
    if (!servicesEnabled) {
      return const UserLocationOutcome.ankaraFallback(
        message:
            'Location services are turned off. Keeping Ankara center active.',
      );
    }

    var permission = await Geolocator.checkPermission()
        .timeout(const Duration(seconds: 6));
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission()
          .timeout(const Duration(seconds: 6));
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      return const UserLocationOutcome.ankaraFallback(
        permissionDenied: true,
        message: 'Location permission denied. Keeping Ankara center active.',
      );
    }

    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 6),
      ),
    ).timeout(const Duration(seconds: 6));

    return UserLocationOutcome(
      lat: position.latitude,
      lng: position.longitude,
      isLiveLocation: true,
      accuracyMeters: position.accuracy,
    );
  } on TimeoutException {
    return const UserLocationOutcome.ankaraFallback(
      message: 'Location request timed out. Keeping Ankara center active.',
    );
  } catch (_) {
    return const UserLocationOutcome.ankaraFallback(
      message:
          'Could not determine your location on this device. Keeping Ankara center active.',
    );
  }
}
