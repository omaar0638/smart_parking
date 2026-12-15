import 'dart:async';
import 'dart:math' as math;

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_localizations.dart';
import '../../models/parking_lot_model.dart';
import '../../models/parking_slot_model.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../services/parking_service.dart';
import '../../widgets/app_theme.dart';
import '../../widgets/map_marker_generator.dart';
import '../../widgets/nominatim_search_helper.dart';
import '../../widgets/parking_seed_data.dart';
import '../../widgets/user_location_helper.dart';
import '../../widgets/web_maps_checker.dart';
import '../parking/slot_map_screen.dart';

/// Active sort criteria controlled by the `Price` and `Distance` filter chips.
enum LotSortOption {
  none,
  price,
  distance,
}

/// Google-Maps-style home screen: a full-bleed map with a floating search bar,
/// filter chips, right-side floating action buttons, a blue current-location dot,
/// OSRM route polylines, and a compact bottom card for the selected parking lot.
class MapScreen extends StatefulWidget {
  /// Default Ankara city-center coordinates (`39.9334, 32.8597`).
  static const LatLng ankaraCenter = LatLng(39.9334, 32.8597);

  /// Google-Maps-like accent blue used for the location dot and route polyline.
  static const Color mapsBlue = Color(0xFF1A73E8);

  /// Optional injected [ParkingService] instance.
  final ParkingService? parkingService;

  /// Optional injected [AuthService] instance.
  final AuthService? authService;

  /// Optional injected [NominatimSearchHelper] for place search, Overpass, and OSRM.
  final NominatimSearchHelper? searchHelper;

  /// Optional injected geolocation callback (used for deterministic tests).
  final Future<UserLocationOutcome> Function()? locationDetector;

  /// Whether Firebase is initialized and available on this device.
  final bool firebaseAvailable;

  /// Optional signed-in user profile (from Firebase or preview mode).
  final UserModel? currentUserProfile;

  /// Optional callback invoked after signing out.
  final VoidCallback? onSignedOut;

  /// Optional callback to switch directly to the My Bookings tab.
  final VoidCallback? onOpenBookings;

  /// Optional callback to switch directly to the Settings tab.
  final VoidCallback? onOpenSettings;

  /// Controls whether the native [GoogleMap] view is mounted on supported platforms.
  final bool enableNativeMapView;

  /// Creates a [MapScreen].
  const MapScreen({
    super.key,
    this.parkingService,
    this.authService,
    this.searchHelper,
    this.locationDetector,
    this.firebaseAvailable = true,
    this.currentUserProfile,
    this.onSignedOut,
    this.onOpenBookings,
    this.onOpenSettings,
    this.enableNativeMapView = true,
  });

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  final TextEditingController _searchController = TextEditingController();
  Completer<GoogleMapController> _mapController =
      Completer<GoogleMapController>();

  final Map<String, BitmapDescriptor> _markerIcons =
      <String, BitmapDescriptor>{};
  final Map<String, List<ParkingSlotModel>> _cachedLotSlots =
      <String, List<ParkingSlotModel>>{};
  BitmapDescriptor? _currentLocationIcon;
  Stream<List<ParkingLotModel>>? _lotsStream;
  final Map<String, StreamSubscription<List<ParkingSlotModel>>> _lotSlotsSubs =
      <String, StreamSubscription<List<ParkingSlotModel>>>{};

  Timer? _searchDebounce;
  int _activeSearchToken = 0;
  int _activeOverpassToken = 0;
  int _activeRouteToken = 0;

  String _searchQuery = '';
  bool _isSearchingPlaces = false;
  bool _isFetchingNearbyParking = false;
  bool _isLocatingUser = false;
  bool _showSuggestions = false;

  LatLng? _userLocation;
  double? _userAccuracyMeters;

  DrivingRouteResult? _activeRoute;
  String? _activeRouteLotId;
  String? _calculatingRouteLotId;

  List<NominatimPlace> _nominatimPlaces = const <NominatimPlace>[];
  NominatimPlace? _activeSearchedPlace;
  List<ParkingLotModel> _nearbyOverpassLots = const <ParkingLotModel>[];
  Map<String, double> _overpassDistancesKm = const <String, double>{};

  LotSortOption _sortOption = LotSortOption.none;
  bool _filterEvCharging = false;
  bool _filterDisabled = false;
  String? _selectedLotId;
  String _lastMarkerFingerprint = '';

  bool _webMapsJsLoaded = true;
  bool _mapInitializationFailed = false;
  FlutterExceptionHandler? _previousFlutterErrorHandler;
  bool Function(Object, StackTrace)? _previousPlatformErrorHandler;

  ParkingService get _parkingService =>
      widget.parkingService ?? ParkingService();
  AuthService get _authService => widget.authService ?? AuthService();
  NominatimSearchHelper get _searchHelper =>
      widget.searchHelper ?? const NominatimSearchHelper();
  Future<UserLocationOutcome> Function() get _detectLocation =>
      widget.locationDetector ?? detectCurrentUserLocation;

  bool get _hasLiveUserLocation => _userLocation != null;
  LatLng get _routeOrigin => _userLocation ?? MapScreen.ankaraCenter;
  bool get _hasActiveSearch =>
      _searchQuery.trim().isNotEmpty || _activeSearchedPlace != null;
  bool get _hasActiveFilters =>
      _sortOption != LotSortOption.none || _filterEvCharging || _filterDisabled;

  @override
  void initState() {
    super.initState();
    _checkMapAvailability();
    _installMapErrorInterceptor();
    final canStreamFirebase = widget.firebaseAvailable &&
        (Firebase.apps.isNotEmpty || widget.parkingService != null);
    if (canStreamFirebase) {
      _lotsStream = _parkingService.streamParkingLots(onlyActive: true);
      for (final lot in ParkingSeedData.sampleLots) {
        _ensureLiveSlotSubscription(lot.id);
      }
    }
  }

  void _ensureLiveSlotSubscription(String lotId) {
    final normalized = ParkingService.normalizeLotId(lotId);
    if (_lotSlotsSubs.containsKey(normalized)) {
      return;
    }
    _lotSlotsSubs[normalized] = _parkingService.streamSlots(normalized).listen(
      (slots) {
        if (!mounted || slots.isEmpty) return;
        setState(() {
          _cachedLotSlots[lotId] = slots;
          if (normalized != lotId) {
            _cachedLotSlots[normalized] = slots;
          }
        });
      },
      onError: (_) {},
    );
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    for (final sub in _lotSlotsSubs.values) {
      sub.cancel();
    }
    _lotSlotsSubs.clear();
    if (_previousFlutterErrorHandler != null) {
      FlutterError.onError = _previousFlutterErrorHandler;
    }
    PlatformDispatcher.instance.onError = _previousPlatformErrorHandler;
    _searchController.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Map availability & error handling
  // ---------------------------------------------------------------------------

  void _checkMapAvailability() {
    if (kIsWeb) {
      try {
        _webMapsJsLoaded = isWebGoogleMapsLoaded();
      } catch (_) {
        _webMapsJsLoaded = false;
      }
    }
  }

  bool _isGoogleMapsError(Object error, StackTrace? stack) {
    final errorText = error.toString();
    final stackText = stack?.toString() ?? '';
    return errorText.contains("reading 'maps'") ||
        errorText.contains('google.maps') ||
        errorText.contains('google_maps_flutter') ||
        stackText.contains('google_maps_flutter');
  }

  /// Intercepts asynchronous Google Maps initialization errors so the screen
  /// degrades to the offline map backdrop instead of crashing.
  void _installMapErrorInterceptor() {
    _previousFlutterErrorHandler = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {
      if (_isGoogleMapsError(details.exception, details.stack) && mounted) {
        _handleMapRuntimeFailure();
        return;
      }
      if (_previousFlutterErrorHandler != null) {
        _previousFlutterErrorHandler!(details);
      } else {
        FlutterError.presentError(details);
      }
    };

    _previousPlatformErrorHandler = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      if (_isGoogleMapsError(error, stack) && mounted) {
        _handleMapRuntimeFailure();
        return true;
      }
      return _previousPlatformErrorHandler?.call(error, stack) ?? false;
    };
  }

  bool get _canRenderGoogleMap {
    if (!widget.enableNativeMapView || _mapInitializationFailed) {
      return false;
    }
    if (kIsWeb) {
      return _webMapsJsLoaded;
    }
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
  }

  String? get _mapUnavailableReason {
    if (!widget.enableNativeMapView) return null;
    if (_mapInitializationFailed) return 'Map failed to load';
    if (kIsWeb && !_webMapsJsLoaded) return 'Google Maps script not loaded';
    if (!kIsWeb &&
        defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      return 'Map preview (native map on Android/iOS)';
    }
    return null;
  }

  void _handleMapRuntimeFailure() {
    if (!mounted || _mapInitializationFailed) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _mapInitializationFailed = true);
    });
  }

  void _retryMapInitialization() {
    setState(() {
      _checkMapAvailability();
      _mapInitializationFailed = false;
      _lastMarkerFingerprint = '';
      _mapController = Completer<GoogleMapController>();
    });
  }

  // ---------------------------------------------------------------------------
  // Current location
  // ---------------------------------------------------------------------------

  /// Requests real browser/device geolocation (6-second timeout), draws the blue
  /// dot, and smoothly centers the camera on the user. It never calculates or
  /// draws a route; directions only run when the user explicitly requests them.
  Future<void> _handleMyLocationTap() async {
    if (_isLocatingUser) return;

    // Start the geolocation request synchronously inside the tap gesture so the
    // browser permission prompt is always triggered on Flutter Web.
    Future<UserLocationOutcome> locationFuture;
    try {
      locationFuture = _detectLocation();
    } catch (_) {
      locationFuture = Future<UserLocationOutcome>.value(
        const UserLocationOutcome.ankaraFallback(),
      );
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _isLocatingUser = true;
      _showSuggestions = false;
    });

    UserLocationOutcome outcome;
    try {
      outcome = await locationFuture.timeout(
        const Duration(seconds: 6),
        onTimeout: () => const UserLocationOutcome.ankaraFallback(
          message: 'Location request timed out. Keeping Ankara center active.',
        ),
      );
    } catch (_) {
      outcome = const UserLocationOutcome.ankaraFallback();
    }
    if (!mounted) return;

    final l10n = AppLocalizations.of(context);

    if (!outcome.isLiveLocation) {
      setState(() => _isLocatingUser = false);
      final String message;
      if (l10n.isArabic) {
        message = outcome.permissionDenied
            ? l10n.t('locationDenied')
            : l10n.t('locationUnavailable');
      } else {
        message = outcome.message ?? l10n.t('locationDenied');
      }
      _showSnackBar(message);
      unawaited(
        _animateCameraTo(
          MapScreen.ankaraCenter.latitude,
          MapScreen.ankaraCenter.longitude,
          zoom: 13.0,
        ),
      );
      return;
    }

    if (_canRenderGoogleMap && _currentLocationIcon == null) {
      try {
        _currentLocationIcon =
            await MapMarkerGenerator.createCurrentLocationMarker();
      } catch (_) {
        // A default azure marker is used if custom drawing fails.
      }
      if (!mounted) return;
    }

    // The route origin changed, so any previously drawn route is now stale.
    _activeRouteToken++;
    setState(() {
      _isLocatingUser = false;
      _userLocation = LatLng(outcome.lat, outcome.lng);
      _userAccuracyMeters = outcome.accuracyMeters;
      _activeRoute = null;
      _activeRouteLotId = null;
      _calculatingRouteLotId = null;
    });

    _showSnackBar(l10n.t('locationShown'));
    unawaited(_animateCameraTo(outcome.lat, outcome.lng, zoom: 15.5));
  }

  // ---------------------------------------------------------------------------
  // Nearby parking & routing
  // ---------------------------------------------------------------------------

  Future<void> _loadNearbyParkingAround(
    NominatimPlace place,
    int overpassToken, {
    required String? areaHint,
  }) async {
    final result = await _searchHelper.fetchRealNearbyParkingDetailed(
      place.lat,
      place.lng,
      radiusMeters: 1500,
      areaHint: areaHint,
    );
    if (!mounted || overpassToken != _activeOverpassToken) return;

    final nearest =
        result.parkingLots.isNotEmpty ? result.parkingLots.first : null;
    _activeRouteToken++;
    setState(() {
      _isFetchingNearbyParking = false;
      _nearbyOverpassLots = result.parkingLots;
      _overpassDistancesKm = result.distanceByLotId;
      _selectedLotId = nearest?.id;
      _activeRoute = null;
      _activeRouteLotId = null;
      _calculatingRouteLotId = null;
    });

    if (result.noticeMessage != null) {
      _showSnackBar(result.noticeMessage!);
    }
    // Only frame the nearest lot; directions are calculated on explicit request.
    if (nearest != null) {
      unawaited(_animateCameraTo(nearest.lat, nearest.lng, zoom: 15.0));
    }
  }

  /// Builds a local straight-line distance/ETA estimate (no network, no billing).
  DrivingRouteResult _buildLocalRouteEstimate(LatLng origin, LatLng dest) {
    final straightKm = ParkingSeedData.distanceInKm(
      fromLat: origin.latitude,
      fromLng: origin.longitude,
      toLat: dest.latitude,
      toLng: dest.longitude,
    );
    final roadKm = straightKm * 1.3;
    final minutes = math.max(1, (roadKm / 30.0 * 60.0).round());
    return DrivingRouteResult(
      polylinePoints: <LatLng>[origin, dest],
      distanceKm: roadKm,
      durationMinutes: minutes,
      stepInstructions: const <String>['Head toward the selected parking lot.'],
      isFallbackEstimate: true,
    );
  }

  /// Fetches the free OSRM driving route from the user (or Ankara center) to
  /// [lot], falling back to a local estimate. Only called on explicit request.
  Future<void> _calculateRouteToLot(ParkingLotModel lot) async {
    final routeToken = ++_activeRouteToken;
    final origin = _routeOrigin;
    final dest = LatLng(lot.lat, lot.lng);

    setState(() {
      _selectedLotId = lot.id;
      _calculatingRouteLotId = lot.id;
    });

    DrivingRouteResult route;
    try {
      route = await _searchHelper
          .fetchDrivingRoute(
            originLat: origin.latitude,
            originLng: origin.longitude,
            destLat: lot.lat,
            destLng: lot.lng,
          )
          .timeout(const Duration(seconds: 10));
    } catch (_) {
      route = _buildLocalRouteEstimate(origin, dest);
    }
    if (!mounted) return;
    if (routeToken != _activeRouteToken) {
      if (_calculatingRouteLotId == lot.id) {
        setState(() => _calculatingRouteLotId = null);
      }
      return;
    }

    setState(() {
      _calculatingRouteLotId = null;
      _activeRoute = route;
      _activeRouteLotId = lot.id;
    });

    await _fitCameraToPoints(route.polylinePoints);
  }

  void _clearRoute() {
    _activeRouteToken++;
    setState(() {
      _activeRoute = null;
      _activeRouteLotId = null;
      _calculatingRouteLotId = null;
    });
  }

  Future<void> _toggleRouteForLot(ParkingLotModel lot) async {
    if (_activeRouteLotId == lot.id && _activeRoute != null) {
      _clearRoute();
      return;
    }
    await _calculateRouteToLot(lot);
  }

  Future<void> _selectParkingLot(ParkingLotModel lot) async {
    if (_activeRouteLotId != null && _activeRouteLotId != lot.id) {
      _clearRoute();
    }
    setState(() {
      _selectedLotId = lot.id;
      _showSuggestions = false;
    });
    await _animateCameraTo(lot.lat, lot.lng, zoom: 15.0);
  }

  Future<void> _fitCameraToPoints(List<LatLng> points) async {
    if (!_canRenderGoogleMap || !_mapController.isCompleted || points.isEmpty) {
      return;
    }

    var minLat = points.first.latitude;
    var maxLat = minLat;
    var minLng = points.first.longitude;
    var maxLng = minLng;
    for (final point in points) {
      minLat = math.min(minLat, point.latitude);
      maxLat = math.max(maxLat, point.latitude);
      minLng = math.min(minLng, point.longitude);
      maxLng = math.max(maxLng, point.longitude);
    }

    const minSpan = 0.0025;
    if (maxLat - minLat < minSpan) {
      minLat -= minSpan / 2;
      maxLat += minSpan / 2;
    }
    if (maxLng - minLng < minSpan) {
      minLng -= minSpan / 2;
      maxLng += minSpan / 2;
    }

    try {
      final controller = await _mapController.future;
      await controller.animateCamera(
        CameraUpdate.newLatLngBounds(
          LatLngBounds(
            southwest: LatLng(minLat, minLng),
            northeast: LatLng(maxLat, maxLng),
          ),
          90,
        ),
      );
    } catch (_) {
      final destination = points.last;
      await _animateCameraTo(destination.latitude, destination.longitude);
    }
  }

  Future<void> _animateCameraTo(
    double lat,
    double lng, {
    double zoom = 15.0,
  }) async {
    if (!_canRenderGoogleMap || !_mapController.isCompleted) return;
    try {
      final controller = await _mapController.future;
      await controller.animateCamera(
        CameraUpdate.newLatLngZoom(LatLng(lat, lng), zoom),
      );
    } catch (_) {
      // Ignore transient camera errors while the platform view rebuilds.
    }
  }

  // ---------------------------------------------------------------------------
  // Search
  // ---------------------------------------------------------------------------

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    final trimmed = value.trim();

    setState(() {
      _searchQuery = value;
      if (_activeSearchedPlace != null &&
          trimmed.toLowerCase() != _activeSearchedPlace!.title.toLowerCase()) {
        _activeOverpassToken++;
        _activeRouteToken++;
        _activeSearchedPlace = null;
        _nearbyOverpassLots = const <ParkingLotModel>[];
        _overpassDistancesKm = const <String, double>{};
        _isFetchingNearbyParking = false;
        _activeRoute = null;
        _activeRouteLotId = null;
        _calculatingRouteLotId = null;
        _selectedLotId = null;
      }
      if (trimmed.isEmpty) {
        _isSearchingPlaces = false;
        _showSuggestions = false;
        _nominatimPlaces = const <NominatimPlace>[];
      }
    });

    if (trimmed.length < 2) return;
    _searchDebounce = Timer(const Duration(milliseconds: 420), () {
      unawaited(_executePlaceSearch(trimmed, selectFirstResult: false));
    });
  }

  Future<void> _onSearchSubmitted(String value) async {
    _searchDebounce?.cancel();
    FocusScope.of(context).unfocus();
    final trimmed = value.trim();
    if (trimmed.isEmpty) return;
    await _executePlaceSearch(trimmed, selectFirstResult: true);
  }

  Future<void> _executePlaceSearch(
    String query, {
    required bool selectFirstResult,
  }) async {
    final searchToken = ++_activeSearchToken;
    setState(() => _isSearchingPlaces = true);

    final result = await _searchHelper.searchPlaces(query);
    if (!mounted || searchToken != _activeSearchToken) return;

    setState(() {
      _isSearchingPlaces = false;
      _nominatimPlaces = result.places;
      _showSuggestions = !selectFirstResult;
    });

    if (result.errorMessage != null) {
      _showSnackBar(result.errorMessage!);
    }

    if (selectFirstResult) {
      if (result.places.isNotEmpty) {
        await _selectPlace(result.places.first);
      } else {
        _showSnackBar('No places found in Ankara for "$query".');
      }
    }
  }

  /// Moves the camera to [place] and loads real nearby OSM parking lots.
  Future<void> _selectPlace(NominatimPlace place) async {
    FocusScope.of(context).unfocus();
    final overpassToken = ++_activeOverpassToken;
    _activeRouteToken++;
    _searchController.text = place.title;

    setState(() {
      _searchQuery = place.title;
      _activeSearchedPlace = place;
      _showSuggestions = false;
      _isFetchingNearbyParking = true;
      _nearbyOverpassLots = const <ParkingLotModel>[];
      _overpassDistancesKm = const <String, double>{};
      _activeRoute = null;
      _activeRouteLotId = null;
      _calculatingRouteLotId = null;
      _selectedLotId = null;
    });

    unawaited(_animateCameraTo(place.lat, place.lng, zoom: 15.0));
    await _loadNearbyParkingAround(
      place,
      overpassToken,
      areaHint: place.areaName ?? place.title,
    );
  }

  /// Clears the search and any route, returning to the default lot list.
  void _clearSearch() {
    _searchDebounce?.cancel();
    _activeSearchToken++;
    _activeOverpassToken++;
    _activeRouteToken++;
    _searchController.clear();
    FocusScope.of(context).unfocus();
    setState(() {
      _searchQuery = '';
      _isSearchingPlaces = false;
      _isFetchingNearbyParking = false;
      _showSuggestions = false;
      _nominatimPlaces = const <NominatimPlace>[];
      _activeSearchedPlace = null;
      _nearbyOverpassLots = const <ParkingLotModel>[];
      _overpassDistancesKm = const <String, double>{};
      _activeRoute = null;
      _activeRouteLotId = null;
      _calculatingRouteLotId = null;
      _selectedLotId = null;
    });
  }

  /// Resets search, filters, and route, then centers the map on Ankara.
  void _resetToAnkara() {
    _clearSearch();
    setState(() {
      _sortOption = LotSortOption.none;
      _filterEvCharging = false;
      _filterDisabled = false;
    });
    unawaited(
      _animateCameraTo(
        MapScreen.ankaraCenter.latitude,
        MapScreen.ankaraCenter.longitude,
        zoom: 12.8,
      ),
    );
  }

  void _clearFilters() {
    setState(() {
      _sortOption = LotSortOption.none;
      _filterEvCharging = false;
      _filterDisabled = false;
    });
  }

  // ---------------------------------------------------------------------------
  // Data helpers
  // ---------------------------------------------------------------------------

  double _distanceForLot(ParkingLotModel lot) {
    final cached = _overpassDistancesKm[lot.id];
    if (cached != null) return cached;
    final reference = _activeSearchedPlace != null
        ? LatLng(_activeSearchedPlace!.lat, _activeSearchedPlace!.lng)
        : _routeOrigin;
    return ParkingSeedData.distanceInKm(
      fromLat: reference.latitude,
      fromLng: reference.longitude,
      toLat: lot.lat,
      toLng: lot.lng,
    );
  }

  List<ParkingLotModel> _buildVisibleLots(List<ParkingLotModel> sourceLots) {
    final List<ParkingLotModel> candidates;

    if (_activeSearchedPlace != null) {
      candidates =
          _nearbyOverpassLots.where(_matchesCapabilityFilters).toList();
    } else {
      final normalizedQuery =
          NominatimSearchHelper.normalizeTurkishText(_searchQuery.trim());
      candidates = sourceLots.where((lot) {
        if (normalizedQuery.isNotEmpty) {
          final haystack = NominatimSearchHelper.normalizeTurkishText(
            '${lot.name} ${lot.address}',
          );
          if (!haystack.contains(normalizedQuery)) return false;
        }
        return _matchesCapabilityFilters(lot);
      }).toList();
    }

    if (_sortOption == LotSortOption.price) {
      candidates.sort((a, b) => a.pricePerHour.compareTo(b.pricePerHour));
    } else if (_sortOption == LotSortOption.distance ||
        _activeSearchedPlace != null) {
      candidates.sort(
        (a, b) => _distanceForLot(a).compareTo(_distanceForLot(b)),
      );
    }

    return candidates.map((lot) {
      final liveSlots = _cachedLotSlots[lot.id];
      if (liveSlots != null && liveSlots.isNotEmpty) {
        return lot.copyWith(
          totalSlots: liveSlots.length,
          availableSlots: liveSlots.where((s) => s.isAvailable).length,
        );
      }
      return lot;
    }).toList();
  }

  bool _matchesCapabilityFilters(ParkingLotModel lot) {
    final knownSlots = _cachedLotSlots[lot.id];
    if (_filterEvCharging &&
        !ParkingSeedData.supportsEvCharging(lot, knownSlots: knownSlots)) {
      return false;
    }
    if (_filterDisabled &&
        !ParkingSeedData.supportsDisabledAccess(lot, knownSlots: knownSlots)) {
      return false;
    }
    return true;
  }

  void _prefetchSlotsForCapabilities(List<ParkingLotModel> lots) {
    if (!widget.firebaseAvailable ||
        (Firebase.apps.isEmpty && widget.parkingService == null)) {
      return;
    }
    for (final lot in lots) {
      if (!lot.id.startsWith('osm_') &&
          !lot.id.startsWith('fallback_')) {
        _ensureLiveSlotSubscription(lot.id);
        if (!_cachedLotSlots.containsKey(lot.id)) {
          _cachedLotSlots[lot.id] = const <ParkingSlotModel>[];
          unawaited(_prefetchLotSlots(lot.id));
        }
      }
    }
  }

  Future<void> _prefetchLotSlots(String lotId) async {
    try {
      final slots = await _parkingService.fetchSlotsOnce(lotId);
      if (!mounted || slots.isEmpty) return;
      setState(() => _cachedLotSlots[lotId] = slots);
    } catch (_) {
      // Keep capability inference if Realtime Database is unreachable.
    }
  }

  void _syncCustomMarkers(List<ParkingLotModel> lots, String? activeLotId) {
    if (!_canRenderGoogleMap) return;
    final fingerprint =
        '${lots.map((l) => '${l.id}:${l.availableSlots}').join('|')}|$activeLotId';
    if (fingerprint == _lastMarkerFingerprint) return;
    _lastMarkerFingerprint = fingerprint;
    unawaited(_generateMarkersForLots(lots, activeLotId));
  }

  Future<void> _generateMarkersForLots(
    List<ParkingLotModel> lots,
    String? activeLotId,
  ) async {
    try {
      final icons = <String, BitmapDescriptor>{};
      for (final lot in lots) {
        icons[lot.id] = await MapMarkerGenerator.createAvailabilityMarker(
          availableSlots: lot.availableSlots,
          isSelected: lot.id == activeLotId,
        );
      }
      if (!mounted || !_canRenderGoogleMap) return;
      setState(() {
        _markerIcons
          ..clear()
          ..addAll(icons);
      });
    } catch (_) {
      _handleMapRuntimeFailure();
    }
  }

  // ---------------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------------

  Future<void> _startExternalNavigation(ParkingLotModel lot) async {
    final nativeUri =
        Uri.parse('google.navigation:q=${lot.lat},${lot.lng}&mode=d');
    final origin = _routeOrigin;
    final webUri = Uri.parse(
      'https://www.google.com/maps/dir/?api=1'
      '&origin=${origin.latitude},${origin.longitude}'
      '&destination=${lot.lat},${lot.lng}&travelmode=driving',
    );

    try {
      if (!kIsWeb &&
          defaultTargetPlatform == TargetPlatform.android &&
          await canLaunchUrl(nativeUri)) {
        if (await launchUrl(nativeUri, mode: LaunchMode.externalApplication)) {
          return;
        }
      }
      final launched =
          await launchUrl(webUri, mode: LaunchMode.externalApplication);
      if (!launched && mounted) {
        _showSnackBar('Could not open navigation for ${lot.name}.');
      }
    } catch (_) {
      if (mounted) {
        _showSnackBar('Navigation is unavailable on this device.');
      }
    }
  }

  void _openSlotMap(ParkingLotModel lot) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => SlotMapScreen(
          lotId: lot.id,
          lot: lot,
          parkingService: widget.parkingService,
          firebaseAvailable: widget.firebaseAvailable,
        ),
      ),
    );
  }

  Future<void> _handleSignOut() async {
    if (widget.firebaseAvailable) {
      try {
        await _authService.signOut();
      } catch (_) {
        // Continue with local sign-out cleanup.
      }
    }
    widget.onSignedOut?.call();
  }

  void _showSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 3),
        ),
      );
  }

  // ---------------------------------------------------------------------------
  // Google Map overlays
  // ---------------------------------------------------------------------------

  Set<Marker> _buildMarkers(List<ParkingLotModel> lots, String? activeLotId) {
    final markers = <Marker>{};
    for (final lot in lots) {
      final fallbackHue = lot.availableSlots > 0
          ? BitmapDescriptor.hueGreen
          : BitmapDescriptor.hueRed;
      markers.add(
        Marker(
          markerId: MarkerId(lot.id),
          position: LatLng(lot.lat, lot.lng),
          icon: _markerIcons[lot.id] ??
              BitmapDescriptor.defaultMarkerWithHue(fallbackHue),
          zIndexInt: lot.id == activeLotId ? 2 : 1,
          infoWindow: InfoWindow(
            title: lot.name,
            snippet: '${lot.availableSlots}/${lot.totalSlots} free',
          ),
          onTap: () => _selectParkingLot(lot),
        ),
      );
    }

    if (_userLocation != null) {
      markers.add(
        Marker(
          markerId: const MarkerId('current_user_location'),
          position: _userLocation!,
          anchor: const Offset(0.5, 0.5),
          flat: true,
          zIndexInt: 4,
          icon: _currentLocationIcon ??
              BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
          infoWindow: const InfoWindow(title: 'Your location'),
        ),
      );
    } else if (_activeRoute != null) {
      markers.add(
        Marker(
          markerId: const MarkerId('route_origin_ankara'),
          position: MapScreen.ankaraCenter,
          zIndexInt: 3,
          icon:
              BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
          infoWindow: const InfoWindow(title: 'Ankara center'),
        ),
      );
    }

    final place = _activeSearchedPlace;
    if (place != null && place.placeId != 'user_gps') {
      markers.add(
        Marker(
          markerId: MarkerId('searched_place_${place.placeId}'),
          position: LatLng(place.lat, place.lng),
          zIndexInt: 0,
          icon:
              BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueViolet),
          infoWindow: InfoWindow(title: place.title),
        ),
      );
    }
    return markers;
  }

  Set<Circle> _buildAccuracyCircles() {
    final location = _userLocation;
    if (location == null) return const <Circle>{};
    final radius = (_userAccuracyMeters ?? 40).clamp(15.0, 400.0).toDouble();
    return <Circle>{
      Circle(
        circleId: const CircleId('user_accuracy_halo'),
        center: location,
        radius: radius,
        fillColor: MapScreen.mapsBlue.withAlpha(40),
        strokeColor: MapScreen.mapsBlue.withAlpha(110),
        strokeWidth: 1,
        zIndex: 1,
      ),
    };
  }

  Set<Polyline> _buildRoutePolylines() {
    final route = _activeRoute;
    if (route == null || route.polylinePoints.length < 2) {
      return const <Polyline>{};
    }
    return <Polyline>{
      Polyline(
        polylineId: const PolylineId('driving_route'),
        points: route.polylinePoints,
        color: MapScreen.mapsBlue,
        width: 5,
        jointType: JointType.round,
        startCap: Cap.roundCap,
        endCap: Cap.roundCap,
      ),
    };
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final Widget body;
    if (_lotsStream == null) {
      body = _buildMapExperience(context, ParkingSeedData.sampleLots);
    } else {
      body = StreamBuilder<List<ParkingLotModel>>(
        stream: _lotsStream,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return _buildMapExperience(
              context,
              const <ParkingLotModel>[],
              isLoadingLots: true,
            );
          }
          final liveLots = snapshot.data ?? const <ParkingLotModel>[];
          return _buildMapExperience(
            context,
            (snapshot.hasError || liveLots.isEmpty)
                ? ParkingSeedData.sampleLots
                : liveLots,
          );
        },
      );
    }

    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: body,
    );
  }

  Widget _buildMapExperience(
    BuildContext context,
    List<ParkingLotModel> allLots, {
    bool isLoadingLots = false,
  }) {
    _prefetchSlotsForCapabilities(allLots);
    final visibleLots = _buildVisibleLots(allLots);
    final ParkingLotModel? selectedLot = visibleLots.isEmpty
        ? null
        : visibleLots.firstWhere(
            (lot) => lot.id == _selectedLotId,
            orElse: () => visibleLots.first,
          );

    _syncCustomMarkers(visibleLots, selectedLot?.id);

    return Stack(
      children: [
        Positioned.fill(child: _buildMapLayer(visibleLots, selectedLot)),
        Positioned.fill(
          child: SafeArea(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: _buildBottomPanel(
                  context,
                  visibleLots: visibleLots,
                  selectedLot: selectedLot,
                  isLoadingLots: isLoadingLots,
                ),
              ),
            ),
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: _buildTopPanel(context),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMapLayer(
    List<ParkingLotModel> visibleLots,
    ParkingLotModel? selectedLot,
  ) {
    if (_canRenderGoogleMap) {
      try {
        return GoogleMap(
          initialCameraPosition: const CameraPosition(
            target: MapScreen.ankaraCenter,
            zoom: 12.8,
          ),
          markers: _buildMarkers(visibleLots, selectedLot?.id),
          circles: _buildAccuracyCircles(),
          polylines: _buildRoutePolylines(),
          myLocationEnabled: false,
          myLocationButtonEnabled: false,
          zoomControlsEnabled: false,
          mapToolbarEnabled: false,
          compassEnabled: false,
          padding: const EdgeInsets.only(top: 120, bottom: 230),
          onTap: (_) {
            FocusScope.of(context).unfocus();
            if (_showSuggestions) {
              setState(() => _showSuggestions = false);
            }
          },
          onMapCreated: (controller) {
            if (!_mapController.isCompleted) {
              _mapController.complete(controller);
            }
          },
        );
      } catch (_) {
        _handleMapRuntimeFailure();
      }
    }

    final reason = _mapUnavailableReason;
    return _OfflineMapBackdrop(
      lots: visibleLots,
      selectedLotId: selectedLot?.id,
      userLocation: _userLocation,
      routePoints: _activeRoute?.polylinePoints ?? const <LatLng>[],
      onSelectLot: _selectParkingLot,
      statusLabel: reason,
      onRetry: (reason != null && (kIsWeb || _mapInitializationFailed))
          ? _retryMapInitialization
          : null,
    );
  }

  Widget _buildTopPanel(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isBusy =
        _isSearchingPlaces || _isFetchingNearbyParking || _isLocatingUser;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          elevation: 4,
          shadowColor: Colors.black38,
          color: colorScheme.surface,
          borderRadius: BorderRadius.circular(28),
          child: SizedBox(
            height: 52,
            child: Row(
              children: [
                const SizedBox(width: 4),
                if (_hasActiveSearch)
                  IconButton(
                    tooltip: 'Back',
                    onPressed: _clearSearch,
                    icon: const Icon(Icons.arrow_back_rounded),
                  )
                else
                  _buildProfileButton(context),
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    textInputAction: TextInputAction.search,
                    onChanged: _onSearchChanged,
                    onSubmitted: _onSearchSubmitted,
                    onTap: () {
                      if (_nominatimPlaces.isNotEmpty) {
                        setState(() => _showSuggestions = true);
                      }
                    },
                    style: Theme.of(context).textTheme.bodyLarge,
                    decoration: const InputDecoration(
                      hintText: 'Search here or Ankara places...',
                      filled: false,
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(vertical: 12),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      errorBorder: InputBorder.none,
                      disabledBorder: InputBorder.none,
                    ),
                  ),
                ),
                if (isBusy)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8),
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2.2),
                    ),
                  ),
                if (_searchQuery.isNotEmpty)
                  IconButton(
                    tooltip: 'Clear search',
                    onPressed: _clearSearch,
                    icon: const Icon(Icons.close_rounded),
                  )
                else
                  IconButton(
                    tooltip: 'Search',
                    onPressed: () =>
                        _onSearchSubmitted(_searchController.text),
                    icon: Icon(
                      Icons.search_rounded,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                const SizedBox(width: 4),
              ],
            ),
          ),
        ),
        if (_showSuggestions) ...[
          const SizedBox(height: 6),
          _PlaceSuggestionsCard(
            places: _nominatimPlaces,
            isSearching: _isSearchingPlaces,
            onSelectPlace: _selectPlace,
          ),
        ],
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _MapChip(
                label: 'All',
                selected: !_hasActiveFilters,
                onSelected: (_) => _clearFilters(),
              ),
              _MapChip(
                label: 'Price',
                icon: Icons.attach_money_rounded,
                selected: _sortOption == LotSortOption.price,
                onSelected: (selected) => setState(() {
                  _sortOption =
                      selected ? LotSortOption.price : LotSortOption.none;
                }),
              ),
              _MapChip(
                label: 'Distance',
                icon: Icons.near_me_outlined,
                selected: _sortOption == LotSortOption.distance,
                onSelected: (selected) => setState(() {
                  _sortOption =
                      selected ? LotSortOption.distance : LotSortOption.none;
                }),
              ),
              _MapChip(
                label: 'EV Charging',
                icon: Icons.ev_station_rounded,
                selected: _filterEvCharging,
                onSelected: (selected) =>
                    setState(() => _filterEvCharging = selected),
              ),
              _MapChip(
                label: 'Disabled',
                icon: Icons.accessible_forward_rounded,
                selected: _filterDisabled,
                onSelected: (selected) =>
                    setState(() => _filterDisabled = selected),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildProfileButton(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final displayName = widget.currentUserProfile?.fullName ??
        (widget.firebaseAvailable
            ? (_authService.currentUser?.displayName ??
                _authService.currentUser?.email)
            : null) ??
        'Driver';
    final initial =
        displayName.trim().isEmpty ? 'D' : displayName.trim()[0].toUpperCase();

    return PopupMenuButton<String>(
      tooltip: 'Account',
      position: PopupMenuPosition.under,
      onSelected: (value) {
        if (value == 'bookings') {
          widget.onOpenBookings?.call();
        } else if (value == 'settings') {
          widget.onOpenSettings?.call();
        } else if (value == 'sign_out') {
          _handleSignOut();
        }
      },
      itemBuilder: (context) => <PopupMenuEntry<String>>[
        PopupMenuItem<String>(
          enabled: false,
          child: Text(
            displayName,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
        const PopupMenuDivider(),
        if (widget.onOpenBookings != null)
          const PopupMenuItem<String>(
            value: 'bookings',
            child: Row(
              children: [
                Icon(Icons.qr_code_2_rounded, size: 20),
                SizedBox(width: 10),
                Text('My Bookings & QR Pass'),
              ],
            ),
          ),
        if (widget.onOpenSettings != null)
          const PopupMenuItem<String>(
            value: 'settings',
            child: Row(
              children: [
                Icon(Icons.settings_outlined, size: 20),
                SizedBox(width: 10),
                Text('Account & Settings'),
              ],
            ),
          ),
        const PopupMenuItem<String>(
          value: 'sign_out',
          child: Row(
            children: [
              Icon(Icons.logout_rounded, size: 20),
              SizedBox(width: 10),
              Text('Sign Out'),
            ],
          ),
        ),
      ],
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: CircleAvatar(
          radius: 16,
          backgroundColor: colorScheme.primary,
          child: Text(
            initial,
            style: TextStyle(
              color: colorScheme.onPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBottomPanel(
    BuildContext context, {
    required List<ParkingLotModel> visibleLots,
    required ParkingLotModel? selectedLot,
    required bool isLoadingLots,
  }) {
    final routeVisible = selectedLot != null &&
        _activeRoute != null &&
        _activeRouteLotId == selectedLot.id;
    final isRouting =
        selectedLot != null && _calculatingRouteLotId == selectedLot.id;

    final Widget card;
    if (isLoadingLots || _isFetchingNearbyParking) {
      card = _StatusCard(
        loading: true,
        message: _isFetchingNearbyParking
            ? 'Finding parking near ${_activeSearchedPlace?.title ?? 'this place'}...'
            : 'Loading parking lots...',
      );
    } else if (selectedLot == null) {
      card = _StatusCard(
        loading: false,
        message: 'No parking lots match your search or filters.',
        actionLabel: 'Reset',
        onAction: _resetToAnkara,
      );
    } else {
      card = _CompactLotCard(
        lot: selectedLot,
        distanceEtaLabel: _distanceEtaLabel(selectedLot),
        isRouting: isRouting,
        routeVisible: routeVisible,
        hasEvCharging: ParkingSeedData.supportsEvCharging(
          selectedLot,
          knownSlots: _cachedLotSlots[selectedLot.id],
        ),
        hasDisabledAccess: ParkingSeedData.supportsDisabledAccess(
          selectedLot,
          knownSlots: _cachedLotSlots[selectedLot.id],
        ),
        onDirections: () => _calculateRouteToLot(selectedLot),
        onStartNavigation: () => _startExternalNavigation(selectedLot),
        onViewSlots: () => _openSlotMap(selectedLot),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _CircleMapButton(
                tooltip: 'Center on Ankara',
                icon: Icons.explore_outlined,
                onPressed: _resetToAnkara,
              ),
              const SizedBox(height: 12),
              _CircleMapButton(
                tooltip: 'My Location',
                icon: Icons.my_location,
                active: _hasLiveUserLocation,
                loading: _isLocatingUser,
                onPressed: _handleMyLocationTap,
              ),
              const SizedBox(height: 12),
              _DirectionsMapButton(
                tooltip: routeVisible ? 'Hide route' : 'Directions',
                active: routeVisible,
                loading: isRouting,
                onPressed: selectedLot == null
                    ? null
                    : () => _toggleRouteForLot(selectedLot),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (visibleLots.length > 1 &&
            !_isFetchingNearbyParking &&
            !isLoadingLots) ...[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: visibleLots.map((lot) {
                final isSelected = lot.id == selectedLot?.id;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Material(
                    elevation: 2,
                    shadowColor: Colors.black26,
                    borderRadius: BorderRadius.circular(20),
                    color: Colors.transparent,
                    child: ChoiceChip(
                      showCheckmark: false,
                      avatar: Icon(
                        Icons.local_parking_rounded,
                        size: 16,
                        color: lot.availableSlots > 0
                            ? AppTheme.availableColor
                            : AppTheme.occupiedColor,
                      ),
                      label: Text('${lot.name} (${lot.availableSlots})'),
                      selected: isSelected,
                      shape: const StadiumBorder(),
                      backgroundColor: Theme.of(context).colorScheme.surface,
                      onSelected: (_) => _selectParkingLot(lot),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 8),
        ],
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: SizedBox(width: double.infinity, child: card),
          ),
        ),
      ],
    );
  }

  String _distanceEtaLabel(ParkingLotModel lot) {
    final route = _activeRouteLotId == lot.id ? _activeRoute : null;
    if (route != null) {
      final prefix = route.isFallbackEstimate ? '~' : '';
      return '$prefix${route.distanceKm.toStringAsFixed(1)} km · ${route.durationMinutes} min';
    }
    final km = _distanceForLot(lot);
    if (km < 1.0) {
      return '${(km * 1000).round()} m away';
    }
    return '${km.toStringAsFixed(1)} km away';
  }
}

// -----------------------------------------------------------------------------
// Floating controls
// -----------------------------------------------------------------------------

class _CircleMapButton extends StatelessWidget {
  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool active;
  final bool loading;

  const _CircleMapButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.active = false,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: Material(
        elevation: 4,
        shadowColor: Colors.black38,
        color: colorScheme.surface,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: loading ? null : onPressed,
          child: SizedBox(
            width: 50,
            height: 50,
            child: Center(
              child: loading
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: MapScreen.mapsBlue,
                      ),
                    )
                  : Icon(
                      icon,
                      size: 24,
                      color: active
                          ? MapScreen.mapsBlue
                          : colorScheme.onSurfaceVariant,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DirectionsMapButton extends StatelessWidget {
  final String tooltip;
  final VoidCallback? onPressed;
  final bool active;
  final bool loading;

  const _DirectionsMapButton({
    required this.tooltip,
    required this.onPressed,
    required this.active,
    required this.loading,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final background = !enabled
        ? Colors.grey.shade400
        : (active ? const Color(0xFF1557B0) : MapScreen.mapsBlue);

    return Tooltip(
      message: tooltip,
      child: Material(
        elevation: 5,
        shadowColor: Colors.black38,
        color: background,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: (loading || !enabled) ? null : onPressed,
          child: SizedBox(
            width: 56,
            height: 56,
            child: Center(
              child: loading
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: Colors.white,
                      ),
                    )
                  : Icon(
                      active ? Icons.close_rounded : Icons.directions,
                      size: 28,
                      color: Colors.white,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MapChip extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool selected;
  final ValueChanged<bool> onSelected;

  const _MapChip({
    required this.label,
    required this.selected,
    required this.onSelected,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        elevation: 2,
        shadowColor: Colors.black26,
        borderRadius: BorderRadius.circular(20),
        color: Colors.transparent,
        child: FilterChip(
          showCheckmark: false,
          visualDensity: VisualDensity.compact,
          shape: const StadiumBorder(),
          side: BorderSide(
            color: selected ? MapScreen.mapsBlue : colorScheme.outlineVariant,
          ),
          avatar: icon == null
              ? null
              : Icon(
                  icon,
                  size: 17,
                  color: selected
                      ? MapScreen.mapsBlue
                      : colorScheme.onSurfaceVariant,
                ),
          label: Text(label),
          labelStyle: TextStyle(
            fontWeight: FontWeight.w600,
            color: selected ? MapScreen.mapsBlue : colorScheme.onSurface,
          ),
          selected: selected,
          backgroundColor: colorScheme.surface,
          selectedColor: Theme.of(context).brightness == Brightness.dark
              ? MapScreen.mapsBlue.withAlpha(48)
              : const Color(0xFFE8F0FE),
          onSelected: onSelected,
        ),
      ),
    );
  }
}

class _PlaceSuggestionsCard extends StatelessWidget {
  final List<NominatimPlace> places;
  final bool isSearching;
  final ValueChanged<NominatimPlace> onSelectPlace;

  const _PlaceSuggestionsCard({
    required this.places,
    required this.isSearching,
    required this.onSelectPlace,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Material(
      elevation: 4,
      shadowColor: Colors.black26,
      color: colorScheme.surface,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 260),
        child: places.isEmpty
            ? Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  isSearching
                      ? 'Searching Ankara...'
                      : 'No matching places in Ankara.',
                  style: textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              )
            : ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 4),
                itemCount: places.length,
                separatorBuilder: (_, _) =>
                    const Divider(height: 1, indent: 56),
                itemBuilder: (context, index) {
                  final place = places[index];
                  return ListTile(
                    dense: true,
                    leading: CircleAvatar(
                      radius: 16,
                      backgroundColor: colorScheme.surfaceContainerHighest,
                      child: Icon(
                        Icons.location_on_outlined,
                        size: 18,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    title: Text(
                      place.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      place.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Text(
                      '${place.distanceFromAnkaraKm.toStringAsFixed(1)} km',
                      style: textTheme.labelSmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    onTap: () => onSelectPlace(place),
                  );
                },
              ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Bottom cards
// -----------------------------------------------------------------------------

class _CompactLotCard extends StatelessWidget {
  final ParkingLotModel lot;
  final String distanceEtaLabel;
  final bool isRouting;
  final bool routeVisible;
  final bool hasEvCharging;
  final bool hasDisabledAccess;
  final VoidCallback onDirections;
  final VoidCallback onStartNavigation;
  final VoidCallback onViewSlots;

  const _CompactLotCard({
    required this.lot,
    required this.distanceEtaLabel,
    required this.isRouting,
    required this.routeVisible,
    required this.hasEvCharging,
    required this.hasDisabledAccess,
    required this.onDirections,
    required this.onStartNavigation,
    required this.onViewSlots,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final hasVacancy = lot.availableSlots > 0;
    final priceLabel = lot.pricePerHour <= 0
        ? 'Free'
        : '\$${lot.pricePerHour.toStringAsFixed(2)}/hr';

    return Material(
      elevation: 6,
      shadowColor: Colors.black38,
      color: colorScheme.surface,
      borderRadius: BorderRadius.circular(22),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        lot.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        lot.address,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: hasVacancy
                        ? AppTheme.availableBackground
                        : AppTheme.occupiedBackground,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '${lot.availableSlots}/${lot.totalSlots} Free',
                    style: textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: hasVacancy
                          ? AppTheme.availableColor
                          : AppTheme.occupiedColor,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _InfoPill(
                  icon: Icons.directions_car_rounded,
                  label: isRouting ? 'Calculating route...' : distanceEtaLabel,
                  highlighted: routeVisible,
                ),
                _InfoPill(icon: Icons.payments_outlined, label: priceLabel),
                if (hasEvCharging)
                  const _InfoPill(icon: Icons.ev_station_rounded, label: 'EV'),
                if (hasDisabledAccess)
                  const _InfoPill(
                    icon: Icons.accessible_forward_rounded,
                    label: 'Accessible',
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: MapScreen.mapsBlue,
                      foregroundColor: Colors.white,
                      shape: const StadiumBorder(),
                    ),
                    onPressed: isRouting
                        ? null
                        : (routeVisible ? onStartNavigation : onDirections),
                    icon: Icon(
                      routeVisible
                          ? Icons.navigation_rounded
                          : Icons.directions,
                      size: 20,
                    ),
                    label: Text(routeVisible ? 'Start' : 'Directions'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: MapScreen.mapsBlue,
                      shape: const StadiumBorder(),
                    ),
                    onPressed: onViewSlots,
                    icon: const Icon(Icons.grid_view_rounded, size: 20),
                    label: const Text('View Slots'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool highlighted;

  const _InfoPill({
    required this.icon,
    required this.label,
    this.highlighted = false,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final foreground =
        highlighted ? MapScreen.mapsBlue : colorScheme.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: highlighted
            ? const Color(0xFFE8F0FE)
            : colorScheme.surfaceContainerHighest.withAlpha(150),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: foreground),
          const SizedBox(width: 5),
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: foreground,
                  fontWeight: FontWeight.w700,
                ),
          ),
        ],
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  final bool loading;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _StatusCard({
    required this.loading,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      elevation: 6,
      shadowColor: Colors.black38,
      color: colorScheme.surface,
      borderRadius: BorderRadius.circular(22),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            if (loading)
              const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2.4,
                  color: MapScreen.mapsBlue,
                ),
              )
            else
              Icon(Icons.search_off_rounded, color: colorScheme.outline),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
            if (actionLabel != null && onAction != null)
              TextButton(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Offline map backdrop (desktop, tests, or web without Google Maps JS)
// -----------------------------------------------------------------------------

class _BackdropProjection {
  final double minLat;
  final double maxLat;
  final double minLng;
  final double maxLng;
  final Rect area;

  const _BackdropProjection({
    required this.minLat,
    required this.maxLat,
    required this.minLng,
    required this.maxLng,
    required this.area,
  });

  factory _BackdropProjection.fit(List<LatLng> points, Size size) {
    final source =
        points.isEmpty ? const <LatLng>[MapScreen.ankaraCenter] : points;
    var minLat = source.first.latitude;
    var maxLat = minLat;
    var minLng = source.first.longitude;
    var maxLng = minLng;
    for (final p in source) {
      minLat = math.min(minLat, p.latitude);
      maxLat = math.max(maxLat, p.latitude);
      minLng = math.min(minLng, p.longitude);
      maxLng = math.max(maxLng, p.longitude);
    }
    const minSpan = 0.01;
    if (maxLat - minLat < minSpan) {
      final mid = (maxLat + minLat) / 2;
      minLat = mid - minSpan / 2;
      maxLat = mid + minSpan / 2;
    }
    if (maxLng - minLng < minSpan) {
      final mid = (maxLng + minLng) / 2;
      minLng = mid - minSpan / 2;
      maxLng = mid + minSpan / 2;
    }

    final top = math.min(150.0, size.height * 0.3);
    final bottom = math.max(top + 40, size.height * 0.55);
    final area = Rect.fromLTRB(40, top, math.max(80, size.width - 90), bottom);

    return _BackdropProjection(
      minLat: minLat,
      maxLat: maxLat,
      minLng: minLng,
      maxLng: maxLng,
      area: area,
    );
  }

  Offset project(LatLng point) {
    final x = area.left +
        (point.longitude - minLng) / (maxLng - minLng) * area.width;
    final y =
        area.top + (maxLat - point.latitude) / (maxLat - minLat) * area.height;
    return Offset(x, y);
  }
}

class _OfflineMapBackdrop extends StatelessWidget {
  final List<ParkingLotModel> lots;
  final String? selectedLotId;
  final LatLng? userLocation;
  final List<LatLng> routePoints;
  final ValueChanged<ParkingLotModel> onSelectLot;
  final String? statusLabel;
  final VoidCallback? onRetry;

  const _OfflineMapBackdrop({
    required this.lots,
    required this.selectedLotId,
    required this.userLocation,
    required this.routePoints,
    required this.onSelectLot,
    this.statusLabel,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final points = <LatLng>[
          for (final lot in lots) LatLng(lot.lat, lot.lng),
          ?userLocation,
          ...routePoints,
        ];
        final projection = _BackdropProjection.fit(points, size);

        return Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _BackdropPainter(
                  projection: projection,
                  routePoints: routePoints,
                  userLocation: userLocation,
                ),
              ),
            ),
            for (final lot in lots)
              _buildPin(
                projection.project(LatLng(lot.lat, lot.lng)),
                lot,
                size,
              ),
            if (statusLabel != null)
              Align(
                alignment: const Alignment(-0.9, 0.05),
                child: Material(
                  color: Colors.white.withAlpha(230),
                  elevation: 1,
                  borderRadius: BorderRadius.circular(20),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.map_outlined,
                          size: 15,
                          color: Colors.black54,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          statusLabel!,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.black54,
                          ),
                        ),
                        if (onRetry != null)
                          TextButton(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: onRetry,
                            child: const Text('Retry'),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildPin(Offset position, ParkingLotModel lot, Size size) {
    final isSelected = lot.id == selectedLotId;
    final color = lot.availableSlots <= 0
        ? AppTheme.occupiedColor
        : (isSelected ? MapScreen.mapsBlue : AppTheme.availableColor);

    return Positioned(
      left: (position.dx - 26).clamp(4.0, math.max(4.0, size.width - 60)),
      top: (position.dy - 34).clamp(4.0, math.max(4.0, size.height - 40)),
      child: GestureDetector(
        onTap: () => onSelectLot(lot),
        child: AnimatedScale(
          scale: isSelected ? 1.15 : 1.0,
          duration: const Duration(milliseconds: 160),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white, width: 2),
              boxShadow: const [
                BoxShadow(
                  color: Colors.black26,
                  blurRadius: 6,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.local_parking_rounded,
                  size: 14,
                  color: Colors.white,
                ),
                const SizedBox(width: 2),
                Text(
                  lot.availableSlots > 0 ? '${lot.availableSlots}' : '0',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BackdropPainter extends CustomPainter {
  final _BackdropProjection projection;
  final List<LatLng> routePoints;
  final LatLng? userLocation;

  const _BackdropPainter({
    required this.projection,
    required this.routePoints,
    required this.userLocation,
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFFF1F3F4),
    );

    final blockPaint = Paint()..color = const Color(0xFFE8EAED);
    const block = 64.0;
    for (double x = 0; x < size.width; x += block) {
      for (double y = 0; y < size.height; y += block) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x + 6, y + 6, block - 12, block - 12),
            const Radius.circular(4),
          ),
          blockPaint,
        );
      }
    }

    final parkPaint = Paint()..color = const Color(0xFFD7F0D9);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(size.width * 0.62, size.height * 0.18, 120, 90),
        const Radius.circular(18),
      ),
      parkPaint,
    );

    final roadPaint = Paint()
      ..color = Colors.white
      ..strokeWidth = 12
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(0, size.height * 0.42),
      Offset(size.width, size.height * 0.36),
      roadPaint,
    );
    canvas.drawLine(
      Offset(size.width * 0.35, 0),
      Offset(size.width * 0.5, size.height),
      roadPaint,
    );
    final arterialPaint = Paint()
      ..color = const Color(0xFFFDE293)
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(0, size.height * 0.7),
      Offset(size.width, size.height * 0.62),
      arterialPaint,
    );

    if (routePoints.length >= 2) {
      final path = Path();
      final start = projection.project(routePoints.first);
      path.moveTo(start.dx, start.dy);
      for (final point in routePoints.skip(1)) {
        final offset = projection.project(point);
        path.lineTo(offset.dx, offset.dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = const Color(0xFF1557B0)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 7
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = MapScreen.mapsBlue
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      );
    }

    final user = userLocation;
    if (user != null) {
      final center = projection.project(user);
      canvas.drawCircle(
        center,
        26,
        Paint()..color = MapScreen.mapsBlue.withAlpha(45),
      );
      canvas.drawCircle(center, 10, Paint()..color = Colors.white);
      canvas.drawCircle(center, 7.5, Paint()..color = MapScreen.mapsBlue);
    }
  }

  @override
  bool shouldRepaint(covariant _BackdropPainter oldDelegate) {
    return oldDelegate.routePoints != routePoints ||
        oldDelegate.userLocation != userLocation ||
        oldDelegate.projection.area != projection.area ||
        oldDelegate.projection.minLat != projection.minLat ||
        oldDelegate.projection.minLng != projection.minLng;
  }
}
