/// Outcome returned when requesting the user's current geographic coordinates.
class UserLocationOutcome {
  /// Default Ankara city-center latitude (`39.9334`).
  static const double ankaraLat = 39.9334;

  /// Default Ankara city-center longitude (`32.8597`).
  static const double ankaraLng = 32.8597;

  /// Resolved latitude (live device/browser location or Ankara fallback).
  final double lat;

  /// Resolved longitude (live device/browser location or Ankara fallback).
  final double lng;

  /// Whether [lat] and [lng] came from live device/browser geolocation.
  final bool isLiveLocation;

  /// Reported horizontal accuracy radius in meters, when available.
  final double? accuracyMeters;

  /// Whether the user explicitly denied the location permission.
  final bool permissionDenied;

  /// Whether location permission was permanently denied (`deniedForever`).
  final bool permissionDeniedForever;

  /// Whether device/browser location services (GPS) are turned off.
  final bool locationServicesDisabled;

  /// Optional English status or fallback message to display to the user.
  final String? message;

  /// `true` strictly when coordinates came from a real live device/browser fix
  /// and fall within valid geographic ranges.
  bool get hasValidLiveCoordinates =>
      isLiveLocation &&
      lat.isFinite &&
      lng.isFinite &&
      lat >= -90.0 &&
      lat <= 90.0 &&
      lng >= -180.0 &&
      lng <= 180.0;

  /// Creates a [UserLocationOutcome].
  const UserLocationOutcome({
    required this.lat,
    required this.lng,
    required this.isLiveLocation,
    this.accuracyMeters,
    this.permissionDenied = false,
    this.permissionDeniedForever = false,
    this.locationServicesDisabled = false,
    this.message,
  });

  /// Creates an Ankara city-center fallback [UserLocationOutcome].
  const UserLocationOutcome.ankaraFallback({
    String this.message =
        'Current location unavailable. Keeping Ankara center active.',
    this.permissionDenied = false,
    this.permissionDeniedForever = false,
    this.locationServicesDisabled = false,
  })  : lat = ankaraLat,
        lng = ankaraLng,
        isLiveLocation = false,
        accuracyMeters = null;
}
