import 'package:flutter/foundation.dart';

/// Minimal logging contract for [MapLayerService].
///
/// The package must not depend on app-specific loggers, so consumers pass
/// an adapter (e.g. wrapping `AppLogger`) or use one of the built-ins.
abstract interface class MapLogger {
  void info(String message);
  void warning(String message);
}

/// Drops all logs. Useful for tests.
class NoopMapLogger implements MapLogger {
  const NoopMapLogger();

  @override
  void info(String message) {}

  @override
  void warning(String message) {}
}

/// Prints via `debugPrint`. Default for examples / apps without a logger.
class DebugMapLogger implements MapLogger {
  const DebugMapLogger();

  @override
  void info(String message) => debugPrint('[map] $message');

  @override
  void warning(String message) => debugPrint('[map][warn] $message');
}
