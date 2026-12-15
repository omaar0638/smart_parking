import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_parking/main.dart';
import 'package:smart_parking/models/booking_model.dart';
import 'package:smart_parking/models/parking_lot_model.dart';
import 'package:smart_parking/models/parking_slot_model.dart';
import 'package:smart_parking/models/user_model.dart';
import 'package:smart_parking/screens/my_bookings_screen.dart';
import 'package:smart_parking/screens/payment_screen.dart';
import 'package:smart_parking/services/parking_service.dart';
import 'package:smart_parking/widgets/booking_bottom_sheet.dart';

void main() {
  testWidgets('SmartParkingApp renders two-tab NavigationBar safely',
      (tester) async {
    await tester.pumpWidget(
      const SmartParkingApp(firebaseInitialized: false),
    );
    await tester.pumpAndSettle();

    expect(find.text('Live Spots Test'), findsWidgets);
    expect(find.text('My Bookings'), findsOneWidget);
    expect(find.text('Firebase Not Connected'), findsOneWidget);
  });

  group('Section 3 Booking, Payment & QR Pass UI', () {
    testWidgets(
      'BookingBottomSheet validates plate, updates live total, and navigates to PaymentScreen',
      (tester) async {
        final slot = ParkingSlotModel(
          slotId: 'A05',
          status: SlotStatus.available,
          type: SlotType.evCharging,
          lastUpdated: DateTime.utc(2026, 12, 15, 9, 0),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => BookingBottomSheet.show(
                      context,
                      slot,
                      lotId: 'lot_01',
                    ),
                    child: const Text('Open Sheet'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Sheet'));
        await tester.pumpAndSettle();

        expect(find.text('Spot A05'), findsOneWidget);
        expect(find.text('EV Charging'), findsOneWidget);
        expect(find.text('₺35.00'), findsWidgets);

        // Selecting 3 Hours updates Total Price from ₺35.00 to ₺105.00.
        await tester.tap(find.text('3 Hours'));
        await tester.pumpAndSettle();
        expect(find.text('₺105.00'), findsOneWidget);

        // Validation blocks empty plate submission.
        await tester.tap(find.text('Proceed to Payment'));
        await tester.pumpAndSettle();
        expect(
          find.text('Please enter your vehicle license plate.'),
          findsOneWidget,
        );

        // Entering valid plate navigates to PaymentScreen.
        await tester.enterText(find.byType(TextFormField), '38 ABC 123');
        await tester.tap(find.text('Proceed to Payment'));
        await tester.pumpAndSettle();

        expect(find.text('Checkout & Payment'), findsOneWidget);
        expect(find.text('38 ABC 123'), findsOneWidget);
        expect(find.text('3 Hours'), findsOneWidget);
        expect(find.text('₺105.00'), findsOneWidget);
      },
    );

    testWidgets(
      'PaymentScreen displays summary and selectable simulated payment methods',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: PaymentScreen(
              spotId: 'A01',
              spotName: 'Spot A01',
              lotId: 'lot_01',
              zoneAndType: 'Zone A • Standard',
              plateNumber: '38 ABC 123',
              durationHours: 2,
              hourlyRate: 25.0,
              totalAmount: 50.0,
            ),
          ),
        );

        expect(find.text('Booking Summary'), findsOneWidget);
        expect(find.text('A01 (Zone A • Standard)'), findsOneWidget);
        expect(find.text('38 ABC 123'), findsOneWidget);
        expect(find.text('2 Hours'), findsOneWidget);
        expect(find.text('₺50.00'), findsOneWidget);

        expect(find.text('Credit / Debit Card'), findsOneWidget);
        expect(find.text('Visa •••• 3811 • Expires 09/29'), findsOneWidget);
        expect(find.text('Apple Pay / Google Pay'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('Smart Wallet'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text('Smart Wallet'), findsOneWidget);

        await tester.tap(find.text('Smart Wallet'));
        await tester.pumpAndSettle();
        expect(find.text('Confirm & Pay • ₺50.00'), findsOneWidget);
      },
    );

    testWidgets(
      'MyBookingsScreen renders active Smart Entry/Exit QR Pass and past bookings',
      (tester) async {
        final controller = StreamController<List<BookingModel>>();
        addTearDown(controller.close);
        final slotController = StreamController<ParkingSlotModel?>();
        addTearDown(slotController.close);

        var simulatedNow = DateTime.utc(2026, 12, 15, 9, 0, 1);

        final activeBooking = BookingModel(
          bookingId: 'bk_active_1',
          userId: 'demo_driver_01',
          lotId: 'lot_01',
          slotId: 'A03',
          startTime: DateTime.utc(2026, 12, 15, 9, 0),
          endTime: DateTime.utc(2026, 12, 15, 11, 0),
          totalPrice: 50.0,
          paymentStatus: PaymentStatus.paid,
          bookingStatus: BookingStatus.active,
          qrCode: 'SPMS|bk_active_1|lot_01|A03|1797325200000',
          plateNumber: '38 ABC 123',
          paymentMethod: 'Credit / Debit Card',
          createdAt: DateTime.utc(2026, 12, 15, 9, 0),
        );

        final completedBooking = BookingModel(
          bookingId: 'bk_done_1',
          userId: 'demo_driver_01',
          lotId: 'lot_01',
          slotId: 'A01',
          startTime: DateTime.utc(2026, 12, 14, 10, 0),
          endTime: DateTime.utc(2026, 12, 14, 11, 0),
          totalPrice: 25.0,
          paymentStatus: PaymentStatus.paid,
          bookingStatus: BookingStatus.completed,
          qrCode: 'SPMS|bk_done_1|lot_01|A01|1797242400000',
          plateNumber: '34 XYZ 99',
          paymentMethod: 'Smart Wallet',
          createdAt: DateTime.utc(2026, 12, 14, 10, 0),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: MyBookingsScreen(
              initialUserId: 'demo_driver_01',
              bookingsStreamOverride: controller.stream,
              slotStreamBuilder: (_, _) => slotController.stream,
              nowProvider: () => simulatedNow,
            ),
          ),
        );

        controller.add([activeBooking, completedBooking]);
        slotController.add(
          ParkingSlotModel(
            slotId: 'A03',
            status: SlotStatus.reserved,
            type: SlotType.standard,
            lastUpdated: DateTime.utc(2026, 12, 15, 9, 0),
            plateNumber: '38 ABC 123',
            bookingId: 'bk_active_1',
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(find.text('Smart Entry/Exit QR Pass'), findsOneWidget);
        expect(find.text('Reserved • Awaiting Arrival'), findsOneWidget);
        expect(find.text('01:59:59'), findsOneWidget);
        expect(find.text('A03 (lot_01)'), findsOneWidget);
        expect(find.text('38 ABC 123'), findsOneWidget);
        expect(find.text('₺50.00'), findsOneWidget);
        expect(find.text('End Parking & Release Spot'), findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (w) => w is CustomPaint && w.painter is DeterministicQrPainter,
          ),
          findsOneWidget,
        );

        // Advance timer & simulated clock, and simulate IoT sensor marking bay occupied.
        simulatedNow = DateTime.utc(2026, 12, 15, 9, 0, 3);
        slotController.add(
          ParkingSlotModel(
            slotId: 'A03',
            status: SlotStatus.occupied,
            type: SlotType.standard,
            lastUpdated: DateTime.utc(2026, 12, 15, 9, 0, 3),
            plateNumber: '38 ABC 123',
            bookingId: 'bk_active_1',
          ),
        );
        await tester.pump(const Duration(seconds: 2));

        expect(find.text('01:59:57'), findsOneWidget);
        expect(find.text('Parked • Sensor Active'), findsOneWidget);
        expect(find.text('Smart Entry/Exit QR Pass'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('Completed & Past (1)'),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pump();

        expect(find.text('Completed & Past (1)'), findsOneWidget);
        expect(find.text('Spot A01 • 34 XYZ 99'), findsOneWidget);
      },
    );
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
          'slot_id': 'A03',
          'status': 'reserved',
          'type': 'ev_charging',
          'plate_number': '38 ABC 123',
          'booking_id': 'bk_001',
          'last_updated': '2026-12-13T12:00:00.000Z',
        },
      );

      expect(slot.slotId, 'A03');
      expect(slot.status, SlotStatus.reserved);
      expect(slot.type, SlotType.evCharging);
      expect(slot.isReserved, isTrue);
      expect(slot.plateNumber, '38 ABC 123');
      expect(slot.bookingId, 'bk_001');

      final serialized = slot.toMap();
      expect(serialized['slot_id'], 'A03');
      expect(serialized['status'], 'reserved');
      expect(serialized['type'], 'ev_charging');
      expect(serialized['plate_number'], '38 ABC 123');
      expect(serialized['booking_id'], 'bk_001');
      expect(serialized['last_updated'], '2026-12-13T12:00:00.000Z');

      final slotIds = ['A10', 'A02', 'A01', 'B01', 'A09'];
      slotIds.sort(ParkingSlotModel.compareSlotIds);
      expect(slotIds, ['A01', 'A02', 'A09', 'A10', 'B01']);
    });

    test('ParkingService.buildDefaultLot01Slots matches 24-bay A01-B12 simulator layout', () {
      final defaultSlots = ParkingService.buildDefaultLot01Slots();
      expect(defaultSlots.length, 24);
      expect(defaultSlots.keys.first, 'A01');
      expect(defaultSlots.keys.last, 'B12');
      expect(defaultSlots['A11']?['type'], 'disabled');
      expect(defaultSlots['B01']?['type'], 'ev_charging');
      expect(defaultSlots['B10']?['status'], 'reserved');
    });

    test('BookingModel serializes plateNumber and evaluates 15-minute grace period', () {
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
        plateNumber: '38 ABC 123',
        paymentMethod: 'Credit / Debit Card',
        createdAt: DateTime.utc(2026, 12, 13, 11, 30),
      );

      final map = booking.toMap();
      expect(map['startTime'], isA<Timestamp>());
      expect(map['plateNumber'], '38 ABC 123');
      final restored = BookingModel.fromMap(map);
      expect(restored.bookingId, 'bk_001');
      expect(restored.paymentStatus, PaymentStatus.paid);
      expect(restored.bookingStatus, BookingStatus.active);
      expect(restored.plateNumber, '38 ABC 123');
      expect(restored.paymentMethod, 'Credit / Debit Card');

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
