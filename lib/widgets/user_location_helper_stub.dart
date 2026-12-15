import 'dart:async';

import 'package:geolocator/geolocator.dart';

import 'user_location_types.dart';

/// Retrieves the device location on mobile/desktop via `geolocator`, falling back
/// cleanly to Ankara center (`39.9334, 32.8597`) if permission is denied or unavailable.
Future<UserLocationOutcome> detectCurrentUserLocation() async {
  try {
    final servicesEnabled = await Geolocator.isLocationServiceEnabled()
        .timeout(const Duration(seconds: 4));
    if (!servicesEnabled) {
      return const UserLocationOutcome.ankaraFallback(
        message:
            'Location services are turned off. Keeping Ankara center active.',
      );
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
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
        timeLimit: Duration(seconds: 10),
      ),
    );

    return UserLocationOutcome(
      lat: position.latitude,
      lng: position.longitude,
      isLiveLocation: true,
      accuracyMeters: position.accuracy,
    );
  } catch (_) {
    return const UserLocationOutcome.ankaraFallback(
      message:
          'Could not determine your location on this device. Keeping Ankara center active.',
    );
  }
}
