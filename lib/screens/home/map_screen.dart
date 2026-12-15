import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_localizations.dart';
import '../../models/parking_lot_model.dart';
import '../../models/parking_slot_model.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../services/parking_service.dart';
import '../../widgets/app_theme.dart';
import '../../widgets/nominatim_search_helper.dart';
import '../../widgets/parking_seed_data.dart';
import '../../widgets/user_location_helper.dart';
import '../parking/slot_map_screen.dart';
import '../splash_screen.dart';

/// Active sort criteria controlled by the `Price` and `Distance` filter chips.
enum LotSortOption {
  none,
  price,
  distance,
}

/// Global open-source **Parq** map screen powered by `flutter_map` + `latlong2`
/// with keyless OpenStreetMap tiles (obsidian `ColorFiltered` dark mode),
/// floating glassmorphic controls, global AR/EN Nominatim search, dynamic
/// Overpass parking discovery alongside live `LOT-01`, non-blocking 6s GPS,
/// and explicit OSRM route polylines.
class MapScreen extends StatefulWidget {
  /// Default fallback center in Ankara (`39.9412, 32.8543`) when GPS is unavailable.
  static const LatLng ankaraCenter = LatLng(39.9412, 32.8543);

  /// Default initial camera zoom level.
  static const double initialZoom = 14.0;

  /// Official keyless OpenStreetMap tile URL template.
  static const String osmTileUrl =
      'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

  /// Package identifier required by OpenStreetMap tile usage policy.
  static const String osmUserAgentPackageName = 'com.parq.smart_parking';

  /// Obsidian dark-mode color inversion matrix applied to OSM tiles in Dark Mode.
  static const List<double> darkTileColorMatrix = <double>[
    -0.26, -0.50, -0.10, 0, 228,
    -0.25, -0.49, -0.10, 0, 228,
    -0.23, -0.46, -0.09, 0, 224,
    0,     0,     0,     1, 0,
  ];

  /// Primary cobalt accent used for user GPS halo and active route polylines.
  static const Color mapsBlue = AppTheme.darkPrimaryAccent;

  /// Optional injected [ParkingService] instance.
  final ParkingService? parkingService;

  /// Optional injected [AuthService] instance.
  final AuthService? authService;

  /// Optional injected [NominatimSearchHelper] for Nominatim, Overpass, and OSRM.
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

  /// Controls whether live network CartoDB tiles are mounted (disabled in offline widget tests).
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
  final MapController _mapController = MapController();

  final Map<String, List<ParkingSlotModel>> _cachedLotSlots =
      <String, List<ParkingSlotModel>>{};
  Stream<List<ParkingLotModel>>? _lotsStream;
  StreamSubscription<List<ParkingSlotModel>>? _lot01SlotsSub;

  Timer? _searchDebounce;
  Timer? _cameraOverpassDebounce;
  int _activeSearchToken = 0;
  int _activeOverpassToken = 0;
  int _activeRouteToken = 0;

  LatLng _cameraCenter = MapScreen.ankaraCenter;
  double _cameraZoom = MapScreen.initialZoom;
  LatLng? _lastOverpassFetchCenter;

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
      _sortOption != LotSortOption.none ||
      _filterEvCharging ||
      _filterDisabled;

  @override
  void initState() {
    super.initState();
    final canStreamFirebase = widget.firebaseAvailable &&
        (Firebase.apps.isNotEmpty || widget.parkingService != null);
    if (canStreamFirebase) {
      _lotsStream = _parkingService.streamParkingLots(onlyActive: true);
      _lot01SlotsSub = _parkingService.streamSlots('lot_01').listen(
        (slots) {
          if (!mounted || slots.isEmpty) return;
          setState(() {
            _cachedLotSlots['lot_01'] = slots;
          });
        },
        onError: (_) {},
      );
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _cameraOverpassDebounce?.cancel();
    _lot01SlotsSub?.cancel();
    _searchController.dispose();
    _mapController.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Safe GPS with strict 6s timeout & finally block
  // ---------------------------------------------------------------------------

  /// Fetches user coordinates with a strict 6-second timeout and `finally` block
  /// so `_isLocatingUser` never freezes. Never triggers auto-routing.
  Future<void> _handleMyLocationTap() async {
    if (_isLocatingUser) return;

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

    try {
      UserLocationOutcome outcome;
      try {
        outcome = await locationFuture.timeout(
          const Duration(seconds: 6),
          onTimeout: () => const UserLocationOutcome.ankaraFallback(
            message:
                'Location request timed out. Keeping Ankara center active.',
          ),
        );
      } catch (_) {
        outcome = const UserLocationOutcome.ankaraFallback();
      }
      if (!mounted) return;

      final l10n = AppLocalizations.of(context);

      if (!outcome.isLiveLocation) {
        final String message;
        if (l10n.isArabic) {
          message = outcome.permissionDenied
              ? l10n.t('locationDenied')
              : l10n.t('locationUnavailable');
        } else {
          message = outcome.message ?? l10n.t('locationDenied');
        }
        _showSnackBar(message);
        _moveCamera(
          MapScreen.ankaraCenter.latitude,
          MapScreen.ankaraCenter.longitude,
          zoom: MapScreen.initialZoom,
        );
        return;
      }

      // Origin moved: clear any stale route without calculating a new one.
      _activeRouteToken++;
      setState(() {
        _userLocation = LatLng(outcome.lat, outcome.lng);
        _userAccuracyMeters = outcome.accuracyMeters;
        _activeRoute = null;
        _activeRouteLotId = null;
        _calculatingRouteLotId = null;
      });

      _showSnackBar(l10n.t('locationShown'));
      _moveCamera(outcome.lat, outcome.lng, zoom: 15.5);
    } finally {
      if (mounted) {
        setState(() {
          _isLocatingUser = false;
        });
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Dynamic Overpass parking & explicit OSRM routing
  // ---------------------------------------------------------------------------

  void _onCameraPositionChanged(MapCamera camera, bool hasGesture) {
    _cameraCenter = camera.center;
    _cameraZoom = camera.zoom;

    if (!hasGesture || !widget.enableNativeMapView || camera.zoom < 12.5) {
      return;
    }

    final previous = _lastOverpassFetchCenter;
    if (previous != null) {
      final movedKm = ParkingSeedData.distanceInKm(
        fromLat: previous.latitude,
        fromLng: previous.longitude,
        toLat: camera.center.latitude,
        toLng: camera.center.longitude,
      );
      if (movedKm < 1.2) {
        return;
      }
    }

    _cameraOverpassDebounce?.cancel();
    _cameraOverpassDebounce = Timer(const Duration(milliseconds: 850), () {
      if (!mounted) return;
      _fetchOverpassForCameraCenter(camera.center);
    });
  }

  Future<void> _fetchOverpassForCameraCenter(LatLng center) async {
    _lastOverpassFetchCenter = center;
    final token = ++_activeOverpassToken;
    setState(() {
      _isFetchingNearbyParking = true;
    });

    final result = await _searchHelper.fetchRealNearbyParkingDetailed(
      center.latitude,
      center.longitude,
      radiusMeters: 1500,
    );
    if (!mounted || token != _activeOverpassToken) return;

    setState(() {
      _isFetchingNearbyParking = false;
      if (!result.usedFallback && result.parkingLots.isNotEmpty) {
        _nearbyOverpassLots = result.parkingLots;
        _overpassDistancesKm = result.distanceByLotId;
      }
    });
  }

  Future<void> _loadNearbyParkingAround(
    NominatimPlace place,
    int overpassToken, {
    required String? areaHint,
  }) async {
    _lastOverpassFetchCenter = LatLng(place.lat, place.lng);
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
    if (nearest != null) {
      _moveCamera(nearest.lat, nearest.lng, zoom: 15.0);
    }
  }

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

  /// Explicitly calculates an OSRM driving route when the user taps Directions.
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

    _fitCameraToPoints(route.polylinePoints);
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

  /// Selects a parking marker, moving the camera and opening its summary card
  /// without ever calculating a route automatically.
  void _selectParkingLot(ParkingLotModel lot) {
    if (_activeRouteLotId != null && _activeRouteLotId != lot.id) {
      _clearRoute();
    }
    setState(() {
      _selectedLotId = lot.id;
      _showSuggestions = false;
    });
    _moveCamera(lot.lat, lot.lng, zoom: math.max(_cameraZoom, 15.0));
  }

  void _moveCamera(double lat, double lng, {double zoom = 14.5}) {
    _cameraCenter = LatLng(lat, lng);
    _cameraZoom = zoom;
    try {
      _mapController.move(_cameraCenter, zoom);
    } catch (_) {
      // MapController has not attached to FlutterMap yet on initial frame.
    }
  }

  void _fitCameraToPoints(List<LatLng> points) {
    if (points.length < 2) {
      if (points.length == 1) {
        _moveCamera(points.first.latitude, points.first.longitude, zoom: 15.0);
      }
      return;
    }
    try {
      final bounds = LatLngBounds.fromPoints(points);
      _mapController.fitCamera(
        CameraFit.bounds(
          bounds: bounds,
          padding: const EdgeInsets.fromLTRB(56, 150, 56, 260),
          maxZoom: 16.0,
        ),
      );
    } catch (_) {
      final dest = points.last;
      _moveCamera(dest.latitude, dest.longitude, zoom: 14.5);
    }
  }

  // ---------------------------------------------------------------------------
  // Global Search (Nominatim AR/EN)
  // ---------------------------------------------------------------------------

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    setState(() {
      _searchQuery = value;
      if (value.trim().isEmpty) {
        _isSearchingPlaces = false;
        _nominatimPlaces = const <NominatimPlace>[];
        _showSuggestions = false;
      }
    });

    final trimmed = value.trim();
    if (trimmed.length < 2) {
      return;
    }

    _searchDebounce = Timer(const Duration(milliseconds: 380), () {
      _executePlaceSearch(trimmed, showErrorSnackBar: false);
    });
  }

  Future<void> _onSearchSubmitted(String value) async {
    _searchDebounce?.cancel();
    final trimmed = value.trim();
    if (trimmed.isEmpty) return;
    FocusScope.of(context).unfocus();
    await _executePlaceSearch(trimmed, showErrorSnackBar: true);
  }

  Future<void> _executePlaceSearch(
    String query, {
    required bool showErrorSnackBar,
  }) async {
    final token = ++_activeSearchToken;
    final langCode = AppLocalizations.of(context).languageCode;
    setState(() {
      _isSearchingPlaces = true;
      _showSuggestions = true;
    });

    final result = await _searchHelper.searchPlaces(
      query,
      biasLat: _cameraCenter.latitude,
      biasLng: _cameraCenter.longitude,
      languageCode: langCode,
    );
    if (!mounted || token != _activeSearchToken) return;

    setState(() {
      _isSearchingPlaces = false;
      _nominatimPlaces = result.places;
      _showSuggestions = true;
    });

    if (showErrorSnackBar && result.errorMessage != null) {
      _showSnackBar(result.errorMessage!);
    }
  }

  Future<void> _selectPlace(NominatimPlace place) async {
    FocusScope.of(context).unfocus();
    final overpassToken = ++_activeOverpassToken;
    _activeRouteToken++;

    setState(() {
      _activeSearchedPlace = place;
      _searchController.text = place.title;
      _searchQuery = place.title;
      _showSuggestions = false;
      _isFetchingNearbyParking = true;
      _nearbyOverpassLots = const <ParkingLotModel>[];
      _overpassDistancesKm = const <String, double>{};
      _activeRoute = null;
      _activeRouteLotId = null;
      _calculatingRouteLotId = null;
      _selectedLotId = null;
    });

    _moveCamera(place.lat, place.lng, zoom: 15.0);
    await _loadNearbyParkingAround(
      place,
      overpassToken,
      areaHint: place.areaName ?? place.title,
    );
  }

  void _clearSearch() {
    _searchDebounce?.cancel();
    _activeSearchToken++;
    _activeOverpassToken++;
    _activeRouteToken++;
    _searchController.clear();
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

  void _resetToAnkara() {
    _clearSearch();
    _clearFilters();
    _moveCamera(
      MapScreen.ankaraCenter.latitude,
      MapScreen.ankaraCenter.longitude,
      zoom: MapScreen.initialZoom,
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
  // Lot Merging, Filtering & Navigation
  // ---------------------------------------------------------------------------

  ParkingLotModel _syncLot01LiveCounts(ParkingLotModel lot) {
    if (lot.id != 'lot_01') {
      return lot;
    }
    final liveSlots = _cachedLotSlots['lot_01'];
    if (liveSlots == null || liveSlots.isEmpty) {
      return lot;
    }
    final availableCount = liveSlots.where((s) => s.isAvailable).length;
    return lot.copyWith(
      totalSlots: liveSlots.length,
      availableSlots: availableCount,
    );
  }

  List<ParkingLotModel> _buildVisibleLots(List<ParkingLotModel> baseLots) {
    final syncedBase = baseLots.map(_syncLot01LiveCounts).toList();
    final lot01 = syncedBase.where((l) => l.id == 'lot_01').toList();

    // Keep live LOT-01 alongside dynamically discovered Overpass parking lots.
    final List<ParkingLotModel> combined;
    if (_nearbyOverpassLots.isNotEmpty) {
      final overpassIds = _nearbyOverpassLots.map((l) => l.id).toSet();
      combined = <ParkingLotModel>[
        ..._nearbyOverpassLots,
        ...lot01.where((l) => !overpassIds.contains(l.id)),
      ];
    } else {
      combined = syncedBase;
    }

    final normalizedQuery =
        NominatimSearchHelper.normalizeTurkishText(_searchQuery.trim());
    final shouldFilterByText =
        normalizedQuery.isNotEmpty && _activeSearchedPlace == null;

    final filtered = combined.where((lot) {
      if (_filterEvCharging &&
          !ParkingSeedData.supportsEvCharging(
            lot,
            knownSlots: _cachedLotSlots[lot.id],
          )) {
        return false;
      }
      if (_filterDisabled &&
          !ParkingSeedData.supportsDisabledAccess(
            lot,
            knownSlots: _cachedLotSlots[lot.id],
          )) {
        return false;
      }
      if (shouldFilterByText) {
        final hay = NominatimSearchHelper.normalizeTurkishText(
          '${lot.name} ${lot.address}',
        );
        // When Nominatim suggestions are showing, keep base pins unless matching locally.
        if (_nominatimPlaces.isEmpty && !hay.contains(normalizedQuery)) {
          return false;
        }
      }
      return true;
    }).toList();

    if (_sortOption == LotSortOption.price) {
      filtered.sort((a, b) => a.pricePerHour.compareTo(b.pricePerHour));
    } else if (_sortOption == LotSortOption.distance) {
      filtered.sort(
        (a, b) => _distanceForLot(a).compareTo(_distanceForLot(b)),
      );
    }

    return filtered;
  }

  double _distanceForLot(ParkingLotModel lot) {
    final cached = _overpassDistancesKm[lot.id];
    if (cached != null && _userLocation == null) {
      return cached;
    }
    final origin = _routeOrigin;
    return ParkingSeedData.distanceInKm(
      fromLat: origin.latitude,
      fromLng: origin.longitude,
      toLat: lot.lat,
      toLng: lot.lng,
    );
  }

  void _prefetchSlotsForCapabilities(List<ParkingLotModel> lots) {
    final canQueryFirebase = widget.firebaseAvailable &&
        (Firebase.apps.isNotEmpty || widget.parkingService != null);
    if (!canQueryFirebase) return;

    for (final lot in lots) {
      if (lot.id.startsWith('osm_') || lot.id.startsWith('fallback_')) {
        continue;
      }
      if (_cachedLotSlots.containsKey(lot.id)) {
        continue;
      }
      _cachedLotSlots[lot.id] = const <ParkingSlotModel>[];
      _prefetchLotSlots(lot.id);
    }
  }

  Future<void> _prefetchLotSlots(String lotId) async {
    try {
      final slots = await _parkingService.fetchSlotsOnce(lotId);
      if (!mounted || slots.isEmpty) return;
      setState(() {
        _cachedLotSlots[lotId] = slots;
      });
    } catch (_) {}
  }

  Future<void> _startExternalNavigation(ParkingLotModel lot) async {
    final uri = Uri.parse(
      'https://www.openstreetmap.org/directions?engine=fossgis_osrm_car&route='
      '${_routeOrigin.latitude}%2C${_routeOrigin.longitude}%3B${lot.lat}%2C${lot.lng}',
    );
    try {
      final launched =
          await launchUrl(uri, mode: LaunchMode.externalApplication);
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
    if (widget.firebaseAvailable && Firebase.apps.isNotEmpty) {
      try {
        await _authService.signOut();
      } catch (_) {}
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

  String _distanceEtaLabel(ParkingLotModel lot) {
    final route = _activeRouteLotId == lot.id ? _activeRoute : null;
    if (route != null) {
      final prefix = route.isFallbackEstimate ? '~' : '';
      return '$prefix${route.distanceKm.toStringAsFixed(1)} km · ${route.durationMinutes} min';
    }
    final km = _distanceForLot(lot);
    if (km < 1.0) {
      return '${(km * 1000).round()} m';
    }
    return '${km.toStringAsFixed(1)} km';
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

    return Stack(
      children: [
        Positioned.fill(
          child: _buildFlutterMap(context, visibleLots, selectedLot),
        ),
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
              padding: const EdgeInsets.fromLTRB(
                12,
                kIsWeb ? 22 : 14,
                12,
                0,
              ),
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

  Widget _buildFlutterMap(
    BuildContext context,
    List<ParkingLotModel> visibleLots,
    ParkingLotModel? selectedLot,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryAccent =
        isDark ? AppTheme.darkPrimaryAccent : AppTheme.lightPrimaryAccent;
    final route = _activeRoute;

    final markers = <Marker>[
      for (final lot in visibleLots)
        Marker(
          point: LatLng(lot.lat, lot.lng),
          width: lot.id == selectedLot?.id ? 66 : 58,
          height: lot.id == selectedLot?.id ? 40 : 36,
          child: _ParkingMapPin(
            lot: lot,
            isSelected: lot.id == selectedLot?.id,
            onTap: () => _selectParkingLot(lot),
          ),
        ),
      if (_userLocation != null)
        Marker(
          point: _userLocation!,
          width: 32,
          height: 32,
          child: const _UserBlueDotMarker(),
        ),
    ];

    return ColoredBox(
      color: isDark ? AppTheme.darkBackground : const Color(0xFFEAEFF5),
      child: FlutterMap(
        mapController: _mapController,
        options: MapOptions(
          initialCenter: MapScreen.ankaraCenter,
          initialZoom: MapScreen.initialZoom,
          minZoom: 2.0,
          maxZoom: 19.0,
          interactionOptions: const InteractionOptions(
            flags: InteractiveFlag.all,
          ),
          onPositionChanged: _onCameraPositionChanged,
          onTap: (_, _) {
            FocusScope.of(context).unfocus();
            if (_showSuggestions) {
              setState(() => _showSuggestions = false);
            }
          },
        ),
        children: <Widget>[
          if (widget.enableNativeMapView)
            isDark
                ? ColorFiltered(
                    colorFilter: const ColorFilter.matrix(
                      MapScreen.darkTileColorMatrix,
                    ),
                    child: TileLayer(
                      urlTemplate: MapScreen.osmTileUrl,
                      userAgentPackageName: MapScreen.osmUserAgentPackageName,
                    ),
                  )
                : TileLayer(
                    urlTemplate: MapScreen.osmTileUrl,
                    userAgentPackageName: MapScreen.osmUserAgentPackageName,
                  ),
          if (_userLocation != null)
            CircleLayer(
              circles: <CircleMarker>[
                CircleMarker(
                  point: _userLocation!,
                  radius:
                      (_userAccuracyMeters ?? 40.0).clamp(18.0, 280.0),
                  useRadiusInMeter: true,
                  color: primaryAccent.withAlpha(34),
                  borderColor: primaryAccent.withAlpha(110),
                  borderStrokeWidth: 1.4,
                ),
              ],
            ),
          if (route != null && route.polylinePoints.length >= 2)
            PolylineLayer(
              polylines: <Polyline>[
                Polyline(
                  points: route.polylinePoints,
                  color: primaryAccent,
                  strokeWidth: 5.0,
                ),
              ],
            ),
          MarkerLayer(markers: markers),
        ],
      ),
    );
  }

  Widget _buildTopPanel(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    final isBusy =
        _isSearchingPlaces || _isFetchingNearbyParking || _isLocatingUser;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _GlassSurface(
          borderRadius: 20,
          child: SizedBox(
            height: 54,
            child: Row(
              children: [
                const SizedBox(width: 6),
                if (_hasActiveSearch)
                  IconButton(
                    tooltip: l10n.t('back'),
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
                    decoration: InputDecoration(
                      hintText: l10n.t('searchHint'),
                      filled: false,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 12,
                      ),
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
                    tooltip: l10n.t('clearSearch'),
                    onPressed: _clearSearch,
                    icon: const Icon(Icons.close_rounded),
                  )
                else
                  IconButton(
                    tooltip: l10n.t('search'),
                    onPressed: () =>
                        _onSearchSubmitted(_searchController.text),
                    icon: Icon(
                      Icons.search_rounded,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                const SizedBox(width: 6),
              ],
            ),
          ),
        ),
        if (_showSuggestions) ...[
          const SizedBox(height: 8),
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
                label: l10n.t('filterAll'),
                selected: !_hasActiveFilters,
                onSelected: (_) => _clearFilters(),
              ),
              _MapChip(
                label: l10n.t('filterPrice'),
                icon: Icons.attach_money_rounded,
                selected: _sortOption == LotSortOption.price,
                onSelected: (selected) => setState(() {
                  _sortOption =
                      selected ? LotSortOption.price : LotSortOption.none;
                }),
              ),
              _MapChip(
                label: l10n.t('filterDistance'),
                icon: Icons.near_me_outlined,
                selected: _sortOption == LotSortOption.distance,
                onSelected: (selected) => setState(() {
                  _sortOption =
                      selected ? LotSortOption.distance : LotSortOption.none;
                }),
              ),
              _MapChip(
                label: l10n.t('filterEv'),
                icon: Icons.ev_station_rounded,
                selected: _filterEvCharging,
                onSelected: (selected) =>
                    setState(() => _filterEvCharging = selected),
              ),
              _MapChip(
                label: l10n.t('filterDisabled'),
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
    final l10n = AppLocalizations.of(context);
    final displayName = widget.currentUserProfile?.fullName ??
        (widget.firebaseAvailable && Firebase.apps.isNotEmpty
            ? (_authService.currentUser?.displayName ??
                _authService.currentUser?.email)
            : null) ??
        'Parq Driver';

    return PopupMenuButton<String>(
      tooltip: l10n.t('account'),
      position: PopupMenuPosition.under,
      onSelected: (value) {
        if (value == 'settings') {
          widget.onOpenSettings?.call();
        } else if (value == 'sign_out') {
          _handleSignOut();
        }
      },
      itemBuilder: (context) => <PopupMenuEntry<String>>[
        PopupMenuItem<String>(
          enabled: false,
          child: Text(
            'Parq • $displayName',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
        const PopupMenuDivider(),
        if (widget.onOpenSettings != null)
          PopupMenuItem<String>(
            value: 'settings',
            child: Row(
              children: [
                const Icon(Icons.settings_outlined, size: 20),
                const SizedBox(width: 10),
                Text(l10n.t('accountSettings')),
              ],
            ),
          ),
        PopupMenuItem<String>(
          value: 'sign_out',
          child: Row(
            children: [
              const Icon(Icons.logout_rounded, size: 20),
              const SizedBox(width: 10),
              Text(l10n.t('signOut')),
            ],
          ),
        ),
      ],
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        child: ParqEmblem(
          size: 36,
          borderRadius: 11,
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
    final l10n = AppLocalizations.of(context);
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
            ? l10n.findingParkingNear(_activeSearchedPlace?.title)
            : l10n.t('loadingLots'),
      );
    } else if (selectedLot == null) {
      card = _StatusCard(
        loading: false,
        message: l10n.t('noLotsMatch'),
        actionLabel: l10n.t('reset'),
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
        onCloseRoute: _clearRoute,
        onStartNavigation: () => _startExternalNavigation(selectedLot),
        onViewSlots: () => _openSlotMap(selectedLot),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _CircleMapButton(
                tooltip: l10n.t('centerOnAnkara'),
                icon: Icons.explore_outlined,
                onPressed: _resetToAnkara,
              ),
              const SizedBox(height: 10),
              _CircleMapButton(
                tooltip: l10n.t('myLocation'),
                icon: Icons.my_location_rounded,
                active: _hasLiveUserLocation,
                loading: _isLocatingUser,
                onPressed: _handleMyLocationTap,
              ),
              const SizedBox(height: 10),
              _DirectionsMapButton(
                tooltip: routeVisible
                    ? l10n.t('closeRoute')
                    : l10n.t('directions'),
                active: routeVisible,
                loading: isRouting,
                onPressed: selectedLot == null
                    ? null
                    : () => _toggleRouteForLot(selectedLot),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (visibleLots.length > 1 &&
            !_isFetchingNearbyParking &&
            !isLoadingLots) ...[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: visibleLots.map((lot) {
                final isSelected = lot.id == selectedLot?.id;
                return Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: ChoiceChip(
                    showCheckmark: false,
                    avatar: Icon(
                      Icons.local_parking_rounded,
                      size: 16,
                      color: lot.availableSlots > 0
                          ? AppTheme.availableColor
                          : AppTheme.occupiedColor,
                    ),
                    label: Text(
                      '${lot.name} (${lot.availableSlots})',
                      style: const TextStyle(
                        fontFeatures: AppTheme.tabularFigures,
                      ),
                    ),
                    selected: isSelected,
                    onSelected: (_) => _selectParkingLot(lot),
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
}

// -----------------------------------------------------------------------------
// Glassmorphic surface & Map pins
// -----------------------------------------------------------------------------

class _GlassSurface extends StatelessWidget {
  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;

  const _GlassSurface({
    required this.child,
    this.borderRadius = 20,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fill = isDark
        ? AppTheme.darkSurface.withAlpha(218)
        : AppTheme.lightSurface.withAlpha(226);
    final hairline = isDark
        ? Colors.white.withAlpha(20)
        : Colors.white.withAlpha(190);

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(borderRadius),
            border: Border.all(color: hairline),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Colors.black.withAlpha(isDark ? 64 : 18),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Material(
            type: MaterialType.transparency,
            child: child,
          ),
        ),
      ),
    );
  }
}

class _ParkingMapPin extends StatelessWidget {
  final ParkingLotModel lot;
  final bool isSelected;
  final VoidCallback onTap;

  const _ParkingMapPin({
    required this.lot,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hasVacancy = lot.availableSlots > 0;
    final statusColor =
        hasVacancy ? AppTheme.availableColor : AppTheme.occupiedColor;
    final primaryAccent =
        isDark ? AppTheme.darkPrimaryAccent : AppTheme.lightPrimaryAccent;

    return GestureDetector(
      onTap: onTap,
      child: AnimatedScale(
        scale: isSelected ? 1.08 : 1.0,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: isSelected
                ? primaryAccent
                : (isDark ? AppTheme.darkSurface : AppTheme.lightSurface),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: isSelected ? Colors.white : statusColor,
              width: 1.6,
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Colors.black.withAlpha(55),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: isSelected ? Colors.white : statusColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 5),
              Text(
                '${lot.availableSlots}',
                style: TextStyle(
                  color: isSelected
                      ? Colors.white
                      : (isDark
                          ? AppTheme.darkTextPrimary
                          : AppTheme.lightTextPrimary),
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                  fontFeatures: AppTheme.tabularFigures,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UserBlueDotMarker extends StatelessWidget {
  const _UserBlueDotMarker();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          color: MapScreen.mapsBlue,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 3),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: MapScreen.mapsBlue.withAlpha(130),
              blurRadius: 10,
              spreadRadius: 2,
            ),
          ],
        ),
      ),
    );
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
      child: _GlassSurface(
        borderRadius: 25,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: loading ? null : onPressed,
            child: SizedBox(
              width: 48,
              height: 48,
              child: Center(
                child: loading
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.3,
                          color: colorScheme.primary,
                        ),
                      )
                    : Icon(
                        icon,
                        size: 22,
                        color: active
                            ? colorScheme.primary
                            : colorScheme.onSurface,
                      ),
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
    final colorScheme = Theme.of(context).colorScheme;
    final enabled = onPressed != null;
    final background = !enabled
        ? Colors.grey.shade500
        : (active ? AppTheme.occupiedColor : colorScheme.primary);

    return Tooltip(
      message: tooltip,
      child: Material(
        elevation: 0,
        color: background,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: (loading || !enabled) ? null : onPressed,
          child: SizedBox(
            width: 52,
            height: 52,
            child: Center(
              child: loading
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.3,
                        color: Colors.white,
                      ),
                    )
                  : Icon(
                      active ? Icons.close_rounded : Icons.directions_rounded,
                      size: 25,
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: FilterChip(
        showCheckmark: false,
        visualDensity: VisualDensity.compact,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
        side: BorderSide.none,
        avatar: icon == null
            ? null
            : Icon(
                icon,
                size: 16,
                color: selected
                    ? colorScheme.primary
                    : colorScheme.onSurfaceVariant,
              ),
        label: Text(label),
        labelStyle: TextStyle(
          fontWeight: FontWeight.w600,
          color: selected ? colorScheme.primary : colorScheme.onSurface,
        ),
        selected: selected,
        backgroundColor: isDark
            ? AppTheme.darkSurface.withAlpha(222)
            : AppTheme.lightSurface.withAlpha(232),
        selectedColor: colorScheme.primaryContainer,
        onSelected: onSelected,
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
    final l10n = AppLocalizations.of(context);

    return _GlassSurface(
      borderRadius: 20,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 260),
        child: places.isEmpty
            ? Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  isSearching
                      ? l10n.t('searchingAnkara')
                      : l10n.t('noPlaces'),
                  style: textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              )
            : ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 6),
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
                        color: colorScheme.primary,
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
                        fontFeatures: AppTheme.tabularFigures,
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
// Floating Glass Bottom Summary Sheet
// -----------------------------------------------------------------------------

class _CompactLotCard extends StatelessWidget {
  final ParkingLotModel lot;
  final String distanceEtaLabel;
  final bool isRouting;
  final bool routeVisible;
  final bool hasEvCharging;
  final bool hasDisabledAccess;
  final VoidCallback onDirections;
  final VoidCallback onCloseRoute;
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
    required this.onCloseRoute,
    required this.onStartNavigation,
    required this.onViewSlots,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final l10n = AppLocalizations.of(context);
    final hasVacancy = lot.availableSlots > 0;
    final priceLabel = lot.pricePerHour <= 0
        ? l10n.t('free')
        : '\$${lot.pricePerHour.toStringAsFixed(2)}/hr';

    return _GlassSurface(
      borderRadius: 20,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top drag-pill handle
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: colorScheme.onSurfaceVariant.withAlpha(80),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
          const SizedBox(height: 10),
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
                        fontWeight: FontWeight.w700,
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
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  l10n.freeSlotsLabel(lot.availableSlots, lot.totalSlots),
                  style: textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontFeatures: AppTheme.tabularFigures,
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
                label: isRouting
                    ? l10n.t('calculatingRoute')
                    : distanceEtaLabel,
                highlighted: routeVisible,
              ),
              _InfoPill(icon: Icons.payments_outlined, label: priceLabel),
              if (hasEvCharging)
                _InfoPill(
                  icon: Icons.ev_station_rounded,
                  label: l10n.t('ev'),
                ),
              if (hasDisabledAccess)
                _InfoPill(
                  icon: Icons.accessible_forward_rounded,
                  label: l10n.t('accessible'),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (routeVisible) ...[
                Expanded(
                  child: OutlinedButton.icon(
                    key: const Key('close_route_button'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.occupiedColor,
                      side: BorderSide(
                        color: AppTheme.occupiedColor.withAlpha(140),
                      ),
                    ),
                    onPressed: onCloseRoute,
                    icon: const Icon(Icons.close_rounded, size: 18),
                    label: Text(l10n.t('closeRoute')),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  key: const Key('start_external_nav_button'),
                  tooltip: l10n.t('start'),
                  onPressed: onStartNavigation,
                  icon: const Icon(Icons.navigation_rounded, size: 20),
                ),
                const SizedBox(width: 8),
              ] else ...[
                Expanded(
                  child: FilledButton.icon(
                    key: const Key('directions_action_button'),
                    onPressed: isRouting ? null : onDirections,
                    icon: const Icon(Icons.directions_rounded, size: 19),
                    label: Text(l10n.t('directions')),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('view_slots_action_button'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: colorScheme.primary,
                  ),
                  onPressed: onViewSlots,
                  icon: const Icon(Icons.grid_view_rounded, size: 19),
                  label: Text(l10n.t('viewSlots')),
                ),
              ),
            ],
          ),
        ],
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
        highlighted ? colorScheme.primary : colorScheme.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: highlighted
            ? colorScheme.primaryContainer
            : colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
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
                  fontFeatures: AppTheme.tabularFigures,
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
    return _GlassSurface(
      borderRadius: 20,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          if (loading)
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2.3,
                color: colorScheme.primary,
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
    );
  }
}
