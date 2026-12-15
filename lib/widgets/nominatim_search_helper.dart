import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../models/parking_lot_model.dart';
import 'parking_seed_data.dart';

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
    }
    extractedArea ??= segments.length > 1 ? segments[1] : resolvedTitle;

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

  /// Creates a [NominatimSearchResult].
  const NominatimSearchResult({
    required this.places,
    this.errorMessage,
    this.usedOfflineFallback = false,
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

  /// Creates an [OverpassParkingResult].
  const OverpassParkingResult({
    required this.parkingLots,
    required this.distanceByLotId,
    this.usedFallback = false,
    this.noticeMessage,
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

  final http.Client? _injectedClient;

  /// Creates a [NominatimSearchHelper] with an optional [http.Client] for testing.
  const NominatimSearchHelper({http.Client? client})
      : _injectedClient = client;

  /// Searches OpenStreetMap Nominatim globally in Arabic/English (`bounded=0`)
  /// with soft proximity bias around `([biasLat], [biasLng])` or Ankara fallback.
  Future<NominatimSearchResult> searchPlaces(
    String query, {
    double? biasLat,
    double? biasLng,
    String languageCode = 'en',
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return const NominatimSearchResult(places: <NominatimPlace>[]);
    }

    final refLat = biasLat ?? ankaraCenterLat;
    final refLng = biasLng ?? ankaraCenterLng;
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
        'limit': '8',
        'accept-language': languageCode == 'ar' ? 'ar,en' : 'en',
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
          .timeout(const Duration(seconds: 7));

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

      return NominatimSearchResult(
        places: <NominatimPlace>[...localHits, ...globalHits],
      );
    } catch (_) {
      final fallback = _offlineAnkaraMatches(trimmed);
      return NominatimSearchResult(
        places: fallback,
        usedOfflineFallback: fallback.isNotEmpty,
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

  /// Queries Overpass API for real `amenity=parking` features near `([lat], [lng])`
  /// and includes per-lot distances and fallback status metadata for the UI.
  Future<OverpassParkingResult> fetchRealNearbyParkingDetailed(
    double lat,
    double lng, {
    int radiusMeters = 1500,
    String? areaHint,
  }) async {
    final overpassQuery =
        '[out:json];(node["amenity"="parking"](around:$radiusMeters,$lat,$lng);'
        'way["amenity"="parking"](around:$radiusMeters,$lat,$lng););out center 12;';

    final uri = Uri.https(
      'overpass-api.de',
      '/api/interpreter',
      <String, String>{'data': overpassQuery},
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
          .timeout(const Duration(seconds: 9));

      if (response.statusCode != 200) {
        return _buildFallbackNearbyParking(
          lat: lat,
          lng: lng,
          areaHint: areaHint,
          reason:
              'Overpass parking service returned HTTP ${response.statusCode}. Showing fallback nearby parking lots.',
        );
      }

      final decoded = jsonDecode(response.body);
      final rawElements = (decoded is Map<String, dynamic>)
          ? decoded['elements']
          : null;

      if (rawElements is! List<dynamic> || rawElements.isEmpty) {
        return _buildFallbackNearbyParking(
          lat: lat,
          lng: lng,
          areaHint: areaHint,
          reason:
              'No mapped OSM parking nodes found within ${(radiusMeters / 1000).toStringAsFixed(1)} km. Showing fallback nearby parking lots.',
        );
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
                ? 4.50
                : 3.50);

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
        return _buildFallbackNearbyParking(
          lat: lat,
          lng: lng,
          areaHint: areaHint,
          reason:
              'No mapped OSM parking coordinates available nearby. Showing fallback parking lots.',
        );
      }

      lotsWithDistance.sort((a, b) => a.distanceKm.compareTo(b.distanceKm));

      return OverpassParkingResult(
        parkingLots: lotsWithDistance.map((entry) => entry.lot).toList(),
        distanceByLotId: <String, double>{
          for (final entry in lotsWithDistance) entry.lot.id: entry.distanceKm,
        },
      );
    } catch (_) {
      return _buildFallbackNearbyParking(
        lat: lat,
        lng: lng,
        areaHint: areaHint,
        reason:
            'Overpass parking lookup timed out or is offline. Showing fallback nearby parking lots.',
      );
    } finally {
      if (shouldCloseClient) {
        client.close();
      }
    }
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
        pricePerHour: 4.00,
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
        pricePerHour: 3.50,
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
          .timeout(const Duration(seconds: 7));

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
