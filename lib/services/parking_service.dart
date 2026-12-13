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
    return _database
        .ref('$liveSlotsPath/$lotId')
        .onValue
        .map((event) => _parseSlotSnapshot(event.snapshot));
  }

  /// Streams real-time updates for a single slot under `live_slots/{lotId}/{slotId}`.
  Stream<ParkingSlotModel?> streamSlot({
    required String lotId,
    required String slotId,
  }) {
    return _database.ref('$liveSlotsPath/$lotId/$slotId').onValue.map((event) {
      final snapshot = event.snapshot;
      if (!snapshot.exists || snapshot.value == null) {
        return null;
      }
      return ParkingSlotModel.fromSnapshot(snapshot);
    });
  }

  /// Fetches the current snapshot of all slots for [lotId] once.
  Future<List<ParkingSlotModel>> fetchSlotsOnce(String lotId) async {
    final snapshot = await _database.ref('$liveSlotsPath/$lotId').get();
    return _parseSlotSnapshot(snapshot);
  }

  /// Updates an individual slot's [status] and `last_updated` timestamp in RTDB.
  Future<void> updateSlotStatus({
    required String lotId,
    required String slotId,
    required SlotStatus status,
  }) async {
    await _database.ref('$liveSlotsPath/$lotId/$slotId').update(
      <String, dynamic>{
        'status': status.value,
        'last_updated': DateTime.now().toUtc().toIso8601String(),
      },
    );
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

    final raw = snapshot.value;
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
