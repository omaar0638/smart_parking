# Parq (`smart_parking`)

**Parq** is a real-time, bay-level smart parking management system built with Flutter (Dart) and Firebase, paired with a standalone browser-based SCADA/CAD IoT sensor simulator (`iot_simulator/index.html`). It connects drivers, ultrasonic bay telemetry, transactional slot reservations, digital QR gate passes, and facility operations through a shared Firebase Realtime Database and Cloud Firestore backend.

---

## Key Capabilities

- **Interactive 24-Bay Architectural CAD Floorplan (`SlotMapScreen`, `CadFloorplanCanvas`)**: Pinch-to-zoom blueprint grid wrapped in `RepaintBoundary` rendering 24 bays (`A01`–`A12`, `B01`–`B12`) across 6 physical zones (North Perimeter, East Perimeter, West ADA Zone, Central EV 22kW Dual Island, and South Perimeter) with live status updates (`VACANT`, `OCCUPIED`, `RESERVED`, `MAINTENANCE`) and bay-type filters (`All`, `Standard`, `EV 22kW`, `ADA`).
- **Animated Kinetic Splash & Expandable Map Discovery (`SplashScreen`, `MapScreen`, `NominatimSearchHelper`, `LocalCacheService`)**: Automatic 2.75s GPU-friendly kinetic emerald `CustomPainter` (`RepaintBoundary` + `assets/icon/parq_icon.png`), keyless OpenStreetMap raster tiles (`flutter_map`) rendered in natural original colors across Light and Dark Mode (no `ColorFiltered` inversion), expandable Google Maps-style search (`650ms` debounce, local Parq lots ranked first, 8-entry persisted history via `shared_preferences`, filter chips), Overpass dynamic parking discovery, 6s GPS timeout, explicit-only OSRM routing, persisted viewport/lot snapshots with explicit stale badges, and a slim offline connectivity banner with per-service inline retries.
- **Transactional Reservations & Digital Gate Passes (`BookingService`, `BookingScreen`, `MyBookingsScreen`)**: Double-booking prevention using Cloud Firestore Transactions and `slot_locks` documents, synchronized with Firebase Realtime Database (`live_slots/{lotId}/{slotId}`), 15-minute arrival grace period tracking, deterministic 21×21 QR code generation (`SPMS|<bookingId>|<lotId>|<slotId>|<startMs>`), live 1-second `HH:MM:SS` countdowns, active pass **Modify Booking**, early bay release, and localized bookings retry UI.
- **Google/Guest Auth, Unified `PopScope` & Owner/Manager Consoles (`AuthService`, `OwnerDashboardScreen`, `ManagerDashboardScreen`)**: Welcome screen with Google Sign-In (`google_sign_in`), Anonymous Guest access (`signInAnonymously`), secondary Email/Password login, `users/{uid}` directory & 5-minute active presence tracking, centralized owner authorization (`AppConfig.ownerEmail` = `'adminparq@gmail.com'`), unified `OwnerDashboardScreen` (Users Directory KPIs, filters, search, error+retry) linked to all 4 modules of `ManagerDashboardScreen`, and conflict-free Android `PopScope` back navigation.
- **Bilingual & Theme-Aware UX (`AppLocalizations`, `AppStateController`, `AppTheme`)**: Full English (`en`, LTR) and Arabic (`ar`, RTL) localization, Light / Dark / System `ThemeMode` switching, `FontFeature.tabularFigures()` on metrics/timestamps/counts, and saved vehicle/payment preference management.

---

## Architecture Overview

This repository has **no standalone REST backend server** (no Express, FastAPI, Spring Boot, or custom API gateway). All authentication, persistence, transactional locking, and real-time sensor telemetry run directly through **Firebase** SDKs, while map tiles, geocoding, POI lookup, and driving routes call public **OpenStreetMap / OSRM** HTTP endpoints directly from the Flutter client.

```text
+-----------------------------------------------------------------------------+
|                        FLUTTER CLIENT (lib/)                                |
|                                                                             |
|  AuthRoutingGate (lib/main.dart) — centralized AppConfig.isOwner check         |
|   ├── Non-Owner / Guest ──> MainShellScreen (PopScope priority back stack)   |
|   │     ├── MapScreen (flutter_map, expandable search, LocalCacheService,   |
|   │     │     offline banner + retries, Overpass, explicit OSRM directions) |
|   │     ├── SlotMapScreen (RepaintBoundary 24-bay CAD) ──> BookingScreen   |
|   │     │     └── BookingConfirmationScreen / BookingBottomSheet            |
|   │     │         └── PaymentScreen (simulated checkout)                    |
|   │     ├── MyBookingsScreen (QR pass, 1s countdown, Modify Booking, retry) |
|   │     └── SettingsScreen (owner-only OwnerDashboard card when isOwner)    |
|   └── Owner (adminparq@gmail.com) ──> OwnerDashboardScreen                  |
|         ├── Users Directory (Total / Active Now 5m / Guests, search, retry) |
|         └── ManagerDashboardScreen (4 modules intact)                       |
|               ├── Overview (multi-lot KPIs & facility breakdown)            |
|               ├── Live Bookings (active stream & Force Release)             |
|               ├── QR Gate (SPMS|... validator & Simulate Gate Entry)        |
|               └── Bay Control (Maintenance & Force-Clear sensors)           |
+---------+--------------------------+----------------------------+-----------+
          |                          |                            |
          | Firebase Auth,           | Firebase RTDB              | HTTPS (http ^1.2.2)
          | Firestore & FCM          | (WebSockets / SDK)         |
          v                          v                            v
+-------------------------+  +--------------------------+  +-------------------------+
|    CLOUD FIRESTORE      |  | FIREBASE REALTIME DB     |  | OPEN-SOURCE GEO APIS    |
|                         |  |                          |  |                         |
| - users/{uid}           |  | live_slots/              |  | - tile.openstreetmap.org|
| - parking_lots/{lotId}  |  |  ├── lot_01/{A01..B12}   |  |   (Keyless OSM tiles in |
| - bookings/{bookingId}  |  |  ├── lot_02/{A01..B12}   |  |    original colors)     |
| - slot_locks/{lot}_{bay}|  |  ├── lot_03/{A01..B12}   |  | - nominatim.openstreetmap
|                         |  |  └── osm_*/...           |  |   (Place search EN/AR)  |
| (Transactions prevent   |  +------------+-------------+  | - overpass-api.de       |
|  double-booking)        |               ^                |   (Nearby parking POIs) |
+-------------------------+               |                | - router.project-osrm.org
                                          | Bidirectional  |   (Driving polylines)   |
                                          | RTDB Sync      +-------------------------+
                                          v
                           +----------------------------------+
                           |   IOT SENSOR SIMULATOR           |
                           |   (iot_simulator/index.html)     |
                           |                                  |
                           | - Firebase JS SDK 10.14.1        |
                           | - Facility selector & auto-cycle |
                           | - 24-bay CAD view & bay inspector|
                           +----------------------------------+
```

> **Map Tile Clarification:** `MapScreen` renders keyless OpenStreetMap raster tiles (`https://tile.openstreetmap.org/{z}/{x}/{y}.png`) with `userAgentPackageName: 'com.parq.smart_parking'` in their original natural colors in both Light and Dark Mode (no `ColorFiltered` tile inversion), while surrounding UI surfaces (search bar, filter chips, bottom sheets, navigation bar, and buttons) follow `AppTheme` Dark Mode—and it does **not** use CartoDB tile URLs.

---

## Tech Stack

Verified directly against `pubspec.yaml` and `iot_simulator/index.html`:

| Layer | Technology / Package | Version / Constraint | Purpose in Repository |
| --- | --- | --- | --- |
| **Framework & Language** | Flutter / Dart SDK | `^3.11.5` | Cross-platform Material 3 mobile & web client |
| **Typography & Icons** | `google_fonts`, `cupertino_icons` | `^6.2.1`, `^1.0.8` | `IBM Plex Sans Arabic` typography & platform icons |
| **Firebase Core** | `firebase_core` | `^5.1.0` | Multi-platform Firebase initialization (`DefaultFirebaseOptions`) |
| **Authentication** | `firebase_auth`, `google_sign_in` | `^7.0.1`, `^7.1.1` | Google Sign-In, Anonymous Guest access, and secondary Email/Password auth |
| **Local Cache & History** | `shared_preferences` | `^2.5.3` | Map camera viewport, stale-labeled lot snapshots, and 8-entry search history |
| **Primary Database** | `cloud_firestore` | `^7.1.0` | `users`, `parking_lots`, `bookings`, and transactional `slot_locks` |
| **Live Telemetry DB** | `firebase_database` | `^13.0.1` | Real-time bay occupancy under `live_slots/{lotId}/{slotId}` |
| **Push Token Registration** | `firebase_messaging` | `^17.0.1` | Optional FCM device token capture in `AuthService` |
| **Mapping & Coordinates** | `flutter_map`, `latlong2` | `^8.1.1`, `^0.9.1` | Interactive OSM map, markers, user halo, and OSRM route polylines |
| **Geolocation** | `geolocator` (+ Web JS interop) | `^14.1.2` | Native GPS (mobile/desktop) and `navigator.geolocation` (web) with 6s timeout |
| **HTTP & External Links** | `http`, `url_launcher` | `^1.2.2`, `^6.3.1` | Nominatim, Overpass, OSRM API calls and external map launch |
| **Testing & Linting** | `flutter_test`, `flutter_lints` | SDK, `^6.0.0` | Unit/widget tests and Dart analyzer rules (`analysis_options.yaml`) |
| **App Icon Tooling** | `flutter_launcher_icons` | `^0.14.3` | Android/Web launcher icon generation from `assets/icon/parq_icon.png` |
| **IoT Simulator** | HTML5 / CSS3 / ES Modules + Firebase JS SDK | `10.14.1` (CDN) | Standalone SCADA/CAD bay sensor simulator (`iot_simulator/index.html`) |

---

## Database Schema & Realtime Database Paths

### 1. Firebase Realtime Database (`live_slots/{lotId}/{slotId}`)

Live sensor telemetry and bay reservation overrides live in Firebase Realtime Database (`<your-region>` instance) under the root node `live_slots`:

- **Pre-configured managed facilities (`ParkingService.managedLotIds`)**:
  - `live_slots/lot_01` — **Central Plaza Smart Garage** (Kızılay, Çankaya, Ankara)
  - `live_slots/lot_02` — **Ulus Tech EV Parking Deck** (Ulus, Altındağ, Ankara)
  - `live_slots/lot_03` — **Çankaya Tunalı Express Lot** (Kavaklıdere, Çankaya, Ankara)
- **Dynamic / normalized lot paths**: `ParkingService.normalizeLotId(lotId)` sanitizes Firebase-disallowed key characters (`.`, `#`, `$`, `[`, `]`, `/`) into `_` for custom facilities (such as `osm_*` nodes). `iot_simulator/index.html` listens to `live_slots` and dynamically adds discovered child facility IDs to its selector dropdown.
- **Seed baseline**: `firebase_seed.json` defines the canonical 24-bay (`A01`–`A12`, `B01`–`B12`) `lot_01` dataset, while `ParkingService.buildDefaultSlotsForLot` and `FACILITY_CATALOG` in `iot_simulator/index.html` provide tailored 24-bay layouts for `lot_01`, `lot_02`, and `lot_03`.

#### Bay JSON Structure (`live_slots/{lotId}/{slotId}`)

```json
{
  "slot_id": "A06",
  "status": "reserved",
  "type": "standard",
  "last_updated": "2026-12-15T09:00:00.000Z",
  "plate_number": "34SPM101",
  "booking_id": "BK-LIVE-77"
}
```

| Field | Type | Values / Format | Notes |
| --- | --- | --- | --- |
| `slot_id` | `string` | `"A01"`–`"A12"`, `"B01"`–`"B12"` | Naturally sorted via `ParkingSlotModel.compareSlotIds` |
| `status` | `string` | `"available"` (UI: `VACANT`), `"reserved"` (`RESERVED`), `"occupied"` (`OCCUPIED`), `"maintenance"` (`MAINTENANCE`) | `SlotStatus.fromString` also accepts `"vacant"` as an alias for `available` |
| `type` | `string` | `"standard"`, `"ev_charging"`, `"disabled"` | Maps to Standard, EV 22kW, and ADA Accessible bays |
| `last_updated` | `string` | ISO-8601 UTC timestamp | Updated on every reservation, sensor cycle, or manager override |
| `plate_number` | `string?` | Uppercase license plate (e.g., `"34SPM101"`) | Optional; cleared to `null` (along with alias keys `plateNumber`, `license_plate`, `plate`) when reset to `available` or `maintenance` |
| `booking_id` | `string?` | Active booking ID | Optional; cleared to `null` (along with alias keys `bookingId`, `reservation_id`, `reservedBy`, `expiresAt`) when reset to `available` or `maintenance` |

#### 24-Bay CAD Zone Partitioning (`CadZoneLayout.fromSlots` / `assignSlotsToZones`)

1. **West ADA Zone (`leftAda`, max 2)**: First 2 `disabled` bays (`A11`, `A12` in `lot_01`).
2. **Central EV 22kW Island (`islandNorth` max 3 + `islandSouth` max 3)**: Up to 6 `ev_charging` bays (`B01`–`B06` in `lot_01`).
3. **Remaining bays** fill **North Perimeter (`top`, max 6)** → **East Perimeter (`rightCol`, max 4)** → any unfilled ADA/island slots → **South Perimeter (`bottom`, max 6)**.

---

### 2. Cloud Firestore Collections

| Collection | Document ID | Model / Service | Verified Document Fields |
| --- | --- | --- | --- |
| `users` | `{uid}` | `UserModel` (`AuthService.usersCollection`) | `uid`, `displayName`, `fullName`, `email`, `photoUrl`, `phone`, `plateNumber`, `role` (`"owner"` \| `"user"` \| `"guest"`), `isOnline`, `lastActiveAt` (`Timestamp`), `fcmToken`, `createdAt` (`Timestamp`, preserved on updates) |
| `parking_lots` | `{lotId}` | `ParkingLotModel` (`ParkingService.parkingLotsCollection`) | `id`, `name`, `address`, `lat`, `lng`, `pricePerHour`, `totalSlots`, `availableSlots`, `isActive` |
| `bookings` | Auto-generated `{bookingId}` | `BookingModel` (`BookingService.bookingsCollection`) | `bookingId`, `userId`, `lotId`, `slotId`, `startTime` (`Timestamp`), `endTime` (`Timestamp`), `totalPrice` (`double`), `paymentStatus` (`"pending"` \| `"paid"` \| `"refunded"`), `bookingStatus` (`"active"` \| `"completed"` \| `"cancelled"` \| `"expired"`), `qrCode`, `plateNumber`, `paymentMethod`, `createdAt` (`Timestamp`) |
| `slot_locks` | `{lotId}_{slotId}` | `BookingService.slotLocksCollection` | `lotId`, `slotId`, `activeBookingId`, `status`, `startTime` (`Timestamp`), `endTime` (`Timestamp`), `updatedAt` (`FieldValue.serverTimestamp()`) |

> **QR Payload Format:** `BookingService._buildQrPayload` generates `SPMS|<bookingId>|<lotId>|<slotId>|<startTimeUtcMillis>`.

---

## Core Services & App Workflows

### 1. Authentication, Owner Authorization & Presence Routing

- **`AppConfig` (`lib/core/app_config.dart`)**:
  - `static const String ownerEmail = 'adminparq@gmail.com';`
  - `static bool isOwnerEmail(String? email)` / `static bool isOwner({User? firebaseUser, UserModel? userProfile, String? email})` (normalized `.trim().toLowerCase()` check)
  - `static bool isActiveNow(DateTime? lastActiveAt, {DateTime? referenceTime, Duration window = const Duration(minutes: 5)})`
- **`AuthService` (`lib/services/auth_service.dart`)**:
  - `Future<UserModel?> signInWithGoogle()` (popup on Web, `GoogleSignIn.instance` v7 on mobile/desktop)
  - `Future<UserModel> signInAsGuest()` (`signInAnonymously()`)
  - `Future<UserModel> upsertUserDirectoryProfile(User firebaseUser, ...)` (syncs `users/{uid}`, preserves existing `createdAt`, prevents non-owners from writing `role: 'owner'`)
  - `Future<void> updatePresence({required bool isOnline, String? uid, bool force = false})` (30s cooldown)
  - `Stream<List<UserModel>> streamUsersDirectory()`
  - `Future<UserModel> signUp(...)`, `Future<UserModel?> signIn(...)`, `Future<void> signOut()`, `Future<UserModel?> getUserProfile(String uid)`
- **Role & Back-Navigation Routing (`lib/main.dart`, `LoginScreen`, `OwnerDashboardScreen`, `SettingsScreen`, `MainShellScreen`)**:
  - After the automatic 2.75-second kinetic `SplashScreen`, `AuthRoutingGate` observes `AppLifecycleState` presence and checks `AppConfig.isOwner(...)`:
    - Owners route directly to `OwnerDashboardScreen` (with one-click entry to `ManagerDashboardScreen`). Non-owners route to `MainShellScreen`.
    - `SettingsScreen` displays the **Owner Dashboard** card (`Key('open_owner_dashboard_card')`) **only** when `isOwner == true`, and both `OwnerDashboardScreen` and `ManagerDashboardScreen` enforce widget- and route-level owner guards (rendering `owner_unauthorized_view` / `manager_unauthorized_view` to non-owners). Demo Mode and 1-tap driver/manager role-switch toggles have been removed.
  - **Unified Android Back Navigation (`PopScope`)**:
    1. Dismiss open overlays (`_ExpandableSearchOverlay`, suggestions, active route, or active search via `MapBackController`).
    2. Pop one nested route/sheet (`SlotMapScreen` → `MapScreen`, or root pushed screen).
    3. Return non-home bottom tabs (`My Bookings`, `Settings`) to Map tab (`0`).
    4. Exit only from root Home tab after a 2-second double-back SnackBar confirmation (`pressBackAgainToExit`).

### 1b. Draft Security Rules (`firestore.rules` & `database.rules.json`)

- **`firestore.rules`**: Restricts `users` collection `list` to `request.auth.token.email.lower() == 'adminparq@gmail.com'`, limits `users/{uid}` `get`/`create`/`update` to self or owner while blocking client-side `role: 'owner'` escalation and `createdAt` mutation, and preserves `parking_lots`, `bookings`, and `slot_locks`. *(Includes a note to enforce `request.auth.token.email_verified == true` for stricter production hardening.)*
- **`database.rules.json`**: Requires `auth != null` to read `live_slots`, restricts bulk root/lot writes to the owner, validates `SlotStatus` values and `snake_case` keys (`slot_id`, `status`, `last_updated`), and blocks non-owners from writing `maintenance` or `occupied`. *(See warning in Current Scope regarding `iot_simulator/index.html`.)*

### 2. Multi-Lot Live Discovery, Filtering & Seeding

- **`ParkingService` (`lib/services/parking_service.dart`)**:
  - `static String normalizeLotId(String lotId)`
  - `static Map<String, Map<String, dynamic>> buildDefaultLot01Slots({DateTime? timestamp})`
  - `static Map<String, Map<String, dynamic>> buildDefaultSlotsForLot(String lotId, {String? lotName, DateTime? timestamp})`
  - `Stream<List<ParkingSlotModel>> streamSlots(String lotId)`
  - `Stream<ParkingSlotModel?> streamSlot({required String lotId, required String slotId})`
  - `Future<List<ParkingSlotModel>> fetchSlotsOnce(String lotId)`
  - `Stream<Map<String, List<ParkingSlotModel>>> streamAllLotsSlots({List<String> lotIds = managedLotIds})`
  - `Future<void> markSlotOccupied({required String lotId, required String slotId, String? plateNumber, String? bookingId})`
  - `Future<void> releaseSlotToVacant({required String lotId, required String slotId})`
  - `Future<void> updateSlotStatus({required String lotId, required String slotId, required SlotStatus status})`
  - `Future<void> seedDefaultSlots({String lotId = defaultLotId, String? lotName})`
  - `Future<List<ParkingLotModel>> fetchParkingLots({bool onlyActive = false})`
  - `Stream<List<ParkingLotModel>> streamParkingLots({bool onlyActive = false})`
  - `Future<ParkingLotModel?> getParkingLotById(String lotId)`
- **Discovery & Filtering Flow**:
  - `MapScreen` streams active lots from Firestore (`streamParkingLots(onlyActive: true)`), falls back to `ParkingSeedData.sampleLots` (`lot_01`, `lot_02`, `lot_03`) when offline/unconfigured, and listens to `live_slots/lot_01` alongside Overpass `amenity=parking` discoveries (triggered on search selection or camera pan ≥ 1.2 km at zoom ≥ 12.5).
  - Driver map chips filter/sort by `All`, `Price`, `Distance`, `EV Charging`, and `Disabled`.
  - Tapping **View Slots** opens `SlotMapScreen`, which filters bays by `All`, `Standard`, `EV 22kW`, and `ADA` (`_selectedTypeFilter`). If an RTDB lot node is empty, `SlotMapScreen` renders `_CadEmptyStateView` instructing the operator to seed bays from `iot_simulator/index.html` (`ParkingService.seedDefaultSlots` also exists programmatically). For `osm_*` and `fallback_*` lots, `SlotMapScreen` and `BookingScreen` currently resolve `_rtdbLotId` to `'lot_01'`.

### 3. Reservation Lifecycle, Checkout, Countdown & Release

- **`BookingService` (`lib/services/booking_service.dart`)**:
  - `Future<BookingModel> createBooking({required String userId, required String lotId, required String slotId, required DateTime startTime, required DateTime endTime, double? totalPrice, double? pricePerHour, PaymentStatus paymentStatus = PaymentStatus.pending, String plateNumber = '', String paymentMethod = ''})`
  - `Future<BookingModel> cancelBooking(String bookingId)`
  - `Future<BookingModel> modifyBooking({required String bookingId, DateTime? newStartTime, DateTime? newEndTime, String? newSlotId, double? newTotalPrice})`
  - `Future<void> completeBooking(String bookingId)`
  - `bool isGracePeriodExceeded(BookingModel booking, {Duration graceWindow = gracePeriod, DateTime? now})` (`gracePeriod` = 15 minutes)
  - `Future<bool> expireBookingIfGracePeriodPassed(String bookingId, {Duration graceWindow = gracePeriod})`
  - `Future<List<String>> autoExpireOverdueBookings({String? lotId, String? userId, Duration graceWindow = gracePeriod})`
  - `Future<BookingModel?> getBookingById(String bookingId)`
  - `Stream<List<BookingModel>> streamUserBookings(String userId)`
  - `Stream<List<BookingModel>> streamAllBookings()`
  - `Future<void> forceReleaseBooking({required String bookingId, required String lotId, required String slotId})`
  - `Future<Map<String, UserModel>> fetchUsersByIds(Iterable<String> userIds)`
- **Booking & Checkout UI Paths**:
  - **Map → CAD Floorplan Path**: Selecting a vacant bay in `SlotMapScreen` and tapping **Book Slot** opens `BookingScreen` (`1h`, `2h`, `4h`, `8h` presets + `1–24` custom hour stepper, uppercase plate validation, optional notes) → calls `BookingService.createBooking` (falling back to RTDB-only reservation or local `AppStateController` record if Firestore is unreachable/offline) → pushes `BookingConfirmationScreen` (summary, gate token, optional cancellation).
  - **Bottom Sheet → Demo Payment Checkout Path**: `BookingBottomSheet.show(...)` (`lib/widgets/booking_bottom_sheet.dart`) validates plate & duration (`1–4 Hours`) and opens `PaymentScreen` (`lib/screens/payment_screen.dart`), where the driver selects a `SimulatedPaymentMethod` (`Credit / Debit Card`, `Apple Pay / Google Pay`, `Smart Wallet`) and confirms checkout (650 ms simulated payment delay → `BookingService.createBooking` with RTDB fallback → `MyBookingsScreen`).
- **Countdown, Modification & Early Release (`lib/screens/my_bookings_screen.dart`)**:
  - Merges Firestore `streamUserBookings(uid)` with `AppStateController` local records.
  - Renders `DeterministicQrPainter` (custom-painted 21×21 QR matrix), a 1-second `HH:MM:SS` countdown timer to `booking.endTime`, and a live `ParkingService.streamSlot` sensor pill (`Reserved • Awaiting Arrival`, `Parked • Sensor Active`, or `Vacant • Awaiting Vehicle`).
  - Active, non-expired passes expose a **Modify Booking** bottom sheet wired to `BookingService.modifyBooking` (adjusting total duration/`newEndTime` and switching assigned bay/`newSlotId` with live `newTotalPrice` recalculation, validation, and immediate UI state sync).
  - Tapping **End Parking & Release Spot** executes `BookingService.completeBooking` (and updates RTDB bay status to `available`), moving the pass to `Completed & Past`.

### 4. Manager Dashboard Modules (`lib/screens/manager/manager_dashboard_screen.dart`)

| Tab Index | Module | Data Sources & Key Actions |
| --- | --- | --- |
| `0` | **Overview** | Streams `ParkingService.streamAllLotsSlots()` (`lot_01`, `lot_02`, `lot_03`) + `BookingService.streamAllBookings()`. Filterable by `All Lots`, `LOT-01`, `LOT-02`, `LOT-03`. Displays **Total Revenue** (`active` + `completed`), **Active Bookings**, **Live Occupancy Rate** (`(occupied + reserved) / total`), **Available EV & ADA Bays**, and per-facility occupancy breakdown cards. |
| `1` | **Live Bookings** | Lists active reservations with 1-second countdowns, driver lookup via `BookingService.fetchUsersByIds`, and live bay sensor badges. **Force End & Release Bay** (`Key('force_release_<bookingId>')`) opens confirmation dialog → calls `BookingService.forceReleaseBooking` and resets the RTDB bay to `available`. |
| `2` | **QR Gate** | **Quick-Pick Active Booking** dropdown + manual input (`Key('qr_gate_input')`). `validateQrGateTicket(...)` checks `SPMS|<bookingId>|<lotId>|<slotId>|<ts>` or raw booking ID against active non-expired bookings, returning `ACCESS GRANTED` + zone wayfinding directions (EN/AR) or `INVALID / EXPIRED` with reason key. **Simulate Gate Entry (Mark Parked)** calls `ParkingService.markSlotOccupied` with plate and booking metadata. |
| `3` | **Bay Control** | Facility switcher (`LOT-01`, `LOT-02`, `LOT-03`) + 5 architectural zone grids (`CadZoneLayout.fromSlots`). Tapping any bay opens an action sheet to **Set Maintenance Mode** / **Return Bay to Vacant** (`Key('bay_action_toggle_maintenance')`) or **Force-Clear Sensor to Vacant** (`Key('bay_action_force_clear')`) via `ParkingService.updateSlotStatus`. |

---

## Project Directory Tree

```text
smart_parking/
├── assets/
│   └── icon/
│       ├── 1797338420088.png
│       └── parq_icon.png
├── iot_simulator/
│   └── index.html                  # Standalone SCADA/CAD IoT sensor simulator (RTDB)
├── lib/
│   ├── core/
│   │   ├── app_config.dart           # Centralized ownerEmail, isOwner & 5m isActiveNow
│   │   ├── app_localizations.dart    # EN (LTR) & AR (RTL) translations + formatRelativeTime
│   │   ├── app_state_controller.dart # ThemeMode, profile, vehicles, cards, local bookings
│   │   ├── local_kv_store.dart       # Conditional export (web localStorage / stub)
│   │   ├── local_kv_store_stub.dart
│   │   └── local_kv_store_web.dart
│   ├── models/
│   │   ├── booking_model.dart        # BookingModel, BookingStatus, PaymentStatus
│   │   ├── parking_lot_model.dart    # ParkingLotModel (Firestore parking_lots)
│   │   ├── parking_slot_model.dart   # ParkingSlotModel, SlotStatus, SlotType
│   │   └── user_model.dart           # UserModel, UserRole, photoUrl, isOnline, lastActiveAt
│   ├── screens/
│   │   ├── auth/
│   │   │   ├── login_screen.dart     # Google Sign-In, Guest access, secondary Email form
│   │   │   └── register_screen.dart  # Driver registration flow
│   │   ├── booking/
│   │   │   ├── booking_confirmation_screen.dart
│   │   │   └── booking_screen.dart   # Duration presets/stepper, plate form, booking submit
│   │   ├── bookings/
│   │   │   └── my_bookings_screen.dart # Legacy/alternative bookings view (filter chips)
│   │   ├── home/
│   │   │   ├── main_shell_screen.dart # Persistent 3-tab NavigationBar & unified PopScope
│   │   │   └── map_screen.dart        # OSM map, expandable search, LocalCacheService, retries
│   │   ├── manager/
│   │   │   └── manager_dashboard_screen.dart # 4-module Manager Console + validateQrGateTicket
│   │   ├── owner/
│   │   │   └── owner_dashboard_screen.dart   # Owner Control Center (Users Directory & Ops)
│   │   ├── parking/
│   │   │   └── slot_map_screen.dart   # Interactive 24-bay CAD floorplan in RepaintBoundary
│   │   ├── settings/
│   │   │   └── settings_screen.dart   # Profile, vehicles, payment methods, theme, owner card
│   │   ├── my_bookings_screen.dart    # Active QR Pass view mounted in MainShellScreen
│   │   ├── payment_screen.dart        # Simulated Checkout & Payment screen
│   │   └── splash_screen.dart         # Automatic 2.75s kinetic CustomPainter & ParqEmblem
│   ├── services/
│   │   ├── auth_service.dart          # Google/Guest/Email Auth, users directory & presence
│   │   ├── booking_service.dart       # Firestore transactions, slot_locks, RTDB sync
│   │   ├── local_cache_service.dart   # SharedPreferences camera viewport & lot snapshots
│   │   ├── parking_service.dart       # RTDB live_slots streams/updates, Firestore lots, seeding
│   │   └── user_session_helper.dart   # Active/anonymous UID resolution with demo_driver_01 fallback
│   ├── widgets/
│   │   ├── app_theme.dart             # Material 3 Light/Dark themes & Parq semantic tokens
│   │   ├── booking_bottom_sheet.dart  # Reusable booking modal routing to PaymentScreen
│   │   ├── cad_floorplan_widgets.dart # CadZoneLayout, CadFloorplanCanvas, cached Paint grid
│   │   ├── nominatim_search_helper.dart # Search/cache/history/Overpass/OSRM & offline detection
│   │   ├── parking_seed_data.dart     # Ankara sample lots, slot seeds, Haversine distance
│   │   ├── state_views.dart           # InfoNoticeBanner & StateMessageCard
│   │   ├── user_location_helper.dart  # Conditional geolocation export (web / stub)
│   │   ├── user_location_helper_stub.dart
│   │   ├── user_location_helper_web.dart
│   │   └── user_location_types.dart
│   ├── firebase_options.dart          # Local FirebaseOptions (Web & Android)
│   └── main.dart                      # App bootstrap, SmartParkingApp, AuthRoutingGate
├── test/
│   ├── manager_dashboard_test.dart    # Owner/Manager routing, guards & 4 Manager modules
│   └── widget_test.dart               # Splash, Map/Search/Cache/OSM, PopScope, Bookings, Models
├── android/                           # Android Gradle & Manifest project
├── ios/                               # iOS Runner project
├── web/                               # Flutter Web host files
├── windows/, macos/, linux/           # Desktop platform runners
├── analysis_options.yaml              # flutter_lints configuration
├── database.rules.json                # Draft Firebase Realtime Database rules
├── firebase_seed.json                 # Canonical lot_01 24-bay RTDB seed JSON
├── firestore.rules                    # Draft Cloud Firestore security rules
└── pubspec.yaml                       # Dependencies & assets
```

---

## IoT Simulator Guide (`iot_simulator/index.html`)

`iot_simulator/index.html` is a self-contained browser SCADA/CAD dashboard that reads and writes `live_slots/{lotId}/{slotId}` in real time using the Firebase Web Modular SDK (`10.14.1`). If `firebaseConfig` contains placeholder values, it automatically switches to **Local Preview Mode** in memory.

### Launching the Simulator

Open `iot_simulator/index.html` directly in a browser or serve the repository root over HTTP:

```bash
python -m http.server 8080
# Then open http://localhost:8080/iot_simulator/index.html
```

### Controls & Interactions

1. **Facility Selector (`#facilitySelect`)**: Switch between `LOT-01 • Central Plaza Smart Garage`, `LOT-02 • Ulus Tech EV Parking Deck`, `LOT-03 • Çankaya Tunalı Express Lot`, and any extra facility IDs dynamically discovered under `live_slots/`.
2. **Seed All Facilities (`Seed All Lots (01–03)` / `#seedAllLotsBtn`)**: Writes all 24 default bays (`A01`–`A12`, `B01`–`B12`) for `lot_01`, `lot_02`, and `lot_03` to `live_slots/`.
3. **Reset Active Lot (`Reset All Bays` / `#seedBtn`)**: Overwrites `live_slots/{activeLotId}` with the active facility's 24-bay default state.
4. **Manual Overrides (`#manualOverrideToggle`)**: Toggles whether interactive bay clicks/overrides write to RTDB (`ENABLED • CLICK TOGGLE` vs. `LOCKED • VIEW ONLY`).
5. **Autonomous Sensor Cycle (`#autoSimBtn`)**: Toggles a 5.0-second interval that randomly flips non-reserved bays (bays without `booking_id`/`plate_number` metadata) between `available` and `occupied`.
6. **Inspecting & Toggling Individual Sensors (`#slotsGrid` & Inspector Panel)**:
   - **Single-click** any bay to inspect it in **Selected Bay Inspector & Diagnostics** (Sensor ID `US-SENSOR-<slotId>`, occupancy duration, license plate, reservation ID, last RTDB sync).
   - **Double-click** a bay, press `Enter`/`Space`, click its `⟳` button (`.bay-quick-toggle`), or click **Override Sensor State** (`#overrideSensorBtn`) to cycle its state. Reserved bays carrying active booking/plate metadata transition directly to `occupied` to simulate driver arrival.
   - Use **Direct Bay State Controls** (`VACANT` `#btnForceAvailable`, `OCCUPIED` `#btnForceOccupied`, `RESERVED` `#btnForceReserved`) to force a specific state immediately.
7. **Diagnostics & Telemetry**: Monitor live status in the **Firebase Realtime Database** panel (`#rtdbNodePath`, `#rtdbStreamState`, `#rtdbLatency`, `#rtdbLastSync`) and **Real-Time Event Log** (`#logList`, `#clearLogBtn`).

---

## Local Setup, Verification & Build

### Prerequisites

- Flutter SDK matching Dart `^3.11.5`
- Chrome (for Flutter Web) and/or Android SDK (for Android emulator, device, or APK builds)
- A Firebase project with **Authentication** (Email/Password and optional Anonymous), **Cloud Firestore**, and **Realtime Database** enabled

### Required Local Firebase Configuration Files

Before running against your own Firebase project, verify these local configuration files are populated (never commit private production credentials to public forks):

1. **`lib/firebase_options.dart`** — `DefaultFirebaseOptions.web` and `DefaultFirebaseOptions.android`:
   ```dart
   apiKey: '<your-api-key>',
   appId: '<your-app-id>',
   messagingSenderId: '<your-sender-id>',
   projectId: '<your-firebase-project>',
   databaseURL: 'https://<your-firebase-project>-default-rtdb.<your-region>.firebasedatabase.app',
   storageBucket: '<your-firebase-project>.firebasestorage.app',
   ```
2. **`android/app/google-services.json`** — Downloaded from Firebase Console for Android (`com.example.smart_parking` / your application ID).
3. **`iot_simulator/index.html`** — Update `const firebaseConfig = { ... }` in the `<script type="module">` block to match your `<your-firebase-project>` Web App and `databaseURL`.
4. **`lib/services/parking_service.dart` & `lib/services/booking_service.dart`** — Update `databaseUrl` if pointing at a different RTDB instance/region (`<your-region>`).
5. **iOS (optional)**: If building for iOS, run `flutterfire configure` to add `ios` options to `DefaultFirebaseOptions` and `ios/Runner/GoogleService-Info.plist`.

### Commands

```bash
# 1. Install Dart & Flutter dependencies
flutter pub get

# 2. Run static analysis
flutter analyze

# 3. Run the unit & widget test suite
flutter test

# 4. Run the app (connected device/emulator or Chrome)
flutter run
flutter run -d chrome

# 5. Build a release Android APK
flutter build apk --release
```

---

## Current Scope, Limitations & Verification Status

- **Simulated Payment Checkout**: `PaymentScreen` implements a 650 ms simulated payment flow (`Credit / Debit Card`, `Apple Pay / Google Pay`, `Smart Wallet`), and `SettingsScreen` manages mock cards/wallet entries locally in `AppStateController`. No real payment processor (Stripe, iyzico, etc.) is integrated. In addition, the primary `SlotMapScreen` → `BookingScreen` path confirms directly into `BookingConfirmationScreen`, while `PaymentScreen` is reached via `BookingBottomSheet.show(...)`.
- **Booking Modification / Extension UI**: `BookingService.modifyBooking(...)` is wired into `lib/screens/my_bookings_screen.dart` for active, non-expired passes via the **Modify Booking** modal sheet, allowing drivers to adjust duration (`newEndTime`) and switch assigned bay (`newSlotId`) with recalculated `newTotalPrice` (license plate is intentionally not editable here because `BookingService.modifyBooking` does not modify `plateNumber`).
- **Grace-Period Expiration Scheduling**: `BookingService.isGracePeriodExceeded`, `expireBookingIfGracePeriodPassed`, and `autoExpireOverdueBookings` implement the 15-minute grace-period logic in Dart, but there is no server-side Cloud Function or scheduled job executing automatic expiration in the background.
- **Empty RTDB Nodes & OSM Lot Mapping**: `ParkingService.seedDefaultSlots` can seed 24 bays for any normalized lot ID, but `SlotMapScreen` does not automatically seed empty RTDB nodes on first open—it prompts the operator to seed via `iot_simulator/index.html`. Furthermore, `osm_*` and `fallback_*` lots discovered via Overpass currently map to `'lot_01'` in `SlotMapScreen` and `BookingScreen`.
- **Maintenance Status in the Browser Simulator**: `ParkingSlotModel`, `ParkingService`, `CadFloorplanCanvas`, and `ManagerDashboardScreen` all support `SlotStatus.maintenance`, whereas `iot_simulator/index.html` currently cycles only `available`, `occupied`, and `reserved`.
- **Local Preference Persistence**: On Flutter Web, `AppStateController` persists theme, profile, vehicles, cards, and language to `window.localStorage` (`lib/core/local_kv_store_web.dart`); on mobile/desktop (`lib/core/local_kv_store_stub.dart`), persistence is in-memory only for the current app session.
- **`iot_simulator/index.html` Authentication Under Draft RTDB Rules**: Draft `database.rules.json` requires `auth != null` on `live_slots`. Because `iot_simulator/index.html` currently uses Firebase JS Modular SDK `10.14.1` (`firebase-app.js` + `firebase-database.js`) with **no** Firebase Authentication flow, deploying `database.rules.json` before adding simulator sign-in will block simulator reads and writes.
- **Firebase Console Provider Setup**: Google Sign-In and Anonymous Guest access must be enabled in Firebase Console Authentication providers (along with Android SHA-1/SHA-256 fingerprints in Firebase Project Settings) for live device sign-in.
- **Automated Verification Status**:
  - `flutter analyze`: `No issues found! (ran in 3.5s)` (exit code `0`).
  - `flutter test test/widget_test.dart`: `26/26` tests passed (Splash kinetic painter, `LocalCacheService`, offline stale banner + HTTP 429 retry, expandable search/history, natural-color Dark Mode `TileLayer`, `MainShellScreen` `PopScope`, `Modify Booking`, CAD `RepaintBoundary`, Models; exit code `0`).
  - `flutter test test/manager_dashboard_test.dart`: `7/7` tests passed (`AppConfig.isOwner` normalization, non-owner guards, `OwnerDashboardScreen` KPI/filters/search/retry, and all 4 Manager Dashboard modules; `33/33` tests passing across both suites; exit code `0`).
  - `flutter build web --release`: `√ Built build\web` (compiled in `92.4s`, exit code `0`).
- **Release APK & Physical Device Verification**: `flutter build apk --release` exceeded the automated 180s execution window during Gradle `assembleRelease` (after Dart compilation & icon tree-shaking), so run `flutter build apk --release` directly in local CMD/PowerShell before distributing an updated APK and performing physical-device E2E testing alongside `iot_simulator/index.html`.

---

## Team Git Workflow

Active branches in the repository include `main` (primary integration branch) and `frontend-ui` (UI/frontend branch, alongside feature branches such as `feature-booking-payment`).

```bash
# Sync your local branch cleanly without creating merge commits
git fetch origin
git checkout main
git pull --rebase origin main

# Or work on a feature / frontend branch rebased onto main
git checkout frontend-ui
git pull --rebase origin frontend-ui

# Stage, commit, and push safely (never use --force on shared branches)
git add <changed-files>
git commit -m "Describe your change clearly"
git push origin <your-branch>
```

> **Branch Safety:** Never run `git push --force` (or `--force-with-lease`) on `main` or shared team branches such as `frontend-ui`. Resolve rebase conflicts locally, re-run `flutter analyze` and `flutter test`, and open a Pull Request into `main`.
