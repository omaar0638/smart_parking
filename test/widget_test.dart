import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_parking/main.dart';
import 'package:smart_parking/models/booking_model.dart';
import 'package:smart_parking/models/parking_lot_model.dart';
import 'package:smart_parking/models/parking_slot_model.dart';
import 'package:smart_parking/models/user_model.dart';

void main() {
  testWidgets('SmartParkingApp renders placeholder home screen', (tester) async {
    await tester.pumpWidget(
      const SmartParkingApp(firebaseInitialized: true),
    );

    expect(find.text('Smart Parking Management System'), findsOneWidget);
    expect(find.text('Smart Parking Backend Ready'), findsOneWidget);
    expect(find.text('Firebase Status: Connected'), findsOneWidget);
  });

  group('Data models', () {
    test('ParkingLotModel serializes and deserializes cleanly', () {
      const lot = ParkingLotModel(
        id: 'lot_01',
        name: 'Central Plaza Garage',
        address: '100 Main Street',
        lat: 41.0082,
        lng: 28.9784,
        pricePerHour: 15.5,
        totalSlots: 10,
        availableSlots: 6,
        isActive: true,
      );

      final restored = ParkingLotModel.fromMap(lot.toMap(), id: 'lot_01');
      expect(restored.id, 'lot_01');
      expect(restored.name, 'Central Plaza Garage');
      expect(restored.pricePerHour, 15.5);
      expect(restored.totalSlots, 10);
      expect(restored.availableSlots, 6);
      expect(restored.isActive, isTrue);
    });

    test('ParkingSlotModel maps RTDB snake_case fields and sorts naturally', () {
      final slot = ParkingSlotModel.fromMap(
        <String, dynamic>{
          'slot_id': 'A3',
          'status': 'reserved',
          'type': 'ev_charging',
          'last_updated': '2026-12-13T12:00:00.000Z',
        },
      );

      expect(slot.slotId, 'A3');
      expect(slot.status, SlotStatus.reserved);
      expect(slot.type, SlotType.evCharging);
      expect(slot.isReserved, isTrue);

      final serialized = slot.toMap();
      expect(serialized['slot_id'], 'A3');
      expect(serialized['status'], 'reserved');
      expect(serialized['type'], 'ev_charging');
      expect(serialized['last_updated'], '2026-12-13T12:00:00.000Z');

      final slotIds = ['A10', 'A2', 'A1', 'A9'];
      slotIds.sort(ParkingSlotModel.compareSlotIds);
      expect(slotIds, ['A1', 'A2', 'A9', 'A10']);
    });

    test('BookingModel serializes and evaluates 15-minute grace period', () {
      final startTime = DateTime.utc(2026, 12, 13, 12, 0);
      final endTime = DateTime.utc(2026, 12, 13, 14, 0);
      final booking = BookingModel(
        bookingId: 'bk_001',
        userId: 'user_01',
        lotId: 'lot_01',
        slotId: 'A4',
        startTime: startTime,
        endTime: endTime,
        totalPrice: 31.0,
        paymentStatus: PaymentStatus.paid,
        bookingStatus: BookingStatus.active,
        qrCode: 'SPMS|bk_001|lot_01|A4|1797163200000',
        createdAt: DateTime.utc(2026, 12, 13, 11, 30),
      );

      final map = booking.toMap();
      expect(map['startTime'], isA<Timestamp>());
      final restored = BookingModel.fromMap(map);
      expect(restored.bookingId, 'bk_001');
      expect(restored.paymentStatus, PaymentStatus.paid);
      expect(restored.bookingStatus, BookingStatus.active);

      expect(
        restored.isGracePeriodExpired(
          referenceTime: DateTime.utc(2026, 12, 13, 12, 15),
        ),
        isFalse,
      );
      expect(
        restored.isGracePeriodExpired(
          referenceTime: DateTime.utc(2026, 12, 13, 12, 16),
        ),
        isTrue,
      );
    });

    test('UserModel serializes and deserializes role and profile fields', () {
      final user = UserModel(
        uid: 'uid_123',
        fullName: 'Alex Morgan',
        email: 'alex.morgan@example.com',
        phone: '+15550199',
        plateNumber: '34ABC123',
        role: UserRole.driver,
        fcmToken: 'fcm_sample_token',
        createdAt: DateTime.utc(2026, 12, 13, 10, 0),
      );

      final restored = UserModel.fromMap(user.toMap());
      expect(restored.uid, 'uid_123');
      expect(restored.fullName, 'Alex Morgan');
      expect(restored.plateNumber, '34ABC123');
      expect(restored.role, UserRole.driver);
      expect(restored.fcmToken, 'fcm_sample_token');
    });
  });
}
