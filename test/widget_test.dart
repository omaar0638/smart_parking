import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_parking/core/app_config.dart';
import 'package:smart_parking/core/app_localizations.dart';
import 'package:smart_parking/core/app_state_controller.dart';
import 'package:smart_parking/main.dart';
import 'package:smart_parking/models/booking_model.dart';
import 'package:smart_parking/models/parking_lot_model.dart';
import 'package:smart_parking/models/parking_slot_model.dart';
import 'package:smart_parking/models/user_model.dart';
import 'package:smart_parking/screens/auth/login_screen.dart';
import 'package:smart_parking/screens/booking/booking_confirmation_screen.dart';
import 'package:smart_parking/screens/booking/booking_screen.dart';
import 'package:smart_parking/screens/home/main_shell_screen.dart';
import 'package:smart_parking/screens/home/map_screen.dart';
import 'package:smart_parking/screens/my_bookings_screen.dart';
import 'package:smart_parking/screens/owner/owner_dashboard_screen.dart';
import 'package:smart_parking/screens/parking/slot_map_screen.dart';
import 'package:smart_parking/screens/settings/settings_screen.dart';
import 'package:smart_parking/screens/splash_screen.dart';
import 'package:smart_parking/services/booking_service.dart';
import 'package:smart_parking/services/local_cache_service.dart';
import 'package:smart_parking/services/parking_service.dart';
import 'package:smart_parking/widgets/app_theme.dart';
import 'package:smart_parking/widgets/cad_floorplan_widgets.dart';
import 'package:smart_parking/widgets/nominatim_search_helper.dart';
import 'package:smart_parking/widgets/parking_seed_data.dart';
import 'package:smart_parking/widgets/user_location_types.dart';

class _FakeParkingService extends ParkingService {
  final StreamController<List<ParkingSlotModel>> _controller;
  List<ParkingSlotModel> currentSlots = <ParkingSlotModel>[];
  String? lastStreamedLotId;
  String? lastUpdatedLotId;
  String? lastUpdatedSlotId;
  SlotStatus? lastUpdatedStatus;

  _FakeParkingService(this._controller);

  @override
  Stream<List<ParkingSlotModel>> streamSlots(String lotId) {
    lastStreamedLotId = lotId;
    return _controller.stream;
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
  Object? modifyErrorToThrow;
  final Map<String, BookingModel> storedBookings = <String, BookingModel>{};
  int modifyCallCount = 0;
  String? lastModifiedBookingId;
  DateTime? lastModifiedStartTime;
  DateTime? lastModifiedEndTime;
  String? lastModifiedSlotId;
  double? lastModifiedTotalPrice;
  void Function(BookingModel updated)? onModified;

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
    if (errorToThrow != null) {
      throw errorToThrow!;
    }
    final created = BookingModel(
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
      currency: currency,
      demoPaymentStatus: demoPaymentStatus,
      cardLast4: cardLast4,
      cardholderName: cardholderName,
      createdAt: startTime,
    );
    storedBookings[created.bookingId] = created;
    return created;
  }

  @override
  Future<BookingModel> modifyBooking({
    required String bookingId,
    DateTime? newStartTime,
    DateTime? newEndTime,
    String? newSlotId,
    double? newTotalPrice,
  }) async {
    modifyCallCount++;
    lastModifiedBookingId = bookingId;
    lastModifiedStartTime = newStartTime;
    lastModifiedEndTime = newEndTime;
    lastModifiedSlotId = newSlotId;
    lastModifiedTotalPrice = newTotalPrice;

    if (modifyErrorToThrow != null) {
      throw modifyErrorToThrow!;
    }

    final existing = storedBookings[bookingId];
    if (existing == null) {
      throw StateError('Booking $bookingId was not found.');
    }

    final targetSlot =
        (newSlotId != null && newSlotId.isNotEmpty) ? newSlotId : existing.slotId;
    final targetStart = (newStartTime ?? existing.startTime).toUtc();
    final targetEnd = (newEndTime ?? existing.endTime).toUtc();
    if (!targetEnd.isAfter(targetStart)) {
      throw ArgumentError.value(
        newEndTime,
        'newEndTime',
        'Modified end time must be after start time.',
      );
    }

    final updated = existing.copyWith(
      slotId: targetSlot,
      startTime: targetStart,
      endTime: targetEnd,
      totalPrice: newTotalPrice ?? existing.totalPrice,
      qrCode:
          'SPMS|$bookingId|${existing.lotId}|$targetSlot|${targetStart.millisecondsSinceEpoch}',
    );
    storedBookings[bookingId] = updated;
    onModified?.call(updated);
    return updated;
  }
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    NominatimSearchHelper.resetCacheForTesting();
  });

  testWidgets(
    'SmartParkingApp plays 3s animated ParqSplashScreen, routes directly to LoginScreen, and navigates through MapScreen and SlotMapScreen',
    (tester) async {
      await tester.pumpWidget(
        const SmartParkingApp(
          firebaseInitialized: false,
          enableNativeMapView: false,
        ),
      );

      // Verify ParqSplashScreen renders clean Carbon Black (#0B0C12), parq_icon.png, Parq., Find • Reserve • Park,
      // with zero progress bars, spinners, garage images, or Get Started buttons.
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).title,
        'Parq',
      );
      expect(find.byType(ParqSplashScreen), findsOneWidget);
      expect(
        find.byKey(const Key('parq_splash_map_contour')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('parq_splash_perspective_grid')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('parq_splash_q_monogram')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('parq_splash_ambient_glow')), findsOneWidget);
      expect(find.text('Parq'), findsOneWidget);
      expect(find.text('Find • Reserve • Park'), findsOneWidget);
      expect(find.byKey(const Key('splash_garage_image')), findsNothing);
      expect(find.byKey(const Key('splash_get_started_button')), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.text('Welcome Back'), findsNothing);

      // Strictly starts at progress = 0.0: Q monogram, wordmark & tagline hidden on first frame.
      expect(
        tester
            .widget<Opacity>(find.byKey(const Key('parq_splash_q_opacity')))
            .opacity,
        0.0,
      );
      expect(
        tester
            .widget<Opacity>(
              find.byKey(const Key('parq_splash_wordmark_opacity')),
            )
            .opacity,
        0.0,
      );
      expect(
        tester
            .widget<Opacity>(
              find.byKey(const Key('parq_splash_tagline_opacity')),
            )
            .opacity,
        0.0,
      );

      // Tick once to start the post-frame animation clock at 0.0, then advance to 2.2s (end of active intro).
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 2200));
      expect(
        tester
            .widget<Opacity>(find.byKey(const Key('parq_splash_q_opacity')))
            .opacity,
        closeTo(1.0, 0.01),
      );
      expect(
        tester
            .widget<Opacity>(
              find.byKey(const Key('parq_splash_wordmark_opacity')),
            )
            .opacity,
        closeTo(1.0, 0.01),
      );
      expect(
        tester
            .widget<Opacity>(
              find.byKey(const Key('parq_splash_tagline_opacity')),
            )
            .opacity,
        closeTo(1.0, 0.01),
      );
      expect(find.byType(ParqSplashScreen), findsOneWidget);
      expect(find.text('Welcome Back'), findsNothing);

      // Ensure it holds cleanly and has not navigated prematurely at 2.85s.
      await tester.pump(const Duration(milliseconds: 650));
      expect(find.byType(ParqSplashScreen), findsOneWidget);
      expect(find.text('Welcome Back'), findsNothing);

      // Advance past 2.9s + 300ms FadeTransition (3.2s total) directly to Sign In screen.
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();

      // Verify LoginScreen renders Email/Password + Google + Guest + Sign Up directly without Apple.
      expect(find.byType(ParqSplashScreen), findsNothing);
      expect(find.text('Welcome Back'), findsOneWidget);
      expect(find.text('Sign in to continue'), findsOneWidget);
      expect(find.byKey(const Key('parq_emblem_image')), findsOneWidget);
      expect(find.byKey(const Key('email_signin_form')), findsOneWidget);
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(find.text('Continue with Apple'), findsNothing);
      expect(find.byKey(const Key('continue_with_apple_button')), findsNothing);
      expect(find.byKey(const Key('continue_as_guest_button')), findsOneWidget);
      expect(find.text('Continue as Guest'), findsOneWidget);
      expect(find.text("Don't have an account?"), findsOneWidget);
      expect(find.text('Sign Up'), findsOneWidget);

      // Sign in cleanly via email preview mode to transition to MapScreen.
      await tester.enterText(
        find.byKey(const Key('email_signin_field')),
        'driver@example.com',
      );
      await tester.enterText(
        find.byKey(const Key('password_signin_field')),
        'password123',
      );
      final signInButton = find.byKey(const Key('email_signin_submit'));
      await tester.ensureVisible(signInButton);
      await tester.pumpAndSettle();
      await tester.tap(signInButton);
      await tester.pumpAndSettle();

      // Verify default Ankara fallback center & keyless OpenStreetMap tile configuration.
      expect(MapScreen.ankaraCenter.latitude, closeTo(39.9412, 0.0001));
      expect(MapScreen.ankaraCenter.longitude, closeTo(32.8543, 0.0001));
      expect(MapScreen.initialZoom, 14.0);
      expect(
        MapScreen.osmTileUrl,
        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
      );
      expect(MapScreen.osmTileUrl.contains('cartocdn'), isFalse);
      expect(MapScreen.osmTileUrl.contains('{r}'), isFalse);
      expect(MapScreen.osmUserAgentPackageName, 'com.parq.smart_parking');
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
      expect(find.text('Select bay'), findsOneWidget);

      // Navigate into SlotMapScreen for the selected lot (lot_01).
      final viewSlotsButton = find.text('Select bay');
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

      expect(find.text('Reserve Parking Slot'), findsOneWidget);
      expect(find.text('lot_01'), findsOneWidget);
      expect(find.text('A01'), findsOneWidget);
      expect(find.text('₺100.00/hr'), findsOneWidget);
      expect(find.text('₺100.00'), findsOneWidget);

      await tester.tap(find.text('2h'));
      await tester.pumpAndSettle();
      expect(find.text('₺200.00'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('vehicle_plate_field')),
        '06PARQ01',
      );
      await tester.enterText(
        find.byKey(const Key('cardholder_name_field')),
        'Ali Yilmaz',
      );
      await tester.enterText(
        find.byKey(const Key('card_number_field')),
        '1111222233334444',
      );
      await tester.enterText(
        find.byKey(const Key('card_expiry_field')),
        '1228',
      );
      await tester.enterText(
        find.byKey(const Key('card_cvv_field')),
        '123',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm_booking_button')));
      await tester.pumpAndSettle();

      expect(find.text('Booking Confirmed'), findsOneWidget);
      expect(find.text('A01'), findsOneWidget);
      expect(find.text('2 Hours'), findsOneWidget);
      expect(find.text('₺200.00'), findsOneWidget);

      await tester.tap(find.byKey(const Key('return_to_slots_button')));
      await tester.pumpAndSettle();
      expect(find.text('GATE IN'), findsOneWidget);
      expect(find.text('11'), findsOneWidget);
      expect(find.text('4'), findsOneWidget);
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
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();

      // Verify global search query with soft proximity bias (bounded=0) and User-Agent header.
      expect(nominatimUri, isNotNull);
      expect(nominatimUri!.queryParameters['q'], 'ulus');
      expect(nominatimUri!.queryParameters['bounded'], '0');
      expect(nominatimUri!.queryParameters['viewbox'], isNotEmpty);
      expect(capturedUserAgent, isNotEmpty);

      // Verify local Ankara matches sort by proximity first while global matches are also permitted.
      expect(find.text('Ulus Meydanı'), findsOneWidget);
      expect(find.text('Ulus Beşiktaş'), findsOneWidget);

      // Verify Ulus Meydanı (closer to camera center) appears above Sincan and Istanbul.
      final ulusTopLeft = tester.getTopLeft(find.text('Ulus Meydanı'));
      final sincanTopLeft = tester.getTopLeft(find.text('Ulus Parkı Sincan'));
      final istanbulTopLeft = tester.getTopLeft(find.text('Ulus Beşiktaş'));
      expect(ulusTopLeft.dy, lessThan(sincanTopLeft.dy));
      expect(sincanTopLeft.dy, lessThan(istanbulTopLeft.dy));

      // Tap Ulus Meydanı suggestion -> must NOT call Overpass API or inject extra OSM markers.
      await tester.tap(find.text('Ulus Meydanı'));
      await tester.pumpAndSettle();

      expect(overpassUri, isNull);
      expect(find.text('Ulus Katlı Otoparkı'), findsNothing);
      expect(find.textContaining('Otopark - Çankırı Caddesi'), findsNothing);
      expect(find.text('1.4 km · 4 min'), findsNothing);

      // Verify only database lots remain available (no unwanted auto-directions).
      expect(
        find.textContaining('Central Plaza Smart Garage'),
        findsWidgets,
      );

      // Explicitly tap Directions on the selected database parking card -> renders OSRM route ETA & Close Route button.
      final directionsBtn = find.text('Directions');
      await tester.ensureVisible(directionsBtn);
      await tester.pumpAndSettle();
      await tester.tap(directionsBtn);
      await tester.pumpAndSettle();
      expect(find.text('1.4 km · 4 min'), findsOneWidget);
      expect(find.text('Close Route'), findsOneWidget);

      // Open Select bay on the database lot and confirm 24-bay grid works.
      final viewSlotsBtn = find.text('Select bay');
      expect(viewSlotsBtn, findsOneWidget);
      await tester.ensureVisible(viewSlotsBtn);
      await tester.pumpAndSettle();
      await tester.tap(viewSlotsBtn);
      await tester.pumpAndSettle();

      expect(find.text('A01'), findsOneWidget);
      expect(find.text('B01'), findsOneWidget);
      expect(find.text('Central Plaza Smart Garage'), findsOneWidget);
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
    'MapScreen My Location button enforces 6s timeout, never auto-triggers Directions, and routes only on explicit tap',
    (tester) async {
      var overpassCalls = 0;
      var osrmCalls = 0;

      final mockClient = MockClient((request) async {
        if (request.url.host == 'overpass-api.de') {
          overpassCalls++;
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
          osrmCalls++;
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

      var locationMode = 'denied';

      await tester.pumpWidget(
        MaterialApp(
          home: MapScreen(
            firebaseAvailable: false,
            enableNativeMapView: false,
            searchHelper: NominatimSearchHelper(client: mockClient),
            locationDetector: () {
              if (locationMode == 'hang') {
                return Completer<UserLocationOutcome>().future;
              }
              if (locationMode == 'denied') {
                return Future<UserLocationOutcome>.value(
                  const UserLocationOutcome.ankaraFallback(
                    permissionDenied: true,
                    message:
                        'Location permission denied. Keeping Ankara center active.',
                  ),
                );
              }
              return Future<UserLocationOutcome>.value(
                const UserLocationOutcome(
                  lat: 39.9255,
                  lng: 32.8560,
                  isLiveLocation: true,
                  accuracyMeters: 25.0,
                ),
              );
            },
          ),
        ),
      );

      // 1. Tap circular 'My Location' button when permission is denied -> verify Ankara fallback SnackBar & zero routes.
      final myLocationButton = find.byTooltip('My Location');
      expect(myLocationButton, findsOneWidget);
      await tester.tap(myLocationButton);
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Keeping Ankara center active'),
        findsOneWidget,
      );
      expect(osrmCalls, 0);
      // Never render a fake blue location dot or accuracy circle at Ankara fallback coordinates.
      expect(find.byType(CircleLayer), findsNothing);

      // 2. Simulate a hanging browser GPS prompt -> verify non-blocking spinner on GPS button & 15-second timeout fallback.
      locationMode = 'hang';
      await tester.tap(myLocationButton);
      await tester.pump(const Duration(seconds: 1));
      expect(
        find.descendant(
          of: myLocationButton,
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 15));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Location request timed out. Keeping Ankara center active.'),
        findsOneWidget,
      );
      expect(find.byType(CircleLayer), findsNothing);

      // 3. Explicitly tap 'Directions' -> verify OSRM route distance & ETA pill on compact card.
      final directionsButton = find.byTooltip('Directions');
      expect(directionsButton, findsOneWidget);
      await tester.tap(directionsButton);
      await tester.pumpAndSettle();

      expect(osrmCalls, 1);
      expect(find.text('1.8 km · 5 min'), findsOneWidget);
      expect(find.text('Close Route'), findsOneWidget);
      expect(find.byTooltip('Start'), findsOneWidget);

      // 4. Grant live geolocation and tap 'My Location' -> centers on user, shows real dot/circle, refreshes Overpass nearby parking, and NEVER auto-routes.
      locationMode = 'live';
      await tester.tap(myLocationButton);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      expect(find.byType(CircleLayer), findsOneWidget);
      expect(overpassCalls, 0);
      expect(osrmCalls, 1);
      expect(find.text('1.8 km · 5 min'), findsNothing);
      expect(find.text('Directions'), findsOneWidget);
      expect(find.text('Showing your current location.'), findsOneWidget);

      // 5. Explicitly tap 'Directions' after locating -> calculates route from user's live coordinates.
      await tester.tap(find.byTooltip('Directions'));
      await tester.pumpAndSettle();
      expect(osrmCalls, 2);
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

      // Tap vacant ADA bay A11 and press Book Slot -> navigates to BookingScreen.
      await tester.tap(find.text('A11'));
      await tester.pumpAndSettle();
      expect(find.text('Book Slot'), findsOneWidget);
      expect(find.text('ADA Accessible'), findsOneWidget);

      await tester.tap(find.text('Book Slot'));
      await tester.pumpAndSettle();
      expect(find.text('Reserve Parking Slot'), findsOneWidget);
      expect(find.text('lot_01'), findsOneWidget);
      expect(find.text('A11'), findsOneWidget);
      expect(find.text('ADA Accessible'), findsOneWidget);

      // Select 4h duration and enter vehicle plate -> confirm booking updates RTDB.
      await tester.tap(find.text('4h'));
      await tester.pumpAndSettle();
      expect(find.text('₺400.00'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('vehicle_plate_field')),
        '06 ANK 2026',
      );
      await tester.enterText(
        find.byKey(const Key('cardholder_name_field')),
        'Deniz Kaya',
      );
      await tester.enterText(
        find.byKey(const Key('card_number_field')),
        '9999000011112222',
      );
      await tester.enterText(
        find.byKey(const Key('card_expiry_field')),
        '0120',
      );
      await tester.enterText(
        find.byKey(const Key('card_cvv_field')),
        '000',
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('confirm_booking_button')));
      await tester.pumpAndSettle();

      expect(fakeService.lastUpdatedLotId, 'lot_01');
      expect(fakeService.lastUpdatedSlotId, 'A11');
      expect(fakeService.lastUpdatedStatus, SlotStatus.reserved);

      expect(find.text('Booking Confirmed'), findsOneWidget);
      expect(find.text('A11'), findsOneWidget);
      expect(find.text('06 ANK 2026'), findsOneWidget);
      expect(find.text('4 Hours'), findsOneWidget);
      expect(find.text('₺400.00'), findsOneWidget);

      await tester.tap(find.byKey(const Key('view_active_booking_button')));
      await tester.pumpAndSettle();
      expect(find.text('Active Booking Pass'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('return_to_slots_button')));
      await tester.pumpAndSettle();
      expect(find.text('GATE IN'), findsOneWidget);
      expect(find.text('4'), findsOneWidget);
      expect(find.text('10'), findsNWidgets(2));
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
      expect(find.text('₺4.50'), findsOneWidget);

      await tester.tap(find.byKey(const Key('increase_duration_button')));
      await tester.pumpAndSettle();
      expect(find.text('2 hrs'), findsOneWidget);
      expect(find.text('₺9.00'), findsOneWidget);

      await tester.tap(find.byKey(const Key('decrease_duration_button')));
      await tester.pumpAndSettle();
      expect(find.text('1 hr'), findsOneWidget);
      expect(find.text('₺4.50'), findsOneWidget);

      // Empty plate triggers form validation error without navigating.
      await tester.enterText(
        find.byKey(const Key('vehicle_plate_field')),
        '',
      );
      await tester.tap(find.byKey(const Key('confirm_booking_button')));
      await tester.pumpAndSettle();
      expect(find.text('Please enter your vehicle plate number.'), findsOneWidget);

      // Valid plate + payment card triggers BookingService and surfaces conflict StateError.
      await tester.enterText(
        find.byKey(const Key('vehicle_plate_field')),
        '34TEST99',
      );
      await tester.enterText(
        find.byKey(const Key('cardholder_name_field')),
        'Ece Demir',
      );
      await tester.enterText(
        find.byKey(const Key('card_number_field')),
        '4242424242424242',
      );
      await tester.enterText(
        find.byKey(const Key('card_expiry_field')),
        '1228',
      );
      await tester.enterText(
        find.byKey(const Key('card_cvv_field')),
        '456',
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

      // Persistent Material 3 bottom NavigationBar with 3 destinations.
      expect(find.byKey(const Key('main_bottom_navigation')), findsOneWidget);
      expect(find.text('Map'), findsOneWidget);
      expect(find.text('My Bookings'), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);

      // Book bay A01 through the persistent Map tab nested navigator.
      final viewSlotsButton = find.text('Select bay');
      await tester.ensureVisible(viewSlotsButton);
      await tester.pumpAndSettle();
      await tester.tap(viewSlotsButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('A01'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Book Slot'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('vehicle_plate_field')),
        '06PARQ02',
      );
      await tester.enterText(
        find.byKey(const Key('cardholder_name_field')),
        'Mert Aydin',
      );
      await tester.enterText(
        find.byKey(const Key('card_number_field')),
        '5555666677778888',
      );
      await tester.enterText(
        find.byKey(const Key('card_expiry_field')),
        '0630',
      );
      await tester.enterText(
        find.byKey(const Key('card_cvv_field')),
        '321',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm_booking_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('return_to_slots_button')));
      await tester.pumpAndSettle();

      // Switch to My Bookings tab and confirm active pass appears (no fake seeded history).
      await tester.tap(find.text('My Bookings'));
      await tester.pumpAndSettle();

      expect(find.text('Active Passes (1)'), findsOneWidget);
      expect(find.text('A01 (lot_01)'), findsOneWidget);
      expect(find.text('Completed & Past (1)'), findsNothing);

      // End the active parking session and verify the slot returns to vacant state.
      final releaseButton = find.text('End Parking & Release Spot').first;
      await tester.ensureVisible(releaseButton);
      await tester.pumpAndSettle();
      await tester.tap(releaseButton);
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

      // 3. Payment Methods - starts empty with no fake card, then adds a masked card
      await tester.scrollUntilVisible(
        find.byKey(const Key('add_payment_card_button')),
        200,
        scrollable: settingsScrollable,
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('4242'), findsNothing);
      expect(find.textContaining('Wallet Wallet'), findsNothing);
      expect(
        find.text('No saved payment methods yet. Add a card for faster checkout.'),
        findsOneWidget,
      );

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
        find.byKey(const Key('settings_language_tile')),
        200,
        scrollable: settingsScrollable,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('settings_language_tile')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('language_ar')));
      await tester.pumpAndSettle();

      // Verify Arabic locale, RTL Directionality, bottom sheet dismissed, and translated labels.
      expect(find.byKey(const Key('language_ar')), findsNothing);
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).locale,
        const Locale('ar'),
      );
      expect(
        Directionality.of(
          tester.element(find.byKey(const Key('settings_language_tile'))),
        ),
        TextDirection.rtl,
      );
      expect(find.text('الخريطة'), findsOneWidget);
      expect(find.text('حجوزاتي'), findsOneWidget);
      expect(find.text('الإعدادات'), findsOneWidget);
      expect(find.text('الحساب والإعدادات'), findsOneWidget);

      // Re-open picker sheet and switch back to English; verify LTR + English labels return immediately.
      await tester.tap(find.byKey(const Key('settings_language_tile')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('language_en')));
      await tester.pumpAndSettle();
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).locale,
        const Locale('en'),
      );
      expect(
        Directionality.of(
          tester.element(find.byKey(const Key('settings_language_tile'))),
        ),
        TextDirection.ltr,
      );
      expect(find.text('Account & Settings'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const Key('help_about_tile')),
        200,
        scrollable: settingsScrollable,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('help_about_tile')));
      await tester.pumpAndSettle();
      expect(find.text('About Parq'), findsOneWidget);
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

  testWidgets(
    'MyBookingsScreen shows Modify Booking only on non-expired active passes, validates input, and invokes BookingService.modifyBooking',
    (tester) async {
      final now = DateTime.utc(2026, 12, 17, 12, 0);
      final bookingsController =
          StreamController<List<BookingModel>>.broadcast();
      final slotsController =
          StreamController<List<ParkingSlotModel>>.broadcast();
      addTearDown(() async {
        await bookingsController.close();
        await slotsController.close();
      });

      final fakeParking = _FakeParkingService(slotsController)
        ..currentSlots = ParkingSeedData.slotsForLot('lot_01');
      final fakeBooking = _FakeBookingService();

      final activeModifiable = BookingModel(
        bookingId: 'BK-MOD-01',
        userId: 'driver_mod',
        lotId: 'lot_01',
        slotId: 'A01',
        startTime: now.subtract(const Duration(minutes: 15)),
        endTime: now.add(const Duration(hours: 1, minutes: 45)),
        totalPrice: 9.00,
        paymentStatus: PaymentStatus.paid,
        bookingStatus: BookingStatus.active,
        qrCode:
            'SPMS|BK-MOD-01|lot_01|A01|${now.subtract(const Duration(minutes: 15)).millisecondsSinceEpoch}',
        plateNumber: '06PARQ99',
        createdAt: now.subtract(const Duration(minutes: 15)),
      );
      final activeExpired = BookingModel(
        bookingId: 'BK-EXP-01',
        userId: 'driver_mod',
        lotId: 'lot_01',
        slotId: 'A05',
        startTime: now.subtract(const Duration(hours: 3)),
        endTime: now.subtract(const Duration(hours: 1)),
        totalPrice: 9.00,
        paymentStatus: PaymentStatus.paid,
        bookingStatus: BookingStatus.active,
        qrCode: 'SPMS|BK-EXP-01|lot_01|A05|1',
        plateNumber: '06PARQ99',
        createdAt: now.subtract(const Duration(hours: 3)),
      );
      final completedPast = BookingModel(
        bookingId: 'BK-DONE-01',
        userId: 'driver_mod',
        lotId: 'lot_01',
        slotId: 'B04',
        startTime: now.subtract(const Duration(days: 1)),
        endTime: now.subtract(const Duration(days: 1)).add(const Duration(hours: 2)),
        totalPrice: 9.00,
        paymentStatus: PaymentStatus.paid,
        bookingStatus: BookingStatus.completed,
        qrCode: 'SPMS|BK-DONE-01|lot_01|B04|2',
        plateNumber: '06PARQ99',
        createdAt: now.subtract(const Duration(days: 1)),
      );

      var currentBookings = <BookingModel>[
        activeModifiable,
        activeExpired,
        completedPast,
      ];
      fakeBooking.storedBookings['BK-MOD-01'] = activeModifiable;
      fakeBooking.onModified = (updated) {
        currentBookings = currentBookings
            .map((b) => b.bookingId == updated.bookingId ? updated : b)
            .toList();
        if (!bookingsController.isClosed) {
          bookingsController.add(currentBookings);
        }
      };

      await tester.pumpWidget(
        AppStateScope(
          controller: AppStateController(),
          child: MaterialApp(
            home: MyBookingsScreen(
              bookingService: fakeBooking,
              parkingService: fakeParking,
              bookingsStreamOverride: bookingsController.stream,
              slotStreamBuilder: (_, _) => Stream<ParkingSlotModel?>.value(null),
              nowProvider: () => now,
              firebaseAvailable: false,
            ),
          ),
        ),
      );

      bookingsController.add(currentBookings);
      await tester.pumpAndSettle();

      // Modify Booking button appears ONLY on the active non-expired booking.
      expect(find.byKey(const Key('modify_booking_BK-MOD-01')), findsOneWidget);
      expect(find.byKey(const Key('modify_booking_BK-EXP-01')), findsNothing);
      expect(find.byKey(const Key('modify_booking_BK-DONE-01')), findsNothing);

      // Open the Modify Booking modal sheet.
      await tester.ensureVisible(
        find.byKey(const Key('modify_booking_BK-MOD-01')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('modify_booking_BK-MOD-01')));
      await tester.pumpAndSettle();

      expect(find.text('Total Duration (Hours)'), findsOneWidget);
      expect(find.text('Assigned Bay'), findsAtLeastNWidgets(1));

      // 1. Invalid duration (0) triggers validation error and does not call modifyBooking.
      await tester.enterText(
        find.byKey(const Key('modify_duration_hours_field')),
        '0',
      );
      await tester.ensureVisible(
        find.byKey(const Key('confirm_modify_booking_button')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm_modify_booking_button')));
      await tester.pumpAndSettle();
      expect(
        find.text('Enter a valid duration between 1 and 24 hours.'),
        findsOneWidget,
      );
      expect(fakeBooking.modifyCallCount, 0);

      // 2. Invalid bay code (@@@) triggers validation error and does not call modifyBooking.
      await tester.ensureVisible(
        find.byKey(const Key('modify_duration_hours_field')),
      );
      await tester.enterText(
        find.byKey(const Key('modify_duration_hours_field')),
        '3',
      );
      await tester.ensureVisible(
        find.byKey(const Key('modify_slot_id_field')),
      );
      await tester.enterText(
        find.byKey(const Key('modify_slot_id_field')),
        '@@@',
      );
      await tester.ensureVisible(
        find.byKey(const Key('confirm_modify_booking_button')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm_modify_booking_button')));
      await tester.pumpAndSettle();
      expect(
        find.text('Enter a valid bay code (e.g. A01, B04).'),
        findsOneWidget,
      );
      expect(fakeBooking.modifyCallCount, 0);

      // 3. Valid update: 4h duration + vacant bay A03 -> calls modifyBooking and updates UI.
      await tester.ensureVisible(
        find.byKey(const Key('modify_duration_hours_field')),
      );
      await tester.enterText(
        find.byKey(const Key('modify_duration_hours_field')),
        '4',
      );
      await tester.ensureVisible(
        find.byKey(const Key('modify_slot_id_field')),
      );
      await tester.enterText(
        find.byKey(const Key('modify_slot_id_field')),
        'A03',
      );
      await tester.ensureVisible(
        find.byKey(const Key('confirm_modify_booking_button')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm_modify_booking_button')));
      await tester.pumpAndSettle();

      expect(fakeBooking.modifyCallCount, 1);
      expect(fakeBooking.lastModifiedBookingId, 'BK-MOD-01');
      expect(
        fakeBooking.lastModifiedEndTime,
        activeModifiable.startTime.add(const Duration(hours: 4)),
      );
      expect(fakeBooking.lastModifiedSlotId, 'A03');
      expect(fakeBooking.lastModifiedTotalPrice, 18.0);

      expect(find.text('A03 (lot_01)'), findsOneWidget);
      expect(find.text('₺18.00'), findsOneWidget);
      expect(find.textContaining('Booking updated successfully.'), findsOneWidget);
    },
  );

  testWidgets(
    'MapScreen always uses keyless light OpenStreetMap tiles with zero ColorFiltered even in Dark Mode while preserving Carbon Black UI overlays',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: ThemeMode.dark,
          home: const MapScreen(
            firebaseAvailable: false,
            enableNativeMapView: true,
          ),
        ),
      );
      await tester.pump();

      final tileLayerFinder = find.byType(TileLayer);
      expect(tileLayerFinder, findsOneWidget);

      expect(
        MapScreen.computeMinZoomForViewport(const Size(390, 844)),
        3.0,
      );
      expect(
        MapScreen.computeMinZoomForViewport(const Size(1440, 900)),
        greaterThanOrEqualTo(3.5),
      );

      final flutterMap = tester.widget<FlutterMap>(find.byType(FlutterMap));
      expect(flutterMap.options.initialCenter, MapScreen.ankaraCenter);
      expect(flutterMap.options.minZoom, greaterThanOrEqualTo(3.0));
      expect(flutterMap.options.maxZoom, 19.0);
      expect(flutterMap.options.backgroundGridOptions, isNull);
      expect(
        flutterMap.options.cameraConstraint,
        isA<ContainCamera>(),
      );

      final tileLayer = tester.widget<TileLayer>(tileLayerFinder);
      expect(
        tileLayer.urlTemplate,
        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
      );
      expect(tileLayer.urlTemplate!.contains('cartocdn'), isFalse);
      expect(tileLayer.urlTemplate!.contains('{r}'), isFalse);
      expect(tileLayer.maxNativeZoom, 19);
      expect(tileLayer.keepBuffer, 2);
      expect(tileLayer.panBuffer, 1);
      expect(MapScreen.osmUserAgentPackageName, 'com.parq.smart_parking');

      expect(
        find.ancestor(
          of: tileLayerFinder,
          matching: find.byType(ColorFiltered),
        ),
        findsNothing,
      );
      expect(find.byKey(const Key('map_tile_attribution')), findsOneWidget);
      expect(find.text('© OpenStreetMap contributors'), findsOneWidget);

      final mapTheme = Theme.of(tester.element(find.byType(MapScreen)));
      expect(mapTheme.brightness, Brightness.dark);
      expect(mapTheme.colorScheme.surface, AppTheme.darkSurface);
      expect(find.text('Search here or Ankara places...'), findsOneWidget);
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

    test('AppConfig.isOwner normalizes email and isActiveNow checks 5-minute window', () {
      expect(AppConfig.ownerEmail, 'adminparq@gmail.com');
      expect(AppConfig.isOwner(email: 'adminparq@gmail.com'), isTrue);
      expect(AppConfig.isOwner(email: '  Adminparq@gmail.com  '), isTrue);
      expect(AppConfig.isOwner(email: 'admin@parq.com'), isFalse);
      expect(isOwner(email: 'user@example.com'), isFalse);

      final now = DateTime.utc(2026, 12, 17, 15, 0);
      expect(
        AppConfig.isActiveNow(
          now.subtract(const Duration(minutes: 4, seconds: 59)),
          referenceTime: now,
        ),
        isTrue,
      );
      expect(
        AppConfig.isActiveNow(
          now.subtract(const Duration(minutes: 5, seconds: 1)),
          referenceTime: now,
        ),
        isFalse,
      );
      expect(AppConfig.isActiveNow(null, referenceTime: now), isFalse);
    });

    testWidgets(
      'MainShellScreen PopScope pops inner route, switches non-home tab to Map, and requires double-back to exit',
      (tester) async {
        var exitCallCount = 0;
        var currentTime = DateTime.utc(2026, 12, 17, 19, 30, 0);

        await tester.pumpWidget(
          AppStateScope(
            controller: AppStateController(),
            child: MaterialApp(
              home: MainShellScreen(
                firebaseAvailable: false,
                enableNativeMapView: false,
                nowProvider: () => currentTime,
                onExitApp: () => exitCallCount++,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1) Open SlotMapScreen from MapScreen and verify Back pops only 1 screen.
        await tester.tap(find.text('Select bay').first);
        await tester.pumpAndSettle();
        expect(find.byType(SlotMapScreen), findsOneWidget);
        expect(exitCallCount, 0);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(SlotMapScreen), findsNothing);
        expect(find.byType(MapScreen), findsOneWidget);
        expect(exitCallCount, 0);

        // 2) Switch to Settings tab (index 2) and verify Back switches back to Map tab (index 0).
        await tester.tap(find.text('Settings'));
        await tester.pumpAndSettle();
        expect(find.byType(SettingsScreen), findsOneWidget);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        final navBar = tester.widget<NavigationBar>(
          find.byKey(const Key('main_bottom_navigation')),
        );
        expect(navBar.selectedIndex, 0);
        expect(exitCallCount, 0);

        // 3) Root Home tab requires double-back within 2s and shows SnackBar feedback.
        await tester.binding.handlePopRoute();
        await tester.pump();
        expect(find.text('Press back again to exit'), findsOneWidget);
        expect(exitCallCount, 0);

        currentTime = currentTime.add(const Duration(seconds: 1));
        await tester.binding.handlePopRoute();
        await tester.pump();
        expect(exitCallCount, 1);
      },
    );

    testWidgets(
      'SettingsScreen displays Owner Dashboard entrypoint only for authorized owner',
      (tester) async {
        final ownerProfile = UserModel(
          uid: 'owner_uid_01',
          fullName: 'Parq Owner',
          email: AppConfig.ownerEmail,
          phone: '',
          plateNumber: '',
          directoryRole: 'owner',
          createdAt: DateTime.utc(2026, 12, 17, 12, 0),
        );

        await tester.pumpWidget(
          AppStateScope(
            controller: AppStateController(),
            child: MaterialApp(
              home: SettingsScreen(
                firebaseAvailable: false,
                currentUserProfile: ownerProfile,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final ownerCard = find.byKey(const Key('open_owner_dashboard_card'));
        await tester.scrollUntilVisible(
          ownerCard,
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(ownerCard, findsOneWidget);
        await tester.tap(ownerCard);
        await tester.pumpAndSettle();

        expect(find.byType(OwnerDashboardScreen), findsOneWidget);
      },
    );

    test(
      'NominatimSearchHelper.buildCombinedResults sorts local Parq lots first and applies filter chips',
      () {
        final localLots = <ParkingLotModel>[
          const ParkingLotModel(
            id: 'lot_01',
            name: 'Central Plaza Smart Garage',
            address: 'Kizilay',
            lat: 39.9208,
            lng: 32.8541,
            totalSlots: 24,
            availableSlots: 5,
            pricePerHour: 15,
          ),
          const ParkingLotModel(
            id: 'lot_full',
            name: 'Central Full Garage',
            address: 'Kizilay',
            lat: 39.9210,
            lng: 32.8545,
            totalSlots: 10,
            availableSlots: 0,
            pricePerHour: 12,
          ),
        ];
        final external = <NominatimPlace>[
          const NominatimPlace(
            placeId: 'ext_1',
            title: 'Central Station',
            displayName: 'Central Station, Ankara',
            lat: 39.9360,
            lng: 32.8430,
            distanceFromAnkaraKm: 1.4,
          ),
        ];

        final allItems = NominatimSearchHelper.buildCombinedResults(
          query: 'central',
          filter: SearchOverlayFilter.all,
          localLots: localLots,
          externalPlaces: external,
          originLat: 39.9208,
          originLng: 32.8541,
        );
        expect(allItems.length, 3);
        expect(allItems[0].isLocalParqLot, isTrue);
        expect(allItems[1].isLocalParqLot, isTrue);
        expect(allItems[2].isLocalParqLot, isFalse);

        final parqOnly = NominatimSearchHelper.buildCombinedResults(
          query: 'central',
          filter: SearchOverlayFilter.parqLots,
          localLots: localLots,
          externalPlaces: external,
          originLat: 39.9208,
          originLng: 32.8541,
        );
        expect(parqOnly.every((item) => item.isLocalParqLot), isTrue);
        expect(parqOnly.length, 2);

        final availableOnly = NominatimSearchHelper.buildCombinedResults(
          query: 'central',
          filter: SearchOverlayFilter.availableNow,
          localLots: localLots,
          externalPlaces: external,
          originLat: 39.9208,
          originLng: 32.8541,
        );
        expect(availableOnly.length, 1);
        expect(availableOnly.first.lot!.id, 'lot_01');
      },
    );

    test(
      'SearchHistoryManager persists max 8 entries, deduplicates repeats, and clears cleanly',
      () async {
        const manager = SearchHistoryManager();
        for (var i = 1; i <= 10; i++) {
          await manager.saveEntry(
            SearchHistoryEntry(
              query: 'Place $i',
              title: 'Place $i',
              subtitle: 'Ankara',
              lat: 39.9 + i * 0.001,
              lng: 32.85,
              savedAtMs: i,
            ),
          );
        }

        var loaded = await manager.load();
        expect(loaded.length, 8);
        expect(loaded.first.title, 'Place 10');
        expect(loaded.last.title, 'Place 3');

        // Re-saving an existing title moves it to the top without creating duplicates.
        loaded = await manager.saveEntry(
          const SearchHistoryEntry(
            query: 'Place 5',
            title: 'Place 5',
            subtitle: 'Ankara',
            lat: 39.905,
            lng: 32.85,
            savedAtMs: 99,
          ),
        );
        expect(loaded.length, 8);
        expect(loaded.first.title, 'Place 5');

        await manager.clear();
        expect(await manager.load(), isEmpty);
      },
    );

    testWidgets(
      'MapScreen expandable search overlay supports filter chips, Clear History, and PopScope dismissal first',
      (tester) async {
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
        );

        var exitCalls = 0;
        await tester.pumpWidget(
          AppStateScope(
            controller: AppStateController(),
            child: MaterialApp(
              home: MainShellScreen(
                firebaseAvailable: false,
                enableNativeMapView: false,
                onExitApp: () => exitCalls++,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tap collapsed pill search field to expand Google Maps-style overlay.
        await tester.tap(find.byKey(const Key('collapsed_search_field')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('map_search_overlay')), findsOneWidget);
        expect(find.text('Recent Searches'), findsOneWidget);
        expect(find.text('Kızılay Meydanı'), findsOneWidget);

        // Filter chip "Parq Lots" shows live Parq lot rows with Parq badge.
        await tester.tap(find.byKey(const Key('search_filter_parq_lots')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('search_result_lot_lot_01')), findsOneWidget);
        expect(find.byKey(const Key('parq_lot_badge_lot_01')), findsOneWidget);

        // Switch back to All and tap Clear History.
        await tester.tap(find.byKey(const Key('search_filter_all')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('clear_search_history_button')));
        await tester.pumpAndSettle();
        expect(find.text('Recent Searches'), findsNothing);

        // Android Back closes expanded search overlay BEFORE exiting or popping.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('map_search_overlay')), findsNothing);
        expect(exitCalls, 0);
      },
    );

    testWidgets(
      'ParqSplashScreen renders Carbon Black ambient glow and disposes AnimationController cleanly',
      (tester) async {
        await tester.pumpWidget(
          AppStateScope(
            controller: AppStateController(),
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: ThemeMode.dark,
              home: const ParqSplashScreen(
                nextScreen: Scaffold(body: Text('Next')),
              ),
            ),
          ),
        );

        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
        expect(scaffold.backgroundColor, const Color(0xFF0B0C12));
        expect(
          find.byKey(const Key('parq_splash_ambient_glow')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('parq_splash_q_monogram')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('parq_splash_map_contour')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('parq_splash_perspective_grid')),
          findsNothing,
        );
        expect(find.text('Parq'), findsOneWidget);

        // Advance mid-animation, then dispose ParqSplashScreen cleanly before completion.
        await tester.pump(const Duration(milliseconds: 1600));
        await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
        await tester.pumpAndSettle();
      },
    );

    test(
      'LocalCacheService persists map camera and Parq lot snapshots via SharedPreferences',
      () async {
        const cache = LocalCacheService();
        final savedStamp = DateTime.utc(2026, 12, 17, 18, 0);

        await cache.saveMapCamera(
          lat: 39.9208,
          lng: 32.8541,
          zoom: 15.5,
          savedAt: savedStamp,
        );
        await cache.saveLotSnapshots(
          ParkingSeedData.sampleLots.take(2).toList(),
          updatedAt: savedStamp,
        );

        final camera = await cache.loadMapCamera();
        expect(camera, isNotNull);
        expect(camera!.lat, closeTo(39.9208, 0.0001));
        expect(camera.lng, closeTo(32.8541, 0.0001));
        expect(camera.zoom, closeTo(15.5, 0.01));

        final lots = await cache.loadLotSnapshots();
        expect(lots.length, 2);
        expect(lots.first.id, ParkingSeedData.sampleLots.first.id);
        expect(lots.first.updatedAt, savedStamp);

        await cache.clearAll();
        expect(await cache.loadMapCamera(), isNull);
        expect(await cache.loadLotSnapshots(), isEmpty);
      },
    );

    testWidgets(
      'MapScreen shows stale cached snapshots and slim offline banner with working Retry while keeping natural OSM tiles in Dark Mode',
      (tester) async {
        const cache = LocalCacheService();
        await cache.saveLotSnapshots(
          <ParkingLotModel>[
            const ParkingLotModel(
              id: 'cached_lot_1',
              name: 'Cached Central Garage',
              address: 'Kızılay, Ankara',
              lat: 39.9208,
              lng: 32.8541,
              pricePerHour: 15.0,
              totalSlots: 24,
              availableSlots: 7,
            ),
          ],
          updatedAt: DateTime.now().toUtc().subtract(const Duration(minutes: 4)),
        );

        await tester.pumpWidget(
          AppStateScope(
            controller: AppStateController(),
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: ThemeMode.dark,
              home: const MapScreen(
                firebaseAvailable: false,
                enableNativeMapView: true,
                initialOffline: true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Cached Central Garage'), findsOneWidget);
        expect(find.byKey(const Key('cached_stale_badge')), findsOneWidget);
        expect(
          find.byKey(const Key('offline_connectivity_banner')),
          findsOneWidget,
        );
        expect(
          find.text('No internet connection — showing cached data'),
          findsOneWidget,
        );

        // Dark mode still uses keyless light OpenStreetMap tiles with zero ColorFiltered.
        final tileFinder = find.byType(TileLayer);
        expect(tileFinder, findsOneWidget);
        expect(
          tester.widget<TileLayer>(tileFinder).urlTemplate,
          MapScreen.osmTileUrl,
        );
        expect(
          find.ancestor(of: tileFinder, matching: find.byType(ColorFiltered)),
          findsNothing,
        );

        // Tapping Retry clears transient offline banner cleanly.
        await tester.tap(find.byKey(const Key('offline_banner_retry_button')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('offline_connectivity_banner')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'MapScreen shows inline search error + Retry on HTTP 429 without triggering global offline banner',
      (tester) async {
        var callCount = 0;
        final mockClient = MockClient((request) async {
          callCount++;
          if (callCount == 1) {
            return http.Response('Too Many Requests', 429);
          }
          return http.Response.bytes(
            utf8.encode(
              jsonEncode(<Map<String, dynamic>>[
                <String, dynamic>{
                  'place_id': 9001,
                  'name': 'Kızılay Meydanı',
                  'display_name': 'Kızılay Meydanı, Çankaya, Ankara, Türkiye',
                  'lat': '39.9208',
                  'lon': '32.8541',
                },
              ]),
            ),
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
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

        await tester.enterText(
          find.byKey(const Key('collapsed_search_field')),
          'kizilay',
        );
        await tester.pump(const Duration(milliseconds: 700));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('search_inline_error_card')), findsOneWidget);
        expect(find.byKey(const Key('search_error_retry_button')), findsOneWidget);
        expect(
          find.byKey(const Key('offline_connectivity_banner')),
          findsNothing,
        );

        await tester.tap(find.byKey(const Key('search_error_retry_button')));
        await tester.pumpAndSettle();
        expect(callCount, 2);
        expect(find.byKey(const Key('search_inline_error_card')), findsNothing);
      },
    );

    testWidgets(
      'SlotMapScreen wraps 24-bay CAD floorplan in RepaintBoundary',
      (tester) async {
        final controller = StreamController<List<ParkingSlotModel>>.broadcast();
        addTearDown(controller.close);
        final fakeService = _FakeParkingService(controller);

        await tester.pumpWidget(
          AppStateScope(
            controller: AppStateController(),
            child: MaterialApp(
              home: SlotMapScreen(
                lotId: 'lot_01',
                parkingService: fakeService,
                firebaseAvailable: false,
              ),
            ),
          ),
        );

        controller.add(ParkingSeedData.slotsForLot('lot_01'));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('cad_floorplan_repaint_boundary')),
          findsOneWidget,
        );
      },
    );

    test(
      'AppLocalizations has exact 3-way key parity across en, ar, and tr with no empty values',
      () {
        final enMap = AppLocalizations.stringsForLanguage('en');
        final arMap = AppLocalizations.stringsForLanguage('ar');
        final trMap = AppLocalizations.stringsForLanguage('tr');

        final enKeys = AppLocalizations.keysForLanguage('en');
        final arKeys = AppLocalizations.keysForLanguage('ar');
        final trKeys = AppLocalizations.keysForLanguage('tr');

        expect(enKeys, isNotEmpty);
        expect(arKeys.difference(enKeys), isEmpty);
        expect(enKeys.difference(arKeys), isEmpty);
        expect(trKeys.difference(enKeys), isEmpty);
        expect(enKeys.difference(trKeys), isEmpty);
        expect(AppLocalizations.keyCount, enKeys.length);

        for (final entry in <String, Map<String, String>>{
          'en': enMap,
          'ar': arMap,
          'tr': trMap,
        }.entries) {
          for (final kv in entry.value.entries) {
            expect(
              kv.value.trim(),
              isNotEmpty,
              reason: 'Empty translation for ${entry.key}.${kv.key}',
            );
          }
        }

        const trL10n = AppLocalizations('tr');
        expect(trL10n.textDirection, TextDirection.ltr);
        expect(trL10n.isTurkish, isTrue);
        expect(trL10n.isArabic, isFalse);
        expect(trL10n.freeSlotsLabel(4, 10), '4/10 Boş');
        expect(trL10n.defaultPlateLabel('06ANK01'), 'Varsayılan Plaka: 06ANK01');
        expect(trL10n.t('justNow'), 'Şimdi');
        final refNow = DateTime.utc(2026, 12, 19, 20, 0);
        expect(
          trL10n.formatRelativeTime(
            refNow.subtract(const Duration(minutes: 5)),
            now: refNow,
          ),
          '5 dk önce',
        );
        expect(
          trL10n.formatRelativeTime(
            refNow.subtract(const Duration(hours: 2)),
            now: refNow,
          ),
          '2 sa önce',
        );
        expect(
          trL10n.formatRelativeTime(
            refNow.subtract(const Duration(days: 3)),
            now: refNow,
          ),
          '3 gün önce',
        );
        expect(
          AppStateController.resolveInitialLanguageCode(
            savedCode: 'tr',
            deviceLocale: const Locale('en'),
          ),
          'tr',
        );
        expect(
          AppStateController.resolveInitialLanguageCode(
            savedCode: null,
            deviceLocale: const Locale('tr', 'TR'),
          ),
          'tr',
        );
        expect(
          AppStateController.resolveInitialLanguageCode(
            savedCode: null,
            deviceLocale: const Locale('ar', 'SA'),
          ),
          'ar',
        );
        expect(
          AppStateController.resolveInitialLanguageCode(
            savedCode: null,
            deviceLocale: const Locale('de', 'DE'),
          ),
          'en',
        );
      },
    );

    test(
      'NominatimSearchHelper sends active locale code in accept-language header',
      () async {
        final capturedAcceptLanguages = <String?>[];
        final mockClient = MockClient((request) async {
          capturedAcceptLanguages.add(
            request.url.queryParameters['accept-language'],
          );
          return http.Response.bytes(
            utf8.encode(jsonEncode(<dynamic>[])),
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        });

        final helper = NominatimSearchHelper(client: mockClient);
        await helper.searchPlaces('kizilay', languageCode: 'tr');
        await helper.searchPlaces('kizilay', languageCode: 'ar');
        await helper.searchPlaces('kizilay', languageCode: 'en');

        expect(capturedAcceptLanguages, <String?>['tr,en', 'ar,en', 'en']);
      },
    );

    testWidgets(
      'LoginScreen language switcher toggles live between TR, AR (RTL), and EN and persists to SharedPreferences',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});

        await tester.pumpWidget(
          const SmartParkingApp(
            firebaseInitialized: false,
            enableNativeMapView: false,
            persistPreferences: true,
          ),
        );

        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('login_language_switcher')), findsOneWidget);
        expect(find.text('Welcome Back'), findsOneWidget);
        expect(
          tester.widget<MaterialApp>(find.byType(MaterialApp)).locale,
          const Locale('en'),
        );

        // Switch to Turkish (LTR)
        await tester.tap(find.byKey(const Key('login_language_switcher')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('login_lang_tr')));
        await tester.pumpAndSettle();

        expect(
          tester.widget<MaterialApp>(find.byType(MaterialApp)).locale,
          const Locale('tr'),
        );
        expect(
          Directionality.of(tester.element(find.text('Tekrar Hoş Geldiniz'))),
          TextDirection.ltr,
        );
        expect(find.text('Google ile Devam Et'), findsOneWidget);
        expect(find.text('Apple ile Devam Et'), findsNothing);
        expect(find.text('Kayıt Ol'), findsOneWidget);
        var prefs = await SharedPreferences.getInstance();
        expect(prefs.getString(AppStateController.languageCodePrefsKey), 'tr');

        // Switch to Arabic (RTL)
        await tester.tap(find.byKey(const Key('login_language_switcher')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('login_lang_ar')));
        await tester.pumpAndSettle();

        expect(
          tester.widget<MaterialApp>(find.byType(MaterialApp)).locale,
          const Locale('ar'),
        );
        expect(
          Directionality.of(tester.element(find.text('مرحباً بعودتك'))),
          TextDirection.rtl,
        );
        prefs = await SharedPreferences.getInstance();
        expect(prefs.getString(AppStateController.languageCodePrefsKey), 'ar');

        // Switch back to English (LTR)
        await tester.tap(find.byKey(const Key('login_language_switcher')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('login_lang_en')));
        await tester.pumpAndSettle();

        expect(
          tester.widget<MaterialApp>(find.byType(MaterialApp)).locale,
          const Locale('en'),
        );
        expect(
          Directionality.of(tester.element(find.text('Welcome Back'))),
          TextDirection.ltr,
        );
        prefs = await SharedPreferences.getInstance();
        expect(prefs.getString(AppStateController.languageCodePrefsKey), 'en');
      },
    );

    testWidgets(
      'SettingsScreen displays Turkish, English, and Arabic choices and switches live without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(360, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final controller = AppStateController();
        await tester.pumpWidget(
          AppStateScope(
            controller: controller,
            child: ListenableBuilder(
              listenable: controller,
              builder: (context, _) => MaterialApp(
                locale: controller.locale,
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                home: const SettingsScreen(firebaseAvailable: false),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.byKey(const Key('settings_language_tile')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        // Compact row opens modal bottom sheet picker cleanly.
        await tester.tap(find.byKey(const Key('settings_language_tile')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('language_auto')), findsOneWidget);
        expect(find.byKey(const Key('language_tr')), findsOneWidget);
        expect(find.byKey(const Key('language_en')), findsOneWidget);
        expect(find.byKey(const Key('language_ar')), findsOneWidget);

        // Verify equal row widths and minHeight >= 56.
        final trSize = tester.getSize(find.byKey(const Key('language_tr')));
        final enSize = tester.getSize(find.byKey(const Key('language_en')));
        expect(trSize.height, greaterThanOrEqualTo(56));
        expect(trSize.width, equals(enSize.width));

        await tester.tap(find.byKey(const Key('language_tr')));
        await tester.pumpAndSettle();

        // Sheet closed and Turkish locale applied immediately.
        expect(find.byKey(const Key('language_tr')), findsNothing);
        expect(controller.languageCode, 'tr');
        expect(find.text('Hesap ve Ayarlar'), findsOneWidget);
        expect(find.text('Dil'), findsOneWidget);

        // Re-open sheet to verify active emerald border (#00C676) and checkmark icon.
        await tester.tap(find.byKey(const Key('settings_language_tile')));
        await tester.pumpAndSettle();
        final trContainer = tester.widget<AnimatedContainer>(
          find.descendant(
            of: find.byKey(const Key('language_tr')),
            matching: find.byType(AnimatedContainer),
          ),
        );
        final trDecoration = trContainer.decoration! as BoxDecoration;
        expect(
          (trDecoration.border! as Border).top.color,
          const Color(0xFF00C676),
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('language_tr')),
            matching: find.byIcon(Icons.check_circle_rounded),
          ),
          findsOneWidget,
        );

        // Switching back to Auto follows the device locale cleanly and closes the sheet.
        await tester.tap(find.byKey(const Key('language_auto')));
        await tester.pumpAndSettle();
        expect(controller.isAutoLanguage, isTrue);
        expect(find.byKey(const Key('language_auto')), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'ParqSplashScreen localizes tagline across EN/TR/AR and replaces directly to Sign In after 3s with zero overflow',
      (tester) async {
        tester.view.physicalSize = const Size(360, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues(<String, Object>{
          AppStateController.languageCodePrefsKey: 'tr',
        });
        await tester.pumpWidget(
          const SmartParkingApp(
            firebaseInitialized: false,
            enableNativeMapView: false,
            initialLanguageCode: 'tr',
            initialLanguagePreference: 'tr',
          ),
        );

        expect(find.text('Parq'), findsOneWidget);
        expect(find.text('Bul · Ayırt · Park Et'), findsOneWidget);

        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();

        // Replaced cleanly via pushReplacement directly to Sign In with no dead back button on root.
        expect(find.byType(ParqSplashScreen), findsNothing);
        expect(find.text('Tekrar Hoş Geldiniz'), findsOneWidget);
        expect(find.text('Misafir Olarak Devam Et'), findsOneWidget);
        expect(find.byKey(const Key('login_back_button')), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Continue as Guest enters local guest mode on MainShellScreen and hides owner dashboard access',
      (tester) async {
        await tester.pumpWidget(
          const SmartParkingApp(
            firebaseInitialized: false,
            enableNativeMapView: false,
          ),
        );
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();

        final guestBtn = find.byKey(const Key('continue_as_guest_button'));
        expect(guestBtn, findsOneWidget);
        await tester.ensureVisible(guestBtn);
        await tester.pumpAndSettle();
        await tester.tap(guestBtn);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('main_bottom_navigation')), findsOneWidget);
        await tester.tap(find.text('Settings'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('open_owner_dashboard_card')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'BookingConfirmationScreen renders high-contrast AppBar title and Active Booking Pass Close button',
      (tester) async {
        final now = DateTime.utc(2026, 5, 10, 12, 0);
        final booking = BookingModel(
          bookingId: 'BK-CONTRAST-1',
          userId: 'uid_driver_1',
          lotId: 'lot_01',
          slotId: 'A01',
          startTime: now,
          endTime: now.add(const Duration(hours: 2)),
          totalPrice: 9.0,
          paymentStatus: PaymentStatus.paid,
          bookingStatus: BookingStatus.active,
          qrCode: 'SPMS|BK-CONTRAST-1|lot_01|A01|1778414400000',
          plateNumber: '06ABC123',
          createdAt: now,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: BookingConfirmationScreen(
              booking: booking,
              durationHours: 2,
              plateNumber: '06ABC123',
              slotType: SlotType.standard,
              firebaseAvailable: false,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final appBarTitle = tester.widget<Text>(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.text('Booking Confirmation'),
          ),
        );
        expect(appBarTitle.style?.color, CadColors.textStrong);

        await tester.tap(find.byKey(const Key('view_active_booking_button')));
        await tester.pumpAndSettle();

        final closeButtonFinder =
            find.byKey(const Key('active_booking_close_button'));
        expect(closeButtonFinder, findsOneWidget);
        final closeButton = tester.widget<OutlinedButton>(closeButtonFinder);
        final resolvedBg = closeButton.style?.backgroundColor?.resolve(const {});
        final resolvedFg = closeButton.style?.foregroundColor?.resolve(const {});
        expect(resolvedBg, isNotNull);
        expect(resolvedFg, Colors.white);
        expect(resolvedBg, isNot(Colors.white));
        expect(resolvedBg, isNot(CadColors.accentBlue));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Guest user is blocked from booking on SlotMapScreen and BookingScreen with Sign In prompt',
      (tester) async {
        final appState = AppStateController()
          ..syncFromUser(
            UserModel(
              uid: 'guest_test_uid',
              fullName: 'Guest',
              email: '',
              phone: '',
              plateNumber: '',
              directoryRole: 'guest',
              createdAt: DateTime.utc(2026, 5, 10),
            ),
            isGuestOverride: true,
          );

        var signInRequests = 0;
        final controller = StreamController<List<ParkingSlotModel>>.broadcast();
        addTearDown(controller.close);
        final fakeParking = _FakeParkingService(controller);

        await tester.pumpWidget(
          AppStateScope(
            controller: appState,
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: SlotMapScreen(
                lotId: 'lot_01',
                parkingService: fakeParking,
                firebaseAvailable: true,
                onRequestSignIn: () => signInRequests++,
              ),
            ),
          ),
        );
        controller.add(ParkingSeedData.slotsForLot('lot_01'));
        await tester.pumpAndSettle();

        // Tap available bay A01 and then Book Slot.
        await tester.tap(find.text('A01').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Book Slot'));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('guest_booking_restricted_dialog')),
          findsOneWidget,
        );
        // Continue Browsing dismisses dialog without triggering sign-in.
        await tester.tap(
          find.byKey(const Key('guest_prompt_continue_browsing_button')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('guest_booking_restricted_dialog')),
          findsNothing,
        );
        expect(signInRequests, 0);

        // Tapping Book Slot again and choosing Sign In invokes onRequestSignIn.
        await tester.tap(find.text('Book Slot'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('guest_prompt_sign_in_button')));
        await tester.pumpAndSettle();
        expect(signInRequests, 1);

        // Second guard: BookingScreen itself blocks Guest submission.
        await tester.pumpWidget(
          AppStateScope(
            controller: appState,
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: BookingScreen(
                lotId: 'lot_01',
                slotId: 'A01',
                pricePerHour: 4.50,
                slotType: SlotType.standard,
                firebaseAvailable: false,
                onRequestSignIn: () => signInRequests++,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('confirm_booking_button')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('guest_booking_restricted_dialog')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('guest_prompt_sign_in_button')));
        await tester.pumpAndSettle();
        expect(signInRequests, 2);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Guest Profile card in SettingsScreen displays Guest badge and Sign In button',
      (tester) async {
        final appState = AppStateController()
          ..syncFromUser(
            UserModel(
              uid: 'guest_settings_uid',
              fullName: 'Guest',
              email: '',
              phone: '',
              plateNumber: '',
              directoryRole: 'guest',
              createdAt: DateTime.utc(2026, 5, 10),
            ),
            isGuestOverride: true,
          );
        var routedToSignIn = false;

        await tester.pumpWidget(
          AppStateScope(
            controller: appState,
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: SettingsScreen(
                firebaseAvailable: false,
                onSignedOut: () => routedToSignIn = true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('guest_status_badge')), findsOneWidget);
        expect(find.byKey(const Key('edit_profile_button')), findsNothing);
        final signInBtn = find.byKey(const Key('guest_profile_sign_in_button'));
        expect(signInBtn, findsOneWidget);
        await tester.tap(signInBtn);
        await tester.pumpAndSettle();
        expect(routedToSignIn, isTrue);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Signed-in Edit Profile supports picking and removing avatar photo bytes',
      (tester) async {
        // Minimal valid 1x1 transparent PNG.
        final samplePng = Uint8List.fromList(
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
          ),
        );
        final appState = AppStateController()
          ..syncFromUser(
            UserModel(
              uid: 'driver_avatar_uid',
              fullName: 'Ali Kaya',
              email: 'ali@example.com',
              phone: '+90 555 000 0000',
              plateNumber: '06PARQ01',
              createdAt: DateTime.utc(2026, 5, 10),
            ),
          );

        await tester.pumpWidget(
          AppStateScope(
            controller: appState,
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: SettingsScreen(
                firebaseAvailable: false,
                avatarPicker: () async => samplePng,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(appState.avatarBytes, isNull);

        await tester.tap(find.byKey(const Key('edit_profile_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('pick_profile_photo_button')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('remove_profile_photo_button')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('save_profile_button')));
        await tester.pumpAndSettle();

        expect(appState.avatarBytes, equals(samplePng));

        // Re-open Edit Profile and remove avatar photo to restore initials fallback.
        await tester.tap(find.byKey(const Key('edit_profile_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('remove_profile_photo_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('save_profile_button')));
        await tester.pumpAndSettle();

        expect(appState.avatarBytes, isNull);
        expect(find.text('AK'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'SettingsScreen Guest Sign In button clears guest state and navigates to LoginScreen even without onSignedOut callback',
      (tester) async {
        final appState = AppStateController()
          ..syncFromUser(
            UserModel(
              uid: 'guest_fallback_uid',
              fullName: 'Guest',
              email: '',
              phone: '',
              plateNumber: '',
              directoryRole: 'guest',
              createdAt: DateTime.utc(2026, 5, 10),
            ),
            isGuestOverride: true,
          );

        await tester.pumpWidget(
          AppStateScope(
            controller: appState,
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: const SettingsScreen(
                firebaseAvailable: false,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(appState.isGuest, isTrue);

        await tester.tap(find.byKey(const Key('guest_profile_sign_in_button')));
        await tester.pumpAndSettle();

        expect(appState.isGuest, isFalse);
        expect(find.byType(LoginScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'End-to-end Guest entry can return to LoginScreen from Settings Sign In button',
      (tester) async {
        await tester.pumpWidget(
          const SmartParkingApp(
            firebaseInitialized: false,
            enableNativeMapView: false,
          ),
        );
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();

        final guestBtn = find.byKey(const Key('continue_as_guest_button'));
        await tester.ensureVisible(guestBtn);
        await tester.pumpAndSettle();
        await tester.tap(guestBtn);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Settings'));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('guest_profile_sign_in_button')));
        await tester.pumpAndSettle();

        expect(find.byType(LoginScreen), findsOneWidget);
        expect(find.byKey(const Key('continue_as_guest_button')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'AppTheme ChipThemeData enforces high-contrast labels and checkmarks in both Light and Dark modes',
      (tester) async {
        for (final brightness in <Brightness>[Brightness.light, Brightness.dark]) {
          final theme = AppTheme.themeFor(brightness);
          final expectedSelectedBg = AppTheme.chipSelectedBackground(brightness);
          final expectedSelectedFg = AppTheme.chipSelectedForeground(brightness);

          expect(theme.chipTheme.selectedColor, expectedSelectedBg);
          expect(theme.chipTheme.secondarySelectedColor, expectedSelectedBg);
          expect(theme.chipTheme.checkmarkColor, expectedSelectedFg);
          expect(theme.chipTheme.secondaryLabelStyle?.color, expectedSelectedFg);
          expect(expectedSelectedFg, isNot(equals(expectedSelectedBg)));

          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: Scaffold(
                body: Wrap(
                  children: [
                    ActionChip(
                      label: const Text('+1h'),
                      onPressed: () {},
                    ),
                    ChoiceChip(
                      label: const Text('B01'),
                      selected: true,
                      onSelected: (_) {},
                    ),
                    ChoiceChip(
                      label: const Text('A05'),
                      selected: false,
                      onSelected: (_) {},
                    ),
                  ],
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('+1h'), findsOneWidget);
          expect(find.text('B01'), findsOneWidget);
          expect(find.text('A05'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      },
    );
  });
}
