import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_parking/core/app_localizations.dart';
import 'package:smart_parking/core/app_state_controller.dart';
import 'package:smart_parking/models/booking_model.dart';
import 'package:smart_parking/models/parking_slot_model.dart';
import 'package:smart_parking/models/user_model.dart';
import 'package:smart_parking/screens/booking/booking_screen.dart';
import 'package:smart_parking/screens/home/main_shell_screen.dart';
import 'package:smart_parking/screens/my_bookings_screen.dart';
import 'package:smart_parking/services/booking_service.dart';
import 'package:smart_parking/services/parking_service.dart';
import 'package:smart_parking/widgets/app_theme.dart';

class _SpyBookingService extends BookingService {
  int createCalls = 0;
  int streamCalls = 0;
  int cancelCalls = 0;
  String? lastCancelledBookingId;
  Object? createError;
  BookingModel? cancelResult;

  @override
  Stream<List<BookingModel>> streamUserBookings(
    String userId, {
    bool includeHidden = false,
  }) {
    streamCalls++;
    return const Stream<List<BookingModel>>.empty();
  }

  @override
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
    createCalls++;
    if (createError != null) {
      throw createError!;
    }
    return BookingModel(
      bookingId: 'BK-SPY-1',
      userId: userId,
      lotId: lotId,
      slotId: slotId,
      startTime: startTime,
      endTime: endTime,
      totalPrice: totalPrice ?? 0.0,
      paymentStatus: paymentStatus,
      bookingStatus: BookingStatus.active,
      qrCode: 'SPMS|BK-SPY-1|$lotId|$slotId|1',
      plateNumber: plateNumber,
      paymentMethod: paymentMethod,
      currency: currency,
      demoPaymentStatus: demoPaymentStatus,
      cardLast4: cardLast4,
      cardholderName: cardholderName,
      createdAt: startTime,
    );
  }

  @override
  Future<BookingModel> cancelBooking(String bookingId) async {
    cancelCalls++;
    lastCancelledBookingId = bookingId;
    if (cancelResult != null) {
      return cancelResult!;
    }
    return BookingModel(
      bookingId: bookingId,
      userId: 'driver_1',
      lotId: 'lot_01',
      slotId: 'A01',
      startTime: DateTime.utc(2026, 12, 21, 10),
      endTime: DateTime.utc(2026, 12, 21, 12),
      totalPrice: 200.0,
      paymentStatus: PaymentStatus.refunded,
      bookingStatus: BookingStatus.cancelled,
      qrCode: 'SPMS|$bookingId|lot_01|A01|1',
      plateNumber: '06 ANK 101',
      createdAt: DateTime.utc(2026, 12, 21, 9),
    );
  }
}

class _SpyParkingService extends ParkingService {
  int updateCalls = 0;
  String? lastUpdatedLotId;
  String? lastUpdatedSlotId;
  SlotStatus? lastUpdatedStatus;
  String? lastReservedBy;
  Map<String, dynamic>? lastPayload;

  @override
  Future<List<ParkingSlotModel>> fetchSlotsOnce(String lotId) async =>
      <ParkingSlotModel>[
        ParkingSlotModel(
          slotId: 'A01',
          status: SlotStatus.available,
          type: SlotType.standard,
          lastUpdated: DateTime.utc(2026, 12, 21),
        ),
      ];

  @override
  Stream<List<ParkingSlotModel>> streamSlots(String lotId) =>
      Stream<List<ParkingSlotModel>>.value(<ParkingSlotModel>[
        ParkingSlotModel(
          slotId: 'A01',
          status: SlotStatus.available,
          type: SlotType.standard,
          lastUpdated: DateTime.utc(2026, 12, 21),
        ),
      ]);

  @override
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
    updateCalls++;
    lastUpdatedLotId = lotId;
    lastUpdatedSlotId = slotId;
    lastUpdatedStatus = status;
    lastReservedBy = reservedBy;
    lastPayload = ParkingService.buildSlotUpdatePayload(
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
    );
  }
}

Widget _wrapWithScope({
  required Widget child,
  AppStateController? controller,
}) {
  final state = controller ?? AppStateController();
  return AppStateScope(
    controller: state,
    child: AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        final l10n = AppLocalizations(state.languageCode);
        return MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          home: Directionality(
            textDirection: l10n.textDirection,
            child: child,
          ),
        );
      },
    ),
  );
}

Future<void> _fillValidCardAndPlate(WidgetTester tester) async {
  await tester.enterText(
    find.byKey(const Key('vehicle_plate_field')),
    '06 ANK 101',
  );
  await tester.enterText(
    find.byKey(const Key('cardholder_name_field')),
    'Ali Yilmaz',
  );
  await tester.enterText(
    find.byKey(const Key('card_number_field')),
    '1111222233334444',
  );
  await tester.enterText(find.byKey(const Key('card_expiry_field')), '1228');
  await tester.enterText(find.byKey(const Key('card_cvv_field')), '321');
  await tester.pump();
}

void main() {
  group('Batch 1 Audit Fixes', () {
    testWidgets(
      'Guest mode inside MainShellScreen does not open a Firestore bookings stream',
      (tester) async {
        final state = AppStateController();
        final guestProfile = UserModel(
          uid: 'guest_local_1',
          fullName: 'Guest',
          email: '',
          phone: '',
          plateNumber: '',
          createdAt: DateTime.utc(2026, 12, 21),
        );
        state.syncFromUser(guestProfile, isGuestOverride: true);

        final bookingService = _SpyBookingService();
        final parkingService = _SpyParkingService();

        await tester.pumpWidget(
          _wrapWithScope(
            controller: state,
            child: MainShellScreen(
              currentUserProfile: guestProfile,
              bookingService: bookingService,
              parkingService: parkingService,
              firebaseAvailable: false,
              enableNativeMapView: false,
            ),
          ),
        );
        await tester.pump();

        expect(state.isGuest, isTrue);
        expect(bookingService.streamCalls, equals(0));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'MyBookingsScreen never streams Firestore bookings when AppStateController is guest',
      (tester) async {
        final state = AppStateController();
        state.syncFromUser(
          UserModel(
            uid: 'guest_local_2',
            fullName: 'Guest',
            email: '',
            phone: '',
            plateNumber: '',
            createdAt: DateTime.utc(2026, 12, 21),
          ),
          isGuestOverride: true,
        );
        final bookingService = _SpyBookingService();

        await tester.pumpWidget(
          _wrapWithScope(
            controller: state,
            child: MyBookingsScreen(
              bookingService: bookingService,
              firebaseAvailable: false,
            ),
          ),
        );
        await tester.pump();

        expect(bookingService.streamCalls, equals(0));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'TimeoutException on Firestore createBooking does not fall back to RTDB and shows timeout message',
      (tester) async {
        final bookingService = _SpyBookingService()
          ..createError = TimeoutException('simulated firestore timeout');
        final parkingService = _SpyParkingService();

        await tester.pumpWidget(
          _wrapWithScope(
            child: BookingScreen(
              lotId: 'lot_01',
              slotId: 'A01',
              pricePerHour: 100.0,
              bookingService: bookingService,
              parkingService: parkingService,
              firebaseAvailable: false,
            ),
          ),
        );

        await _fillValidCardAndPlate(tester);
        await tester.tap(find.byKey(const Key('confirm_booking_button')));
        await tester.pumpAndSettle();

        expect(bookingService.createCalls, equals(1));
        expect(parkingService.updateCalls, equals(0));
        expect(
          find.text(
            'Request timed out. Please check My Bookings before trying again.',
          ),
          findsOneWidget,
        );
      },
    );

    test(
      'resolveRtdbLotId normalizes osm/fallback IDs and buildSlotUpdatePayload manages reservedBy',
      () {
        expect(ParkingService.resolveRtdbLotId('osm_way_555'), 'lot_01');
        expect(ParkingService.resolveRtdbLotId('fallback_lot_9'), 'lot_01');
        expect(ParkingService.resolveRtdbLotId('lot_02'), 'lot_02');

        final reservedPayload = ParkingService.buildSlotUpdatePayload(
          slotId: 'A01',
          status: SlotStatus.reserved,
          bookingId: 'BK-1',
          reservedBy: 'uid_driver_42',
        );
        expect(reservedPayload['reservedBy'], 'uid_driver_42');

        final releasedPayload = ParkingService.buildSlotUpdatePayload(
          slotId: 'A01',
          status: SlotStatus.available,
        );
        expect(releasedPayload.containsKey('reservedBy'), isTrue);
        expect(releasedPayload['reservedBy'], isNull);

        final maintenancePayload = ParkingService.buildSlotUpdatePayload(
          slotId: 'A01',
          status: SlotStatus.maintenance,
        );
        expect(maintenancePayload.containsKey('reservedBy'), isTrue);
        expect(maintenancePayload['reservedBy'], isNull);
      },
    );

    testWidgets(
      'osm_* lot ID falls back to RTDB lot_01 on Firestore permission-denied with reservedBy set',
      (tester) async {
        final bookingService = _SpyBookingService()
          ..createError = FirebaseException(
            plugin: 'cloud_firestore',
            code: 'permission-denied',
            message: 'Simulated denial',
          );
        final parkingService = _SpyParkingService();

        await tester.pumpWidget(
          _wrapWithScope(
            child: BookingScreen(
              lotId: 'osm_way_555',
              slotId: 'A01',
              pricePerHour: 100.0,
              bookingService: bookingService,
              parkingService: parkingService,
              firebaseAvailable: false,
            ),
          ),
        );

        await _fillValidCardAndPlate(tester);
        await tester.tap(find.byKey(const Key('confirm_booking_button')));
        await tester.pumpAndSettle();

        expect(bookingService.createCalls, equals(1));
        expect(parkingService.updateCalls, equals(1));
        expect(parkingService.lastUpdatedLotId, equals('lot_01'));
        expect(parkingService.lastUpdatedStatus, equals(SlotStatus.reserved));
        expect(parkingService.lastReservedBy, equals('guest_local'));
        expect(parkingService.lastPayload?['reservedBy'], equals('guest_local'));
        // Confirmation screen should display normalized RTDB lotId 'lot_01'.
        expect(find.text('lot_01'), findsWidgets);
      },
    );

    testWidgets(
      'Cancel Reservation button appears when live slot is reserved, cancels booking, and hides when occupied',
      (tester) async {
        final nowUtc = DateTime.utc(2026, 12, 21, 10, 0);
        final booking = BookingModel(
          bookingId: 'BK-CANCEL-1',
          userId: 'driver_1',
          lotId: 'osm_way_555',
          slotId: 'A01',
          startTime: nowUtc,
          endTime: nowUtc.add(const Duration(hours: 2)),
          totalPrice: 200.0,
          paymentStatus: PaymentStatus.paid,
          bookingStatus: BookingStatus.active,
          qrCode: 'SPMS|BK-CANCEL-1|lot_01|A01|1',
          plateNumber: '06 ANK 101',
          createdAt: nowUtc,
        );

        final bookingService = _SpyBookingService();
        final parkingService = _SpyParkingService();
        final streamCtrl = StreamController<List<BookingModel>>.broadcast();
        final slotCtrl = StreamController<ParkingSlotModel?>.broadcast();
        addTearDown(() async {
          await streamCtrl.close();
          await slotCtrl.close();
        });

        await tester.pumpWidget(
          _wrapWithScope(
            child: MyBookingsScreen(
              bookingService: bookingService,
              parkingService: parkingService,
              bookingsStreamOverride: streamCtrl.stream,
              slotStreamBuilder: (lotId, slotId) {
                expect(lotId, equals('lot_01'));
                return slotCtrl.stream;
              },
              nowProvider: () => nowUtc,
              firebaseAvailable: false,
            ),
          ),
        );

        streamCtrl.add(<BookingModel>[booking]);
        slotCtrl.add(
          ParkingSlotModel(
            slotId: 'A01',
            status: SlotStatus.reserved,
            type: SlotType.standard,
            lastUpdated: nowUtc,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        final cancelBtn = find.byKey(const Key('cancel_booking_BK-CANCEL-1'));
        expect(cancelBtn, findsOneWidget);

        // When vehicle arrives (slot becomes occupied), Cancel Reservation hides
        // while End Parking & Release Spot remains visible.
        slotCtrl.add(
          ParkingSlotModel(
            slotId: 'A01',
            status: SlotStatus.occupied,
            type: SlotType.standard,
            lastUpdated: nowUtc,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(cancelBtn, findsNothing);
        expect(find.text('End Parking & Release Spot'), findsOneWidget);

        // Switch back to reserved and confirm cancellation flow.
        slotCtrl.add(
          ParkingSlotModel(
            slotId: 'A01',
            status: SlotStatus.reserved,
            type: SlotType.standard,
            lastUpdated: nowUtc,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.ensureVisible(cancelBtn);
        await tester.pumpAndSettle();
        await tester.tap(cancelBtn);
        await tester.pumpAndSettle();

        expect(find.text('Cancel Reservation?'), findsOneWidget);
        await tester.tap(
          find.byKey(const Key('confirm_cancel_booking_dialog_button')),
        );
        await tester.pumpAndSettle();

        expect(bookingService.cancelCalls, equals(1));
        expect(bookingService.lastCancelledBookingId, equals('BK-CANCEL-1'));
        expect(
          find.text('Reservation for slot A01 has been cancelled.'),
          findsOneWidget,
        );
        expect(find.byKey(const Key('cancel_booking_BK-CANCEL-1')), findsNothing);
      },
    );

    test(
      'AppStateController omits card expiry from SharedPreferences and tolerates legacy JSON',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final controller = AppStateController();
        const uid = 'uid_privacy_test';
        controller.syncFromUser(
          UserModel(
            uid: uid,
            fullName: 'Privacy Tester',
            email: 'p@example.com',
            phone: '+90 500 000 0000',
            plateNumber: '06PRV01',
            createdAt: DateTime.utc(2026, 12, 21),
          ),
        );

        controller.addMockCard(
          brand: 'Visa',
          cardNumberOrLast4: '4111111111119876',
          expiry: '12/30',
        );
        // Allow async SharedPreferences write to complete.
        await Future<void>.delayed(const Duration(milliseconds: 20));

        final prefs = await SharedPreferences.getInstance();
        final rawJson =
            prefs.getString('${AppStateController.userDataPrefsKeyPrefix}$uid');
        expect(rawJson, isNotNull);
        expect(rawJson!.contains('12/30'), isFalse);
        expect(rawJson.contains('expiry'), isFalse);
        expect(rawJson.contains('9876'), isTrue);

        // Verify reload from new persisted JSON works cleanly.
        final reloaded = AppStateController();
        reloaded.syncFromUser(
          UserModel(
            uid: uid,
            fullName: 'Privacy Tester',
            email: 'p@example.com',
            phone: '+90 500 000 0000',
            plateNumber: '06PRV01',
            createdAt: DateTime.utc(2026, 12, 21),
          ),
        );
        await reloaded.loadUserScopedData(uid);
        expect(reloaded.defaultPaymentMethod?.maskedLabel, equals('•••• 9876'));
        expect(reloaded.defaultPaymentMethod?.expiry, isEmpty);

        // Verify legacy SharedPreferences JSON containing 'expiry' still loads.
        final legacyPayload = jsonEncode(<String, dynamic>{
          'paymentMethods': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'pm_legacy',
              'kind': 'card',
              'brand': 'Mastercard',
              'maskedLabel': '•••• 4321',
              'expiry': '08/27',
              'isDefault': true,
            },
          ],
        });
        await prefs.setString(
          '${AppStateController.userDataPrefsKeyPrefix}uid_legacy',
          legacyPayload,
        );
        final legacyController = AppStateController();
        legacyController.syncFromUser(
          UserModel(
            uid: 'uid_legacy',
            fullName: 'Legacy User',
            email: 'l@example.com',
            phone: '',
            plateNumber: '',
            createdAt: DateTime.utc(2026, 12, 21),
          ),
        );
        await legacyController.loadUserScopedData('uid_legacy');
        expect(legacyController.defaultPaymentMethod?.maskedLabel, equals('•••• 4321'));
        expect(legacyController.defaultPaymentMethod?.brand, equals('Mastercard'));
      },
    );

    for (final lang in <String>['tr', 'ar']) {
      testWidgets(
        'BookingScreen renders cleanly at 320x640 in $lang with ₺4200.00 and visible validation errors',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(320, 640));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          final state = AppStateController();
          state.setLanguageCode(lang);

          await tester.pumpWidget(
            _wrapWithScope(
              controller: state,
              child: const BookingScreen(
                lotId: 'lot_01',
                lotName: 'Merkez Akıllı Otopark',
                slotId: 'A01',
                slotType: SlotType.evCharging,
                pricePerHour: 175.0,
                firebaseAvailable: false,
              ),
            ),
          );
          await tester.pump();

          // Increase duration to 24 hours (24 * 175 = ₺4200.00).
          final incButton = find.byKey(const Key('increase_duration_button'));
          for (var i = 1; i < 24; i++) {
            await tester.ensureVisible(incButton);
            await tester.tap(incButton);
          }
          await tester.pump();

          expect(find.text('₺4200.00'), findsOneWidget);

          // Trigger all validation errors on empty form.
          await tester.tap(find.byKey(const Key('confirm_booking_button')));
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(
            find.byKey(const Key('payment_validation_banner')),
            findsOneWidget,
          );

          // Confirm zero demo/mock wording appears anywhere.
          final forbidden = RegExp(
            r'\b(demo|mock|simulated)\b|تجريبي|وهمي|محاكاة|örnek|simüle',
            caseSensitive: false,
          );
          for (final widget in tester.widgetList<Text>(find.byType(Text))) {
            final value = widget.data ?? '';
            expect(
              forbidden.hasMatch(value),
              isFalse,
              reason: 'Unexpected demo/mock wording found in "$value" ($lang)',
            );
          }
        },
      );
    }
  });
}
