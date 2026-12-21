import 'package:cloud_firestore/cloud_firestore.dart';

/// Represents the payment state of a parking booking.
enum PaymentStatus {
  pending('pending'),
  paid('paid'),
  refunded('refunded');

  /// Serialized string value stored in Firestore.
  final String value;

  const PaymentStatus(this.value);

  /// Parses a [PaymentStatus] from its string representation.
  static PaymentStatus fromString(String? value) {
    final normalized = value?.trim().toLowerCase();
    if (normalized == 'paid_demo') {
      return PaymentStatus.paid;
    }
    for (final status in PaymentStatus.values) {
      if (status.value == normalized) {
        return status;
      }
    }
    return PaymentStatus.pending;
  }
}

/// Represents the lifecycle state of a parking booking.
enum BookingStatus {
  active('active'),
  completed('completed'),
  cancelled('cancelled'),
  expired('expired');

  /// Serialized string value stored in Firestore.
  final String value;

  const BookingStatus(this.value);

  /// Parses a [BookingStatus] from its string representation.
  static BookingStatus fromString(String? value) {
    final normalized = value?.trim().toLowerCase();
    for (final status in BookingStatus.values) {
      if (status.value == normalized) {
        return status;
      }
    }
    return BookingStatus.active;
  }
}

/// Represents a parking slot reservation stored in Firestore.
class BookingModel {
  /// Unique identifier of the booking (Firestore document ID).
  final String bookingId;

  /// Identifier of the user who placed the booking.
  final String userId;

  /// Identifier of the target parking lot.
  final String lotId;

  /// Identifier of the reserved parking slot (for example, `A1`).
  final String slotId;

  /// Scheduled start timestamp of the reservation.
  final DateTime startTime;

  /// Scheduled end timestamp of the reservation.
  final DateTime endTime;

  /// Calculated total fee for the reservation.
  final double totalPrice;

  /// Current payment state of the reservation.
  final PaymentStatus paymentStatus;

  /// Current lifecycle state of the reservation.
  final BookingStatus bookingStatus;

  /// Encoded QR code payload for entry/exit gate verification.
  final String qrCode;

  /// Vehicle license plate number associated with the booking.
  final String plateNumber;

  /// Simulated or actual payment method label used for checkout.
  final String paymentMethod;

  /// ISO-4217 currency code for this booking (defaults to `'TRY'`).
  final String currency;

  /// Non-sensitive payment status metadata (for example, `'paid_demo'`).
  final String demoPaymentStatus;

  /// Last 4 digits (or all entered digits if fewer than 4) of a demo card.
  /// Full card numbers, expiry dates, and CVV codes are never stored.
  final String cardLast4;

  /// Optional trimmed cardholder name supplied during demo checkout.
  final String cardholderName;

  /// Timestamp when the booking record was created.
  final DateTime createdAt;

  /// Whether the booking owner hid/archived this terminal booking from their
  /// personal `My Bookings` history without deleting the underlying record.
  final bool hiddenByUser;

  /// Optional timestamp recorded when the user hid/archived this booking.
  final DateTime? hiddenAt;

  /// Optional short personal note attached by the booking owner (max 120 chars).
  final String userNote;

  /// Creates a [BookingModel] instance.
  const BookingModel({
    required this.bookingId,
    required this.userId,
    required this.lotId,
    required this.slotId,
    required this.startTime,
    required this.endTime,
    required this.totalPrice,
    required this.paymentStatus,
    required this.bookingStatus,
    required this.qrCode,
    this.plateNumber = '',
    this.paymentMethod = '',
    this.currency = 'TRY',
    this.demoPaymentStatus = '',
    this.cardLast4 = '',
    this.cardholderName = '',
    required this.createdAt,
    this.hiddenByUser = false,
    this.hiddenAt,
    this.userNote = '',
  });

  /// Whether this booking carries non-sensitive demo card payment metadata.
  bool get hasDemoPaymentMetadata =>
      paymentMethod.trim().toLowerCase() == 'mock_card' ||
      demoPaymentStatus.trim().toLowerCase() == 'paid_demo' ||
      cardLast4.trim().isNotEmpty;

  /// Creates a [BookingModel] from a Firestore document snapshot.
  factory BookingModel.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    return BookingModel.fromMap(
      doc.data() ?? const <String, dynamic>{},
      bookingId: doc.id,
    );
  }

  /// Creates a [BookingModel] from a key-value map.
  factory BookingModel.fromMap(
    Map<String, dynamic> map, {
    String? bookingId,
  }) {
    final resolvedBookingId = (bookingId != null && bookingId.isNotEmpty)
        ? bookingId
        : (map['bookingId']?.toString() ?? map['booking_id']?.toString() ?? '');

    final resolvedCurrency = (map['currency']?.toString() ?? '').trim();
    final rawDemoStatus =
        (map['payment_status'] ?? map['demoPaymentStatus'])?.toString().trim() ??
            '';
    final rawLast4 =
        (map['card_last4'] ?? map['cardLast4'])?.toString().trim() ?? '';
    final sanitizedLast4 = rawLast4.replaceAll(RegExp(r'[^0-9]'), '');
    final clampedLast4 = sanitizedLast4.length > 4
        ? sanitizedLast4.substring(sanitizedLast4.length - 4)
        : sanitizedLast4;
    final rawCardholder =
        (map['cardholder_name'] ?? map['cardholderName'])?.toString().trim() ??
            '';

    return BookingModel(
      bookingId: resolvedBookingId,
      userId: map['userId']?.toString() ?? map['user_id']?.toString() ?? '',
      lotId: map['lotId']?.toString() ?? map['lot_id']?.toString() ?? '',
      slotId: map['slotId']?.toString() ?? map['slot_id']?.toString() ?? '',
      startTime: _parseDateTime(map['startTime'] ?? map['start_time']),
      endTime: _parseDateTime(map['endTime'] ?? map['end_time']),
      totalPrice: _parseDouble(map['totalPrice'] ?? map['total_price']),
      paymentStatus: PaymentStatus.fromString(
        (map['paymentStatus'] ?? map['payment_status'])?.toString(),
      ),
      bookingStatus: BookingStatus.fromString(
        (map['bookingStatus'] ?? map['booking_status'])?.toString(),
      ),
      qrCode: map['qrCode']?.toString() ?? map['qr_code']?.toString() ?? '',
      plateNumber: map['plateNumber']?.toString() ??
          map['plate_number']?.toString() ??
          map['licensePlate']?.toString() ??
          '',
      paymentMethod: map['paymentMethod']?.toString() ??
          map['payment_method']?.toString() ??
          '',
      currency: resolvedCurrency.isNotEmpty ? resolvedCurrency : 'TRY',
      demoPaymentStatus: rawDemoStatus,
      cardLast4: clampedLast4,
      cardholderName: rawCardholder,
      createdAt: _parseDateTime(map['createdAt'] ?? map['created_at']),
      hiddenByUser: map['hiddenByUser'] == true,
      hiddenAt: _parseNullableDateTime(map['hiddenAt']),
      userNote: (map['userNote']?.toString() ?? '').trim(),
    );
  }

  /// Serializes this model to a Firestore-compatible map using [Timestamp] dates.
  ///
  /// Only non-sensitive demo payment metadata (`currency`, `payment_method`,
  /// `payment_status`, `card_last4`, optional `cardholder_name`) is ever
  /// serialized; full card numbers, expiry dates, and CVV codes are excluded.
  Map<String, dynamic> toMap() {
    final normalizedCurrency = currency.trim().isNotEmpty ? currency.trim() : 'TRY';
    final normalizedMethod = paymentMethod.trim();
    final normalizedDemoStatus = demoPaymentStatus.trim();
    final normalizedLast4 = cardLast4.trim();
    final normalizedCardholder = cardholderName.trim();
    return <String, dynamic>{
      'bookingId': bookingId,
      'userId': userId,
      'lotId': lotId,
      'slotId': slotId,
      'startTime': Timestamp.fromDate(startTime.toUtc()),
      'endTime': Timestamp.fromDate(endTime.toUtc()),
      'totalPrice': totalPrice,
      'currency': normalizedCurrency,
      'paymentStatus': paymentStatus.value,
      'bookingStatus': bookingStatus.value,
      'qrCode': qrCode,
      'plateNumber': plateNumber,
      'paymentMethod': normalizedMethod,
      if (normalizedMethod.isNotEmpty) 'payment_method': normalizedMethod,
      if (normalizedDemoStatus.isNotEmpty)
        'payment_status': normalizedDemoStatus,
      if (normalizedLast4.isNotEmpty) 'card_last4': normalizedLast4,
      if (normalizedCardholder.isNotEmpty)
        'cardholder_name': normalizedCardholder,
      'createdAt': Timestamp.fromDate(createdAt.toUtc()),
      'hiddenByUser': hiddenByUser,
      if (hiddenAt != null) 'hiddenAt': Timestamp.fromDate(hiddenAt!.toUtc()),
      if (userNote.isNotEmpty) 'userNote': userNote,
    };
  }

  /// Whether this booking is in a terminal state (`completed`, `cancelled`, or `expired`).
  bool get isTerminal => bookingStatus != BookingStatus.active;

  /// Returns a copy of this [BookingModel] with updated fields.
  BookingModel copyWith({
    String? bookingId,
    String? userId,
    String? lotId,
    String? slotId,
    DateTime? startTime,
    DateTime? endTime,
    double? totalPrice,
    PaymentStatus? paymentStatus,
    BookingStatus? bookingStatus,
    String? qrCode,
    String? plateNumber,
    String? paymentMethod,
    String? currency,
    String? demoPaymentStatus,
    String? cardLast4,
    String? cardholderName,
    DateTime? createdAt,
    bool? hiddenByUser,
    DateTime? hiddenAt,
    bool clearHiddenAt = false,
    String? userNote,
  }) {
    return BookingModel(
      bookingId: bookingId ?? this.bookingId,
      userId: userId ?? this.userId,
      lotId: lotId ?? this.lotId,
      slotId: slotId ?? this.slotId,
      startTime: startTime ?? this.startTime,
      endTime: endTime ?? this.endTime,
      totalPrice: totalPrice ?? this.totalPrice,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      bookingStatus: bookingStatus ?? this.bookingStatus,
      qrCode: qrCode ?? this.qrCode,
      plateNumber: plateNumber ?? this.plateNumber,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      currency: currency ?? this.currency,
      demoPaymentStatus: demoPaymentStatus ?? this.demoPaymentStatus,
      cardLast4: cardLast4 ?? this.cardLast4,
      cardholderName: cardholderName ?? this.cardholderName,
      createdAt: createdAt ?? this.createdAt,
      hiddenByUser: hiddenByUser ?? this.hiddenByUser,
      hiddenAt: clearHiddenAt ? null : (hiddenAt ?? this.hiddenAt),
      userNote: userNote ?? this.userNote,
    );
  }

  /// Returns `true` when this booking is still active past [startTime] + [gracePeriod].
  bool isGracePeriodExpired({
    Duration gracePeriod = const Duration(minutes: 15),
    DateTime? referenceTime,
  }) {
    if (bookingStatus != BookingStatus.active) {
      return false;
    }
    final now = (referenceTime ?? DateTime.now()).toUtc();
    return now.isAfter(startTime.toUtc().add(gracePeriod));
  }

  static double _parseDouble(dynamic value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? 0.0;
    return 0.0;
  }

  static DateTime _parseDateTime(dynamic value) {
    return _parseNullableDateTime(value) ?? DateTime.now().toUtc();
  }

  static DateTime? _parseNullableDateTime(dynamic value) {
    if (value == null) return null;
    if (value is DateTime) return value.toUtc();
    if (value is Timestamp) return value.toDate().toUtc();
    if (value is int) {
      return DateTime.fromMillisecondsSinceEpoch(value, isUtc: true);
    }
    if (value is String) {
      final parsed = DateTime.tryParse(value);
      if (parsed != null) return parsed.toUtc();
    }
    return null;
  }

  @override
  String toString() {
    return 'BookingModel(bookingId: $bookingId, lotId: $lotId, slotId: $slotId, bookingStatus: ${bookingStatus.value}, paymentStatus: ${paymentStatus.value})';
  }
}
