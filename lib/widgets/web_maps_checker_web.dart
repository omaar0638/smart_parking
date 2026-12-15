import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// Safely checks whether `window.google.maps.Map` is loaded on Flutter Web before
/// mounting [GoogleMap], preventing `TypeError: Cannot read properties of
/// undefined (reading 'maps')`.
bool isWebGoogleMapsLoaded() {
  try {
    if (!globalContext.has('google')) {
      return false;
    }
    final google = globalContext['google'];
    if (google == null || !google.isA<JSObject>()) {
      return false;
    }

    final googleObj = google as JSObject;
    if (!googleObj.has('maps')) {
      return false;
    }
    final maps = googleObj['maps'];
    if (maps == null || !maps.isA<JSObject>()) {
      return false;
    }

    final mapsObj = maps as JSObject;
    return mapsObj.has('Map');
  } catch (_) {
    return false;
  }
}
