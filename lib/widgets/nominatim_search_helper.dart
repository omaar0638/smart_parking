import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/currency_formatter.dart';
import '../models/parking_lot_model.dart';
import 'parking_seed_data.dart';

/// Active filter inside the expandable Google Maps-style search overlay.
enum SearchOverlayFilter {
  all,
  parqLots,
  availableNow,
  nearbyParking,
}

/// Represents a geocoded Ankara/nearby location returned by OpenStreetMap Nominatim.
class NominatimPlace {
  /// Unique Nominatim place identifier.
  final String placeId;

  /// Short primary title extracted from the display name.
  final String title;

  /// Full formatted address returned by Nominatim.
  final String displayName;

  /// Optional street or suburb extracted from Nominatim `address` details.
  final String? areaName;

  /// Optional concise district/city subtitle formatted for result rows.
  final String? districtSubtitle;

  /// Optional OSM place category/type (`parking`, `amenity`, `road`, etc.).
  final String? category;

  /// Geographic latitude coordinate.
  final double lat;

  /// Geographic longitude coordinate.
  final double lng;

  /// Distance in kilometers from Ankara city center (`39.9334, 32.8597`).
  final double distanceFromAnkaraKm;

  /// Creates a [NominatimPlace].
  const NominatimPlace({
    required this.placeId,
    required this.title,
    required this.displayName,
    required this.lat,
    required this.lng,
    required this.distanceFromAnkaraKm,
    this.areaName,
    this.districtSubtitle,
    this.category,
  });

  /// Parses a [NominatimPlace] from a Nominatim JSON object, or returns `null` if invalid.
  static NominatimPlace? tryFromJson(
    Map<String, dynamic> json, {
    double? referenceLat,
    double? referenceLng,
  }) {
    final lat = double.tryParse(json['lat']?.toString() ?? '');
    final lng = double.tryParse(json['lon']?.toString() ?? '');
    if (lat == null || lng == null) {
      return null;
    }

    final rawDisplay = json['display_name']?.toString().trim() ?? '';
    if (rawDisplay.isEmpty) {
      return null;
    }

    final explicitName = json['name']?.toString().trim() ?? '';
    final segments = rawDisplay
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    final firstSegment = segments.isNotEmpty ? segments.first : rawDisplay;
    final resolvedTitle =
        explicitName.isNotEmpty ? explicitName : firstSegment;

    String? extractedArea;
    String? extractedDistrict;
    String? extractedCity;
    final rawAddress = json['address'];
    if (rawAddress is Map<String, dynamic>) {
      extractedArea = _firstNonEmpty(<String?>[
        rawAddress['road']?.toString(),
        rawAddress['suburb']?.toString(),
        rawAddress['neighbourhood']?.toString(),
        rawAddress['quarter']?.toString(),
        rawAddress['town']?.toString(),
        rawAddress['city_district']?.toString(),
      ]);
      extractedDistrict = _firstNonEmpty(<String?>[
        rawAddress['city_district']?.toString(),
        rawAddress['suburb']?.toString(),
        rawAddress['town']?.toString(),
        rawAddress['neighbourhood']?.toString(),
      ]);
      extractedCity = _firstNonEmpty(<String?>[
        rawAddress['city']?.toString(),
        rawAddress['province']?.toString(),
        rawAddress['state']?.toString(),
      ]);
    }
    extractedArea ??= segments.length > 1 ? segments[1] : resolvedTitle;

    final subtitleParts = <String>[
      if (extractedDistrict != null &&
          extractedDistrict.toLowerCase() != resolvedTitle.toLowerCase())
        extractedDistrict,
      if (extractedCity != null &&
          extractedCity.toLowerCase() != resolvedTitle.toLowerCase() &&
          extractedCity.toLowerCase() != extractedDistrict?.toLowerCase())
        extractedCity,
    ];
    final resolvedSubtitle = subtitleParts.isNotEmpty
        ? subtitleParts.join(', ')
        : (segments.length > 1 ? segments.skip(1).take(2).join(', ') : null);

    final category = _firstNonEmpty(<String?>[
      json['type']?.toString(),
      json['category']?.toString(),
      json['class']?.toString(),
    ]);

    final placeId = json['place_id']?.toString() ??
        '${lat.toStringAsFixed(4)}_${lng.toStringAsFixed(4)}';

    final distanceFromCenter = ParkingSeedData.distanceInKm(
      fromLat: referenceLat ?? NominatimSearchHelper.ankaraCenterLat,
      fromLng: referenceLng ?? NominatimSearchHelper.ankaraCenterLng,
      toLat: lat,
      toLng: lng,
    );

    return NominatimPlace(
      placeId: placeId,
      title: resolvedTitle,
      displayName: rawDisplay,
      areaName: extractedArea,
      districtSubtitle: resolvedSubtitle,
      category: category,
      lat: lat,
      lng: lng,
      distanceFromAnkaraKm: distanceFromCenter,
    );
  }
}

/// Outcome of an Ankara-bounded Nominatim location search query.
class NominatimSearchResult {
  /// Matching places in Ankara sorted by distance from Ankara center.
  final List<NominatimPlace> places;

  /// User-facing warning message when the live network request failed.
  final String? errorMessage;

  /// Whether [places] came from offline Ankara fallback coordinates.
  final bool usedOfflineFallback;

  /// Whether Nominatim returned HTTP 429 rate-limiting.
  final bool isRateLimited;

  /// Whether the failure indicates lost network connectivity rather than HTTP/timeout error.
  final bool isNetworkOffline;

  /// Creates a [NominatimSearchResult].
  const NominatimSearchResult({
    required this.places,
    this.errorMessage,
    this.usedOfflineFallback = false,
    this.isRateLimited = false,
    this.isNetworkOffline = false,
  });
}

/// Outcome of an Overpass API nearby parking search around a selected place.
class OverpassParkingResult {
  /// Real OSM parking lots sorted by distance from the selected coordinates.
  final List<ParkingLotModel> parkingLots;

  /// Calculated distance in kilometers from the selected place for each lot ID.
  final Map<String, double> distanceByLotId;

  /// Whether fallback parking zones were used due to Overpass timeout/error or zero OSM nodes.
  final bool usedFallback;

  /// Optional informational notice when fallback data is shown.
  final String? noticeMessage;

  /// Whether the failure indicates lost network connectivity.
  final bool isNetworkOffline;

  /// Whether fallback results were served immediately due to an active
  /// Overpass error cooldown/backoff window (suppresses noisy banner flashes).
  final bool isCooldownActive;

  /// Creates an [OverpassParkingResult].
  const OverpassParkingResult({
    required this.parkingLots,
    required this.distanceByLotId,
    this.usedFallback = false,
    this.noticeMessage,
    this.isNetworkOffline = false,
    this.isCooldownActive = false,
  });
}

/// Driving route geometry, distance, ETA, and turn-by-turn steps parsed from OSRM.
class DrivingRouteResult {
  /// Ordered polyline coordinates from origin to destination.
  final List<LatLng> polylinePoints;

  /// Total driving distance in kilometers.
  final double distanceKm;

  /// Estimated driving duration in minutes.
  final int durationMinutes;

  /// Concise step-by-step road instructions.
  final List<String> stepInstructions;

  /// Whether this route is a straight-line fallback estimate when OSRM was unreachable.
  final bool isFallbackEstimate;

  /// Creates a [DrivingRouteResult].
  const DrivingRouteResult({
    required this.polylinePoints,
    required this.distanceKm,
    required this.durationMinutes,
    required this.stepInstructions,
    this.isFallbackEstimate = false,
  });
}

/// Provides global OpenStreetMap Nominatim place search (with soft proximity
/// bias) and real nearby parking discovery via OpenStreetMap Overpass & OSRM.
class NominatimSearchHelper {
  /// Default fallback Ankara latitude (`39.9412`).
  static const double ankaraCenterLat = 39.9412;

  /// Default fallback Ankara longitude (`32.8543`).
  static const double ankaraCenterLng = 32.8543;

  /// Default soft viewbox around Ankara (`left,top,right,bottom`).
  static const String ankaraViewbox = '32.5043,40.2412,33.2043,39.6412';

  /// Descriptive User-Agent string identifying **Parq** per OSM usage policy.
  static const String userAgent =
      'ParqSmartParking/1.0 (https://github.com/omaar0638/smart_parking)';

  /// Sequential public HTTPS Overpass API mirrors tried ONLY when the primary
  /// fails, times out, or returns HTTP 429/5xx (never queried in parallel).
  static const List<String> overpassHosts = <String>[
    'overpass-api.de',
    'overpass.kumi.systems',
    'lz4.overpass-api.de',
  ];

  static const Duration _cacheTtl = Duration(minutes: 10);
  static const int _maxNominatimCacheEntries = 40;
  static const Duration _minLiveRequestSpacing = Duration(milliseconds: 500);
  static final Map<String, _CachedNominatimResponse> _searchCache =
      <String, _CachedNominatimResponse>{};
  static DateTime? _lastLiveRequestAt;

  static const Duration _overpassCacheTtl = Duration(minutes: 10);
  static const int _maxOverpassCacheEntries = 30;
  static const Duration _overpassCooldown = Duration(seconds: 45);
  static final Map<String, _CachedOverpassResponse> _overpassCache =
      <String, _CachedOverpassResponse>{};
  static DateTime? _overpassBackoffUntil;

  /// Clears in-memory Nominatim/Overpass caches, spacing clock, and cooldown for tests.
  static void resetCacheForTesting() {
    _searchCache.clear();
    _overpassCache.clear();
    _lastLiveRequestAt = null;
    _overpassBackoffUntil = null;
  }

  final http.Client? _injectedClient;

  /// Creates a [NominatimSearchHelper] with an optional [http.Client] for testing.
  const NominatimSearchHelper({http.Client? client})
      : _injectedClient = client;

  /// Searches OpenStreetMap Nominatim globally in Turkish/Arabic/English (`bounded=0`)
  /// with soft proximity bias around `([biasLat], [biasLng])` or Ankara fallback.
  Future<NominatimSearchResult> searchPlaces(
    String query, {
    double? biasLat,
    double? biasLng,
    String languageCode = 'en',
    bool Function()? isCancelled,
    bool bypassRateLimit = false,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return const NominatimSearchResult(places: <NominatimPlace>[]);
    }

    final refLat = biasLat ?? ankaraCenterLat;
    final refLng = biasLng ?? ankaraCenterLng;
    final cacheKey = '${languageCode}_${normalizeTurkishText(trimmed)}';
    final cached = _searchCache[cacheKey];
    if (cached != null &&
        DateTime.now().difference(cached.cachedAt) <= _cacheTtl) {
      return cached.result;
    }

    if (_injectedClient == null && !bypassRateLimit && _lastLiveRequestAt != null) {
      final elapsed = DateTime.now().difference(_lastLiveRequestAt!);
      if (elapsed < _minLiveRequestSpacing) {
        await Future<void>.delayed(_minLiveRequestSpacing - elapsed);
      }
      if (isCancelled?.call() == true) {
        return const NominatimSearchResult(places: <NominatimPlace>[]);
      }
    }

    final viewbox =
        '${(refLng - 0.35).toStringAsFixed(4)},${(refLat + 0.30).toStringAsFixed(4)},'
        '${(refLng + 0.35).toStringAsFixed(4)},${(refLat - 0.30).toStringAsFixed(4)}';

    final uri = Uri.https(
      'nominatim.openstreetmap.org',
      '/search',
      <String, String>{
        'format': 'json',
        'q': trimmed,
        'viewbox': viewbox,
        'bounded': '0',
        'addressdetails': '1',
        'limit': '6',
        'accept-language': languageCode == 'ar'
            ? 'ar,en'
            : (languageCode == 'tr' ? 'tr,en' : 'en'),
      },
    );

    final headers = <String, String>{
      'Accept': 'application/json',
      'User-Agent': userAgent,
    };

    final client = _injectedClient ?? http.Client();
    final shouldCloseClient = _injectedClient == null;

    try {
      _lastLiveRequestAt = DateTime.now();
      final response = await client
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 6));

      if (isCancelled?.call() == true) {
        return const NominatimSearchResult(places: <NominatimPlace>[]);
      }

      if (response.statusCode == 429) {
        final fallback = _offlineAnkaraMatches(trimmed);
        return NominatimSearchResult(
          places: fallback,
          usedOfflineFallback: fallback.isNotEmpty,
          isRateLimited: true,
          errorMessage: 'Search temporarily rate-limited (HTTP 429).',
        );
      }

      if (response.statusCode != 200) {
        final fallback = _offlineAnkaraMatches(trimmed);
        return NominatimSearchResult(
          places: fallback,
          usedOfflineFallback: fallback.isNotEmpty,
          errorMessage: fallback.isNotEmpty
              ? 'Live address search returned HTTP ${response.statusCode}. Showing local matches.'
              : 'Address search service returned HTTP ${response.statusCode}. Please try again.',
        );
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! List<dynamic>) {
        return const NominatimSearchResult(places: <NominatimPlace>[]);
      }

      final places = <NominatimPlace>[];
      for (final item in decoded) {
        if (item is Map<String, dynamic>) {
          final parsed = NominatimPlace.tryFromJson(
            item,
            referenceLat: refLat,
            referenceLng: refLng,
          );
          if (parsed != null) {
            places.add(parsed);
          }
        }
      }

      // Rank nearby metro matches (<80 km) by proximity first, then global hits in Nominatim order.
      final localHits =
          places.where((p) => p.distanceFromAnkaraKm <= 80.0).toList()
            ..sort(
              (a, b) =>
                  a.distanceFromAnkaraKm.compareTo(b.distanceFromAnkaraKm),
            );
      final globalHits =
          places.where((p) => p.distanceFromAnkaraKm > 80.0).toList();

      final result = NominatimSearchResult(
        places: <NominatimPlace>[...localHits, ...globalHits],
      );
      if (_searchCache.length >= _maxNominatimCacheEntries) {
        _searchCache.remove(_searchCache.keys.first);
      }
      _searchCache[cacheKey] = _CachedNominatimResponse(
        result: result,
        cachedAt: DateTime.now(),
      );
      return result;
    } on TimeoutException {
      final fallback = _offlineAnkaraMatches(trimmed);
      return NominatimSearchResult(
        places: fallback,
        usedOfflineFallback: fallback.isNotEmpty,
        isNetworkOffline: false,
        errorMessage: fallback.isNotEmpty
            ? 'Live address search timed out. Showing local matches.'
            : 'Address search timed out. Please try again.',
      );
    } on FormatException {
      final fallback = _offlineAnkaraMatches(trimmed);
      return NominatimSearchResult(
        places: fallback,
        usedOfflineFallback: fallback.isNotEmpty,
        isNetworkOffline: false,
        errorMessage: 'Unexpected address search response. Please try again.',
      );
    } catch (_) {
      final fallback = _offlineAnkaraMatches(trimmed);
      return NominatimSearchResult(
        places: fallback,
        usedOfflineFallback: fallback.isNotEmpty,
        isNetworkOffline: true,
        errorMessage: fallback.isNotEmpty
            ? 'Network unavailable for live geocoding. Showing built-in locations.'
            : 'Unable to reach OpenStreetMap search. Check your internet connection and try again.',
      );
    } finally {
      if (shouldCloseClient) {
        client.close();
      }
    }
  }

  /// Combines and ranks local live Parq/Firebase lots FIRST above external
  /// Nominatim results while honoring [filter] and proximity to origin.
  static List<CombinedSearchItem> buildCombinedResults({
    required String query,
    required SearchOverlayFilter filter,
    required List<ParkingLotModel> localLots,
    required List<NominatimPlace> externalPlaces,
    required double originLat,
    required double originLng,
    double nearbyRadiusKm = 10.0,
  }) {
    final normalizedQuery = query.trim().toLowerCase();

    final matchingLots = <CombinedSearchItem>[];
    for (final lot in localLots) {
      if (filter == SearchOverlayFilter.availableNow && lot.availableSlots <= 0) {
        continue;
      }
      final distKm = ParkingSeedData.distanceInKm(
        fromLat: originLat,
        fromLng: originLng,
        toLat: lot.lat,
        toLng: lot.lng,
      );
      if (filter == SearchOverlayFilter.nearbyParking &&
          distKm > nearbyRadiusKm) {
        continue;
      }
      if (normalizedQuery.isNotEmpty) {
        final haystacks = <String>[
          lot.name.toLowerCase(),
          lot.address.toLowerCase(),
          lot.id.toLowerCase(),
          lot.id.replaceAll('_', '-').toLowerCase(),
        ];
        final matched = haystacks.any((h) => h.contains(normalizedQuery));
        if (!matched) {
          continue;
        }
      }
      matchingLots.add(
        CombinedSearchItem.localLot(lot: lot, distanceKm: distKm),
      );
    }
    matchingLots.sort((a, b) => a.distanceKm.compareTo(b.distanceKm));

    if (filter == SearchOverlayFilter.parqLots ||
        filter == SearchOverlayFilter.availableNow) {
      return matchingLots;
    }

    final matchingPlaces = <CombinedSearchItem>[];
    for (final place in externalPlaces) {
      final distKm = ParkingSeedData.distanceInKm(
        fromLat: originLat,
        fromLng: originLng,
        toLat: place.lat,
        toLng: place.lng,
      );
      if (filter == SearchOverlayFilter.nearbyParking) {
        final isParkingCategory =
            place.category?.toLowerCase().contains('park') == true ||
                place.title.toLowerCase().contains('park') ||
                place.title.toLowerCase().contains('otopark');
        if (!isParkingCategory && distKm > nearbyRadiusKm) {
          continue;
        }
      }
      matchingPlaces.add(
        CombinedSearchItem.externalPlace(place: place, distanceKm: distKm),
      );
    }

    return <CombinedSearchItem>[...matchingLots, ...matchingPlaces];
  }

  /// Queries the OpenStreetMap Overpass API for real `amenity=parking` nodes and ways
  /// within [radiusMeters] around `([lat], [lng])`, returning real [ParkingLotModel] entries
  /// sorted by distance from the selected location.
  Future<List<ParkingLotModel>> fetchRealNearbyParking(
    double lat,
    double lng, {
    int radiusMeters = 1500,
    String? areaHint,
  }) async {
    final detailed = await fetchRealNearbyParkingDetailed(
      lat,
      lng,
      radiusMeters: radiusMeters,
      areaHint: areaHint,
    );
    return detailed.parkingLots;
  }

  static const Duration _overpassMirrorTimeout = Duration(seconds: 5);
  static const Duration _overpassTotalBudget = Duration(seconds: 10);

  /// Queries Overpass API for real `amenity=parking` features near `([lat], [lng])`
  /// using a bounded spatial grid cache, sequential mirror fallback on `429`/5xx/timeout,
  /// strict per-mirror (5s) + total wall-clock (10s) timeouts, and a 45-second cooldown
  /// backoff to avoid spamming public endpoints.
  Future<OverpassParkingResult> fetchRealNearbyParkingDetailed(
    double lat,
    double lng, {
    int radiusMeters = 1500,
    String? areaHint,
    bool bypassCooldown = false,
    bool Function()? isCancelled,
  }) async {
    final now = DateTime.now();
    final cellKey =
        '${(lat * 100).round()}_${(lng * 100).round()}_$radiusMeters';

    if (!bypassCooldown) {
      final cached = _overpassCache[cellKey];
      if (cached != null && now.difference(cached.cachedAt) <= _overpassCacheTtl) {
        return cached.result;
      }

      if (_overpassBackoffUntil != null && now.isBefore(_overpassBackoffUntil!)) {
        return _buildFallbackNearbyParking(
          lat: lat,
          lng: lng,
          areaHint: areaHint,
          isCooldownActive: true,
          reason:
              'Overpass parking lookup paused briefly after recent error. Showing saved lots.',
        );
      }
    }

    final overpassQuery =
        '[out:json][timeout:8];(node["amenity"="parking"](around:$radiusMeters,$lat,$lng);'
        'way["amenity"="parking"](around:$radiusMeters,$lat,$lng););out center 12;';

    final headers = <String, String>{
      'Accept': 'application/json',
      'User-Agent': userAgent,
    };

    final client = _injectedClient ?? http.Client();
    final shouldCloseClient = _injectedClient == null;

    final budgetWatch = Stopwatch()..start();
    int? lastHttpStatus;
    bool hadTimeout = false;

    try {
      for (final host in overpassHosts) {
        if (isCancelled?.call() == true) {
          return _buildFallbackNearbyParking(
            lat: lat,
            lng: lng,
            areaHint: areaHint,
            isCooldownActive: true,
            reason: 'Overpass lookup superseded.',
          );
        }

        final remaining = _overpassTotalBudget - budgetWatch.elapsed;
        if (remaining <= Duration.zero) {
          hadTimeout = true;
          break;
        }
        final attemptTimeout = remaining < _overpassMirrorTimeout
            ? remaining
            : _overpassMirrorTimeout;

        final uri = Uri.https(
          host,
          '/api/interpreter',
          <String, String>{'data': overpassQuery},
        );

        http.Response response;
        try {
          response = await client
              .get(uri, headers: headers)
              .timeout(attemptTimeout);
        } on TimeoutException {
          hadTimeout = true;
          continue;
        } catch (_) {
          // Socket/offline error: stop trying mirrors immediately.
          return _buildFallbackNearbyParking(
            lat: lat,
            lng: lng,
            areaHint: areaHint,
            isNetworkOffline: true,
            reason:
                'Overpass parking lookup is offline. Showing fallback nearby parking lots.',
          );
        }

        if (isCancelled?.call() == true) {
          return _buildFallbackNearbyParking(
            lat: lat,
            lng: lng,
            areaHint: areaHint,
            isCooldownActive: true,
            reason: 'Overpass lookup superseded.',
          );
        }

        if (response.statusCode == 429 || response.statusCode >= 500) {
          lastHttpStatus = response.statusCode;
          continue;
        }

        if (response.statusCode != 200) {
          return _buildFallbackNearbyParking(
            lat: lat,
            lng: lng,
            areaHint: areaHint,
            reason:
                'Overpass parking service returned HTTP ${response.statusCode}. Showing fallback nearby parking lots.',
          );
        }

        _overpassBackoffUntil = null;
        final decoded = jsonDecode(response.body);
        final rawElements = (decoded is Map<String, dynamic>)
            ? decoded['elements']
            : null;

        if (rawElements is! List<dynamic> || rawElements.isEmpty) {
          final emptyResult = _buildFallbackNearbyParking(
            lat: lat,
            lng: lng,
            areaHint: areaHint,
            reason:
                'No mapped OSM parking nodes found within ${(radiusMeters / 1000).toStringAsFixed(1)} km. Showing fallback nearby parking lots.',
          );
          _storeOverpassCache(cellKey, emptyResult);
          return emptyResult;
        }

        final lotsWithDistance = <({ParkingLotModel lot, double distanceKm})>[];
        final seenCoords = <String>{};
        final usedNameCounts = <String, int>{};

        for (var i = 0; i < rawElements.length; i++) {
          final element = rawElements[i];
          if (element is! Map<String, dynamic>) continue;

          final coords = _extractOverpassCoordinates(element);
          if (coords == null) continue;

          final coordKey =
              '${coords.lat.toStringAsFixed(4)}_${coords.lng.toStringAsFixed(4)}';
          if (!seenCoords.add(coordKey)) {
            continue;
          }

          final tags = (element['tags'] is Map<String, dynamic>)
              ? element['tags'] as Map<String, dynamic>
              : const <String, dynamic>{};

          final osmId = element['id']?.toString() ?? '${i + 1}';
          final osmType = element['type']?.toString() ?? 'node';

          final baseName = _resolveRealParkingBaseName(
            tags: tags,
            areaHint: areaHint,
            fallbackNumber: lotsWithDistance.length + 1,
          );
          final count = (usedNameCounts[baseName] ?? 0) + 1;
          usedNameCounts[baseName] = count;
          final resolvedName = count > 1 ? '$baseName ($count)' : baseName;

          final distanceKm = ParkingSeedData.distanceInKm(
            fromLat: lat,
            fromLng: lng,
            toLat: coords.lat,
            toLng: coords.lng,
          );

          final resolvedAddress = _resolveParkingAddress(
            tags: tags,
            areaHint: areaHint,
            distanceKm: distanceKm,
          );

          final capacity = int.tryParse(tags['capacity']?.toString() ?? '');
          final totalSlots = (capacity != null && capacity > 0) ? capacity : 10;
          final availableSlots = (capacity != null && capacity > 0)
              ? ((capacity * 0.6).round().clamp(1, capacity))
              : 6;

          final parkingKind = tags['parking']?.toString().toLowerCase() ?? '';
          final isFree = tags['fee']?.toString().toLowerCase() == 'no';
          final pricePerHour = isFree
              ? 0.0
              : (parkingKind == 'multi-storey' || parkingKind == 'underground'
                  ? CurrencyFormatter.standardHourlyRate
                  : CurrencyFormatter.economyHourlyRate);

          final lot = ParkingLotModel(
            id: 'osm_${osmType}_$osmId',
            name: resolvedName,
            address: resolvedAddress,
            lat: coords.lat,
            lng: coords.lng,
            pricePerHour: pricePerHour,
            totalSlots: totalSlots,
            availableSlots: availableSlots,
            isActive: true,
          );

          lotsWithDistance.add((lot: lot, distanceKm: distanceKm));
        }

        if (lotsWithDistance.isEmpty) {
          final emptyCoordsResult = _buildFallbackNearbyParking(
            lat: lat,
            lng: lng,
            areaHint: areaHint,
            reason:
                'No mapped OSM parking coordinates available nearby. Showing fallback parking lots.',
          );
          _storeOverpassCache(cellKey, emptyCoordsResult);
          return emptyCoordsResult;
        }

        lotsWithDistance.sort((a, b) => a.distanceKm.compareTo(b.distanceKm));

        final successResult = OverpassParkingResult(
          parkingLots: lotsWithDistance.map((entry) => entry.lot).toList(),
          distanceByLotId: <String, double>{
            for (final entry in lotsWithDistance) entry.lot.id: entry.distanceKm,
          },
        );
        _storeOverpassCache(cellKey, successResult);
        return successResult;
      }

      // All mirrors returned 429/5xx or timed out: activate cooldown backoff.
      _overpassBackoffUntil = DateTime.now().add(_overpassCooldown);
      final reason = lastHttpStatus != null
          ? 'Overpass parking service returned HTTP $lastHttpStatus across mirrors. Showing fallback nearby parking lots.'
          : (hadTimeout
              ? 'Overpass parking lookup timed out across mirrors. Showing fallback nearby parking lots.'
              : 'Overpass parking lookup unavailable. Showing fallback nearby parking lots.');
      return _buildFallbackNearbyParking(
        lat: lat,
        lng: lng,
        areaHint: areaHint,
        reason: reason,
      );
    } finally {
      if (shouldCloseClient) {
        client.close();
      }
    }
  }

  static void _storeOverpassCache(String key, OverpassParkingResult result) {
    if (_overpassCache.length >= _maxOverpassCacheEntries) {
      _overpassCache.remove(_overpassCache.keys.first);
    }
    _overpassCache[key] = _CachedOverpassResponse(
      result: result,
      cachedAt: DateTime.now(),
    );
  }

  static ({double lat, double lng})? _extractOverpassCoordinates(
    Map<String, dynamic> element,
  ) {
    final directLat = double.tryParse(element['lat']?.toString() ?? '');
    final directLng = double.tryParse(element['lon']?.toString() ?? '');
    if (directLat != null && directLng != null) {
      return (lat: directLat, lng: directLng);
    }

    final center = element['center'];
    if (center is Map<String, dynamic>) {
      final centerLat = double.tryParse(center['lat']?.toString() ?? '');
      final centerLng = double.tryParse(center['lon']?.toString() ?? '');
      if (centerLat != null && centerLng != null) {
        return (lat: centerLat, lng: centerLng);
      }
    }
    return null;
  }

  static String _resolveRealParkingBaseName({
    required Map<String, dynamic> tags,
    required String? areaHint,
    required int fallbackNumber,
  }) {
    final explicitName = _firstNonEmpty(<String?>[
      tags['name']?.toString(),
      tags['name:tr']?.toString(),
      tags['name:en']?.toString(),
      tags['official_name']?.toString(),
    ]);
    if (explicitName != null) {
      return explicitName;
    }

    final operatorName = tags['operator']?.toString().trim();
    final streetOrArea = _firstNonEmpty(<String?>[
      tags['addr:street']?.toString(),
      tags['addr:suburb']?.toString(),
      tags['addr:neighbourhood']?.toString(),
      tags['addr:quarter']?.toString(),
      tags['addr:district']?.toString(),
      areaHint,
    ]);

    if (operatorName != null && operatorName.isNotEmpty) {
      if (streetOrArea != null) {
        return '$operatorName Otopark - $streetOrArea';
      }
      return '$operatorName Otopark';
    }

    if (streetOrArea != null) {
      return 'Otopark - $streetOrArea';
    }

    return 'Otopark #$fallbackNumber';
  }

  static String _resolveParkingAddress({
    required Map<String, dynamic> tags,
    required String? areaHint,
    required double distanceKm,
  }) {
    final parts = <String>[];

    final street = tags['addr:street']?.toString().trim();
    final houseNumber = tags['addr:housenumber']?.toString().trim();
    if (street != null && street.isNotEmpty) {
      parts.add(
        (houseNumber != null && houseNumber.isNotEmpty)
            ? '$street No: $houseNumber'
            : street,
      );
    }

    final suburb = _firstNonEmpty(<String?>[
      tags['addr:suburb']?.toString(),
      tags['addr:neighbourhood']?.toString(),
      tags['addr:quarter']?.toString(),
      tags['addr:district']?.toString(),
    ]);
    if (suburb != null && !parts.contains(suburb)) {
      parts.add(suburb);
    }

    final parkingType = tags['parking']?.toString().trim();
    if (parkingType != null && parkingType.isNotEmpty) {
      final formattedKind =
          '${parkingType[0].toUpperCase()}${parkingType.substring(1).replaceAll('_', ' ')} parking';
      parts.add(formattedKind);
    }

    if (parts.isEmpty) {
      final areaLabel =
          (areaHint != null && areaHint.trim().isNotEmpty)
              ? areaHint.trim()
              : 'Selected Location';
      return '${(distanceKm * 1000).round()} m from $areaLabel, Ankara';
    }

    if (!parts.any((p) => p.toLowerCase().contains('ankara'))) {
      parts.add('Ankara');
    }
    return parts.join(', ');
  }

  static OverpassParkingResult _buildFallbackNearbyParking({
    required double lat,
    required double lng,
    required String? areaHint,
    required String reason,
    bool isNetworkOffline = false,
    bool isCooldownActive = false,
  }) {
    final hasArea = areaHint != null && areaHint.trim().isNotEmpty;
    final area = hasArea ? areaHint.trim() : 'Nearby';

    final candidates = <ParkingLotModel>[
      ParkingLotModel(
        id: 'fallback_otopark_1',
        name: hasArea ? 'Otopark - $area Merkez' : 'Otopark - Nearby Center',
        address: hasArea ? '$area Meydanı, Ankara' : 'Near your location, Ankara',
        lat: lat + 0.0016,
        lng: lng + 0.0014,
        pricePerHour: CurrencyFormatter.standardHourlyRate,
        totalSlots: 10,
        availableSlots: 6,
        isActive: true,
      ),
      ParkingLotModel(
        id: 'fallback_otopark_2',
        name: hasArea ? 'Otopark - $area Cadde' : 'Otopark - Nearby Street',
        address: hasArea ? '$area Ana Cadde, Ankara' : 'Near your location, Ankara',
        lat: lat - 0.0019,
        lng: lng + 0.0021,
        pricePerHour: CurrencyFormatter.accessibleHourlyRate,
        totalSlots: 10,
        availableSlots: 5,
        isActive: true,
      ),
    ];

    final distances = <String, double>{
      for (final lot in candidates)
        lot.id: ParkingSeedData.distanceInKm(
          fromLat: lat,
          fromLng: lng,
          toLat: lot.lat,
          toLng: lot.lng,
        ),
    };

    return OverpassParkingResult(
      parkingLots: candidates,
      distanceByLotId: distances,
      usedFallback: true,
      noticeMessage: reason,
      isNetworkOffline: isNetworkOffline,
      isCooldownActive: isCooldownActive,
    );
  }

  /// Queries the free OSRM public routing service for a driving route between
  /// `([originLat], [originLng])` and `([destLat], [destLng])`, falling back
  /// cleanly to a straight-line urban estimate if OSRM is unreachable.
  Future<DrivingRouteResult> fetchDrivingRoute({
    required double originLat,
    required double originLng,
    required double destLat,
    required double destLng,
  }) async {
    final uri = Uri.https(
      'router.project-osrm.org',
      '/route/v1/driving/$originLng,$originLat;$destLng,$destLat',
      <String, String>{
        'overview': 'full',
        'geometries': 'geojson',
        'steps': 'true',
      },
    );

    final headers = <String, String>{
      'Accept': 'application/json',
      'User-Agent': userAgent,
    };

    final client = _injectedClient ?? http.Client();
    final shouldCloseClient = _injectedClient == null;

    try {
      final response = await client
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 6));

      if (response.statusCode != 200) {
        return _buildFallbackDrivingRoute(
          originLat: originLat,
          originLng: originLng,
          destLat: destLat,
          destLng: destLng,
        );
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic> || decoded['code'] != 'Ok') {
        return _buildFallbackDrivingRoute(
          originLat: originLat,
          originLng: originLng,
          destLat: destLat,
          destLng: destLng,
        );
      }

      final routes = decoded['routes'];
      if (routes is! List<dynamic> || routes.isEmpty) {
        return _buildFallbackDrivingRoute(
          originLat: originLat,
          originLng: originLng,
          destLat: destLat,
          destLng: destLng,
        );
      }

      final primaryRoute = routes.first;
      if (primaryRoute is! Map<String, dynamic>) {
        return _buildFallbackDrivingRoute(
          originLat: originLat,
          originLng: originLng,
          destLat: destLat,
          destLng: destLng,
        );
      }

      final distanceMeters =
          (primaryRoute['distance'] as num?)?.toDouble() ?? 0.0;
      final durationSeconds =
          (primaryRoute['duration'] as num?)?.toDouble() ?? 0.0;
      final distanceKm =
          double.parse((distanceMeters / 1000.0).toStringAsFixed(2));
      final durationMinutes =
          durationSeconds <= 0 ? 1 : (durationSeconds / 60.0).ceil();

      final points = <LatLng>[];
      final geometry = primaryRoute['geometry'];
      if (geometry is Map<String, dynamic>) {
        final coordinates = geometry['coordinates'];
        if (coordinates is List<dynamic>) {
          for (final pair in coordinates) {
            if (pair is List<dynamic> && pair.length >= 2) {
              final lon = (pair[0] as num?)?.toDouble();
              final lat = (pair[1] as num?)?.toDouble();
              if (lat != null && lon != null) {
                points.add(LatLng(lat, lon));
              }
            }
          }
        }
      }

      if (points.length < 2) {
        points
          ..clear()
          ..add(LatLng(originLat, originLng))
          ..add(LatLng(destLat, destLng));
      }

      final steps = _parseOsrmStepInstructions(primaryRoute['legs']);

      return DrivingRouteResult(
        polylinePoints: points,
        distanceKm: distanceKm,
        durationMinutes: durationMinutes,
        stepInstructions: steps.isNotEmpty
            ? steps
            : <String>[
                'Head toward destination (${distanceKm.toStringAsFixed(1)} km)',
                'Arrive at selected parking lot',
              ],
      );
    } catch (_) {
      return _buildFallbackDrivingRoute(
        originLat: originLat,
        originLng: originLng,
        destLat: destLat,
        destLng: destLng,
      );
    } finally {
      if (shouldCloseClient) {
        client.close();
      }
    }
  }

  static List<String> _parseOsrmStepInstructions(dynamic rawLegs) {
    if (rawLegs is! List<dynamic>) {
      return const <String>[];
    }

    final instructions = <String>[];
    for (final leg in rawLegs) {
      if (leg is! Map<String, dynamic>) continue;
      final rawSteps = leg['steps'];
      if (rawSteps is! List<dynamic>) continue;

      for (final rawStep in rawSteps) {
        if (rawStep is! Map<String, dynamic>) continue;
        final maneuver = rawStep['maneuver'];
        final type = (maneuver is Map<String, dynamic>)
            ? (maneuver['type']?.toString().toLowerCase() ?? '')
            : '';
        final modifier = (maneuver is Map<String, dynamic>)
            ? (maneuver['modifier']?.toString().toLowerCase() ?? '')
            : '';

        final stepMeters = (rawStep['distance'] as num?)?.toDouble() ?? 0.0;
        if (stepMeters < 8 && type != 'arrive') {
          continue;
        }

        final roadName = _firstNonEmpty(<String?>[
              rawStep['name']?.toString(),
              rawStep['ref']?.toString(),
            ]) ??
            'local road';

        final distText = stepMeters >= 1000
            ? '${(stepMeters / 1000.0).toStringAsFixed(1)} km'
            : '${stepMeters.round()} m';

        final String formatted;
        if (type == 'arrive') {
          formatted = 'Arrive at parking destination';
        } else if (type == 'depart') {
          formatted = 'Start on $roadName ($distText)';
        } else if (type == 'roundabout' || type == 'rotary') {
          formatted = 'Take roundabout onto $roadName ($distText)';
        } else if (type == 'merge') {
          formatted = 'Merge onto $roadName ($distText)';
        } else if (type.contains('ramp') || type == 'fork') {
          formatted = 'Take ramp toward $roadName ($distText)';
        } else if (modifier.isNotEmpty && modifier != 'straight') {
          formatted = 'Turn $modifier onto $roadName ($distText)';
        } else {
          formatted = 'Continue on $roadName ($distText)';
        }

        if (instructions.isEmpty || instructions.last != formatted) {
          instructions.add(formatted);
        }
        if (instructions.length >= 8) {
          break;
        }
      }
    }
    return instructions;
  }

  static DrivingRouteResult _buildFallbackDrivingRoute({
    required double originLat,
    required double originLng,
    required double destLat,
    required double destLng,
  }) {
    final straightKm = ParkingSeedData.distanceInKm(
      fromLat: originLat,
      fromLng: originLng,
      toLat: destLat,
      toLng: destLng,
    );
    final estimatedKm =
        double.parse((straightKm * 1.25).clamp(0.1, 9999.0).toStringAsFixed(2));
    final durationMinutes =
        ((estimatedKm / 30.0) * 60.0).ceil().clamp(1, 9999);

    return DrivingRouteResult(
      polylinePoints: <LatLng>[
        LatLng(originLat, originLng),
        LatLng(destLat, destLng),
      ],
      distanceKm: estimatedKm,
      durationMinutes: durationMinutes,
      stepInstructions: <String>[
        'Start from current reference location',
        'Drive toward parking lot (~${estimatedKm.toStringAsFixed(1)} km est.)',
        'Arrive at selected parking lot',
      ],
      isFallbackEstimate: true,
    );
  }

  /// Normalizes Turkish diacritics so both ASCII (`Kizilay`, `Cankaya`, `Altindag`)
  /// and Turkish (`Kızılay`, `Çankaya`, `Altındağ`) queries match reliably.
  static String normalizeTurkishText(String input) {
    return input
        .toLowerCase()
        .replaceAll('ı', 'i')
        .replaceAll('i̇', 'i')
        .replaceAll('ş', 's')
        .replaceAll('ğ', 'g')
        .replaceAll('ü', 'u')
        .replaceAll('ö', 'o')
        .replaceAll('ç', 'c');
  }

  static List<NominatimPlace> _offlineAnkaraMatches(String query) {
    final normalized = normalizeTurkishText(query);
    final matches = _ankaraDistrictCatalog.where((place) {
      final hay = normalizeTurkishText('${place.title} ${place.displayName}');
      return hay.contains(normalized);
    }).toList();
    matches.sort(
      (a, b) => a.distanceFromAnkaraKm.compareTo(b.distanceFromAnkaraKm),
    );
    return matches;
  }

  static const List<NominatimPlace> _ankaraDistrictCatalog = <NominatimPlace>[
    NominatimPlace(
      placeId: 'ankara_center',
      title: 'Ankara',
      displayName: 'Ankara, Central Anatolia Region, Türkiye',
      areaName: 'Kızılay',
      lat: 39.9334,
      lng: 32.8597,
      distanceFromAnkaraKm: 0.0,
    ),
    NominatimPlace(
      placeId: 'ankara_ulus',
      title: 'Ulus',
      displayName: 'Ulus Meydanı, Altındağ, Ankara, Türkiye',
      areaName: 'Ulus',
      lat: 39.9417,
      lng: 32.8543,
      distanceFromAnkaraKm: 1.03,
    ),
    NominatimPlace(
      placeId: 'ankara_kizilay',
      title: 'Kızılay',
      displayName: 'Kızılay Meydanı, Çankaya, Ankara, Türkiye',
      areaName: 'Kızılay',
      lat: 39.9208,
      lng: 32.8541,
      distanceFromAnkaraKm: 1.48,
    ),
    NominatimPlace(
      placeId: 'ankara_altindag',
      title: 'Altındağ',
      displayName: 'Altındağ, Ankara, Türkiye',
      areaName: 'Altındağ',
      lat: 39.9461,
      lng: 32.8644,
      distanceFromAnkaraKm: 1.47,
    ),
    NominatimPlace(
      placeId: 'ankara_bahcelievler',
      title: 'Bahçelievler',
      displayName: 'Bahçelievler, Çankaya, Ankara, Türkiye',
      areaName: 'Bahçelievler',
      lat: 39.9221,
      lng: 32.8239,
      distanceFromAnkaraKm: 3.30,
    ),
    NominatimPlace(
      placeId: 'ankara_cankaya',
      title: 'Çankaya',
      displayName: 'Çankaya, Ankara, Türkiye',
      areaName: 'Çankaya',
      lat: 39.9006,
      lng: 32.8608,
      distanceFromAnkaraKm: 3.65,
    ),
    NominatimPlace(
      placeId: 'ankara_yenimahalle',
      title: 'Yenimahalle',
      displayName: 'Yenimahalle, Ankara, Türkiye',
      areaName: 'Yenimahalle',
      lat: 39.9569,
      lng: 32.8153,
      distanceFromAnkaraKm: 4.60,
    ),
    NominatimPlace(
      placeId: 'ankara_kecioren',
      title: 'Keçiören',
      displayName: 'Keçiören, Ankara, Türkiye',
      areaName: 'Keçiören',
      lat: 39.9856,
      lng: 32.8655,
      distanceFromAnkaraKm: 5.83,
    ),
  ];
}

String? _firstNonEmpty(List<String?> candidates) {
  for (final item in candidates) {
    final trimmed = item?.trim();
    if (trimmed != null && trimmed.isNotEmpty) {
      return trimmed;
    }
  }
  return null;
}

class _CachedNominatimResponse {
  final NominatimSearchResult result;
  final DateTime cachedAt;

  const _CachedNominatimResponse({
    required this.result,
    required this.cachedAt,
  });
}

class _CachedOverpassResponse {
  final OverpassParkingResult result;
  final DateTime cachedAt;

  const _CachedOverpassResponse({
    required this.result,
    required this.cachedAt,
  });
}

/// Unified search row wrapping either a local Parq facility or a Nominatim place.
class CombinedSearchItem {
  /// Local Parq facility when [isLocalParqLot] is `true`.
  final ParkingLotModel? lot;

  /// External Nominatim place when [isLocalParqLot] is `false`.
  final NominatimPlace? place;

  /// Straight-line distance in kilometers from the current reference origin.
  final double distanceKm;

  /// Creates a local Parq facility search item.
  const CombinedSearchItem.localLot({
    required ParkingLotModel this.lot,
    required this.distanceKm,
  }) : place = null;

  /// Creates an external Nominatim place search item.
  const CombinedSearchItem.externalPlace({
    required NominatimPlace this.place,
    required this.distanceKm,
  }) : lot = null;

  /// Whether this item represents a live Parq parking facility.
  bool get isLocalParqLot => lot != null;
}

/// Persisted recent search record stored via [SearchHistoryManager].
class SearchHistoryEntry {
  final String query;
  final String title;
  final String subtitle;
  final double lat;
  final double lng;
  final String? lotId;
  final bool isParqLot;
  final int savedAtMs;

  const SearchHistoryEntry({
    required this.query,
    required this.title,
    required this.subtitle,
    required this.lat,
    required this.lng,
    this.lotId,
    this.isParqLot = false,
    required this.savedAtMs,
  });

  factory SearchHistoryEntry.fromJson(Map<String, dynamic> json) {
    return SearchHistoryEntry(
      query: json['query']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      subtitle: json['subtitle']?.toString() ?? '',
      lat: (json['lat'] as num?)?.toDouble() ?? 0.0,
      lng: (json['lng'] as num?)?.toDouble() ?? 0.0,
      lotId: json['lotId']?.toString(),
      isParqLot: json['isParqLot'] == true,
      savedAtMs: (json['savedAtMs'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'query': query,
        'title': title,
        'subtitle': subtitle,
        'lat': lat,
        'lng': lng,
        if (lotId != null) 'lotId': lotId,
        'isParqLot': isParqLot,
        'savedAtMs': savedAtMs,
      };

  /// Stable normalized identity key used for deduplication and removal.
  String get identityKey {
    if (isParqLot && lotId != null && lotId!.trim().isNotEmpty) {
      return 'lot:${lotId!.trim().toLowerCase()}';
    }
    return 'place:${title.trim().toLowerCase()}';
  }
}

/// Persists the most recent [maxEntries] (8) searches per account UID in
/// [SharedPreferences], keeping guest searches under a separate key.
class SearchHistoryManager {
  /// Legacy/default key name kept for backward reference.
  static const String storageKey = 'parq_recent_searches_v1';

  /// Per-UID SharedPreferences prefix (`parq_search_history_<uid>`).
  static const String userStorageKeyPrefix = 'parq_search_history_';

  /// Isolated SharedPreferences key used for guest or signed-out sessions.
  static const String guestStorageKey = 'parq_search_history_guest';

  /// Maximum number of saved recent searches per user scope.
  static const int maxEntries = 8;

  /// Maximum character length preserved for query, title, and subtitle strings.
  static const int maxQueryLength = 120;

  /// Optional authenticated user ID scoping this manager instance.
  final String? userId;

  /// Whether this manager instance targets the isolated guest session key.
  final bool isGuest;

  /// Creates a [SearchHistoryManager] scoped to [userId] (or guest when absent).
  const SearchHistoryManager({
    this.userId,
    this.isGuest = false,
  });

  /// Resolves the isolated [SharedPreferences] key for [userId] / [isGuest].
  static String storageKeyForUser({
    String? userId,
    bool isGuest = false,
  }) {
    if (isGuest) {
      return guestStorageKey;
    }
    final trimmed = userId?.trim() ?? '';
    if (trimmed.isEmpty) {
      return guestStorageKey;
    }
    final safeUid = trimmed.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    return '$userStorageKeyPrefix$safeUid';
  }

  /// Normalizes, strips control characters, and caps [raw] to [maxQueryLength].
  static String sanitizeText(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[\x00-\x1F\x7F]+'), ' ').trim();
    if (cleaned.length <= maxQueryLength) {
      return cleaned;
    }
    return cleaned.substring(0, maxQueryLength).trimRight();
  }

  static bool _hasValidCoords(double lat, double lng) {
    return lat.isFinite &&
        lng.isFinite &&
        lat >= -90.0 &&
        lat <= 90.0 &&
        lng >= -180.0 &&
        lng <= 180.0;
  }

  String _resolvedKey({String? userId, bool? isGuest}) {
    return storageKeyForUser(
      userId: userId ?? this.userId,
      isGuest: isGuest ?? this.isGuest,
    );
  }

  /// Loads persisted recent searches for the active user scope ordered newest first.
  Future<List<SearchHistoryEntry>> load({
    String? userId,
    bool? isGuest,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = _resolvedKey(userId: userId, isGuest: isGuest);
      final raw = prefs.getString(key);
      if (raw == null || raw.isEmpty) {
        return const <SearchHistoryEntry>[];
      }
      final decoded = jsonDecode(raw);
      if (decoded is! List<dynamic>) {
        return const <SearchHistoryEntry>[];
      }
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(SearchHistoryEntry.fromJson)
          .where(
            (e) =>
                e.title.trim().isNotEmpty && _hasValidCoords(e.lat, e.lng),
          )
          .take(maxEntries)
          .toList(growable: false);
    } catch (_) {
      return const <SearchHistoryEntry>[];
    }
  }

  /// Inserts sanitized [entry] at the top, deduplicates repeats, and caps at [maxEntries].
  Future<List<SearchHistoryEntry>> saveEntry(
    SearchHistoryEntry entry, {
    String? userId,
    bool? isGuest,
  }) async {
    final sanitizedTitle = sanitizeText(entry.title);
    final sanitizedQuery = sanitizeText(
      entry.query.trim().isEmpty ? sanitizedTitle : entry.query,
    );
    final sanitizedSubtitle = sanitizeText(entry.subtitle);
    final sanitizedLotId =
        entry.lotId == null ? null : sanitizeText(entry.lotId!);

    final existing = await load(userId: userId, isGuest: isGuest);
    if (sanitizedTitle.isEmpty || !_hasValidCoords(entry.lat, entry.lng)) {
      return existing;
    }

    final normalizedEntry = SearchHistoryEntry(
      query: sanitizedQuery,
      title: sanitizedTitle,
      subtitle: sanitizedSubtitle,
      lat: entry.lat,
      lng: entry.lng,
      lotId: (sanitizedLotId != null && sanitizedLotId.isNotEmpty)
          ? sanitizedLotId
          : null,
      isParqLot: entry.isParqLot,
      savedAtMs: entry.savedAtMs,
    );

    final entryKey = normalizedEntry.identityKey;
    final updated = <SearchHistoryEntry>[
      normalizedEntry,
      ...existing.where((item) => item.identityKey != entryKey),
    ].take(maxEntries).toList(growable: false);

    try {
      final prefs = await SharedPreferences.getInstance();
      final key = _resolvedKey(userId: userId, isGuest: isGuest);
      await prefs.setString(
        key,
        jsonEncode(updated.map((e) => e.toJson()).toList(growable: false)),
      );
    } catch (_) {}

    return updated;
  }

  /// Removes a single [entry] from the active user scope's persisted history.
  Future<List<SearchHistoryEntry>> removeEntry(
    SearchHistoryEntry entry, {
    String? userId,
    bool? isGuest,
  }) async {
    final existing = await load(userId: userId, isGuest: isGuest);
    final targetKey = entry.identityKey;
    final updated = existing
        .where((item) => item.identityKey != targetKey)
        .toList(growable: false);

    try {
      final prefs = await SharedPreferences.getInstance();
      final key = _resolvedKey(userId: userId, isGuest: isGuest);
      if (updated.isEmpty) {
        await prefs.remove(key);
      } else {
        await prefs.setString(
          key,
          jsonEncode(updated.map((e) => e.toJson()).toList(growable: false)),
        );
      }
    } catch (_) {}

    return updated;
  }

  /// Clears all saved search history entries for the active user scope.
  Future<void> clear({
    String? userId,
    bool? isGuest,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = _resolvedKey(userId: userId, isGuest: isGuest);
      await prefs.remove(key);
    } catch (_) {}
  }
}
