# MapForge — reusable MapLibre map kit for Flutter

A self-contained map component any Flutter app can embed. It owns the native
`MapLibreMapController` plus the data-driven layer pipeline: camera intent
flows in, camera state flows out, and a grouped JSON catalog describes
sources/layers. The catalog JSON itself stays in the owning app.

```
lib/
  map_forge.dart                 # public barrel (the only supported import)
  src/
    view/map_view.dart           # MapView widget (native controller owner)
    state/map_view_state.dart    # MapViewState snapshot + adapters
    commands/map_commands.dart   # MapCommand sealed family
    models/map_point.dart        # MapPoint lat/lng value object
    models/map_bounding_box.dart # MapBoundingBox (reserved for fit-bounds)
    models/selected_feature.dart # SelectedFeature (tap result data)
    layers/layer_definition.dart # LayerDefinition/Kind/Source value objects
    layers/layer_catalog.dart    # LayerCatalog interface
    layers/asset_layer_catalog.dart # JSON asset parser (variables, validation)
    layers/map_layer_service.dart   # serialized source/layer applicator
    logging/map_logger.dart         # MapLogger iface + Noop/Debug impls
```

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

## Reuse contract

- **Imports:** Flutter, `maplibre_gl`, `equatable` only. Never app code,
  never DI annotations — construct `MapLayerService(catalog, logger)` directly.
- **In:** `mapViewState` (initial camera + snapshot), `Stream<MapCommand>`
  for camera moves, `minMaxZoomPreference`, `styleString`, gesture flags;
  `AssetLayerCatalog(catalogPath: ..., bundle: ...)` points at the app's JSON.
- **Out:** `onMapCreated` (raw controller), `onStyleLoadedCallback` (style
  ready), `onMapViewState` (camera snapshot), `onTapResolved` (tap point plus
  the topmost tappable feature, or null), `onMapTap` (raw tap point for
  callers that resolve features themselves).
- **Logging:** pass a `MapLogger` (`NoopMapLogger` in tests, app adapts its
  own logger). Catalog data (`catalog.v1.json`) stays in the app.

## Layers

```dart
final catalog = AssetLayerCatalog(catalogPath: 'assets/map/catalog.v1.json');
final layers = MapLayerService(catalog, appMapLogger);
await layers.ensureEagerLayers(controller, feature: 'map');
await layers.ensureGroup(controller, 'overlays', feature: 'map');
```

## Usage

```dart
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
`animateCamera`/`moveCamera` calls internally.

`screenPoint` is in logical pixels relative to the map widget (Android's
physical pixels are divided by the device pixel ratio), so it can position a
`Positioned` card over the same view.

Tap resolution honours catalog order: the JSON `layers` array is bottom-to-top
for drawing, so taps walk it reversed and the topmost tappable hit wins. Hidden
layers render nothing and are skipped; `tappable: false` layers are never
queried. Layers created at runtime (fetched GeoJSON markers) register through
`MapLayerService.registerRuntimeLayers` and are tapped before catalog layers.
