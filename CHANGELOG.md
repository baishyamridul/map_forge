## 0.6.0

- **Follow the device location.** `TrackUserLocation` drives the native
  location component: it focuses the camera on the last known fix (zoom 15
  floor; a closer zoom, tilt and bearing are kept) and recenters on every new
  fix. `MapForgeController.setUserTracking` / `isFollowingUser` expose the same
  intent to controller-first screens. MapForge never requests permission —
  the owning app does.
- **Camera echo guard while following.** Parent camera snapshots are ignored
  while the location component owns the camera, so a late echo cannot rewind
  the follow animation.
- **README: location walkthrough** covering Android/iOS permission entries,
  the `permission_handler` Podfile macro, and both API levels.

## 0.5.0

- **Controller-first API.** `MapForgeController` owns one screen's catalog
  scope, camera state, command stream, and per-layer visibility/opacity;
  `MapForgeView` wires it to the native map and an optional overlay slot.
  `MapView` + `MapLayerService` remain as the low-level escape hatch.
- **Catalog `screens`.** `ScreenConfig` declares camera, zoom bounds, allowed
  features and eager groups; `AssetLayerCatalog` implements the new optional
  `ScreenCatalog` interface (kept separate from `LayerCatalog` for backward
  compatibility). Variables are substituted in screen values.
- **Paint setters instead of re-adds.** Opacity, exaggeration and runtime
  restyling (`updateLayer`) use `setLayerProperties`, with an automatic
  remove/re-add fallback for older plugins/platforms.
- **Typed taps.** `SelectedFeature.properties` is `Map<String, Object?>` and
  `featureId` is exposed; `title`/`displayLabel` unchanged in spirit.
- **Long-press.** `MapView.onLongPressResolved`/`onMapLongPress` and
  `MapForgeView.onLongPress` resolve long-presses like taps.
- **Failure causes.** `MapLayersResult.errors`/`errorFor` and the controller's
  `failures`/`failureFor`/`lastError` explain why a layer is missing.
- **Runtime cleanup.** `unregisterRuntimeLayer`, `clearRuntimeLayers` and
  `dispose` stop runtime layers leaking across screens.
- **Lifecycle fix.** `MapView.didUpdateWidget` re-subscribes to a swapped
  command stream, applies style changes, and syncs camera snapshots without
  feedback loops. `MapForgeView` detaches the old controller and recreates the
  native map when its controller is swapped, so the new screen attaches
  cleanly.
- **Catalog authoring.** Opt-in `strictKeys` rejects unknown
  layer/paint/source/screen keys; camera numbers now fail loudly instead of
  silently defaulting. `LayerDefinition.copyWith` covers line/circle/symbol/
  fill paint, label and tappable.
- Example rewritten around the controller with a JSON catalog, layer panel,
  opacity sliders and a `screens` entry.

## 0.4.1

- `MapTapResult.screenPoint` exposes the tap position in logical pixels
  relative to the `MapView`, so overlays can anchor themselves to the tap
  without reverse-projecting the geographic point.
- Android's physical-pixel tap points are normalized before delivery.

## 0.4.0

- Catalog-driven tap resolution: `MapLayerService.featureAt` walks tappable
  layers top-first (reverse catalog order) inside a tolerant rect and returns
  the topmost hit with its properties.
- `MapView.onTapResolved` delivers `MapTapResult` (tap point + optional
  `SelectedFeature`); tolerance is scaled for Android's physical pixels.
- `MapLayerService.registerRuntimeLayers` lets app-created layers participate
  in tap ordering above catalog layers.
- `SelectedFeature` now carries the tap `point` and optional `layerLabel`.
- Runtime definitions can override their `source` via `LayerDefinition.copyWith`.

## 0.3.1

- `tappable` layers forward `enableInteraction`, so non-tappable layers cannot
  swallow native feature taps.

## 0.1.0

- Initial release: reusable `MapView` widget with command-stream camera
  control (`AnimateTo`/`MoveTo`/`ControlChanges`/`ResetCamera`), camera
  snapshots, raw tap/style callbacks, and value models (`MapPoint`,
  `MapBoundingBox`, `SelectedFeature`, `MapViewState`).
- Extracted verbatim from the host app's `lib/components/map_view/`.
