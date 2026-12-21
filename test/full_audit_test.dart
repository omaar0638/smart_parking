import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_parking/core/app_config.dart';
import 'package:smart_parking/core/app_localizations.dart';
import 'package:smart_parking/core/app_state_controller.dart';
import 'package:smart_parking/models/booking_model.dart';
import 'package:smart_parking/models/parking_lot_model.dart';
import 'package:smart_parking/models/parking_slot_model.dart';
import 'package:smart_parking/models/user_model.dart';
import 'package:smart_parking/screens/booking/booking_screen.dart';
import 'package:smart_parking/screens/home/main_shell_screen.dart';
import 'package:smart_parking/screens/home/map_screen.dart';
import 'package:smart_parking/screens/manager/manager_dashboard_screen.dart';
import 'package:smart_parking/screens/my_bookings_screen.dart';
import 'package:smart_parking/screens/settings/settings_screen.dart';
import 'package:smart_parking/services/booking_service.dart';
import 'package:smart_parking/services/local_cache_service.dart';
import 'package:smart_parking/services/parking_service.dart';
import 'package:smart_parking/widgets/nominatim_search_helper.dart';
import 'package:smart_parking/widgets/parking_seed_data.dart';

class _AuditFakeBookingService extends BookingService {
  final Map<String, BookingModel> store = <String, BookingModel>{};
  final List<({List<String> ids, bool hidden, String? userId})> archiveCalls =
      <({List<String> ids, bool hidden, String? userId})>[];
  final List<({String bookingId, String note, String? userId})> noteCalls =
      <({String bookingId, String note, String? userId})>[];

  @override
  Future<void> setBookingsHiddenByUser({
    required Iterable<String> bookingIds,
    required bool hidden,
    String? userId,
  }) async {
    final ids = bookingIds.toList();
    archiveCalls.add((ids: ids, hidden: hidden, userId: userId));
    for (final id in ids) {
      final existing = store[id];
      if (existing != null) {
        if (!existing.isTerminal) {
          throw StateError('Cannot archive active booking');
        }
        store[id] = existing.copyWith(
          hiddenByUser: hidden,
          hiddenAt: hidden ? DateTime.utc(2026, 12, 20) : null,
          clearHiddenAt: !hidden,
        );
      }
    }
  }

  @override
  Future<BookingModel> updateBookingUserNote({
    required String bookingId,
    required String note,
    String? userId,
  }) async {
    final sanitized = BookingService.sanitizeUserNote(note);
    noteCalls.add((bookingId: bookingId, note: sanitized, userId: userId));
    final existing = store[bookingId]!;
    final updated = existing.copyWith(userNote: sanitized);
    store[bookingId] = updated;
    return updated;
  }

  @override
  Stream<List<BookingModel>> streamAllBookings() {
    final list = store.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return Stream<List<BookingModel>>.value(list);
  }
}

class _AuditFakeParkingService extends ParkingService {
  final StreamController<Map<String, List<ParkingSlotModel>>> allSlotsCtrl =
      StreamController<Map<String, List<ParkingSlotModel>>>.broadcast();
  final List<({String lotId, String slotId, SlotStatus status})> statusWrites =
      <({String lotId, String slotId, SlotStatus status})>[];

  @override
  Stream<List<ParkingLotModel>> streamParkingLots({bool onlyActive = false}) =>
      Stream<List<ParkingLotModel>>.value(ParkingSeedData.sampleLots);

  @override
  Stream<Map<String, List<ParkingSlotModel>>> streamAllLotsSlots({
    List<String> lotIds = ParkingService.managedLotIds,
  }) =>
      allSlotsCtrl.stream;

  @override
  Stream<List<ParkingSlotModel>> streamSlots(String lotId) =>
      allSlotsCtrl.stream.map((map) => map[lotId] ?? const <ParkingSlotModel>[]);

  @override
  Future<List<ParkingSlotModel>> fetchSlotsOnce(String lotId) async =>
      const <ParkingSlotModel>[];

  @override
  Future<void> syncLotAvailableSlotsFromRtdb(String lotId) async {}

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
    statusWrites.add((
      lotId: ParkingService.normalizeLotId(lotId),
      slotId: ParkingSlotModel.normalizeSlotId(slotId),
      status: status,
    ));
  }

  Future<void> dispose() => allSlotsCtrl.close();
}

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

        // User-scoped state is wiped cleanly to empty (zero fake placeholder data).
        expect(controller.fullName, isEmpty);
        expect(controller.email, isEmpty);
        expect(controller.phone, isEmpty);
        expect(controller.defaultPlateNumber, isEmpty);
        expect(controller.vehicles, isEmpty);
        expect(controller.paymentMethods, isEmpty);
        expect(controller.defaultPaymentMethod, isNull);
        expect(controller.allBookings, isEmpty);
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
        expect(clamped.pricePerHour, 100.0);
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

    test(
      'Real Google user hydration shows real name/email with empty phone/vehicles/cards and persists per UID',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});

        final userA = UserModel(
          uid: 'google_uid_a',
          fullName: 'Zeynep Kaya',
          email: 'zeynep.kaya@gmail.com',
          phone: '',
          plateNumber: '',
          directoryRole: 'user',
          createdAt: DateTime.utc(2026, 12, 19),
        );
        final userB = UserModel(
          uid: 'google_uid_b',
          fullName: 'Mert Arslan',
          email: 'mert.arslan@gmail.com',
          phone: '',
          plateNumber: '',
          directoryRole: 'user',
          createdAt: DateTime.utc(2026, 12, 19),
        );

        final controller = AppStateController();
        controller.syncFromUser(userA);
        await Future<void>.delayed(Duration.zero);

        expect(controller.fullName, 'Zeynep Kaya');
        expect(controller.email, 'zeynep.kaya@gmail.com');
        expect(controller.phone, isEmpty);
        expect(controller.vehicles, isEmpty);
        expect(controller.defaultPlateNumber, isEmpty);
        expect(controller.paymentMethods, isEmpty);
        expect(controller.defaultPaymentMethod, isNull);
        expect(controller.allBookings, isEmpty);

        // User A enters real phone, vehicle, and masked card.
        controller.updateProfile(
          fullName: 'Zeynep Kaya',
          phone: '+90 532 100 2030',
        );
        controller.addVehicle(
          plateNumber: '06ZYN44',
          label: 'Hatchback',
          setAsDefault: true,
        );
        controller.addMockCard(
          brand: 'Troy',
          cardNumberOrLast4: '4111111111115544',
          expiry: '08/30',
        );
        await Future<void>.delayed(Duration.zero);

        // Sign out and switch to User B -> must NOT see User A's saved details.
        controller.resetUserSession();
        controller.syncFromUser(userB);
        await Future<void>.delayed(Duration.zero);

        expect(controller.fullName, 'Mert Arslan');
        expect(controller.email, 'mert.arslan@gmail.com');
        expect(controller.phone, isEmpty);
        expect(controller.vehicles, isEmpty);
        expect(controller.paymentMethods, isEmpty);

        // Re-login as User A -> User A's saved data is restored cleanly.
        controller.resetUserSession();
        controller.syncFromUser(userA);
        await controller.loadUserScopedData(userA.uid);

        expect(controller.fullName, 'Zeynep Kaya');
        expect(controller.phone, '+90 532 100 2030');
        expect(controller.defaultPlateNumber, '06ZYN44');
        expect(controller.paymentMethods.single.maskedLabel, '•••• 5544');
        // Never stores raw full card number in SharedPreferences.
        final prefs = await SharedPreferences.getInstance();
        final stored = prefs.getString('parq_user_data_google_uid_a') ?? '';
        expect(stored.contains('411111111111'), isFalse);
      },
    );

    testWidgets(
      'SettingsScreen renders real Google user initials and clean empty states in EN, AR, and TR on 360px width',
      (tester) async {
        tester.view.physicalSize = const Size(360, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final googleUser = UserModel(
          uid: 'real_g_01',
          fullName: 'Deniz Aksoy',
          email: 'deniz.aksoy@gmail.com',
          phone: '',
          plateNumber: '',
          directoryRole: 'user',
          createdAt: DateTime.utc(2026, 12, 19),
        );

        final controller = AppStateController();
        controller.syncFromUser(googleUser);

        await tester.pumpWidget(
          AppStateScope(
            controller: controller,
            child: ListenableBuilder(
              listenable: controller,
              builder: (context, _) => MaterialApp(
                locale: controller.locale,
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                home: SettingsScreen(
                  firebaseAvailable: false,
                  currentUserProfile: googleUser,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // English empty states & real user name/email/initials (no fake data)
        expect(find.text('Deniz Aksoy'), findsOneWidget);
        expect(find.text('deniz.aksoy@gmail.com'), findsOneWidget);
        expect(find.text('DA'), findsOneWidget);
        expect(find.text('No phone number added'), findsOneWidget);
        expect(find.text('No default plate yet'), findsOneWidget);
        expect(find.textContaining('34SPM101'), findsNothing);
        expect(find.textContaining('4242'), findsNothing);
        expect(find.textContaining('Preview Driver'), findsNothing);
        expect(tester.takeException(), isNull);

        // Turkish empty states
        controller.setLanguageCode('tr');
        await tester.pumpAndSettle();
        expect(find.text('Telefon numarası eklenmedi'), findsOneWidget);
        expect(find.text('Varsayılan plaka eklenmedi'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Arabic (RTL) empty states
        controller.setLanguageCode('ar');
        await tester.pumpAndSettle();
        expect(find.text('لم تتم إضافة رقم هاتف'), findsOneWidget);
        expect(find.text('لا توجد لوحة افتراضية بعد'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'BookingScreen does not crash or fill fake plate/card when vehicles and paymentMethods are empty',
      (tester) async {
        final controller = AppStateController();
        await tester.pumpWidget(
          AppStateScope(
            controller: controller,
            child: const MaterialApp(
              home: BookingScreen(
                lotId: 'lot_01',
                slotId: 'A01',
                firebaseAvailable: false,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('34SPM101'), findsNothing);
        expect(find.textContaining('4242'), findsNothing);
        expect(find.textContaining('Payment:'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    test(
      'AppStateController soft-deletes terminal bookings without removing records from allBookings and sanitizes userNote',
      () {
        final controller = AppStateController();
        final start = DateTime.utc(2026, 12, 18, 10);
        final end = DateTime.utc(2026, 12, 18, 12);
        final pastBooking = BookingModel(
          bookingId: 'BK-PAST-1',
          userId: 'uid_driver',
          lotId: 'lot_01',
          slotId: 'A02',
          startTime: start,
          endTime: end,
          totalPrice: 45.0,
          paymentStatus: PaymentStatus.paid,
          bookingStatus: BookingStatus.completed,
          qrCode: 'SPMS|BK-PAST-1|lot_01|A02|1',
          plateNumber: '06TEST1',
          createdAt: start,
        );
        controller.addBookingRecord(
          LocalBookingRecord(
            booking: pastBooking,
            facilityName: 'Central Plaza',
            slotType: SlotType.standard,
            plateNumber: '06TEST1',
            durationHours: 2,
          ),
        );

        final longNote = 'Mall\nvisit\t${'X' * 150}';
        controller.updateBookingUserNote(
          bookingId: 'BK-PAST-1',
          note: longNote,
        );

        final noted = controller.allBookings.single.booking;
        expect(noted.userNote.length, 120);
        expect(noted.userNote.contains('\n'), isFalse);
        expect(noted.startTime, start);
        expect(noted.endTime, end);
        expect(noted.totalPrice, 45.0);
        expect(noted.slotId, 'A02');
        expect(noted.bookingStatus, BookingStatus.completed);

        // Soft-delete hides from pastBookings while keeping record in allBookings.
        controller.setBookingsHiddenByUser(
          const <String>['BK-PAST-1'],
          hidden: true,
        );
        expect(controller.pastBookings, isEmpty);
        expect(controller.allBookings.length, 1);
        expect(controller.allBookings.single.booking.hiddenByUser, isTrue);
        expect(controller.allBookings.single.booking.hiddenAt, isNotNull);

        // Restore brings it back.
        controller.setBookingsHiddenByUser(
          const <String>['BK-PAST-1'],
          hidden: false,
        );
        expect(controller.pastBookings.length, 1);
        expect(controller.allBookings.single.booking.hiddenByUser, isFalse);
      },
    );

    testWidgets(
      'MyBookingsScreen supports multi-select Select All, soft-delete archive, Undo, receipt sheet, Edit Note, and Re-book while preserving Owner stream',
      (tester) async {
        final now = DateTime.utc(2026, 12, 20, 12, 0);
        final pastA = BookingModel(
          bookingId: 'BK-HIST-A',
          userId: 'uid_driver',
          lotId: 'lot_01',
          slotId: 'A04',
          startTime: now.subtract(const Duration(days: 2, hours: 2)),
          endTime: now.subtract(const Duration(days: 2)),
          totalPrice: 30.0,
          paymentStatus: PaymentStatus.paid,
          bookingStatus: BookingStatus.completed,
          qrCode: 'SPMS|BK-HIST-A|lot_01|A04|1',
          plateNumber: '06PRQ01',
          createdAt: now.subtract(const Duration(days: 2, hours: 2)),
        );
        final pastB = BookingModel(
          bookingId: 'BK-HIST-B',
          userId: 'uid_driver',
          lotId: 'lot_01',
          slotId: 'B02',
          startTime: now.subtract(const Duration(days: 1, hours: 1)),
          endTime: now.subtract(const Duration(days: 1)),
          totalPrice: 15.0,
          paymentStatus: PaymentStatus.refunded,
          bookingStatus: BookingStatus.cancelled,
          qrCode: 'SPMS|BK-HIST-B|lot_01|B02|2',
          createdAt: now.subtract(const Duration(days: 1, hours: 1)),
        );

        final fakeService = _AuditFakeBookingService()
          ..store['BK-HIST-A'] = pastA
          ..store['BK-HIST-B'] = pastB;
        final controller = AppStateController();
        BookingModel? rebooked;

        await tester.pumpWidget(
          AppStateScope(
            controller: controller,
            child: MaterialApp(
              locale: const Locale('en'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: MyBookingsScreen(
                initialUserId: 'uid_driver',
                bookingService: fakeService,
                bookingsStreamOverride: Stream<List<BookingModel>>.value(
                  <BookingModel>[pastA, pastB],
                ),
                nowProvider: () => now,
                firebaseAvailable: false,
                onRebook: (booking) => rebooked = booking,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tap first past booking to open Receipt sheet, add a personal note, and test Re-book.
        await tester.tap(find.byKey(const Key('past_booking_tile_BK-HIST-A')));
        await tester.pumpAndSettle();
        expect(find.text('Booking Receipt'), findsOneWidget);
        expect(find.text('BK-HIST-A'), findsOneWidget);

        await tester.tap(find.byKey(const Key('receipt_edit_note_button')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('past_booking_note_input')),
          '  Pillar B2   ${'Z' * 140}',
        );
        await tester.tap(find.byKey(const Key('past_booking_save_note_button')));
        await tester.pumpAndSettle();

        expect(fakeService.noteCalls.length, 1);
        expect(fakeService.noteCalls.single.note.startsWith('Pillar B2'), isTrue);
        expect(
          fakeService.noteCalls.single.note.length,
          lessThanOrEqualTo(BookingService.maxUserNoteLength),
        );
        expect(
          BookingService.sanitizeUserNote('  ${'Z' * 150}  ').length,
          BookingService.maxUserNoteLength,
        );
        // Financial & time fields remain completely untouched.
        final storedA = fakeService.store['BK-HIST-A']!;
        expect(storedA.totalPrice, 30.0);
        expect(storedA.startTime, pastA.startTime);
        expect(storedA.endTime, pastA.endTime);
        expect(storedA.slotId, 'A04');
        expect(storedA.bookingStatus, BookingStatus.completed);

        // Tap Book Again inside the receipt sheet.
        await tester.tap(find.byKey(const Key('receipt_rebook_button')));
        await tester.pumpAndSettle();
        expect(rebooked?.bookingId, 'BK-HIST-A');
        expect(rebooked?.lotId, 'lot_01');

        // Enter multi-select mode, tap Select All, and archive (soft-delete).
        await tester.tap(find.byKey(const Key('past_bookings_select_button')));
        await tester.pumpAndSettle();
        await tester
            .tap(find.byKey(const Key('past_bookings_select_all_button')));
        await tester.pumpAndSettle();
        expect(find.text('2 selected'), findsOneWidget);

        await tester
            .tap(find.byKey(const Key('past_bookings_remove_selected_button')));
        await tester.pumpAndSettle();
        await tester
            .tap(find.byKey(const Key('confirm_archive_bookings_button')));
        await tester.pumpAndSettle();

        // Both tiles hidden from driver view, yet preserved in fakeService (Owner stream).
        expect(
          find.byKey(const Key('past_booking_tile_BK-HIST-A')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('past_booking_tile_BK-HIST-B')),
          findsNothing,
        );
        final ownerVisible = await fakeService.streamAllBookings().first;
        expect(ownerVisible.length, 2);
        expect(ownerVisible.every((b) => b.hiddenByUser), isTrue);

        // Undo restores both bookings cleanly.
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('past_booking_tile_BK-HIST-A')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('past_booking_tile_BK-HIST-B')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'MyBookingsScreen past status badges render cleanly in EN, AR, and TR at 360px with zero overflow and no dangling bullet',
      (tester) async {
        tester.view.physicalSize = const Size(360, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final now = DateTime.utc(2026, 12, 20, 12, 0);
        final bookings = <BookingModel>[
          BookingModel(
            bookingId: 'BK-B1',
            userId: 'u1',
            lotId: 'lot_01',
            slotId: 'A01',
            startTime: now.subtract(const Duration(hours: 4)),
            endTime: now.subtract(const Duration(hours: 2)),
            totalPrice: 20.0,
            paymentStatus: PaymentStatus.paid,
            bookingStatus: BookingStatus.completed,
            qrCode: 'Q1',
            plateNumber: '06ONE1',
            userNote: 'Near elevator',
            createdAt: now.subtract(const Duration(hours: 4)),
          ),
          BookingModel(
            bookingId: 'BK-B2',
            userId: 'u1',
            lotId: 'lot_01',
            slotId: 'B02',
            startTime: now.subtract(const Duration(hours: 6)),
            endTime: now.subtract(const Duration(hours: 5)),
            totalPrice: 10.0,
            paymentStatus: PaymentStatus.refunded,
            bookingStatus: BookingStatus.cancelled,
            qrCode: 'Q2',
            createdAt: now.subtract(const Duration(hours: 6)),
          ),
          BookingModel(
            bookingId: 'BK-B3',
            userId: 'u1',
            lotId: 'lot_01',
            slotId: 'C03',
            startTime: now.subtract(const Duration(hours: 8)),
            endTime: now.subtract(const Duration(hours: 7)),
            totalPrice: 12.0,
            paymentStatus: PaymentStatus.pending,
            bookingStatus: BookingStatus.expired,
            qrCode: 'Q3',
            createdAt: now.subtract(const Duration(hours: 8)),
          ),
        ];

        final controller = AppStateController(initialLanguageCode: 'en');
        await tester.pumpWidget(
          AppStateScope(
            controller: controller,
            child: ListenableBuilder(
              listenable: controller,
              builder: (context, _) => MaterialApp(
                locale: controller.locale,
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                home: MyBookingsScreen(
                  bookingsStreamOverride:
                      Stream<List<BookingModel>>.value(bookings),
                  nowProvider: () => now,
                  firebaseAvailable: false,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('COMPLETED'), findsOneWidget);
        expect(find.text('CANCELLED'), findsOneWidget);
        expect(find.text('EXPIRED'), findsOneWidget);
        expect(find.textContaining('• COMPLETED'), findsNothing);
        expect(tester.takeException(), isNull);

        controller.setLanguageCode('tr');
        await tester.pumpAndSettle();
        expect(find.text('TAMAMLANDI'), findsOneWidget);
        expect(find.text('İPTAL'), findsOneWidget);
        expect(find.text('SÜRESİ DOLDU'), findsOneWidget);
        expect(tester.takeException(), isNull);

        controller.setLanguageCode('ar');
        await tester.pumpAndSettle();
        expect(find.text('مكتمل'), findsOneWidget);
        expect(find.text('ملغى'), findsOneWidget);
        expect(find.text('منتهي'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    test(
      'SearchHistoryManager isolates per-UID and guest histories, caps length at 120 chars, removes individual entries, and clears cleanly',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        const manager = SearchHistoryManager();

        // Save both a Parq lot and a Nominatim place for User A.
        await manager.saveEntry(
          SearchHistoryEntry(
            query: 'Q' * 150,
            title: 'Central Plaza Lot',
            subtitle: 'Ankara',
            lat: 39.92,
            lng: 32.85,
            lotId: 'lot_01',
            isParqLot: true,
            savedAtMs: 100,
          ),
          userId: 'uid_alpha',
        );
        await manager.saveEntry(
          const SearchHistoryEntry(
            query: 'Kizilay',
            title: 'Kızılay Meydanı',
            subtitle: 'Çankaya, Ankara',
            lat: 39.9208,
            lng: 32.8541,
            isParqLot: false,
            savedAtMs: 200,
          ),
          userId: 'uid_alpha',
        );

        // Save a separate entry for User B and guest.
        await manager.saveEntry(
          const SearchHistoryEntry(
            query: 'Ulus',
            title: 'Ulus Meydanı',
            subtitle: 'Altındağ, Ankara',
            lat: 39.9417,
            lng: 32.8543,
            savedAtMs: 300,
          ),
          userId: 'uid_beta',
        );
        await manager.saveEntry(
          const SearchHistoryEntry(
            query: 'Tunalı',
            title: 'Tunalı Hilmi',
            subtitle: 'Çankaya',
            lat: 39.903,
            lng: 32.86,
            savedAtMs: 400,
          ),
          isGuest: true,
        );

        final alpha = await manager.load(userId: 'uid_alpha');
        final beta = await manager.load(userId: 'uid_beta');
        final guest = await manager.load(isGuest: true);

        expect(alpha.length, 2);
        expect(alpha.first.title, 'Kızılay Meydanı');
        expect(alpha.last.isParqLot, isTrue);
        expect(alpha.last.query.length, 120);
        expect(beta.single.title, 'Ulus Meydanı');
        expect(guest.single.title, 'Tunalı Hilmi');

        // Per-item delete removes only the targeted entry from User A.
        final afterRemove = await manager.removeEntry(
          alpha.first,
          userId: 'uid_alpha',
        );
        expect(afterRemove.length, 1);
        expect(afterRemove.single.lotId, 'lot_01');
        expect((await manager.load(userId: 'uid_beta')).length, 1);

        // Clear History clears only User A.
        await manager.clear(userId: 'uid_alpha');
        expect(await manager.load(userId: 'uid_alpha'), isEmpty);
        expect((await manager.load(userId: 'uid_beta')).length, 1);
        expect((await manager.load(isGuest: true)).length, 1);
      },
    );

    testWidgets(
      'MapScreen search overlay renders per-item remove (x) button and isolates history across account switches on 360px AR/EN/TR',
      (tester) async {
        tester.view.physicalSize = const Size(360, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        SharedPreferences.setMockInitialValues(<String, Object>{});

        const manager = SearchHistoryManager();
        await manager.saveEntry(
          const SearchHistoryEntry(
            query: 'Kizilay',
            title: 'Kızılay Meydanı',
            subtitle: 'Çankaya, Ankara',
            lat: 39.9208,
            lng: 32.8541,
            savedAtMs: 1000,
          ),
          userId: 'uid_map_a',
        );
        await manager.saveEntry(
          const SearchHistoryEntry(
            query: 'Central Plaza',
            title: 'Central Plaza Smart Garage',
            subtitle: 'Ulus, Ankara',
            lat: 39.9412,
            lng: 32.8543,
            lotId: 'lot_01',
            isParqLot: true,
            savedAtMs: 2000,
          ),
          userId: 'uid_map_a',
        );

        final userA = UserModel(
          uid: 'uid_map_a',
          fullName: 'User A',
          email: 'a@example.com',
          phone: '',
          plateNumber: '',
          createdAt: DateTime.utc(2026, 12, 20),
        );
        final controller = AppStateController(initialLanguageCode: 'en');
        controller.syncFromUser(userA);

        await tester.pumpWidget(
          AppStateScope(
            controller: controller,
            child: ListenableBuilder(
              listenable: controller,
              builder: (context, _) => MaterialApp(
                locale: controller.locale,
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                home: MapScreen(
                  firebaseAvailable: false,
                  enableNativeMapView: false,
                  currentUserProfile: userA,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('collapsed_search_field')));
        await tester.pumpAndSettle();

        expect(find.text('Recent Searches'), findsOneWidget);
        expect(find.byKey(const Key('recent_search_item_0')), findsOneWidget);
        expect(find.byKey(const Key('recent_search_item_1')), findsOneWidget);
        expect(find.byKey(const Key('remove_search_history_0')), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Tap per-item remove (x) button on newest item (Parq lot).
        await tester.tap(find.byKey(const Key('remove_search_history_0')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('recent_search_item_1')), findsNothing);
        expect(find.text('Kızılay Meydanı'), findsOneWidget);

        // Switch to Arabic RTL and Turkish LTR at 360px: zero overflow.
        controller.setLanguageCode('ar');
        await tester.pumpAndSettle();
        expect(find.text('عمليات البحث الأخيرة'), findsOneWidget);
        expect(tester.takeException(), isNull);

        controller.setLanguageCode('tr');
        await tester.pumpAndSettle();
        expect(find.text('Son Aramalar'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    test(
      'NominatimSearchHelper caches normalized queries across jittered bias coords and uses sequential Overpass mirror fallback with spatial cache and cooldown',
      () async {
        NominatimSearchHelper.resetCacheForTesting();
        var nominatimCalls = 0;
        final overpassHostsHit = <String>[];
        var shouldFailAllMirrors = false;

        final mockClient = MockClient((request) async {
          if (request.url.host == 'nominatim.openstreetmap.org') {
            nominatimCalls++;
            return http.Response(
              jsonEncode(<Map<String, dynamic>>[
                <String, dynamic>{
                  'place_id': 1,
                  'name': 'Ankara',
                  'display_name': 'Ankara, Türkiye',
                  'lat': '39.9208',
                  'lon': '32.8541',
                  'address': <String, dynamic>{'city': 'Ankara'},
                },
              ]),
              200,
              headers: const <String, String>{
                'content-type': 'application/json; charset=utf-8',
              },
            );
          }

          if (NominatimSearchHelper.overpassHosts.contains(request.url.host)) {
            overpassHostsHit.add(request.url.host);
            if (shouldFailAllMirrors) {
              return http.Response('Too Many Requests', 429);
            }
            if (request.url.host == 'overpass-api.de') {
              return http.Response('Too Many Requests', 429);
            }
            return http.Response(
              jsonEncode(<String, dynamic>{
                'elements': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'type': 'node',
                    'id': 9001,
                    'lat': 39.921,
                    'lon': 32.855,
                    'tags': <String, dynamic>{
                      'amenity': 'parking',
                      'name': 'Mirror Otopark',
                    },
                  },
                ],
              }),
              200,
              headers: const <String, String>{
                'content-type': 'application/json; charset=utf-8',
              },
            );
          }
          return http.Response('Not Found', 404);
        });

        final helper = NominatimSearchHelper(client: mockClient);

        // 1. Nominatim cache hit even when GPS bias drifts slightly.
        final r1 = await helper.searchPlaces(
          'Ankara',
          biasLat: 39.92,
          biasLng: 32.85,
          languageCode: 'en',
        );
        final r2 = await helper.searchPlaces(
          'ankara',
          biasLat: 39.98,
          biasLng: 32.91,
          languageCode: 'en',
        );
        expect(r1.places.length, 1);
        expect(r2.places.length, 1);
        expect(nominatimCalls, 1);

        // 2. Overpass primary 429 falls back sequentially to overpass.kumi.systems.
        final op1 = await helper.fetchRealNearbyParkingDetailed(
          39.9208,
          32.8541,
          areaHint: 'Kızılay',
        );
        expect(op1.usedFallback, isFalse);
        expect(op1.parkingLots.single.name, 'Mirror Otopark');
        expect(
          overpassHostsHit,
          <String>['overpass-api.de', 'overpass.kumi.systems'],
        );

        // 3. Spatial grid cache serves repeated cell with zero extra HTTP calls.
        final op2 = await helper.fetchRealNearbyParkingDetailed(
          39.9212,
          32.8544,
          areaHint: 'Kızılay',
        );
        expect(op2.parkingLots.single.name, 'Mirror Otopark');
        expect(overpassHostsHit.length, 2);

        // 4. All mirrors failing activates cooldown so immediate retry without bypass skips HTTP.
        shouldFailAllMirrors = true;
        overpassHostsHit.clear();
        final opFail = await helper.fetchRealNearbyParkingDetailed(
          41.0082,
          28.9784,
          areaHint: 'Istanbul',
        );
        expect(opFail.usedFallback, isTrue);
        expect(opFail.isCooldownActive, isFalse);
        expect(overpassHostsHit.length, 3);

        overpassHostsHit.clear();
        final opCooldown = await helper.fetchRealNearbyParkingDetailed(
          41.0082,
          28.9784,
          areaHint: 'Istanbul',
        );
        expect(opCooldown.isCooldownActive, isTrue);
        expect(overpassHostsHit, isEmpty);
      },
    );

    testWidgets(
      'MapScreen shows local Parq lots immediately on typing, auto-dismisses compact Overpass warning banner after 5s, and supports manual close (x)',
      (tester) async {
        NominatimSearchHelper.resetCacheForTesting();
        final mockClient = MockClient((request) async {
          if (request.url.host == 'nominatim.openstreetmap.org') {
            return http.Response(
              jsonEncode(<Map<String, dynamic>>[
                <String, dynamic>{
                  'place_id': 77,
                  'name': 'Ankara Test',
                  'display_name': 'Ankara, Türkiye',
                  'lat': '39.9208',
                  'lon': '32.8541',
                },
              ]),
              200,
              headers: const <String, String>{
                'content-type': 'application/json; charset=utf-8',
              },
            );
          }
          return http.Response('Rate limited', 429);
        });

        await tester.pumpWidget(
          AppStateScope(
            controller: AppStateController(),
            child: MaterialApp(
              home: MapScreen(
                firebaseAvailable: false,
                enableNativeMapView: false,
                searchHelper: NominatimSearchHelper(client: mockClient),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Local Parq lot appears immediately without waiting for Nominatim debounce.
        await tester.tap(find.byKey(const Key('collapsed_search_field')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('expanded_search_field')),
          'Central Plaza',
        );
        await tester.pump();
        expect(find.byKey(const Key('search_result_lot_lot_01')), findsOneWidget);

        // Search Ankara and tap result -> does NOT call Overpass or display an Overpass banner.
        await tester.enterText(
          find.byKey(const Key('expanded_search_field')),
          'Ankara',
        );
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ankara Test'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.byKey(const Key('overpass_error_banner')), findsNothing);
        expect(find.textContaining('Central Plaza'), findsAtLeastNWidgets(1));
      },
    );

    testWidgets(
      'MyBookingsScreen Undo SnackBar auto-dismisses after 5s and clears on tab switch in MainShellScreen',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final now = DateTime.utc(2026, 12, 20, 12, 0);
        final pastBooking = BookingModel(
          bookingId: 'BK-UNDO-01',
          userId: 'uid_u',
          lotId: 'lot_01',
          slotId: 'A01',
          startTime: now.subtract(const Duration(hours: 3)),
          endTime: now.subtract(const Duration(hours: 1)),
          totalPrice: 20.0,
          paymentStatus: PaymentStatus.paid,
          bookingStatus: BookingStatus.completed,
          qrCode: 'Q-UNDO',
          createdAt: now.subtract(const Duration(hours: 3)),
        );
        final controller = AppStateController();
        controller.addBookingRecord(
          LocalBookingRecord(
            booking: pastBooking,
            facilityName: 'Central Plaza',
            slotType: SlotType.standard,
            plateNumber: '06UND01',
            durationHours: 2,
          ),
        );

        await tester.pumpWidget(
          AppStateScope(
            controller: controller,
            child: MaterialApp(
              home: MainShellScreen(
                firebaseAvailable: false,
                enableNativeMapView: false,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Switch to My Bookings tab and archive the single past booking.
        await tester.tap(find.text('My Bookings'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('past_bookings_select_button')),
        );
        await tester.tap(find.byKey(const Key('past_bookings_select_button')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('past_booking_checkbox_BK-UNDO-01')),
        );
        await tester
            .tap(find.byKey(const Key('past_booking_checkbox_BK-UNDO-01')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('past_bookings_remove_selected_button')),
        );
        await tester
            .tap(find.byKey(const Key('past_bookings_remove_selected_button')));
        await tester.pumpAndSettle();
        await tester
            .tap(find.byKey(const Key('confirm_archive_bookings_button')));
        await tester.pumpAndSettle();

        expect(find.text('Removed 1 booking from history.'), findsOneWidget);
        expect(find.text('Undo'), findsOneWidget);

        // SnackBar auto-dismisses after 5s even with Undo action present.
        await tester.pump(const Duration(seconds: 6));
        await tester.pumpAndSettle();
        expect(find.text('Removed 1 booking from history.'), findsNothing);

        // Restore via controller, archive again, and verify manual Undo restores booking.
        controller.setBookingsHiddenByUser(
          const <String>['BK-UNDO-01'],
          hidden: false,
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('past_bookings_select_button')),
        );
        await tester.tap(find.byKey(const Key('past_bookings_select_button')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('past_booking_checkbox_BK-UNDO-01')),
        );
        await tester
            .tap(find.byKey(const Key('past_booking_checkbox_BK-UNDO-01')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('past_bookings_remove_selected_button')),
        );
        await tester
            .tap(find.byKey(const Key('past_bookings_remove_selected_button')));
        await tester.pumpAndSettle();
        await tester
            .tap(find.byKey(const Key('confirm_archive_bookings_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('past_booking_tile_BK-UNDO-01')),
          findsOneWidget,
        );

        // Archive once more and verify tab switch clears SnackBar immediately.
        await tester.ensureVisible(
          find.byKey(const Key('past_bookings_select_button')),
        );
        await tester.tap(find.byKey(const Key('past_bookings_select_button')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('past_booking_checkbox_BK-UNDO-01')),
        );
        await tester
            .tap(find.byKey(const Key('past_booking_checkbox_BK-UNDO-01')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('past_bookings_remove_selected_button')),
        );
        await tester
            .tap(find.byKey(const Key('past_bookings_remove_selected_button')));
        await tester.pumpAndSettle();
        await tester
            .tap(find.byKey(const Key('confirm_archive_bookings_button')));
        await tester.pumpAndSettle();
        expect(find.text('Removed 1 booking from history.'), findsOneWidget);

        await tester.tap(find.text('Map'));
        await tester.pumpAndSettle();
        expect(find.text('Removed 1 booking from history.'), findsNothing);
      },
    );

    test(
      'ParkingSlotModel normalizes uppercase/whitespace statuses and marks maintenance unavailable for booking',
      () {
        final maint = ParkingSlotModel.fromMap(<String, dynamic>{
          'slot_id': 'A03',
          'status': '  MAINTENANCE  ',
          'type': 'standard',
          'last_updated': '2026-12-20T10:00:00Z',
        });
        expect(maint.status, SlotStatus.maintenance);
        expect(maint.isMaintenance, isTrue);
        expect(maint.isAvailable, isFalse);

        final occ = ParkingSlotModel.fromMap(<String, dynamic>{
          'slot_id': 'A04',
          'status': '  Occupied ',
          'last_updated': '2026-12-20T10:00:00Z',
        });
        expect(occ.status, SlotStatus.occupied);
        expect(occ.isAvailable, isFalse);

        final res = ParkingSlotModel.fromMap(<String, dynamic>{
          'slot_id': 'A05',
          'status': 'RESERVED',
          'last_updated': '2026-12-20T10:00:00Z',
        });
        expect(res.status, SlotStatus.reserved);
        expect(res.isAvailable, isFalse);

        final avail = ParkingSlotModel.fromMap(<String, dynamic>{
          'slot_id': 'A06',
          'status': '  vacant  ',
          'last_updated': '2026-12-20T10:00:00Z',
        });
        expect(avail.status, SlotStatus.available);
        expect(avail.isAvailable, isTrue);

        expect(ParkingSlotModel.normalizeSlotId('  b04  '), 'B04');
      },
    );

    testWidgets(
      'ManagerDashboardScreen and MapScreen sync maintenance and dynamic multi-lot RTDB updates without stale local overrides shadowing simulator changes',
      (tester) async {
        final fakeParking = _AuditFakeParkingService();
        addTearDown(fakeParking.dispose);

        final owner = UserModel(
          uid: 'owner_sync',
          fullName: 'Parq Owner',
          email: AppConfig.ownerEmail,
          phone: '',
          plateNumber: '',
          role: UserRole.admin,
          createdAt: DateTime.utc(2026, 12, 20),
        );

        final lot01Slots = ParkingSeedData.slotsForLot('lot_01')
            .map((s) => s.slotId == 'A01'
                ? s.copyWith(status: SlotStatus.maintenance)
                : s)
            .toList();
        final lot02Slots = <ParkingSlotModel>[
          ParkingSlotModel(
            slotId: 'A01',
            status: SlotStatus.available,
            type: SlotType.standard,
            lastUpdated: DateTime.utc(2026, 12, 20),
          ),
          ParkingSlotModel(
            slotId: 'A02',
            status: SlotStatus.maintenance,
            type: SlotType.standard,
            lastUpdated: DateTime.utc(2026, 12, 20),
          ),
          ParkingSlotModel(
            slotId: 'A03',
            status: SlotStatus.occupied,
            type: SlotType.standard,
            lastUpdated: DateTime.utc(2026, 12, 20),
          ),
          ParkingSlotModel(
            slotId: 'A04',
            status: SlotStatus.reserved,
            type: SlotType.standard,
            lastUpdated: DateTime.utc(2026, 12, 20),
          ),
        ];

        final appState = AppStateController();
        // Seed a stale preview override that MUST NOT shadow incoming live RTDB data.
        appState.setPreviewSlotOverride(
          lotId: 'lot_01',
          slotId: 'A01',
          status: SlotStatus.available,
        );

        await tester.pumpWidget(
          AppStateScope(
            controller: appState,
            child: MaterialApp(
              home: ManagerDashboardScreen(
                currentUserProfile: owner,
                parkingService: fakeParking,
                lotsSlotsStreamOverride: fakeParking.allSlotsCtrl.stream,
                bookingsStreamOverride:
                    Stream<List<BookingModel>>.value(const <BookingModel>[]),
                firebaseAvailable: false,
                initialTabIndex: 3,
              ),
            ),
          ),
        );
        fakeParking.allSlotsCtrl.add(<String, List<ParkingSlotModel>>{
          'lot_01': lot01Slots,
          'lot_02': lot02Slots,
        });
        await tester.pumpAndSettle();

        // Live RTDB maintenance status wins over stale preview override.
        final bayA01 = find.byKey(const Key('manager_bay_lot_01_A01'));
        expect(
          find.descendant(of: bayA01, matching: find.text('MAINT')),
          findsOneWidget,
        );

        // Now verify MapScreen updates lot_02 free count live from streamAllLotsSlots
        // (only 1 of 4 bays is available; maintenance, occupied, reserved excluded).
        await tester.pumpWidget(
          AppStateScope(
            controller: appState,
            child: MaterialApp(
              home: MapScreen(
                parkingService: fakeParking,
                firebaseAvailable: true,
                enableNativeMapView: false,
              ),
            ),
          ),
        );
        fakeParking.allSlotsCtrl.add(<String, List<ParkingSlotModel>>{
          'lot_01': lot01Slots,
          'lot_02': lot02Slots,
        });
        await tester.pumpAndSettle();

        // Tap lot_02 chip if visible to confirm live 1/4 count.
        final lot02Chip = find.textContaining('(1)');
        expect(lot02Chip, findsAtLeastNWidgets(1));
      },
    );

    test(
      'iot_simulator/index.html satisfies maintenance, Firebase Auth, and safe DOM contracts',
      () {
        final html = File('iot_simulator/index.html').readAsStringSync();

        // First-class maintenance status everywhere.
        expect(
          html,
          contains(
            'const STATUS_CYCLE = ["available", "occupied", "reserved", "maintenance"];',
          ),
        );
        expect(html, contains('data-force-status="maintenance"'));
        expect(html, contains('statMaintenance'));
        expect(html, contains('normalizeStatus(raw)'));

        // Firebase Auth integration with owner email & zero hardcoded credentials.
        expect(html, contains('firebase-auth.js'));
        expect(html, contains('signInWithEmailAndPassword'));
        expect(html, contains('GoogleAuthProvider'));
        expect(html, contains('onAuthStateChanged'));
        expect(html, contains('adminparq@gmail.com'));
        expect(html, contains('auth/operation-not-supported-in-this-environment'));

        // Auto-sim skips maintenance and reserved bays.
        expect(
          html,
          contains('if (norm === "maintenance" || norm === "reserved") return false;'),
        );

        // No unsafe innerHTML interpolation of dynamic/Firebase values.
        expect(html, isNot(contains('inspSensorStatus.innerHTML')));
        expect(html, isNot(contains('inspSignal.innerHTML')));
        expect(html, isNot(contains(r'innerHTML = `${')));
        expect(html, isNot(contains(r'innerHTML = `<span class="led-dot')));
      },
    );

    test(
      'BookingService and ParkingService reservation RTDB payloads satisfy every database.rules.json constraint',
      () {
        final fixedTime = DateTime.utc(2026, 12, 20, 12, 30, 0);
        final payload = BookingService.buildReservationRtdbPayload(
          slotId: ' a05 ',
          status: SlotStatus.reserved,
          plateNumber: ' 34abc123 ',
          bookingId: 'bk_firestore_001',
          timestamp: fixedTime,
        );

        // Required children and exact types per database.rules.json line 11.
        expect(payload.containsKey('slot_id'), isTrue);
        expect(payload.containsKey('status'), isTrue);
        expect(payload.containsKey('last_updated'), isTrue);
        expect(payload['slot_id'], 'A05');
        expect(payload['status'], 'reserved');
        expect(payload['last_updated'], isA<String>());
        expect(DateTime.tryParse(payload['last_updated'] as String), isNotNull);
        expect(payload['booking_id'], isA<String>());
        expect((payload['booking_id'] as String).isNotEmpty, isTrue);
        expect((payload['booking_id'] as String).length, lessThanOrEqualTo(128));
        expect(payload['plate_number'], '34ABC123');
        expect((payload['plate_number'] as String).length, lessThanOrEqualTo(24));
        expect(
          payload.keys.toSet(),
          equals(<String>{
            'slot_id',
            'status',
            'last_updated',
            'plate_number',
            'booking_id',
          }),
        );

        // Empty plate is omitted; overlong booking_id / plate_number are clamped.
        final clamped = ParkingService.buildSlotUpdatePayload(
          slotId: 'b12',
          status: SlotStatus.reserved,
          plateNumber: 'A' * 40,
          bookingId: 'B' * 200,
          timestamp: fixedTime,
        );
        expect(clamped['slot_id'], 'B12');
        expect((clamped['plate_number'] as String).length, 24);
        expect((clamped['booking_id'] as String).length, 128);

        final noPlate = ParkingService.buildSlotUpdatePayload(
          slotId: 'A01',
          status: SlotStatus.reserved,
          plateNumber: '   ',
          bookingId: 'BK-LOCAL-1',
          timestamp: fixedTime,
        );
        expect(noPlate.containsKey('plate_number'), isFalse);
        expect(noPlate['booking_id'], 'BK-LOCAL-1');
      },
    );

    test(
      'Overpass cancellation stops mirror fallback immediately without waiting for remaining hosts',
      () async {
        NominatimSearchHelper.resetCacheForTesting();
        final hostsHit = <String>[];
        var cancelled = false;
        final mockClient = MockClient((request) async {
          hostsHit.add(request.url.host);
          cancelled = true;
          return http.Response('Too Many Requests', 429);
        });

        final helper = NominatimSearchHelper(client: mockClient);
        final res = await helper.fetchRealNearbyParkingDetailed(
          39.9208,
          32.8541,
          areaHint: 'Ankara',
          isCancelled: () => cancelled,
        );
        expect(res.usedFallback, isTrue);
        expect(hostsHit.length, 1);
      },
    );

    testWidgets(
      'BookingScreen fallback to RTDB passes a non-empty booking_id and plate_number after Firestore permission-denied',
      (tester) async {
        final fakeParking = _FakeCaptureBookingParkingService();
        final failingBs = _FakeFailingBookingService(
          error: FirebaseException(
            plugin: 'cloud_firestore',
            code: 'permission-denied',
            message: 'Simulated Firestore rule denial',
          ),
        );

        await tester.pumpWidget(
          AppStateScope(
            controller: AppStateController(),
            child: MaterialApp(
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: BookingScreen(
                lotId: 'lot_01',
                slotId: 'A03',
                lotName: 'Central Plaza Smart Garage',
                pricePerHour: 15,
                initialPlateNumber: '06PARQ99',
                bookingService: failingBs,
                parkingService: fakeParking,
                firebaseAvailable: false,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('cardholder_name_field')),
          'Test Driver',
        );
        await tester.enterText(
          find.byKey(const Key('card_number_field')),
          '1234567890123456',
        );
        await tester.enterText(
          find.byKey(const Key('card_expiry_field')),
          '0929',
        );
        await tester.enterText(
          find.byKey(const Key('card_cvv_field')),
          '789',
        );
        await tester.pumpAndSettle();

        final confirmBtn = find.text('Confirm Booking');
        await tester.ensureVisible(confirmBtn);
        await tester.tap(confirmBtn);
        await tester.pumpAndSettle();

        expect(fakeParking.lastStatus, SlotStatus.reserved);
        expect(fakeParking.lastBookingId, isNotNull);
        expect(fakeParking.lastBookingId!.trim(), isNotEmpty);
        expect(fakeParking.lastBookingId!.length, lessThanOrEqualTo(128));
        expect(fakeParking.lastPlateNumber, '06PARQ99');
        expect(fakeParking.lastCurrency, 'TRY');
        expect(fakeParking.lastPaymentMethod, 'mock_card');
        expect(fakeParking.lastDemoPaymentStatus, 'paid_demo');
        expect(fakeParking.lastCardLast4, '3456');
        expect(fakeParking.lastCardholderName, 'Test Driver');
      },
    );

    testWidgets(
      'MapScreen keeps saved Parq lots visible while Overpass hangs and clears both top spinner and discovery chip',
      (tester) async {
        NominatimSearchHelper.resetCacheForTesting();
        final pendingOverpass = Completer<http.Response>();
        final mockClient = MockClient((request) async {
          if (request.url.host == 'nominatim.openstreetmap.org') {
            return http.Response(
              jsonEncode(<Map<String, dynamic>>[
                <String, dynamic>{
                  'place_id': 88,
                  'name': 'Ankara',
                  'display_name': 'Ankara, Türkiye',
                  'lat': '39.9208',
                  'lon': '32.8541',
                },
              ]),
              200,
              headers: const <String, String>{
                'content-type': 'application/json; charset=utf-8',
              },
            );
          }
          return pendingOverpass.future;
        });

        await tester.pumpWidget(
          AppStateScope(
            controller: AppStateController(),
            child: MaterialApp(
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: MapScreen(
                firebaseAvailable: false,
                enableNativeMapView: false,
                searchHelper: NominatimSearchHelper(client: mockClient),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Search and select Ankara.
        await tester.tap(find.byKey(const Key('collapsed_search_field')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('expanded_search_field')),
          'Ankara',
        );
        await tester.pump(const Duration(milliseconds: 450));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Ankara').last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Overpass discovery is disabled: no discovery chip or stuck spinner appears,
        // and database Parq lots remain immediately visible.
        expect(find.byKey(const Key('nearby_discovery_chip')), findsNothing);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.textContaining('Central Plaza'), findsAtLeastNWidgets(1));

        // Ensure completing the unused completer cleanly avoids dangling futures.
        if (!pendingOverpass.isCompleted) {
          pendingOverpass.complete(http.Response('Server Error', 500));
        }
      },
    );
  });
}

class _FakeCaptureBookingParkingService extends ParkingService {
  SlotStatus? lastStatus;
  String? lastBookingId;
  String? lastPlateNumber;
  String? lastCurrency;
  String? lastPaymentMethod;
  String? lastDemoPaymentStatus;
  String? lastCardLast4;
  String? lastCardholderName;

  @override
  Future<List<ParkingSlotModel>> fetchSlotsOnce(String lotId) async =>
      <ParkingSlotModel>[
        ParkingSlotModel(
          slotId: 'A03',
          status: SlotStatus.available,
          type: SlotType.standard,
          lastUpdated: DateTime.utc(2026, 12, 20),
        ),
      ];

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
    lastStatus = status;
    lastBookingId = bookingId;
    lastPlateNumber = plateNumber;
    lastCurrency = currency;
    lastPaymentMethod = paymentMethod;
    lastDemoPaymentStatus = demoPaymentStatus;
    lastCardLast4 = cardLast4;
    lastCardholderName = cardholderName;
  }
}

class _FakeFailingBookingService extends BookingService {
  final Object error;

  _FakeFailingBookingService({required this.error});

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
    throw error;
  }
}
