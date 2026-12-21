import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart' hide Query, Transaction;
import 'package:flutter/foundation.dart';

import '../models/booking_model.dart';
import '../models/parking_lot_model.dart';
import '../models/parking_slot_model.dart';
import '../models/user_model.dart';
import 'parking_service.dart';

/// Manages parking slot reservations using Firestore Transactions to prevent
/// double-booking, synchronized with Firebase Realtime Database live slot states.
class BookingService {
  /// Firestore collection storing booking documents.
  static const String bookingsCollection = 'bookings';

  /// Firestore collection storing parking lot metadata and slot counts.
  static const String parkingLotsCollection = 'parking_lots';

  /// Firestore collection storing per-slot lock documents (`{lotId}_{slotId}`)
  /// for atomic double-booking prevention inside Firestore Transactions.
  static const String slotLocksCollection = 'slot_locks';

  /// Firebase Realtime Database root node storing live slot statuses.
  static const String liveSlotsPath = 'live_slots';

  /// Regional Firebase Realtime Database URL (europe-west1).
  static const String databaseUrl =
      'https://smart-parking-c3d1b-default-rtdb.europe-west1.firebasedatabase.app';

  /// Default arrival grace period before an unused active booking expires.
  static const Duration gracePeriod = Duration(minutes: 15);

  /// Maximum allowed length for a user's personal note on a past booking.
  static const int maxUserNoteLength = 120;

  /// Normalizes and caps a personal note attached to a terminal booking.
  static String sanitizeUserNote(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[\x00-\x1F\x7F]+'), ' ').trim();
    if (cleaned.length <= maxUserNoteLength) {
      return cleaned;
    }
    return cleaned.substring(0, maxUserNoteLength).trimRight();
  }

  final FirebaseFirestore? _injectedFirestore;
  final FirebaseDatabase? _injectedDatabase;

  /// Creates a [BookingService] with optional dependency overrides for testing.
  BookingService({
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

  /// Creates a new booking inside a Firestore Transaction to prevent double-booking
  /// and updates the slot status in Realtime Database to `reserved`.
  Future<BookingModel> createBooking({
    required String userId,
    required String lotId,
    required String slotId,
    required DateTime startTime,
    required DateTime endTime,
    double? totalPrice,
    double? pricePerHour,
    PaymentStatus paymentStatus = PaymentStatus.pending,
    String plateNumber = '',
    String paymentMethod = '',
    String currency = 'TRY',
    String demoPaymentStatus = '',
    String cardLast4 = '',
    String cardholderName = '',
  }) async {
    final normalizedLotId = ParkingService.normalizeLotId(lotId);
    final normalizedSlotId = ParkingSlotModel.normalizeSlotId(slotId);
    final normalizedPlate = plateNumber.trim().toUpperCase();
    final normalizedPaymentMethod = paymentMethod.trim();
    final normalizedCurrency =
        currency.trim().isNotEmpty ? currency.trim() : 'TRY';
    final normalizedDemoStatus = demoPaymentStatus.trim();
    final rawLast4Digits = cardLast4.replaceAll(RegExp(r'[^0-9]'), '');
    final normalizedLast4 = rawLast4Digits.length > 4
        ? rawLast4Digits.substring(rawLast4Digits.length - 4)
        : rawLast4Digits;
    final normalizedCardholder = cardholderName.trim();
    final startUtc = startTime.toUtc();
    final endUtc = endTime.toUtc();
    if (normalizedLotId.isEmpty || normalizedSlotId.isEmpty) {
      throw ArgumentError('Lot ID and Slot ID must not be empty.');
    }
    if (!endUtc.isAfter(startUtc)) {
      throw ArgumentError.value(
        endTime,
        'endTime',
        'Booking end time must be after start time.',
      );
    }
    if (totalPrice != null && (!totalPrice.isFinite || totalPrice < 0)) {
      throw ArgumentError.value(
        totalPrice,
        'totalPrice',
        'Total price must be a non-negative finite amount.',
      );
    }

    await _ensureRtdbSlotIsAvailable(
      lotId: normalizedLotId,
      slotId: normalizedSlotId,
    );
    await _ensureNoOverlappingActiveBookings(
      lotId: normalizedLotId,
      slotId: normalizedSlotId,
      startUtc: startUtc,
      endUtc: endUtc,
    );

    final createdBooking = await _firestore.runTransaction<BookingModel>(
      (transaction) async {
        final lockRef = _firestore
            .collection(slotLocksCollection)
            .doc(_lockDocId(normalizedLotId, normalizedSlotId));
        final lockSnap = await transaction.get(lockRef);

        DocumentSnapshot<Map<String, dynamic>>? lockedBookingSnap;
        if (lockSnap.exists && lockSnap.data() != null) {
          final lockData = lockSnap.data()!;
          final lockOwnerId = lockData['userId']?.toString();
          final activeBookingId = lockData['activeBookingId']?.toString();
          // Only read the referenced booking doc when owned by the current user
          // so non-owner drivers do not hit Firestore `permission-denied` under
          // strict per-user booking read rules. Other users' active conflicts
          // are validated directly from `slot_locks` below.
          if (lockOwnerId == userId &&
              activeBookingId != null &&
              activeBookingId.isNotEmpty) {
            lockedBookingSnap = await transaction.get(
              _firestore.collection(bookingsCollection).doc(activeBookingId),
            );
          }
        }

        final lotRef =
            _firestore.collection(parkingLotsCollection).doc(normalizedLotId);
        final lotSnap = await transaction.get(lotRef);

        _validateLockConflict(
          lotId: normalizedLotId,
          slotId: normalizedSlotId,
          startUtc: startUtc,
          endUtc: endUtc,
          lockSnap: lockSnap,
          lockedBookingSnap: lockedBookingSnap,
        );

        var resolvedPricePerHour = pricePerHour ?? 0.0;
        var currentAvailableSlots = 0;
        final hasLotDoc = lotSnap.exists && lotSnap.data() != null;
        if (hasLotDoc) {
          final lot = ParkingLotModel.fromFirestore(lotSnap);
          if (!lot.isActive) {
            throw StateError('Parking lot $normalizedLotId is currently inactive.');
          }
          if (lot.availableSlots <= 0) {
            throw StateError(
              'Parking lot $normalizedLotId has no remaining available slots.',
            );
          }
          currentAvailableSlots = lot.availableSlots;
          resolvedPricePerHour = pricePerHour ?? lot.pricePerHour;
        }

        final resolvedTotalPrice = totalPrice ??
            _calculatePrice(
              startUtc: startUtc,
              endUtc: endUtc,
              pricePerHour: resolvedPricePerHour,
            );

        final bookingRef = _firestore.collection(bookingsCollection).doc();
        final createdAt = DateTime.now().toUtc();
        final qrCode = _buildQrPayload(
          bookingId: bookingRef.id,
          lotId: normalizedLotId,
          slotId: normalizedSlotId,
          startUtc: startUtc,
        );

        final booking = BookingModel(
          bookingId: bookingRef.id,
          userId: userId,
          lotId: normalizedLotId,
          slotId: normalizedSlotId,
          startTime: startUtc,
          endTime: endUtc,
          totalPrice: resolvedTotalPrice,
          paymentStatus: paymentStatus,
          bookingStatus: BookingStatus.active,
          qrCode: qrCode,
          plateNumber: normalizedPlate,
          paymentMethod: normalizedPaymentMethod,
          currency: normalizedCurrency,
          demoPaymentStatus: normalizedDemoStatus,
          cardLast4: normalizedLast4,
          cardholderName: normalizedCardholder,
          createdAt: createdAt,
        );

        transaction.set(bookingRef, booking.toMap());
        transaction.set(lockRef, <String, dynamic>{
          'userId': userId,
          'lotId': normalizedLotId,
          'slotId': normalizedSlotId,
          'activeBookingId': booking.bookingId,
          'status': BookingStatus.active.value,
          'startTime': Timestamp.fromDate(startUtc),
          'endTime': Timestamp.fromDate(endUtc),
          'updatedAt': FieldValue.serverTimestamp(),
        });

        if (hasLotDoc) {
          transaction.update(lotRef, <String, dynamic>{
            'availableSlots': currentAvailableSlots - 1,
          });
        }

        return booking;
      },
    );

    try {
      await _setSlotStatusInRtdb(
        lotId: normalizedLotId,
        slotId: normalizedSlotId,
        status: SlotStatus.reserved,
        plateNumber: createdBooking.plateNumber,
        bookingId: createdBooking.bookingId,
        reservedBy: createdBooking.userId,
        currency: createdBooking.currency,
        paymentMethod: createdBooking.paymentMethod,
        demoPaymentStatus: createdBooking.demoPaymentStatus,
        cardLast4: createdBooking.cardLast4,
        cardholderName: createdBooking.cardholderName,
      );
    } catch (_) {
      // Compensate Firestore so an orphaned active booking/lock is not left behind.
      try {
        await cancelBooking(createdBooking.bookingId);
      } catch (_) {
        // Original RTDB error is rethrown below for caller handling.
      }
      rethrow;
    }

    return createdBooking;
  }

  /// Cancels an active booking atomically and resets the slot in Realtime
  /// Database back to `available` if it is currently marked `reserved`.
  Future<BookingModel> cancelBooking(String bookingId) async {
    final cancelledBooking = await _firestore.runTransaction<BookingModel>(
      (transaction) async {
        final bookingRef =
            _firestore.collection(bookingsCollection).doc(bookingId);
        final bookingSnap = await transaction.get(bookingRef);
        if (!bookingSnap.exists || bookingSnap.data() == null) {
          throw StateError('Booking $bookingId was not found.');
        }

        final current = BookingModel.fromFirestore(bookingSnap);
        if (current.bookingStatus != BookingStatus.active) {
          throw StateError(
            'Only active bookings can be cancelled (current status: ${current.bookingStatus.value}).',
          );
        }

        final lockRef = _firestore
            .collection(slotLocksCollection)
            .doc(_lockDocId(current.lotId, current.slotId));
        final lockSnap = await transaction.get(lockRef);

        final lotRef =
            _firestore.collection(parkingLotsCollection).doc(current.lotId);
        final lotSnap = await transaction.get(lotRef);

        final updatedPaymentStatus = current.paymentStatus == PaymentStatus.paid
            ? PaymentStatus.refunded
            : current.paymentStatus;

        final updatedBooking = current.copyWith(
          bookingStatus: BookingStatus.cancelled,
          paymentStatus: updatedPaymentStatus,
        );

        transaction.update(bookingRef, <String, dynamic>{
          'bookingStatus': BookingStatus.cancelled.value,
          'paymentStatus': updatedPaymentStatus.value,
        });

        if (lockSnap.exists) {
          _releaseLockInTransaction(
            transaction: transaction,
            lockRef: lockRef,
            lockSnap: lockSnap,
            bookingId: bookingId,
            targetStatus: BookingStatus.cancelled,
          );
        }

        _incrementLotAvailableSlotsInTransaction(
          transaction: transaction,
          lotRef: lotRef,
          lotSnap: lotSnap,
        );

        return updatedBooking;
      },
    );

    await _releaseRtdbSlotIfReserved(
      lotId: cancelledBooking.lotId,
      slotId: cancelledBooking.slotId,
    );

    return cancelledBooking;
  }

  /// Modifies an active booking's time window and/or assigned slot inside a
  /// Firestore Transaction and updates Realtime Database slot states accordingly.
  Future<BookingModel> modifyBooking({
    required String bookingId,
    DateTime? newStartTime,
    DateTime? newEndTime,
    String? newSlotId,
    double? newTotalPrice,
  }) async {
    final existing = await getBookingById(bookingId);
    if (existing == null) {
      throw StateError('Booking $bookingId was not found.');
    }
    if (existing.bookingStatus != BookingStatus.active) {
      throw StateError(
        'Only active bookings can be modified (current status: ${existing.bookingStatus.value}).',
      );
    }

    final targetSlotId = (newSlotId != null && newSlotId.trim().isNotEmpty)
        ? newSlotId.trim().toUpperCase()
        : existing.slotId.trim().toUpperCase();
    final targetStart = (newStartTime ?? existing.startTime).toUtc();
    final targetEnd = (newEndTime ?? existing.endTime).toUtc();
    if (!targetEnd.isAfter(targetStart)) {
      throw ArgumentError.value(
        newEndTime,
        'newEndTime',
        'Modified end time must be after start time.',
      );
    }
    if (newTotalPrice != null &&
        (!newTotalPrice.isFinite || newTotalPrice < 0)) {
      throw ArgumentError.value(
        newTotalPrice,
        'newTotalPrice',
        'Updated total price must be a non-negative finite amount.',
      );
    }

    final isSlotChanging = targetSlotId != existing.slotId.trim().toUpperCase();
    if (isSlotChanging) {
      await _ensureRtdbSlotIsAvailable(
        lotId: existing.lotId,
        slotId: targetSlotId,
      );
    }
    // Check overlap even when keeping the same slot (e.g., extending endTime).
    await _ensureNoOverlappingActiveBookings(
      lotId: existing.lotId,
      slotId: targetSlotId,
      startUtc: targetStart,
      endUtc: targetEnd,
      excludeBookingId: bookingId,
    );

    final updatedBooking = await _firestore.runTransaction<BookingModel>(
      (transaction) async {
        final bookingRef =
            _firestore.collection(bookingsCollection).doc(bookingId);
        final bookingSnap = await transaction.get(bookingRef);
        if (!bookingSnap.exists || bookingSnap.data() == null) {
          throw StateError('Booking $bookingId was not found.');
        }

        final latest = BookingModel.fromFirestore(bookingSnap);
        if (latest.bookingStatus != BookingStatus.active) {
          throw StateError(
            'Booking $bookingId is no longer active and cannot be modified.',
          );
        }

        final oldLockRef = _firestore
            .collection(slotLocksCollection)
            .doc(_lockDocId(latest.lotId, latest.slotId));
        final oldLockSnap = await transaction.get(oldLockRef);

        DocumentReference<Map<String, dynamic>>? newLockRef;
        DocumentSnapshot<Map<String, dynamic>>? newLockSnap;
        DocumentSnapshot<Map<String, dynamic>>? conflictingBookingSnap;

        if (targetSlotId != latest.slotId) {
          newLockRef = _firestore
              .collection(slotLocksCollection)
              .doc(_lockDocId(latest.lotId, targetSlotId));
          newLockSnap = await transaction.get(newLockRef);

          if (newLockSnap.exists && newLockSnap.data() != null) {
            final newLockData = newLockSnap.data()!;
            final lockOwnerId = newLockData['userId']?.toString();
            final activeId = newLockData['activeBookingId']?.toString();
            if (lockOwnerId == latest.userId &&
                activeId != null &&
                activeId.isNotEmpty &&
                activeId != bookingId) {
              conflictingBookingSnap = await transaction.get(
                _firestore.collection(bookingsCollection).doc(activeId),
              );
            }
          }
        }

        final lotRef =
            _firestore.collection(parkingLotsCollection).doc(latest.lotId);
        final lotSnap = await transaction.get(lotRef);

        if (newLockSnap != null) {
          _validateLockConflict(
            lotId: latest.lotId,
            slotId: targetSlotId,
            startUtc: targetStart,
            endUtc: targetEnd,
            lockSnap: newLockSnap,
            lockedBookingSnap: conflictingBookingSnap,
            excludeBookingId: bookingId,
          );
        }

        double resolvedPrice = latest.totalPrice;
        if (newTotalPrice != null) {
          resolvedPrice = newTotalPrice;
        } else if ((newStartTime != null || newEndTime != null) &&
            lotSnap.exists &&
            lotSnap.data() != null) {
          final lot = ParkingLotModel.fromFirestore(lotSnap);
          resolvedPrice = _calculatePrice(
            startUtc: targetStart,
            endUtc: targetEnd,
            pricePerHour: lot.pricePerHour,
          );
        }

        final updatedQrCode = _buildQrPayload(
          bookingId: bookingId,
          lotId: latest.lotId,
          slotId: targetSlotId,
          startUtc: targetStart,
        );

        final modified = latest.copyWith(
          slotId: targetSlotId,
          startTime: targetStart,
          endTime: targetEnd,
          totalPrice: resolvedPrice,
          qrCode: updatedQrCode,
        );

        transaction.update(bookingRef, <String, dynamic>{
          'slotId': targetSlotId,
          'startTime': Timestamp.fromDate(targetStart),
          'endTime': Timestamp.fromDate(targetEnd),
          'totalPrice': resolvedPrice,
          'qrCode': updatedQrCode,
        });

        if (targetSlotId != latest.slotId) {
          if (oldLockSnap.exists &&
              oldLockSnap.data()?['activeBookingId']?.toString() == bookingId) {
            transaction.update(oldLockRef, <String, dynamic>{
              'status': BookingStatus.cancelled.value,
              'activeBookingId': null,
              'updatedAt': FieldValue.serverTimestamp(),
            });
          }
          transaction.set(newLockRef!, <String, dynamic>{
            'userId': latest.userId,
            'lotId': latest.lotId,
            'slotId': targetSlotId,
            'activeBookingId': bookingId,
            'status': BookingStatus.active.value,
            'startTime': Timestamp.fromDate(targetStart),
            'endTime': Timestamp.fromDate(targetEnd),
            'updatedAt': FieldValue.serverTimestamp(),
          });
        } else {
          transaction.set(oldLockRef, <String, dynamic>{
            'userId': latest.userId,
            'lotId': latest.lotId,
            'slotId': targetSlotId,
            'activeBookingId': bookingId,
            'status': BookingStatus.active.value,
            'startTime': Timestamp.fromDate(targetStart),
            'endTime': Timestamp.fromDate(targetEnd),
            'updatedAt': FieldValue.serverTimestamp(),
          });
        }

        return modified;
      },
    );

    if (isSlotChanging) {
      await _releaseRtdbSlotIfReserved(
        lotId: existing.lotId,
        slotId: existing.slotId,
      );
      await _setSlotStatusInRtdb(
        lotId: existing.lotId,
        slotId: targetSlotId,
        status: SlotStatus.reserved,
        plateNumber: updatedBooking.plateNumber,
        bookingId: updatedBooking.bookingId,
        reservedBy: updatedBooking.userId,
      );
    }

    return updatedBooking;
  }

  /// Completes an active booking (for example, on driver exit) and frees the slot.
  Future<void> completeBooking(String bookingId) async {
    final completed = await _firestore.runTransaction<BookingModel>(
      (transaction) async {
        final bookingRef =
            _firestore.collection(bookingsCollection).doc(bookingId);
        final bookingSnap = await transaction.get(bookingRef);
        if (!bookingSnap.exists || bookingSnap.data() == null) {
          throw StateError('Booking $bookingId was not found.');
        }

        final current = BookingModel.fromFirestore(bookingSnap);
        if (current.bookingStatus != BookingStatus.active) {
          throw StateError(
            'Only active bookings can be completed (current status: ${current.bookingStatus.value}).',
          );
        }

        final lockRef = _firestore
            .collection(slotLocksCollection)
            .doc(_lockDocId(current.lotId, current.slotId));
        final lockSnap = await transaction.get(lockRef);

        final lotRef =
            _firestore.collection(parkingLotsCollection).doc(current.lotId);
        final lotSnap = await transaction.get(lotRef);

        final nextPaymentStatus =
            current.paymentStatus == PaymentStatus.refunded
                ? PaymentStatus.refunded
                : PaymentStatus.paid;

        transaction.update(bookingRef, <String, dynamic>{
          'bookingStatus': BookingStatus.completed.value,
          'paymentStatus': nextPaymentStatus.value,
        });

        if (lockSnap.exists) {
          _releaseLockInTransaction(
            transaction: transaction,
            lockRef: lockRef,
            lockSnap: lockSnap,
            bookingId: bookingId,
            targetStatus: BookingStatus.completed,
          );
        }

        _incrementLotAvailableSlotsInTransaction(
          transaction: transaction,
          lotRef: lotRef,
          lotSnap: lotSnap,
        );

        return current.copyWith(
          bookingStatus: BookingStatus.completed,
          paymentStatus: nextPaymentStatus,
        );
      },
    );

    await _forceReleaseRtdbSlot(
      lotId: completed.lotId,
      slotId: completed.slotId,
    );
  }

  /// Returns `true` when [booking] is still active after the 15-minute grace window.
  bool isGracePeriodExceeded(
    BookingModel booking, {
    Duration graceWindow = gracePeriod,
    DateTime? now,
  }) {
    return booking.isGracePeriodExpired(
      gracePeriod: graceWindow,
      referenceTime: now,
    );
  }

  /// Expires [bookingId] if its 15-minute grace period has passed and the IoT
  /// sensor does not report the slot as physically `occupied`.
  Future<bool> expireBookingIfGracePeriodPassed(
    String bookingId, {
    Duration graceWindow = gracePeriod,
  }) async {
    final booking = await getBookingById(bookingId);
    if (booking == null ||
        !isGracePeriodExceeded(booking, graceWindow: graceWindow)) {
      return false;
    }

    final slotSnap = await _database
        .ref('$liveSlotsPath/${booking.lotId}/${booking.slotId}')
        .get();
    if (slotSnap.exists && slotSnap.value is Map<dynamic, dynamic>) {
      final slot = ParkingSlotModel.fromSnapshot(slotSnap);
      if (slot.isOccupied) {
        return false;
      }
    }

    final didExpire = await _firestore.runTransaction<bool>(
      (transaction) async {
        final bookingRef =
            _firestore.collection(bookingsCollection).doc(bookingId);
        final bookingSnap = await transaction.get(bookingRef);
        if (!bookingSnap.exists || bookingSnap.data() == null) {
          return false;
        }

        final latest = BookingModel.fromFirestore(bookingSnap);
        if (!isGracePeriodExceeded(latest, graceWindow: graceWindow)) {
          return false;
        }

        final lockRef = _firestore
            .collection(slotLocksCollection)
            .doc(_lockDocId(latest.lotId, latest.slotId));
        final lockSnap = await transaction.get(lockRef);

        final lotRef =
            _firestore.collection(parkingLotsCollection).doc(latest.lotId);
        final lotSnap = await transaction.get(lotRef);

        transaction.update(bookingRef, <String, dynamic>{
          'bookingStatus': BookingStatus.expired.value,
        });

        if (lockSnap.exists) {
          _releaseLockInTransaction(
            transaction: transaction,
            lockRef: lockRef,
            lockSnap: lockSnap,
            bookingId: bookingId,
            targetStatus: BookingStatus.expired,
          );
        }

        _incrementLotAvailableSlotsInTransaction(
          transaction: transaction,
          lotRef: lotRef,
          lotSnap: lotSnap,
        );

        return true;
      },
    );

    if (didExpire) {
      await _releaseRtdbSlotIfReserved(
        lotId: booking.lotId,
        slotId: booking.slotId,
      );
    }

    return didExpire;
  }

  /// Scans active bookings (optionally scoped to [lotId] or [userId]) and
  /// expires any booking whose 15-minute grace period has elapsed.
  Future<List<String>> autoExpireOverdueBookings({
    String? lotId,
    String? userId,
    Duration graceWindow = gracePeriod,
  }) async {
    Query<Map<String, dynamic>> query = _firestore
        .collection(bookingsCollection)
        .where('bookingStatus', isEqualTo: BookingStatus.active.value);

    if (lotId != null && lotId.isNotEmpty) {
      query = query.where('lotId', isEqualTo: lotId);
    }
    if (userId != null && userId.isNotEmpty) {
      query = query.where('userId', isEqualTo: userId);
    }

    final snapshot = await query.get();
    final expiredIds = <String>[];

    for (final doc in snapshot.docs) {
      final booking = BookingModel.fromFirestore(doc);
      if (isGracePeriodExceeded(booking, graceWindow: graceWindow)) {
        final didExpire = await expireBookingIfGracePeriodPassed(
          booking.bookingId,
          graceWindow: graceWindow,
        );
        if (didExpire) {
          expiredIds.add(booking.bookingId);
        }
      }
    }

    return expiredIds;
  }

  /// Fetches a single booking document by [bookingId], or returns `null`.
  Future<BookingModel?> getBookingById(String bookingId) async {
    final doc =
        await _firestore.collection(bookingsCollection).doc(bookingId).get();
    if (!doc.exists || doc.data() == null) {
      return null;
    }
    return BookingModel.fromFirestore(doc);
  }

  /// Streams bookings belonging to [userId], ordered newest first.
  ///
  /// When [includeHidden] is `false` (default for driver `My Bookings`),
  /// terminal bookings soft-deleted by the user (`hiddenByUser == true`) are
  /// excluded without ever deleting Firestore documents.
  Stream<List<BookingModel>> streamUserBookings(
    String userId, {
    bool includeHidden = false,
  }) {
    return _firestore
        .collection(bookingsCollection)
        .where('userId', isEqualTo: userId)
        .snapshots()
        .map((snapshot) {
          final bookings = snapshot.docs
              .map(BookingModel.fromFirestore)
              .where((b) => includeHidden || !b.hiddenByUser)
              .toList();
          bookings.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return bookings;
        });
  }

  /// Soft-deletes (archives) or restores terminal bookings for the owning user
  /// by updating only `hiddenByUser` and `hiddenAt`.
  ///
  /// Never calls `.delete()` so Owner/Manager revenue KPIs and audit logs
  /// remain intact.
  Future<void> setBookingsHiddenByUser({
    required Iterable<String> bookingIds,
    required bool hidden,
    String? userId,
  }) async {
    final uniqueIds = bookingIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet();
    if (uniqueIds.isEmpty) {
      return;
    }

    final validRefs = <DocumentReference<Map<String, dynamic>>>[];
    for (final bookingId in uniqueIds) {
      final docRef = _firestore.collection(bookingsCollection).doc(bookingId);
      final snap = await docRef.get();
      if (!snap.exists || snap.data() == null) {
        continue;
      }
      final booking = BookingModel.fromFirestore(snap);
      if (userId != null && userId.isNotEmpty && booking.userId != userId) {
        throw StateError(
          'Cannot archive booking $bookingId owned by another account.',
        );
      }
      if (!booking.isTerminal) {
        throw StateError(
          'Only completed, cancelled, or expired bookings can be removed from history.',
        );
      }
      validRefs.add(docRef);
    }

    if (validRefs.isEmpty) {
      return;
    }

    const chunkSize = 400;
    for (var i = 0; i < validRefs.length; i += chunkSize) {
      final end = (i + chunkSize < validRefs.length)
          ? i + chunkSize
          : validRefs.length;
      final batch = _firestore.batch();
      for (final ref in validRefs.sublist(i, end)) {
        batch.update(ref, <String, dynamic>{
          'hiddenByUser': hidden,
          'hiddenAt': hidden ? FieldValue.serverTimestamp() : null,
        });
      }
      await batch.commit();
    }
  }

  /// Updates only the personal `userNote` field on a terminal booking,
  /// leaving financial, spot, plate, status, and timestamp fields immutable.
  Future<BookingModel> updateBookingUserNote({
    required String bookingId,
    required String note,
    String? userId,
  }) async {
    final sanitized = sanitizeUserNote(note);
    final docRef = _firestore.collection(bookingsCollection).doc(bookingId);
    final snap = await docRef.get();
    if (!snap.exists || snap.data() == null) {
      throw StateError('Booking $bookingId was not found.');
    }

    final current = BookingModel.fromFirestore(snap);
    if (userId != null && userId.isNotEmpty && current.userId != userId) {
      throw StateError(
        'Cannot edit note on booking $bookingId owned by another account.',
      );
    }
    if (!current.isTerminal) {
      throw StateError(
        'Personal history notes can only be edited on past bookings.',
      );
    }

    await docRef.update(<String, dynamic>{
      'userNote': sanitized,
    });
    return current.copyWith(userNote: sanitized);
  }

  /// Streams all bookings across all users and lots, ordered newest first.
  /// Always includes user-archived (`hiddenByUser == true`) bookings so
  /// Owner/Manager reporting and audit logs remain complete.
  Stream<List<BookingModel>> streamAllBookings() {
    return _firestore
        .collection(bookingsCollection)
        .snapshots()
        .map((snapshot) {
          final bookings =
              snapshot.docs.map(BookingModel.fromFirestore).toList();
          bookings.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return bookings;
        });
  }

  /// Force-completes an active booking (when present in Firestore) and resets
  /// `live_slots/{lotId}/{slotId}` back to `available`.
  Future<void> forceReleaseBooking({
    required String bookingId,
    required String lotId,
    required String slotId,
  }) async {
    try {
      await completeBooking(bookingId);
    } on StateError {
      await _forceReleaseRtdbSlot(lotId: lotId, slotId: slotId);
    }
  }

  /// Permanently deletes expired/non-active booking documents from Cloud
  /// Firestore using chunked [WriteBatch] commits (max 400 operations/batch).
  ///
  /// When [bookingIds] is provided, only matching IDs are considered. Active
  /// bookings (`bookingStatus == active`) are **never** deleted even if passed.
  Future<List<String>> deleteExpiredBookings({
    Iterable<String>? bookingIds,
  }) async {
    const int maxBatchDeletes = 400;
    final Set<String>? targetIds = bookingIds
        ?.map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet();
    if (targetIds != null && targetIds.isEmpty) {
      return const <String>[];
    }

    final snapshot = await _firestore.collection(bookingsCollection).get();
    final refsToDelete = <DocumentReference<Map<String, dynamic>>>[];
    final deletedIds = <String>[];

    for (final doc in snapshot.docs) {
      if (targetIds != null && !targetIds.contains(doc.id)) {
        continue;
      }
      final booking = BookingModel.fromFirestore(doc);
      // Safety guard: never delete active reservations.
      if (booking.bookingStatus == BookingStatus.active) {
        continue;
      }
      refsToDelete.add(doc.reference);
      deletedIds.add(doc.id);
    }

    for (var i = 0; i < refsToDelete.length; i += maxBatchDeletes) {
      final end = (i + maxBatchDeletes) < refsToDelete.length
          ? (i + maxBatchDeletes)
          : refsToDelete.length;
      final batch = _firestore.batch();
      for (final ref in refsToDelete.sublist(i, end)) {
        batch.delete(ref);
      }
      await batch.commit();
    }

    return deletedIds;
  }

  /// Best-effort lookup of user profiles in Firestore for manager display.
  Future<Map<String, UserModel>> fetchUsersByIds(
    Iterable<String> userIds,
  ) async {
    final result = <String, UserModel>{};
    final uniqueIds = userIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet();
    for (final uid in uniqueIds) {
      try {
        final doc = await _firestore.collection('users').doc(uid).get();
        if (doc.exists && doc.data() != null) {
          result[uid] = UserModel.fromFirestore(doc);
        }
      } catch (_) {
        // Ignore individual lookup errors so manager list stays responsive.
      }
    }
    return result;
  }

  Future<void> _ensureRtdbSlotIsAvailable({
    required String lotId,
    required String slotId,
  }) async {
    final slotSnapshot =
        await _database.ref('$liveSlotsPath/$lotId/$slotId').get();
    if (!slotSnapshot.exists || slotSnapshot.value is! Map<dynamic, dynamic>) {
      return;
    }
    final slot = ParkingSlotModel.fromSnapshot(slotSnapshot);
    if (!slot.isAvailable) {
      throw StateError(
        'Slot $slotId in lot $lotId is currently ${slot.status.value} and cannot be booked.',
      );
    }
  }

  Future<void> _ensureNoOverlappingActiveBookings({
    required String lotId,
    required String slotId,
    required DateTime startUtc,
    required DateTime endUtc,
    String? excludeBookingId,
  }) async {
    QuerySnapshot<Map<String, dynamic>> querySnapshot;
    try {
      querySnapshot = await _firestore
          .collection(bookingsCollection)
          .where('lotId', isEqualTo: lotId)
          .where('slotId', isEqualTo: slotId)
          .where('bookingStatus', isEqualTo: BookingStatus.active.value)
          .get();
    } on FirebaseException catch (error) {
      // Non-owner drivers cannot list other users' booking documents under
      // strict `firestore.rules`. Fall through cleanly so the atomic
      // `slot_locks/{lotId}_{slotId}` transaction enforces conflict prevention.
      if (error.code == 'permission-denied') {
        debugPrint(
          '[BookingService] Skipping cross-user overlap query for $lotId/$slotId '
          '(${error.code}); relying on slot_locks transaction.',
        );
        return;
      }
      rethrow;
    }

    for (final doc in querySnapshot.docs) {
      final existing = BookingModel.fromFirestore(doc);
      if (excludeBookingId != null && existing.bookingId == excludeBookingId) {
        continue;
      }
      if (_hasTimeOverlap(
        existing.startTime,
        existing.endTime,
        startUtc,
        endUtc,
      )) {
        throw StateError(
          'Slot $slotId in lot $lotId already has an active overlapping booking.',
        );
      }
    }
  }

  void _validateLockConflict({
    required String lotId,
    required String slotId,
    required DateTime startUtc,
    required DateTime endUtc,
    required DocumentSnapshot<Map<String, dynamic>> lockSnap,
    required DocumentSnapshot<Map<String, dynamic>>? lockedBookingSnap,
    String? excludeBookingId,
  }) {
    if (lockedBookingSnap != null &&
        lockedBookingSnap.exists &&
        lockedBookingSnap.data() != null) {
      final lockedBooking = BookingModel.fromFirestore(lockedBookingSnap);
      if (excludeBookingId != null &&
          lockedBooking.bookingId == excludeBookingId) {
        return;
      }
      if (lockedBooking.bookingStatus == BookingStatus.active) {
        final nowUtc = DateTime.now().toUtc();
        if (_hasTimeOverlap(
              lockedBooking.startTime,
              lockedBooking.endTime,
              startUtc,
              endUtc,
            ) ||
            lockedBooking.endTime.isAfter(nowUtc)) {
          throw StateError('Slot $slotId in lot $lotId is already booked.');
        }
      }
      return;
    }

    if (lockSnap.exists && lockSnap.data() != null) {
      final lockData = lockSnap.data()!;
      final lockBookingId = lockData['activeBookingId']?.toString();
      if (excludeBookingId != null && lockBookingId == excludeBookingId) {
        return;
      }
      if (lockData['status']?.toString() == BookingStatus.active.value) {
        final lockStart = _parseNullableDateTime(lockData['startTime']);
        final lockEnd = _parseNullableDateTime(lockData['endTime']);
        if (lockStart != null &&
            lockEnd != null &&
            _hasTimeOverlap(lockStart, lockEnd, startUtc, endUtc)) {
          throw StateError('Slot $slotId in lot $lotId is already reserved.');
        }
      }
    }
  }

  /// Builds the exact RTDB payload written by [BookingService] when setting
  /// a slot status, conforming strictly to `database.rules.json`.
  static Map<String, dynamic> buildReservationRtdbPayload({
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
    return ParkingService.buildSlotUpdatePayload(
      slotId: slotId,
      status: status,
      plateNumber: plateNumber,
      bookingId: bookingId,
      reservedBy: reservedBy,
      currency: currency,
      paymentMethod: paymentMethod,
      demoPaymentStatus: demoPaymentStatus,
      cardLast4: cardLast4,
      cardholderName: cardholderName,
      timestamp: timestamp,
    );
  }

  Future<void> _setSlotStatusInRtdb({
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
    final normalizedLotId = ParkingService.normalizeLotId(lotId);
    final normalizedSlotId = ParkingSlotModel.normalizeSlotId(slotId);
    final payload = buildReservationRtdbPayload(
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

  Future<void> _forceReleaseRtdbSlot({
    required String lotId,
    required String slotId,
  }) async {
    await _database.ref('$liveSlotsPath/$lotId/$slotId').update(
      <String, dynamic>{
        'slot_id': slotId,
        'status': SlotStatus.available.value,
        'plate_number': null,
        'plateNumber': null,
        'license_plate': null,
        'plate': null,
        'booking_id': null,
        'bookingId': null,
        'reservation_id': null,
        'reservedBy': null,
        'expiresAt': null,
        'last_updated': DateTime.now().toUtc().toIso8601String(),
      },
    );
  }

  Future<void> _releaseRtdbSlotIfReserved({
    required String lotId,
    required String slotId,
  }) async {
    final slotRef = _database.ref('$liveSlotsPath/$lotId/$slotId');
    final snapshot = await slotRef.get();
    if (!snapshot.exists || snapshot.value is! Map<dynamic, dynamic>) {
      return;
    }
    final slot = ParkingSlotModel.fromSnapshot(snapshot);
    if (slot.isReserved) {
      await slotRef.update(<String, dynamic>{
        'slot_id': slotId,
        'status': SlotStatus.available.value,
        'plate_number': null,
        'plateNumber': null,
        'license_plate': null,
        'plate': null,
        'booking_id': null,
        'bookingId': null,
        'reservation_id': null,
        'reservedBy': null,
        'expiresAt': null,
        'last_updated': DateTime.now().toUtc().toIso8601String(),
      });
    }
  }

  void _releaseLockInTransaction({
    required Transaction transaction,
    required DocumentReference<Map<String, dynamic>> lockRef,
    required DocumentSnapshot<Map<String, dynamic>> lockSnap,
    required String bookingId,
    required BookingStatus targetStatus,
  }) {
    if (lockSnap.data()?['activeBookingId']?.toString() == bookingId) {
      transaction.update(lockRef, <String, dynamic>{
        'status': targetStatus.value,
        'activeBookingId': null,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
  }

  void _incrementLotAvailableSlotsInTransaction({
    required Transaction transaction,
    required DocumentReference<Map<String, dynamic>> lotRef,
    required DocumentSnapshot<Map<String, dynamic>> lotSnap,
  }) {
    if (!lotSnap.exists || lotSnap.data() == null) {
      return;
    }
    final lot = ParkingLotModel.fromFirestore(lotSnap);
    final nextAvailable = lot.availableSlots < lot.totalSlots
        ? lot.availableSlots + 1
        : lot.totalSlots;
    transaction.update(lotRef, <String, dynamic>{
      'availableSlots': nextAvailable,
    });
  }

  static String _lockDocId(String lotId, String slotId) => '${lotId}_$slotId';

  static String _buildQrPayload({
    required String bookingId,
    required String lotId,
    required String slotId,
    required DateTime startUtc,
  }) {
    return 'SPMS|$bookingId|$lotId|$slotId|${startUtc.millisecondsSinceEpoch}';
  }

  static double _calculatePrice({
    required DateTime startUtc,
    required DateTime endUtc,
    required double pricePerHour,
  }) {
    final durationHours = endUtc.difference(startUtc).inMinutes / 60.0;
    return double.parse((durationHours * pricePerHour).toStringAsFixed(2));
  }

  static bool _hasTimeOverlap(
    DateTime startA,
    DateTime endA,
    DateTime startB,
    DateTime endB,
  ) {
    return startA.toUtc().isBefore(endB.toUtc()) &&
        endA.toUtc().isAfter(startB.toUtc());
  }

  static DateTime? _parseNullableDateTime(dynamic value) {
    if (value is DateTime) return value.toUtc();
    if (value is Timestamp) return value.toDate().toUtc();
    if (value is int) {
      return DateTime.fromMillisecondsSinceEpoch(value, isUtc: true);
    }
    if (value is String) return DateTime.tryParse(value)?.toUtc();
    return null;
  }
}
