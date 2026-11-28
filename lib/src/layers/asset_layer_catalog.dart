import 'dart:convert';

import 'package:flutter/services.dart';

import '../models/map_point.dart';
import '../models/screen_config.dart';
import '../state/map_view_state.dart';
import 'layer_catalog.dart';
import 'layer_definition.dart';

/// [LayerCatalog] backed by one grouped JSON asset: `shared` sources
/// (tile/data origins defined once) plus per-feature sections holding their
/// own sources and layers. Adding layer #31 is one JSON entry under its
/// feature — no Dart change.
///
/// `{tileHost}`-style variables declared at the document root are substituted
/// everywhere, so environments differ by one value, not thirty URLs. A
/// remote catalog can replace this class later behind the same interface.
///
/// The catalog JSON itself stays in the owning app (e.g.
/// `assets/map/catalog.v1.json`); this class only parses it.
class AssetLayerCatalog implements LayerCatalog, ScreenCatalog {
  AssetLayerCatalog({
    this.catalogPath = 'assets/map/catalog.v1.json',
    this.strictKeys = false,
    AssetBundle? bundle,
  }) : _bundle = bundle ?? rootBundle;

  final String catalogPath;
  final AssetBundle _bundle;

  /// When true, unknown layer/source/paint/screen keys fail at load instead of
  /// being silently ignored. Off by default so an existing catalog keeps
  /// working; enable it while authoring to catch typos such as `lineColour`.
  final bool strictKeys;

  ParsedCatalog? _parsed;

  /// Loads the JSON asset, substitutes variables, and returns the joined
  /// definitions. The parse is cached for the process lifetime; call
  /// [invalidate] after swapping the asset.
  @override
  Future<List<LayerDefinition>> load() async =>
      (await _ensureParsed()).definitions;

  /// Returns the named `screens` entry, or null when absent.
  @override
  Future<ScreenConfig?> screen(String name) async =>
      (await _ensureParsed()).screens[name];

  /// Drops the cached parse so the next [load]/[screen] re-reads the asset.
  void invalidate() => _parsed = null;

  Future<ParsedCatalog> _ensureParsed() async {
    final cached = _parsed;
    if (cached != null) return cached;
    final raw = await _bundle.loadString(catalogPath);
    final parsed = parseCatalog(
      catalogDoc: jsonDecode(raw),
      strictKeys: strictKeys,
    );
    _parsed = parsed;
    return parsed;
  }

  /// Joins a raw decoded catalog document into validated definitions. Pure
  /// and directly unit-testable (no asset bundle needed).
  static List<LayerDefinition> joinCatalog({
    required dynamic catalogDoc,
    bool strictKeys = false,
  }) {
    return parseCatalog(
      catalogDoc: catalogDoc,
      strictKeys: strictKeys,
    ).definitions;
  }

  /// Parses a raw decoded catalog into definitions plus per-screen configs.
  static ParsedCatalog parseCatalog({
    required dynamic catalogDoc,
    bool strictKeys = false,
  }) {
    if (catalogDoc is! Map<String, dynamic>) {
      throw const FormatException('Catalog root must be an object');
    }
    final variables = _variablesOf(catalogDoc);
    final sources = <String, LayerSource>{};
    final sourceScopes = <String, String>{};

    // Shared sources first: every feature section may reference them, and a
    // per-feature section must never shadow one (duplicate = fail fast).
    final shared = catalogDoc['shared'];
    if (shared is Map<String, dynamic>) {
      _parseSourcesInto(
        shared['sources'],
        variables,
        sources,
        sourceScopes,
        scope: 'shared',
        strictKeys: strictKeys,
      );
    }

    final features = catalogDoc['features'];
    if (features is! Map<String, dynamic> || features.isEmpty) {
      throw const FormatException('Catalog is missing "features"');
    }
    final defs = <LayerDefinition>[];
    for (final feature in features.entries) {
      final name = feature.key;
      if (feature.value is! Map<String, dynamic>) {
        throw FormatException('Feature "$name" must be an object');
      }
      final section = feature.value as Map<String, dynamic>;
      final sectionSources = section['sources'];
      if (sectionSources is Map<String, dynamic>) {
        _parseSourcesInto(
          sectionSources,
          variables,
          sources,
          sourceScopes,
          scope: name,
          strictKeys: strictKeys,
        );
      }
      final layers = section['layers'];
      if (layers is! List) {
        throw FormatException('Feature "$name" is missing "layers"');
      }
      for (final layer in layers) {
        defs.add(
          _parseLayer(
            _substitute(layer, variables),
            sources,
            sourceScopes,
            feature: name,
            strictKeys: strictKeys,
          ),
        );
      }
    }
    _assertUniqueIds(defs);
    _assertBelowRefsExist(defs);
    return ParsedCatalog(
      definitions: defs,
      screens: _parseScreens(
        catalogDoc['screens'],
        variables,
        strictKeys: strictKeys,
      ),
    );
  }

  /// Parses the optional `screens` object into per-screen configs. Absent or
  /// null means no screens are declared (screens fall back to eager layers).
  static Map<String, ScreenConfig> _parseScreens(
    dynamic node,
    Map<String, String> variables, {
    required bool strictKeys,
  }) {
    if (node == null) return const {};
    if (node is! Map<String, dynamic>) {
      throw const FormatException('"screens" must be an object');
    }
    final screens = <String, ScreenConfig>{};
    for (final entry in node.entries) {
      final name = entry.key;
      final value = _substitute(entry.value, variables);
      if (value is! Map<String, dynamic>) {
        throw FormatException('Screen "$name" must be an object');
      }
      if (strictKeys) {
        _assertKnownKeys(value, _screenKeys, 'Screen "$name"');
      }
      screens[name] = ScreenConfig(
        name: name,
        camera: _parseCamera(
          value['camera'],
          screen: name,
          strictKeys: strictKeys,
        ),
        minZoom: _optionalDouble(value['minZoom'], 'Screen "$name" minZoom'),
        maxZoom: _optionalDouble(value['maxZoom'], 'Screen "$name" maxZoom'),
        features: _stringList(value['features'], 'Screen "$name" features'),
        groups: _stringList(value['groups'], 'Screen "$name" groups'),
      );
    }
    return screens;
  }

  /// Parses `camera: { center: [lng, lat], zoom, tilt, bearing }`. Missing
  /// fields fall back to [MapViewState] defaults.
  static MapViewState _parseCamera(
    dynamic node, {
    required String screen,
    required bool strictKeys,
  }) {
    if (node == null) return const MapViewState();
    if (node is! Map<String, dynamic>) {
      throw FormatException('Screen "$screen" camera must be an object');
    }
    if (strictKeys) {
      _assertKnownKeys(node, _cameraKeys, 'Screen "$screen" camera');
    }
    var camera = const MapViewState();
    final center = node['center'];
    if (center != null) {
      if (center is! List ||
          center.length != 2 ||
          center.any((value) => value is! num)) {
        throw FormatException(
          'Screen "$screen" camera.center must be [longitude, latitude]',
        );
      }
      camera = camera.copyWith(
        center: MapPoint(
          latitude: (center[1] as num).toDouble(),
          longitude: (center[0] as num).toDouble(),
        ),
      );
    }
    return camera.copyWith(
      zoom: _optionalDouble(node['zoom'], 'Screen "$screen" camera.zoom'),
      tilt: _optionalDouble(node['tilt'], 'Screen "$screen" camera.tilt'),
      bearing: _optionalDouble(
        node['bearing'],
        'Screen "$screen" camera.bearing',
      ),
    );
  }

  /// Reads an optional number, failing with the field name instead of a
  /// silent default when the catalog holds a non-numeric value.
  static double? _optionalDouble(dynamic value, String where) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    throw FormatException('$where must be a number');
  }

  static List<String> _stringList(dynamic node, String where) {
    if (node == null) return const [];
    if (node is! List || node.any((value) => value is! String)) {
      throw FormatException('$where must be a list of strings');
    }
    return List.unmodifiable(node.cast<String>());
  }

  static void _assertKnownKeys(
    Map<String, dynamic> map,
    Set<String> allowed,
    String where,
  ) {
    final unknown = map.keys.where((key) => !allowed.contains(key)).toList();
    if (unknown.isNotEmpty) {
      throw FormatException('$where has unknown key(s): ${unknown.join(', ')}');
    }
  }

  static const _layerKeys = {
    'id',
    'sourceId',
    'group',
    'kind',
    'paint',
    'eager',
    'visible',
    'label',
    'toggleable',
    'tappable',
    'belowLayerId',
    'sourceLayer',
    'minzoom',
    'maxzoom',
  };

  static const _paintKeys = {
    'lineColor',
    'lineWidth',
    'lineOpacity',
    'circleRadius',
    'circleColor',
    'circleStrokeColor',
    'circleStrokeWidth',
    'circleOpacity',
    'rasterOpacity',
    'textField',
    'textSize',
    'textColor',
    'textAnchor',
    'textOffset',
    'textHaloColor',
    'textHaloWidth',
    'textFont',
    'textAllowOverlap',
    'textIgnorePlacement',
    'iconImage',
    'iconSize',
    'iconOffset',
    'iconAnchor',
    'iconAllowOverlap',
    'iconIgnorePlacement',
    'textOpacity',
    'iconOpacity',
    'iconAsset',
    'fillColor',
    'fillOpacity',
    'fillExtrusionColor',
    'fillExtrusionHeight',
    'fillExtrusionBase',
    'fillExtrusionOpacity',
    'hillshadeExaggeration',
    'hillshadeShadowColor',
    'hillshadeHighlightColor',
    'hillshadeAccentColor',
    'colorReliefColor',
    'colorReliefOpacity',
    'backgroundColor',
    'backgroundOpacity',
    'heatmapRadius',
    'heatmapOpacity',
    'heatmapWeight',
    'heatmapColor',
    'heatmapIntensity',
  };

  static const _sourceKeys = {
    'type',
    'tiles',
    'tileSize',
    'attribution',
    'scheme',
    'encoding',
    'maxzoom',
    'url',
    'data',
    'asset',
  };

  static const _screenKeys = {
    'camera',
    'minZoom',
    'maxZoom',
    'features',
    'groups',
  };

  static const _cameraKeys = {'center', 'zoom', 'tilt', 'bearing'};

  /// Parses one sources node into [sources], keyed by source id. A redeclared
  /// id fails fast: shadowing a shared source from a feature section (or
  /// vice versa) would silently change which tiles other layers read.
  static void _parseSourcesInto(
    dynamic node,
    Map<String, String> variables,
    Map<String, LayerSource> sources,
    Map<String, String> sourceScopes, {
    required String scope,
    required bool strictKeys,
  }) {
    if (node is! Map<String, dynamic>) {
      throw FormatException('Scope "$scope" is missing "sources"');
    }
    for (final entry in node.entries) {
      if (sources.containsKey(entry.key)) {
        throw FormatException(
          'Duplicate source id "${entry.key}" in scope "$scope"',
        );
      }
      sources[entry.key] = _parseSource(
        _substitute(entry.value, variables) as Map<String, dynamic>,
        sourceId: entry.key,
        strictKeys: strictKeys,
      );
      sourceScopes[entry.key] = scope;
    }
  }

  /// Reads the `variables` map out of the catalog document. Returns empty
  /// when absent, so variable-free catalogs stay valid.
  static Map<String, String> _variablesOf(Map<String, dynamic> doc) {
    final variables = doc['variables'];
    if (variables is! Map) return const {};
    return {for (final e in variables.entries) '${e.key}': '${e.value}'};
  }

  /// Recursively substitutes `{variable}` placeholders in strings.
  static dynamic _substitute(dynamic node, Map<String, String> variables) {
    if (node is String) {
      var out = node;
      variables.forEach((key, value) {
        out = out.replaceAll('{$key}', value);
      });
      return out;
    }
    if (node is Map) {
      return Map<String, dynamic>.fromEntries(
        node.entries.map(
          (e) => MapEntry('${e.key}', _substitute(e.value, variables)),
        ),
      );
    }
    if (node is List) {
      return node.map((e) => _substitute(e, variables)).toList();
    }
    return node;
  }

  /// Parses one layer entry and joins it to its [LayerSource] (shared or
  /// same-feature). Throws [FormatException] on unknown kinds or on a
  /// `sourceId` with no match — naming the feature, so a cross-feature
  /// reference typo points at the offending section. Sourceless `background`
  /// layers are exempt.
  static LayerDefinition _parseLayer(
    dynamic node,
    Map<String, LayerSource> sources,
    Map<String, String> sourceScopes, {
    required String feature,
    required bool strictKeys,
  }) {
    if (node is! Map<String, dynamic>) {
      throw const FormatException('Layer entry must be an object');
    }
    final map = node;
    if (strictKeys) {
      _assertKnownKeys(
        map,
        _layerKeys,
        'Feature "$feature", layer "${map['id'] ?? '?'}"',
      );
    }
    String str(String key, {bool required = true}) {
      final v = map[key];
      if (v is String) return v;
      if (required) throw FormatException('Layer is missing "$key": $map');
      return '';
    }

    final kind = switch (str('kind')) {
      'raster' => LayerKind.raster,
      'line' => LayerKind.line,
      'circle' => LayerKind.circle,
      'symbol' => LayerKind.symbol,
      'fill' => LayerKind.fill,
      'fillExtrusion' => LayerKind.fillExtrusion,
      'hillshade' => LayerKind.hillshade,
      'colorRelief' => LayerKind.colorRelief,
      'background' => LayerKind.background,
      'heatmap' => LayerKind.heatmap,
      final other => throw FormatException('Unknown layer kind "$other"'),
    };
    final paint = map['paint'];
    if (paint != null && paint is! Map<String, dynamic>) {
      throw FormatException('Layer "${map['id']}" paint must be an object');
    }
    final paintMap = paint is Map<String, dynamic>
        ? paint
        : <String, dynamic>{};
    if (strictKeys && paintMap.isNotEmpty) {
      _assertKnownKeys(
        paintMap,
        _paintKeys,
        'Feature "$feature", layer "${map['id']}", paint',
      );
    }
    double? paintNum(String key) => (paintMap[key] as num?)?.toDouble();

    final sourceId = str('sourceId');
    final source = sources[sourceId];
    final scope = sourceScopes[sourceId];
    // A layer may use shared sources or its own feature's sources — never
    // another feature's. Cross-feature references fail naming the feature.
    // Sourceless `background` layers skip the lookup entirely.
    final resolvedSource = kind == LayerKind.background
        ? null
        : (scope == 'shared' || scope == feature ? source : null);
    if (resolvedSource == null && kind != LayerKind.background) {
      throw FormatException(
        'Feature "$feature", layer "${map['id']}": unknown source "$sourceId". '
        'Sources must live in "shared" or the same feature section.',
      );
    }

    return LayerDefinition(
      id: str('id'),
      sourceId: sourceId,
      group: map['group'] is String ? map['group'] as String : 'overlays',
      feature: feature,
      kind: kind,
      source: resolvedSource,
      eager: map['eager'] == true,
      visible: map['visible'] != false,
      label: map['label'] as String?,
      toggleable: map['toggleable'] != false,
      tappable: map['tappable'] != false,
      belowLayerId: map['belowLayerId'] as String?,
      sourceLayer: map['sourceLayer'] as String?,
      minzoom: (map['minzoom'] as num?)?.toDouble(),
      maxzoom: (map['maxzoom'] as num?)?.toDouble(),
      lineColor: paintMap['lineColor'] as String?,
      lineWidth: paintNum('lineWidth'),
      lineOpacity: paintNum('lineOpacity'),
      circleRadius: paintNum('circleRadius'),
      circleColor: paintMap['circleColor'] as String?,
      circleStrokeColor: paintMap['circleStrokeColor'] as String?,
      circleStrokeWidth: paintNum('circleStrokeWidth'),
      circleOpacity: paintNum('circleOpacity'),
      rasterOpacity: paintNum('rasterOpacity'),
      textField: _paintTextField(paintMap, layerId: str('id')),
      textSize: paintNum('textSize'),
      textColor: paintMap['textColor'] as String?,
      textAnchor: paintMap['textAnchor'] as String?,
      textOffset: _paintNumberList(paintMap, 'textOffset', layerId: str('id')),
      textHaloColor: paintMap['textHaloColor'] as String?,
      textHaloWidth: paintNum('textHaloWidth'),
      textFont: _paintStringList(paintMap, 'textFont', layerId: str('id')),
      textAllowOverlap: _paintBool(
        paintMap,
        'textAllowOverlap',
        layerId: str('id'),
      ),
      textIgnorePlacement: _paintBool(
        paintMap,
        'textIgnorePlacement',
        layerId: str('id'),
      ),
      iconImage: paintMap['iconImage'] as String?,
      iconSize: paintNum('iconSize'),
      iconOffset: _paintNumberList(paintMap, 'iconOffset', layerId: str('id')),
      iconAnchor: paintMap['iconAnchor'] as String?,
      iconAllowOverlap: _paintBool(
        paintMap,
        'iconAllowOverlap',
        layerId: str('id'),
      ),
      iconIgnorePlacement: _paintBool(
        paintMap,
        'iconIgnorePlacement',
        layerId: str('id'),
      ),
      textOpacity: paintNum('textOpacity'),
      iconOpacity: paintNum('iconOpacity'),
      iconAsset: paintMap['iconAsset'] as String?,
      fillColor: _paintColor(paintMap, 'fillColor', layerId: str('id')),
      fillOpacity: paintNum('fillOpacity'),
      fillExtrusionColor: paintMap['fillExtrusionColor'] as String?,
      fillExtrusionHeight: paintNum('fillExtrusionHeight'),
      fillExtrusionBase: paintNum('fillExtrusionBase'),
      fillExtrusionOpacity: paintNum('fillExtrusionOpacity'),
      hillshadeExaggeration: paintNum('hillshadeExaggeration'),
      hillshadeShadowColor: paintMap['hillshadeShadowColor'] as String?,
      hillshadeHighlightColor: paintMap['hillshadeHighlightColor'] as String?,
      hillshadeAccentColor: paintMap['hillshadeAccentColor'] as String?,
      colorReliefColor: paintMap['colorReliefColor'] as String?,
      colorReliefOpacity: paintNum('colorReliefOpacity'),
      backgroundColor: paintMap['backgroundColor'] as String?,
      backgroundOpacity: paintNum('backgroundOpacity'),
      heatmapRadius: paintNum('heatmapRadius'),
      heatmapOpacity: paintNum('heatmapOpacity'),
      heatmapColor: _paintColor(paintMap, 'heatmapColor', layerId: str('id')),
      heatmapIntensity: paintNum('heatmapIntensity'),
      heatmapWeight: _paintExpression(
        paintMap,
        'heatmapWeight',
        layerId: str('id'),
      ),
    );
  }

  /// Parses `fillColor`, which accepts either a plain color string or a
  /// data-driven style expression list (e.g. choropleth `interpolate`).
  /// Rejects anything else so a malformed value fails at catalog load
  /// with the layer named, not deep inside a native call.
  static dynamic _paintColor(
    Map<String, dynamic> paintMap,
    String key, {
    required String layerId,
  }) {
    final value = paintMap[key];
    if (value == null) return null;
    if (value is String) {
      if (value.isEmpty) {
        throw FormatException('Layer "$layerId": "$key" must not be empty');
      }
      return value;
    }
    if (value is List &&
        value.isNotEmpty &&
        value.first is String &&
        (value.first as String).isNotEmpty) {
      return List.unmodifiable(value);
    }
    throw FormatException(
      'Layer "$layerId": "$key" must be a color string or a style expression list',
    );
  }

  /// Parses `textField`, which accepts a literal string or a data-driven
  /// style expression list such as `["get", "Vill_Name"]`.
  static dynamic _paintTextField(
    Map<String, dynamic> paintMap, {
    required String layerId,
  }) {
    final value = paintMap['textField'];
    if (value == null) return null;
    if (value is String) return value;
    if (value is List &&
        value.isNotEmpty &&
        value.first is String &&
        (value.first as String).isNotEmpty) {
      return List<dynamic>.unmodifiable(value);
    }
    throw FormatException(
      'Layer "$layerId": "textField" must be a string or a style expression list',
    );
  }

  static List<double>? _paintNumberList(
    Map<String, dynamic> paintMap,
    String key, {
    required String layerId,
  }) {
    final value = paintMap[key];
    if (value == null) return null;
    if (value is List && value.every((item) => item is num)) {
      return List<double>.unmodifiable(
        value.map((item) => (item as num).toDouble()),
      );
    }
    throw FormatException('Layer "$layerId": "$key" must be a list of numbers');
  }

  static List<String>? _paintStringList(
    Map<String, dynamic> paintMap,
    String key, {
    required String layerId,
  }) {
    final value = paintMap[key];
    if (value == null) return null;
    if (value is List && value.every((item) => item is String)) {
      return List<String>.unmodifiable(value.cast<String>());
    }
    throw FormatException('Layer "$layerId": "$key" must be a list of strings');
  }

  static bool? _paintBool(
    Map<String, dynamic> paintMap,
    String key, {
    required String layerId,
  }) {
    final value = paintMap[key];
    if (value == null) return null;
    if (value is bool) return value;
    throw FormatException('Layer "$layerId": "$key" must be a boolean');
  }

  static dynamic _paintExpression(
    Map<String, dynamic> paintMap,
    String key, {
    required String layerId,
  }) {
    final value = paintMap[key];
    if (value == null) return null;
    if (value is num) return value.toDouble();
    if (value is List &&
        value.isNotEmpty &&
        value.first is String &&
        (value.first as String).isNotEmpty) {
      return List.unmodifiable(value);
    }
    throw FormatException(
      'Layer "$layerId": "$key" must be a number or a style expression list',
    );
  }

  /// Parses one sources-catalog entry into its typed [LayerSource].
  /// Wraps structural problems in [FormatException] naming the offending
  /// [sourceId], so a broken catalog entry points at itself in logs.
  static LayerSource _parseSource(
    Map<String, dynamic> source, {
    required String sourceId,
    required bool strictKeys,
  }) {
    try {
      if (strictKeys) {
        _assertKnownKeys(source, _sourceKeys, 'Source "$sourceId"');
      }
      return switch (source['type']) {
        'rasterTiles' => RasterTilesSource(
          tiles: (source['tiles'] as List).map((e) => '$e').toList(),
          tileSize: (source['tileSize'] as num?)?.toDouble(),
          attribution: source['attribution'] as String?,
          scheme: _parseScheme(source['scheme']),
        ),
        'rasterDem' => RasterDemSource(
          tiles: (source['tiles'] as List).map((e) => '$e').toList(),
          encoding: source['encoding'] as String? ?? 'mapbox',
          tileSize: (source['tileSize'] as num?)?.toDouble() ?? 512,
          maxzoom: (source['maxzoom'] as num?)?.toDouble() ?? 15,
          attribution: source['attribution'] as String?,
        ),
        'vectorUrl' => VectorUrlSource(url: source['url'] as String),
        'geojson' => GeoJsonSource(data: source['data']),
        'geojsonAsset' => GeoJsonAssetSource(asset: source['asset'] as String),
        final other => throw FormatException('Unknown source type "$other"'),
      };
    } catch (e) {
      throw FormatException('Invalid source "$sourceId": $e');
    }
  }

  /// Parses the `scheme` key of a `rasterTiles` source. Absent means `"xyz"`
  /// (matching [RasterTilesSource] and the MapLibre default); anything other
  /// than `"xyz"`/`"tms"` fails fast so a typo fails at catalog load instead
  /// of silently fetching flipped/blank tiles.
  static String _parseScheme(dynamic value) {
    if (value == null) return 'xyz';
    if (value == 'xyz' || value == 'tms') return value as String;
    throw FormatException('"scheme" must be "xyz" or "tms", got "$value"');
  }

  /// Rejects duplicate layer ids within each feature, which would otherwise
  /// make toggles and opacity updates address the wrong layer.
  /// Uniqueness is per-feature by design (loading scopes by stamped
  /// `feature`); the same id may appear in different features.
  static void _assertUniqueIds(List<LayerDefinition> defs) {
    final groupedDefs = <String, List<LayerDefinition>>{};
    for (final def in defs) {
      groupedDefs.putIfAbsent(def.feature, () => []).add(def);
    }
    groupedDefs.forEach((feature, definitions) {
      final ids = definitions.map((d) => d.id).toList();
      if (ids.toSet().length != ids.length) {
        throw FormatException(
          'Duplicate layer ids in feature $feature in catalog: $ids',
        );
      }
    });
  }

  /// Rejects `belowLayerId` references to layers that do not exist, since a
  /// dangling z-order anchor would silently mis-stack the map.
  static void _assertBelowRefsExist(List<LayerDefinition> defs) {
    final ids = defs.map((d) => d.id).toSet();
    for (final def in defs) {
      final below = def.belowLayerId;
      if (below != null && !ids.contains(below)) {
        throw FormatException(
          'Layer "${def.id}" references unknown belowLayerId "$below"',
        );
      }
    }
  }
}

/// One parsed catalog: every joined [LayerDefinition] plus the optional
/// per-screen configs declared under `screens`.
class ParsedCatalog {
  const ParsedCatalog({required this.definitions, required this.screens});

  final List<LayerDefinition> definitions;
  final Map<String, ScreenConfig> screens;
}
