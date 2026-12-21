import 'dart:async';
import 'dart:math' as math;

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_localizations.dart';
import '../../core/app_state_controller.dart';
import '../../core/currency_formatter.dart';
import '../../models/booking_model.dart';
import '../../models/parking_lot_model.dart';
import '../../models/parking_slot_model.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../services/local_cache_service.dart';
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

/// Controller allowing a parent shell's [PopScope] to dismiss active
/// overlays on [MapScreen] (suggestions, route panel, active search)
/// and target a lot when re-booking from past history.
class MapBackController {
  bool Function()? _onDismissOverlay;
  void Function(BookingModel booking)? _onRebookBooking;

  /// Dismisses the topmost active overlay inside [MapScreen] if present.
  bool dismissActiveOverlay() => _onDismissOverlay?.call() ?? false;

  /// Focuses the lot referenced by [booking] and opens its slot flow, or shows
  /// a graceful message if the lot is no longer active/available.
  void openLotForRebook(BookingModel booking) => _onRebookBooking?.call(booking);
}

/// Global open-source **Parq** map screen powered by `flutter_map` + `latlong2`
/// with official keyless OpenStreetMap tiles in Light style across both Light
/// and Dark Mode (showing building names, shops, and local POIs), Carbon Black
/// dark UI overlays, global AR/EN Nominatim search, database-only parking lots,
/// non-blocking GPS, and explicit OSRM route polylines.
class MapScreen extends StatefulWidget {
  /// Default fallback center in Ankara (`39.9412, 32.8543`) on initial load.
  static const LatLng ankaraCenter = LatLng(39.9412, 32.8543);

  /// Default initial camera zoom level.
  static const double initialZoom = 14.0;

  /// Full valid Web Mercator world bounds preventing horizontal duplication
  /// and dragging into blank grey space while allowing full global browsing.
  static final LatLngBounds worldBounds = LatLngBounds(
    const LatLng(-85.0, -180.0),
    const LatLng(85.0, 180.0),
  );

  /// Computes a viewport-aware minimum zoom so the world never duplicates
  /// side-by-side on mobile portrait or wide desktop/web screens.
  static double computeMinZoomForViewport(Size viewportSize) {
    final maxDim = math.max(viewportSize.width, viewportSize.height);
    final fitZoom = math.log(math.max(maxDim, 256.0) / 256.0) / math.ln2;
    final baseMin = viewportSize.width >= 900 ? 3.5 : 3.0;
    return math.max(baseMin, (fitZoom * 10).ceil() / 10.0);
  }

  /// Official keyless OpenStreetMap raster tile URL template (always Light style).
  static const String osmTileUrl =
      'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

  /// Package identifier required by OpenStreetMap tile usage policy.
  static const String osmUserAgentPackageName = 'com.parq.smart_parking';

  /// Debounce duration applied to Nominatim autocomplete typing.
  static const Duration searchDebounceDuration = Duration(milliseconds: 350);

  /// Primary accent used for user GPS dot and active route polylines.
  static const Color mapsBlue = Color(0xFF3B82F6);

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

  /// Controls whether live network OpenStreetMap tiles are mounted (disabled in offline widget tests).
  final bool enableNativeMapView;

  /// Optional back-navigation controller allowing parent shells to dismiss map overlays.
  final MapBackController? backController;

  /// Optional [LocalCacheService] override for persisted viewport & lot snapshots.
  final LocalCacheService? cacheService;

  /// Starts the screen in offline-banner state (useful for deterministic tests).
  final bool initialOffline;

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
    this.backController,
    this.cacheService,
    this.initialOffline = false,
  });

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> with TickerProviderStateMixin {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _expandedSearchFocusNode = FocusNode();
  final MapController _mapController = MapController();
  final SearchHistoryManager _historyManager = const SearchHistoryManager();

  AnimationController? _cameraAnimController;

  final Map<String, List<ParkingSlotModel>> _cachedLotSlots =
      <String, List<ParkingSlotModel>>{};
  List<ParkingLotModel> _latestBaseLots = ParkingSeedData.sampleLots;
  List<SearchHistoryEntry> _recentSearches = const <SearchHistoryEntry>[];
  String? _loadedHistoryScopeKey;
  int _historyLoadToken = 0;
  List<CachedLotSnapshot> _cachedLotSnapshots = const <CachedLotSnapshot>[];
  DateTime? _cachedLotsUpdatedAt;
  DateTime? _lastLotCacheWriteAt;

  Stream<List<ParkingLotModel>>? _lotsStream;
  StreamSubscription<Map<String, List<ParkingSlotModel>>>? _allLotsSlotsSub;

  Timer? _searchDebounce;
  Timer? _cameraOverpassDebounce;
  Timer? _cameraCacheDebounce;
  Timer? _overpassBannerTimer;
  Timer? _tileRetryTimer;
  http.Client? _ownedHttpClient;
  late final TileProvider _tileProvider;
  late NominatimSearchHelper _effectiveSearchHelper;
  int _activeSearchToken = 0;
  int _activeOverpassToken = 0;
  int _activeRouteToken = 0;
  int _tileRetryAttempt = 0;
  int _autoTileRetries = 0;
  int _lotsStreamRetryAttempt = 0;

  LatLng _cameraCenter = MapScreen.ankaraCenter;
  double _cameraZoom = MapScreen.initialZoom;
  bool _userHasInteractedWithCamera = false;
  bool _hasShownGpsDeniedNotice = false;

  String _searchQuery = '';
  bool _isSearchExpanded = false;
  SearchOverlayFilter _searchOverlayFilter = SearchOverlayFilter.all;
  bool _isSearchingPlaces = false;
  bool _isFetchingNearbyParking = false;
  bool _isLocatingUser = false;
  bool _showSuggestions = false;
  bool _isOffline = false;
  bool _hasTileLoadError = false;
  String? _searchErrorMessage;
  String? _overpassErrorMessage;
  String? _gpsErrorMessage;

  LocalCacheService get _cacheService =>
      widget.cacheService ?? const LocalCacheService();

  LatLng? _userLocation;
  double? _userAccuracyMeters;

  DrivingRouteResult? _activeRoute;
  String? _activeRouteLotId;
  String? _calculatingRouteLotId;

  List<NominatimPlace> _nominatimPlaces = const <NominatimPlace>[];
  NominatimPlace? _activeSearchedPlace;
  Map<String, double> _overpassDistancesKm = const <String, double>{};

  LotSortOption _sortOption = LotSortOption.none;
  bool _filterEvCharging = false;
  bool _filterDisabled = false;
  String? _selectedLotId;

  ParkingService get _parkingService =>
      widget.parkingService ?? ParkingService();
  AuthService get _authService => widget.authService ?? AuthService();
  NominatimSearchHelper get _searchHelper => _effectiveSearchHelper;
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
    _tileProvider = NetworkTileProvider(
      attemptDecodeOfHttpErrorResponses: false,
    );
    _isOffline = widget.initialOffline;
    if (widget.searchHelper != null) {
      _effectiveSearchHelper = widget.searchHelper!;
    } else {
      _ownedHttpClient = http.Client();
      _effectiveSearchHelper = NominatimSearchHelper(client: _ownedHttpClient);
    }
    widget.backController?._onDismissOverlay = _dismissTopOverlay;
    widget.backController?._onRebookBooking = _handleRebookBooking;
    unawaited(_loadInitialCache());
    _initFirebaseStreams();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncHistoryScopeAndReloadIfNeeded();
  }

  void _initFirebaseStreams() {
    _allLotsSlotsSub?.cancel();
    final canStreamFirebase = widget.firebaseAvailable &&
        (Firebase.apps.isNotEmpty || widget.parkingService != null);
    if (canStreamFirebase) {
      _lotsStream = _parkingService.streamParkingLots(onlyActive: true);
      _allLotsSlotsSub = _parkingService.streamAllLotsSlots().listen(
        (allLotsSlots) {
          if (!mounted || allLotsSlots.isEmpty) return;
          var changed = false;
          for (final entry in allLotsSlots.entries) {
            if (entry.value.isNotEmpty) {
              _cachedLotSlots[ParkingService.normalizeLotId(entry.key)] =
                  entry.value;
              changed = true;
            }
          }
          if (changed) {
            setState(() {});
          }
        },
        onError: (_) {},
      );
    } else {
      _lotsStream = null;
    }
  }

  Future<void> _loadInitialCache() async {
    final camera = await _cacheService.loadMapCamera();
    final snapshots = await _cacheService.loadLotSnapshots();
    if (!mounted) return;

    if (camera != null &&
        !_userHasInteractedWithCamera &&
        _selectedLotId == null &&
        _activeSearchedPlace == null) {
      _moveCamera(camera.lat, camera.lng, zoom: camera.zoom);
    }

    if (snapshots.isNotEmpty) {
      DateTime latest = snapshots.first.updatedAt;
      for (final snap in snapshots) {
        if (snap.updatedAt.isAfter(latest)) {
          latest = snap.updatedAt;
        }
      }
      setState(() {
        _cachedLotSnapshots = snapshots;
        _cachedLotsUpdatedAt = latest;
      });
    }
  }

  void _persistLiveLotsThrottled(List<ParkingLotModel> liveLots) {
    if (liveLots.isEmpty) return;
    final now = DateTime.now().toUtc();
    if (_lastLotCacheWriteAt != null &&
        now.difference(_lastLotCacheWriteAt!) < const Duration(seconds: 30)) {
      return;
    }
    _lastLotCacheWriteAt = now;
    _cachedLotsUpdatedAt = now;
    _cachedLotSnapshots = liveLots
        .map(
          (lot) => CachedLotSnapshot.fromParkingLotModel(lot, updatedAt: now),
        )
        .toList(growable: false);
    unawaited(_cacheService.saveLotSnapshots(liveLots, updatedAt: now));
  }

  void _retryOfflineAndFailedState() {
    setState(() {
      _isOffline = false;
      _hasTileLoadError = false;
      _autoTileRetries = 0;
      _tileRetryAttempt++;
      _lotsStreamRetryAttempt++;
      _gpsErrorMessage = null;
      _overpassErrorMessage = null;
      _searchErrorMessage = null;
      _initFirebaseStreams();
    });

    if (_searchQuery.trim().length >= 2) {
      unawaited(
        _executePlaceSearch(_searchQuery.trim(), showErrorSnackBar: false),
      );
    }
    if (_activeRoute != null &&
        _activeRoute!.isFallbackEstimate &&
        _activeRouteLotId != null) {
      for (final lot in _latestBaseLots) {
        if (lot.id == _activeRouteLotId) {
          unawaited(_calculateRouteToLot(lot));
          break;
        }
      }
    }
  }

  ({String? userId, bool isGuest}) _resolveHistoryScope() {
    final appState = AppStateScope.maybeOf(context);
    final profile = widget.currentUserProfile;
    final firebaseUser =
        (widget.firebaseAvailable && Firebase.apps.isNotEmpty)
            ? _authService.currentUser
            : null;

    final isGuest = (appState?.isGuest ?? false) ||
        (firebaseUser?.isAnonymous ?? false) ||
        (profile?.directoryRole?.trim().toLowerCase() == 'guest');

    if (isGuest) {
      return (userId: null, isGuest: true);
    }

    final candidates = <String?>[
      appState?.activeUid,
      profile?.uid,
      firebaseUser?.uid,
    ];
    for (final raw in candidates) {
      final trimmed = raw?.trim();
      if (trimmed != null && trimmed.isNotEmpty) {
        return (userId: trimmed, isGuest: false);
      }
    }
    return (userId: null, isGuest: true);
  }

  void _syncHistoryScopeAndReloadIfNeeded() {
    final scope = _resolveHistoryScope();
    final nextKey = SearchHistoryManager.storageKeyForUser(
      userId: scope.userId,
      isGuest: scope.isGuest,
    );
    if (_loadedHistoryScopeKey == nextKey) {
      return;
    }
    _loadedHistoryScopeKey = nextKey;
    _recentSearches = const <SearchHistoryEntry>[];
    unawaited(_loadSearchHistory());
  }

  Future<void> _loadSearchHistory() async {
    final scope = _resolveHistoryScope();
    final token = ++_historyLoadToken;
    final loaded = await _historyManager.load(
      userId: scope.userId,
      isGuest: scope.isGuest,
    );
    if (!mounted || token != _historyLoadToken) return;
    setState(() {
      _recentSearches = loaded;
    });
  }

  @override
  void didUpdateWidget(covariant MapScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.backController != widget.backController) {
      if (oldWidget.backController?._onDismissOverlay == _dismissTopOverlay) {
        oldWidget.backController?._onDismissOverlay = null;
      }
      if (oldWidget.backController?._onRebookBooking == _handleRebookBooking) {
        oldWidget.backController?._onRebookBooking = null;
      }
      widget.backController?._onDismissOverlay = _dismissTopOverlay;
      widget.backController?._onRebookBooking = _handleRebookBooking;
    }
    if (oldWidget.searchHelper != widget.searchHelper) {
      if (widget.searchHelper != null) {
        _ownedHttpClient?.close();
        _ownedHttpClient = null;
        _effectiveSearchHelper = widget.searchHelper!;
      } else {
        _ownedHttpClient ??= http.Client();
        _effectiveSearchHelper = NominatimSearchHelper(client: _ownedHttpClient);
      }
    }
    if (oldWidget.currentUserProfile?.uid != widget.currentUserProfile?.uid ||
        oldWidget.currentUserProfile?.directoryRole !=
            widget.currentUserProfile?.directoryRole) {
      _syncHistoryScopeAndReloadIfNeeded();
    }
  }

  bool _dismissTopOverlay() {
    if (!mounted) {
      return false;
    }
    if (_isSearchExpanded) {
      _closeSearchOverlay();
      return true;
    }
    if (_showSuggestions) {
      FocusScope.of(context).unfocus();
      setState(() {
        _showSuggestions = false;
      });
      return true;
    }
    if (_activeRoute != null || _calculatingRouteLotId != null) {
      _clearRoute();
      return true;
    }
    if (_hasActiveSearch) {
      FocusScope.of(context).unfocus();
      _clearSearch();
      return true;
    }
    return false;
  }

  void _openSearchOverlay() {
    if (_isSearchExpanded) {
      return;
    }
    setState(() {
      _isSearchExpanded = true;
      _showSuggestions = true;
    });
    unawaited(_loadSearchHistory());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _isSearchExpanded) {
        _expandedSearchFocusNode.requestFocus();
      }
    });
  }

  void _closeSearchOverlay() {
    FocusScope.of(context).unfocus();
    setState(() {
      _isSearchExpanded = false;
      _showSuggestions = false;
    });
  }

  @override
  void dispose() {
    if (widget.backController?._onDismissOverlay == _dismissTopOverlay) {
      widget.backController?._onDismissOverlay = null;
    }
    if (widget.backController?._onRebookBooking == _handleRebookBooking) {
      widget.backController?._onRebookBooking = null;
    }
    _searchDebounce?.cancel();
    _cameraOverpassDebounce?.cancel();
    _cameraCacheDebounce?.cancel();
    _overpassBannerTimer?.cancel();
    _tileRetryTimer?.cancel();
    _ownedHttpClient?.close();
    _ownedHttpClient = null;
    _allLotsSlotsSub?.cancel();
    _cameraAnimController?.dispose();
    _expandedSearchFocusNode.dispose();
    _searchController.dispose();
    _tileProvider.dispose();
    _mapController.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Safe GPS with strict 6s timeout & finally block
  // ---------------------------------------------------------------------------

  /// Fetches real device/browser coordinates with a 15-second timeout and
  /// `finally` block so `_isLocatingUser` never freezes. Never places a fake
  /// dot at Ankara fallback coordinates and never auto-triggers routing.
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
          const Duration(seconds: 15),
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

      if (!outcome.hasValidLiveCoordinates) {
        final String message;
        if (outcome.permissionDeniedForever) {
          message = l10n.t('locationDeniedForever');
        } else if (outcome.locationServicesDisabled) {
          message = l10n.t('locationServicesDisabled');
        } else if (l10n.isArabic || l10n.isTurkish) {
          final isTimeout =
              outcome.message?.toLowerCase().contains('timed out') ?? false;
          message = isTimeout
              ? l10n.t('locationTimedOut')
              : (outcome.permissionDenied
                  ? l10n.t('locationDenied')
                  : l10n.t('locationUnavailable'));
        } else {
          message = outcome.message ?? l10n.t('locationDenied');
        }
        setState(() {
          _gpsErrorMessage = message;
          _userLocation = null;
          _userAccuracyMeters = null;
        });
        final isTransientRepeatDenial = outcome.permissionDenied &&
            !outcome.permissionDeniedForever &&
            _hasShownGpsDeniedNotice;
        if (!isTransientRepeatDenial) {
          if (outcome.permissionDenied && !outcome.permissionDeniedForever) {
            _hasShownGpsDeniedNotice = true;
          }
          _showSnackBar(message);
        }
        return;
      }

      // Origin moved: clear any stale route without auto-routing and animate
      // smoothly to the user's real location.
      final realPoint = LatLng(outcome.lat, outcome.lng);
      _activeRouteToken++;
      setState(() {
        _gpsErrorMessage = null;
        _userLocation = realPoint;
        _userAccuracyMeters = outcome.accuracyMeters;
        _activeRoute = null;
        _activeRouteLotId = null;
        _calculatingRouteLotId = null;
      });

      _showSnackBar(l10n.t('locationShown'));
      _animateCameraTo(outcome.lat, outcome.lng, zoom: 15.5);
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
    if (hasGesture) {
      _userHasInteractedWithCamera = true;
      if (_gpsErrorMessage != null) {
        setState(() {
          _gpsErrorMessage = null;
        });
      }
    }

    _cameraCacheDebounce?.cancel();
    _cameraCacheDebounce = Timer(const Duration(milliseconds: 600), () {
      unawaited(
        _cacheService.saveMapCamera(
          lat: camera.center.latitude,
          lng: camera.center.longitude,
          zoom: camera.zoom,
        ),
      );
    });
  }

  void _showOverpassWarningBanner(String message) {
    _overpassBannerTimer?.cancel();
    _overpassErrorMessage = message;
    _overpassBannerTimer = Timer(const Duration(seconds: 5), () {
      if (!mounted) {
        return;
      }
      setState(() {
        _overpassErrorMessage = null;
      });
    });
  }

  void _dismissOverpassWarningBanner() {
    _overpassBannerTimer?.cancel();
    _overpassBannerTimer = null;
    if (_overpassErrorMessage == null) {
      return;
    }
    setState(() {
      _overpassErrorMessage = null;
    });
  }

  Future<void> _fetchOverpassForCameraCenter(
    LatLng center, {
    bool bypassCooldown = false,
  }) async {
    final token = ++_activeOverpassToken;
    setState(() {
      _isFetchingNearbyParking = true;
    });

    try {
      final result = await _searchHelper.fetchRealNearbyParkingDetailed(
        center.latitude,
        center.longitude,
        radiusMeters: 1500,
        bypassCooldown: bypassCooldown,
        isCancelled: () => !mounted || token != _activeOverpassToken,
      );
      if (!mounted || token != _activeOverpassToken) return;

      setState(() {
        _isFetchingNearbyParking = false;
        if (!result.usedFallback && result.parkingLots.isNotEmpty) {
          _isOffline = false;
          _overpassBannerTimer?.cancel();
          _overpassErrorMessage = null;
          _overpassDistancesKm = result.distanceByLotId;
        } else if (result.isNetworkOffline) {
          _isOffline = true;
          _showOverpassWarningBanner(result.noticeMessage ?? '');
        }
      });
    } finally {
      if (mounted &&
          token == _activeOverpassToken &&
          _isFetchingNearbyParking) {
        setState(() {
          _isFetchingNearbyParking = false;
        });
      }
    }
  }

  Future<void> _loadNearbyParkingAround(
    NominatimPlace place,
    int overpassToken, {
    required String? areaHint,
    bool bypassCooldown = false,
  }) async {
    try {
      final result = await _searchHelper.fetchRealNearbyParkingDetailed(
        place.lat,
        place.lng,
        radiusMeters: 1500,
        areaHint: areaHint,
        bypassCooldown: bypassCooldown,
        isCancelled: () => !mounted || overpassToken != _activeOverpassToken,
      );
      if (!mounted || overpassToken != _activeOverpassToken) return;

      final nearest =
          result.parkingLots.isNotEmpty ? result.parkingLots.first : null;
      _activeRouteToken++;
      setState(() {
        _isFetchingNearbyParking = false;
        _overpassDistancesKm = result.distanceByLotId;
        _selectedLotId = nearest?.id ?? _selectedLotId;
        _activeRoute = null;
        _activeRouteLotId = null;
        _calculatingRouteLotId = null;
        if (result.isNetworkOffline) {
          _isOffline = true;
          _overpassBannerTimer?.cancel();
          _overpassErrorMessage = result.noticeMessage;
        } else if (result.usedFallback) {
          if (!result.isCooldownActive) {
            _showOverpassWarningBanner(result.noticeMessage ?? '');
          }
        } else {
          _isOffline = false;
          _overpassBannerTimer?.cancel();
          _overpassErrorMessage = null;
        }
      });

      if (nearest != null) {
        _moveCamera(nearest.lat, nearest.lng, zoom: 15.0);
      }
    } finally {
      if (mounted &&
          overpassToken == _activeOverpassToken &&
          _isFetchingNearbyParking) {
        setState(() {
          _isFetchingNearbyParking = false;
        });
      }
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
    _cameraAnimController?.stop();
    _cameraCenter = LatLng(lat, lng);
    _cameraZoom = zoom;
    try {
      _mapController.move(_cameraCenter, zoom);
    } catch (_) {
      // MapController has not attached to FlutterMap yet on initial frame.
    }
  }

  void _animateCameraTo(double lat, double lng, {double zoom = 16.0}) {
    final startCenter = _cameraCenter;
    final startZoom = _cameraZoom;
    _cameraCenter = LatLng(lat, lng);
    _cameraZoom = zoom;

    _cameraAnimController?.stop();
    _cameraAnimController?.dispose();
    final controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    _cameraAnimController = controller;
    final curve = CurvedAnimation(parent: controller, curve: Curves.easeOutCubic);

    controller.addListener(() {
      final t = curve.value;
      final curLat = startCenter.latitude + (lat - startCenter.latitude) * t;
      final curLng = startCenter.longitude + (lng - startCenter.longitude) * t;
      final curZoom = startZoom + (zoom - startZoom) * t;
      try {
        _mapController.move(LatLng(curLat, curLng), curZoom);
      } catch (_) {}
    });

    controller.addStatusListener((status) {
      if (status == AnimationStatus.completed ||
          status == AnimationStatus.dismissed) {
        if (identical(_cameraAnimController, controller)) {
          controller.dispose();
          _cameraAnimController = null;
        }
      }
    });

    controller.forward();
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
      if (!_isSearchExpanded && value.trim().isNotEmpty) {
        _isSearchExpanded = true;
      }
      if (value.trim().isEmpty) {
        _activeSearchToken++;
        _isSearchingPlaces = false;
        _nominatimPlaces = const <NominatimPlace>[];
      } else {
        _showSuggestions = true;
      }
    });

    final trimmed = value.trim();
    if (trimmed.length < 2) {
      return;
    }

    _searchDebounce = Timer(MapScreen.searchDebounceDuration, () {
      _executePlaceSearch(trimmed, showErrorSnackBar: false);
    });
  }

  Future<void> _onSearchSubmitted(String value) async {
    _searchDebounce?.cancel();
    final trimmed = value.trim();
    if (trimmed.isEmpty) return;
    FocusScope.of(context).unfocus();
    await _executePlaceSearch(
      trimmed,
      showErrorSnackBar: true,
      saveTopMatchToHistory: true,
    );
  }

  Future<void> _executePlaceSearch(
    String query, {
    required bool showErrorSnackBar,
    bool saveTopMatchToHistory = false,
  }) async {
    final token = ++_activeSearchToken;
    final langCode = AppLocalizations.of(context).languageCode;
    final l10n = AppLocalizations.of(context);
    setState(() {
      _isSearchingPlaces = true;
      _searchErrorMessage = null;
      _showSuggestions = true;
    });

    try {
      final result = await _searchHelper.searchPlaces(
        query,
        biasLat: _routeOrigin.latitude,
        biasLng: _routeOrigin.longitude,
        languageCode: langCode,
        isCancelled: () => !mounted || token != _activeSearchToken,
      );
      if (!mounted || token != _activeSearchToken) return;

      List<SearchHistoryEntry>? updatedHistory;
      if (saveTopMatchToHistory && result.places.isNotEmpty) {
        final top = result.places.first;
        final scope = _resolveHistoryScope();
        updatedHistory = await _historyManager.saveEntry(
          SearchHistoryEntry(
            query: query,
            title: top.title,
            subtitle: top.districtSubtitle ?? top.areaName ?? '',
            lat: top.lat,
            lng: top.lng,
            isParqLot: false,
            savedAtMs: DateTime.now().millisecondsSinceEpoch,
          ),
          userId: scope.userId,
          isGuest: scope.isGuest,
        );
        if (!mounted || token != _activeSearchToken) return;
      }

      setState(() {
        _isSearchingPlaces = false;
        _nominatimPlaces = result.places;
        if (updatedHistory != null) {
          _recentSearches = updatedHistory;
        }
        _showSuggestions = true;
        if (result.isNetworkOffline) {
          _isOffline = true;
          _searchErrorMessage = result.errorMessage;
        } else if (result.isRateLimited) {
          _searchErrorMessage = l10n.t('searchRateLimited');
        } else {
          _searchErrorMessage = result.errorMessage;
          if (result.errorMessage == null) {
            _isOffline = false;
          }
        }
      });

      if (result.isRateLimited) {
        _showSnackBar(l10n.t('searchRateLimited'));
      } else if (showErrorSnackBar && result.errorMessage != null) {
        _showSnackBar(result.errorMessage!);
      }
    } finally {
      if (mounted && token == _activeSearchToken && _isSearchingPlaces) {
        setState(() {
          _isSearchingPlaces = false;
        });
      }
    }
  }

  Future<void> _selectLocalLotFromSearch(ParkingLotModel lot) async {
    FocusScope.of(context).unfocus();
    _searchDebounce?.cancel();
    _activeSearchToken++;
    _activeOverpassToken++;
    _activeRouteToken++;
    if (_isSearchingPlaces || _isFetchingNearbyParking) {
      setState(() {
        _isSearchingPlaces = false;
        _isFetchingNearbyParking = false;
      });
    }

    final scope = _resolveHistoryScope();
    final updatedHistory = await _historyManager.saveEntry(
      SearchHistoryEntry(
        query: lot.name,
        title: lot.name,
        subtitle: lot.address,
        lat: lot.lat,
        lng: lot.lng,
        lotId: lot.id,
        isParqLot: true,
        savedAtMs: DateTime.now().millisecondsSinceEpoch,
      ),
      userId: scope.userId,
      isGuest: scope.isGuest,
    );
    if (!mounted) return;

    setState(() {
      _recentSearches = updatedHistory;
      _searchController.text = lot.name;
      _searchQuery = lot.name;
      _isSearchingPlaces = false;
      _isFetchingNearbyParking = false;
      _activeSearchedPlace = null;
      _isSearchExpanded = false;
      _showSuggestions = false;
      _selectedLotId = lot.id;
      _activeRoute = null;
      _activeRouteLotId = null;
      _calculatingRouteLotId = null;
    });

    _animateCameraTo(lot.lat, lot.lng, zoom: 16.0);
  }

  Future<void> _selectRecentHistoryEntry(SearchHistoryEntry entry) async {
    if (entry.isParqLot && entry.lotId != null) {
      final syncedAll = _latestBaseLots.map(_syncLotLiveCounts).toList();
      ParkingLotModel? matchedLot;
      for (final lot in syncedAll) {
        if (lot.id == entry.lotId) {
          matchedLot = lot;
          break;
        }
      }
      if (matchedLot != null) {
        await _selectLocalLotFromSearch(matchedLot);
        return;
      }

      // Lot is no longer in the live list: animate cleanly to saved coordinates
      // without issuing any redundant Nominatim request.
      FocusScope.of(context).unfocus();
      _searchDebounce?.cancel();
      _activeSearchToken++;
      _activeOverpassToken++;
      setState(() {
        _searchController.text = entry.title;
        _searchQuery = entry.title;
        _isSearchingPlaces = false;
        _isFetchingNearbyParking = false;
        _isSearchExpanded = false;
        _showSuggestions = false;
      });
      _animateCameraTo(entry.lat, entry.lng, zoom: 16.0);
      return;
    }

    // Coordinates are already saved: animate directly and query nearby parking
    // via Overpass without issuing a redundant Nominatim search request.
    await _selectPlace(
      NominatimPlace(
        placeId: 'history_${entry.savedAtMs}',
        title: entry.title,
        displayName: entry.subtitle.isNotEmpty
            ? '${entry.title}, ${entry.subtitle}'
            : entry.title,
        districtSubtitle: entry.subtitle,
        areaName: entry.subtitle.isNotEmpty ? entry.subtitle : entry.title,
        lat: entry.lat,
        lng: entry.lng,
        distanceFromAnkaraKm: ParkingSeedData.distanceInKm(
          fromLat: _routeOrigin.latitude,
          fromLng: _routeOrigin.longitude,
          toLat: entry.lat,
          toLng: entry.lng,
        ),
      ),
    );
  }

  Future<void> _removeSearchHistoryEntry(SearchHistoryEntry entry) async {
    final scope = _resolveHistoryScope();
    final updated = await _historyManager.removeEntry(
      entry,
      userId: scope.userId,
      isGuest: scope.isGuest,
    );
    if (!mounted) return;
    final l10n = AppLocalizations.of(context);
    setState(() {
      _recentSearches = updated;
    });
    _showSnackBar(l10n.t('historyItemRemoved'));
  }

  Future<void> _clearSearchHistory() async {
    final scope = _resolveHistoryScope();
    await _historyManager.clear(
      userId: scope.userId,
      isGuest: scope.isGuest,
    );
    if (!mounted) return;
    final l10n = AppLocalizations.of(context);
    setState(() {
      _recentSearches = const <SearchHistoryEntry>[];
    });
    _showSnackBar(l10n.t('historyCleared'));
  }

  Future<void> _selectPlace(NominatimPlace place) async {
    FocusScope.of(context).unfocus();
    _searchDebounce?.cancel();
    _activeOverpassToken++;
    _activeSearchToken++;
    _activeRouteToken++;
    setState(() {
      _activeSearchedPlace = place;
      _searchController.text = place.title;
      _searchQuery = place.title;
      _isSearchingPlaces = false;
      _isSearchExpanded = false;
      _showSuggestions = false;
      _isFetchingNearbyParking = false;
      _overpassDistancesKm = const <String, double>{};
      _overpassErrorMessage = null;
      _activeRoute = null;
      _activeRouteLotId = null;
      _calculatingRouteLotId = null;
    });

    _animateCameraTo(place.lat, place.lng, zoom: 15.8);

    final scope = _resolveHistoryScope();
    final updatedHistory = await _historyManager.saveEntry(
      SearchHistoryEntry(
        query: place.title,
        title: place.title,
        subtitle: place.districtSubtitle ?? place.areaName ?? '',
        lat: place.lat,
        lng: place.lng,
        isParqLot: false,
        savedAtMs: DateTime.now().millisecondsSinceEpoch,
      ),
      userId: scope.userId,
      isGuest: scope.isGuest,
    );
    if (!mounted) return;
    setState(() {
      _recentSearches = updatedHistory;
    });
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
      _isSearchExpanded = false;
      _showSuggestions = false;
      _nominatimPlaces = const <NominatimPlace>[];
      _activeSearchedPlace = null;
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

  ParkingLotModel _syncLotLiveCounts(ParkingLotModel lot) {
    final normalizedId = ParkingService.normalizeLotId(lot.id);
    final liveSlots = _cachedLotSlots[normalizedId];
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
    // Only display parking lots loaded from the app's own database / repository.
    final combined = baseLots.map(_syncLotLiveCounts).toList();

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
    final l10n = AppLocalizations.of(context);
    if (!lot.lat.isFinite || !lot.lng.isFinite) {
      _showSnackBar(l10n.t('navigationUnavailable'));
      return;
    }
    final uri = Uri.parse(
      'https://www.openstreetmap.org/directions?engine=fossgis_osrm_car&route='
      '${_routeOrigin.latitude}%2C${_routeOrigin.longitude}%3B${lot.lat}%2C${lot.lng}',
    );
    try {
      final launched =
          await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!launched && mounted) {
        _showSnackBar('${l10n.t('couldNotOpenNavigation')} (${lot.name})');
      }
    } catch (_) {
      if (mounted) {
        _showSnackBar(l10n.t('navigationUnavailable'));
      }
    }
  }

  void _openSlotMap(
    ParkingLotModel lot, {
    String? initialSlotId,
    String? initialPlateNumber,
  }) {
    final onRequestSignIn = widget.onSignedOut != null
        ? () {
            AppStateScope.maybeOf(context)?.resetUserSession();
            widget.onSignedOut?.call();
          }
        : null;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => SlotMapScreen(
          lotId: lot.id,
          lot: lot,
          parkingService: widget.parkingService,
          firebaseAvailable: widget.firebaseAvailable,
          initialSlotId: initialSlotId,
          initialPlateNumber: initialPlateNumber,
          onRequestSignIn: onRequestSignIn,
        ),
      ),
    );
  }

  void _handleRebookBooking(BookingModel booking) {
    if (!mounted) return;
    final targetId = booking.lotId.trim();
    final normalizedTarget = ParkingService.normalizeLotId(targetId);
    ParkingLotModel? matched;
    for (final lot in _latestBaseLots) {
      if (lot.id == targetId || lot.id == normalizedTarget) {
        matched = _syncLotLiveCounts(lot);
        break;
      }
    }
    if (matched == null || !matched.isActive) {
      _showSnackBar(AppLocalizations.of(context).t('rebookLotUnavailable'));
      return;
    }

    setState(() {
      _selectedLotId = matched!.id;
      _isSearchExpanded = false;
      _showSuggestions = false;
    });
    _animateCameraTo(matched.lat, matched.lng, zoom: 16.0);
    _openSlotMap(
      matched,
      initialSlotId: booking.slotId.isNotEmpty ? booking.slotId : null,
      initialPlateNumber:
          booking.plateNumber.isNotEmpty ? booking.plateNumber : null,
    );
  }

  Future<void> _handleSignOut() async {
    if (widget.firebaseAvailable && Firebase.apps.isNotEmpty) {
      try {
        await _authService.signOut();
      } catch (_) {}
    }
    if (!mounted) {
      return;
    }
    AppStateScope.maybeOf(context)?.resetUserSession();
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
    final cachedModels = _cachedLotSnapshots
        .map((s) => s.toParkingLotModel())
        .toList(growable: false);

    final Widget body;
    if (_lotsStream == null) {
      final hasCached = cachedModels.isNotEmpty;
      body = _buildMapExperience(
        context,
        hasCached ? cachedModels : ParkingSeedData.sampleLots,
        isShowingCachedData: hasCached || _isOffline,
      );
    } else {
      body = StreamBuilder<List<ParkingLotModel>>(
        key: ValueKey<int>(_lotsStreamRetryAttempt),
        stream: _lotsStream,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            if (cachedModels.isNotEmpty) {
              return _buildMapExperience(
                context,
                cachedModels,
                isShowingCachedData: true,
              );
            }
            return _buildMapExperience(
              context,
              const <ParkingLotModel>[],
              isLoadingLots: true,
            );
          }

          if (snapshot.hasError) {
            return _buildMapExperience(
              context,
              cachedModels.isNotEmpty
                  ? cachedModels
                  : ParkingSeedData.sampleLots,
              isShowingCachedData: true,
              hasLotsStreamError: true,
            );
          }

          final liveLots = snapshot.data ?? const <ParkingLotModel>[];
          if (liveLots.isEmpty) {
            return _buildMapExperience(
              context,
              cachedModels.isNotEmpty
                  ? cachedModels
                  : ParkingSeedData.sampleLots,
              isShowingCachedData: cachedModels.isNotEmpty,
            );
          }

          _persistLiveLotsThrottled(liveLots);
          if (_isOffline) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && _isOffline) {
                setState(() => _isOffline = false);
              }
            });
          }

          return _buildMapExperience(
            context,
            liveLots,
            isShowingCachedData: false,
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
    bool isShowingCachedData = false,
    bool hasLotsStreamError = false,
  }) {
    if (allLots.isNotEmpty) {
      _latestBaseLots = allLots;
    }
    _prefetchSlotsForCapabilities(allLots);
    final visibleLots = _buildVisibleLots(allLots);
    final ParkingLotModel? selectedLot = visibleLots.isEmpty
        ? null
        : visibleLots.firstWhere(
            (lot) => lot.id == _selectedLotId,
            orElse: () => visibleLots.first,
          );

    final syncedSearchLots =
        (allLots.isNotEmpty ? allLots : _latestBaseLots)
            .map(_syncLotLiveCounts)
            .toList(growable: false);

    return Stack(
      children: [
        Positioned.fill(
          child: RepaintBoundary(
            child: _buildFlutterMap(context, visibleLots, selectedLot),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: _buildBottomPanel(
                context,
                visibleLots: visibleLots,
                selectedLot: selectedLot,
                isLoadingLots: isLoadingLots,
                isShowingCachedData: isShowingCachedData,
                hasLotsStreamError: hasLotsStreamError,
              ),
            ),
          ),
        ),
        if (!_isSearchExpanded)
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
        if (_isSearchExpanded)
          Positioned.fill(
            child: _ExpandableSearchOverlay(
              key: const Key('map_search_overlay'),
              controller: _searchController,
              focusNode: _expandedSearchFocusNode,
              query: _searchQuery,
              isSearching: _isSearchingPlaces,
              searchError: _searchErrorMessage,
              activeFilter: _searchOverlayFilter,
              recentSearches: _recentSearches,
              localLots: syncedSearchLots,
              externalPlaces: _nominatimPlaces,
              origin: _routeOrigin,
              onClose: _closeSearchOverlay,
              onClearQuery: () {
                _searchDebounce?.cancel();
                _activeSearchToken++;
                _searchController.clear();
                setState(() {
                  _searchQuery = '';
                  _isSearchingPlaces = false;
                  _searchErrorMessage = null;
                  _nominatimPlaces = const <NominatimPlace>[];
                });
              },
              onChanged: _onSearchChanged,
              onSubmitted: _onSearchSubmitted,
              onRetrySearch: () {
                final q = _searchQuery.trim();
                if (q.isNotEmpty) {
                  unawaited(_executePlaceSearch(q, showErrorSnackBar: false));
                }
              },
              onFilterChanged: (filter) {
                setState(() {
                  _searchOverlayFilter = filter;
                });
              },
              onSelectLocalLot: _selectLocalLotFromSearch,
              onSelectExternalPlace: _selectPlace,
              onSelectRecent: _selectRecentHistoryEntry,
              onRemoveRecent: _removeSearchHistoryEntry,
              onClearHistory: _clearSearchHistory,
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
      if (_activeSearchedPlace != null)
        Marker(
          point: LatLng(
            _activeSearchedPlace!.lat,
            _activeSearchedPlace!.lng,
          ),
          width: 40,
          height: 40,
          child: const _SearchedDestinationMarker(),
        ),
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

    return SizedBox.expand(
      child: ColoredBox(
        color: const Color(0xFFF2EFE9),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final minZoom = MapScreen.computeMinZoomForViewport(
              constraints.biggest,
            );
            return FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: MapScreen.ankaraCenter,
                initialZoom: MapScreen.initialZoom,
                minZoom: minZoom,
                maxZoom: 19.0,
                backgroundColor: const Color(0xFFF2EFE9),
                backgroundGridOptions: null,
                cameraConstraint: CameraConstraint.contain(
                  bounds: MapScreen.worldBounds,
                ),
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
                  TileLayer(
                    key: ValueKey<int>(_tileRetryAttempt),
                    urlTemplate: MapScreen.osmTileUrl,
                    userAgentPackageName: MapScreen.osmUserAgentPackageName,
                    tileProvider: _tileProvider,
                    minNativeZoom: 0,
                    maxNativeZoom: 19,
                    keepBuffer: 2,
                    panBuffer: 1,
                    evictErrorTileStrategy:
                        EvictErrorTileStrategy.notVisibleRespectMargin,
                    tileDisplay: const TileDisplay.instantaneous(),
                    errorTileCallback: (_, _, _) {
                      if (_autoTileRetries < 1) {
                        if (_tileRetryTimer?.isActive != true) {
                          _tileRetryTimer = Timer(
                            const Duration(milliseconds: 2500),
                            () {
                              if (!mounted) return;
                              setState(() {
                                _autoTileRetries++;
                                _tileRetryAttempt++;
                              });
                            },
                          );
                        }
                        return;
                      }
                      if (!_hasTileLoadError) {
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted && !_hasTileLoadError) {
                            setState(() => _hasTileLoadError = true);
                          }
                        });
                      }
                    },
                  ),
                if (_userLocation != null)
                  RepaintBoundary(
                    child: CircleLayer(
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
                  ),
                if (route != null && route.polylinePoints.length >= 2)
                  RepaintBoundary(
                    child: PolylineLayer(
                      polylines: <Polyline>[
                        Polyline(
                          points: route.polylinePoints,
                          color: primaryAccent,
                          strokeWidth: 5.0,
                        ),
                      ],
                    ),
                  ),
                RepaintBoundary(
                  child: MarkerLayer(markers: markers),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildTopPanel(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    final isBusy = _isSearchingPlaces || _isLocatingUser;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _GlassSurface(
          borderRadius: 28,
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
                    key: const Key('collapsed_search_field'),
                    controller: _searchController,
                    textInputAction: TextInputAction.search,
                    onChanged: _onSearchChanged,
                    onSubmitted: _onSearchSubmitted,
                    onTap: _openSearchOverlay,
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
                    onPressed: _openSearchOverlay,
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
    bool isShowingCachedData = false,
    bool hasLotsStreamError = false,
  }) {
    final l10n = AppLocalizations.of(context);
    final routeVisible = selectedLot != null &&
        _activeRoute != null &&
        _activeRouteLotId == selectedLot.id;
    final isRouting =
        selectedLot != null && _calculatingRouteLotId == selectedLot.id;
    final routeIsFallback =
        routeVisible && (_activeRoute?.isFallbackEstimate ?? false);

    final Widget card;
    if (isLoadingLots && selectedLot == null) {
      card = _StatusCard(
        loading: true,
        message: l10n.t('loadingLots'),
      );
    } else if (selectedLot == null && _isFetchingNearbyParking) {
      card = _StatusCard(
        loading: true,
        message: l10n.findingParkingNear(_activeSearchedPlace?.title),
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
        isCachedData: isShowingCachedData,
        cachedUpdatedAt: _cachedLotsUpdatedAt,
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
        if (_isOffline)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _InlineRetryBanner(
              key: const Key('offline_connectivity_banner'),
              icon: Icons.wifi_off_rounded,
              message: l10n.t('offlineBannerText'),
              retryLabel: l10n.t('retry'),
              retryKey: const Key('offline_banner_retry_button'),
              onRetry: _retryOfflineAndFailedState,
              isWarning: true,
            ),
          )
        else if (hasLotsStreamError)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _InlineRetryBanner(
              key: const Key('lots_stream_error_banner'),
              icon: Icons.cloud_off_rounded,
              message: l10n.t('firebaseLotsError'),
              retryLabel: l10n.t('retry'),
              retryKey: const Key('lots_stream_retry_button'),
              onRetry: _retryOfflineAndFailedState,
            ),
          ),
        if (_hasTileLoadError)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _InlineRetryBanner(
              key: const Key('tile_error_banner'),
              icon: Icons.map_outlined,
              message: l10n.t('tileLoadWarning'),
              retryLabel: l10n.t('retry'),
              retryKey: const Key('tile_retry_button'),
              onRetry: () {
                setState(() {
                  _hasTileLoadError = false;
                  _autoTileRetries = 0;
                  _tileRetryAttempt++;
                });
              },
            ),
          ),
        if (_isFetchingNearbyParking && selectedLot != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: _DiscoveryStatusPill(
                key: const Key('nearby_discovery_chip'),
                message: l10n.findingParkingNear(_activeSearchedPlace?.title),
              ),
            ),
          ),
        if (_overpassErrorMessage != null && !_isOffline)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: _InlineRetryBanner(
              key: const Key('overpass_error_banner'),
              icon: Icons.local_parking_outlined,
              message: l10n.t('overpassErrorMessage'),
              retryLabel: l10n.t('retry'),
              retryKey: const Key('overpass_retry_button'),
              dismissKey: const Key('overpass_dismiss_button'),
              dismissTooltip: l10n.t('close'),
              onDismiss: _dismissOverpassWarningBanner,
              compact: true,
              isWarning: true,
              onRetry: () {
                _dismissOverpassWarningBanner();
                final place = _activeSearchedPlace;
                if (place != null) {
                  final token = ++_activeOverpassToken;
                  setState(() {
                    _isFetchingNearbyParking = true;
                  });
                  unawaited(
                    _loadNearbyParkingAround(
                      place,
                      token,
                      areaHint: place.areaName ?? place.title,
                      bypassCooldown: true,
                    ),
                  );
                } else {
                  unawaited(
                    _fetchOverpassForCameraCenter(
                      _cameraCenter,
                      bypassCooldown: true,
                    ),
                  );
                }
              },
            ),
          ),
        if (routeIsFallback)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _InlineRetryBanner(
              key: const Key('osrm_error_banner'),
              icon: Icons.directions_outlined,
              message: l10n.t('osrmErrorMessage'),
              retryLabel: l10n.t('retry'),
              retryKey: const Key('osrm_retry_button'),
              onRetry: () => unawaited(_calculateRouteToLot(selectedLot)),
            ),
          ),
        if (_gpsErrorMessage != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _InlineRetryBanner(
              key: const Key('gps_error_banner'),
              icon: Icons.location_off_outlined,
              message: l10n.t('gpsErrorBanner'),
              retryLabel: l10n.t('retry'),
              retryKey: const Key('gps_retry_button'),
              onRetry: () => unawaited(_handleMyLocationTap()),
            ),
          ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (widget.enableNativeMapView)
              Container(
                key: const Key('map_tile_attribution'),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Theme.of(context).brightness == Brightness.dark
                      ? const Color(0xD90B0C12)
                      : const Color(0xE6FFFFFF),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: Theme.of(context).brightness == Brightness.dark
                        ? Colors.white.withValues(alpha: 0.14)
                        : Colors.black.withValues(alpha: 0.10),
                  ),
                ),
                child: Text(
                  '© OpenStreetMap contributors',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: Theme.of(context).brightness == Brightness.dark
                        ? const Color(0xFFE5E7EB)
                        : const Color(0xFF334155),
                  ),
                ),
              ),
            const Spacer(),
            Column(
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
          ],
        ),
        const SizedBox(height: 10),
        if (visibleLots.length > 1 && !(isLoadingLots && selectedLot == null)) ...[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: visibleLots.map((lot) {
                final brightness = Theme.of(context).brightness;
                final isSelected = lot.id == selectedLot?.id;
                final selectedBg = AppTheme.chipSelectedBackground(brightness);
                final selectedFg = AppTheme.chipSelectedForeground(brightness);
                final fg = isSelected
                    ? selectedFg
                    : Theme.of(context).colorScheme.onSurface;
                return Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: ChoiceChip(
                    showCheckmark: false,
                    avatar: Icon(
                      Icons.local_parking_outlined,
                      size: 16,
                      color: isSelected
                          ? selectedFg
                          : (lot.availableSlots > 0
                              ? AppTheme.availableColor
                              : AppTheme.occupiedColor),
                    ),
                    label: Text(
                      '${lot.name} (${lot.availableSlots})',
                      style: TextStyle(
                        color: fg,
                        fontWeight: FontWeight.w600,
                        fontFeatures: AppTheme.tabularFigures,
                      ),
                    ),
                    selected: isSelected,
                    selectedColor: selectedBg,
                    backgroundColor: AppTheme.surfaceColor(brightness),
                    side: BorderSide(
                      color: isSelected
                          ? selectedBg
                          : AppTheme.hairlineColor(brightness),
                    ),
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
    final brightness = Theme.of(context).brightness;
    final isDark = brightness == Brightness.dark;
    final fill = isDark
        ? const Color(0xF212181A)
        : const Color(0xF5FFFFFF);
    final hairline = AppTheme.hairlineColor(brightness);

    return RepaintBoundary(
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(borderRadius),
          border: Border.all(color: hairline, width: 1),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.34 : 0.10),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(borderRadius),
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
    final brightness = Theme.of(context).brightness;
    final isDark = brightness == Brightness.dark;
    final hasVacancy = lot.availableSlots > 0;
    final statusColor =
        hasVacancy ? AppTheme.availableColor : AppTheme.maintenanceColor;
    final pillBg = isSelected
        ? AppTheme.primaryCtaBackground(brightness)
        : AppTheme.surfaceColor(brightness);
    final pillFg = isSelected
        ? AppTheme.primaryCtaForeground(brightness)
        : (isDark ? AppTheme.darkTextPrimary : AppTheme.lightTextPrimary);
    final hairline = isSelected
        ? AppTheme.primaryCtaBackground(brightness)
        : AppTheme.hairlineColor(brightness);

    return GestureDetector(
      onTap: onTap,
      child: AnimatedScale(
        scale: isSelected ? 1.08 : 1.0,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: pillBg,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: hairline, width: 1.2),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.24),
                blurRadius: 6,
                offset: const Offset(0, 2),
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
                  color: statusColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 5),
              Text(
                '${lot.availableSlots}',
                style: AppTheme.monoStyle(
                  color: pillFg,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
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

class _DiscoveryStatusPill extends StatelessWidget {
  final String message;

  const _DiscoveryStatusPill({
    super.key,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return _GlassSurface(
      borderRadius: 18,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 13,
              height: 13,
              child: CircularProgressIndicator(
                strokeWidth: 1.8,
                color: colorScheme.primary,
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                message,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSurface,
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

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
    final brightness = Theme.of(context).brightness;
    final enabled = onPressed != null;
    final background = !enabled
        ? AppTheme.hairlineColor(brightness)
        : (active
            ? AppTheme.occupiedColor
            : AppTheme.primaryCtaBackground(brightness));
    final foreground = !enabled
        ? AppTheme.darkTextSecondary
        : (active ? Colors.white : AppTheme.primaryCtaForeground(brightness));

    return Tooltip(
      message: tooltip,
      child: Material(
        elevation: 0,
        color: background,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: (loading || !enabled) ? null : onPressed,
          child: SizedBox(
            width: 50,
            height: 50,
            child: Center(
              child: loading
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.3,
                        color: foreground,
                      ),
                    )
                  : Icon(
                      active ? Icons.close_rounded : Icons.directions_rounded,
                      size: 23,
                      color: foreground,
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
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final colorScheme = Theme.of(context).colorScheme;
    final selectedBg = AppTheme.chipSelectedBackground(brightness);
    final selectedFg = AppTheme.chipSelectedForeground(brightness);
    final hairline = AppTheme.hairlineColor(brightness);
    final fg = selected ? selectedFg : colorScheme.onSurface;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: FilterChip(
        showCheckmark: false,
        visualDensity: VisualDensity.compact,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
        ),
        side: BorderSide(
          color: selected ? selectedBg : hairline,
          width: 1,
        ),
        avatar: icon == null
            ? null
            : Icon(
                icon,
                size: 15,
                color: selected ? selectedFg : colorScheme.onSurfaceVariant,
              ),
        label: Text(label),
        labelStyle: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
        selected: selected,
        backgroundColor: AppTheme.surfaceColor(brightness),
        selectedColor: selectedBg,
        onSelected: onSelected,
      ),
    );
  }
}

class _SearchedDestinationMarker extends StatelessWidget {
  const _SearchedDestinationMarker();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.occupiedColor,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2.5),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withAlpha(65),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: const Icon(
        Icons.location_on_rounded,
        size: 22,
        color: Colors.white,
      ),
    );
  }
}

class _ExpandableSearchOverlay extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final String query;
  final bool isSearching;
  final String? searchError;
  final SearchOverlayFilter activeFilter;
  final List<SearchHistoryEntry> recentSearches;
  final List<ParkingLotModel> localLots;
  final List<NominatimPlace> externalPlaces;
  final LatLng origin;
  final VoidCallback onClose;
  final VoidCallback onClearQuery;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onRetrySearch;
  final ValueChanged<SearchOverlayFilter> onFilterChanged;
  final ValueChanged<ParkingLotModel> onSelectLocalLot;
  final ValueChanged<NominatimPlace> onSelectExternalPlace;
  final ValueChanged<SearchHistoryEntry> onSelectRecent;
  final ValueChanged<SearchHistoryEntry> onRemoveRecent;
  final VoidCallback onClearHistory;

  const _ExpandableSearchOverlay({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.query,
    required this.isSearching,
    this.searchError,
    required this.activeFilter,
    required this.recentSearches,
    required this.localLots,
    required this.externalPlaces,
    required this.origin,
    required this.onClose,
    required this.onClearQuery,
    required this.onChanged,
    required this.onSubmitted,
    required this.onRetrySearch,
    required this.onFilterChanged,
    required this.onSelectLocalLot,
    required this.onSelectExternalPlace,
    required this.onSelectRecent,
    required this.onRemoveRecent,
    required this.onClearHistory,
  });

  IconData _categoryIcon(String? category) {
    final normalized = category?.trim().toLowerCase() ?? '';
    if (normalized.contains('park')) {
      return Icons.local_parking_rounded;
    }
    if (normalized.contains('hospital') || normalized.contains('clinic')) {
      return Icons.local_hospital_outlined;
    }
    if (normalized.contains('station') ||
        normalized.contains('rail') ||
        normalized.contains('subway') ||
        normalized.contains('bus')) {
      return Icons.train_outlined;
    }
    if (normalized.contains('mall') ||
        normalized.contains('shop') ||
        normalized.contains('retail')) {
      return Icons.shopping_bag_outlined;
    }
    return Icons.location_on_outlined;
  }

  String _formatDistanceKm(double km) {
    if (km < 1.0) {
      return '${(km * 1000).round()} m';
    }
    return '${km.toStringAsFixed(1)} km';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final l10n = AppLocalizations.of(context);
    final surfaceColor = isDark ? AppTheme.darkSurface : AppTheme.lightSurface;

    final showHistorySection = query.trim().isEmpty &&
        activeFilter == SearchOverlayFilter.all &&
        recentSearches.isNotEmpty;

    final combinedResults = NominatimSearchHelper.buildCombinedResults(
      query: query,
      filter: activeFilter,
      localLots: localLots,
      externalPlaces: query.trim().isEmpty ? const <NominatimPlace>[] : externalPlaces,
      originLat: origin.latitude,
      originLng: origin.longitude,
    );

    final rowEntries = <Widget>[];
    if (showHistorySection) {
      rowEntries.add(
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 8, 4),
          child: Row(
            children: [
              Icon(
                Icons.history_rounded,
                size: 18,
                color: colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.t('recentSearches'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.labelLarge?.copyWith(
                    color: colorScheme.onSurface,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              TextButton(
                key: const Key('clear_search_history_button'),
                onPressed: onClearHistory,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                child: Text(l10n.t('clearHistory')),
              ),
            ],
          ),
        ),
      );
      for (var i = 0; i < recentSearches.length; i++) {
        final entry = recentSearches[i];
        final distKm = ParkingSeedData.distanceInKm(
          fromLat: origin.latitude,
          fromLng: origin.longitude,
          toLat: entry.lat,
          toLng: entry.lng,
        );
        rowEntries.add(
          ListTile(
            key: Key('recent_search_item_$i'),
            contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 0, 6, 0),
            leading: CircleAvatar(
              radius: 18,
              backgroundColor: entry.isParqLot
                  ? AppTheme.availableColor.withAlpha(32)
                  : colorScheme.surfaceContainerHighest,
              child: Icon(
                entry.isParqLot
                    ? Icons.local_parking_rounded
                    : Icons.history_rounded,
                size: 18,
                color: entry.isParqLot
                    ? AppTheme.availableColor
                    : colorScheme.onSurfaceVariant,
              ),
            ),
            title: Row(
              children: [
                if (entry.isParqLot) ...[
                  Container(
                    margin: const EdgeInsetsDirectional.only(end: 6),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.availableColor,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      l10n.t('parqBadge'),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
                Expanded(
                  child: Text(
                    entry.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            subtitle: entry.subtitle.isNotEmpty
                ? Text(
                    entry.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  )
                : null,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _formatDistanceKm(distKm),
                  style: textTheme.labelSmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    fontFeatures: AppTheme.tabularFigures,
                  ),
                ),
                const SizedBox(width: 2),
                IconButton(
                  key: Key('remove_search_history_$i'),
                  tooltip: l10n.t('removeFromHistory'),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                  iconSize: 18,
                  color: colorScheme.onSurfaceVariant,
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => onRemoveRecent(entry),
                ),
              ],
            ),
            onTap: () => onSelectRecent(entry),
          ),
        );
      }
      if (combinedResults.isNotEmpty) {
        rowEntries.add(
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Divider(
              height: 1,
              color: colorScheme.outlineVariant,
            ),
          ),
        );
      }
    }

    for (final item in combinedResults) {
      if (item.isLocalParqLot) {
        final lot = item.lot!;
        rowEntries.add(
          ListTile(
            key: Key('search_result_lot_${lot.id}'),
            leading: CircleAvatar(
              radius: 18,
              backgroundColor: AppTheme.availableColor.withAlpha(34),
              child: const Icon(
                Icons.local_parking_rounded,
                size: 19,
                color: AppTheme.availableColor,
              ),
            ),
            title: Row(
              children: [
                Container(
                  key: Key('parq_lot_badge_${lot.id}'),
                  margin: const EdgeInsetsDirectional.only(end: 6),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.availableColor,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    l10n.t('parqBadge'),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    lot.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            subtitle: Text(
              '${lot.address} • ${l10n.freeSlotsLabel(lot.availableSlots, lot.totalSlots)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.bodySmall?.copyWith(
                color: lot.availableSlots > 0
                    ? AppTheme.availableColor
                    : colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
                fontFeatures: AppTheme.tabularFigures,
              ),
            ),
            trailing: Text(
              _formatDistanceKm(item.distanceKm),
              style: textTheme.labelSmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
                fontFeatures: AppTheme.tabularFigures,
              ),
            ),
            onTap: () => onSelectLocalLot(lot),
          ),
        );
      } else {
        final place = item.place!;
        final subtitle = (place.districtSubtitle?.isNotEmpty == true)
            ? place.districtSubtitle!
            : place.displayName;
        rowEntries.add(
          ListTile(
            key: Key('search_result_place_${place.placeId}'),
            leading: CircleAvatar(
              radius: 18,
              backgroundColor: colorScheme.surfaceContainerHighest,
              child: Icon(
                _categoryIcon(place.category),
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
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: Text(
              _formatDistanceKm(item.distanceKm),
              style: textTheme.labelSmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
                fontFeatures: AppTheme.tabularFigures,
              ),
            ),
            onTap: () => onSelectExternalPlace(place),
          ),
        );
      }
    }

    return Material(
      color: surfaceColor,
      child: Directionality(
        textDirection: l10n.textDirection,
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                    child: Container(
                      height: 54,
                      decoration: BoxDecoration(
                        color: isDark
                            ? AppTheme.darkSurface
                            : AppTheme.lightSurface,
                        borderRadius: BorderRadius.circular(28),
                        border: Border.all(
                          color: AppTheme.hairlineColor(
                            Theme.of(context).brightness,
                          ),
                        ),
                      ),
                      child: Row(
                        children: [
                          IconButton(
                            key: const Key('search_overlay_back_button'),
                            tooltip: l10n.t('back'),
                            onPressed: onClose,
                            icon: const Icon(Icons.arrow_back_rounded),
                          ),
                          Expanded(
                            child: TextField(
                              key: const Key('expanded_search_field'),
                              controller: controller,
                              focusNode: focusNode,
                              autofocus: true,
                              textInputAction: TextInputAction.search,
                              onChanged: onChanged,
                              onSubmitted: onSubmitted,
                              style: textTheme.bodyLarge,
                              decoration: InputDecoration(
                                hintText: l10n.t('searchHint'),
                                filled: false,
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 12,
                                ),
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                              ),
                            ),
                          ),
                          if (isSearching)
                            const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 8),
                              child: SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                ),
                              ),
                            ),
                          if (query.isNotEmpty)
                            IconButton(
                              key: const Key('search_overlay_clear_button'),
                              tooltip: l10n.t('clearSearch'),
                              onPressed: onClearQuery,
                              icon: const Icon(Icons.close_rounded),
                            ),
                        ],
                      ),
                    ),
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        _MapChip(
                          key: const Key('search_filter_all'),
                          label: l10n.t('filterAll'),
                          selected: activeFilter == SearchOverlayFilter.all,
                          onSelected: (_) =>
                              onFilterChanged(SearchOverlayFilter.all),
                        ),
                        _MapChip(
                          key: const Key('search_filter_parq_lots'),
                          label: l10n.t('searchFilterParqLots'),
                          icon: Icons.local_parking_rounded,
                          selected:
                              activeFilter == SearchOverlayFilter.parqLots,
                          onSelected: (_) =>
                              onFilterChanged(SearchOverlayFilter.parqLots),
                        ),
                        _MapChip(
                          key: const Key('search_filter_available_now'),
                          label: l10n.t('searchFilterAvailableNow'),
                          icon: Icons.check_circle_outline_rounded,
                          selected:
                              activeFilter == SearchOverlayFilter.availableNow,
                          onSelected: (_) => onFilterChanged(
                            SearchOverlayFilter.availableNow,
                          ),
                        ),
                        _MapChip(
                          key: const Key('search_filter_nearby_parking'),
                          label: l10n.t('searchFilterNearbyParking'),
                          icon: Icons.near_me_outlined,
                          selected:
                              activeFilter == SearchOverlayFilter.nearbyParking,
                          onSelected: (_) => onFilterChanged(
                            SearchOverlayFilter.nearbyParking,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Divider(height: 1),
                  if (searchError != null && searchError!.trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 2),
                      child: _InlineRetryBanner(
                        key: const Key('search_inline_error_card'),
                        icon: Icons.error_outline_rounded,
                        message: searchError!,
                        retryLabel: l10n.t('retry'),
                        retryKey: const Key('search_error_retry_button'),
                        onRetry: onRetrySearch,
                      ),
                    ),
                  Expanded(
                    child: isSearching && rowEntries.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const CircularProgressIndicator(),
                                  const SizedBox(height: 12),
                                  Text(l10n.t('searchingPlaces')),
                                ],
                              ),
                            ),
                          )
                        : rowEntries.isEmpty
                            ? Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Text(
                                    query.trim().isEmpty
                                        ? l10n.t('typeToSearchHint')
                                        : l10n.t('noSearchResults'),
                                    textAlign: TextAlign.center,
                                    style: textTheme.bodyMedium?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              )
                            : ListView.builder(
                                key: const Key('search_results_list'),
                                itemCount: rowEntries.length,
                                itemBuilder: (context, index) =>
                                    rowEntries[index],
                              ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Floating Glass Bottom Summary Sheet
// -----------------------------------------------------------------------------

class _InlineRetryBanner extends StatelessWidget {
  final IconData icon;
  final String message;
  final String retryLabel;
  final Key? retryKey;
  final VoidCallback onRetry;
  final VoidCallback? onDismiss;
  final Key? dismissKey;
  final String? dismissTooltip;
  final bool compact;
  final bool isWarning;

  const _InlineRetryBanner({
    super.key,
    required this.icon,
    required this.message,
    required this.retryLabel,
    required this.onRetry,
    this.retryKey,
    this.onDismiss,
    this.dismissKey,
    this.dismissTooltip,
    this.compact = false,
    this.isWarning = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colorScheme = Theme.of(context).colorScheme;
    final accent =
        isWarning ? AppTheme.reservedColor : AppTheme.occupiedColor;
    final fill = isDark
        ? AppTheme.darkSurface.withAlpha(236)
        : AppTheme.lightSurface.withAlpha(242);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Container(
          padding: EdgeInsetsDirectional.fromSTEB(
            compact ? 10 : 12,
            compact ? 2 : 6,
            compact && onDismiss != null ? 4 : (compact ? 8 : 12),
            compact ? 2 : 6,
          ),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(compact ? 12 : 14),
            border: Border.all(color: accent.withAlpha(130)),
          ),
          child: Row(
            children: [
              Icon(icon, size: compact ? 15 : 17, color: accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  maxLines: compact ? 1 : 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        fontSize: compact ? 11.5 : null,
                        color: colorScheme.onSurface,
                      ),
                ),
              ),
              TextButton(
                key: retryKey,
                onPressed: onRetry,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  minimumSize: const Size(0, 30),
                  padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 10),
                ),
                child: Text(retryLabel),
              ),
              if (onDismiss != null)
                IconButton(
                  key: dismissKey,
                  tooltip: dismissTooltip,
                  onPressed: onDismiss,
                  iconSize: 16,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 28,
                    minHeight: 28,
                  ),
                  visualDensity: VisualDensity.compact,
                  color: colorScheme.onSurfaceVariant,
                  icon: const Icon(Icons.close_rounded),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CompactLotCard extends StatelessWidget {
  final ParkingLotModel lot;
  final String distanceEtaLabel;
  final bool isRouting;
  final bool routeVisible;
  final bool isCachedData;
  final DateTime? cachedUpdatedAt;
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
    this.isCachedData = false,
    this.cachedUpdatedAt,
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
        : CurrencyFormatter.formatHourly(lot.pricePerHour);
    final normalizedCode = lot.id.startsWith('lot_')
        ? lot.id.toUpperCase().replaceAll('_', '-')
        : null;

    return _GlassSurface(
      borderRadius: 18,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top drag-pill handle
          Center(
            child: Container(
              width: 34,
              height: 3.5,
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
                    Row(
                      children: [
                        if (normalizedCode != null) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: colorScheme.secondaryContainer,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: colorScheme.outlineVariant,
                              ),
                            ),
                            child: Text(
                              normalizedCode,
                              style: AppTheme.monoStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: colorScheme.onSurface,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Expanded(
                          child: Text(
                            lot.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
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
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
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
                  if (isCachedData) ...[
                    const SizedBox(height: 4),
                    Container(
                      key: const Key('cached_stale_badge'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.reservedColor.withAlpha(32),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${l10n.t('cachedUpdatedPrefix')} ${l10n.formatRelativeTime(cachedUpdatedAt)}',
                        style: textTheme.labelSmall?.copyWith(
                          color: AppTheme.reservedColor,
                          fontWeight: FontWeight.w700,
                          fontFeatures: AppTheme.tabularFigures,
                        ),
                      ),
                    ),
                  ],
                ],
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
                      side: const BorderSide(color: AppTheme.occupiedBorder),
                    ),
                    onPressed: onCloseRoute,
                    icon: const Icon(Icons.close_rounded, size: 17),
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
                  child: OutlinedButton.icon(
                    key: const Key('directions_action_button'),
                    onPressed: isRouting ? null : onDirections,
                    icon: const Icon(Icons.directions_rounded, size: 18),
                    label: Text(l10n.t('directions')),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: FilledButton(
                  key: const Key('view_slots_action_button'),
                  onPressed: onViewSlots,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          l10n.t('selectBay'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 6),
                      const Icon(Icons.arrow_forward_rounded, size: 17),
                    ],
                  ),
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
