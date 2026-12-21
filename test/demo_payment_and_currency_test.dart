import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_parking/core/app_localizations.dart';
import 'package:smart_parking/core/app_state_controller.dart';
import 'package:smart_parking/core/currency_formatter.dart';
import 'package:smart_parking/models/booking_model.dart';
import 'package:smart_parking/models/parking_lot_model.dart';
import 'package:smart_parking/models/parking_slot_model.dart';
import 'package:smart_parking/screens/booking/booking_confirmation_screen.dart';
import 'package:smart_parking/screens/booking/booking_screen.dart';
import 'package:smart_parking/screens/bookings/my_bookings_screen.dart'
    as local_bookings;
import 'package:smart_parking/screens/my_bookings_screen.dart';
import 'package:smart_parking/services/booking_service.dart';
import 'package:smart_parking/services/parking_service.dart';
import 'package:smart_parking/widgets/app_theme.dart';
import 'package:smart_parking/widgets/booking_bottom_sheet.dart';
import 'package:smart_parking/widgets/parking_seed_data.dart';

class _CapturingBookingService extends BookingService {
  int createCalls = 0;
  BookingModel? lastCreated;
  Map<String, dynamic>? lastSerializedMap;
  Object? errorToThrow;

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
    if (errorToThrow != null) {
      throw errorToThrow!;
    }
    final booking = BookingModel(
      bookingId: 'BK-DEMO-1',
      userId: userId,
      lotId: lotId,
      slotId: slotId,
      startTime: startTime,
      endTime: endTime,
      totalPrice: totalPrice ?? 0.0,
      paymentStatus: paymentStatus,
      bookingStatus: BookingStatus.active,
      qrCode: 'SPMS|BK-DEMO-1|$lotId|$slotId|1',
      plateNumber: plateNumber,
      paymentMethod: paymentMethod,
      currency: currency,
      demoPaymentStatus: demoPaymentStatus,
      cardLast4: cardLast4,
      cardholderName: cardholderName,
      createdAt: startTime,
    );
    lastCreated = booking;
    lastSerializedMap = booking.toMap();
    return booking;
  }
}

class _CapturingParkingService extends ParkingService {
  int updateCalls = 0;
  Map<String, dynamic>? lastRtdbPayload;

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
  Future<void> updateSlotStatus({
    required String lotId,
    required String slotId,
    required SlotStatus status,
    String? plateNumber,
    String? bookingId,
    String? currency,
    String? paymentMethod,
    String? demoPaymentStatus,
    String? cardLast4,
    String? cardholderName,
  }) async {
    updateCalls++;
    lastRtdbPayload = ParkingService.buildSlotUpdatePayload(
      slotId: slotId,
      status: status,
      plateNumber: plateNumber,
      bookingId: bookingId,
      currency: currency,
      paymentMethod: paymentMethod,
      demoPaymentStatus: demoPaymentStatus,
      cardLast4: cardLast4,
      cardholderName: cardholderName,
    );
  }
}

void _expectNoDollarText(WidgetTester tester) {
  final allTexts = tester.widgetList<Text>(find.byType(Text));
  for (final widget in allTexts) {
    final text = widget.data ?? '';
    expect(
      text.contains(r'$'),
      isFalse,
      reason: 'Unexpected USD symbol found in UI text: "$text"',
    );
  }
}

void main() {
  group('Demo Payment Card & TRY Currency', () {
    testWidgets(
      'Tapping Confirm Booking with empty card fields blocks creation and shows inline validation feedback',
      (tester) async {
        final bs = _CapturingBookingService();
        final ps = _CapturingParkingService();

        await tester.pumpWidget(
          AppStateScope(
            controller: AppStateController(),
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: BookingScreen(
                lotId: 'lot_01',
                slotId: 'A01',
                pricePerHour: 100.0,
                initialPlateNumber: '06ANK100',
                bookingService: bs,
                parkingService: ps,
                firebaseAvailable: false,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('confirm_booking_button')));
        await tester.pumpAndSettle();

        expect(bs.createCalls, 0);
        expect(ps.updateCalls, 0);
        expect(
          find.text('Enter a card number (any digits accepted).'),
          findsOneWidget,
        );
        expect(find.text('Enter expiry digits (MM/YY).'), findsOneWidget);
        expect(find.text('Enter CVV digits.'), findsOneWidget);
        expect(
          find.byKey(const Key('payment_validation_banner')),
          findsOneWidget,
        );
        expect(find.text('Booking Confirmed'), findsNothing);
      },
    );

    testWidgets(
      'Primary Firestore path saves only safe demo metadata with arbitrary non-Luhn digits',
      (tester) async {
        final bs = _CapturingBookingService();
        final ps = _CapturingParkingService();

        await tester.pumpWidget(
          AppStateScope(
            controller: AppStateController(),
            child: MaterialApp(
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: BookingScreen(
                lotId: 'lot_01',
                slotId: 'A01',
                pricePerHour: 100.0,
                initialPlateNumber: '06TRY26',
                bookingService: bs,
                parkingService: ps,
                firebaseAvailable: false,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('cardholder_name_field')),
          '  Deniz Kaya  ',
        );
        await tester.enterText(
          find.byKey(const Key('card_number_field')),
          '1234123412349876',
        );
        await tester.enterText(
          find.byKey(const Key('card_expiry_field')),
          '0120',
        );
        await tester.enterText(
          find.byKey(const Key('card_cvv_field')),
          '999',
        );
        await tester.pumpAndSettle();

        // Verify live formatting (space every 4 digits, slash after 2 digits).
        final numberField = tester.widget<TextFormField>(
          find.byKey(const Key('card_number_field')),
        );
        final expiryField = tester.widget<TextFormField>(
          find.byKey(const Key('card_expiry_field')),
        );
        expect(numberField.controller?.text, '1234 1234 1234 9876');
        expect(expiryField.controller?.text, '01/20');

        await tester.tap(find.byKey(const Key('confirm_booking_button')));
        await tester.pumpAndSettle();

        expect(bs.createCalls, 1);
        final map = bs.lastSerializedMap!;
        expect(map['currency'], 'TRY');
        expect(map['payment_method'], 'mock_card');
        expect(map['payment_status'], 'paid_demo');
        expect(map['paymentStatus'], 'paid');
        expect(map['card_last4'], '9876');
        expect(map['cardholder_name'], 'Deniz Kaya');

        // Ensure sensitive fields are NEVER persisted in Firestore payload.
        final flatValues = map.values.map((v) => v.toString()).join(' ');
        final flatKeys = map.keys.map((k) => k.toLowerCase()).toSet();
        expect(flatValues.contains('1234123412349876'), isFalse);
        expect(flatValues.contains('1234 1234 1234 9876'), isFalse);
        expect(flatValues.contains('01/20'), isFalse);
        expect(flatValues.contains('0120'), isFalse);
        expect(flatValues.contains('999'), isFalse);
        expect(flatKeys.contains('cardnumber'), isFalse);
        expect(flatKeys.contains('card_number'), isFalse);
        expect(flatKeys.contains('expiry'), isFalse);
        expect(flatKeys.contains('cvv'), isFalse);

        // Confirmation screen shows masked payment label + TRY total.
        expect(find.text('Booking Confirmed'), findsOneWidget);
        expect(find.text('Card •••• 9876 • Demo Paid'), findsWidgets);
        expect(find.text('₺100.00'), findsOneWidget);
        _expectNoDollarText(tester);
      },
    );

    testWidgets(
      'RTDB fallback path on permission-denied stores only safe demo metadata and excludes card secrets',
      (tester) async {
        final bs = _CapturingBookingService()
          ..errorToThrow = FirebaseException(
            plugin: 'cloud_firestore',
            code: 'permission-denied',
            message: 'Simulated denial',
          );
        final ps = _CapturingParkingService();

        await tester.pumpWidget(
          AppStateScope(
            controller: AppStateController(),
            child: MaterialApp(
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: BookingScreen(
                lotId: 'lot_01',
                slotId: 'A01',
                pricePerHour: 100.0,
                initialPlateNumber: '34FALL99',
                bookingService: bs,
                parkingService: ps,
                firebaseAvailable: false,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('card_number_field')),
          '77',
        );
        await tester.enterText(
          find.byKey(const Key('card_expiry_field')),
          '0222',
        );
        await tester.enterText(
          find.byKey(const Key('card_cvv_field')),
          '4321',
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('confirm_booking_button')));
        await tester.pumpAndSettle();

        expect(bs.createCalls, 1);
        expect(ps.updateCalls, 1);
        final rtdb = ps.lastRtdbPayload!;
        expect(rtdb['currency'], 'TRY');
        expect(rtdb['payment_method'], 'mock_card');
        expect(rtdb['payment_status'], 'paid_demo');
        // Fewer than 4 digits entered -> stores all entered digits.
        expect(rtdb['card_last4'], '77');
        expect(rtdb.containsKey('cardholder_name'), isFalse);

        final flatValues = rtdb.values.map((v) => v.toString()).join(' ');
        expect(flatValues.contains('02/22'), isFalse);
        expect(flatValues.contains('0222'), isFalse);
        expect(flatValues.contains('4321'), isFalse);
      },
    );

    testWidgets(
      'BookingScreen shows ₺100.00/hr and computes ₺800.00 for 8 hours, with zero \$ across views',
      (tester) async {
        expect(CurrencyFormatter.code, 'TRY');
        expect(CurrencyFormatter.standardHourlyRate, 100.0);
        expect(ParkingSeedData.sampleLots.first.pricePerHour, 100.0);

        await tester.pumpWidget(
          AppStateScope(
            controller: AppStateController(),
            child: const MaterialApp(
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: BookingScreen(
                lotId: 'lot_01',
                slotId: 'A01',
                pricePerHour: 100.0,
                firebaseAvailable: false,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('₺100.00/hr'), findsOneWidget);
        await tester.tap(find.text('8h'));
        await tester.pumpAndSettle();
        expect(find.text('₺800.00'), findsOneWidget);
        _expectNoDollarText(tester);

        // Verify BookingBottomSheet uses TRY and has no '$'.
        const lot = ParkingLotModel(
          id: 'lot_01',
          name: 'Central Plaza Smart Garage',
          address: 'Kızılay, Ankara',
          lat: 39.92,
          lng: 32.85,
          pricePerHour: 100.0,
          totalSlots: 24,
          availableSlots: 12,
        );
        await tester.pumpWidget(
          AppStateScope(
            controller: AppStateController(),
            child: MaterialApp(
              home: Scaffold(
                body: BookingBottomSheet(
                  details: SpotBookingDetails.fromDynamic(lot),
                  lotName: lot.name,
                  firebaseAvailable: false,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('₺100.00'), findsWidgets);
        _expectNoDollarText(tester);

        // Verify secondary local MyBookingsScreen uses TRY and has no '$'.
        final now = DateTime.utc(2026, 12, 21, 10);
        final appState = AppStateController()
          ..addBookingRecord(
            LocalBookingRecord(
              booking: BookingModel(
                bookingId: 'BK-LOCAL-TRY',
                userId: 'u1',
                lotId: 'lot_01',
                slotId: 'A02',
                startTime: now,
                endTime: now.add(const Duration(hours: 8)),
                totalPrice: 800.0,
                paymentStatus: PaymentStatus.paid,
                bookingStatus: BookingStatus.active,
                qrCode: 'SPMS|BK-LOCAL-TRY|lot_01|A02|1',
                paymentMethod: 'mock_card',
                demoPaymentStatus: 'paid_demo',
                cardLast4: '4321',
                createdAt: now,
              ),
              facilityName: 'Central Plaza Smart Garage',
              slotType: SlotType.standard,
              plateNumber: '06TRY08',
              durationHours: 8,
            ),
          );
        await tester.pumpWidget(
          AppStateScope(
            controller: appState,
            child: const MaterialApp(
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: local_bookings.MyBookingsScreen(firebaseAvailable: false),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('₺800.00'), findsOneWidget);
        expect(find.text('Card •••• 4321 • Demo Paid'), findsOneWidget);
        _expectNoDollarText(tester);
      },
    );

    testWidgets(
      'High TRY total (24h at ₺175.00/hr = ₺4200.00) renders cleanly on narrow screen without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          AppStateScope(
            controller: AppStateController(),
            child: const MaterialApp(
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: BookingScreen(
                lotId: 'lot_02',
                slotId: 'B01',
                lotName: 'Airport Premium Smart Deck',
                pricePerHour: 175.0,
                firebaseAvailable: false,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final inc = find.byKey(const Key('increase_duration_button'));
        for (var i = 0; i < 23; i++) {
          await tester.tap(inc);
        }
        await tester.pumpAndSettle();

        expect(find.text('24 hrs'), findsOneWidget);
        expect(find.text('₺175.00/hr'), findsOneWidget);
        expect(find.text('₺4200.00'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Legacy booking records without payment metadata render cleanly on MyBookingsScreen and BookingConfirmationScreen',
      (tester) async {
        final now = DateTime.utc(2026, 12, 20, 9);
        final legacyBooking = BookingModel.fromMap(<String, dynamic>{
          'bookingId': 'BK-LEGACY-01',
          'userId': 'user_legacy',
          'lotId': 'lot_01',
          'slotId': 'A05',
          'startTime': now.toIso8601String(),
          'endTime': now.add(const Duration(hours: 2)).toIso8601String(),
          'totalPrice': 200.0,
          'paymentStatus': 'paid',
          'bookingStatus': 'completed',
          'qrCode': 'SPMS|BK-LEGACY-01|lot_01|A05|1',
          'createdAt': now.toIso8601String(),
        });
        expect(legacyBooking.hasDemoPaymentMetadata, isFalse);
        expect(legacyBooking.cardLast4, '');
        expect(legacyBooking.currency, 'TRY');

        await tester.pumpWidget(
          AppStateScope(
            controller: AppStateController(),
            child: MaterialApp(
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: MyBookingsScreen(
                firebaseAvailable: false,
                bookingsStreamOverride:
                    Stream<List<BookingModel>>.value(<BookingModel>[
                  legacyBooking,
                ]),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('₺200.00'), findsOneWidget);
        expect(tester.takeException(), isNull);
        _expectNoDollarText(tester);

        await tester.pumpWidget(
          AppStateScope(
            controller: AppStateController(),
            child: MaterialApp(
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: BookingConfirmationScreen(
                booking: legacyBooking,
                durationHours: 2,
                plateNumber: '06LEG01',
                firebaseAvailable: false,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('₺200.00'), findsOneWidget);
        expect(find.text('Paid'), findsOneWidget);
        expect(tester.takeException(), isNull);
        _expectNoDollarText(tester);
      },
    );

    testWidgets(
      'RTL Arabic locale keeps card number, expiry, and CVV strictly LTR and translates all new keys',
      (tester) async {
        const expectedKeys = <String>[
          'paymentDetailsSection',
          'demoPaymentBadge',
          'demoPaymentNotice',
          'cardholderNameLabel',
          'cardholderNameHint',
          'cardNumberLabel',
          'cardNumberPlaceholder',
          'cardExpiryLabel',
          'cardExpiryPlaceholder',
          'cardCvvLabel',
          'cardCvvPlaceholder',
          'showCvv',
          'hideCvv',
          'cardNumberRequired',
          'cardExpiryRequired',
          'cardCvvRequired',
          'paymentMissingSummary',
          'demoPaidLabel',
          'cardMaskedFallback',
          'cardLabel',
        ];
        for (final code in <String>['en', 'ar', 'tr']) {
          final keys = AppLocalizations.keysForLanguage(code);
          for (final key in expectedKeys) {
            expect(keys.contains(key), isTrue, reason: 'Missing $key in $code');
          }
        }

        final controller = AppStateController(initialLanguageCode: 'ar');
        await tester.pumpWidget(
          AppStateScope(
            controller: controller,
            child: const MaterialApp(
              locale: Locale('ar'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: Directionality(
                textDirection: TextDirection.rtl,
                child: BookingScreen(
                  lotId: 'lot_01',
                  slotId: 'A01',
                  pricePerHour: 100.0,
                  firebaseAvailable: false,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('بيانات الدفع'), findsOneWidget);
        for (final key in <String>[
          'card_number_field',
          'card_expiry_field',
          'card_cvv_field',
        ]) {
          final dir = tester.widget<Directionality>(
            find
                .ancestor(
                  of: find.byKey(Key(key)),
                  matching: find.byType(Directionality),
                )
                .first,
          );
          expect(dir.textDirection, TextDirection.ltr, reason: '$key must be LTR');
        }
        expect(tester.takeException(), isNull);
      },
    );
  });
}
