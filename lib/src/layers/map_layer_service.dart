import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../logging/map_logger.dart';
import '../models/map_point.dart';
import '../models/selected_feature.dart';
import 'layer_catalog.dart';
import 'layer_definition.dart';

/// Owns map layer setup: loads a [LayerCatalog], adds missing sources/layers
/// in catalog order with explicit z-order, and isolates per-layer failures.
///
/// All mutating operations are serialized through an internal gate: native
/// add/remove calls are check-then-act, so concurrent ensures (e.g. a toggle
/// racing style setup) would otherwise interleave between the existence
/// check and the add and fail with "already exists". As defense in depth,
/// already-exists races are also swallowed where the end state is correct.
///
/// Construct directly — the package intentionally has no DI annotations, so
/// any app (get_it, riverpod, manual) can wire `MapLayerService(catalog, logger)`.
class MapLayerService {
  MapLayerService(this._catalog, [this._logger = const NoopMapLogger()]);

  final LayerCatalog _catalog;
  final MapLogger _logger;

  /// Runtime layer definitions (created by the owning app, not the catalog),
  /// keyed by id. Insertion order is bottom-to-top.
  final Map<String, LayerDefinition> _runtimeLayers = {};
  final List<String> _runtimeLayerOrder = [];

  /// Serial gate for every mutating operation. Errors never break the chain.
  Future<void> _gate = Future.value();

  Future<T> _serialize<T>(Future<T> Function() operation) {
    final result = _gate.then((_) => operation());
    _gate = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  /// Matches native "already there" failures (wording varies by platform).
  static bool _isAlreadyExists(Object e) {
    final message = e.toString().toLowerCase();
    return message.contains('already exists') ||
        message.contains('already added') ||
        message.contains('duplicate');
  }

  /// Adds every `eager` layer definition. When [feature] is provided, only
  /// that feature's definitions load — otherwise every feature's eager
  /// layers load together.
  Future<MapLayersResult> ensureEagerLayers(
    MapLibreMapController controller, {
    String? feature,
  }) {
    return _serialize(() async {
      final defs = (await _catalog.load())
          .where((d) => d.eager && (feature == null || d.feature == feature))
          .toList();
      return _ensureAll(controller, defs);
    });
  }

  /// Adds one catalog group (e.g. `overlays`). Already-present layers are
  /// skipped, so toggles can safely re-invoke this. When [feature] is
  /// provided, only that feature's group members load.
  Future<MapLayersResult> ensureGroup(
    MapLibreMapController controller,
    String group, {
    String? feature,
  }) {
    return _serialize(() async {
      final defs = (await _catalog.load())
          .where(
            (d) =>
                d.group == group && (feature == null || d.feature == feature),
          )
          .toList();
      return _ensureAll(controller, defs);
    });
  }

  /// Toggles a layer's runtime visibility without touching its source.
  /// Serialized with the other mutations so a toggle cannot interleave with
  /// an in-flight ensure or opacity repaint of the same layer.
  Future<void> setVisible(
    MapLibreMapController controller,
    String layerId,
    bool visible,
  ) {
    return _serialize(() => controller.setLayerVisibility(layerId, visible));
  }

  /// Replaces the data of an existing GeoJSON source without removing its
  /// layers, so runtime overlays (offices, marker, area) update in place.
  Future<void> updateSourceData(
    MapLibreMapController controller,
    String sourceId,
    Map<String, dynamic> data,
  ) {
    return _serialize(() => controller.setGeoJsonSource(sourceId, data));
  }

  /// Registers layer definitions the owning app creates at runtime (e.g.
  /// offices fetched from an API), so tap resolution can order and label
  /// them. Registration is idempotent by id and keeps the original position,
  /// while the latest definition wins for label/tappable data.
  ///
  /// Register in bottom-to-top order: runtime layers are tapped before
  /// catalog layers because they render on top of them.
  void registerRuntimeLayers(Iterable<LayerDefinition> defs) {
    for (final def in defs) {
      if (!_runtimeLayers.containsKey(def.id)) {
        _runtimeLayerOrder.add(def.id);
      }
      _runtimeLayers[def.id] = def;
    }
  }

  /// Forgets one runtime layer. Safe when the id is unknown.
  void unregisterRuntimeLayer(String id) {
    _runtimeLayers.remove(id);
    _runtimeLayerOrder.remove(id);
  }

  /// Forgets every runtime layer (ids, labels, tap order). Call when the
  /// owning screen goes away so a long-lived service cannot leak runtime
  /// layers into another screen's tap resolution.
  void clearRuntimeLayers() {
    _runtimeLayers.clear();
    _runtimeLayerOrder.clear();
  }

  /// Releases per-screen state. The service holds no native resources; the
  /// owning app remains responsible for removing layers from the map.
  void dispose() {
    clearRuntimeLayers();
  }

  /// Tappable layers in hit-test order: top-first, i.e. the reverse of the
  /// declared stack. Runtime layers come first (they render above the
  /// catalog), followed by catalog layers, each group bottom-to-top order
  /// reversed.
  Future<List<LayerDefinition>> tappableLayers() async {
    final catalog = (await _catalog.load()).where((d) => d.tappable).toList();
    return [
      for (final id in _runtimeLayerOrder.reversed)
        if (_runtimeLayers[id]!.tappable) _runtimeLayers[id]!,
      for (final def in catalog.reversed) def,
    ];
  }

  /// Resolves the topmost tappable, rendered feature inside [rect], or null.
  ///
  /// Layers are queried one at a time: `queryRenderedFeaturesInRect` returns
  /// plain GeoJSON features with no layer id, so a combined query could not
  /// be attributed. Hidden layers return no features natively, so visibility
  /// needs no special handling here. A failed query (e.g. an unencodable
  /// feature on iOS) falls through to the next layer instead of dropping the
  /// tap.
  Future<SelectedFeature?> featureAt(
    MapLibreMapController controller, {
    required MapPoint point,
    required Rect rect,
  }) async {
    final candidates = await tappableLayers();
    if (candidates.isEmpty) return null;

    Set<String>? present;
    try {
      present = (await controller.getLayerIds()).cast<String>().toSet();
    } catch (_) {
      present = null;
    }

    for (final def in candidates) {
      if (present != null && !present.contains(def.id)) continue;
      try {
        final features = await controller.queryRenderedFeaturesInRect(rect, [
          def.id,
        ], null);
        if (features.isEmpty) continue;
        final feature = features.first;
        if (feature is! Map) continue;
        return SelectedFeature(
          layerId: def.id,
          layerLabel: def.label,
          featureId: feature['id'],
          point: point,
          properties: _typedProperties(feature['properties']),
        );
      } catch (_) {
        // Layer absent or feature unencodable: try the next one.
      }
    }
    return null;
  }

  /// Copies GeoJSON properties while preserving their JSON types, so numeric
  /// and boolean attributes reach the screen without re-parsing.
  Map<String, Object?> _typedProperties(dynamic raw) {
    if (raw is! Map) return const {};
    return {
      for (final entry in raw.entries)
        if (entry.value != null) '${entry.key}': entry.value,
    };
  }

  /// Ensures exactly one definition exists natively (source + layer + images
  /// + initial visibility). Used by toggles to heal layers lost to style
  /// reloads or failed repaints before flipping visibility — without it, a
  /// toggle on a missing layer would silently do nothing.
  Future<void> ensureLayer(
    MapLibreMapController controller,
    LayerDefinition def,
  ) {
    return _serialize(() => _ensureOne(controller, def));
  }

  /// Turns one layer ON through a guaranteed end state: ensures its source,
  /// removes any half-built previous incarnation, adds the layer fresh, then
  /// sets the requested visibility. A plain visibility call cannot resurrect
  /// a missing or poisoned layer, which is why toggles must go through here
  /// instead of calling [setVisible] directly.
  Future<void> activateLayer(
    MapLibreMapController controller,
    LayerDefinition def, {
    required bool visible,
  }) {
    return _serialize(() async {
      final source = def.source;
      if (source != null) {
        final sources = await controller.getSourceIds();
        if (!sources.contains(def.sourceId)) {
          await controller.addSource(
            def.sourceId,
            await _sourceProperties(source),
          );
        }
      }
      await _ensureImages(controller, def);
      await _removeLayerIfPresent(controller, def.id);
      await _addLayer(controller, def);
      await controller.setLayerVisibility(def.id, visible);
    });
  }

  /// Fully refreshes one layer's data: rebuilds every present layer sharing
  /// its source, drops and re-adds the source itself (forcing a refetch for
  /// failed downloads), then rebuilds the dependents with their previous
  /// visibility. Used by the retry path when re-adding layers is not enough
  /// because the underlying data never arrived.
  Future<void> refreshLayerData(
    MapLibreMapController controller,
    LayerDefinition def, {
    required Map<String, bool> visibility,
  }) {
    return _serialize(() async {
      final siblings = (await _catalog.load())
          .where((d) => d.sourceId == def.sourceId)
          .toList();
      final present = await controller.getLayerIds();
      for (final sibling in siblings) {
        if (present.contains(sibling.id)) {
          await _removeLayerIfPresent(controller, sibling.id);
        }
      }
      final source = def.source;
      if (source != null) {
        try {
          await controller.removeSource(def.sourceId);
        } catch (e) {
          _logger.info('Source ${def.sourceId} already removed: $e');
        }
        await controller.addSource(
          def.sourceId,
          await _sourceProperties(source),
        );
      }
      for (final sibling in siblings) {
        if (!present.contains(sibling.id)) continue;
        await _ensureImages(controller, sibling);
        await _addLayer(controller, sibling);
        final visible = visibility[sibling.id] ?? sibling.visible;
        if (!visible) {
          await controller.setLayerVisibility(sibling.id, false);
        }
      }
    });
  }

  /// Removes a layer when present; a missing layer is already the desired
  /// end state, so its error is swallowed with a log.
  Future<void> _removeLayerIfPresent(
    MapLibreMapController controller,
    String layerId,
  ) async {
    final layers = await controller.getLayerIds();
    if (!layers.contains(layerId)) return;
    try {
      await controller.removeLayer(layerId);
    } catch (e) {
      _logger.info('Layer $layerId already removed: $e');
    }
  }

  /// Applies a new opacity to an already-added layer through the paint
  /// setters (no remove/re-add, so no flicker and no lost feature state).
  /// [visible] restores the pre-update visibility afterwards. Hillshade has
  /// no opacity channel — use [updateExaggeration] for it.
  Future<void> updateOpacity(
    MapLibreMapController controller,
    LayerDefinition def,
    double opacity, {
    bool visible = true,
  }) {
    return updateOpacityFor(
      controller,
      def,
      opacity.clamp(0.0, 1.0),
      visible: visible,
    );
  }

  /// Ensures an explicit list of definitions, in order. Used by
  /// [MapForgeController] to load exactly one screen's layers.
  Future<MapLayersResult> ensureDefinitions(
    MapLibreMapController controller,
    List<LayerDefinition> defs,
  ) {
    return _serialize(() => _ensureAll(controller, defs));
  }

  /// Applies [defs] in order, collecting per-layer outcomes. One layer's
  /// failure is recorded in [MapLayersResult.failed] and never aborts its
  /// siblings, so a single offline tile host cannot take down the whole map.
  Future<MapLayersResult> _ensureAll(
    MapLibreMapController controller,
    List<LayerDefinition> defs,
  ) async {
    final applied = <String>[];
    final failed = <String>[];
    final errors = <String, Object>{};
    for (final def in defs) {
      try {
        await _ensureOne(controller, def);
        applied.add(def.id);
      } catch (e) {
        _logger.warning('Skipping map layer ${def.id}: $e');
        failed.add(def.id);
        errors[def.id] = e;
      }
    }
    return MapLayersResult(applied: applied, failed: failed, errors: errors);
  }

  /// Ensures a single definition end to end: adds the source unless present,
  /// registers bundled icon assets, adds the layer unless present, then
  /// applies the catalog's initial visibility. Already-exists races lost to
  /// a concurrent ensure are swallowed because the end state is correct.
  Future<void> _ensureOne(
    MapLibreMapController controller,
    LayerDefinition def,
  ) async {
    final source = def.source;
    if (source != null) {
      final sources = await controller.getSourceIds();
      if (!sources.contains(def.sourceId)) {
        try {
          await controller.addSource(
            def.sourceId,
            await _sourceProperties(source),
          );
        } catch (e) {
          if (!_isAlreadyExists(e)) rethrow;
          _logger.info('Source ${def.sourceId} already exists');
        }
      }
    }
    await _ensureImages(controller, def);
    final layers = await controller.getLayerIds();
    if (layers.contains(def.id)) return;
    try {
      await _addLayer(controller, def);
    } catch (e) {
      if (!_isAlreadyExists(e)) rethrow;
      _logger.info('Layer ${def.id} already exists');
    }
    if (!def.visible) {
      await controller.setLayerVisibility(def.id, false);
    }
  }

  /// Dispatches on [LayerDefinition.kind] to the matching typed
  /// controller add-method, forwarding zoom bounds, source-layer selector,
  /// and explicit z-order ([LayerDefinition.belowLayerId]).
  Future<void> _addLayer(
    MapLibreMapController controller,
    LayerDefinition def,
  ) async {
    switch (def.kind) {
      case LayerKind.raster:
        await controller.addRasterLayer(
          def.sourceId,
          def.id,
          _rasterProperties(def),
          belowLayerId: def.belowLayerId,
          minzoom: def.minzoom,
          maxzoom: def.maxzoom,
        );
      case LayerKind.line:
        await controller.addLayer(
          def.sourceId,
          def.id,
          _lineProperties(def),
          sourceLayer: def.sourceLayer,
          belowLayerId: def.belowLayerId,
          minzoom: def.minzoom,
          maxzoom: def.maxzoom,
          enableInteraction: def.tappable,
        );
      case LayerKind.circle:
        await controller.addCircleLayer(
          def.sourceId,
          def.id,
          _circleProperties(def),
          belowLayerId: def.belowLayerId,
          minzoom: def.minzoom,
          maxzoom: def.maxzoom,
          enableInteraction: def.tappable,
        );
      case LayerKind.symbol:
        await controller.addSymbolLayer(
          def.sourceId,
          def.id,
          _symbolProperties(def),
          sourceLayer: def.sourceLayer,
          belowLayerId: def.belowLayerId,
          minzoom: def.minzoom,
          maxzoom: def.maxzoom,
          enableInteraction: def.tappable,
        );
      case LayerKind.fill:
        await controller.addFillLayer(
          def.sourceId,
          def.id,
          _fillProperties(def),
          sourceLayer: def.sourceLayer,
          belowLayerId: def.belowLayerId,
          minzoom: def.minzoom,
          maxzoom: def.maxzoom,
          enableInteraction: def.tappable,
        );
      case LayerKind.fillExtrusion:
        await controller.addFillExtrusionLayer(
          def.sourceId,
          def.id,
          _fillExtrusionProperties(def),
          sourceLayer: def.sourceLayer,
          belowLayerId: def.belowLayerId,
          minzoom: def.minzoom,
          maxzoom: def.maxzoom,
          enableInteraction: def.tappable,
        );
      case LayerKind.hillshade:
        await controller.addHillshadeLayer(
          def.sourceId,
          def.id,
          _hillshadeProperties(def),
          belowLayerId: def.belowLayerId,
          minzoom: def.minzoom,
          maxzoom: def.maxzoom,
        );
      case LayerKind.colorRelief:
        await controller.addColorReliefLayer(
          def.sourceId,
          def.id,
          _colorReliefProperties(def),
          belowLayerId: def.belowLayerId,
          minzoom: def.minzoom,
          maxzoom: def.maxzoom,
        );
      case LayerKind.background:
        await controller.addBackgroundLayer(
          def.id,
          _backgroundProperties(def),
          belowLayerId: def.belowLayerId,
          minzoom: def.minzoom,
          maxzoom: def.maxzoom,
        );
      case LayerKind.heatmap:
        await controller.addHeatmapLayer(
          def.sourceId,
          def.id,
          _heatmapProperties(def),
          sourceLayer: def.sourceLayer,
          belowLayerId: def.belowLayerId,
          minzoom: def.minzoom,
          maxzoom: def.maxzoom,
        );
    }
  }

  /// Typed paint properties for one definition. Shared by the add path and by
  /// [updateLayer], so a runtime paint change uses exactly the same mapping as
  /// the initial add.
  LayerProperties _layerProperties(LayerDefinition def) => switch (def.kind) {
    LayerKind.raster => _rasterProperties(def),
    LayerKind.line => _lineProperties(def),
    LayerKind.circle => _circleProperties(def),
    LayerKind.symbol => _symbolProperties(def),
    LayerKind.fill => _fillProperties(def),
    LayerKind.fillExtrusion => _fillExtrusionProperties(def),
    LayerKind.hillshade => _hillshadeProperties(def),
    LayerKind.colorRelief => _colorReliefProperties(def),
    LayerKind.background => _backgroundProperties(def),
    LayerKind.heatmap => _heatmapProperties(def),
  };

  RasterLayerProperties _rasterProperties(LayerDefinition def) =>
      RasterLayerProperties(rasterOpacity: def.rasterOpacity ?? 1.0);

  LineLayerProperties _lineProperties(LayerDefinition def) =>
      LineLayerProperties(
        lineColor: def.lineColor ?? '#000000',
        lineWidth: def.lineWidth ?? 2.0,
        lineOpacity: def.lineOpacity ?? 1.0,
      );

  CircleLayerProperties _circleProperties(LayerDefinition def) =>
      CircleLayerProperties(
        circleRadius: def.circleRadius ?? 4.0,
        circleColor: def.circleColor ?? '#ffffff',
        circleStrokeColor: def.circleStrokeColor ?? '#000000',
        circleStrokeWidth: def.circleStrokeWidth ?? 1.0,
        circleOpacity: def.circleOpacity ?? 1.0,
      );

  SymbolLayerProperties _symbolProperties(LayerDefinition def) =>
      SymbolLayerProperties(
        iconImage: def.iconImage,
        iconSize: def.iconSize ?? 1.0,
        iconOpacity: def.iconOpacity ?? 1.0,
        iconOffset: def.iconOffset,
        iconAnchor: def.iconAnchor,
        iconRotate: def.iconRotate,
        iconRotationAlignment: def.iconRotationAlignment,
        iconPitchAlignment: def.iconPitchAlignment,
        iconAllowOverlap: def.iconAllowOverlap,
        iconIgnorePlacement: def.iconIgnorePlacement,
        textField: def.textField,
        textSize: def.textSize ?? 12.0,
        textColor: def.textColor ?? '#000000',
        textOpacity: def.textOpacity ?? 1.0,
        textHaloColor: def.textHaloColor,
        textHaloWidth: def.textHaloWidth,
        textAnchor: def.textAnchor,
        textOffset: def.textOffset,
        textAllowOverlap: def.textAllowOverlap ?? true,
        textIgnorePlacement: def.textIgnorePlacement ?? true,
        textFont: def.textFont,
      );

  FillLayerProperties _fillProperties(LayerDefinition def) =>
      FillLayerProperties(
        fillColor: def.fillColor ?? '#000000',
        fillOpacity: def.fillOpacity ?? 0.5,
      );

  FillExtrusionLayerProperties _fillExtrusionProperties(LayerDefinition def) =>
      FillExtrusionLayerProperties(
        fillExtrusionColor: def.fillExtrusionColor ?? '#000000',
        fillExtrusionHeight: def.fillExtrusionHeight ?? 0.0,
        fillExtrusionBase: def.fillExtrusionBase ?? 0.0,
        fillExtrusionOpacity: def.fillExtrusionOpacity ?? 1.0,
      );

  HillshadeLayerProperties _hillshadeProperties(LayerDefinition def) =>
      HillshadeLayerProperties(
        hillshadeExaggeration: def.hillshadeExaggeration ?? 1.0,
        hillshadeShadowColor: def.hillshadeShadowColor,
        hillshadeHighlightColor: def.hillshadeHighlightColor,
        hillshadeAccentColor: def.hillshadeAccentColor,
      );

  ColorReliefLayerProperties _colorReliefProperties(LayerDefinition def) =>
      ColorReliefLayerProperties(
        colorReliefColor: def.colorReliefColor,
        colorReliefOpacity: def.colorReliefOpacity ?? 1.0,
      );

  BackgroundLayerProperties _backgroundProperties(LayerDefinition def) =>
      BackgroundLayerProperties(
        backgroundColor: def.backgroundColor ?? '#000000',
        backgroundOpacity: def.backgroundOpacity ?? 1.0,
      );

  HeatmapLayerProperties _heatmapProperties(LayerDefinition def) =>
      HeatmapLayerProperties(
        heatmapRadius: def.heatmapRadius ?? 30.0,
        heatmapWeight: def.heatmapWeight ?? 1.0,
        heatmapColor: def.heatmapColor,
        heatmapIntensity: def.heatmapIntensity ?? 1.0,
        heatmapOpacity: def.heatmapOpacity ?? 1.0,
      );

  /// Loads bundled icon assets referenced by [def] via `addImage`.
  /// Already-registered names are reported as success (duplicate-safe for
  /// concurrent ensures sharing one image).
  Future<void> _ensureImages(
    MapLibreMapController controller,
    LayerDefinition def,
  ) async {
    final asset = def.iconAsset;
    final name = def.iconImage;
    if (asset == null || name == null) return;
    try {
      final bytes = await rootBundle.load(asset);
      await controller.addImage(name, bytes.buffer.asUint8List());
    } catch (e) {
      if (!_isAlreadyExists(e)) rethrow;
      _logger.info('Image $name already registered');
    }
  }

  /// Converts a catalog [LayerSource] into the plugin's typed source
  /// properties. `background` layers never reach here (see [needsSource]).
  Future<SourceProperties> _sourceProperties(LayerSource source) async {
    return switch (source) {
      RasterTilesSource() => RasterSourceProperties(
        tiles: source.tiles,
        tileSize: source.tileSize,
        scheme: source.scheme,
        attribution: source.attribution,
      ),
      RasterDemSource() => RasterDemSourceProperties(
        tiles: source.tiles,
        encoding: source.encoding,
        tileSize: source.tileSize,
        maxzoom: source.maxzoom,
        attribution: source.attribution,
      ),
      VectorUrlSource() => VectorSourceProperties(url: source.url),
      GeoJsonSource() => GeojsonSourceProperties(data: source.data),
      GeoJsonAssetSource() => GeojsonSourceProperties(
        data: jsonDecode(await rootBundle.loadString(source.asset)),
      ),
    };
  }

  /// Returns [def] with [opacity] applied to its kind's opacity channel.
  /// Hillshade has no opacity channel and is returned unchanged.
  static LayerDefinition withOpacity(LayerDefinition def, double opacity) {
    final value = opacity.clamp(0.0, 1.0);
    return switch (def.kind) {
      LayerKind.raster => def.copyWith(rasterOpacity: value),
      LayerKind.line => def.copyWith(lineOpacity: value),
      LayerKind.circle => def.copyWith(circleOpacity: value),
      LayerKind.symbol => def.copyWith(textOpacity: value, iconOpacity: value),
      LayerKind.fill => def.copyWith(fillOpacity: value),
      LayerKind.fillExtrusion => def.copyWith(fillExtrusionOpacity: value),
      LayerKind.colorRelief => def.copyWith(colorReliefOpacity: value),
      LayerKind.background => def.copyWith(backgroundOpacity: value),
      LayerKind.heatmap => def.copyWith(heatmapOpacity: value),
      LayerKind.hillshade => def,
    };
  }

  /// Applies opacity to an already-added layer of any kind (hillshade has no
  /// opacity channel — use [updateExaggeration] for it).
  Future<void> updateOpacityFor(
    MapLibreMapController controller,
    LayerDefinition def,
    double opacity, {
    bool visible = true,
  }) {
    final updated = withOpacity(def, opacity);
    return _repaint(controller, def, updated, visible: visible);
  }

  /// Applies hillshade exaggeration through the paint setters (same path as
  /// opacity, without removing the layer).
  Future<void> updateExaggeration(
    MapLibreMapController controller,
    LayerDefinition def,
    double exaggeration, {
    bool visible = true,
  }) {
    final updated = def.copyWith(hillshadeExaggeration: exaggeration);
    return _repaint(controller, def, updated, visible: visible);
  }

  Future<void> _repaint(
    MapLibreMapController controller,
    LayerDefinition def,
    LayerDefinition updated, {
    required bool visible,
  }) {
    return _serialize(() async {
      try {
        await controller.setLayerProperties(def.id, _layerProperties(updated));
      } catch (e) {
        // Older plugin/platform without paint setters: rebuild the layer.
        // The source is untouched, so nothing refetches.
        _logger.info(
          'setLayerProperties failed for ${def.id}, re-adding instead: $e',
        );
        try {
          await controller.removeLayer(def.id);
        } catch (removeError) {
          _logger.info('Layer ${def.id} already removed: $removeError');
        }
        await _addLayer(controller, updated);
      }
      if (!visible) {
        await controller.setLayerVisibility(def.id, false);
      }
    });
  }

  /// Applies an already-updated definition through the paint setters, without
  /// removing the layer. Use this for runtime restyling (colour, width, size)
  /// built with [LayerDefinition.copyWith].
  Future<void> updateLayer(
    MapLibreMapController controller,
    LayerDefinition def,
    LayerDefinition updated, {
    bool visible = true,
  }) {
    return _repaint(controller, def, updated, visible: visible);
  }
}
