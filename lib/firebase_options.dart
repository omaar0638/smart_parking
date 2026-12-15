import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// Default [FirebaseOptions] for Smart Parking Management System (`smart-parking-c3d1b`).
class DefaultFirebaseOptions {
  DefaultFirebaseOptions._();

  /// Returns platform-appropriate [FirebaseOptions] matching `iot_simulator/index.html`
  /// and `android/app/google-services.json`.
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      default:
        return web;
    }
  }

  /// Firebase Web App options (also used as fallback for desktop targets).
  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyDdVI8EBDmiKsf-9lQ1z1kY4yhQ_DDmIRw',
    appId: '1:890232075530:web:4894357ea66cb1c92e36f3',
    messagingSenderId: '890232075530',
    projectId: 'smart-parking-c3d1b',
    authDomain: 'smart-parking-c3d1b.firebaseapp.com',
    databaseURL:
        'https://smart-parking-c3d1b-default-rtdb.europe-west1.firebasedatabase.app',
    storageBucket: 'smart-parking-c3d1b.firebasestorage.app',
    measurementId: 'G-DPWLYXB0HG',
  );

  /// Firebase Android App options matching `android/app/google-services.json`.
  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyCELuEWW9EAxZRoZlpH5xyouYYFbysqL70',
    appId: '1:890232075530:android:ad78c80214e5a7a22e36f3',
    messagingSenderId: '890232075530',
    projectId: 'smart-parking-c3d1b',
    databaseURL:
        'https://smart-parking-c3d1b-default-rtdb.europe-west1.firebasedatabase.app',
    storageBucket: 'smart-parking-c3d1b.firebasestorage.app',
  );
}
