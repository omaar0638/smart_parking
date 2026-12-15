import 'dart:math' as math;

import '../models/parking_lot_model.dart';
import '../models/parking_slot_model.dart';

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
      pricePerHour: 4.50,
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
      pricePerHour: 6.00,
      totalSlots: 10,
      availableSlots: 4,
      isActive: true,
    ),
    ParkingLotModel(
      id: 'lot_03',
      name: 'Çankaya Tunalı Express Lot',
      address: 'Tunalı Hilmi Street, Kavaklıdere, Çankaya, Ankara',
      lat: 39.9082,
      lng: 32.8603,
      pricePerHour: 3.00,
      totalSlots: 10,
      availableSlots: 8,
      isActive: true,
    ),
  ];

  /// Returns fallback `A1`..`A10` slots matching `firebase_seed.json` for [lotId].
  static List<ParkingSlotModel> slotsForLot(String lotId) {
    final seedTimestamp = DateTime.utc(2026, 12, 13, 12, 0);

    if (lotId == 'lot_02') {
      return <ParkingSlotModel>[
        ParkingSlotModel(
          slotId: 'A1',
          status: SlotStatus.available,
          type: SlotType.evCharging,
          lastUpdated: seedTimestamp,
        ),
        ParkingSlotModel(
          slotId: 'A2',
          status: SlotStatus.occupied,
          type: SlotType.evCharging,
          lastUpdated: seedTimestamp,
        ),
        ParkingSlotModel(
          slotId: 'A3',
          status: SlotStatus.available,
          type: SlotType.evCharging,
          lastUpdated: seedTimestamp,
        ),
        ParkingSlotModel(
          slotId: 'A4',
          status: SlotStatus.reserved,
          type: SlotType.evCharging,
          lastUpdated: seedTimestamp,
        ),
        ParkingSlotModel(
          slotId: 'A5',
          status: SlotStatus.occupied,
          type: SlotType.standard,
          lastUpdated: seedTimestamp,
        ),
        ParkingSlotModel(
          slotId: 'A6',
          status: SlotStatus.available,
          type: SlotType.standard,
          lastUpdated: seedTimestamp,
        ),
        ParkingSlotModel(
          slotId: 'A7',
          status: SlotStatus.occupied,
          type: SlotType.standard,
          lastUpdated: seedTimestamp,
        ),
        ParkingSlotModel(
          slotId: 'A8',
          status: SlotStatus.reserved,
          type: SlotType.standard,
          lastUpdated: seedTimestamp,
        ),
        ParkingSlotModel(
          slotId: 'A9',
          status: SlotStatus.available,
          type: SlotType.standard,
          lastUpdated: seedTimestamp,
        ),
        ParkingSlotModel(
          slotId: 'A10',
          status: SlotStatus.occupied,
          type: SlotType.standard,
          lastUpdated: seedTimestamp,
        ),
      ];
    }

    if (lotId == 'lot_03') {
      return <ParkingSlotModel>[
        ParkingSlotModel(
          slotId: 'A1',
          status: SlotStatus.available,
          type: SlotType.disabled,
          lastUpdated: seedTimestamp,
        ),
        ParkingSlotModel(
          slotId: 'A2',
          status: SlotStatus.available,
          type: SlotType.disabled,
          lastUpdated: seedTimestamp,
        ),
        ParkingSlotModel(
          slotId: 'A3',
          status: SlotStatus.available,
          type: SlotType.standard,
          lastUpdated: seedTimestamp,
        ),
        ParkingSlotModel(
          slotId: 'A4',
          status: SlotStatus.available,
          type: SlotType.standard,
          lastUpdated: seedTimestamp,
        ),
        ParkingSlotModel(
          slotId: 'A5',
          status: SlotStatus.occupied,
          type: SlotType.standard,
          lastUpdated: seedTimestamp,
        ),
        ParkingSlotModel(
          slotId: 'A6',
          status: SlotStatus.available,
          type: SlotType.standard,
          lastUpdated: seedTimestamp,
        ),
        ParkingSlotModel(
          slotId: 'A7',
          status: SlotStatus.available,
          type: SlotType.standard,
          lastUpdated: seedTimestamp,
        ),
        ParkingSlotModel(
          slotId: 'A8',
          status: SlotStatus.reserved,
          type: SlotType.standard,
          lastUpdated: seedTimestamp,
        ),
        ParkingSlotModel(
          slotId: 'A9',
          status: SlotStatus.available,
          type: SlotType.standard,
          lastUpdated: seedTimestamp,
        ),
        ParkingSlotModel(
          slotId: 'A10',
          status: SlotStatus.available,
          type: SlotType.standard,
          lastUpdated: seedTimestamp,
        ),
      ];
    }

    // Default `lot_01` (and dynamically searched Ankara places) layout mirroring `iot_simulator/index.html` (24 bays: A01-A12, B01-B12).
    return <ParkingSlotModel>[
      ParkingSlotModel(
        slotId: 'A01',
        status: SlotStatus.available,
        type: SlotType.standard,
        lastUpdated: seedTimestamp,
      ),
      ParkingSlotModel(
        slotId: 'A02',
        status: SlotStatus.occupied,
        type: SlotType.standard,
        lastUpdated: seedTimestamp,
      ),
      ParkingSlotModel(
        slotId: 'A03',
        status: SlotStatus.available,
        type: SlotType.standard,
        lastUpdated: seedTimestamp,
      ),
      ParkingSlotModel(
        slotId: 'A04',
        status: SlotStatus.occupied,
        type: SlotType.standard,
        lastUpdated: seedTimestamp,
      ),
      ParkingSlotModel(
        slotId: 'A05',
        status: SlotStatus.available,
        type: SlotType.standard,
        lastUpdated: seedTimestamp,
      ),
      ParkingSlotModel(
        slotId: 'A06',
        status: SlotStatus.reserved,
        type: SlotType.standard,
        lastUpdated: seedTimestamp,
      ),
      ParkingSlotModel(
        slotId: 'A07',
        status: SlotStatus.available,
        type: SlotType.standard,
        lastUpdated: seedTimestamp,
      ),
      ParkingSlotModel(
        slotId: 'A08',
        status: SlotStatus.occupied,
        type: SlotType.standard,
        lastUpdated: seedTimestamp,
      ),
      ParkingSlotModel(
        slotId: 'A09',
        status: SlotStatus.available,
        type: SlotType.standard,
        lastUpdated: seedTimestamp,
      ),
      ParkingSlotModel(
        slotId: 'A10',
        status: SlotStatus.occupied,
        type: SlotType.standard,
        lastUpdated: seedTimestamp,
      ),
      ParkingSlotModel(
        slotId: 'A11',
        status: SlotStatus.available,
        type: SlotType.disabled,
        lastUpdated: seedTimestamp,
      ),
      ParkingSlotModel(
        slotId: 'A12',
        status: SlotStatus.occupied,
        type: SlotType.disabled,
        lastUpdated: seedTimestamp,
      ),
      ParkingSlotModel(
        slotId: 'B01',
        status: SlotStatus.available,
        type: SlotType.evCharging,
        lastUpdated: seedTimestamp,
      ),
      ParkingSlotModel(
        slotId: 'B02',
        status: SlotStatus.reserved,
        type: SlotType.evCharging,
        lastUpdated: seedTimestamp,
      ),
      ParkingSlotModel(
        slotId: 'B03',
        status: SlotStatus.occupied,
        type: SlotType.evCharging,
        lastUpdated: seedTimestamp,
      ),
      ParkingSlotModel(
        slotId: 'B04',
        status: SlotStatus.available,
        type: SlotType.evCharging,
        lastUpdated: seedTimestamp,
      ),
      ParkingSlotModel(
        slotId: 'B05',
        status: SlotStatus.occupied,
        type: SlotType.evCharging,
        lastUpdated: seedTimestamp,
      ),
      ParkingSlotModel(
        slotId: 'B06',
        status: SlotStatus.available,
        type: SlotType.evCharging,
        lastUpdated: seedTimestamp,
      ),
      ParkingSlotModel(
        slotId: 'B07',
        status: SlotStatus.occupied,
        type: SlotType.standard,
        lastUpdated: seedTimestamp,
      ),
      ParkingSlotModel(
        slotId: 'B08',
        status: SlotStatus.available,
        type: SlotType.standard,
        lastUpdated: seedTimestamp,
      ),
      ParkingSlotModel(
        slotId: 'B09',
        status: SlotStatus.available,
        type: SlotType.standard,
        lastUpdated: seedTimestamp,
      ),
      ParkingSlotModel(
        slotId: 'B10',
        status: SlotStatus.reserved,
        type: SlotType.standard,
        lastUpdated: seedTimestamp,
      ),
      ParkingSlotModel(
        slotId: 'B11',
        status: SlotStatus.available,
        type: SlotType.standard,
        lastUpdated: seedTimestamp,
      ),
      ParkingSlotModel(
        slotId: 'B12',
        status: SlotStatus.occupied,
        type: SlotType.standard,
        lastUpdated: seedTimestamp,
      ),
    ];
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
