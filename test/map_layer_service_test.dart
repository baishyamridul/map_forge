import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:mocktail/mocktail.dart';
import 'package:map_forge/map_forge.dart';

class MockMapController extends Mock implements MapLibreMapController {}

MapLogger _silentLogger() => const NoopMapLogger();

class FakeCatalog extends Fake implements LayerCatalog {
  FakeCatalog(this.defs);

  final List<LayerDefinition> defs;

  @override
  Future<List<LayerDefinition>> load() async => defs;
}

const _raster = LayerDefinition(
  id: 'satellite_layer',
  sourceId: 'satellite_source',
  group: 'base',
  feature: 'map',
  kind: LayerKind.raster,
  source: RasterTilesSource(tiles: ['https://tiles.example/{z}/{x}/{y}.png']),
  eager: true,
);

const _line = LayerDefinition(
  id: 'nh_layer',
  sourceId: 'nh',
  group: 'overlays',
  feature: 'map',
  kind: LayerKind.line,
  source: VectorUrlSource(url: 'pmtiles://https://tiles.example/nh.pmtiles'),
  sourceLayer: 'roads',
  lineColor: '#E03F4F',
  lineWidth: 8.0,
);

void main() {
  setUpAll(() {
    registerFallbackValue(Rect.zero);
    registerFallbackValue(
      const RasterSourceProperties(tiles: ['https://x.example']),
    );
    registerFallbackValue(RasterLayerProperties(rasterOpacity: 1.0));
    registerFallbackValue(
      const LineLayerProperties(lineColor: '#000000', lineWidth: 1.0),
    );
    registerFallbackValue(const CircleLayerProperties(circleRadius: 1.0));
    registerFallbackValue(const SymbolLayerProperties());
    registerFallbackValue(const FillLayerProperties());
    registerFallbackValue(const FillExtrusionLayerProperties());
    registerFallbackValue(const HillshadeLayerProperties());
    registerFallbackValue(const ColorReliefLayerProperties());
    registerFallbackValue(const BackgroundLayerProperties());
    registerFallbackValue(const HeatmapLayerProperties());
  });

  late MockMapController controller;

  /// Sources/layers the mock has "added", so concurrent ensures observe
  /// each other's work like the real platform controller would.
  late Set<String> addedSources;
  late Set<String> addedLayers;

  setUp(() {
    controller = MockMapController();
    addedSources = {};
    addedLayers = {};
    when(() => controller.getSourceIds())
        .thenAnswer((_) async => addedSources.toList());
    when(() => controller.getLayerIds())
        .thenAnswer((_) async => addedLayers.toList());
    when(() => controller.addSource(any(), any()))
        .thenAnswer((invocation) async {
          addedSources.add(invocation.positionalArguments[0] as String);
        });
    when(
      () => controller.addRasterLayer(
        any(),
        any(),
        any(),
        belowLayerId: any(named: 'belowLayerId'),
        minzoom: any(named: 'minzoom'),
        maxzoom: any(named: 'maxzoom'),
      ),
    ).thenAnswer((invocation) async {
      addedLayers.add(invocation.positionalArguments[1] as String);
    });
    when(
      () => controller.addLayer(
        any(),
        any(),
        any(),
        belowLayerId: any(named: 'belowLayerId'),
        sourceLayer: any(named: 'sourceLayer'),
        minzoom: any(named: 'minzoom'),
        maxzoom: any(named: 'maxzoom'),
        enableInteraction: any(named: 'enableInteraction'),
      ),
    ).thenAnswer((invocation) async {
      addedLayers.add(invocation.positionalArguments[1] as String);
    });
    when(
      () => controller.addSymbolLayer(
        any(),
        any(),
        any(),
        sourceLayer: any(named: 'sourceLayer'),
        belowLayerId: any(named: 'belowLayerId'),
        minzoom: any(named: 'minzoom'),
        maxzoom: any(named: 'maxzoom'),
        filter: any(named: 'filter'),
        enableInteraction: any(named: 'enableInteraction'),
      ),
    ).thenAnswer((invocation) async {
      addedLayers.add(invocation.positionalArguments[1] as String);
    });
    when(
      () => controller.addCircleLayer(
        any(),
        any(),
        any(),
        belowLayerId: any(named: 'belowLayerId'),
        minzoom: any(named: 'minzoom'),
        maxzoom: any(named: 'maxzoom'),
        enableInteraction: any(named: 'enableInteraction'),
      ),
    ).thenAnswer((invocation) async {
      addedLayers.add(invocation.positionalArguments[1] as String);
    });
    when(
      () => controller.addFillLayer(
        any(),
        any(),
        any(),
        sourceLayer: any(named: 'sourceLayer'),
        belowLayerId: any(named: 'belowLayerId'),
        minzoom: any(named: 'minzoom'),
        maxzoom: any(named: 'maxzoom'),
        filter: any(named: 'filter'),
        enableInteraction: any(named: 'enableInteraction'),
      ),
    ).thenAnswer((invocation) async {
      addedLayers.add(invocation.positionalArguments[1] as String);
    });
    when(
      () => controller.addFillExtrusionLayer(
        any(),
        any(),
        any(),
        sourceLayer: any(named: 'sourceLayer'),
        belowLayerId: any(named: 'belowLayerId'),
        minzoom: any(named: 'minzoom'),
        maxzoom: any(named: 'maxzoom'),
        filter: any(named: 'filter'),
        enableInteraction: any(named: 'enableInteraction'),
      ),
    ).thenAnswer((invocation) async {
      addedLayers.add(invocation.positionalArguments[1] as String);
    });
    when(
      () => controller.addHillshadeLayer(
        any(),
        any(),
        any(),
        belowLayerId: any(named: 'belowLayerId'),
        minzoom: any(named: 'minzoom'),
        maxzoom: any(named: 'maxzoom'),
      ),
    ).thenAnswer((invocation) async {
      addedLayers.add(invocation.positionalArguments[1] as String);
    });
    when(
      () => controller.addColorReliefLayer(
        any(),
        any(),
        any(),
        belowLayerId: any(named: 'belowLayerId'),
        minzoom: any(named: 'minzoom'),
        maxzoom: any(named: 'maxzoom'),
      ),
    ).thenAnswer((invocation) async {
      addedLayers.add(invocation.positionalArguments[1] as String);
    });
    when(
      () => controller.addBackgroundLayer(
        any(),
        any(),
        belowLayerId: any(named: 'belowLayerId'),
        minzoom: any(named: 'minzoom'),
        maxzoom: any(named: 'maxzoom'),
      ),
    ).thenAnswer((invocation) async {
      addedLayers.add(invocation.positionalArguments[0] as String);
    });
    when(
      () => controller.addHeatmapLayer(
        any(),
        any(),
        any(),
        sourceLayer: any(named: 'sourceLayer'),
        belowLayerId: any(named: 'belowLayerId'),
        minzoom: any(named: 'minzoom'),
        maxzoom: any(named: 'maxzoom'),
      ),
    ).thenAnswer((invocation) async {
      addedLayers.add(invocation.positionalArguments[1] as String);
    });
    when(() => controller.setLayerVisibility(any(), any()))
        .thenAnswer((_) async {});
  });

  test('skips sources and layers that already exist', () async {
    when(() => controller.getSourceIds())
        .thenAnswer((_) async => ['satellite_source']);
    when(() => controller.getLayerIds())
        .thenAnswer((_) async => ['satellite_layer']);
    final service = MapLayerService(FakeCatalog([_raster]), _silentLogger());

    final result = await service.ensureEagerLayers(controller);

    expect(result.applied, ['satellite_layer']);
    expect(result.failed, isEmpty);
    verifyNever(() => controller.addSource(any(), any()));
  });

  test('one failing layer does not block its siblings', () async {
    when(() => controller.addSource('nh', any()))
        .thenThrow(Exception('offline tile host'));
    final service = MapLayerService(
      FakeCatalog([_raster, _line]),
      _silentLogger(),
    );

    final result = await service.ensureGroup(controller, 'overlays');

    // Only the overlays group runs; nh fails in isolation.
    expect(result.applied, isEmpty);
    expect(result.failed, ['nh_layer']);
  });

  test('records the failure cause per layer', () async {
    when(() => controller.addSource('nh', any()))
        .thenThrow(Exception('offline tile host'));
    final service = MapLayerService(
      FakeCatalog([_raster, _line]),
      _silentLogger(),
    );

    final result = await service.ensureGroup(controller, 'overlays');

    expect(result.errorFor('nh_layer'), isA<Exception>());
    expect('${result.errorFor('nh_layer')}', contains('offline tile host'));
    expect(result.errorFor('satellite_layer'), isNull);
  });

  test('ensureGroup only runs the requested group', () async {
    final service = MapLayerService(
      FakeCatalog([_raster, _line]),
      _silentLogger(),
    );

    final result = await service.ensureGroup(controller, 'base');

    expect(result.applied, ['satellite_layer']);
    verifyNever(() => controller.addSource('nh', any()));
  });

  test('updateOpacity repaints via the paint setter, no re-add', () async {
    LayerProperties? applied;
    when(() => controller.setLayerProperties('villages_layer', captureAny()))
        .thenAnswer((invocation) async {
          applied = invocation.positionalArguments[1] as LayerProperties;
        });
    const circle = LayerDefinition(
      id: 'villages_layer',
      sourceId: 'villages_source',
      group: 'overlays',
      feature: 'map',
      kind: LayerKind.circle,
      source: GeoJsonSource(data: 'https://tiles.example/v.geojson'),
    );
    final service = MapLayerService(FakeCatalog([circle]), _silentLogger());

    await service.updateOpacity(controller, circle, 0.4, visible: false);

    expect(applied, isA<CircleLayerProperties>());
    expect((applied! as CircleLayerProperties).toJson()['circle-opacity'], 0.4);
    verifyNever(() => controller.removeLayer(any()));
    verifyNever(
      () => controller.addCircleLayer(
        any(),
        any(),
        any(),
        belowLayerId: any(named: 'belowLayerId'),
        minzoom: any(named: 'minzoom'),
        maxzoom: any(named: 'maxzoom'),
      ),
    );
    verify(() => controller.setLayerVisibility('villages_layer', false))
        .called(1);
  });

  test('paint-setter failures fall back to re-adding the layer', () async {
    when(() => controller.setLayerProperties(any(), any()))
        .thenThrow(Exception('unsupported'));
    when(() => controller.removeLayer(any())).thenAnswer((_) async {});
    when(
      () => controller.addCircleLayer(
        any(),
        any(),
        any(),
        belowLayerId: any(named: 'belowLayerId'),
        minzoom: any(named: 'minzoom'),
        maxzoom: any(named: 'maxzoom'),
      ),
    ).thenAnswer((_) async {});
    const circle = LayerDefinition(
      id: 'villages_layer',
      sourceId: 'villages_source',
      group: 'overlays',
      feature: 'map',
      kind: LayerKind.circle,
      source: GeoJsonSource(data: 'https://tiles.example/v.geojson'),
    );
    final service = MapLayerService(FakeCatalog([circle]), _silentLogger());

    await service.updateOpacity(controller, circle, 0.4);

    verify(() => controller.removeLayer('villages_layer')).called(1);
    verify(
      () => controller.addCircleLayer(
        any(),
        any(),
        any(),
        belowLayerId: any(named: 'belowLayerId'),
        minzoom: any(named: 'minzoom'),
        maxzoom: any(named: 'maxzoom'),
      ),
    ).called(1);
  });

  test(
    'ensureLayer heals one missing layer without touching siblings',
    () async {
      const circle = LayerDefinition(
        id: 'villages_layer',
        sourceId: 'villages_source',
        group: 'overlays',
        feature: 'map',
        kind: LayerKind.circle,
        source: GeoJsonSource(data: 'https://tiles.example/v.geojson'),
      );
      final service = MapLayerService(
        FakeCatalog([_raster, circle]),
        _silentLogger(),
      );

      await service.ensureLayer(controller, circle);

      verify(() => controller.addSource('villages_source', any())).called(1);
      verifyNever(() => controller.addSource('satellite_source', any()));
    },
  );

  test('concurrent ensures serialize instead of double-adding', () async {
    final service = MapLayerService(FakeCatalog([_raster]), _silentLogger());

    final results = await Future.wait([
      service.ensureGroup(controller, 'base'),
      service.ensureGroup(controller, 'base'),
    ]);

    for (final result in results) {
      expect(result.applied, ['satellite_layer']);
      expect(result.failed, isEmpty);
    }
    // Second ensure observes the layer added by the first and skips it.
    verify(() => controller.addSource('satellite_source', any())).called(1);
  });

  test('already-exists races are treated as success', () async {
    when(() => controller.addSource('satellite_source', any()))
        .thenThrow(Exception('Source satellite_source already exists'));
    final service = MapLayerService(FakeCatalog([_raster]), _silentLogger());

    final result = await service.ensureGroup(controller, 'base');

    expect(result.applied, ['satellite_layer']);
    expect(result.failed, isEmpty);
  });

  test('scoped ensures ignore other features layers', () async {
    const schoolCircle = LayerDefinition(
      id: 'school_dots',
      sourceId: 's',
      group: 'overlays',
      feature: 'school',
      kind: LayerKind.circle,
      source: GeoJsonSource(data: 'https://x.example/s.geojson'),
    );
    final service = MapLayerService(
      FakeCatalog([_raster, schoolCircle]),
      _silentLogger(),
    );

    final result = await service.ensureGroup(
      controller,
      'overlays',
      feature: 'school',
    );

    expect(result.applied, ['school_dots']);
    verifyNever(() => controller.addSource('satellite_source', any()));
  });

  test(
    'unscoped ensures keep loading every feature (legacy behavior)',
    () async {
      final service = MapLayerService(FakeCatalog([_raster]), _silentLogger());

      final result = await service.ensureGroup(controller, 'base');

      expect(result.applied, ['satellite_layer']);
    },
  );

  test('each new layer kind calls its typed add-method', () async {
    const defs = [
      LayerDefinition(
        id: 'labels',
        sourceId: 's',
        group: 'g',
        feature: 'map',
        kind: LayerKind.symbol,
        source: GeoJsonSource(data: 'https://x.example/p.geojson'),
        textField: '{name}',
      ),
      LayerDefinition(
        id: 'fill',
        sourceId: 's',
        group: 'g',
        feature: 'map',
        kind: LayerKind.fill,
        source: GeoJsonSource(data: 'https://x.example/p.geojson'),
      ),
      LayerDefinition(
        id: 'hill',
        sourceId: 'dem',
        group: 'g',
        feature: 'map',
        kind: LayerKind.hillshade,
        source: RasterDemSource(tiles: ['https://x.example/{z}/{x}/{y}.png']),
      ),
      LayerDefinition(
        id: 'heat',
        sourceId: 's',
        group: 'g',
        feature: 'map',
        kind: LayerKind.heatmap,
        source: GeoJsonSource(data: 'https://x.example/p.geojson'),
      ),
      LayerDefinition(
        id: 'bg',
        sourceId: '',
        group: 'g',
        feature: 'map',
        kind: LayerKind.background,
      ),
    ];
    final service = MapLayerService(FakeCatalog(defs), _silentLogger());

    final result = await service.ensureGroup(controller, 'g');

    expect(result.failed, isEmpty);
    expect(result.applied, ['labels', 'fill', 'hill', 'heat', 'bg']);
    verify(
      () => controller.addSymbolLayer(
        any(),
        any(),
        any(),
        sourceLayer: any(named: 'sourceLayer'),
        belowLayerId: any(named: 'belowLayerId'),
        minzoom: any(named: 'minzoom'),
        maxzoom: any(named: 'maxzoom'),
        filter: any(named: 'filter'),
        enableInteraction: any(named: 'enableInteraction'),
      ),
    ).called(1);
    verify(
      () => controller.addHillshadeLayer(
        any(),
        any(),
        any(),
        belowLayerId: any(named: 'belowLayerId'),
        minzoom: any(named: 'minzoom'),
        maxzoom: any(named: 'maxzoom'),
      ),
    ).called(1);
    verify(
      () => controller.addBackgroundLayer(
        any(),
        any(),
        belowLayerId: any(named: 'belowLayerId'),
        minzoom: any(named: 'minzoom'),
        maxzoom: any(named: 'maxzoom'),
      ),
    ).called(1);
    // Background skips the source step entirely.
    verifyNever(() => controller.addSource('', any()));
  });

  test('hillshade exaggeration repaints via the paint setter', () async {
    LayerProperties? applied;
    when(() => controller.setLayerProperties('hill', captureAny()))
        .thenAnswer((invocation) async {
          applied = invocation.positionalArguments[1] as LayerProperties;
        });
    const def = LayerDefinition(
      id: 'hill',
      sourceId: 'dem',
      group: 'g',
      feature: 'map',
      kind: LayerKind.hillshade,
      source: RasterDemSource(tiles: ['https://x.example/{z}/{x}/{y}.png']),
    );
    final service = MapLayerService(FakeCatalog([def]), _silentLogger());

    await service.updateExaggeration(controller, def, 2.5);

    expect(applied, isA<HillshadeLayerProperties>());
    expect(
      (applied! as HillshadeLayerProperties).toJson()['hillshade-exaggeration'],
      2.5,
    );
    verifyNever(() => controller.removeLayer(any()));
  });

  test('heatmap weight expressions forward verbatim', () async {
    const def = LayerDefinition(
      id: 'heat',
      sourceId: 's',
      group: 'g',
      feature: 'map',
      kind: LayerKind.heatmap,
      source: GeoJsonSource(data: 'https://x.example/p.geojson'),
      heatmapWeight: [
        "interpolate",
        ["linear"],
        ["get", "pop2"],
        0,
        0,
        500000,
        1.0,
      ],
    );
    final service = MapLayerService(FakeCatalog([def]), _silentLogger());

    await service.ensureGroup(controller, 'g');

    final captured = verify(
      () => controller.addHeatmapLayer(
        's',
        'heat',
        captureAny(),
        sourceLayer: any(named: 'sourceLayer'),
        belowLayerId: any(named: 'belowLayerId'),
        minzoom: any(named: 'minzoom'),
        maxzoom: any(named: 'maxzoom'),
      ),
    ).captured;
    expect(
      (captured.single as HeatmapLayerProperties).toJson()['heatmap-weight'],
      [
        "interpolate",
        ["linear"],
        ["get", "pop2"],
        0,
        0,
        500000,
        1.0,
      ],
    );
  });

  test('forwards tappable as native feature interaction', () async {
    const hidden = LayerDefinition(
      id: 'rivers_layer',
      sourceId: 'rivers',
      group: 'overlays',
      feature: 'map',
      kind: LayerKind.fill,
      source: VectorUrlSource(url: 'pmtiles://https://tiles.example/r.pmtiles'),
      sourceLayer: 'river',
      eager: true,
      tappable: false,
    );
    const tappable = LayerDefinition(
      id: 'districts_layer',
      sourceId: 'districts',
      group: 'overlays',
      feature: 'map',
      kind: LayerKind.line,
      source: GeoJsonSource(data: 'https://x.example/d.geojson'),
      eager: true,
    );
    final service = MapLayerService(
      FakeCatalog([hidden, tappable]),
      _silentLogger(),
    );

    final result = await service.ensureEagerLayers(controller);

    expect(result.failed, isEmpty);
    verify(
      () => controller.addFillLayer(
        'rivers',
        'rivers_layer',
        any(),
        sourceLayer: 'river',
        belowLayerId: any(named: 'belowLayerId'),
        minzoom: any(named: 'minzoom'),
        maxzoom: any(named: 'maxzoom'),
        filter: any(named: 'filter'),
        enableInteraction: false,
      ),
    ).called(1);
    verify(
      () => controller.addLayer(
        'districts',
        'districts_layer',
        any(),
        sourceLayer: any(named: 'sourceLayer'),
        belowLayerId: any(named: 'belowLayerId'),
        minzoom: any(named: 'minzoom'),
        maxzoom: any(named: 'maxzoom'),
        enableInteraction: true,
      ),
    ).called(1);
  });

  group('tap resolution', () {
    const point = MapPoint(latitude: 25.6, longitude: 94.1);
    const rect = Rect.fromLTRB(90, 90, 110, 110);

    const villages = LayerDefinition(
      id: 'villages_layer',
      sourceId: 'villages',
      group: 'overlays',
      feature: 'map',
      kind: LayerKind.fill,
      label: 'Villages',
      source: GeoJsonSource(data: 'https://x.example/v.geojson'),
    );
    const offices = LayerDefinition(
      id: 'offices_circles',
      sourceId: 'offices',
      group: 'overlays',
      feature: 'map',
      kind: LayerKind.circle,
      label: 'Offices',
      source: GeoJsonSource(data: 'https://x.example/o.geojson'),
    );
    const peaks = LayerDefinition(
      id: 'peaks_layer',
      sourceId: 'peaks',
      group: 'overlays',
      feature: 'map',
      kind: LayerKind.symbol,
      label: 'Mountain Peaks',
      source: GeoJsonSource(data: 'https://x.example/p.geojson'),
    );

    /// Answers queries for [hits] only; every other layer is empty.
    void stubHits(Map<String, List<Map<String, dynamic>>> hits) {
      when(() => controller.queryRenderedFeaturesInRect(any(), any(), any()))
          .thenAnswer((invocation) async {
            final ids = invocation.positionalArguments[1] as List<String>;
            return hits[ids.single] ?? const [];
          });
    }

    test('catalog order is reversed: the topmost layer wins a tap', () async {
      addedLayers.addAll(['villages_layer', 'offices_circles', 'peaks_layer']);
      final service = MapLayerService(
        FakeCatalog(const [villages, offices, peaks]),
        _silentLogger(),
      );
      stubHits({
        'peaks_layer': [
          {
            'properties': {'name': 'Saramaati'},
          },
        ],
      });

      final hit = await service.featureAt(controller, point: point, rect: rect);

      expect(hit?.layerId, 'peaks_layer');
      expect(hit?.layerLabel, 'Mountain Peaks');
      expect(hit?.properties, {'name': 'Saramaati'});
      expect(hit?.point, point);
      verify(
        () =>
            controller.queryRenderedFeaturesInRect(rect, ['peaks_layer'], null),
      ).called(1);
      verifyNever(
        () => controller.queryRenderedFeaturesInRect(any(), [
          'offices_circles',
        ], any()),
      );
      verifyNever(
        () => controller.queryRenderedFeaturesInRect(any(), [
          'villages_layer',
        ], any()),
      );
    });

    test('falls through to the next layer when the top one misses', () async {
      addedLayers.addAll(['villages_layer', 'offices_circles', 'peaks_layer']);
      final service = MapLayerService(
        FakeCatalog(const [villages, offices, peaks]),
        _silentLogger(),
      );
      stubHits({
        'offices_circles': [
          {
            'properties': {'title': 'Kohima Office'},
          },
        ],
      });

      final hit = await service.featureAt(controller, point: point, rect: rect);

      expect(hit?.layerId, 'offices_circles');
      expect(hit?.properties, {'title': 'Kohima Office'});
    });

    test('hidden or absent layers are skipped', () async {
      // Peak exists in the style but is hidden (renders nothing); the office
      // layer is absent entirely. Only the village can answer.
      addedLayers.addAll(['villages_layer', 'peaks_layer']);
      final service = MapLayerService(
        FakeCatalog(const [villages, offices, peaks]),
        _silentLogger(),
      );
      stubHits({
        'villages_layer': [
          {
            'properties': {'name': 'Akahuto'},
          },
        ],
      });

      final hit = await service.featureAt(controller, point: point, rect: rect);

      expect(hit?.layerId, 'villages_layer');
      verifyNever(
        () => controller.queryRenderedFeaturesInRect(any(), [
          'offices_circles',
        ], any()),
      );
    });

    test('a failing query falls through instead of dropping the tap', () async {
      addedLayers.addAll(['villages_layer', 'offices_circles', 'peaks_layer']);
      final service = MapLayerService(
        FakeCatalog(const [villages, offices, peaks]),
        _silentLogger(),
      );
      when(() => controller.queryRenderedFeaturesInRect(any(), any(), any()))
          .thenAnswer((invocation) async {
            final ids = invocation.positionalArguments[1] as List<String>;
            if (ids.single == 'peaks_layer') throw Exception('encode failed');
            if (ids.single == 'offices_circles') {
              return [
                {
                  'properties': {'name': 'Kohima Office'},
                },
              ];
            }
            return const [];
          });

      final hit = await service.featureAt(controller, point: point, rect: rect);

      expect(hit?.layerId, 'offices_circles');
    });

    test('runtime layers outrank catalog layers', () async {
      addedLayers.addAll(['villages_layer', 'offices_circles']);
      final service = MapLayerService(
        FakeCatalog(const [villages]),
        _silentLogger(),
      )..registerRuntimeLayers(const [offices]);
      stubHits({
        'offices_circles': [
          {
            'properties': {'name': 'Kohima Office'},
          },
        ],
        'villages_layer': [
          {
            'properties': {'name': 'Akahuto'},
          },
        ],
      });

      final hit = await service.featureAt(controller, point: point, rect: rect);

      expect(hit?.layerId, 'offices_circles');
    });

    test('non-tappable layers are never queried', () async {
      const roads = LayerDefinition(
        id: 'roads_layer',
        sourceId: 'roads',
        group: 'overlays',
        feature: 'map',
        kind: LayerKind.line,
        source: GeoJsonSource(data: 'https://x.example/r.geojson'),
        tappable: false,
      );
      addedLayers.addAll(['roads_layer', 'villages_layer']);
      final service = MapLayerService(
        FakeCatalog(const [roads, villages]),
        _silentLogger(),
      );
      stubHits({});

      final hit = await service.featureAt(controller, point: point, rect: rect);

      expect(hit, isNull);
      verifyNever(
        () => controller.queryRenderedFeaturesInRect(any(), [
          'roads_layer',
        ], any()),
      );
    });

    test('preserves property types and the feature id', () async {
      addedLayers.addAll(['villages_layer']);
      final service = MapLayerService(
        FakeCatalog(const [villages]),
        _silentLogger(),
      );
      stubHits({
        'villages_layer': [
          {
            'id': 42,
            'properties': {
              'name': 'Akahuto',
              'population': 1200,
              'urban': true,
            },
          },
        ],
      });

      final hit = await service.featureAt(controller, point: point, rect: rect);

      expect(hit?.featureId, 42);
      expect(hit?.properties['population'], 1200);
      expect(hit?.properties['urban'], isTrue);
    });

    test('clearRuntimeLayers removes runtime layers from tap order', () async {
      addedLayers.addAll(['offices_circles', 'villages_layer']);
      final service = MapLayerService(
        FakeCatalog(const [villages]),
        _silentLogger(),
      )..registerRuntimeLayers(const [offices]);
      stubHits({
        'offices_circles': [
          {
            'properties': {'name': 'Kohima Office'},
          },
        ],
        'villages_layer': [
          {
            'properties': {'name': 'Akahuto'},
          },
        ],
      });

      expect(
        (await service.featureAt(
          controller,
          point: point,
          rect: rect,
        ))?.layerId,
        'offices_circles',
      );

      service.clearRuntimeLayers();

      expect(
        (await service.featureAt(
          controller,
          point: point,
          rect: rect,
        ))?.layerId,
        'villages_layer',
      );
    });
  });
}
