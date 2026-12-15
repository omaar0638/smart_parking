import 'dart:js_interop';
import 'dart:js_interop_unsafe';

final Map<String, String> _webFallbackStore = <String, String>{};

JSObject? _tryGetLocalStorage() {
  try {
    if (!globalContext.has('localStorage')) {
      return null;
    }
    final storage = globalContext['localStorage'];
    if (storage == null || !storage.isA<JSObject>()) {
      return null;
    }
    return storage as JSObject;
  } catch (_) {
    return null;
  }
}

/// Reads a persisted string value from browser `localStorage` when available.
String? readLocalValue(String key) {
  try {
    final storage = _tryGetLocalStorage();
    if (storage != null) {
      final result = storage.callMethod<JSAny?>('getItem'.toJS, key.toJS);
      if (result != null && result.isA<JSString>()) {
        return (result as JSString).toDart;
      }
      return null;
    }
  } catch (_) {
    // Fall back to in-memory cache when storage is restricted.
  }
  return _webFallbackStore[key];
}

/// Writes a string value to browser `localStorage` when available.
void writeLocalValue(String key, String value) {
  _webFallbackStore[key] = value;
  try {
    final storage = _tryGetLocalStorage();
    storage?.callMethod<JSAny?>('setItem'.toJS, key.toJS, value.toJS);
  } catch (_) {
    // Ignore storage quota or private-mode exceptions safely.
  }
}

/// Removes a persisted string value from browser `localStorage` when available.
void removeLocalValue(String key) {
  _webFallbackStore.remove(key);
  try {
    final storage = _tryGetLocalStorage();
    storage?.callMethod<JSAny?>('removeItem'.toJS, key.toJS);
  } catch (_) {
    // Ignore storage exceptions safely.
  }
}
