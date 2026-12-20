import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_database/firebase_database.dart';

/// Represents the live occupancy state of an individual parking slot.
enum SlotStatus {
  available('available'),
  occupied('occupied'),
  reserved('reserved'),
  maintenance('maintenance');

  /// Serialized string value stored in Firebase Realtime Database.
  final String value;

  const SlotStatus(this.value);

  /// Parses a [SlotStatus] from its string representation.
  static SlotStatus fromString(String? value) {
    final normalized = value?.trim().toLowerCase();
    if (normalized == 'vacant') {
      return SlotStatus.available;
    }
    for (final status in SlotStatus.values) {
      if (status.value == normalized) {
        return status;
      }
    }
    return SlotStatus.available;
  }
}

/// Represents the physical category of a parking slot.
enum SlotType {
  standard('standard'),
  disabled('disabled'),
  evCharging('ev_charging');

  /// Serialized string value stored in Firebase Realtime Database.
  final String value;

  const SlotType(this.value);

  /// Parses a [SlotType] from its string representation.
  static SlotType fromString(String? value) {
    final normalized = value?.trim().toLowerCase();
    for (final type in SlotType.values) {
      if (type.value == normalized) {
        return type;
      }
    }
    if (normalized == 'evcharging' || normalized == 'ev') {
      return SlotType.evCharging;
    }
    return SlotType.standard;
  }
}

/// Represents an individual parking slot synced with Firebase Realtime Database.
class ParkingSlotModel {
  /// Identifier of the slot (for example, `A1` through `A10`).
  final String slotId;

  /// Current real-time status of the slot.
  final SlotStatus status;

  /// Physical type of the parking slot.
  final SlotType type;

  /// UTC timestamp when the slot state was last updated.
  final DateTime lastUpdated;

  /// Optional vehicle license plate associated with an active reservation.
  final String? plateNumber;

  /// Optional active booking or reservation identifier for this slot.
  final String? bookingId;

  /// Creates a [ParkingSlotModel] instance.
  const ParkingSlotModel({
    required this.slotId,
    required this.status,
    required this.type,
    required this.lastUpdated,
    this.plateNumber,
    this.bookingId,
  });

  /// Returns `true` when this slot is free for booking or immediate parking.
  bool get isAvailable => status == SlotStatus.available;

  /// Returns `true` when a vehicle is currently detected on this slot.
  bool get isOccupied => status == SlotStatus.occupied;

  /// Returns `true` when this slot is reserved by an active booking.
  bool get isReserved => status == SlotStatus.reserved;

  /// Returns `true` when this slot is in maintenance mode and unavailable.
  bool get isMaintenance => status == SlotStatus.maintenance;

  /// Creates a [ParkingSlotModel] from a Firebase Realtime Database [DataSnapshot].
  factory ParkingSlotModel.fromSnapshot(DataSnapshot snapshot) {
    final raw = snapshot.value;
    if (raw is Map<dynamic, dynamic>) {
      return ParkingSlotModel.fromMap(raw, slotId: snapshot.key);
    }
    return ParkingSlotModel(
      slotId: snapshot.key ?? '',
      status: SlotStatus.available,
      type: SlotType.standard,
      lastUpdated: DateTime.now().toUtc(),
    );
  }

  /// Creates a [ParkingSlotModel] from a Realtime Database map.
  factory ParkingSlotModel.fromMap(
    Map<dynamic, dynamic> map, {
    String? slotId,
  }) {
    final resolvedSlotId = (slotId != null && slotId.isNotEmpty)
        ? slotId
        : (map['slot_id']?.toString() ?? map['slotId']?.toString() ?? '');

    return ParkingSlotModel(
      slotId: resolvedSlotId,
      status: SlotStatus.fromString(map['status']?.toString()),
      type: SlotType.fromString(map['type']?.toString()),
      lastUpdated: _parseDateTime(map['last_updated'] ?? map['lastUpdated']),
      plateNumber: _parseOptionalString(
        map['plate_number'] ?? map['plateNumber'] ?? map['license_plate'],
      ),
      bookingId: _parseOptionalString(
        map['booking_id'] ?? map['bookingId'] ?? map['reservation_id'],
      ),
    );
  }

  /// Serializes this slot into a Firebase Realtime Database map.
  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'slot_id': slotId,
      'status': status.value,
      'type': type.value,
      'last_updated': lastUpdated.toUtc().toIso8601String(),
    };
    if (plateNumber != null && plateNumber!.isNotEmpty) {
      map['plate_number'] = plateNumber;
    }
    if (bookingId != null && bookingId!.isNotEmpty) {
      map['booking_id'] = bookingId;
    }
    return map;
  }

  /// Returns a copy of this [ParkingSlotModel] with updated fields.
  ParkingSlotModel copyWith({
    String? slotId,
    SlotStatus? status,
    SlotType? type,
    DateTime? lastUpdated,
    String? plateNumber,
    String? bookingId,
  }) {
    return ParkingSlotModel(
      slotId: slotId ?? this.slotId,
      status: status ?? this.status,
      type: type ?? this.type,
      lastUpdated: lastUpdated ?? this.lastUpdated,
      plateNumber: plateNumber ?? this.plateNumber,
      bookingId: bookingId ?? this.bookingId,
    );
  }

  /// Normalizes a parking bay identifier (`" a01 "` -> `"A01"`).
  static String normalizeSlotId(String slotId) => slotId.trim().toUpperCase();

  /// Compares two slot identifiers naturally so `A2` sorts before `A10`.
  static int compareSlotIds(String a, String b) {
    final tokenPattern = RegExp(r'(\d+|\D+)');
    final aTokens = tokenPattern.allMatches(a).map((m) => m.group(0)!).toList();
    final bTokens = tokenPattern.allMatches(b).map((m) => m.group(0)!).toList();
    final minLength =
        aTokens.length < bTokens.length ? aTokens.length : bTokens.length;

    for (var i = 0; i < minLength; i++) {
      final aToken = aTokens[i];
      final bToken = bTokens[i];
      final aNumber = int.tryParse(aToken);
      final bNumber = int.tryParse(bToken);

      final comparison = (aNumber != null && bNumber != null)
          ? aNumber.compareTo(bNumber)
          : aToken.toLowerCase().compareTo(bToken.toLowerCase());

      if (comparison != 0) {
        return comparison;
      }
    }
    return aTokens.length.compareTo(bTokens.length);
  }

  static String? _parseOptionalString(dynamic value) {
    final trimmed = value?.toString().trim();
    if (trimmed == null || trimmed.isEmpty) {
      return null;
    }
    return trimmed;
  }

  static DateTime _parseDateTime(dynamic value) {
    if (value is DateTime) return value.toUtc();
    if (value is Timestamp) return value.toDate().toUtc();
    if (value is int) {
      return DateTime.fromMillisecondsSinceEpoch(value, isUtc: true);
    }
    if (value is String) {
      final parsed = DateTime.tryParse(value);
      if (parsed != null) return parsed.toUtc();
    }
    return DateTime.now().toUtc();
  }

  @override
  String toString() {
    return 'ParkingSlotModel(slotId: $slotId, status: ${status.value}, type: ${type.value}, lastUpdated: ${lastUpdated.toIso8601String()})';
  }
}
