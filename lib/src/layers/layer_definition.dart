import 'package:equatable/equatable.dart';

/// Layer render kind. Maps 1:1 to the controller's typed add-methods.
enum LayerKind {
  raster,
  line,
  circle,
  symbol,
  fill,
  fillExtrusion,
  hillshade,
  colorRelief,
  background,
  heatmap,
}

/// Tile/data origin for one layer.
sealed class LayerSource extends Equatable {
  const LayerSource();
}

/// Raster tile pyramid (e.g. satellite imagery). [scheme] follows the
/// TileJSON/MapLibre enum: `"xyz"` (default) or `"tms"`.
class RasterTilesSource extends LayerSource {
  const RasterTilesSource({
    required this.tiles,
    this.tileSize = 256,
    this.attribution,
    this.scheme = "xyz",
  });

  final List<String> tiles;
  final double? tileSize;
  final String? attribution;
  final String? scheme;

  @override
  List<Object?> get props => [tiles, tileSize, attribution, scheme];
}

/// Vector tile source (supports `pmtiles://` URLs).
class VectorUrlSource extends LayerSource {
  const VectorUrlSource({required this.url});

  final String url;

  @override
  List<Object?> get props => [url];
}

/// Elevation tiles for hillshade / color-relief rendering.
class RasterDemSource extends LayerSource {
  const RasterDemSource({
    required this.tiles,
    this.encoding = 'mapbox',
    this.tileSize = 512,
    this.maxzoom = 15,
    this.attribution,
  });

  final List<String> tiles;
  final String? encoding;
  final double? tileSize;
  final double? maxzoom;
  final String? attribution;

  @override
  List<Object?> get props => [tiles, encoding, tileSize, maxzoom, attribution];
}

/// URL or inline GeoJSON document. Inline content must be a JSON-serializable
/// map (the plugin accepts `Object?` here).
class GeoJsonSource extends LayerSource {
  const GeoJsonSource({required this.data});

  final Object data;

  @override
  List<Object?> get props => [data];
}

/// A GeoJSON document bundled in the app's Flutter assets.
class GeoJsonAssetSource extends LayerSource {
  const GeoJsonAssetSource({required this.asset});

  final String asset;

  @override
  List<Object?> get props => [asset];
}

/// One map layer: where its data comes from, how it paints, when it loads.
///
/// Catalog order is meaningful: layers are parsed and applied in array order,
/// which is bottom-to-top for rendering. Tap resolution walks the same order
/// reversed (top-first), so a peak declared after a village wins a tap that
/// lands inside both. Declare layers in the order they should stack.
class LayerDefinition extends Equatable {
  const LayerDefinition({
    required this.id,
    required this.sourceId,
    required this.group,
    required this.feature,
    required this.kind,
    this.source,
    this.eager = false,
    this.visible = true,
    this.label,
    this.toggleable = true,
    this.tappable = true,
    this.belowLayerId,
    this.sourceLayer,
    this.minzoom,
    this.maxzoom,
    // Line paint.
    this.lineColor,
    this.lineWidth,
    this.lineOpacity,
    // Circle paint.
    this.circleRadius,
    this.circleColor,
    this.circleStrokeColor,
    this.circleStrokeWidth,
    this.circleOpacity,
    // Raster paint.
    this.rasterOpacity,
    // Symbol paint.
    this.textField,
    this.textSize,
    this.textColor,
    this.textAnchor,
    this.textOffset,
    this.textHaloColor,
    this.textHaloWidth,
    this.textFont,
    this.textAllowOverlap,
    this.textIgnorePlacement,
    this.iconImage,
    this.iconSize,
    this.iconOffset,
    this.iconAnchor,
    this.iconRotate,
    this.iconRotationAlignment,
    this.iconPitchAlignment,
    this.iconAllowOverlap,
    this.iconIgnorePlacement,
    this.textOpacity,
    this.iconOpacity,
    // Bundled asset loaded via `addImage` before the layer is added.
    this.iconAsset,
    // Fill paint.
    this.fillColor,
    this.fillOpacity,
    // Fill-extrusion paint.
    this.fillExtrusionColor,
    this.fillExtrusionHeight,
    this.fillExtrusionBase,
    this.fillExtrusionOpacity,
    // Hillshade controls.
    this.hillshadeExaggeration,
    this.hillshadeShadowColor,
    this.hillshadeHighlightColor,
    this.hillshadeAccentColor,
    // Color-relief paint.
    this.colorReliefColor,
    this.colorReliefOpacity,
    // Background paint.
    this.backgroundColor,
    this.backgroundOpacity,
    // Heatmap paint.
    this.heatmapRadius,
    this.heatmapOpacity,
    this.heatmapWeight,
    this.heatmapColor,
    this.heatmapIntensity,
  });

  /// Stable layer id (also used for visibility toggles).
  final String id;

  /// Stable source id shared by layers reading the same tiles. Unused for
  /// sourceless kinds ([LayerKind.background]).
  final String sourceId;

  /// Catalog group, e.g. `base` (loaded at startup) or `overlays` (lazy).
  final String group;

  /// Owning feature section from the catalog (`map`, `school`, …). Stamped by
  /// the parser — never hand-written — so loading and panels can scope to one
  /// feature without leaking another's layers.
  final String feature;

  final LayerKind kind;

  /// Resolved data origin, joined from the sources catalog by [sourceId].
  /// Null for sourceless kinds ([LayerKind.background]).
  final LayerSource? source;

  /// Load with [MapLayerService.ensureEagerLayers] at style setup.
  final bool eager;

  /// Initial visibility (applied via `setLayerVisibility` after adding).
  final bool visible;

  /// Presentation-friendly name shown in layer panels. Null falls back to a
  /// prettified [id] in the owning app.
  final String? label;

  /// Whether the layer appears in layer panels. `false` layers are always
  /// applied and ignore toggles (e.g. base imagery).
  final bool toggleable;

  /// Whether taps on this layer open its feature info. `false` layers never
  /// report taps (e.g. full-map base imagery or noisy fills). The service
  /// also disables native feature interaction for them, so a skipped layer
  /// cannot swallow a tap meant for a layer beneath it.
  ///
  /// Visibility (not opacity) controls tap eligibility: a hidden layer is not
  /// rendered and therefore never hit, while an `opacity: 0` layer still is.
  final bool tappable;

  /// Explicit z-order: insert below this layer id when present.
  final String? belowLayerId;

  /// Vector source-layer selector (required for vector line layers).
  final String? sourceLayer;

  final double? minzoom;
  final double? maxzoom;

  final String? lineColor;
  final double? lineWidth;
  final double? lineOpacity;

  final double? circleRadius;
  final String? circleColor;
  final String? circleStrokeColor;
  final double? circleStrokeWidth;
  final double? circleOpacity;

  final double? rasterOpacity;

  final dynamic textField;
  final double? textSize;
  final String? textColor;
  final String? textAnchor;
  final List<double>? textOffset;
  final String? textHaloColor;
  final double? textHaloWidth;
  final List<String>? textFont;
  final bool? textAllowOverlap;
  final bool? textIgnorePlacement;
  final String? iconImage;
  final double? iconSize;
  final List<double>? iconOffset;
  final String? iconAnchor;

  /// Clockwise icon rotation in degrees. Number or data-driven expression.
  final dynamic iconRotate;

  /// Icon rotation alignment (`map`, `viewport`, `auto`). String or expression.
  final dynamic iconRotationAlignment;

  /// Icon pitch alignment (`map`, `viewport`, `auto`). String or expression.
  final dynamic iconPitchAlignment;

  final bool? iconAllowOverlap;
  final bool? iconIgnorePlacement;
  final double? textOpacity;
  final double? iconOpacity;
  final String? iconAsset;

  /// Plain color string or data-driven style expression (e.g. choropleth
  /// `interpolate` on a feature property). Forwarded verbatim.
  final dynamic fillColor;
  final double? fillOpacity;

  final String? fillExtrusionColor;
  final double? fillExtrusionHeight;
  final double? fillExtrusionBase;
  final double? fillExtrusionOpacity;

  final double? hillshadeExaggeration;
  final String? hillshadeShadowColor;
  final String? hillshadeHighlightColor;
  final String? hillshadeAccentColor;

  final String? colorReliefColor;
  final double? colorReliefOpacity;

  final String? backgroundColor;
  final double? backgroundOpacity;

  final double? heatmapRadius;
  final double? heatmapOpacity;

  /// Density-to-color ramp, e.g. transparent → blue → yellow → red.
  /// Plain string or style expression; forwarded verbatim.
  final dynamic heatmapColor;

  /// Global intensity multiplier for heatmap rendering.
  final double? heatmapIntensity;

  /// Constant number or style expression (e.g. `["get", "pop2"]`,
  /// `["interpolate", ...]`). Expressions let per-feature data drive heat;
  /// the parser validates their shape, the service forwards them verbatim.
  final dynamic heatmapWeight;

  /// Whether the panel shows an opacity slider for this kind.
  bool get supportsOpacity => switch (kind) {
    LayerKind.raster ||
    LayerKind.line ||
    LayerKind.circle ||
    LayerKind.symbol ||
    LayerKind.fill ||
    LayerKind.fillExtrusion ||
    LayerKind.colorRelief ||
    LayerKind.background ||
    LayerKind.heatmap => true,
    LayerKind.hillshade => false,
  };

  /// Whether the panel shows an exaggeration slider (hillshade only).
  bool get supportsExaggeration => kind == LayerKind.hillshade;

  /// Sourceless kinds skip the source step entirely.
  bool get needsSource => source != null;

  /// Copy with overridden paint and/or source. Used by runtime updates
  /// (opacity, colour, size) and by runtime layers whose GeoJSON payload
  /// changes between renders.
  LayerDefinition copyWith({
    LayerSource? source,
    bool? visible,
    String? label,
    bool? tappable,
    // Line paint.
    String? lineColor,
    double? lineWidth,
    double? lineOpacity,
    // Circle paint.
    double? circleRadius,
    String? circleColor,
    String? circleStrokeColor,
    double? circleStrokeWidth,
    double? circleOpacity,
    // Raster paint.
    double? rasterOpacity,
    // Symbol paint.
    String? textColor,
    double? textSize,
    double? textOpacity,
    double? iconSize,
    double? iconOpacity,
    dynamic iconRotate,
    dynamic iconRotationAlignment,
    dynamic iconPitchAlignment,
    // Fill paint.
    dynamic fillColor,
    double? fillOpacity,
    double? fillExtrusionOpacity,
    double? hillshadeExaggeration,
    double? colorReliefOpacity,
    double? backgroundOpacity,
    double? heatmapOpacity,
    dynamic heatmapColor,
    double? heatmapIntensity,
  }) {
    return LayerDefinition(
      id: id,
      sourceId: sourceId,
      group: group,
      feature: feature,
      kind: kind,
      source: source ?? this.source,
      eager: eager,
      visible: visible ?? this.visible,
      label: label ?? this.label,
      toggleable: toggleable,
      tappable: tappable ?? this.tappable,
      belowLayerId: belowLayerId,
      sourceLayer: sourceLayer,
      minzoom: minzoom,
      maxzoom: maxzoom,
      lineColor: lineColor ?? this.lineColor,
      lineWidth: lineWidth ?? this.lineWidth,
      lineOpacity: lineOpacity ?? this.lineOpacity,
      circleRadius: circleRadius ?? this.circleRadius,
      circleColor: circleColor ?? this.circleColor,
      circleStrokeColor: circleStrokeColor ?? this.circleStrokeColor,
      circleStrokeWidth: circleStrokeWidth ?? this.circleStrokeWidth,
      circleOpacity: circleOpacity ?? this.circleOpacity,
      rasterOpacity: rasterOpacity ?? this.rasterOpacity,
      textField: textField,
      textSize: textSize ?? this.textSize,
      textColor: textColor ?? this.textColor,
      textAnchor: textAnchor,
      textOffset: textOffset,
      textHaloColor: textHaloColor,
      textHaloWidth: textHaloWidth,
      textFont: textFont,
      textAllowOverlap: textAllowOverlap,
      textIgnorePlacement: textIgnorePlacement,
      iconImage: iconImage,
      iconSize: iconSize ?? this.iconSize,
      iconOffset: iconOffset,
      iconAnchor: iconAnchor,
      iconRotate: iconRotate ?? this.iconRotate,
      iconRotationAlignment:
          iconRotationAlignment ?? this.iconRotationAlignment,
      iconPitchAlignment: iconPitchAlignment ?? this.iconPitchAlignment,
      iconAllowOverlap: iconAllowOverlap,
      iconIgnorePlacement: iconIgnorePlacement,
      iconAsset: iconAsset,
      textOpacity: textOpacity ?? this.textOpacity,
      iconOpacity: iconOpacity ?? this.iconOpacity,
      fillColor: fillColor ?? this.fillColor,
      fillOpacity: fillOpacity ?? this.fillOpacity,
      fillExtrusionColor: fillExtrusionColor,
      fillExtrusionHeight: fillExtrusionHeight,
      fillExtrusionBase: fillExtrusionBase,
      fillExtrusionOpacity: fillExtrusionOpacity ?? this.fillExtrusionOpacity,
      hillshadeExaggeration:
          hillshadeExaggeration ?? this.hillshadeExaggeration,
      hillshadeShadowColor: hillshadeShadowColor,
      hillshadeHighlightColor: hillshadeHighlightColor,
      hillshadeAccentColor: hillshadeAccentColor,
      colorReliefColor: colorReliefColor,
      colorReliefOpacity: colorReliefOpacity ?? this.colorReliefOpacity,
      backgroundColor: backgroundColor,
      backgroundOpacity: backgroundOpacity ?? this.backgroundOpacity,
      heatmapRadius: heatmapRadius,
      heatmapOpacity: heatmapOpacity ?? this.heatmapOpacity,
      heatmapWeight: heatmapWeight,
      heatmapColor: heatmapColor ?? this.heatmapColor,
      heatmapIntensity: heatmapIntensity ?? this.heatmapIntensity,
    );
  }

  @override
  List<Object?> get props => [
    id,
    sourceId,
    group,
    feature,
    kind,
    source,
    eager,
    visible,
    label,
    toggleable,
    tappable,
    belowLayerId,
    sourceLayer,
  ];
}

/// Per-group load outcome: failures are isolated, never abort siblings.
class MapLayersResult extends Equatable {
  const MapLayersResult({
    this.applied = const [],
    this.failed = const [],
    this.errors = const {},
  });

  final List<String> applied;

  /// Ids of layers that could not be applied.
  final List<String> failed;

  /// Failure cause per failed layer id, so the owning app can surface why a
  /// layer is missing instead of only logging it.
  final Map<String, Object> errors;

  bool get allReady => failed.isEmpty;

  /// Cause for one failed layer, or null when it applied.
  Object? errorFor(String layerId) => errors[layerId];

  @override
  List<Object?> get props => [applied, failed, errors];
}
