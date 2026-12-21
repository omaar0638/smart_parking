import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart' hide Query, Transaction;

import '../models/parking_lot_model.dart';
import '../models/parking_slot_model.dart';

/// Provides real-time slot monitoring via Firebase Realtime Database and
/// parking lot metadata queries via Cloud Firestore.
class ParkingService {
  /// Firestore collection name storing parking lot facilities.
  static const String parkingLotsCollection = 'parking_lots';

  /// Firebase Realtime Database root node storing live IoT slot states.
  static const String liveSlotsPath = 'live_slots';

  /// Regional Firebase Realtime Database URL (europe-west1).
  static const String databaseUrl =
      'https://smart-parking-c3d1b-default-rtdb.europe-west1.firebasedatabase.app';

  /// Default parking lot identifier shared between the app and IoT simulator.
  static const String defaultLotId = 'lot_01';

  /// Managed multi-lot identifiers monitored by the Parq Manager Dashboard.
  static const List<String> managedLotIds = <String>[
    'lot_01',
    'lot_02',
    'lot_03',
  ];

  /// Normalizes a lot identifier so it is safe as a Firebase RTDB key while
  /// preserving distinct facility IDs (`lot_01`, `lot_02`, `lot_03`, `osm_*`, etc.).
  static String normalizeLotId(String lotId) {
    final trimmed = lotId.trim();
    if (trimmed.isEmpty) {
      return defaultLotId;
    }
    return trimmed.replaceAll(RegExp(r'[.#$\[\]/]'), '_');
  }

  /// Resolves the canonical RTDB lot node identifier, mapping dynamic OSM
  /// (`osm_*`) and fallback (`fallback_*`) lots to [defaultLotId] (`lot_01`).
  static String resolveRtdbLotId(String lotId) {
    final normalized = normalizeLotId(lotId);
    if (normalized.startsWith('osm_') || normalized.startsWith('fallback_')) {
      return defaultLotId;
    }
    return normalized;
  }

  /// Builds the canonical 24-bay (`A01`–`A12`, `B01`–`B12`) facility layout
  /// for `lot_01` matching `iot_simulator/index.html`.
  static Map<String, Map<String, dynamic>> buildDefaultLot01Slots({
    DateTime? timestamp,
  }) {
    return buildDefaultSlotsForLot(defaultLotId, timestamp: timestamp);
  }

  /// Builds a 24-bay (`A01`–`A12`, `B01`–`B12`) facility layout tailored to [lotId]
  /// (and optionally [lotName]) with Standard, EV 22kW, and ADA Accessible bays.
  static Map<String, Map<String, dynamic>> buildDefaultSlotsForLot(
    String lotId, {
    String? lotName,
    DateTime? timestamp,
  }) {
    final iso = (timestamp ?? DateTime.now()).toUtc().toIso8601String();
    final normalizedId = normalizeLotId(lotId).toLowerCase();
    final lowerName = (lotName ?? '').toLowerCase();

    final List<(String, String, String)> specs;
    if (normalizedId == 'lot_02' || lowerName.contains('ev')) {
      specs = const <(String, String, String)>[
        ('A01', 'available', 'standard'),
        ('A02', 'occupied', 'standard'),
        ('A03', 'available', 'standard'),
        ('A04', 'reserved', 'standard'),
        ('A05', 'available', 'standard'),
        ('A06', 'available', 'standard'),
        ('A07', 'available', 'ev_charging'),
        ('A08', 'occupied', 'ev_charging'),
        ('A09', 'available', 'ev_charging'),
        ('A10', 'available', 'ev_charging'),
        ('A11', 'available', 'disabled'),
        ('A12', 'occupied', 'disabled'),
        ('B01', 'available', 'ev_charging'),
        ('B02', 'reserved', 'ev_charging'),
        ('B03', 'available', 'ev_charging'),
        ('B04', 'available', 'ev_charging'),
        ('B05', 'occupied', 'ev_charging'),
        ('B06', 'available', 'ev_charging'),
        ('B07', 'occupied', 'standard'),
        ('B08', 'available', 'standard'),
        ('B09', 'available', 'standard'),
        ('B10', 'reserved', 'standard'),
        ('B11', 'available', 'standard'),
        ('B12', 'occupied', 'standard'),
      ];
    } else if (normalizedId == 'lot_03') {
      specs = const <(String, String, String)>[
        ('A01', 'available', 'standard'),
        ('A02', 'available', 'standard'),
        ('A03', 'occupied', 'standard'),
        ('A04', 'available', 'standard'),
        ('A05', 'available', 'standard'),
        ('A06', 'reserved', 'standard'),
        ('A07', 'available', 'standard'),
        ('A08', 'available', 'standard'),
        ('A09', 'occupied', 'standard'),
        ('A10', 'available', 'standard'),
        ('A11', 'available', 'disabled'),
        ('A12', 'available', 'disabled'),
        ('B01', 'available', 'ev_charging'),
        ('B02', 'available', 'ev_charging'),
        ('B03', 'occupied', 'ev_charging'),
        ('B04', 'available', 'ev_charging'),
        ('B05', 'available', 'standard'),
        ('B06', 'occupied', 'standard'),
        ('B07', 'available', 'standard'),
        ('B08', 'occupied', 'standard'),
        ('B09', 'available', 'standard'),
        ('B10', 'reserved', 'standard'),
        ('B11', 'available', 'standard'),
        ('B12', 'occupied', 'standard'),
      ];
    } else {
      specs = const <(String, String, String)>[
        ('A01', 'available', 'standard'),
        ('A02', 'occupied', 'standard'),
        ('A03', 'available', 'standard'),
        ('A04', 'occupied', 'standard'),
        ('A05', 'available', 'standard'),
        ('A06', 'reserved', 'standard'),
        ('A07', 'available', 'standard'),
        ('A08', 'occupied', 'standard'),
        ('A09', 'available', 'standard'),
        ('A10', 'occupied', 'standard'),
        ('A11', 'available', 'disabled'),
        ('A12', 'occupied', 'disabled'),
        ('B01', 'available', 'ev_charging'),
        ('B02', 'reserved', 'ev_charging'),
        ('B03', 'occupied', 'ev_charging'),
        ('B04', 'available', 'ev_charging'),
        ('B05', 'occupied', 'ev_charging'),
        ('B06', 'available', 'ev_charging'),
        ('B07', 'occupied', 'standard'),
        ('B08', 'available', 'standard'),
        ('B09', 'available', 'standard'),
        ('B10', 'reserved', 'standard'),
        ('B11', 'available', 'standard'),
        ('B12', 'occupied', 'standard'),
      ];
    }

    return <String, Map<String, dynamic>>{
      for (final (id, status, type) in specs)
        id: <String, dynamic>{
          'slot_id': id,
          'status': status,
          'type': type,
          'last_updated': iso,
        },
    };
  }

  final FirebaseFirestore? _injectedFirestore;
  final FirebaseDatabase? _injectedDatabase;

  /// Creates a [ParkingService] with optional dependency overrides for testing.
  ParkingService({
    FirebaseFirestore? firestore,
    FirebaseDatabase? database,
  })  : _injectedFirestore = firestore,
        _injectedDatabase = database;

  FirebaseFirestore get _firestore =>
      _injectedFirestore ?? FirebaseFirestore.instance;
  FirebaseDatabase get _database =>
      _injectedDatabase ??
      FirebaseDatabase.instanceFor(
        app: Firebase.app(),
        databaseURL: databaseUrl,
      );

  /// Streams real-time slot updates from `live_slots/{lotId}` sorted naturally.
  Stream<List<ParkingSlotModel>> streamSlots(String lotId) {
    final normalizedLotId = normalizeLotId(lotId);
    return _database
        .ref('$liveSlotsPath/$normalizedLotId')
        .onValue
        .map((event) => _parseSlotSnapshot(event.snapshot));
  }

  /// Streams real-time updates for a single slot under `live_slots/{lotId}/{slotId}`.
  Stream<ParkingSlotModel?> streamSlot({
    required String lotId,
    required String slotId,
  }) {
    final normalizedLotId = normalizeLotId(lotId);
    final normalizedSlotId = ParkingSlotModel.normalizeSlotId(slotId);
    return _database
        .ref('$liveSlotsPath/$normalizedLotId/$normalizedSlotId')
        .onValue
        .map((event) {
      final snapshot = event.snapshot;
      if (!snapshot.exists || snapshot.value == null) {
        return null;
      }
      return ParkingSlotModel.fromSnapshot(snapshot);
    });
  }

  /// Fetches the current snapshot of all slots for [lotId] once.
  Future<List<ParkingSlotModel>> fetchSlotsOnce(String lotId) async {
    final normalizedLotId = normalizeLotId(lotId);
    final snapshot = await _database.ref('$liveSlotsPath/$normalizedLotId').get();
    return _parseSlotSnapshot(snapshot);
  }

  /// Streams real-time slot updates for all managed and dynamic facilities under `live_slots`.
  Stream<Map<String, List<ParkingSlotModel>>> streamAllLotsSlots({
    List<String> lotIds = managedLotIds,
  }) {
    return _database.ref(liveSlotsPath).onValue.map((event) {
      final result = <String, List<ParkingSlotModel>>{
        for (final lotId in lotIds) normalizeLotId(lotId): <ParkingSlotModel>[],
      };
      final raw = event.snapshot.value;
      if (raw is Map<dynamic, dynamic>) {
        for (final entry in raw.entries) {
          final key = normalizeLotId(entry.key.toString());
          if (entry.value != null) {
            result[key] = _parseRawSlotMap(entry.value);
          }
        }
      }
      return result;
    });
  }

  /// Marks a slot as `occupied` in RTDB (for example, when gate entry is validated).
  Future<void> markSlotOccupied({
    required String lotId,
    required String slotId,
    String? plateNumber,
    String? bookingId,
  }) async {
    final normalizedLotId = normalizeLotId(lotId);
    final normalizedSlotId = ParkingSlotModel.normalizeSlotId(slotId);
    final payload = <String, dynamic>{
      'slot_id': normalizedSlotId,
      'status': SlotStatus.occupied.value,
      'last_updated': DateTime.now().toUtc().toIso8601String(),
    };
    if (plateNumber != null && plateNumber.trim().isNotEmpty) {
      final trimmedPlate = plateNumber.trim().toUpperCase();
      payload['plate_number'] =
          trimmedPlate.length <= 24 ? trimmedPlate : trimmedPlate.substring(0, 24);
    }
    if (bookingId != null && bookingId.trim().isNotEmpty) {
      final trimmedBooking = bookingId.trim();
      payload['booking_id'] = trimmedBooking.length <= 128
          ? trimmedBooking
          : trimmedBooking.substring(0, 128);
    }
    await _database
        .ref('$liveSlotsPath/$normalizedLotId/$normalizedSlotId')
        .update(payload);
  }

  /// Releases a slot back to `available` (`VACANT`) and clears reservation metadata.
  Future<void> releaseSlotToVacant({
    required String lotId,
    required String slotId,
  }) {
    return updateSlotStatus(
      lotId: lotId,
      slotId: slotId,
      status: SlotStatus.available,
    );
  }

  /// Builds an RTDB `live_slots/{lotId}/{slotId}` update payload that strictly
  /// satisfies `database.rules.json` (lowercase status, `slot_id == $slotId`,
  /// ISO-8601 string `last_updated`, optional `plate_number` <= 24 chars, and
  /// optional `booking_id` <= 128 chars).
  static Map<String, dynamic> buildSlotUpdatePayload({
    required String slotId,
    required SlotStatus status,
    String? plateNumber,
    String? bookingId,
    String? reservedBy,
    String? currency,
    String? paymentMethod,
    String? demoPaymentStatus,
    String? cardLast4,
    String? cardholderName,
    DateTime? timestamp,
  }) {
    final normalizedSlotId = ParkingSlotModel.normalizeSlotId(slotId);
    final payload = <String, dynamic>{
      'slot_id': normalizedSlotId,
      'status': status.value,
      'last_updated': (timestamp ?? DateTime.now()).toUtc().toIso8601String(),
    };
    if (status == SlotStatus.available || status == SlotStatus.maintenance) {
      payload['plate_number'] = null;
      payload['plateNumber'] = null;
      payload['license_plate'] = null;
      payload['plate'] = null;
      payload['booking_id'] = null;
      payload['bookingId'] = null;
      payload['reservation_id'] = null;
      payload['reservedBy'] = null;
      payload['expiresAt'] = null;
      payload['currency'] = null;
      payload['payment_method'] = null;
      payload['payment_status'] = null;
      payload['card_last4'] = null;
      payload['cardholder_name'] = null;
    } else {
      if (plateNumber != null && plateNumber.trim().isNotEmpty) {
        final trimmedPlate = plateNumber.trim().toUpperCase();
        payload['plate_number'] = trimmedPlate.length <= 24
            ? trimmedPlate
            : trimmedPlate.substring(0, 24);
      }
      if (bookingId != null && bookingId.trim().isNotEmpty) {
        final trimmedBooking = bookingId.trim();
        payload['booking_id'] = trimmedBooking.length <= 128
            ? trimmedBooking
            : trimmedBooking.substring(0, 128);
      }
      if (reservedBy != null && reservedBy.trim().isNotEmpty) {
        final trimmedReservedBy = reservedBy.trim();
        payload['reservedBy'] = trimmedReservedBy.length <= 128
            ? trimmedReservedBy
            : trimmedReservedBy.substring(0, 128);
      }
      if (currency != null && currency.trim().isNotEmpty) {
        payload['currency'] = currency.trim();
      }
      if (paymentMethod != null && paymentMethod.trim().isNotEmpty) {
        payload['payment_method'] = paymentMethod.trim();
      }
      if (demoPaymentStatus != null && demoPaymentStatus.trim().isNotEmpty) {
        payload['payment_status'] = demoPaymentStatus.trim();
      }
      if (cardLast4 != null && cardLast4.trim().isNotEmpty) {
        final digits = cardLast4.replaceAll(RegExp(r'[^0-9]'), '');
        if (digits.isNotEmpty) {
          payload['card_last4'] =
              digits.length > 4 ? digits.substring(digits.length - 4) : digits;
        }
      }
      if (cardholderName != null && cardholderName.trim().isNotEmpty) {
        final trimmedName = cardholderName.trim();
        payload['cardholder_name'] = trimmedName.length <= 80
            ? trimmedName
            : trimmedName.substring(0, 80);
      }
    }
    return payload;
  }

  /// Updates an individual slot's [status] and `last_updated` timestamp in RTDB,
  /// normalizing both lot and slot IDs to match `database.rules.json`.
  Future<void> updateSlotStatus({
    required String lotId,
    required String slotId,
    required SlotStatus status,
    String? plateNumber,
    String? bookingId,
    String? reservedBy,
    String? currency,
    String? paymentMethod,
    String? demoPaymentStatus,
    String? cardLast4,
    String? cardholderName,
  }) async {
    final normalizedLotId = normalizeLotId(lotId);
    final normalizedSlotId = ParkingSlotModel.normalizeSlotId(slotId);
    final payload = buildSlotUpdatePayload(
      slotId: normalizedSlotId,
      status: status,
      plateNumber: plateNumber,
      bookingId: bookingId,
      reservedBy: reservedBy,
      currency: currency,
      paymentMethod: paymentMethod,
      demoPaymentStatus: demoPaymentStatus,
      cardLast4: cardLast4,
      cardholderName: cardholderName,
    );
    await _database
        .ref('$liveSlotsPath/$normalizedLotId/$normalizedSlotId')
        .update(payload);
  }

  /// Best-effort owner sync aligning Firestore `parking_lots/{lotId}.availableSlots`
  /// with the current live RTDB `status == 'available'` count (excluding
  /// `occupied`, `reserved`, and `maintenance` bays).
  Future<void> syncLotAvailableSlotsFromRtdb(String lotId) async {
    final normalizedLotId = normalizeLotId(lotId);
    try {
      final slots = await fetchSlotsOnce(normalizedLotId);
      if (slots.isEmpty) {
        return;
      }
      final availableCount = slots.where((s) => s.isAvailable).length;
      final docRef = _firestore
          .collection(parkingLotsCollection)
          .doc(normalizedLotId);
      final doc = await docRef.get();
      if (!doc.exists || doc.data() == null) {
        return;
      }
      final lot = ParkingLotModel.fromFirestore(doc);
      final clampedTotal = slots.isNotEmpty ? slots.length : lot.totalSlots;
      final nextAvailable = availableCount.clamp(0, clampedTotal);
      if (lot.availableSlots != nextAvailable || lot.totalSlots != clampedTotal) {
        await docRef.update(<String, dynamic>{
          'availableSlots': nextAvailable,
          'totalSlots': clampedTotal,
        });
      }
    } catch (_) {
      // Keep RTDB updates authoritative even if Firestore lot metadata is unreachable.
    }
  }

  /// Seeds 24 facility slots (`A01`–`A12`, `B01`–`B12`) in RTDB under `live_slots/{lotId}`.
  Future<void> seedDefaultSlots({
    String lotId = defaultLotId,
    String? lotName,
  }) async {
    final targetLotId = normalizeLotId(lotId);
    await _database
        .ref('$liveSlotsPath/$targetLotId')
        .set(buildDefaultSlotsForLot(targetLotId, lotName: lotName));
  }

  /// Fetches parking lots from the Firestore `parking_lots` collection.
  Future<List<ParkingLotModel>> fetchParkingLots({
    bool onlyActive = false,
  }) async {
    Query<Map<String, dynamic>> query =
        _firestore.collection(parkingLotsCollection);
    if (onlyActive) {
      query = query.where('isActive', isEqualTo: true);
    }

    final snapshot = await query.get();
    return snapshot.docs.map(ParkingLotModel.fromFirestore).toList();
  }

  /// Streams parking lots from the Firestore `parking_lots` collection.
  Stream<List<ParkingLotModel>> streamParkingLots({
    bool onlyActive = false,
  }) {
    Query<Map<String, dynamic>> query =
        _firestore.collection(parkingLotsCollection);
    if (onlyActive) {
      query = query.where('isActive', isEqualTo: true);
    }

    return query.snapshots().map(
      (snapshot) => snapshot.docs.map(ParkingLotModel.fromFirestore).toList(),
    );
  }

  /// Fetches a single parking lot document by [lotId], or returns `null`.
  Future<ParkingLotModel?> getParkingLotById(String lotId) async {
    final doc =
        await _firestore.collection(parkingLotsCollection).doc(lotId).get();
    if (!doc.exists || doc.data() == null) {
      return null;
    }
    return ParkingLotModel.fromFirestore(doc);
  }

  List<ParkingSlotModel> _parseSlotSnapshot(DataSnapshot snapshot) {
    if (!snapshot.exists || snapshot.value == null) {
      return const <ParkingSlotModel>[];
    }
    return _parseRawSlotMap(snapshot.value);
  }

  List<ParkingSlotModel> _parseRawSlotMap(dynamic raw) {
    if (raw == null) {
      return const <ParkingSlotModel>[];
    }

    final slots = <ParkingSlotModel>[];

    if (raw is Map<dynamic, dynamic>) {
      for (final entry in raw.entries) {
        final value = entry.value;
        if (value is Map<dynamic, dynamic>) {
          slots.add(
            ParkingSlotModel.fromMap(
              value,
              slotId: entry.key.toString(),
            ),
          );
        }
      }
    } else if (raw is List<dynamic>) {
      for (var i = 0; i < raw.length; i++) {
        final value = raw[i];
        if (value is Map<dynamic, dynamic>) {
          slots.add(
            ParkingSlotModel.fromMap(
              value,
              slotId: value['slot_id']?.toString() ?? i.toString(),
            ),
          );
        }
      }
    }

    slots.sort((a, b) => ParkingSlotModel.compareSlotIds(a.slotId, b.slotId));
    return slots;
  }
}
