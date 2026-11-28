import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../commands/map_commands.dart';
import '../layers/layer_catalog.dart';
import '../layers/layer_definition.dart';
import '../layers/map_layer_service.dart';
import '../logging/map_logger.dart';
import '../models/map_point.dart';
import '../models/screen_config.dart';
import '../state/map_view_state.dart';

/// Owns one map screen's plumbing: catalog-scoped layers, camera intent and
/// camera state, plus per-layer visibility and opacity.
///
/// Construct one per live map. The controller is a [ChangeNotifier], so a
/// screen can render a layer panel with `ListenableBuilder` and never touch
/// the native controller or the command stream directly.
///
/// ```dart
/// final map = MapForgeController(catalog: catalog, screen: 'school');
/// MapForgeView(controller: map, onTap: (result) => ...);
/// ```
class MapForgeController extends ChangeNotifier {
  MapForgeController({
    required LayerCatalog catalog,
    this.screen,
    MapLogger logger = const NoopMapLogger(),
    MapViewState? initialState,
  }) : _catalog = catalog,
       _logger = logger,
       _service = MapLayerService(catalog, logger),
       _homeState = initialState ?? const MapViewState(),
       _state = initialState ?? const MapViewState(),
       _hasExplicitInitialState = initialState != null;

  final LayerCatalog _catalog;
  final bool _hasExplicitInitialState;

  /// Screen name this controller scopes to, or null for the whole catalog.
  final String? screen;
  final MapLogger _logger;
  final MapLayerService _service;

  final StreamController<MapCommand> _commands =
      StreamController<MapCommand>.broadcast();

  MapLibreMapController? _native;
  ScreenConfig? _config;
  List<LayerDefinition> _definitions = const [];

  MapViewState _state;
  MapViewState _homeState;

  final Map<String, bool> _visible = {};
  final Map<String, double> _opacity = {};
  final Set<String> _loaded = {};
  final Map<String, Object> _failures = {};
  Object? _lastError;

  Future<void>? _loading;
  bool _disposed = false;
  bool _followingUser = false;

  /// Camera snapshot kept in sync with the native map.
  MapViewState get state => _state;

  /// True while the camera follows the device's current location.
  bool get isFollowingUser => _followingUser;

  /// Camera to return to on [resetCamera].
  MapViewState get homeState => _homeState;

  /// Resolved screen config, when the catalog declares one.
  ScreenConfig? get config => _config;

  /// Definitions visible to this screen, in catalog order (bottom-to-top).
  List<LayerDefinition> get layers => _definitions;

  /// Layer ids that failed to apply, with their cause.
  Map<String, Object> get failures => Map.unmodifiable(_failures);

  /// Most recent async failure (toggle, opacity, attach), or null.
  Object? get lastError => _lastError;

  bool get isAttached => _native != null;

  /// The underlying service, for advanced screens that resolve taps or
  /// register runtime layers directly.
  MapLayerService get layerService => _service;

  double get minZoom => _config?.minZoom ?? 4.0;
  double get maxZoom => _config?.maxZoom ?? 22.0;

  /// Camera intents consumed by `MapForgeView` / `MapView`.
  Stream<MapCommand> get commands => _commands.stream;

  /// Definitions in one catalog group, in draw order.
  List<LayerDefinition> layersFor({String? group}) => [
    for (final def in _definitions)
      if (group == null || def.group == group) def,
  ];

  bool isVisible(String layerId) {
    final def = _definitionFor(layerId);
    return _visible[layerId] ?? def?.visible ?? false;
  }

  double? opacityOf(String layerId) {
    final def = _definitionFor(layerId);
    return _opacity[layerId] ?? _paintOpacity(def);
  }

  Object? failureFor(String layerId) => _failures[layerId];

  LayerDefinition? _definitionFor(String layerId) {
    for (final def in _definitions) {
      if (def.id == layerId) return def;
    }
    return null;
  }

  /// Unbinds from the native map. Layers already on the map are left
  /// untouched; a later [attach] re-ensures them. Called by `MapForgeView`
  /// when its controller is swapped or the view goes away.
  void detach() {
    _native = null;
  }

  /// Loads the catalog once, resolves this screen's config, and seeds
  /// visibility/opacity state. Safe to call repeatedly.
  Future<void> load() {
    final existing = _loading;
    if (existing != null) return existing;
    final future = _load();
    _loading = future.whenComplete(() => _loading = null);
    return _loading!;
  }

  Future<void> _load() async {
    ScreenConfig? config;
    final screenName = screen;
    final catalog = _catalog;
    if (screenName != null && catalog is ScreenCatalog) {
      config = await (catalog as ScreenCatalog).screen(screenName);
    }
    final all = await catalog.load();
    _config = config;
    if (config != null) {
      // The screen camera becomes the home target, but an explicit initialState
      // supplied by the caller always wins for the live camera.
      _homeState = config.camera;
      if (!_hasExplicitInitialState) _state = config.camera;
    }
    _definitions = [
      for (final def in all)
        if (config == null || config.includesFeature(def.feature)) def,
    ];
    for (final def in _definitions) {
      _visible.putIfAbsent(def.id, () => def.visible);
      final opacity = _paintOpacity(def);
      if (opacity != null) _opacity.putIfAbsent(def.id, () => opacity);
    }
    _notify();
  }

  /// Binds to the native controller and loads this screen's layers: every
  /// eager definition plus the groups named in the screen config. Per-layer
  /// failures are recorded in [failures] and never abort their siblings.
  Future<void> attach(MapLibreMapController native) async {
    _native = native;
    await load();
    final config = _config;
    final toLoad = [
      for (final def in _definitions)
        if (def.eager || (config != null && config.loadsGroup(def.group))) def,
    ];
    if (toLoad.isEmpty) {
      _notify();
      return;
    }
    final result = await _service.ensureDefinitions(native, toLoad);
    _loaded.addAll(result.applied);
    _failures
      ..clear()
      ..addAll(result.errors);
    for (final def in toLoad) {
      // A style reload re-runs attach: keep the user's toggles rather than
      // resetting every layer to its catalog default.
      _visible.putIfAbsent(def.id, () => def.visible);
      final visible = _visible[def.id]!;
      if (!visible && result.applied.contains(def.id)) {
        await _service.setVisible(native, def.id, false);
      }
    }
    _notify();
  }

  /// Loads one additional catalog group (lazy overlays) for this screen.
  Future<MapLayersResult?> ensureGroup(String group) async {
    final native = _native;
    if (native == null) return null;
    await load();
    final defs = [
      for (final def in _definitions)
        if (def.group == group) def,
    ];
    final result = await _service.ensureDefinitions(native, defs);
    _loaded.addAll(result.applied);
    _failures.addAll(result.errors);
    for (final def in defs) {
      _visible.putIfAbsent(def.id, () => def.visible);
    }
    _notify();
    return result;
  }

  /// Shows or hides one layer. Showing heals a layer lost to a style reload;
  /// hiding a layer that was never loaded is a no-op.
  Future<void> setLayerVisible(String layerId, bool visible) async {
    final def = _definitionFor(layerId);
    if (def == null) {
      _failures[layerId] = 'Unknown layer "$layerId" for this screen';
      _notify();
      return;
    }
    _visible[layerId] = visible;
    _notify();

    final native = _native;
    if (native == null) return;
    try {
      if (visible) {
        // A layer lost to a style reload is no longer native, so check before
        // toggling: only rebuild when it is actually missing.
        var present = false;
        try {
          present = (await native.getLayerIds()).contains(layerId);
        } catch (_) {
          // Unreadable layer list: treat as missing and rebuild.
        }
        if (present) {
          await _service.setVisible(native, layerId, true);
        } else {
          await _service.activateLayer(
            native,
            def.copyWith(visible: true),
            visible: true,
          );
          _loaded.add(layerId);
          // The layer is added with its catalog paint; re-apply a slider value
          // chosen while it was still lazy so the map matches the panel.
          final opacity = _opacity[layerId];
          if (opacity != null && opacity != _paintOpacity(def)) {
            await _service.updateOpacity(native, def, opacity, visible: true);
          }
        }
      } else if (_loaded.contains(layerId)) {
        await _service.setVisible(native, layerId, false);
      }
      _failures.remove(layerId);
    } catch (e) {
      _lastError = e;
      _failures[layerId] = e;
      _logger.warning('Toggle failed for $layerId: $e');
      _notify();
    }
  }

  /// Applies an opacity (clamped to 0..1) through the paint setters, without
  /// re-adding the layer. Kinds without an opacity channel are ignored.
  Future<void> setLayerOpacity(String layerId, double opacity) async {
    final def = _definitionFor(layerId);
    if (def == null) {
      _failures[layerId] = 'Unknown layer "$layerId" for this screen';
      _notify();
      return;
    }
    if (!def.supportsOpacity) return;
    final value = opacity.clamp(0.0, 1.0);
    _opacity[layerId] = value;
    _notify();

    final native = _native;
    if (native == null || !_loaded.contains(layerId)) return;
    try {
      await _service.updateOpacity(
        native,
        def,
        value,
        visible: isVisible(layerId),
      );
      _failures.remove(layerId);
    } catch (e) {
      _lastError = e;
      _failures[layerId] = e;
      _logger.warning('Opacity update failed for $layerId: $e');
      _notify();
    }
  }

  /// Replaces one definition and repaints it (colour, width, size) without
  /// removing the layer. Build [updated] with [LayerDefinition.copyWith].
  ///
  /// A live opacity chosen with [setLayerOpacity] is preserved unless
  /// [updated] explicitly changes the paint opacity; use [setLayerOpacity]
  /// for opacity-only changes.
  Future<void> updateLayer(LayerDefinition updated) async {
    final current = _definitionFor(updated.id);
    if (current == null) return;

    final nextPaint = _paintOpacity(updated);
    final currentPaint = _paintOpacity(current);
    if (nextPaint != null && nextPaint != currentPaint) {
      _opacity[updated.id] = nextPaint;
    } else {
      final stored = _opacity[updated.id];
      if (stored != null) {
        updated = MapLayerService.withOpacity(updated, stored);
      }
    }

    _definitions = [
      for (final def in _definitions)
        if (def.id == updated.id) updated else def,
    ];
    _notify();

    final native = _native;
    if (native == null || !_loaded.contains(updated.id)) return;
    try {
      await _service.updateLayer(
        native,
        current,
        updated,
        visible: isVisible(updated.id),
      );
      _failures.remove(updated.id);
    } catch (e) {
      _lastError = e;
      _failures[updated.id] = e;
      _logger.warning('Paint update failed for ${updated.id}: $e');
      _notify();
    }
  }

  /// Registers app-created layers for tap ordering above catalog layers.
  void registerRuntimeLayers(Iterable<LayerDefinition> defs) {
    _service.registerRuntimeLayers(defs);
    _notify();
  }

  /// Adds or heals one app-created layer (source + layer) and registers it
  /// for tap resolution. Safe to call again with updated paint.
  Future<void> ensureRuntimeLayer(
    LayerDefinition def, {
    bool visible = true,
  }) async {
    final native = _native;
    if (native == null) return;
    await _service.ensureLayer(native, def);
    await _service.setVisible(native, def.id, visible);
    _service.registerRuntimeLayers([def]);
    _notify();
  }

  /// Sets the visibility of a runtime layer that [ensureRuntimeLayer] added.
  Future<void> setRuntimeLayerVisible(String layerId, bool visible) async {
    final native = _native;
    if (native == null) return;
    await _service.setVisible(native, layerId, visible);
  }

  /// Replaces the paint of a runtime layer that [ensureRuntimeLayer] added.
  Future<void> updateRuntimeLayer(LayerDefinition definition) async {
    final native = _native;
    if (native == null) return;
    await _service.updateLayer(native, definition, definition, visible: true);
    _service.registerRuntimeLayers([definition]);
    _notify();
  }

  /// Replaces the data of an existing GeoJSON source in place.
  Future<void> updateSourceData(
    String sourceId,
    Map<String, dynamic> data,
  ) async {
    final native = _native;
    if (native == null) return;
    await _service.updateSourceData(native, sourceId, data);
  }

  void clearRuntimeLayers() {
    _service.clearRuntimeLayers();
    _notify();
  }

  /// Glides to [target] at [zoom], preserving tilt/bearing unless overridden.
  void animateTo({
    required MapPoint target,
    required double zoom,
    double? tilt,
    double? bearing,
  }) {
    _emit(AnimateTo(target: target, zoom: zoom, tilt: tilt, bearing: bearing));
  }

  /// Jumps to [target] without animation.
  void moveTo(MapPoint target) => _emit(MoveTo(target: target));

  /// Absolute camera control for zoom/tilt/rotate buttons; null keeps the
  /// live value.
  void control({double? zoom, double? tilt, double? bearing}) {
    _emit(ControlChanges(zoom: zoom, tilt: tilt, bearing: bearing));
  }

  /// Returns the camera to [homeState] (or [state] when omitted).
  void resetCamera([MapViewState? state]) {
    _emit(ResetCamera(mapViewState: state ?? _homeState));
  }

  /// Starts or stops following the device's current location.
  ///
  /// The host app must hold location permission first; MapForge never
  /// prompts. Enabling focuses the camera on the last known fix (zoom 15
  /// unless already closer) and keeps recentering as new fixes arrive;
  /// disabling stops tracking. Repeated `enabled: true` calls re-center.
  void setUserTracking({required bool enabled}) {
    _emit(TrackUserLocation(enabled: enabled));
    if (_followingUser == enabled) return;
    _followingUser = enabled;
    _notify();
  }

  /// Called by the view on every camera-idle event.
  void cameraChanged(MapViewState next) {
    if (next == _state) return;
    _state = next;
    _notify();
  }

  void _emit(MapCommand command) {
    if (_disposed) return;
    _commands.add(command);
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  static double? _paintOpacity(LayerDefinition? def) {
    if (def == null) return null;
    return switch (def.kind) {
      LayerKind.raster => def.rasterOpacity,
      LayerKind.line => def.lineOpacity,
      LayerKind.circle => def.circleOpacity,
      LayerKind.symbol => def.textOpacity,
      LayerKind.fill => def.fillOpacity,
      LayerKind.fillExtrusion => def.fillExtrusionOpacity,
      LayerKind.colorRelief => def.colorReliefOpacity,
      LayerKind.background => def.backgroundOpacity,
      LayerKind.heatmap => def.heatmapOpacity,
      LayerKind.hillshade => null,
    };
  }

  @override
  void dispose() {
    _disposed = true;
    _commands.close();
    _service.dispose();
    super.dispose();
  }
}
