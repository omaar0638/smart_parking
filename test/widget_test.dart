import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:smart_parking/main.dart';
import 'package:smart_parking/models/booking_model.dart';
import 'package:smart_parking/models/parking_lot_model.dart';
import 'package:smart_parking/models/parking_slot_model.dart';
import 'package:smart_parking/models/user_model.dart';
import 'package:smart_parking/screens/booking/booking_screen.dart';
import 'package:smart_parking/screens/home/map_screen.dart';
import 'package:smart_parking/screens/my_bookings_screen.dart';
import 'package:smart_parking/screens/parking/slot_map_screen.dart';
import 'package:smart_parking/screens/payment_screen.dart';
import 'package:smart_parking/services/booking_service.dart';
import 'package:smart_parking/services/parking_service.dart';
import 'package:smart_parking/widgets/booking_bottom_sheet.dart';
import 'package:smart_parking/widgets/nominatim_search_helper.dart';
import 'package:smart_parking/widgets/parking_seed_data.dart';
import 'package:smart_parking/widgets/user_location_types.dart';

class _FakeParkingService extends ParkingService {
  final StreamController<List<ParkingSlotModel>> _controller;
  List<ParkingSlotModel> currentSlots = <ParkingSlotModel>[];
  String? lastStreamedLotId;
  String? lastSeededLotId;
  String? lastUpdatedLotId;
  String? lastUpdatedSlotId;
  SlotStatus? lastUpdatedStatus;

  _FakeParkingService(this._controller);

  @override
  Future<void> seedDefaultSlots({
    String lotId = ParkingService.defaultLotId,
    String? lotName,
  }) async {
    final targetLotId = ParkingService.normalizeLotId(lotId);
    lastSeededLotId = targetLotId;
    final seededMap = ParkingService.buildDefaultSlotsForLot(
      targetLotId,
      lotName: lotName,
    );
    currentSlots = seededMap.entries
        .map((e) => ParkingSlotModel.fromMap(e.value, slotId: e.key))
        .toList();
    if (!_controller.isClosed) {
      _controller.add(currentSlots);
    }
  }

  @override
  Stream<List<ParkingSlotModel>> streamSlots(String lotId) {
    lastStreamedLotId = lotId;
    return _controller.stream;
  }

  @override
  Stream<ParkingSlotModel?> streamSlot({
    required String lotId,
    required String slotId,
  }) {
    return _controller.stream.map((slots) {
      for (final slot in slots) {
        if (slot.slotId == slotId) {
          return slot;
        }
      }
      return null;
    });
  }

  @override
  Future<List<ParkingSlotModel>> fetchSlotsOnce(String lotId) async {
    return currentSlots;
  }

  @override
  Future<void> updateSlotStatus({
    required String lotId,
    required String slotId,
    required SlotStatus status,
  }) async {
    lastUpdatedLotId = lotId;
    lastUpdatedSlotId = slotId;
    lastUpdatedStatus = status;
    currentSlots = currentSlots
        .map(
          (slot) => slot.slotId == slotId
              ? slot.copyWith(status: status, lastUpdated: DateTime.now().toUtc())
              : slot,
        )
        .toList();
    if (!_controller.isClosed) {
      _controller.add(currentSlots);
    }
  }
}

class _FakeBookingService extends BookingService {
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
  }) async {
    if (errorToThrow != null) {
      throw errorToThrow!;
    }
    return BookingModel(
      bookingId: 'bk_test_001',
      userId: userId,
      lotId: lotId,
      slotId: slotId,
      startTime: startTime,
      endTime: endTime,
      totalPrice: totalPrice ?? 0.0,
      paymentStatus: paymentStatus,
      bookingStatus: BookingStatus.active,
      qrCode: 'SPMS|bk_test_001|$lotId|$slotId|${startTime.millisecondsSinceEpoch}',
      plateNumber: plateNumber,
      paymentMethod: paymentMethod,
      createdAt: startTime,
    );
  }
}

void main() {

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

  testWidgets(
    'SmartParkingApp routes unauthenticated users to LoginScreen and navigates through MapScreen, SlotMapScreen, BookingBottomSheet, PaymentScreen, and MyBookingsScreen',
    (tester) async {
      await tester.pumpWidget(
        const SmartParkingApp(
          firebaseInitialized: false,
          enableNativeMapView: false,
        ),
      );

      // Verify LoginScreen renders initially.
      expect(find.text('Welcome Back'), findsOneWidget);
      expect(find.text('Continue in Demo Mode'), findsOneWidget);

      // Enter demo mode to transition to MapScreen.
      final demoButton = find.text('Continue in Demo Mode');
      await tester.ensureVisible(demoButton);
      await tester.pumpAndSettle();
      await tester.tap(demoButton);
      await tester.pumpAndSettle();

      // Verify default Ankara center coordinates.
      expect(MapScreen.ankaraCenter.latitude, closeTo(39.9334, 0.0001));
      expect(MapScreen.ankaraCenter.longitude, closeTo(32.8597, 0.0001));
      expect(ParkingSeedData.referenceLat, closeTo(39.9334, 0.0001));
      expect(ParkingSeedData.referenceLng, closeTo(32.8597, 0.0001));

      // Verify Google-Maps-style floating search bar, filter chips, right-side action buttons, and compact bottom card.
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Search here or Ankara places...'), findsOneWidget);
      expect(find.widgetWithText(FilterChip, 'All'), findsOneWidget);
      expect(find.widgetWithText(FilterChip, 'Price'), findsOneWidget);
      expect(find.widgetWithText(FilterChip, 'Distance'), findsOneWidget);
      expect(find.widgetWithText(FilterChip, 'EV Charging'), findsOneWidget);
      expect(find.widgetWithText(FilterChip, 'Disabled'), findsOneWidget);
      expect(find.byTooltip('Center on Ankara'), findsOneWidget);
      expect(find.byTooltip('My Location'), findsOneWidget);
      expect(find.byTooltip('Directions'), findsOneWidget);
      expect(find.text('Central Plaza Smart Garage'), findsOneWidget);
      expect(find.text('Directions'), findsOneWidget);
      expect(find.text('View Slots'), findsOneWidget);

      // Navigate into SlotMapScreen for the selected lot (lot_01).
      final viewSlotsButton = find.text('View Slots');
      await tester.ensureVisible(viewSlotsButton);
      await tester.pumpAndSettle();
      await tester.tap(viewSlotsButton);
      await tester.pumpAndSettle();

      // Verify CAD floorplan renders and tapping vacant bay A01 shows Book Slot bar.
      expect(find.text('GATE IN'), findsOneWidget);
      expect(find.text('A01'), findsOneWidget);
      expect(find.text('A06'), findsOneWidget);
      expect(find.text('B12'), findsOneWidget);

      await tester.tap(find.text('A01'));
      await tester.pumpAndSettle();

      expect(find.text('Book Slot'), findsOneWidget);
      await tester.tap(find.text('Book Slot'));
      await tester.pumpAndSettle();

      // Verify Section 3 BookingBottomSheet opens with prefilled plate and live total.
      expect(find.text('Spot A01'), findsOneWidget);
      expect(find.text('₺4.50'), findsWidgets);

      await tester.tap(find.text('2 Hours'));
      await tester.pumpAndSettle();
      expect(find.text('₺9.00'), findsOneWidget);

      await tester.tap(find.text('Proceed to Payment'));
      await tester.pumpAndSettle();

      // Verify Section 3 PaymentScreen renders summary and simulated methods.
      expect(find.text('Checkout & Payment'), findsOneWidget);
      expect(find.text('34SPM101'), findsOneWidget);
      expect(find.text('2 Hours'), findsOneWidget);
      expect(find.text('Confirm & Pay • ₺9.00'), findsOneWidget);

      await tester.tap(find.text('Confirm & Pay • ₺9.00'));
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();

      // Verify automatic switch to My Bookings tab with Smart Entry/Exit QR Pass.
      expect(find.text('Smart Entry/Exit QR Pass'), findsOneWidget);
      expect(find.text('A01 (lot_01)'), findsOneWidget);
      expect(find.text('34SPM101'), findsOneWidget);
      expect(find.text('End Parking & Release Spot'), findsOneWidget);
    },
  );

  testWidgets(
    'MapScreen bounds Nominatim search to Ankara, fetches real nearby Overpass parking lots, and supports View Slots',
    (tester) async {
      Uri? nominatimUri;
      Uri? overpassUri;
      String? capturedUserAgent;

      final mockClient = MockClient((request) async {
        capturedUserAgent = request.headers['User-Agent'];

        if (request.url.host == 'nominatim.openstreetmap.org') {
          nominatimUri = request.url;
          final payload = jsonEncode(<Map<String, dynamic>>[
            // Farther Ankara match listed first to verify sorting by distance from Ankara center.
            <String, dynamic>{
              'place_id': 222,
              'name': 'Ulus Parkı Sincan',
              'display_name': 'Ulus Parkı, Sincan, Ankara, Türkiye',
              'lat': '39.9748',
              'lon': '32.5820',
            },
            // Closer central Ulus match in Altındağ (~1 km from Ankara center).
            <String, dynamic>{
              'place_id': 111,
              'name': 'Ulus Meydanı',
              'display_name': 'Ulus Meydanı, Ulus, Altındağ, Ankara, Türkiye',
              'lat': '39.9417',
              'lon': '32.8543',
              'address': <String, dynamic>{
                'suburb': 'Ulus',
                'city_district': 'Altındağ',
              },
            },
            // Out-of-region Istanbul match that must be filtered out.
            <String, dynamic>{
              'place_id': 333,
              'name': 'Ulus Beşiktaş',
              'display_name': 'Ulus, Beşiktaş, İstanbul, Türkiye',
              'lat': '41.0667',
              'lon': '29.0264',
            },
          ]);
          return http.Response.bytes(
            utf8.encode(payload),
            200,
            headers: <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }

        if (request.url.host == 'overpass-api.de') {
          overpassUri = request.url;
          final overpassPayload = jsonEncode(<String, dynamic>{
            'elements': <Map<String, dynamic>>[
              <String, dynamic>{
                'type': 'node',
                'id': 501,
                'lat': 39.9422,
                'lon': 32.8551,
                'tags': <String, dynamic>{
                  'amenity': 'parking',
                  'name': 'Ulus Katlı Otoparkı',
                  'parking': 'multi-storey',
                  'addr:street': 'Atatürk Bulvarı',
                  'addr:suburb': 'Ulus',
                },
              },
              <String, dynamic>{
                'type': 'way',
                'id': 502,
                'center': <String, dynamic>{
                  'lat': 39.9435,
                  'lon': 32.8568,
                },
                'tags': <String, dynamic>{
                  'amenity': 'parking',
                  'addr:street': 'Çankırı Caddesi',
                },
              },
            ],
          });
          return http.Response.bytes(
            utf8.encode(overpassPayload),
            200,
            headers: <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }

        if (request.url.host == 'router.project-osrm.org') {
          final osrmPayload = jsonEncode(<String, dynamic>{
            'code': 'Ok',
            'routes': <Map<String, dynamic>>[
              <String, dynamic>{
                'distance': 1350.0,
                'duration': 240.0,
                'geometry': <String, dynamic>{
                  'type': 'LineString',
                  'coordinates': <List<double>>[
                    <double>[32.8597, 39.9334],
                    <double>[32.8551, 39.9422],
                  ],
                },
                'legs': <dynamic>[],
              },
            ],
          });
          return http.Response.bytes(
            utf8.encode(osrmPayload),
            200,
            headers: <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }

        return http.Response('Not Found', 404);
      });

      final searchHelper = NominatimSearchHelper(client: mockClient);

      await tester.pumpWidget(
        MaterialApp(
          home: MapScreen(
            firebaseAvailable: false,
            enableNativeMapView: false,
            searchHelper: searchHelper,
          ),
        ),
      );

      // Type lowercase 'ulus' without 'Ankara'.
      await tester.enterText(find.byType(TextField), 'ulus');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      // Verify Ankara bounding box, appended ', Ankara', and User-Agent header.
      expect(nominatimUri, isNotNull);
      expect(nominatimUri!.queryParameters['q'], 'ulus, Ankara');
      expect(
        nominatimUri!.queryParameters['viewbox'],
        '32.55,40.12,33.15,39.75',
      );
      expect(nominatimUri!.queryParameters['bounded'], '1');
      expect(nominatimUri!.queryParameters['countrycodes'], 'tr');
      expect(capturedUserAgent, isNotEmpty);

      // Verify Istanbul result was filtered out and Ankara results are shown.
      expect(find.text('Ulus Beşiktaş'), findsNothing);
      expect(find.text('Ulus Meydanı'), findsOneWidget);

      // Verify Ulus Meydanı (closer to Ankara center) appears above Sincan.
      final ulusTopLeft = tester.getTopLeft(find.text('Ulus Meydanı'));
      final sincanTopLeft = tester.getTopLeft(find.text('Ulus Parkı Sincan'));
      expect(ulusTopLeft.dy, lessThan(sincanTopLeft.dy));

      // Tap Ulus Meydanı suggestion to trigger Overpass API real parking fetch.
      await tester.tap(find.text('Ulus Meydanı'));
      await tester.pumpAndSettle();

      expect(overpassUri, isNotNull);
      expect(overpassUri!.path, '/api/interpreter');
      final overpassDataQuery = overpassUri!.queryParameters['data'] ?? '';
      expect(overpassDataQuery, contains('node["amenity"="parking"](around:1500,'));
      expect(overpassDataQuery, contains('way["amenity"="parking"](around:1500,'));
      expect(overpassDataQuery, contains('out center 12;'));

      // Verify real OSM parking names (and descriptive street fallback, never 'Ankara Smart Parking').
      expect(find.text('Ulus Katlı Otoparkı'), findsOneWidget);
      expect(find.textContaining('Otopark - Çankırı Caddesi'), findsOneWidget);
      expect(find.text('Ankara Smart Parking'), findsNothing);
      expect(find.text('Ulus Meydanı Smart Parking'), findsNothing);

      // Explicitly tap Directions to calculate OSRM route distance & ETA.
      await tester.tap(find.byTooltip('Directions'));
      await tester.pumpAndSettle();
      expect(find.text('1.4 km · 4 min'), findsOneWidget);

      // Open View Slots on 'Ulus Katlı Otoparkı' and confirm 24-bay grid works.
      final viewSlotsBtn = find.text('View Slots');
      expect(viewSlotsBtn, findsOneWidget);
      await tester.ensureVisible(viewSlotsBtn);
      await tester.pumpAndSettle();
      await tester.tap(viewSlotsBtn);
      await tester.pumpAndSettle();

      expect(find.text('A01'), findsOneWidget);
      expect(find.text('B01'), findsOneWidget);
      expect(find.text('Ulus Katlı Otoparkı'), findsOneWidget);
    },
  );

  test(
    'NominatimSearchHelper.fetchRealNearbyParking falls back gracefully when Overpass returns zero nodes',
    () async {
      final emptyOverpassClient = MockClient((request) async {
        return http.Response(
          jsonEncode(<String, dynamic>{'elements': <dynamic>[]}),
          200,
        );
      });

      final helper = NominatimSearchHelper(client: emptyOverpassClient);
      final lots = await helper.fetchRealNearbyParking(
        39.9417,
        32.8543,
        areaHint: 'Ulus',
      );

      expect(lots, isNotEmpty);
      expect(lots.first.name, 'Otopark - Ulus Merkez');
    },
  );

  test(
    'NominatimSearchHelper.fetchDrivingRoute parses OSRM GeoJSON polyline, distance, ETA, and steps with fallback',
    () async {
      Uri? capturedOsrmUri;
      final osrmClient = MockClient((request) async {
        capturedOsrmUri = request.url;
        final payload = jsonEncode(<String, dynamic>{
          'code': 'Ok',
          'routes': <Map<String, dynamic>>[
            <String, dynamic>{
              'distance': 2450.0,
              'duration': 370.0,
              'geometry': <String, dynamic>{
                'type': 'LineString',
                'coordinates': <List<double>>[
                  <double>[32.8597, 39.9334],
                  <double>[32.8570, 39.9375],
                  <double>[32.8551, 39.9422],
                ],
              },
              'legs': <Map<String, dynamic>>[
                <String, dynamic>{
                  'steps': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'distance': 1200.0,
                      'name': 'Atatürk Bulvarı',
                      'maneuver': <String, dynamic>{
                        'type': 'depart',
                      },
                    },
                    <String, dynamic>{
                      'distance': 1250.0,
                      'name': 'Cumhuriyet Caddesi',
                      'maneuver': <String, dynamic>{
                        'type': 'turn',
                        'modifier': 'right',
                      },
                    },
                    <String, dynamic>{
                      'distance': 0.0,
                      'name': '',
                      'maneuver': <String, dynamic>{
                        'type': 'arrive',
                      },
                    },
                  ],
                },
              ],
            },
          ],
        });
        return http.Response.bytes(
          utf8.encode(payload),
          200,
          headers: <String, String>{
            'content-type': 'application/json; charset=utf-8',
          },
        );
      });

      final helper = NominatimSearchHelper(client: osrmClient);
      final route = await helper.fetchDrivingRoute(
        originLat: 39.9334,
        originLng: 32.8597,
        destLat: 39.9422,
        destLng: 32.8551,
      );

      expect(capturedOsrmUri, isNotNull);
      expect(capturedOsrmUri!.host, 'router.project-osrm.org');
      expect(capturedOsrmUri!.queryParameters['geometries'], 'geojson');
      expect(capturedOsrmUri!.queryParameters['steps'], 'true');
      expect(route.isFallbackEstimate, isFalse);
      expect(route.distanceKm, closeTo(2.45, 0.01));
      expect(route.durationMinutes, 7);
      expect(route.polylinePoints.length, 3);
      expect(route.polylinePoints.first.latitude, closeTo(39.9334, 0.0001));
      expect(route.polylinePoints.first.longitude, closeTo(32.8597, 0.0001));
      expect(route.stepInstructions.first, contains('Atatürk Bulvarı'));
      expect(route.stepInstructions[1], contains('Turn right'));

      // Verify straight-line fallback when OSRM fails.
      final offlineClient = MockClient((_) async => http.Response('Error', 503));
      final fallbackRoute = await NominatimSearchHelper(client: offlineClient)
          .fetchDrivingRoute(
        originLat: 39.9334,
        originLng: 32.8597,
        destLat: 39.9422,
        destLng: 32.8551,
      );
      expect(fallbackRoute.isFallbackEstimate, isTrue);
      expect(fallbackRoute.polylinePoints.length, 2);
      expect(fallbackRoute.durationMinutes, greaterThanOrEqualTo(1));
    },
  );

  testWidgets(
    'MapScreen My Location button falls back cleanly to Ankara center and renders OSRM route summary and directions',
    (tester) async {
      final mockClient = MockClient((request) async {
        if (request.url.host == 'overpass-api.de') {
          final overpassPayload = jsonEncode(<String, dynamic>{
            'elements': <Map<String, dynamic>>[
              <String, dynamic>{
                'type': 'node',
                'id': 701,
                'lat': 39.9215,
                'lon': 32.8545,
                'tags': <String, dynamic>{
                  'amenity': 'parking',
                  'name': 'Kızılay Meydan Otoparkı',
                  'addr:street': 'Gazi Mustafa Kemal Bulvarı',
                },
              },
            ],
          });
          return http.Response.bytes(
            utf8.encode(overpassPayload),
            200,
            headers: <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }

        if (request.url.host == 'router.project-osrm.org') {
          final osrmPayload = jsonEncode(<String, dynamic>{
            'code': 'Ok',
            'routes': <Map<String, dynamic>>[
              <String, dynamic>{
                'distance': 1800.0,
                'duration': 300.0,
                'geometry': <String, dynamic>{
                  'type': 'LineString',
                  'coordinates': <List<double>>[
                    <double>[32.8597, 39.9334],
                    <double>[32.8545, 39.9215],
                  ],
                },
                'legs': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'steps': <Map<String, dynamic>>[
                      <String, dynamic>{
                        'distance': 1800.0,
                        'name': 'Atatürk Bulvarı',
                        'maneuver': <String, dynamic>{
                          'type': 'depart',
                        },
                      },
                      <String, dynamic>{
                        'distance': 0.0,
                        'name': '',
                        'maneuver': <String, dynamic>{
                          'type': 'arrive',
                        },
                      },
                    ],
                  },
                ],
              },
            ],
          });
          return http.Response.bytes(
            utf8.encode(osrmPayload),
            200,
            headers: <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }

        return http.Response('Not Found', 404);
      });

      var simulateLiveGps = false;

      await tester.pumpWidget(
        MaterialApp(
          home: MapScreen(
            firebaseAvailable: false,
            enableNativeMapView: false,
            searchHelper: NominatimSearchHelper(client: mockClient),
            locationDetector: () async {
              if (!simulateLiveGps) {
                return const UserLocationOutcome.ankaraFallback(
                  permissionDenied: true,
                  message:
                      'Location permission denied. Keeping Ankara center active.',
                );
              }
              return const UserLocationOutcome(
                lat: 39.9255,
                lng: 32.8560,
                isLiveLocation: true,
                accuracyMeters: 25.0,
              );
            },
          ),
        ),
      );

      // 1. Tap circular 'My Location' button when permission is denied -> verify Ankara fallback SnackBar.
      final myLocationButton = find.byTooltip('My Location');
      expect(myLocationButton, findsOneWidget);
      await tester.tap(myLocationButton);
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Keeping Ankara center active'),
        findsOneWidget,
      );

      // 2. Tap the floating 'Directions' button -> verify OSRM route distance & ETA pill on compact card.
      final directionsButton = find.byTooltip('Directions');
      expect(directionsButton, findsOneWidget);
      await tester.tap(directionsButton);
      await tester.pumpAndSettle();

      expect(find.text('1.8 km · 5 min'), findsOneWidget);
      expect(find.text('Start'), findsOneWidget);

      // 3. Grant live geolocation and tap 'My Location' again -> clears stale route and centers on GPS.
      simulateLiveGps = true;
      await tester.tap(myLocationButton);
      await tester.pumpAndSettle();

      expect(find.text('Centered map on your current location.'), findsOneWidget);
      expect(find.text('Directions'), findsOneWidget);

      await tester.tap(find.byTooltip('Directions'));
      await tester.pumpAndSettle();
      expect(find.text('1.8 km · 5 min'), findsOneWidget);
    },
  );

  testWidgets(
    'SlotMapScreen streams all 24 live slots from ParkingService for lot_01 and updates status in real time',
    (tester) async {
      final controller = StreamController<List<ParkingSlotModel>>.broadcast();
      addTearDown(controller.close);
      final fakeService = _FakeParkingService(controller);

      await tester.pumpWidget(
        MaterialApp(
          home: SlotMapScreen(
            lotId: 'lot_01',
            parkingService: fakeService,
          ),
        ),
      );

      expect(fakeService.lastStreamedLotId, 'lot_01');
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      final initialSlots = ParkingSeedData.slotsForLot('lot_01');
      expect(initialSlots.length, 24);
      fakeService.currentSlots = initialSlots;
      controller.add(initialSlots);
      await tester.pumpAndSettle();

      // Verify live CAD mode (no offline banner), architectural landmarks, filter pills, and summary counters.
      expect(find.textContaining('Offline preview mode'), findsNothing);
      expect(find.text('GATE IN'), findsOneWidget);
      expect(find.text('CONTROL'), findsOneWidget);
      expect(find.text('GATE OUT'), findsOneWidget);
      expect(find.text('UTILITY'), findsOneWidget);
      expect(
        find.text(
          'EV CHARGING CONDUIT • 22KW SMART LOAD BALANCING • DUAL ISLAND',
        ),
        findsOneWidget,
      );
      expect(find.text('All'), findsOneWidget);
      expect(find.text('Standard'), findsOneWidget);
      expect(find.text('EV 22kW'), findsOneWidget);
      expect(find.text('ADA'), findsOneWidget);
      expect(find.text('Vacant'), findsOneWidget);
      expect(find.text('Occupied'), findsOneWidget);
      expect(find.text('Reserved'), findsOneWidget);
      expect(find.text('12'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(find.text('9'), findsOneWidget);

      // Verify all 24 bays (A01-A12, B01-B12) render inside the zoomable CAD canvas.
      for (final slot in initialSlots) {
        expect(find.text(slot.slotId), findsOneWidget);
      }

      // Occupied (A02) and Reserved (A06) bays must not be selectable for booking.
      await tester.tap(find.text('A02'));
      await tester.pumpAndSettle();
      expect(find.text('Book Slot'), findsNothing);

      await tester.tap(find.text('A06'));
      await tester.pumpAndSettle();
      expect(find.text('Book Slot'), findsNothing);

      // Tap vacant EV bay B01 -> shows bottom booking confirmation bar.
      await tester.tap(find.text('B01'));
      await tester.pumpAndSettle();
      expect(find.text('Book Slot'), findsOneWidget);
      expect(find.text('EV 22kW Bay'), findsOneWidget);

      // Emit a real-time status transition on B01 (available -> occupied) and confirm live update.
      final updatedSlots = initialSlots
          .map(
            (slot) => slot.slotId == 'B01'
                ? slot.copyWith(status: SlotStatus.occupied)
                : slot,
          )
          .toList();
      fakeService.currentSlots = updatedSlots;
      controller.add(updatedSlots);
      await tester.pumpAndSettle();

      expect(find.text('11'), findsOneWidget);
      expect(find.text('10'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(find.text('Book Slot'), findsNothing);

      // Tap vacant ADA bay A11 and press Book Slot -> opens BookingBottomSheet.
      await tester.tap(find.text('A11'));
      await tester.pumpAndSettle();
      expect(find.text('Book Slot'), findsOneWidget);
      expect(find.text('ADA Accessible'), findsOneWidget);

      await tester.tap(find.text('Book Slot'));
      await tester.pumpAndSettle();
      expect(find.text('Spot A11'), findsOneWidget);
      expect(find.text('Accessible / Disabled'), findsOneWidget);

      // Select 4 Hours and enter vehicle plate -> proceed to PaymentScreen.
      await tester.tap(find.text('4 Hours'));
      await tester.pumpAndSettle();
      expect(find.text('₺18.00'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField), '06 ANK 2026');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Proceed to Payment'));
      await tester.pumpAndSettle();

      expect(find.text('Checkout & Payment'), findsOneWidget);
      expect(find.text('06 ANK 2026'), findsOneWidget);
      expect(find.text('4 Hours'), findsOneWidget);
      expect(find.text('Confirm & Pay • ₺18.00'), findsOneWidget);

      await tester.tap(find.text('Confirm & Pay • ₺18.00'));
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();

      expect(fakeService.lastUpdatedLotId, 'lot_01');
      expect(fakeService.lastUpdatedSlotId, 'A11');
      expect(fakeService.lastUpdatedStatus, SlotStatus.reserved);

      expect(find.text('Smart Entry/Exit QR Pass'), findsOneWidget);
      expect(find.text('A11 (lot_01)'), findsOneWidget);
      expect(find.text('06 ANK 2026'), findsOneWidget);
      expect(find.text('₺18.00'), findsOneWidget);
      expect(find.text('Reserved • Awaiting Arrival'), findsOneWidget);

      // End parking & release spot -> resets RTDB slot back to available.
      final releaseBtn = find.text('End Parking & Release Spot');
      await tester.ensureVisible(releaseBtn);
      await tester.pumpAndSettle();
      await tester.tap(releaseBtn);
      await tester.pumpAndSettle();

      expect(fakeService.lastUpdatedLotId, 'lot_01');
      expect(fakeService.lastUpdatedSlotId, 'A11');
      expect(fakeService.lastUpdatedStatus, SlotStatus.available);
    },
  );

  testWidgets(
    'BookingScreen supports custom hour stepper, validates plate number, and surfaces BookingService conflicts',
    (tester) async {
      final fakeBookingService = _FakeBookingService()
        ..errorToThrow = StateError('Slot A03 is already reserved.');

      await tester.pumpWidget(
        MaterialApp(
          home: BookingScreen(
            lotId: 'lot_01',
            slotId: 'A03',
            lotName: 'Central Plaza Smart Garage',
            pricePerHour: 4.50,
            slotType: SlotType.standard,
            bookingService: fakeBookingService,
            firebaseAvailable: false,
          ),
        ),
      );

      expect(find.text('1 hr'), findsOneWidget);
      expect(find.text('\$4.50'), findsOneWidget);

      await tester.tap(find.byKey(const Key('increase_duration_button')));
      await tester.pumpAndSettle();
      expect(find.text('2 hrs'), findsOneWidget);
      expect(find.text('\$9.00'), findsOneWidget);

      await tester.tap(find.byKey(const Key('decrease_duration_button')));
      await tester.pumpAndSettle();
      expect(find.text('1 hr'), findsOneWidget);
      expect(find.text('\$4.50'), findsOneWidget);

      // Empty plate triggers form validation error without navigating.
      await tester.enterText(
        find.byKey(const Key('vehicle_plate_field')),
        '',
      );
      await tester.tap(find.byKey(const Key('confirm_booking_button')));
      await tester.pumpAndSettle();
      expect(find.text('Please enter your vehicle plate number.'), findsOneWidget);

      // Valid plate triggers BookingService and surfaces conflict StateError.
      await tester.enterText(
        find.byKey(const Key('vehicle_plate_field')),
        '34TEST99',
      );
      await tester.tap(find.byKey(const Key('confirm_booking_button')));
      await tester.pumpAndSettle();
      expect(find.text('Slot A03 is already reserved.'), findsOneWidget);
      expect(find.text('Booking Confirmed'), findsNothing);
    },
  );

  testWidgets(
    'SmartParkingApp persistent NavigationBar switches between Map, My Bookings, and Settings with booking lifecycle sync',
    (tester) async {
      await tester.pumpWidget(
        const SmartParkingApp(
          firebaseInitialized: false,
          enableNativeMapView: false,
        ),
      );

      final demoButton = find.text('Continue in Demo Mode');
      await tester.ensureVisible(demoButton);
      await tester.pumpAndSettle();
      await tester.tap(demoButton);
      await tester.pumpAndSettle();

      // Persistent Material 3 bottom NavigationBar with 3 destinations.
      expect(find.byKey(const Key('main_bottom_navigation')), findsOneWidget);
      expect(find.text('Map'), findsOneWidget);
      expect(find.text('My Bookings'), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);

      // Book bay A01 through the persistent Map tab nested navigator using Section 3 flow.
      final viewSlotsButton = find.text('View Slots');
      await tester.ensureVisible(viewSlotsButton);
      await tester.pumpAndSettle();
      await tester.tap(viewSlotsButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('A01'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Book Slot'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Proceed to Payment'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm & Pay • ₺4.50'));
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();

      // Confirm automatic switch to My Bookings tab with active QR pass + seeded past reservation.
      expect(find.text('Active Passes (1)'), findsOneWidget);
      expect(find.text('Smart Entry/Exit QR Pass'), findsOneWidget);
      expect(find.text('A01 (lot_01)'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Completed & Past (1)'),
        250,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      expect(find.text('Completed & Past (1)'), findsOneWidget);
      expect(find.text('Spot B04 • 06ANK240'), findsOneWidget);

      // Scroll back to End Parking & Release Spot and release the bay.
      await tester.scrollUntilVisible(
        find.text('End Parking & Release Spot'),
        -250,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('End Parking & Release Spot'));
      await tester.pumpAndSettle();

      expect(find.text('No active reservations'), findsOneWidget);
      expect(find.text('Find Parking Spot'), findsOneWidget);

      await tester.tap(find.byKey(const Key('browse_parking_from_bookings_button')));
      await tester.pumpAndSettle();

      expect(find.text('GATE IN'), findsOneWidget);
      expect(find.text('12'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
    },
  );

  testWidgets(
    'SettingsScreen manages profile, vehicles, payment methods, live ThemeMode switching, preferences, and log out',
    (tester) async {
      await tester.pumpWidget(
        const SmartParkingApp(
          firebaseInitialized: false,
          enableNativeMapView: false,
        ),
      );

      final demoButton = find.text('Continue in Demo Mode');
      await tester.ensureVisible(demoButton);
      await tester.pumpAndSettle();
      await tester.tap(demoButton);
      await tester.pumpAndSettle();

      // Open Settings tab.
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Account & Settings'), findsOneWidget);

      final settingsScrollable = find.byType(Scrollable).last;

      // 1. Edit Profile
      await tester.tap(find.byKey(const Key('edit_profile_button')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('edit_profile_name_field')),
        'Omar Demir',
      );
      await tester.enterText(
        find.byKey(const Key('edit_profile_plate_field')),
        '06ANK999',
      );
      await tester.tap(find.byKey(const Key('save_profile_button')));
      await tester.pumpAndSettle();

      expect(find.text('Omar Demir'), findsOneWidget);
      expect(find.text('Default Plate: 06ANK999'), findsOneWidget);

      // 2. Add Vehicle
      await tester.scrollUntilVisible(
        find.byKey(const Key('add_vehicle_button')),
        200,
        scrollable: settingsScrollable,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('add_vehicle_button')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('vehicle_dialog_plate_field')),
        '34EV777',
      );
      await tester.enterText(
        find.byKey(const Key('vehicle_dialog_label_field')),
        'Work EV',
      );
      await tester.tap(find.byKey(const Key('confirm_save_vehicle_button')));
      await tester.pumpAndSettle();

      expect(find.text('34EV777'), findsOneWidget);
      expect(find.text('Work EV'), findsOneWidget);

      // 3. Payment Methods - Add Mock Card & verify Default badge
      await tester.scrollUntilVisible(
        find.byKey(const Key('add_payment_card_button')),
        200,
        scrollable: settingsScrollable,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('add_payment_card_button')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('card_number_input')),
        '4111111111119876',
      );
      await tester.tap(find.byKey(const Key('confirm_add_card_button')));
      await tester.pumpAndSettle();

      expect(find.textContaining('9876'), findsOneWidget);

      // 4. ThemeMode 3-option selector updates MaterialApp immediately
      await tester.scrollUntilVisible(
        find.byKey(const Key('theme_mode_dark')),
        200,
        scrollable: settingsScrollable,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('theme_mode_dark')));
      await tester.pumpAndSettle();

      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        ThemeMode.dark,
      );

      await tester.tap(find.byKey(const Key('theme_mode_light')));
      await tester.pumpAndSettle();
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        ThemeMode.light,
      );

      // 5. Preferences, language chips, and Help & About dialog
      await tester.scrollUntilVisible(
        find.byKey(const Key('pref_ev_updates')),
        200,
        scrollable: settingsScrollable,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pref_ev_updates')));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const Key('language_ar')),
        200,
        scrollable: settingsScrollable,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('language_ar')));
      await tester.pumpAndSettle();
      expect(find.text('العربية'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const Key('help_about_tile')),
        200,
        scrollable: settingsScrollable,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('help_about_tile')));
      await tester.pumpAndSettle();
      expect(find.text('About Smart Parking'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      // 6. Log Out with confirmation
      await tester.scrollUntilVisible(
        find.byKey(const Key('logout_button')),
        200,
        scrollable: settingsScrollable,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('logout_button')));
      await tester.pumpAndSettle();

      expect(
        find.text('Are you sure you want to log out of your Smart Parking session?'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('confirm_logout_button')));
      await tester.pumpAndSettle();

      expect(find.text('Welcome Back'), findsOneWidget);
    },
  );

  group('Data models', () {
    test('ParkingLotModel serializes and deserializes cleanly', () {
      const lot = ParkingLotModel(
        id: 'lot_01',
        name: 'Central Plaza Garage',
        address: '100 Main Street',
        lat: 39.9334,
        lng: 32.8597,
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

    test('ParkingService builds 24-bay layouts for lot_02 and lot_03 and preserves lotIds', () {
      expect(ParkingService.normalizeLotId('lot_02'), 'lot_02');
      expect(ParkingService.normalizeLotId('lot_03'), 'lot_03');
      expect(ParkingService.normalizeLotId('osm_501'), 'osm_501');

      final lot02Slots = ParkingService.buildDefaultSlotsForLot('lot_02');
      expect(lot02Slots.length, 24);
      expect(lot02Slots.keys.first, 'A01');
      expect(lot02Slots.keys.last, 'B12');
      expect(lot02Slots['A07']?['type'], 'ev_charging');
      expect(lot02Slots['A11']?['type'], 'disabled');

      final lot03Slots = ParkingService.buildDefaultSlotsForLot('lot_03');
      expect(lot03Slots.length, 24);
      expect(lot03Slots.keys.first, 'A01');
      expect(lot03Slots.keys.last, 'B12');
      expect(lot03Slots['B01']?['type'], 'ev_charging');
      expect(lot03Slots['A11']?['type'], 'disabled');
    });

    testWidgets(
      'SlotMapScreen displays dynamic Seed 24 Bays (lot_02) button when empty and seeds lot_02',
      (tester) async {
        final manualController =
            StreamController<List<ParkingSlotModel>>.broadcast();
        addTearDown(manualController.close);
        final manualFakeService = _FakeParkingService(manualController);

        await tester.pumpWidget(
          MaterialApp(
            home: SlotMapScreen(
              lotId: 'lot_02',
              lot: ParkingSeedData.sampleLots[1],
              parkingService: manualFakeService,
              autoSeedWhenEmpty: false,
            ),
          ),
        );

        manualController.add(const <ParkingSlotModel>[]);
        await tester.pumpAndSettle();

        expect(find.text('Seed 24 Bays (lot_02)'), findsOneWidget);
        await tester.tap(find.text('Seed 24 Bays (lot_02)'));
        await tester.pumpAndSettle();

        expect(manualFakeService.lastSeededLotId, 'lot_02');
        expect(find.text('A01'), findsOneWidget);
        expect(find.text('B12'), findsOneWidget);
      },
    );

    testWidgets(
      'SlotMapScreen auto-seeds empty lot_02 and syncs booking and release under lot_02',
      (tester) async {
        final autoController =
            StreamController<List<ParkingSlotModel>>.broadcast();
        addTearDown(autoController.close);
        final autoFakeService = _FakeParkingService(autoController);

        await tester.pumpWidget(
          MaterialApp(
            home: SlotMapScreen(
              lotId: 'lot_02',
              lot: ParkingSeedData.sampleLots[1],
              parkingService: autoFakeService,
            ),
          ),
        );

        autoController.add(const <ParkingSlotModel>[]);
        await tester.pumpAndSettle();

        expect(autoFakeService.lastSeededLotId, 'lot_02');
        expect(find.text('A07'), findsOneWidget);

        await tester.tap(find.text('A07'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Book Slot'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField), '06 EV 2026');
        await tester.tap(find.text('Proceed to Payment'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Confirm & Pay • ₺6.00'));
        await tester.pump(const Duration(milliseconds: 700));
        await tester.pumpAndSettle();

        expect(autoFakeService.lastUpdatedLotId, 'lot_02');
        expect(autoFakeService.lastUpdatedSlotId, 'A07');
        expect(autoFakeService.lastUpdatedStatus, SlotStatus.reserved);
        expect(find.text('A07 (lot_02)'), findsOneWidget);

        final releaseBtn = find.text('End Parking & Release Spot');
        await tester.ensureVisible(releaseBtn);
        await tester.pumpAndSettle();
        await tester.tap(releaseBtn);
        await tester.pumpAndSettle();

        expect(autoFakeService.lastUpdatedLotId, 'lot_02');
        expect(autoFakeService.lastUpdatedSlotId, 'A07');
        expect(autoFakeService.lastUpdatedStatus, SlotStatus.available);
      },
    );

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
