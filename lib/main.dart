import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

/// Entry point of the Smart Parking Management System Flutter application.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  var firebaseInitialized = false;
  String? initializationError;

  try {
    await Firebase.initializeApp();
    firebaseInitialized = true;
  } catch (error) {
    initializationError = error.toString();
  }

  runApp(
    SmartParkingApp(
      firebaseInitialized: firebaseInitialized,
      initializationError: initializationError,
    ),
  );
}

/// Root application widget configured with a placeholder home screen for UI integration.
class SmartParkingApp extends StatelessWidget {
  /// Indicates whether Firebase initialized successfully at startup.
  final bool firebaseInitialized;

  /// Optional startup error message when native Firebase config files are missing.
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
      home: PlaceholderHomeScreen(
        firebaseInitialized: firebaseInitialized,
        initializationError: initializationError,
      ),
    );
  }
}

/// Minimal placeholder screen where the UI team can plug in their navigation and screens.
class PlaceholderHomeScreen extends StatelessWidget {
  /// Indicates whether Firebase is ready for use.
  final bool firebaseInitialized;

  /// Optional error details captured during [Firebase.initializeApp].
  final String? initializationError;

  /// Creates a [PlaceholderHomeScreen] instance.
  const PlaceholderHomeScreen({
    super.key,
    required this.firebaseInitialized,
    this.initializationError,
  });

  @override
  Widget build(BuildContext context) {
    final statusLabel = firebaseInitialized
        ? 'Firebase Status: Connected'
        : 'Firebase Status: Awaiting platform configuration (google-services.json)';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Smart Parking Management System'),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                firebaseInitialized ? Icons.cloud_done : Icons.local_parking,
                size: 56,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(height: 16),
              Text(
                'Smart Parking Backend Ready',
                style: Theme.of(context).textTheme.headlineSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                statusLabel,
                style: Theme.of(context).textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
              if (!firebaseInitialized && initializationError != null) ...[
                const SizedBox(height: 8),
                Text(
                  initializationError!,
                  style: Theme.of(context).textTheme.bodySmall,
                  textAlign: TextAlign.center,
                ),
              ],
              const SizedBox(height: 16),
              const Text(
                'Replace PlaceholderHomeScreen in lib/main.dart with the UI module root screen.',
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
