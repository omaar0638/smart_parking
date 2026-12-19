import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_parking/core/app_config.dart';
import 'package:smart_parking/core/app_localizations.dart';
import 'package:smart_parking/core/app_state_controller.dart';
import 'package:smart_parking/models/booking_model.dart';
import 'package:smart_parking/models/parking_slot_model.dart';
import 'package:smart_parking/models/user_model.dart';
import 'package:smart_parking/screens/manager/manager_dashboard_screen.dart';
import 'package:smart_parking/services/local_cache_service.dart';
import 'package:smart_parking/widgets/parking_seed_data.dart';

void main() {
  group('Full Control Audit Regressions', () {
    test(
      'AppStateController.resetUserSession clears user data while preserving language and theme',
      () {
        final controller = AppStateController();
        controller.setLanguageCode('tr');
        controller.setThemeMode(ThemeMode.dark);
        controller.updateProfile(
          fullName: 'Alice Owner',
          phone: '+90 500 111 2233',
          defaultPlateNumber: '06ALI99',
        );
        controller.addVehicle(
          plateNumber: '34SEC01',
          label: 'Private Sedan',
          setAsDefault: true,
        );
        controller.addMockCard(
          brand: 'Troy',
          cardNumberOrLast4: '9988',
          expiry: '12/30',
        );
        controller.addBookingRecord(
          LocalBookingRecord(
            booking: BookingModel(
              bookingId: 'BK-USER-A',
              userId: 'uid_a',
              lotId: 'lot_01',
              slotId: 'A03',
              startTime: DateTime.utc(2026, 12, 19, 10),
              endTime: DateTime.utc(2026, 12, 19, 12),
              totalPrice: 20.0,
              paymentStatus: PaymentStatus.paid,
              bookingStatus: BookingStatus.active,
              qrCode: 'SPMS|BK-USER-A|lot_01|A03|1',
              plateNumber: '34SEC01',
              createdAt: DateTime.utc(2026, 12, 19, 10),
            ),
            facilityName: 'Central Plaza Smart Garage',
            slotType: SlotType.standard,
            plateNumber: '34SEC01',
            durationHours: 2,
          ),
        );

        controller.resetUserSession();

        // User-scoped state is wiped cleanly.
        expect(controller.fullName, 'Preview Driver');
        expect(controller.defaultPlateNumber, '34SPM101');
        expect(controller.vehicles.any((v) => v.plateNumber == '34SEC01'), isFalse);
        expect(controller.paymentMethods.any((p) => p.maskedLabel.contains('9988')), isFalse);
        expect(controller.allBookings.any((b) => b.booking.bookingId == 'BK-USER-A'), isFalse);
        expect(controller.previewSlotOverridesForLot('lot_01'), isEmpty);

        // App-wide UI preferences remain intact.
        expect(controller.languageCode, 'tr');
        expect(controller.themeMode, ThemeMode.dark);
      },
    );

    test(
      'AppConfig.isOwner strictly blocks spoofed emails and admin enum values',
      () {
        final spoofedAdmin = UserModel(
          uid: 'attacker_01',
          fullName: 'Attacker',
          email: 'adminparq@gmail.com.evil.com',
          phone: '',
          plateNumber: '',
          role: UserRole.admin,
          directoryRole: 'owner',
          createdAt: DateTime.utc(2026, 12, 19),
        );

        expect(AppConfig.isOwner(userProfile: spoofedAdmin), isFalse);
        expect(AppConfig.isOwnerEmail('admin@parq.com'), isFalse);
        expect(AppConfig.isOwnerEmail('  AdminParq@Gmail.com  '), isTrue);
        expect(AppConfig.isOwnerEmail(''), isFalse);
        expect(AppConfig.isOwnerEmail(null), isFalse);
      },
    );

    test(
      'LocalCacheService rejects malformed, NaN, and out-of-range coordinates safely',
      () {
        expect(
          CachedMapCamera.tryFromJson(<String, dynamic>{
            'lat': double.nan,
            'lng': 32.85,
            'zoom': 14.0,
          }),
          isNull,
        );
        expect(
          CachedMapCamera.tryFromJson(<String, dynamic>{
            'lat': 120.0,
            'lng': 32.85,
            'zoom': 14.0,
          }),
          isNull,
        );
        expect(
          CachedLotSnapshot.tryFromJson(<String, dynamic>{
            'id': 'lot_bad',
            'name': 'Bad Lot',
            'lat': double.infinity,
            'lng': 32.85,
            'totalCount': 10,
            'vacantCount': 5,
          }),
          isNull,
        );
        expect(
          CachedLotSnapshot.tryFromJson(<String, dynamic>{
            'id': 'lot_neg',
            'name': 'Negative Lot',
            'lat': 39.92,
            'lng': 32.85,
            'totalCount': 10,
            'vacantCount': -3,
          }),
          isNull,
        );

        final clamped = CachedLotSnapshot.tryFromJson(<String, dynamic>{
          'id': 'lot_clamp',
          'name': 'Clamped Lot',
          'lat': 39.92,
          'lng': 32.85,
          'totalCount': 10,
          'vacantCount': 99,
          'pricePerHour': -5.0,
        });
        expect(clamped, isNotNull);
        expect(clamped!.vacantCount, 10);
        expect(clamped.pricePerHour, 15.0);
      },
    );

    test(
      'validateQrGateTicket rejects oversized/control-char payloads and localizes Turkish directions',
      () {
        final now = DateTime.utc(2026, 12, 19, 12, 0);
        final validBooking = BookingModel(
          bookingId: 'BK-TR-01',
          userId: 'u_driver',
          lotId: 'lot_01',
          slotId: 'B02',
          startTime: now.subtract(const Duration(minutes: 10)),
          endTime: now.add(const Duration(hours: 2)),
          totalPrice: 12.0,
          paymentStatus: PaymentStatus.paid,
          bookingStatus: BookingStatus.active,
          qrCode: 'SPMS|BK-TR-01|lot_01|B02|1',
          createdAt: now.subtract(const Duration(minutes: 10)),
        );

        final oversized = validateQrGateTicket(
          rawInput: 'A' * 300,
          bookings: <BookingModel>[validBooking],
          now: now,
          languageCode: 'tr',
        );
        expect(oversized.isGranted, isFalse);
        expect(oversized.failureReasonKey, 'qrReasonNotFound');

        final controlChars = validateQrGateTicket(
          rawInput: 'BK-TR-01\nINJECT',
          bookings: <BookingModel>[validBooking],
          now: now,
          languageCode: 'tr',
        );
        expect(controlChars.isGranted, isFalse);

        final grantedTr = validateQrGateTicket(
          rawInput: 'SPMS|BK-TR-01|lot_01|B02|1',
          bookings: <BookingModel>[validBooking],
          now: now,
          lotSlots: ParkingSeedData.slotsForLot('lot_01'),
          languageCode: 'tr',
        );
        expect(grantedTr.isGranted, isTrue);
        expect(grantedTr.directions, contains('Merkez EV 22kW Adasına'));
      },
    );

    testWidgets(
      'Turkish Material/Cupertino delegates render showDatePicker and showTimePicker cleanly without errors',
      (tester) async {
        final controller = AppStateController(initialLanguageCode: 'tr');

        await tester.pumpWidget(
          AppStateScope(
            controller: controller,
            child: MaterialApp(
              locale: const Locale('tr'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: Builder(
                builder: (context) => Scaffold(
                  body: Column(
                    children: [
                      ElevatedButton(
                        key: const Key('open_tr_date_picker'),
                        onPressed: () {
                          showDatePicker(
                            context: context,
                            initialDate: DateTime(2026, 12, 19),
                            firstDate: DateTime(2026, 1, 1),
                            lastDate: DateTime(2027, 12, 31),
                          );
                        },
                        child: const Text('Tarih'),
                      ),
                      ElevatedButton(
                        key: const Key('open_tr_time_picker'),
                        onPressed: () {
                          showTimePicker(
                            context: context,
                            initialTime: const TimeOfDay(hour: 14, minute: 30),
                          );
                        },
                        child: const Text('Saat'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Open Turkish DatePicker and verify authentic Turkish strings + no exceptions.
        await tester.tap(find.byKey(const Key('open_tr_date_picker')));
        await tester.pumpAndSettle();
        expect(find.text('Tarih seçin'), findsOneWidget);
        expect(find.text('Tamam'), findsOneWidget);
        expect(find.text('İptal'), findsOneWidget);
        expect(find.text('Aralık 2026'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('İptal'));
        await tester.pumpAndSettle();

        // Open Turkish TimePicker and verify authentic Turkish strings + no exceptions.
        await tester.tap(find.byKey(const Key('open_tr_time_picker')));
        await tester.pumpAndSettle();
        expect(find.text('Saat seçin'), findsOneWidget);
        expect(find.text('Tamam'), findsOneWidget);
        expect(find.text('İptal'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('İptal'));
        await tester.pumpAndSettle();
      },
    );
  });
}
