import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'user_location_types.dart';

extension type _JSGeolocation._(JSObject _) implements JSObject {
  external void getCurrentPosition(
    JSFunction successCallback,
    JSFunction errorCallback,
    JSObject options,
  );
}

extension type _JSGeolocationPosition._(JSObject _) implements JSObject {
  external _JSGeolocationCoordinates get coords;
}

extension type _JSGeolocationCoordinates._(JSObject _) implements JSObject {
  external double get latitude;
  external double get longitude;
  external double get accuracy;
}

extension type _JSGeolocationPositionError._(JSObject _) implements JSObject {
  external int get code;
}

const String _deniedMessage =
    'Location permission denied. Keeping Ankara center active.';

/// Retrieves the user's live coordinates on Flutter Web via
/// `navigator.geolocation.getCurrentPosition(success, error, {enableHighAccuracy: true, timeout: 6000})`.
///
/// The browser API is invoked synchronously (before any `await`) so that, when this
/// function is called directly from a tap handler, the request runs inside the user
/// gesture and the browser permission prompt is reliably shown.
Future<UserLocationOutcome> detectCurrentUserLocation() {
  final completer = Completer<UserLocationOutcome>();

  try {
    final navigatorAny = globalContext['navigator'];
    if (navigatorAny == null || !navigatorAny.isA<JSObject>()) {
      return Future.value(
        const UserLocationOutcome.ankaraFallback(
          message:
              'Browser geolocation is unavailable. Keeping Ankara center active.',
        ),
      );
    }

    final navigatorObj = navigatorAny as JSObject;
    final geoAny =
        navigatorObj.has('geolocation') ? navigatorObj['geolocation'] : null;
    if (geoAny == null || !geoAny.isA<JSObject>()) {
      return Future.value(
        const UserLocationOutcome.ankaraFallback(
          message:
              'Geolocation is not supported by this browser. Keeping Ankara center active.',
        ),
      );
    }

    final geolocation = _JSGeolocation._(geoAny as JSObject);

    final options = JSObject()
      ..['enableHighAccuracy'] = true.toJS
      ..['timeout'] = 6000.toJS
      ..['maximumAge'] = 60000.toJS;

    final onSuccess = ((_JSGeolocationPosition position) {
      if (completer.isCompleted) return;
      final coords = position.coords;
      completer.complete(
        UserLocationOutcome(
          lat: coords.latitude,
          lng: coords.longitude,
          isLiveLocation: true,
          accuracyMeters: coords.accuracy,
        ),
      );
    }).toJS;

    final onError = ((_JSGeolocationPositionError error) {
      if (completer.isCompleted) return;
      completer.complete(
        switch (error.code) {
          1 => const UserLocationOutcome.ankaraFallback(
              permissionDenied: true,
              message: _deniedMessage,
            ),
          2 => const UserLocationOutcome.ankaraFallback(
              message:
                  'Your position is currently unavailable. Keeping Ankara center active.',
            ),
          3 => const UserLocationOutcome.ankaraFallback(
              message:
                  'Location request timed out. Keeping Ankara center active.',
            ),
          _ => const UserLocationOutcome.ankaraFallback(),
        },
      );
    }).toJS;

    // Called synchronously inside the user's click so the permission prompt appears.
    geolocation.getCurrentPosition(onSuccess, onError, options);
  } catch (_) {
    if (!completer.isCompleted) {
      completer.complete(
        const UserLocationOutcome.ankaraFallback(
          message:
              'Unable to access browser geolocation. Keeping Ankara center active.',
        ),
      );
    }
  }

  return completer.future.timeout(
    const Duration(seconds: 6),
    onTimeout: () => const UserLocationOutcome.ankaraFallback(
      message: 'Location request timed out. Keeping Ankara center active.',
    ),
  );
}
