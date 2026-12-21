import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/currency_formatter.dart';
import '../models/parking_lot_model.dart';

/// Persisted map camera position and zoom restored on offline or slow launch.
class CachedMapCamera {
  /// Latitude of the last viewed map center.
  final double lat;

  /// Longitude of the last viewed map center.
  final double lng;

  /// Zoom level of the last viewed map camera.
  final double zoom;

  /// UTC timestamp when the camera snapshot was saved.
  final DateTime savedAt;

  /// Creates a [CachedMapCamera].
  const CachedMapCamera({
    required this.lat,
    required this.lng,
    required this.zoom,
    required this.savedAt,
  });

  /// Serializes this camera state to a JSON-compatible map.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'lat': lat,
        'lng': lng,
        'zoom': zoom,
        'savedAtMs': savedAt.toUtc().millisecondsSinceEpoch,
      };

  /// Parses a [CachedMapCamera] from JSON, returning `null` if malformed.
  static CachedMapCamera? tryFromJson(Map<String, dynamic> json) {
    final lat = (json['lat'] as num?)?.toDouble();
    final lng = (json['lng'] as num?)?.toDouble();
    final zoom = (json['zoom'] as num?)?.toDouble();
    if (lat == null ||
        lng == null ||
        zoom == null ||
        !lat.isFinite ||
        !lng.isFinite ||
        !zoom.isFinite ||
        lat < -90.0 ||
        lat > 90.0 ||
        lng < -180.0 ||
        lng > 180.0) {
      return null;
    }
    final savedAtMs = (json['savedAtMs'] as num?)?.toInt();
    return CachedMapCamera(
      lat: lat,
      lng: lng,
      zoom: zoom.clamp(2.0, 19.0),
      savedAt: savedAtMs != null
          ? DateTime.fromMillisecondsSinceEpoch(savedAtMs, isUtc: true)
          : DateTime.now().toUtc(),
    );
  }
}

/// Lightweight persisted snapshot of a Parq parking facility's last-known counts.
class CachedLotSnapshot {
  final String id;
  final String name;
  final String address;
  final double lat;
  final double lng;
  final int totalCount;
  final int vacantCount;
  final double pricePerHour;
  final DateTime updatedAt;

  /// Creates a [CachedLotSnapshot].
  const CachedLotSnapshot({
    required this.id,
    required this.name,
    this.address = '',
    required this.lat,
    required this.lng,
    required this.totalCount,
    required this.vacantCount,
    this.pricePerHour = CurrencyFormatter.standardHourlyRate,
    required this.updatedAt,
  });

  /// Builds a snapshot from a live [ParkingLotModel].
  factory CachedLotSnapshot.fromParkingLotModel(
    ParkingLotModel lot, {
    DateTime? updatedAt,
  }) {
    return CachedLotSnapshot(
      id: lot.id,
      name: lot.name,
      address: lot.address,
      lat: lot.lat,
      lng: lot.lng,
      totalCount: lot.totalSlots,
      vacantCount: lot.availableSlots,
      pricePerHour: lot.pricePerHour,
      updatedAt: (updatedAt ?? DateTime.now()).toUtc(),
    );
  }

  /// Converts this snapshot back into a [ParkingLotModel] for offline rendering.
  ParkingLotModel toParkingLotModel() {
    return ParkingLotModel(
      id: id,
      name: name,
      address: address,
      lat: lat,
      lng: lng,
      totalSlots: totalCount,
      availableSlots: vacantCount,
      pricePerHour: pricePerHour,
    );
  }

  /// Serializes this lot snapshot to a JSON-compatible map.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'address': address,
        'lat': lat,
        'lng': lng,
        'totalCount': totalCount,
        'vacantCount': vacantCount,
        'pricePerHour': pricePerHour,
        'updatedAtMs': updatedAt.toUtc().millisecondsSinceEpoch,
      };

  /// Parses a [CachedLotSnapshot] from JSON, returning `null` if invalid.
  static CachedLotSnapshot? tryFromJson(Map<String, dynamic> json) {
    final id = json['id']?.toString().trim() ?? '';
    final name = json['name']?.toString().trim() ?? '';
    final lat = (json['lat'] as num?)?.toDouble();
    final lng = (json['lng'] as num?)?.toDouble();
    final totalCount = (json['totalCount'] as num?)?.toInt();
    final vacantCount = (json['vacantCount'] as num?)?.toInt();
    if (id.isEmpty ||
        name.isEmpty ||
        lat == null ||
        lng == null ||
        !lat.isFinite ||
        !lng.isFinite ||
        lat < -90.0 ||
        lat > 90.0 ||
        lng < -180.0 ||
        lng > 180.0 ||
        totalCount == null ||
        vacantCount == null ||
        totalCount < 0 ||
        vacantCount < 0) {
      return null;
    }
    final rawPrice = (json['pricePerHour'] as num?)?.toDouble();
    final safePrice = (rawPrice != null && rawPrice.isFinite && rawPrice >= 0)
        ? rawPrice
        : CurrencyFormatter.standardHourlyRate;
    final updatedAtMs = (json['updatedAtMs'] as num?)?.toInt();
    return CachedLotSnapshot(
      id: id,
      name: name,
      address: json['address']?.toString() ?? '',
      lat: lat,
      lng: lng,
      totalCount: totalCount,
      vacantCount: vacantCount.clamp(0, totalCount),
      pricePerHour: safePrice,
      updatedAt: updatedAtMs != null
          ? DateTime.fromMillisecondsSinceEpoch(updatedAtMs, isUtc: true)
          : DateTime.now().toUtc(),
    );
  }
}

/// Persists map viewport coordinates and lightweight lot availability snapshots
/// in [SharedPreferences] for fast/offline startup with explicit stale timestamps.
class LocalCacheService {
  /// SharedPreferences key storing the last viewed map camera position.
  static const String mapCameraKey = 'parq_cached_map_camera_v1';

  /// SharedPreferences key storing last-known Parq lot snapshots.
  static const String lotSnapshotsKey = 'parq_cached_lot_snapshots_v1';

  /// Creates a [LocalCacheService].
  const LocalCacheService();

  /// Loads the last saved map camera position, or `null` when unavailable.
  Future<CachedMapCamera?> loadMapCamera() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(mapCameraKey);
      if (raw == null || raw.isEmpty) {
        return null;
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return null;
      }
      return CachedMapCamera.tryFromJson(decoded);
    } catch (_) {
      return null;
    }
  }

  /// Saves the latest map camera coordinates and zoom level.
  Future<void> saveMapCamera({
    required double lat,
    required double lng,
    required double zoom,
    DateTime? savedAt,
  }) async {
    final snapshot = CachedMapCamera(
      lat: lat,
      lng: lng,
      zoom: zoom,
      savedAt: (savedAt ?? DateTime.now()).toUtc(),
    );
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(mapCameraKey, jsonEncode(snapshot.toJson()));
    } catch (_) {}
  }

  /// Loads persisted Parq lot snapshots ordered as originally saved.
  Future<List<CachedLotSnapshot>> loadLotSnapshots() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(lotSnapshotsKey);
      if (raw == null || raw.isEmpty) {
        return const <CachedLotSnapshot>[];
      }
      final decoded = jsonDecode(raw);
      if (decoded is! List<dynamic>) {
        return const <CachedLotSnapshot>[];
      }
      final snapshots = <CachedLotSnapshot>[];
      for (final item in decoded) {
        if (item is Map<String, dynamic>) {
          final parsed = CachedLotSnapshot.tryFromJson(item);
          if (parsed != null) {
            snapshots.add(parsed);
          }
        }
      }
      return snapshots;
    } catch (_) {
      return const <CachedLotSnapshot>[];
    }
  }

  /// Persists lightweight snapshots of [lots] with their timestamp.
  Future<void> saveLotSnapshots(
    List<ParkingLotModel> lots, {
    DateTime? updatedAt,
  }) async {
    if (lots.isEmpty) {
      return;
    }
    final stamp = (updatedAt ?? DateTime.now()).toUtc();
    final snapshots = lots
        .map(
          (lot) => CachedLotSnapshot.fromParkingLotModel(lot, updatedAt: stamp),
        )
        .toList(growable: false);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        lotSnapshotsKey,
        jsonEncode(snapshots.map((s) => s.toJson()).toList(growable: false)),
      );
    } catch (_) {}
  }

  /// Removes all cached map camera and lot snapshots.
  Future<void> clearAll() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(mapCameraKey);
      await prefs.remove(lotSnapshotsKey);
    } catch (_) {}
  }
}
