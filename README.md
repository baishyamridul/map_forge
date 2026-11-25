# MapForge — reusable MapLibre map kit for Flutter

A self-contained map component any Flutter app can embed. It owns the native
`MapLibreMapController` plus the data-driven layer pipeline: camera intent
flows in, camera state flows out, and a grouped JSON catalog describes
sources/layers. The catalog JSON itself stays in the owning app.

Two levels of API, same engine:

- **`MapForgeController` + `MapForgeView`** — the default. One controller per
  screen owns camera state, the command stream, and layer
  visibility/opacity. A new screen is a catalog `screens` entry plus ~10 lines.
- **`MapView` + `MapLayerService`** — the low-level escape hatch for screens
  that need direct control of the native controller or custom setup order.

```
lib/
  map_forge.dart                 # public barrel (the only supported import)
  src/
    controller/map_forge_controller.dart # per-screen state + commands
    view/map_forge_view.dart     # controller-driven map + overlay slot
    view/map_view.dart           # raw MapView (native controller owner)
    state/map_view_state.dart    # MapViewState snapshot + adapters
    commands/map_commands.dart   # MapCommand sealed family
    models/map_point.dart        # MapPoint lat/lng value object
    models/map_bounding_box.dart # MapBoundingBox (reserved for fit-bounds)
    models/selected_feature.dart # SelectedFeature (typed tap result data)
    models/screen_config.dart    # ScreenConfig (camera/zoom/features/groups)
    layers/layer_definition.dart # LayerDefinition/Kind/Source value objects
    layers/layer_catalog.dart    # LayerCatalog + optional ScreenCatalog
    layers/asset_layer_catalog.dart # JSON asset parser (variables, validation)
    layers/map_layer_service.dart   # serialized source/layer applicator
    logging/map_logger.dart         # MapLogger iface + Noop/Debug impls
```

## Documentation

The full integration guide is a standalone HTML file, kept offline-friendly:

- [`doc/index.html`](doc/index.html) — install, catalog reference, layer and
  camera walkthroughs, device location, low-level API, recipes, API tables,
  troubleshooting, and FAQ. Open it in a browser.
- [`doc/examples.html`](doc/examples.html) — 20+ copy-ready examples: basemap
  and lazy overlays, GeoJSON points/labels, choropleth, heatmap, 3D buildings,
  hillshade, tap sheets, measuring, runtime markers, camera controls, location
  follow, multi-screen scoping, retries, style switching, and tests.

## Install

Local path (swap for `git:` when published):

```yaml
dependencies:
  map_forge:
    path: ../map_forge
```

```dart
import 'package:map_forge/map_forge.dart';
```

## Quick start

```dart
class MapScreen extends StatefulWidget {
  const MapScreen({super.key});
  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  late final MapForgeController _map = MapForgeController(
    catalog: AssetLayerCatalog(catalogPath: 'assets/map/catalog.v1.json'),
    screen: 'school',
  );

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: MapForgeView(
      controller: _map,
      onTap: (result) => showFeatureSheet(result.feature, result.screenPoint),
      onLongPress: (result) => setPin(result.point),
      overlay: (context, map) => LayerPanel(controller: map),
    ),
  );
}
```

The controller is a `ChangeNotifier`: `overlay` is rebuilt on every notify, so
a layer panel renders switches/sliders without the screen managing listeners.
Camera notifications only rebuild the platform view when the camera actually
moved.

Dispose the controller with the screen. Create one controller per live map;
service state (runtime layers, the serial gate) is per instance.

## Screens in the catalog

Declaring a screen keeps per-screen camera and layer scope in JSON:

```json
{
  "variables": { "townGroup": "places" },
  "features": {
    "school": { "layers": [ /* ... */ ] }
  },
  "screens": {
    "school": {
      "camera": { "center": [93.75, 25.55], "zoom": 12, "tilt": 0, "bearing": 0 },
      "minZoom": 6,
      "maxZoom": 18,
      "features": ["school"],
      "groups": ["{townGroup}", "labels"]
    }
  }
}
```

- `camera` seeds the map (and `resetCamera()`); a caller-supplied
  `initialState` wins for the live camera.
- `features` scopes which catalog feature sections this screen may load.
  Empty means every feature.
- `groups` are loaded at attach time in addition to `eager` layers. Other
  groups stay lazy and load on first `setLayerVisible(id, true)`.

Variables are substituted in screen values too, so environments differ by one
root value.

## Layers at runtime

```dart
map.setLayerVisible('districts_fill', true);   // loads lazily if needed
map.setLayerOpacity('towns_circles', 0.4);     // paint setter, no re-add
map.updateLayer(def.copyWith(lineColor: '#e11d48', lineWidth: 3));
map.ensureGroup('overlays');                   // explicit lazy load
map.animateTo(target: point, zoom: 12);
map.control(zoom: 10);                         // null keeps live tilt/bearing
map.resetCamera();
```

Opacity and paint updates go through `setLayerProperties`, so there is no
remove/re-add flicker and no lost feature state. If the plugin/platform lacks
paint setters, the service falls back to a rebuild automatically.

Per-layer failures are isolated: one offline tile host never aborts its
siblings. `map.failures` maps layer id to cause, `map.failureFor(id)` returns
one cause, and `map.lastError` holds the most recent async failure.

## Taps and long-press

`onTap`/`onLongPress` deliver a `MapTapResult`:

```dart
final result = ...;
result.point;          // MapPoint (geographic)
result.screenPoint;    // Offset in logical pixels, view-relative
result.feature;        // SelectedFeature?, topmost tappable hit
```

`SelectedFeature` keeps GeoJSON property types (`num` stays `num`, booleans
stay booleans), exposes `featureId`, `layerId`, `layerLabel`, `title` and
`displayLabel`. Resolution honours catalog order: the JSON `layers` array is
bottom-to-top for drawing, so taps walk it reversed and the topmost tappable
hit wins. Hidden layers are skipped, and `tappable: false` layers are never
queried. Taps resolve in order, so a fast sequence never loses points.

Layers created at runtime (fetched markers) register through
`map.registerRuntimeLayers([...])` and are tapped before catalog layers. Call
`map.clearRuntimeLayers()` when the screen goes away.

## Following the device location

`TrackUserLocation` drives the native location component: the camera focuses
on the device and keeps recentering as it moves. MapForge never asks for
permission and never draws its own control — the app owns both. The native SDK
draws the blue dot and accuracy ring, because the map is always created with
`myLocationEnabled: true`.

### Platform setup

Android — `android/app/src/main/AndroidManifest.xml`:

```xml
<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" />
<uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION" />
```

iOS — `ios/Runner/Info.plist`:

```xml
<key>NSLocationWhenInUseUsageDescription</key>
<string>Show your location on the map</string>
```

If you use `permission_handler`, enable its iOS location macro in the
Podfile's `post_install` block — permissions are excluded by default:

```ruby
config.build_settings['GCC_PREPROCESSOR_DEFINITIONS'] ||= [
  '$(inherited)',
  'PERMISSION_LOCATION_WHENINUSE=1',
]
```

### Controller-first API

```dart
Future<void> toggleUserLocation() async {
  if (map.isFollowingUser) {
    map.setUserTracking(enabled: false);
    return;
  }
  final status = await Permission.locationWhenInUse.request();
  if (status.isGranted || status.isLimited) {
    map.setUserTracking(enabled: true);
  }
}

ListenableBuilder(
  listenable: map,
  builder: (context, _) => IconButton(
    tooltip: map.isFollowingUser ? 'Stop following' : 'Follow my location',
    icon: Icon(
      map.isFollowingUser ? Icons.my_location : Icons.location_searching,
    ),
    onPressed: toggleUserLocation,
  ),
)
```

`setUserTracking` is fire-and-forget: it emits the command and updates
`isFollowingUser`. A repeated `enabled: true` re-centers the camera, which is
handy for a "recenter" affordance on an already-active button.

On denial, show your own message. For `isPermanentlyDenied`, offer
`openAppSettings()` from `permission_handler` so the user can unblock the app.

### Low-level API

Emit the command on the `Stream<MapCommand>` your screen passes to `MapView`:

```dart
commandSink.add(TrackUserLocation(enabled: true));
```

### Behavior and caveats

- Enabling turns on `MyLocationTrackingMode.tracking` and animates to the last
  known fix immediately, zooming to at least 15; a closer zoom, plus live tilt
  and bearing, are kept.
- New fixes keep recentering the camera. Until the first fix arrives the map
  stays where it is; enabling without a cached fix is not an error.
- If the platform refuses (permission revoked, location services off), the
  view logs and leaves the map usable. Treat `isFollowingUser` as the last
  intent, not proof that the camera is currently moving.
- On Android, permission granted after the map has loaded is picked up when
  tracking starts, so a "grant, then follow" flow works without recreating the
  map.
- On iOS the map is created with `myLocationEnabled: true`, so MapKit may
  present the system prompt when the map first loads. The app's request still
  resolves, and the in-app control remains the source of truth for when
  tracking starts.
- Disposing the controller (or leaving the screen) tears down the native map,
  which stops location updates; no extra teardown call is needed.

## Catalog authoring

`AssetLayerCatalog(catalogPath: ..., bundle: ...)` reads one grouped JSON
asset: root `variables`, `shared.sources`, per-feature `sources`/`layers`, and
optional `screens`. Sources may be shared or feature-local, never cross-feature.
Layer ids are unique per feature; `belowLayerId` must reference an existing
layer.

Pass `strictKeys: true` while authoring to fail on unknown
layer/paint/source/screen keys (a typo like `lineColour` otherwise silently
disappears). It is off by default so existing catalogs keep loading.

## Low-level escape hatch

Use `MapView` directly when a screen must drive the native controller itself:

```dart
final catalog = AssetLayerCatalog(catalogPath: 'assets/map/catalog.v1.json');
final layers = MapLayerService(catalog, appMapLogger);

MapView(
  mapViewState: state.mapViewState,
  mapCommand: cubit.mapCommand,          // Stream<MapCommand>
  layerService: layers,                  // enables tap resolution
  onMapReady: (controller) => cubit.ensureBaseLayers(controller),
  onMapViewState: (snapshot) => cubit.mapViewStateChanged(snapshot),
  onTapResolved: (result) => cubit.handleTap(result), // + result.screenPoint
)
```

To drive the camera, emit a command, e.g. `ControlChanges(zoom: ...,
tilt: ..., bearing: ...)`; the view translates it into
`animateCamera`/`moveCamera` calls internally. `didUpdateWidget` re-subscribes
when the parent swaps command streams, so navigating between screens keeps the
controls working.

To follow the device, emit `TrackUserLocation`; the view focuses the camera
and keeps recentering (see [Following the device location](#following-the-device-location)).
The host app must hold location permission first — the view never prompts.

## Reuse contract

- **Imports:** Flutter, `maplibre_gl`, `equatable` only. Never app code,
  never DI annotations — construct the controller/service directly.
- **Logging:** pass a `MapLogger` (`NoopMapLogger` in tests, app adapts its
  own logger). Catalog data (`catalog.v1.json`) stays in the app.
- **Example:** `example/` is a runnable catalog + controller + layer panel.
