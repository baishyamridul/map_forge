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
          point: point,
          properties: _stringProperties(feature['properties']),
        );
      } catch (_) {
        // Layer absent or feature unencodable: try the next one.
      }
    }
    return null;
  }

  Map<String, String> _stringProperties(dynamic raw) {
    if (raw is! Map) return const {};
    final out = <String, String>{};
    for (final entry in raw.entries) {
      final value = entry.value;
      if (value == null) continue;
      out['${entry.key}'] = '$value';
    }
    return out;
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
          await controller.addSource(def.sourceId, _sourceProperties(source));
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
        await controller.addSource(def.sourceId, _sourceProperties(source));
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

  /// Applies a new opacity to an already-added layer. The plugin exposes no
  /// paint setters, so the layer is removed and re-added with overridden
  /// paint (its source is untouched, nothing refetches). [visible] restores
  /// the pre-update visibility afterwards. Hillshade has no opacity channel
  /// — use [updateExaggeration] for it.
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

  /// Applies [defs] in order, collecting per-layer outcomes. One layer's
  /// failure is recorded in [MapLayersResult.failed] and never aborts its
  /// siblings, so a single offline tile host cannot take down the whole map.
  Future<MapLayersResult> _ensureAll(
    MapLibreMapController controller,
    List<LayerDefinition> defs,
  ) async {
    final applied = <String>[];
    final failed = <String>[];
    for (final def in defs) {
      try {
        await _ensureOne(controller, def);
        applied.add(def.id);
      } catch (e) {
        _logger.warning('Skipping map layer ${def.id}: $e');
        failed.add(def.id);
      }
    }
    return MapLayersResult(applied: applied, failed: failed);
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
          await controller.addSource(def.sourceId, _sourceProperties(source));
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
          RasterLayerProperties(rasterOpacity: def.rasterOpacity ?? 1.0),
          belowLayerId: def.belowLayerId,
          minzoom: def.minzoom,
          maxzoom: def.maxzoom,
        );
      case LayerKind.line:
        await controller.addLayer(
          def.sourceId,
          def.id,
          LineLayerProperties(
            lineColor: def.lineColor ?? '#000000',
            lineWidth: def.lineWidth ?? 2.0,
            lineOpacity: def.lineOpacity ?? 1.0,
          ),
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
          CircleLayerProperties(
            circleRadius: def.circleRadius ?? 4.0,
            circleColor: def.circleColor ?? '#ffffff',
            circleStrokeColor: def.circleStrokeColor ?? '#000000',
            circleStrokeWidth: def.circleStrokeWidth ?? 1.0,
            circleOpacity: def.circleOpacity ?? 1.0,
          ),
          belowLayerId: def.belowLayerId,
          minzoom: def.minzoom,
          maxzoom: def.maxzoom,
          enableInteraction: def.tappable,
        );
      case LayerKind.symbol:
        await controller.addSymbolLayer(
          def.sourceId,
          def.id,
          SymbolLayerProperties(
            iconImage: def.iconImage,
            iconSize: def.iconSize ?? 1.0,
            iconOpacity: def.iconOpacity ?? 1.0,
            textField: def.textField,
            // textField: [Expressions.get, def.textField],
            textSize: def.textSize ?? 12.0,
            textColor: def.textColor ?? '#000000',
            textOpacity: def.textOpacity ?? 1.0,
            textAllowOverlap: true,
            textIgnorePlacement: true,
          ),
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
          FillLayerProperties(
            fillColor: def.fillColor ?? '#000000',
            fillOpacity: def.fillOpacity ?? 0.5,
          ),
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
          FillExtrusionLayerProperties(
            fillExtrusionColor: def.fillExtrusionColor ?? '#000000',
            fillExtrusionHeight: def.fillExtrusionHeight ?? 0.0,
            fillExtrusionBase: def.fillExtrusionBase ?? 0.0,
            fillExtrusionOpacity: def.fillExtrusionOpacity ?? 1.0,
          ),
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
          HillshadeLayerProperties(
            hillshadeExaggeration: def.hillshadeExaggeration ?? 1.0,
            hillshadeShadowColor: def.hillshadeShadowColor,
            hillshadeHighlightColor: def.hillshadeHighlightColor,
            hillshadeAccentColor: def.hillshadeAccentColor,
          ),
          belowLayerId: def.belowLayerId,
          minzoom: def.minzoom,
          maxzoom: def.maxzoom,
        );
      case LayerKind.colorRelief:
        await controller.addColorReliefLayer(
          def.sourceId,
          def.id,
          ColorReliefLayerProperties(
            colorReliefColor: def.colorReliefColor,
            colorReliefOpacity: def.colorReliefOpacity ?? 1.0,
          ),
          belowLayerId: def.belowLayerId,
          minzoom: def.minzoom,
          maxzoom: def.maxzoom,
        );
      case LayerKind.background:
        await controller.addBackgroundLayer(
          def.id,
          BackgroundLayerProperties(
            backgroundColor: def.backgroundColor ?? '#000000',
            backgroundOpacity: def.backgroundOpacity ?? 1.0,
          ),
          belowLayerId: def.belowLayerId,
          minzoom: def.minzoom,
          maxzoom: def.maxzoom,
        );
      case LayerKind.heatmap:
        await controller.addHeatmapLayer(
          def.sourceId,
          def.id,
          HeatmapLayerProperties(
            heatmapRadius: def.heatmapRadius ?? 30.0,
            heatmapWeight: def.heatmapWeight ?? 1.0,
            heatmapColor: def.heatmapColor,
            heatmapIntensity: def.heatmapIntensity ?? 1.0,
            heatmapOpacity: def.heatmapOpacity ?? 1.0,
          ),
          sourceLayer: def.sourceLayer,
          belowLayerId: def.belowLayerId,
          minzoom: def.minzoom,
          maxzoom: def.maxzoom,
        );
    }
  }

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
  SourceProperties _sourceProperties(LayerSource source) {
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
    final updated = switch (def.kind) {
      LayerKind.raster => def.copyWith(rasterOpacity: opacity),
      LayerKind.line => def.copyWith(lineOpacity: opacity),
      LayerKind.circle => def.copyWith(circleOpacity: opacity),
      LayerKind.symbol => def.copyWith(
        textOpacity: opacity,
        iconOpacity: opacity,
      ),
      LayerKind.fill => def.copyWith(fillOpacity: opacity),
      LayerKind.fillExtrusion => def.copyWith(fillExtrusionOpacity: opacity),
      LayerKind.colorRelief => def.copyWith(colorReliefOpacity: opacity),
      LayerKind.background => def.copyWith(backgroundOpacity: opacity),
      LayerKind.heatmap => def.copyWith(heatmapOpacity: opacity),
      LayerKind.hillshade => def,
    };
    return _repaint(controller, def, updated, visible: visible);
  }

  /// Applies hillshade exaggeration by re-adding the layer (same remove +
  /// re-add pattern as opacity, since the plugin exposes no paint setters).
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
        await controller.removeLayer(def.id);
      } catch (e) {
        _logger.info('Layer ${def.id} already removed: $e');
      }
      await _addLayer(controller, updated);
      if (!visible) {
        await controller.setLayerVisibility(def.id, false);
      }
    });
  }
}
