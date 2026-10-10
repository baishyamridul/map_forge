# MapForge — reusable MapLibre map view for Flutter

A self-contained map component any Flutter app can embed. It owns the native
`MapLibreMapController` and nothing else: camera intent flows in, camera
state flows out, and styling/layers stay in the owning app.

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

- **Imports:** Flutter, `maplibre_gl`, `equatable` only. Never app code.
- **In:** `mapViewState` (initial camera + snapshot), `Stream<MapCommand>`
  for camera moves, `minMaxZoomPreference`, `styleString`, gesture flags.
- **Out:** `onMapCreated` (raw controller), `onStyleLoadedCallback` (style
  ready), `onMapViewState` (camera snapshot), `onMapTap` (raw tap point —
  forwarded untouched, never interpreted here).

## Usage

```dart
MapView(
  mapViewState: state.mapViewState,
  mapCommand: cubit.mapCommand,          // Stream<MapCommand>
  onMapReady: (controller) => cubit.ensureBaseLayers(controller),
  onMapViewState: (snapshot) => cubit.mapViewStateChanged(snapshot),
  onMapTap: (point, _) => cubit.handleMapTap(mapController, point),
)
```

To drive the camera, emit a command, e.g. `ControlChanges(zoom: ...,
tilt: ..., bearing: ...)`; the view translates it into
`animateCamera`/`moveCamera` calls internally. To resolve taps, query
`controller.queryRenderedFeatures` in the owning feature's cubit — never
inside this component.
