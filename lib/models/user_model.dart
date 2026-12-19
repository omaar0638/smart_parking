import 'package:cloud_firestore/cloud_firestore.dart';

/// Represents the access role assigned to a registered user.
enum UserRole {
  driver('driver'),
  admin('admin');

  /// Serialized string value stored in Firestore.
  final String value;

  const UserRole(this.value);

  /// Parses a [UserRole] from its string representation.
  static UserRole fromString(String? value) {
    final normalized = value?.trim().toLowerCase();
    for (final role in UserRole.values) {
      if (role.value == normalized) {
        return role;
      }
    }
    return UserRole.driver;
  }
}

/// Represents a registered user profile stored in the Firestore `users` collection.
class UserModel {
  /// Firebase Authentication user identifier.
  final String uid;

  /// Full display name of the user.
  final String fullName;

  /// Email address associated with the account.
  final String email;

  /// Contact phone number.
  final String phone;

  /// Registered vehicle license plate number.
  final String plateNumber;

  /// Application role (`driver` or `admin`).
  final UserRole role;

  /// Optional Firebase Cloud Messaging device token for push notifications.
  final String? fcmToken;

  /// Optional profile photo URL (for example, from Google Sign-In).
  final String? photoUrl;

  /// Whether the user session is currently marked online in Firestore presence.
  final bool isOnline;

  /// Optional UTC timestamp of the user's latest activity heartbeat.
  final DateTime? lastActiveAt;

  /// Raw Firestore directory role (`owner`, `user`, or `guest`).
  final String? directoryRole;

  /// Timestamp when the user profile was created.
  final DateTime createdAt;

  /// Creates a [UserModel] instance.
  const UserModel({
    required this.uid,
    required this.fullName,
    required this.email,
    required this.phone,
    required this.plateNumber,
    this.role = UserRole.driver,
    this.fcmToken,
    this.photoUrl,
    this.isOnline = false,
    this.lastActiveAt,
    this.directoryRole,
    required this.createdAt,
  });

  /// Convenience alias matching the Firestore `displayName` directory field.
  String get displayName => fullName;

  /// Creates a [UserModel] from a Firestore document snapshot.
  factory UserModel.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    return UserModel.fromMap(
      doc.data() ?? const <String, dynamic>{},
      uid: doc.id,
    );
  }

  /// Creates a [UserModel] from a key-value map.
  factory UserModel.fromMap(
    Map<String, dynamic> map, {
    String? uid,
  }) {
    final resolvedUid = (uid != null && uid.isNotEmpty)
        ? uid
        : (map['uid']?.toString() ?? '');
    final rawRole = map['role']?.toString().trim();

    return UserModel(
      uid: resolvedUid,
      fullName: map['fullName']?.toString() ??
          map['full_name']?.toString() ??
          map['displayName']?.toString() ??
          '',
      email: map['email']?.toString() ?? '',
      phone: map['phone']?.toString() ?? '',
      plateNumber: map['plateNumber']?.toString() ??
          map['plate_number']?.toString() ??
          '',
      role: UserRole.fromString(rawRole),
      fcmToken: (map['fcmToken'] ?? map['fcm_token'])?.toString(),
      photoUrl: (map['photoUrl'] ?? map['photo_url'])?.toString(),
      isOnline: map['isOnline'] == true,
      lastActiveAt:
          _parseNullableDateTime(map['lastActiveAt'] ?? map['last_active_at']),
      directoryRole: (rawRole != null && rawRole.isNotEmpty) ? rawRole : null,
      createdAt: _parseDateTime(map['createdAt'] ?? map['created_at']),
    );
  }

  /// Serializes this model to a Firestore-compatible map.
  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'uid': uid,
      'displayName': fullName,
      'fullName': fullName,
      'email': email,
      'phone': phone,
      'plateNumber': plateNumber,
      'role': directoryRole ?? role.value,
      'fcmToken': fcmToken,
      if (photoUrl != null) 'photoUrl': photoUrl,
      'isOnline': isOnline,
      if (lastActiveAt != null)
        'lastActiveAt': Timestamp.fromDate(lastActiveAt!.toUtc()),
      'createdAt': Timestamp.fromDate(createdAt.toUtc()),
    };
  }

  /// Returns a copy of this [UserModel] with updated fields.
  UserModel copyWith({
    String? uid,
    String? fullName,
    String? email,
    String? phone,
    String? plateNumber,
    UserRole? role,
    String? fcmToken,
    String? photoUrl,
    bool? isOnline,
    DateTime? lastActiveAt,
    String? directoryRole,
    DateTime? createdAt,
  }) {
    return UserModel(
      uid: uid ?? this.uid,
      fullName: fullName ?? this.fullName,
      email: email ?? this.email,
      phone: phone ?? this.phone,
      plateNumber: plateNumber ?? this.plateNumber,
      role: role ?? this.role,
      fcmToken: fcmToken ?? this.fcmToken,
      photoUrl: photoUrl ?? this.photoUrl,
      isOnline: isOnline ?? this.isOnline,
      lastActiveAt: lastActiveAt ?? this.lastActiveAt,
      directoryRole: directoryRole ?? this.directoryRole,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  static DateTime? _parseNullableDateTime(dynamic value) {
    if (value == null) return null;
    if (value is DateTime) return value.toUtc();
    if (value is Timestamp) return value.toDate().toUtc();
    if (value is int) {
      return DateTime.fromMillisecondsSinceEpoch(value, isUtc: true);
    }
    if (value is String) {
      return DateTime.tryParse(value)?.toUtc();
    }
    return null;
  }

  static DateTime _parseDateTime(dynamic value) {
    return _parseNullableDateTime(value) ?? DateTime.now().toUtc();
  }

  @override
  String toString() {
    return 'UserModel(uid: $uid, fullName: $fullName, role: ${role.value}, plateNumber: $plateNumber)';
  }
}
