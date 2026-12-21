import 'dart:math' as math;

import '../core/currency_formatter.dart';
import '../models/parking_lot_model.dart';
import '../models/parking_slot_model.dart';
import '../services/parking_service.dart';

/// Local seed data mirroring `firebase_seed.json` centered on Ankara (`39.9334, 32.8597`)
/// so the UI and maps module remains fully interactive even before native Firebase credentials are added.
class ParkingSeedData {
  ParkingSeedData._();

  /// Default Ankara city-center latitude (`39.9334`).
  static const double referenceLat = 39.9334;

  /// Default Ankara city-center longitude (`32.8597`).
  static const double referenceLng = 32.8597;

  /// Fallback parking lots in Ankara aligned with `lot_01` in `firebase_seed.json`.
  static const List<ParkingLotModel> sampleLots = <ParkingLotModel>[
    ParkingLotModel(
      id: 'lot_01',
      name: 'Central Plaza Smart Garage',
      address: 'Atatürk Boulevard, Kızılay, Çankaya, Ankara',
      lat: 39.9208,
      lng: 32.8541,
      pricePerHour: CurrencyFormatter.standardHourlyRate,
      totalSlots: 24,
      availableSlots: 12,
      isActive: true,
    ),
    ParkingLotModel(
      id: 'lot_02',
      name: 'Ulus Tech EV Parking Deck',
      address: 'Cumhuriyet Avenue, Ulus, Altındağ, Ankara',
      lat: 39.9417,
      lng: 32.8543,
      pricePerHour: CurrencyFormatter.evHourlyRate,
      totalSlots: 24,
      availableSlots: 14,
      isActive: true,
    ),
    ParkingLotModel(
      id: 'lot_03',
      name: 'Çankaya Tunalı Express Lot',
      address: 'Tunalı Hilmi Street, Kavaklıdere, Çankaya, Ankara',
      lat: 39.9082,
      lng: 32.8603,
      pricePerHour: CurrencyFormatter.accessibleHourlyRate,
      totalSlots: 24,
      availableSlots: 16,
      isActive: true,
    ),
  ];

  /// Returns fallback 24-bay (`A01`–`B12`) slots for [lotId] matching [ParkingService].
  static List<ParkingSlotModel> slotsForLot(
    String lotId, {
    String? lotName,
  }) {
    final seedTimestamp = DateTime.utc(2026, 12, 13, 12, 0);
    final rawMap = ParkingService.buildDefaultSlotsForLot(
      lotId,
      lotName: lotName,
      timestamp: seedTimestamp,
    );
    return rawMap.entries
        .map((entry) => ParkingSlotModel.fromMap(entry.value, slotId: entry.key))
        .toList();
  }

  /// Checks whether a parking lot offers EV charging slots, using [knownSlots] if available.
  static bool supportsEvCharging(
    ParkingLotModel lot, {
    List<ParkingSlotModel>? knownSlots,
  }) {
    if (knownSlots != null && knownSlots.isNotEmpty) {
      return knownSlots.any((slot) => slot.type == SlotType.evCharging);
    }
    if (lot.id == 'lot_03') {
      return false;
    }
    final combinedText = '${lot.name} ${lot.address}'.toLowerCase();
    if (combinedText.contains('express')) {
      return false;
    }
    return true;
  }

  /// Checks whether a parking lot offers accessible/disabled slots, using [knownSlots] if available.
  static bool supportsDisabledAccess(
    ParkingLotModel lot, {
    List<ParkingSlotModel>? knownSlots,
  }) {
    if (knownSlots != null && knownSlots.isNotEmpty) {
      return knownSlots.any((slot) => slot.type == SlotType.disabled);
    }
    if (lot.id == 'lot_02') {
      return false;
    }
    return true;
  }

  /// Computes the Haversine distance in kilometers between two coordinates.
  static double distanceInKm({
    required double fromLat,
    required double fromLng,
    required double toLat,
    required double toLng,
  }) {
    const earthRadiusKm = 6371.0;
    final dLat = _degreesToRadians(toLat - fromLat);
    final dLng = _degreesToRadians(toLng - fromLng);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_degreesToRadians(fromLat)) *
            math.cos(_degreesToRadians(toLat)) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return earthRadiusKm * c;
  }

  static double _degreesToRadians(double degrees) =>
      degrees * (math.pi / 180.0);
}
