import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:map_forge/map_forge.dart';
import 'package:mocktail/mocktail.dart';

class MockMapController extends Mock implements MapLibreMapController {}

class FakeCatalog extends Fake implements LayerCatalog, ScreenCatalog {
  FakeCatalog(this.defs, {this.screens = const {}});

  final List<LayerDefinition> defs;
  final Map<String, ScreenConfig> screens;

  @override
  Future<List<LayerDefinition>> load() async => defs;

  @override
  Future<ScreenConfig?> screen(String name) async => screens[name];
}

const _base = LayerDefinition(
  id: 'base',
  sourceId: 'base_src',
  group: 'base',
  feature: 'school',
  kind: LayerKind.raster,
  eager: true,
  source: RasterTilesSource(tiles: ['https://x.example/{z}/{x}/{y}.png']),
);

const _overlay = LayerDefinition(
  id: 'overlay',
  sourceId: 'overlay_src',
  group: 'overlays',
  feature: 'school',
  kind: LayerKind.circle,
  source: GeoJsonSource(data: 'https://x.example/o.geojson'),
);

const _otherFeature = LayerDefinition(
  id: 'other',
  sourceId: 'other_src',
  group: 'overlays',
  feature: 'other',
  kind: LayerKind.circle,
  source: GeoJsonSource(data: 'https://x.example/x.geojson'),
);

ScreenConfig _schoolScreen({
  List<String> groups = const ['base'],
  List<String> features = const ['school'],
}) => ScreenConfig(
  name: 'school',
  camera: const MapViewState(
    center: MapPoint(latitude: 25.55, longitude: 93.75),
    zoom: 12,
  ),
  minZoom: 6,
  maxZoom: 18,
  features: features,
  groups: groups,
);

void main() {
  setUpAll(() {
    registerFallbackValue(
      const RasterSourceProperties(tiles: ['https://x.example']),
    );
    registerFallbackValue(RasterLayerProperties(rasterOpacity: 1.0));
    registerFallbackValue(const CircleLayerProperties(circleRadius: 1.0));
  });

  late MockMapController native;
  late Set<String> sources;
  late Set<String> layers;

  setUp(() {
    native = MockMapController();
    sources = {};
    layers = {};

    when(() => native.getSourceIds()).thenAnswer((_) async => sources.toList());
    when(() => native.getLayerIds()).thenAnswer((_) async => layers.toList());
    when(() => native.addSource(any(), any())).thenAnswer((invocation) async {
      sources.add(invocation.positionalArguments[0] as String);
    });
    when(
      () => native.addRasterLayer(
        any(),
        any(),
        any(),
        belowLayerId: any(named: 'belowLayerId'),
        minzoom: any(named: 'minzoom'),
        maxzoom: any(named: 'maxzoom'),
      ),
    ).thenAnswer((invocation) async {
      layers.add(invocation.positionalArguments[1] as String);
    });
    when(
      () => native.addCircleLayer(
        any(),
        any(),
        any(),
        belowLayerId: any(named: 'belowLayerId'),
        minzoom: any(named: 'minzoom'),
        maxzoom: any(named: 'maxzoom'),
      ),
    ).thenAnswer((invocation) async {
      layers.add(invocation.positionalArguments[1] as String);
    });
    when(() => native.setLayerVisibility(any(), any()))
        .thenAnswer((_) async {});
    when(() => native.setLayerProperties(any(), captureAny()))
        .thenAnswer((_) async {});
    when(() => native.removeLayer(any())).thenAnswer((_) async {});
  });

  MapForgeController controller({
    List<LayerDefinition> defs = const [_base, _overlay, _otherFeature],
    ScreenConfig? screen,
    MapViewState? initialState,
  }) {
    final screens = <String, ScreenConfig>{};
    if (screen != null) screens[screen.name] = screen;
    return MapForgeController(
      catalog: FakeCatalog(defs, screens: screens),
      screen: screen?.name,
      initialState: initialState,
    );
  }

  test('load scopes layers to the screen and adopts its camera', () async {
    final map = controller(screen: _schoolScreen());

    await map.load();

    expect(map.layers.map((d) => d.id), ['base', 'overlay']);
    expect(map.state.zoom, 12);
    expect(map.state.center.latitude, 25.55);
    expect(map.minZoom, 6);
    expect(map.maxZoom, 18);
  });

  test('an explicit initialState wins over the screen camera', () async {
    final map = controller(
      screen: _schoolScreen(),
      initialState: const MapViewState(zoom: 3),
    );

    await map.load();

    expect(map.state.zoom, 3);
  });

  test('attach loads eager layers plus configured groups only', () async {
    final map = controller(screen: _schoolScreen());

    await map.attach(native);

    expect(sources, {'base_src'});
    expect(layers, {'base'});
    verifyNever(() => native.addSource('overlay_src', any()));
    verifyNever(() => native.addSource('other_src', any()));
  });

  test('showing a lazy layer activates it on demand', () async {
    final map = controller(screen: _schoolScreen());
    await map.attach(native);
    expect(map.isVisible('overlay'), isTrue);

    await map.setLayerVisible('overlay', true);

    expect(sources, contains('overlay_src'));
    expect(layers, contains('overlay'));
    expect(map.isVisible('overlay'), isTrue);
    expect(map.failures, isEmpty);
  });

  test('hiding a loaded layer flips native visibility', () async {
    final map = controller(screen: _schoolScreen());
    await map.attach(native);

    await map.setLayerVisible('base', false);

    expect(map.isVisible('base'), isFalse);
    verify(() => native.setLayerVisibility('base', false)).called(1);
  });

  test('re-showing a loaded layer only flips visibility', () async {
    final map = controller(screen: _schoolScreen());
    await map.attach(native);

    await map.setLayerVisible('base', false);
    await map.setLayerVisible('base', true);

    verify(() => native.setLayerVisibility('base', true)).called(1);
    verifyNever(() => native.removeLayer(any()));
  });

  test('showing a layer missing after a style reload rebuilds it', () async {
    final map = controller(screen: _schoolScreen());
    await map.attach(native);
    layers.clear(); // simulate a style reload dropping native layers

    await map.setLayerVisible('base', true);

    expect(layers, contains('base'));
    verify(
      () => native.addRasterLayer(
        any(),
        any(),
        any(),
        belowLayerId: any(named: 'belowLayerId'),
        minzoom: any(named: 'minzoom'),
        maxzoom: any(named: 'maxzoom'),
      ),
    ).called(2); // once at attach, once after the reload
  });

  test('opacity updates go through the paint setter, not a re-add', () async {
    final map = controller(screen: _schoolScreen());
    await map.attach(native);

    await map.setLayerOpacity('base', 0.4);

    expect(map.opacityOf('base'), 0.4);
    verify(() => native.setLayerProperties('base', captureAny())).called(1);
    verifyNever(() => native.removeLayer(any()));
  });

  test('a lazy layer opens with the opacity chosen while hidden', () async {
    final map = controller(screen: _schoolScreen());
    await map.attach(native);

    // Not loaded yet: the value is recorded but nothing native happens.
    await map.setLayerOpacity('overlay', 0.4);
    await map.setLayerVisible('overlay', true);

    final captured = verify(
      () => native.setLayerProperties('overlay', captureAny()),
    ).captured;
    expect(
      (captured.single as CircleLayerProperties).toJson()['circle-opacity'],
      0.4,
    );
  });

  test('a style reload keeps the user hide toggle', () async {
    final map = controller(screen: _schoolScreen());
    await map.attach(native);
    await map.setLayerVisible('base', false);

    layers.clear(); // style reload drops native layers
    await map.attach(native);

    expect(map.isVisible('base'), isFalse);
    verify(() => native.setLayerVisibility('base', false)).called(2);
  });

  test('updateLayer keeps a live opacity', () async {
    final map = controller(screen: _schoolScreen());
    await map.attach(native);
    await map.setLayerOpacity('base', 0.4);

    await map.updateLayer(map.layers.first.copyWith(label: 'Base map'));

    expect(map.opacityOf('base'), 0.4);
    final captured = verify(
      () => native.setLayerProperties('base', captureAny()),
    ).captured;
    expect(
      (captured.last as RasterLayerProperties).toJson()['raster-opacity'],
      0.4,
    );
  });

  test('updateLayer honours an explicit paint opacity change', () async {
    final map = controller(screen: _schoolScreen());
    await map.attach(native);
    await map.setLayerOpacity('base', 0.4);

    await map.updateLayer(map.layers.first.copyWith(rasterOpacity: 0.7));

    expect(map.opacityOf('base'), 0.7);
    final captured = verify(
      () => native.setLayerProperties('base', captureAny()),
    ).captured;
    expect(
      (captured.last as RasterLayerProperties).toJson()['raster-opacity'],
      0.7,
    );
  });

  test('attach records failure causes per layer', () async {
    when(() => native.addSource('overlay_src', any()))
        .thenThrow(Exception('offline tile host'));
    final map = controller(screen: _schoolScreen(groups: ['base', 'overlays']));

    await map.attach(native);

    expect(map.failures.keys, ['overlay']);
    expect('${map.failureFor('overlay')}', contains('offline tile host'));
    expect(map.failureFor('base'), isNull);
  });

  test('unknown layer ids record a failure instead of throwing', () async {
    final map = controller(screen: _schoolScreen());
    await map.attach(native);

    await map.setLayerVisible('nope', true);

    expect(map.failureFor('nope'), isNotNull);
    expect(map.lastError, isNull);
  });

  test('detach stops native updates until the next attach', () async {
    final map = controller(screen: _schoolScreen());
    await map.attach(native);

    map.detach();
    expect(map.isAttached, isFalse);

    await map.setLayerOpacity('base', 0.5);

    // Intent is still recorded for the next attach, but nothing native ran.
    expect(map.opacityOf('base'), 0.5);
    verifyNever(() => native.setLayerProperties(any(), any()));
  });

  test('cameraChanged updates state and notifies listeners', () {
    final map = controller(screen: _schoolScreen());
    var notified = 0;
    map.addListener(() => notified++);

    map.cameraChanged(const MapViewState(zoom: 9));

    expect(map.state.zoom, 9);
    expect(notified, 1);

    // Identical snapshots are ignored (no rebuild loop with the view).
    map.cameraChanged(const MapViewState(zoom: 9));
    expect(notified, 1);
  });

  test('camera commands flow through the command stream', () async {
    final map = controller(screen: _schoolScreen());
    await map.load();
    final received = <MapCommand>[];
    final subscription = map.commands.listen(received.add);

    map.animateTo(target: const MapPoint(latitude: 1, longitude: 2), zoom: 10);
    map.moveTo(const MapPoint(latitude: 3, longitude: 4));
    map.resetCamera();
    await pumpEventQueue();

    expect(received, hasLength(3));
    expect(received.first, isA<AnimateTo>());
    expect(received.last, isA<ResetCamera>());
    expect((received.last as ResetCamera).mapViewState.zoom, 12);

    await subscription.cancel();
    map.dispose();
  });

  test('setUserTracking emits TrackUserLocation and toggles the flag', () async {
    final map = controller(screen: _schoolScreen());
    var notified = 0;
    map.addListener(() => notified++);
    final received = <MapCommand>[];
    final subscription = map.commands.listen(received.add);

    map.setUserTracking(enabled: true);
    await pumpEventQueue();

    expect(map.isFollowingUser, isTrue);
    expect(notified, 1);
    expect(
      received.single,
      isA<TrackUserLocation>().having((c) => c.enabled, 'enabled', true),
    );

    map.setUserTracking(enabled: false);
    await pumpEventQueue();

    expect(map.isFollowingUser, isFalse);
    expect(notified, 2);
    expect((received.last as TrackUserLocation).enabled, isFalse);

    await subscription.cancel();
    map.dispose();
  });

  test('dispose closes the command stream', () async {
    final map = controller(screen: _schoolScreen());
    final done = expectLater(map.commands, emitsDone);

    map.dispose();

    await done;
  });
}
