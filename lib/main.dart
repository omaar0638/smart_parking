import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';

import 'models/parking_slot_model.dart';
import 'screens/my_bookings_screen.dart';
import 'services/booking_service.dart';
import 'services/parking_service.dart';
import 'widgets/booking_bottom_sheet.dart';

/// Entry point of the Smart Parking Management System Flutter application.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  var firebaseInitialized = false;
  String? initializationError;

  try {
    await Firebase.initializeApp();
    firebaseInitialized = true;
  } catch (primaryError) {
    try {
      await Firebase.initializeApp(
        options: const FirebaseOptions(
          apiKey: 'AIzaSyDdVI8EBDmiKsf-9lQ1z1kY4yhQ_DDmIRw',
          appId: '1:890232075530:web:4894357ea66cb1c92e36f3',
          messagingSenderId: '890232075530',
          projectId: 'smart-parking-c3d1b',
          authDomain: 'smart-parking-c3d1b.firebaseapp.com',
          databaseURL: BookingService.databaseUrl,
          storageBucket: 'smart-parking-c3d1b.firebasestorage.app',
        ),
      );
      firebaseInitialized = true;
    } catch (fallbackError) {
      initializationError = '$primaryError ($fallbackError)';
    }
  }

  runApp(
    SmartParkingApp(
      firebaseInitialized: firebaseInitialized,
      initializationError: initializationError,
    ),
  );
}

/// Root application widget with a temporary two-tab test shell for Section 3.
class SmartParkingApp extends StatelessWidget {
  /// Indicates whether Firebase initialized successfully at startup.
  final bool firebaseInitialized;

  /// Optional startup error message when Firebase initialization fails.
  final String? initializationError;

  /// Creates the root [SmartParkingApp] widget.
  const SmartParkingApp({
    super.key,
    this.firebaseInitialized = false,
    this.initializationError,
  });

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Smart Parking Management System',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
      ),
      home: StandaloneTestShell(
        firebaseInitialized: firebaseInitialized,
        initializationError: initializationError,
      ),
    );
  }
}

/// Temporary standalone two-tab test launcher for verifying Spot Booking,
/// Payment Simulation, Digital QR Passes, and My Bookings before merging
/// with the MapScreen.
class StandaloneTestShell extends StatefulWidget {
  /// Indicates whether Firebase is ready for use.
  final bool firebaseInitialized;

  /// Optional startup error details captured during initialization.
  final String? initializationError;

  /// Creates a [StandaloneTestShell].
  const StandaloneTestShell({
    super.key,
    required this.firebaseInitialized,
    this.initializationError,
  });

  @override
  State<StandaloneTestShell> createState() => _StandaloneTestShellState();
}

class _StandaloneTestShellState extends State<StandaloneTestShell> {
  int _currentIndex = 0;

  // TODO: Replace Live Spots Test with MapScreen on merge
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _currentIndex == 0 ? 'Live Spots Test' : 'My Bookings',
        ),
      ),
      body: IndexedStack(
        index: _currentIndex,
        children: [
          _LiveSpotsTestTab(
            firebaseInitialized: widget.firebaseInitialized,
            initializationError: widget.initializationError,
          ),
          const MyBookingsScreen(embeddedInTab: true),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: (index) {
          setState(() {
            _currentIndex = index;
          });
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.local_parking_outlined),
            selectedIcon: Icon(Icons.local_parking),
            label: 'Live Spots Test',
          ),
          NavigationDestination(
            icon: Icon(Icons.qr_code_2_outlined),
            selectedIcon: Icon(Icons.qr_code_2),
            label: 'My Bookings',
          ),
        ],
      ),
    );
  }
}

class _LiveSpotsTestTab extends StatefulWidget {
  final bool firebaseInitialized;
  final String? initializationError;

  const _LiveSpotsTestTab({
    required this.firebaseInitialized,
    this.initializationError,
  });

  @override
  State<_LiveSpotsTestTab> createState() => _LiveSpotsTestTabState();
}

class _LiveSpotsTestTabState extends State<_LiveSpotsTestTab> {
  static const String _defaultLotId = 'lot_01';

  final ParkingService _parkingService = ParkingService();
  bool _isSeeding = false;

  Future<void> _seedDemoSpots() async {
    if (_isSeeding) {
      return;
    }

    setState(() {
      _isSeeding = true;
    });

    try {
      final nowIso = DateTime.now().toUtc().toIso8601String();
      final demoSlots = <String, Map<String, dynamic>>{
        'A01': {'slot_id': 'A01', 'status': 'available', 'type': 'standard', 'last_updated': nowIso},
        'A02': {'slot_id': 'A02', 'status': 'occupied', 'type': 'standard', 'last_updated': nowIso},
        'A03': {'slot_id': 'A03', 'status': 'available', 'type': 'standard', 'last_updated': nowIso},
        'A04': {'slot_id': 'A04', 'status': 'reserved', 'type': 'standard', 'last_updated': nowIso},
        'A05': {'slot_id': 'A05', 'status': 'available', 'type': 'ev_charging', 'last_updated': nowIso},
        'A06': {'slot_id': 'A06', 'status': 'available', 'type': 'ev_charging', 'last_updated': nowIso},
        'A07': {'slot_id': 'A07', 'status': 'occupied', 'type': 'standard', 'last_updated': nowIso},
        'A08': {'slot_id': 'A08', 'status': 'available', 'type': 'disabled', 'last_updated': nowIso},
      };

      final database = FirebaseDatabase.instanceFor(
        app: Firebase.app(),
        databaseURL: ParkingService.databaseUrl,
      );
      await database
          .ref('${ParkingService.liveSlotsPath}/$_defaultLotId')
          .set(demoSlots);

      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Seeded 8 demo spots in lot_01.')),
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not seed demo spots: $error')),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isSeeding = false;
        });
      }
    }
  }

  void _handleSpotTap(ParkingSlotModel spot) {
    if (spot.isAvailable) {
      BookingBottomSheet.show(
        context,
        spot,
        lotId: _defaultLotId,
      );
      return;
    }

    final statusLabel = spot.isReserved ? 'reserved' : 'occupied';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Spot ${spot.slotId} is currently $statusLabel.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isFirebaseReady =
        widget.firebaseInitialized && Firebase.apps.isNotEmpty;

    if (!isFirebaseReady) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.cloud_off,
                size: 56,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(height: 16),
              Text(
                'Firebase Not Connected',
                style: Theme.of(context).textTheme.headlineSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              const Text(
                'Connect Firebase platform config to stream live parking spots from lot_01.',
                textAlign: TextAlign.center,
              ),
              if (widget.initializationError != null) ...[
                const SizedBox(height: 8),
                Text(
                  widget.initializationError!,
                  style: Theme.of(context).textTheme.bodySmall,
                  textAlign: TextAlign.center,
                ),
              ],
            ],
          ),
        ),
      );
    }

    return StreamBuilder<List<ParkingSlotModel>>(
      stream: _parkingService.streamSlots(_defaultLotId),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Error streaming live spots: ${snapshot.error}',
                textAlign: TextAlign.center,
              ),
            ),
          );
        }

        final slots = snapshot.data ?? const <ParkingSlotModel>[];
        if (slots.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.local_parking,
                    size: 56,
                    color: Theme.of(context).colorScheme.outline,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'No Live Spots Found in $_defaultLotId',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Seed demo spots or open the IoT Simulator to populate live_slots/lot_01.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: _isSeeding ? null : _seedDemoSpots,
                    icon: const Icon(Icons.add_circle_outline),
                    label: Text(
                      _isSeeding ? 'Seeding...' : 'Seed Demo Spots (lot_01)',
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        final availableCount = slots.where((s) => s.isAvailable).length;
        final reservedCount = slots.where((s) => s.isReserved).length;
        final occupiedCount = slots.where((s) => s.isOccupied).length;

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: _CountBadge(
                      label: 'Available',
                      count: availableCount,
                      color: Colors.green.shade700,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _CountBadge(
                      label: 'Reserved',
                      count: reservedCount,
                      color: Colors.amber.shade800,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _CountBadge(
                      label: 'Occupied',
                      count: occupiedCount,
                      color: Colors.red.shade700,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: GridView.builder(
                padding: const EdgeInsets.all(16),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 1.35,
                ),
                itemCount: slots.length,
                itemBuilder: (context, index) {
                  final spot = slots[index];
                  return _LiveSpotCard(
                    spot: spot,
                    onTap: () => _handleSpotTap(spot),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class _CountBadge extends StatelessWidget {
  final String label;
  final int count;
  final Color color;

  const _CountBadge({
    required this.label,
    required this.count,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        children: [
          Text(
            count.toString(),
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w800,
                ),
          ),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w700,
                ),
          ),
        ],
      ),
    );
  }
}

class _LiveSpotCard extends StatelessWidget {
  final ParkingSlotModel spot;
  final VoidCallback onTap;

  const _LiveSpotCard({
    required this.spot,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final Color statusColor;
    final String statusLabel;
    final IconData statusIcon;

    if (spot.isAvailable) {
      statusColor = Colors.green.shade700;
      statusLabel = 'AVAILABLE';
      statusIcon = Icons.check_circle_outline;
    } else if (spot.isReserved) {
      statusColor = Colors.amber.shade800;
      statusLabel = 'RESERVED';
      statusIcon = Icons.schedule;
    } else {
      statusColor = Colors.red.shade700;
      statusLabel = 'OCCUPIED';
      statusIcon = Icons.directions_car;
    }

    final typeLabel = switch (spot.type) {
      SlotType.evCharging => 'EV Charging',
      SlotType.disabled => 'Accessible',
      SlotType.standard => 'Standard',
    };

    return Card(
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      color: statusColor.withValues(alpha: 0.1),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: statusColor.withValues(alpha: 0.65),
          width: 1.5,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    spot.slotId,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: statusColor,
                    ),
                  ),
                  Icon(statusIcon, color: statusColor, size: 22),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    typeLabel,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      statusLabel,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
