final Map<String, String> _memoryKvStore = <String, String>{};

/// Reads a persisted string value from in-memory fallback storage.
String? readLocalValue(String key) => _memoryKvStore[key];

/// Writes a string value to in-memory fallback storage.
void writeLocalValue(String key, String value) {
  _memoryKvStore[key] = value;
}

/// Removes a persisted value from in-memory fallback storage.
void removeLocalValue(String key) {
  _memoryKvStore.remove(key);
}
