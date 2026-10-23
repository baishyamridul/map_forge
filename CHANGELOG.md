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
