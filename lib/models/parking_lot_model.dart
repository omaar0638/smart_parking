import 'package:cloud_firestore/cloud_firestore.dart';

/// Represents a parking lot facility managed by the Smart Parking Management System.
class ParkingLotModel {
  /// Unique identifier of the parking lot (Firestore document ID).
  final String id;

  /// Human-readable name of the parking lot.
  final String name;

  /// Street address of the parking lot.
  final String address;

  /// Geographic latitude coordinate.
  final double lat;

  /// Geographic longitude coordinate.
  final double lng;

  /// Hourly parking fee in the system currency.
  final double pricePerHour;

  /// Total capacity of parking slots in this lot.
  final int totalSlots;

  /// Current number of available parking slots in this lot.
  final int availableSlots;

  /// Whether this parking lot is currently active and open for bookings.
  final bool isActive;

  /// Creates a [ParkingLotModel] instance.
  const ParkingLotModel({
    required this.id,
    required this.name,
    required this.address,
    required this.lat,
    required this.lng,
    required this.pricePerHour,
    required this.totalSlots,
    required this.availableSlots,
    this.isActive = true,
  });

  /// Creates a [ParkingLotModel] from a Firestore document snapshot.
  factory ParkingLotModel.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    return ParkingLotModel.fromMap(
      doc.data() ?? const <String, dynamic>{},
      id: doc.id,
    );
  }

  /// Creates a [ParkingLotModel] from a key-value map.
  factory ParkingLotModel.fromMap(
    Map<String, dynamic> map, {
    String? id,
  }) {
    final resolvedId = (id != null && id.isNotEmpty)
        ? id
        : (map['id']?.toString() ?? '');

    return ParkingLotModel(
      id: resolvedId,
      name: map['name']?.toString() ?? '',
      address: map['address']?.toString() ?? '',
      lat: _parseDouble(map['lat'] ?? map['latitude']),
      lng: _parseDouble(map['lng'] ?? map['longitude']),
      pricePerHour: _parseDouble(map['pricePerHour'] ?? map['price_per_hour']),
      totalSlots: _parseInt(map['totalSlots'] ?? map['total_slots']),
      availableSlots: _parseInt(
        map['availableSlots'] ?? map['available_slots'],
      ),
      isActive: _parseBool(map['isActive'] ?? map['is_active'], fallback: true),
    );
  }

  /// Serializes this model to a Firestore-compatible map.
  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'id': id,
      'name': name,
      'address': address,
      'lat': lat,
      'lng': lng,
      'pricePerHour': pricePerHour,
      'totalSlots': totalSlots,
      'availableSlots': availableSlots,
      'isActive': isActive,
    };
  }

  /// Returns a copy of this [ParkingLotModel] with updated fields.
  ParkingLotModel copyWith({
    String? id,
    String? name,
    String? address,
    double? lat,
    double? lng,
    double? pricePerHour,
    int? totalSlots,
    int? availableSlots,
    bool? isActive,
  }) {
    return ParkingLotModel(
      id: id ?? this.id,
      name: name ?? this.name,
      address: address ?? this.address,
      lat: lat ?? this.lat,
      lng: lng ?? this.lng,
      pricePerHour: pricePerHour ?? this.pricePerHour,
      totalSlots: totalSlots ?? this.totalSlots,
      availableSlots: availableSlots ?? this.availableSlots,
      isActive: isActive ?? this.isActive,
    );
  }

  static double _parseDouble(dynamic value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? 0.0;
    return 0.0;
  }

  static int _parseInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }

  static bool _parseBool(dynamic value, {required bool fallback}) {
    if (value is bool) return value;
    if (value is String) {
      if (value.toLowerCase() == 'true') return true;
      if (value.toLowerCase() == 'false') return false;
    }
    return fallback;
  }

  @override
  String toString() {
    return 'ParkingLotModel(id: $id, name: $name, availableSlots: $availableSlots/$totalSlots, isActive: $isActive)';
  }
}
