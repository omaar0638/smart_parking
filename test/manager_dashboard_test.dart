import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:smart_parking/core/app_config.dart';
import 'package:smart_parking/core/app_localizations.dart';
import 'package:smart_parking/core/app_state_controller.dart';
import 'package:smart_parking/main.dart';
import 'package:smart_parking/models/booking_model.dart';
import 'package:smart_parking/models/parking_slot_model.dart';
import 'package:smart_parking/models/user_model.dart';
import 'package:smart_parking/screens/manager/manager_dashboard_screen.dart';
import 'package:smart_parking/screens/owner/owner_dashboard_screen.dart';
import 'package:smart_parking/services/booking_service.dart';
import 'package:smart_parking/services/parking_service.dart';
import 'package:smart_parking/widgets/app_theme.dart';
import 'package:smart_parking/widgets/parking_seed_data.dart';

class _ManagerFakeParkingService extends ParkingService {
  final StreamController<Map<String, List<ParkingSlotModel>>> _lotsController;
  final Map<String, List<ParkingSlotModel>> lotsSlots;
  String? lastUpdatedLotId;
  String? lastUpdatedSlotId;
  SlotStatus? lastUpdatedStatus;
  String? lastOccupiedPlate;
  String? lastOccupiedBookingId;

  _ManagerFakeParkingService(this._lotsController, this.lotsSlots);

  @override
  Stream<Map<String, List<ParkingSlotModel>>> streamAllLotsSlots({
    List<String> lotIds = ParkingService.managedLotIds,
  }) {
    return _lotsController.stream;
  }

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
    lastUpdatedLotId = lotId;
    lastUpdatedSlotId = slotId;
    lastUpdatedStatus = status;
    final list = lotsSlots[lotId];
    if (list != null) {
      lotsSlots[lotId] = list
          .map(
            (slot) => slot.slotId == slotId
                ? slot.copyWith(
                    status: status,
                    lastUpdated: DateTime.now().toUtc(),
                  )
                : slot,
          )
          .toList();
    }
    if (!_lotsController.isClosed) {
      _lotsController.add(Map<String, List<ParkingSlotModel>>.from(lotsSlots));
    }
  }

  @override
  Future<void> markSlotOccupied({
    required String lotId,
    required String slotId,
    String? plateNumber,
    String? bookingId,
  }) async {
    lastOccupiedPlate = plateNumber;
    lastOccupiedBookingId = bookingId;
    await updateSlotStatus(
      lotId: lotId,
      slotId: slotId,
      status: SlotStatus.occupied,
    );
  }
}

class _ManagerFakeBookingService extends BookingService {
  final StreamController<List<BookingModel>> _bookingsController;
  List<BookingModel> bookings;
  String? lastForceReleasedBookingId;
  String? lastForceReleasedLotId;
  String? lastForceReleasedSlotId;
  int deleteExpiredCalls = 0;
  List<String> lastDeletedExpiredIds = <String>[];
  Object? deleteExpiredError;

  _ManagerFakeBookingService(this._bookingsController, this.bookings);

  @override
  Stream<List<BookingModel>> streamAllBookings() async* {
    yield List<BookingModel>.from(bookings);
    yield* _bookingsController.stream;
  }

  @override
  Future<List<String>> deleteExpiredBookings({
    Iterable<String>? bookingIds,
  }) async {
    deleteExpiredCalls++;
    if (deleteExpiredError != null) {
      throw deleteExpiredError!;
    }
    final targetIds = bookingIds
        ?.map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet();
    final deletedIds = <String>[];
    final remaining = <BookingModel>[];
    for (final booking in bookings) {
      final matchesTarget =
          targetIds == null || targetIds.contains(booking.bookingId);
      if (matchesTarget && booking.bookingStatus != BookingStatus.active) {
        deletedIds.add(booking.bookingId);
      } else {
        remaining.add(booking);
      }
    }
    bookings = remaining;
    lastDeletedExpiredIds = List<String>.from(deletedIds);
    if (!_bookingsController.isClosed) {
      _bookingsController.add(List<BookingModel>.from(bookings));
    }
    return deletedIds;
  }

  @override
  Future<void> forceReleaseBooking({
    required String bookingId,
    required String lotId,
    required String slotId,
  }) async {
    lastForceReleasedBookingId = bookingId;
    lastForceReleasedLotId = lotId;
    lastForceReleasedSlotId = slotId;
    bookings = bookings
        .map(
          (b) => b.bookingId == bookingId
              ? b.copyWith(
                  bookingStatus: BookingStatus.completed,
                  paymentStatus: PaymentStatus.paid,
                )
              : b,
        )
        .toList();
    if (!_bookingsController.isClosed) {
      _bookingsController.add(List<BookingModel>.from(bookings));
    }
  }
}

Map<String, List<ParkingSlotModel>> _buildSeededMultiLotSlots() {
  return <String, List<ParkingSlotModel>>{
    'lot_01': ParkingSeedData.slotsForLot('lot_01'),
    'lot_02': ParkingSeedData.slotsForLot('lot_02'),
    'lot_03': ParkingSeedData.slotsForLot('lot_03'),
  };
}

UserModel _buildOwnerProfile() {
  return UserModel(
    uid: 'owner_uid_01',
    fullName: 'Parq Owner',
    email: AppConfig.ownerEmail,
    phone: '',
    plateNumber: '',
    role: UserRole.driver,
    directoryRole: 'owner',
    createdAt: DateTime.utc(2026, 12, 15, 10, 0),
  );
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('Parq Manager Dashboard', () {
    testWidgets(
      'routes normalized owner email (Adminparq@gmail.com) directly to OwnerDashboardScreen with operations console access and no driver-view toggle',
      (tester) async {
        await tester.pumpWidget(
          const SmartParkingApp(
            firebaseInitialized: false,
            enableNativeMapView: false,
          ),
        );
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();

        expect(find.text('Welcome Back'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('email_signin_field')),
          'Adminparq@gmail.com',
        );
        await tester.enterText(
          find.byKey(const Key('password_signin_field')),
          'admin123',
        );
        final signInButton = find.byKey(const Key('email_signin_submit'));
        await tester.ensureVisible(signInButton);
        await tester.pumpAndSettle();
        await tester.tap(signInButton);
        await tester.pumpAndSettle();

        expect(find.byType(OwnerDashboardScreen), findsOneWidget);
        expect(find.text('Owner Control Center'), findsOneWidget);
        expect(find.byKey(const Key('owner_kpi_total_users')), findsOneWidget);
        expect(
          find.byKey(const Key('switch_to_driver_view_button')),
          findsNothing,
        );

        await tester.tap(
          find.byKey(const Key('open_manager_operations_button')),
        );
        await tester.pumpAndSettle();

        expect(find.byType(ManagerDashboardScreen), findsOneWidget);
        expect(find.text('Parq Manager'), findsOneWidget);
        expect(find.byKey(const Key('manager_bottom_navigation')), findsOneWidget);
      },
    );

    testWidgets(
      'hides owner entrypoints from non-owners in SettingsScreen and blocks unauthorized ManagerDashboardScreen and OwnerDashboardScreen access',
      (tester) async {
        await tester.pumpWidget(
          const SmartParkingApp(
            firebaseInitialized: false,
            enableNativeMapView: false,
          ),
        );
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('email_signin_field')),
          'driver@example.com',
        );
        await tester.enterText(
          find.byKey(const Key('password_signin_field')),
          'password123',
        );
        final signInBtn = find.byKey(const Key('email_signin_submit'));
        await tester.ensureVisible(signInBtn);
        await tester.pumpAndSettle();
        await tester.tap(signInBtn);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('main_bottom_navigation')), findsOneWidget);
        await tester.tap(find.text('Settings'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byKey(const Key('logout_button')),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('open_owner_dashboard_card')),
          findsNothing,
        );

        // Direct navigation with a non-owner profile renders the owner access guard.
        final nonOwner = UserModel(
          uid: 'user_01',
          fullName: 'Regular Driver',
          email: 'driver@example.com',
          phone: '',
          plateNumber: '',
          role: UserRole.admin,
          createdAt: DateTime.utc(2026, 12, 15, 10, 0),
        );
        await tester.pumpWidget(
          AppStateScope(
            controller: AppStateController(),
            child: MaterialApp(
              home: ManagerDashboardScreen(
                firebaseAvailable: false,
                currentUserProfile: nonOwner,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('manager_unauthorized_view')), findsOneWidget);
        expect(find.text('Owner Access Required'), findsOneWidget);
        expect(find.byKey(const Key('manager_bottom_navigation')), findsNothing);

        await tester.pumpWidget(
          AppStateScope(
            controller: AppStateController(),
            child: MaterialApp(
              home: OwnerDashboardScreen(
                firebaseAvailable: false,
                currentUserProfile: nonOwner,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('owner_unauthorized_view')), findsOneWidget);
        expect(find.text('Owner Access Required'), findsOneWidget);
        expect(find.byKey(const Key('owner_kpi_total_users')), findsNothing);
      },
    );

    testWidgets(
      'OwnerDashboardScreen displays KPI counts, Active/Guest filters, search, error retry, and pops cleanly from ManagerDashboardScreen',
      (tester) async {
        final fixedNow = DateTime.utc(2026, 12, 17, 19, 0);
        final controller = StreamController<List<UserModel>>.broadcast();
        addTearDown(() async {
          await controller.close();
        });

        final sampleUsers = <UserModel>[
          UserModel(
            uid: 'u_owner',
            fullName: 'Parq Owner',
            email: AppConfig.ownerEmail,
            phone: '',
            plateNumber: '',
            directoryRole: 'owner',
            isOnline: true,
            lastActiveAt: fixedNow.subtract(const Duration(minutes: 1)),
            createdAt: fixedNow.subtract(const Duration(days: 10)),
          ),
          UserModel(
            uid: 'u_active_driver',
            fullName: 'Lina Yilmaz',
            email: 'lina@example.com',
            phone: '',
            plateNumber: '06LIN99',
            directoryRole: 'user',
            isOnline: true,
            lastActiveAt: fixedNow.subtract(const Duration(minutes: 2)),
            createdAt: fixedNow.subtract(const Duration(days: 3)),
          ),
          UserModel(
            uid: 'u_stale_driver',
            fullName: 'Tariq Demir',
            email: 'tariq@example.com',
            phone: '',
            plateNumber: '06TAR44',
            directoryRole: 'user',
            isOnline: false,
            lastActiveAt: fixedNow.subtract(const Duration(minutes: 25)),
            createdAt: fixedNow.subtract(const Duration(days: 5)),
          ),
          UserModel(
            uid: 'u_guest_01',
            fullName: 'Guest Visitor',
            email: '',
            phone: '',
            plateNumber: '',
            directoryRole: 'guest',
            isOnline: true,
            lastActiveAt: fixedNow.subtract(const Duration(minutes: 3)),
            createdAt: fixedNow.subtract(const Duration(minutes: 15)),
          ),
        ];

        await tester.pumpWidget(
          AppStateScope(
            controller: AppStateController(),
            child: MaterialApp(
              home: OwnerDashboardScreen(
                firebaseAvailable: false,
                currentUserProfile: _buildOwnerProfile(),
                usersStreamOverride: controller.stream,
                nowProvider: () => fixedNow,
              ),
            ),
          ),
        );

        expect(find.byKey(const Key('owner_users_loading')), findsOneWidget);

        // Emit error first and verify Retry button recovers on next emission.
        controller.addError(StateError('Temporary network hiccup'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('owner_users_error')), findsOneWidget);

        await tester.tap(find.byKey(const Key('owner_users_retry_button')));
        await tester.pump();
        controller.add(sampleUsers);
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byKey(const Key('owner_kpi_total_users')),
            matching: find.text('4'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('owner_kpi_active_now')),
            matching: find.text('3'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('owner_kpi_guests')),
            matching: find.text('1'),
          ),
          findsOneWidget,
        );

        // Filter: Active Now (3 active within 5m; stale user excluded).
        await tester.tap(find.byKey(const Key('owner_filter_active')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('owner_user_row_u_active_driver')), findsOneWidget);
        expect(find.byKey(const Key('owner_user_row_u_stale_driver')), findsNothing);

        // Filter: Guests (only u_guest_01).
        await tester.tap(find.byKey(const Key('owner_filter_guests')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('owner_user_row_u_guest_01')), findsOneWidget);
        expect(find.byKey(const Key('owner_user_row_u_owner')), findsNothing);

        // Reset filter to All Users and search by UID.
        await tester.tap(find.byKey(const Key('owner_filter_all')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('owner_user_search_field')),
          'u_stale_driver',
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('owner_user_row_u_stale_driver')), findsOneWidget);
        expect(find.byKey(const Key('owner_user_row_u_owner')), findsNothing);

        await tester.tap(find.byKey(const Key('owner_user_search_clear')));
        await tester.pumpAndSettle();

        // Open ManagerDashboardScreen from OwnerDashboardScreen and pop back with system back.
        await tester.tap(
          find.byKey(const Key('open_manager_operations_button')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(ManagerDashboardScreen), findsOneWidget);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(ManagerDashboardScreen), findsNothing);
        expect(find.byType(OwnerDashboardScreen), findsOneWidget);
      },
    );

    testWidgets(
      'Overview module renders real-time multi-lot KPIs and updates on lot filter selection',
      (tester) async {
        final lotsController =
            StreamController<Map<String, List<ParkingSlotModel>>>.broadcast();
        final bookingsController =
            StreamController<List<BookingModel>>.broadcast();
        addTearDown(() async {
          await lotsController.close();
          await bookingsController.close();
        });

        final seededLots = _buildSeededMultiLotSlots();
        final fakeParking = _ManagerFakeParkingService(lotsController, seededLots);

        final now = DateTime.utc(2026, 12, 15, 14, 0);
        final bookings = <BookingModel>[
          BookingModel(
            bookingId: 'BK-MGR-01',
            userId: 'driver_1',
            lotId: 'lot_01',
            slotId: 'A06',
            startTime: now.subtract(const Duration(minutes: 30)),
            endTime: now.add(const Duration(hours: 2)),
            totalPrice: 15.00,
            paymentStatus: PaymentStatus.paid,
            bookingStatus: BookingStatus.active,
            qrCode: 'SPMS|BK-MGR-01|lot_01|A06|1',
            plateNumber: '06PARQ01',
            createdAt: now.subtract(const Duration(minutes: 30)),
          ),
          BookingModel(
            bookingId: 'BK-MGR-02',
            userId: 'driver_2',
            lotId: 'lot_02',
            slotId: 'B02',
            startTime: now.subtract(const Duration(hours: 3)),
            endTime: now.subtract(const Duration(hours: 1)),
            totalPrice: 25.50,
            paymentStatus: PaymentStatus.paid,
            bookingStatus: BookingStatus.completed,
            qrCode: 'SPMS|BK-MGR-02|lot_02|B02|2',
            plateNumber: '34EV02',
            createdAt: now.subtract(const Duration(hours: 3)),
          ),
          BookingModel(
            bookingId: 'BK-MGR-03',
            userId: 'driver_3',
            lotId: 'lot_01',
            slotId: 'A01',
            startTime: now.subtract(const Duration(hours: 4)),
            endTime: now.subtract(const Duration(hours: 2)),
            totalPrice: 99.00,
            paymentStatus: PaymentStatus.refunded,
            bookingStatus: BookingStatus.cancelled,
            qrCode: 'SPMS|BK-MGR-03|lot_01|A01|3',
            plateNumber: '06CANC',
            createdAt: now.subtract(const Duration(hours: 4)),
          ),
        ];
        final fakeBooking =
            _ManagerFakeBookingService(bookingsController, bookings);

        await tester.pumpWidget(
          AppStateScope(
            controller: AppStateController(),
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              home: ManagerDashboardScreen(
                parkingService: fakeParking,
                bookingService: fakeBooking,
                currentUserProfile: _buildOwnerProfile(),
                lotsSlotsStreamOverride: lotsController.stream,
                bookingsStreamOverride: bookingsController.stream,
                nowProvider: () => now,
              ),
            ),
          ),
        );

        lotsController.add(seededLots);
        bookingsController.add(bookings);
        await tester.pump();
        await tester.pump();

        // All Lots: Revenue = 15.00 + 25.50 = ₺40.50 (cancelled excluded)
        expect(find.text('₺40.50'), findsOneWidget);
        // Active Bookings = 1
        final activeKpi = find.byKey(const Key('kpi_active_bookings'));
        expect(
          find.descendant(of: activeKpi, matching: find.text('1')),
          findsOneWidget,
        );
        // Occupancy across 72 bays: lot_01 (12 occ/res) + lot_02 (9 occ/res) + lot_03 (8 occ/res) = 29 / 72 = 40%
        expect(find.text('40%'), findsOneWidget);
        // Available EV & ADA across all 3 lots:
        // lot_01: A11(ADA)=1, B01,B04,B06(EV)=3 => 4
        // lot_02: A11(ADA)=1, A07,A09,A10,B01,B03,B04,B06(EV)=7 => 8
        // lot_03: A11,A12(ADA)=2, B01,B02,B04(EV)=3 => 5
        // Total = 17
        expect(find.text('17'), findsOneWidget);

        // Filter to LOT-01 only: Revenue = ₺15.00, Occupancy = 12/24 = 50%, EV+ADA = 4
        await tester.tap(find.byKey(const Key('overview_filter_lot_01')));
        await tester.pump();

        expect(find.text('₺15.00'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('kpi_occupancy_rate')),
            matching: find.text('50%'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('kpi_ev_ada_available')),
            matching: find.text('4'),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Live Bookings & Force Release completes booking and resets RTDB bay to VACANT',
      (tester) async {
        final lotsController =
            StreamController<Map<String, List<ParkingSlotModel>>>.broadcast();
        final bookingsController =
            StreamController<List<BookingModel>>.broadcast();
        addTearDown(() async {
          await lotsController.close();
          await bookingsController.close();
        });

        final seededLots = _buildSeededMultiLotSlots();
        final fakeParking = _ManagerFakeParkingService(lotsController, seededLots);
        final now = DateTime.utc(2026, 12, 15, 14, 0, 0);
        final bookings = <BookingModel>[
          BookingModel(
            bookingId: 'BK-LIVE-77',
            userId: 'preview_driver_01',
            lotId: 'lot_01',
            slotId: 'A06',
            startTime: now.subtract(const Duration(minutes: 10)),
            endTime: now.add(const Duration(hours: 1, minutes: 50)),
            totalPrice: 9.00,
            paymentStatus: PaymentStatus.paid,
            bookingStatus: BookingStatus.active,
            qrCode: 'SPMS|BK-LIVE-77|lot_01|A06|1',
            plateNumber: '34SPM101',
            createdAt: now.subtract(const Duration(minutes: 10)),
          ),
        ];
        final fakeBooking =
            _ManagerFakeBookingService(bookingsController, bookings);
        final appState = AppStateController();

        await tester.pumpWidget(
          AppStateScope(
            controller: appState,
            child: MaterialApp(
              home: ManagerDashboardScreen(
                parkingService: fakeParking,
                bookingService: fakeBooking,
                currentUserProfile: _buildOwnerProfile(),
                lotsSlotsStreamOverride: lotsController.stream,
                bookingsStreamOverride: bookingsController.stream,
                nowProvider: () => now,
                initialTabIndex: 1,
              ),
            ),
          ),
        );

        lotsController.add(seededLots);
        bookingsController.add(bookings);
        await tester.pump();
        await tester.pump();

        expect(find.text('BK-LIVE-77'), findsOneWidget);
        expect(find.text('34SPM101'), findsOneWidget);
        expect(find.text('01:50:00'), findsOneWidget);
        expect(find.text('Reserved • Awaiting Arrival'), findsOneWidget);

        await tester.tap(find.byKey(const Key('force_release_BK-LIVE-77')));
        await tester.pumpAndSettle();

        expect(find.text('Force End & Release Bay?'), findsOneWidget);
        await tester.tap(find.byKey(const Key('confirm_force_release_button')));
        await tester.pumpAndSettle();

        expect(fakeBooking.lastForceReleasedBookingId, 'BK-LIVE-77');
        expect(fakeBooking.lastForceReleasedLotId, 'lot_01');
        expect(fakeBooking.lastForceReleasedSlotId, 'A06');
        expect(fakeParking.lastUpdatedLotId, 'lot_01');
        expect(fakeParking.lastUpdatedSlotId, 'A06');
        expect(fakeParking.lastUpdatedStatus, SlotStatus.available);
        expect(
          appState.previewSlotOverridesForLot('lot_01')['A06'],
          SlotStatus.available,
        );
      },
    );

    testWidgets(
      'QR Gate Validator rejects invalid/expired tickets, grants valid tickets, and simulates gate entry',
      (tester) async {
        final lotsController =
            StreamController<Map<String, List<ParkingSlotModel>>>.broadcast();
        final bookingsController =
            StreamController<List<BookingModel>>.broadcast();
        addTearDown(() async {
          await lotsController.close();
          await bookingsController.close();
        });

        final seededLots = _buildSeededMultiLotSlots();
        final fakeParking = _ManagerFakeParkingService(lotsController, seededLots);
        final now = DateTime.utc(2026, 12, 15, 14, 0, 0);
        final bookings = <BookingModel>[
          BookingModel(
            bookingId: 'BK-GATE-01',
            userId: 'driver_gate',
            lotId: 'lot_01',
            slotId: 'B02',
            startTime: now.subtract(const Duration(minutes: 5)),
            endTime: now.add(const Duration(hours: 2)),
            totalPrice: 12.00,
            paymentStatus: PaymentStatus.paid,
            bookingStatus: BookingStatus.active,
            qrCode: 'SPMS|BK-GATE-01|lot_01|B02|1797342900000',
            plateNumber: '06GATE01',
            createdAt: now.subtract(const Duration(minutes: 5)),
          ),
          BookingModel(
            bookingId: 'BK-EXP-99',
            userId: 'driver_old',
            lotId: 'lot_01',
            slotId: 'A01',
            startTime: now.subtract(const Duration(hours: 3)),
            endTime: now.subtract(const Duration(hours: 1)),
            totalPrice: 4.50,
            paymentStatus: PaymentStatus.paid,
            bookingStatus: BookingStatus.active,
            qrCode: 'SPMS|BK-EXP-99|lot_01|A01|1797332400000',
            plateNumber: '06OLD99',
            createdAt: now.subtract(const Duration(hours: 3)),
          ),
        ];
        final fakeBooking =
            _ManagerFakeBookingService(bookingsController, bookings);

        await tester.pumpWidget(
          AppStateScope(
            controller: AppStateController(),
            child: MaterialApp(
              home: ManagerDashboardScreen(
                parkingService: fakeParking,
                bookingService: fakeBooking,
                currentUserProfile: _buildOwnerProfile(),
                lotsSlotsStreamOverride: lotsController.stream,
                bookingsStreamOverride: bookingsController.stream,
                nowProvider: () => now,
                initialTabIndex: 2,
              ),
            ),
          ),
        );

        lotsController.add(seededLots);
        bookingsController.add(bookings);
        await tester.pump();
        await tester.pump();

        // 1. Expired ticket shows red INVALID / EXPIRED card.
        await tester.enterText(
          find.byKey(const Key('qr_gate_input')),
          'BK-EXP-99',
        );
        await tester.tap(find.byKey(const Key('qr_gate_validate_button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('qr_invalid_card')), findsOneWidget);
        expect(find.text('INVALID / EXPIRED'), findsOneWidget);

        // 2. Valid SPMS QR payload shows green ACCESS GRANTED card & directions.
        await tester.enterText(
          find.byKey(const Key('qr_gate_input')),
          'SPMS|BK-GATE-01|lot_01|B02|1797342900000',
        );
        await tester.tap(find.byKey(const Key('qr_gate_validate_button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('qr_access_granted_card')), findsOneWidget);
        expect(find.text('ACCESS GRANTED'), findsOneWidget);
        expect(find.textContaining('Central EV 22kW Island (B02)'), findsOneWidget);

        // 3. Simulate Gate Entry marks bay B02 as OCCUPIED in RTDB.
        final gateBtn = find.byKey(const Key('simulate_gate_entry_button'));
        await tester.ensureVisible(gateBtn);
        await tester.pumpAndSettle();
        await tester.tap(gateBtn);
        await tester.pumpAndSettle();

        expect(fakeParking.lastUpdatedLotId, 'lot_01');
        expect(fakeParking.lastUpdatedSlotId, 'B02');
        expect(fakeParking.lastUpdatedStatus, SlotStatus.occupied);
        expect(fakeParking.lastOccupiedPlate, '06GATE01');
        expect(fakeParking.lastOccupiedBookingId, 'BK-GATE-01');
      },
    );

    testWidgets(
      'Bay Control & Maintenance toggles bay between VACANT and MAINTENANCE and supports force-clear',
      (tester) async {
        final lotsController =
            StreamController<Map<String, List<ParkingSlotModel>>>.broadcast();
        final bookingsController =
            StreamController<List<BookingModel>>.broadcast();
        addTearDown(() async {
          await lotsController.close();
          await bookingsController.close();
        });

        final seededLots = _buildSeededMultiLotSlots();
        final fakeParking = _ManagerFakeParkingService(lotsController, seededLots);
        final fakeBooking = _ManagerFakeBookingService(
          bookingsController,
          const <BookingModel>[],
        );

        await tester.pumpWidget(
          AppStateScope(
            controller: AppStateController(),
            child: MaterialApp(
              home: ManagerDashboardScreen(
                parkingService: fakeParking,
                bookingService: fakeBooking,
                currentUserProfile: _buildOwnerProfile(),
                lotsSlotsStreamOverride: lotsController.stream,
                bookingsStreamOverride: bookingsController.stream,
                initialTabIndex: 3,
              ),
            ),
          ),
        );

        lotsController.add(seededLots);
        bookingsController.add(const <BookingModel>[]);
        await tester.pump();
        await tester.pump();

        // Tap vacant bay A01 and toggle to MAINTENANCE.
        final bayA01 = find.byKey(const Key('manager_bay_lot_01_A01'));
        await tester.ensureVisible(bayA01);
        await tester.pumpAndSettle();
        await tester.tap(bayA01);
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('bay_action_toggle_maintenance')));
        await tester.pumpAndSettle();

        expect(fakeParking.lastUpdatedLotId, 'lot_01');
        expect(fakeParking.lastUpdatedSlotId, 'A01');
        expect(fakeParking.lastUpdatedStatus, SlotStatus.maintenance);
        expect(
          find.descendant(of: bayA01, matching: find.text('MAINT')),
          findsOneWidget,
        );

        // Tap A01 again and force-clear back to VACANT.
        await tester.tap(bayA01);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('bay_action_force_clear')));
        await tester.pumpAndSettle();

        expect(fakeParking.lastUpdatedStatus, SlotStatus.available);
        expect(
          find.descendant(of: bayA01, matching: find.text('VACANT')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      '360dp Carbon Black Dark/Light verification for Owner Admin and Manager (Active/Expired/Clear expired, QR Recent checks, hatched MAINT)',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final now = DateTime.utc(2026, 12, 20, 12, 0);
        final usersController = StreamController<List<UserModel>>.broadcast();
        final lotsController =
            StreamController<Map<String, List<ParkingSlotModel>>>.broadcast();
        final bookingsController =
            StreamController<List<BookingModel>>.broadcast();
        addTearDown(() async {
          await usersController.close();
          await lotsController.close();
          await bookingsController.close();
        });

        final ownerController = AppStateController(initialLanguageCode: 'tr');
        await tester.pumpWidget(
          AppStateScope(
            controller: ownerController,
            child: ListenableBuilder(
              listenable: ownerController,
              builder: (context, _) => MaterialApp(
                theme: AppTheme.themeFor(
                  Brightness.light,
                  languageCode: ownerController.languageCode,
                ),
                darkTheme: AppTheme.themeFor(
                  Brightness.dark,
                  languageCode: ownerController.languageCode,
                ),
                themeMode: ThemeMode.dark,
                locale: ownerController.locale,
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                builder: (context, child) => Directionality(
                  textDirection: ownerController.textDirection,
                  child: child ?? const SizedBox.shrink(),
                ),
                home: OwnerDashboardScreen(
                  currentUserProfile: _buildOwnerProfile(),
                  usersStreamOverride: usersController.stream,
                  nowProvider: () => now,
                ),
              ),
            ),
          ),
        );

        usersController.add(<UserModel>[
          _buildOwnerProfile(),
          UserModel(
            uid: 'u_driver_tr',
            fullName: 'Deniz Şahin',
            email: 'deniz@example.com',
            phone: '+905550001122',
            plateNumber: '06PRQ01',
            role: UserRole.driver,
            createdAt: now.subtract(const Duration(days: 3)),
            lastActiveAt: now.subtract(const Duration(minutes: 1)),
          ),
        ]);
        await tester.pump();
        await tester.pump();

        expect(find.text('Yönetim'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('owner_kpi_total_users')),
            matching: find.text('Kullanıcı'),
          ),
          findsOneWidget,
        );
        expect(find.text('Çevrimiçi'), findsOneWidget);
        expect(find.text('Misafir'), findsOneWidget);
        expect(tester.takeException(), isNull);

        ownerController.setLanguageCode('ar');
        await tester.pumpAndSettle();
        expect(
          Directionality.of(tester.element(find.text('الإدارة'))),
          TextDirection.rtl,
        );
        expect(tester.takeException(), isNull);

        // Manager Dashboard 360dp Light/Dark + Bookings Active/Expired + Clear expired + QR Recent checks + MAINT hatch
        final seededLots = _buildSeededMultiLotSlots();
        seededLots['lot_01'] = seededLots['lot_01']!
            .map(
              (s) => s.slotId == 'A01'
                  ? s.copyWith(status: SlotStatus.maintenance)
                  : s,
            )
            .toList();

        final bookings = <BookingModel>[
          BookingModel(
            bookingId: 'BK-ACT-1',
            userId: 'u_1',
            lotId: 'lot_01',
            slotId: 'A02',
            startTime: now.subtract(const Duration(minutes: 5)),
            endTime: now.add(const Duration(hours: 1)),
            totalPrice: 12.50,
            paymentStatus: PaymentStatus.paid,
            bookingStatus: BookingStatus.active,
            qrCode: 'SPMS|BK-ACT-1|lot_01|A02|1',
            plateNumber: '06ACT01',
            createdAt: now.subtract(const Duration(minutes: 5)),
          ),
          BookingModel(
            bookingId: 'BK-EXP-1',
            userId: 'u_2',
            lotId: 'lot_01',
            slotId: 'A03',
            startTime: now.subtract(const Duration(hours: 3)),
            endTime: now.subtract(const Duration(hours: 1)),
            totalPrice: 9.00,
            paymentStatus: PaymentStatus.paid,
            bookingStatus: BookingStatus.completed,
            qrCode: 'SPMS|BK-EXP-1|lot_01|A03|1',
            plateNumber: '06EXP02',
            createdAt: now.subtract(const Duration(hours: 3)),
          ),
        ];

        final managerFakeBooking =
            _ManagerFakeBookingService(bookingsController, bookings);
        final managerController = AppStateController(initialLanguageCode: 'tr');
        await tester.pumpWidget(
          AppStateScope(
            controller: managerController,
            child: ListenableBuilder(
              listenable: managerController,
              builder: (context, _) => MaterialApp(
                theme: AppTheme.themeFor(
                  Brightness.light,
                  languageCode: managerController.languageCode,
                ),
                darkTheme: AppTheme.themeFor(
                  Brightness.dark,
                  languageCode: managerController.languageCode,
                ),
                themeMode: ThemeMode.light,
                locale: managerController.locale,
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                home: ManagerDashboardScreen(
                  currentUserProfile: _buildOwnerProfile(),
                  bookingService: managerFakeBooking,
                  lotsSlotsStreamOverride: lotsController.stream,
                  bookingsStreamOverride: bookingsController.stream,
                  nowProvider: () => now,
                ),
              ),
            ),
          ),
        );

        lotsController.add(seededLots);
        bookingsController.add(bookings);
        await tester.pump();
        await tester.pump();

        expect(find.byKey(const Key('facility_maint_segment_lot_01')), findsOneWidget);
        expect(find.text('Genel Bakış'), findsOneWidget);
        expect(find.text('Rezervasyonlar'), findsOneWidget);
        expect(find.text('QR Kapı'), findsOneWidget);
        expect(find.text('Alan Kontrolü'), findsOneWidget);

        await tester.tap(find.text('Rezervasyonlar'));
        await tester.pumpAndSettle();
        expect(find.text('BK-ACT-1'), findsOneWidget);
        expect(find.text('BK-EXP-1'), findsNothing);

        await tester.tap(find.byKey(const Key('manager_bookings_tab_expired')));
        await tester.pumpAndSettle();
        expect(find.text('BK-EXP-1'), findsOneWidget);

        await tester.tap(find.byKey(const Key('manager_clear_expired_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('confirm_clear_expired_button')));
        await tester.pumpAndSettle();
        expect(find.text('BK-EXP-1'), findsNothing);

        await tester.tap(find.text('QR Kapı'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('qr_gate_input')),
          'SPMS|BK-ACT-1|lot_01|A02|1',
        );
        await tester.tap(find.byKey(const Key('qr_gate_validate_button')));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byKey(const Key('qr_recent_checks_list')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const Key('qr_recent_checks_list')),
            matching: find.textContaining('LOT-01 • A02'),
          ),
          findsOneWidget,
        );

        await tester.tap(find.text('Alan Kontrolü'));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const Key('manager_bay_lot_01_A01')),
            matching: find.byType(DiagonalHatchOverlay),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Clear expired permanently deletes only non-active bookings and persists across remount',
      (tester) async {
        final lotsController =
            StreamController<Map<String, List<ParkingSlotModel>>>.broadcast();
        final bookingsController =
            StreamController<List<BookingModel>>.broadcast();
        addTearDown(() async {
          await lotsController.close();
          await bookingsController.close();
        });

        final now = DateTime.utc(2026, 12, 21, 12, 0);
        final seededLots = _buildSeededMultiLotSlots();
        final initialBookings = <BookingModel>[
          BookingModel(
            bookingId: 'BK-ACT-KEEP',
            userId: 'u_active',
            lotId: 'lot_01',
            slotId: 'A02',
            startTime: now.subtract(const Duration(minutes: 20)),
            endTime: now.add(const Duration(hours: 2)),
            totalPrice: 200.0,
            paymentStatus: PaymentStatus.paid,
            bookingStatus: BookingStatus.active,
            qrCode: 'SPMS|BK-ACT-KEEP|lot_01|A02|1',
            plateNumber: '06ACT99',
            createdAt: now.subtract(const Duration(minutes: 20)),
          ),
          BookingModel(
            bookingId: 'BK-CANC-1',
            userId: 'u_canc',
            lotId: 'lot_01',
            slotId: 'A03',
            startTime: now.subtract(const Duration(hours: 4)),
            endTime: now.subtract(const Duration(hours: 2)),
            totalPrice: 200.0,
            paymentStatus: PaymentStatus.refunded,
            bookingStatus: BookingStatus.cancelled,
            qrCode: 'SPMS|BK-CANC-1|lot_01|A03|1',
            plateNumber: '06CAN01',
            createdAt: now.subtract(const Duration(hours: 4)),
          ),
          BookingModel(
            bookingId: 'BK-COMP-1',
            userId: 'u_comp',
            lotId: 'lot_02',
            slotId: 'B01',
            startTime: now.subtract(const Duration(hours: 6)),
            endTime: now.subtract(const Duration(hours: 4)),
            totalPrice: 300.0,
            paymentStatus: PaymentStatus.paid,
            bookingStatus: BookingStatus.completed,
            qrCode: 'SPMS|BK-COMP-1|lot_02|B01|1',
            plateNumber: '06CMP02',
            createdAt: now.subtract(const Duration(hours: 6)),
          ),
        ];

        final fakeParking =
            _ManagerFakeParkingService(lotsController, seededLots);
        final fakeBooking =
            _ManagerFakeBookingService(bookingsController, initialBookings);
        final appState = AppStateController(initialLanguageCode: 'en');

        Widget buildDashboard() {
          return AppStateScope(
            controller: appState,
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              locale: appState.locale,
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: ManagerDashboardScreen(
                currentUserProfile: _buildOwnerProfile(),
                parkingService: fakeParking,
                bookingService: fakeBooking,
                lotsSlotsStreamOverride: lotsController.stream,
                firebaseAvailable: false,
                nowProvider: () => now,
              ),
            ),
          );
        }

        await tester.pumpWidget(buildDashboard());
        lotsController.add(seededLots);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Live Bookings'));
        await tester.pumpAndSettle();
        expect(find.text('Active (1)'), findsOneWidget);
        expect(find.text('Expired (2)'), findsOneWidget);

        await tester.tap(find.byKey(const Key('manager_bookings_tab_expired')));
        await tester.pumpAndSettle();
        expect(find.text('BK-CANC-1'), findsOneWidget);
        expect(find.text('BK-COMP-1'), findsOneWidget);

        await tester.tap(find.byKey(const Key('manager_clear_expired_button')));
        await tester.pumpAndSettle();
        expect(find.text('Clear Expired Bookings?'), findsOneWidget);

        await tester.tap(find.byKey(const Key('confirm_clear_expired_button')));
        await tester.pumpAndSettle();

        expect(fakeBooking.deleteExpiredCalls, equals(1));
        expect(
          fakeBooking.lastDeletedExpiredIds.toSet(),
          equals(<String>{'BK-CANC-1', 'BK-COMP-1'}),
        );
        expect(find.text('Expired (0)'), findsOneWidget);
        expect(find.text('Active (1)'), findsOneWidget);
        expect(find.text('BK-CANC-1'), findsNothing);
        expect(find.text('BK-COMP-1'), findsNothing);

        // Dispose completely and mount a brand-new ManagerDashboardScreen instance
        // backed by the same booking service to prove deletion persisted.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        await tester.pumpWidget(buildDashboard());
        lotsController.add(seededLots);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Live Bookings'));
        await tester.pumpAndSettle();
        expect(find.text('Active (1)'), findsOneWidget);
        expect(find.text('Expired (0)'), findsOneWidget);
        expect(find.text('BK-ACT-KEEP'), findsOneWidget);

        await tester.tap(find.byKey(const Key('manager_bookings_tab_expired')));
        await tester.pumpAndSettle();
        expect(find.text('BK-CANC-1'), findsNothing);
        expect(find.text('BK-COMP-1'), findsNothing);
      },
    );

    testWidgets(
      'Clear expired surfaces Firestore permission-denied error and does not fake-clear list',
      (tester) async {
        final lotsController =
            StreamController<Map<String, List<ParkingSlotModel>>>.broadcast();
        final bookingsController =
            StreamController<List<BookingModel>>.broadcast();
        addTearDown(() async {
          await lotsController.close();
          await bookingsController.close();
        });

        final now = DateTime.utc(2026, 12, 21, 12, 0);
        final seededLots = _buildSeededMultiLotSlots();
        final initialBookings = <BookingModel>[
          BookingModel(
            bookingId: 'BK-CANC-1',
            userId: 'u_canc',
            lotId: 'lot_01',
            slotId: 'A03',
            startTime: now.subtract(const Duration(hours: 4)),
            endTime: now.subtract(const Duration(hours: 2)),
            totalPrice: 200.0,
            paymentStatus: PaymentStatus.refunded,
            bookingStatus: BookingStatus.cancelled,
            qrCode: 'SPMS|BK-CANC-1|lot_01|A03|1',
            plateNumber: '06CAN01',
            createdAt: now.subtract(const Duration(hours: 4)),
          ),
          BookingModel(
            bookingId: 'BK-COMP-1',
            userId: 'u_comp',
            lotId: 'lot_02',
            slotId: 'B01',
            startTime: now.subtract(const Duration(hours: 6)),
            endTime: now.subtract(const Duration(hours: 4)),
            totalPrice: 300.0,
            paymentStatus: PaymentStatus.paid,
            bookingStatus: BookingStatus.completed,
            qrCode: 'SPMS|BK-COMP-1|lot_02|B01|1',
            plateNumber: '06CMP02',
            createdAt: now.subtract(const Duration(hours: 6)),
          ),
        ];

        final fakeParking =
            _ManagerFakeParkingService(lotsController, seededLots);
        final fakeBooking =
            _ManagerFakeBookingService(bookingsController, initialBookings)
              ..deleteExpiredError = FirebaseException(
                plugin: 'cloud_firestore',
                code: 'permission-denied',
                message: 'Missing or insufficient permissions.',
              );
        final appState = AppStateController(initialLanguageCode: 'en');

        await tester.pumpWidget(
          AppStateScope(
            controller: appState,
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              locale: appState.locale,
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: ManagerDashboardScreen(
                currentUserProfile: _buildOwnerProfile(),
                parkingService: fakeParking,
                bookingService: fakeBooking,
                lotsSlotsStreamOverride: lotsController.stream,
                firebaseAvailable: false,
                nowProvider: () => now,
              ),
            ),
          ),
        );

        lotsController.add(seededLots);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Live Bookings'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('manager_bookings_tab_expired')));
        await tester.pumpAndSettle();
        expect(find.text('Expired (2)'), findsOneWidget);

        await tester.tap(find.byKey(const Key('manager_clear_expired_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('confirm_clear_expired_button')));
        await tester.pumpAndSettle();

        expect(fakeBooking.deleteExpiredCalls, equals(1));
        expect(
          find.textContaining('Unable to clear expired bookings'),
          findsOneWidget,
        );
        expect(find.text('Expired (2)'), findsOneWidget);
        expect(find.text('BK-CANC-1'), findsOneWidget);
        expect(find.text('BK-COMP-1'), findsOneWidget);
      },
    );
  });
}
