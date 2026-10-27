import 'package:equatable/equatable.dart';

import '../state/map_view_state.dart';
import 'map_point.dart';

/// Per-screen catalog configuration: initial camera, zoom bounds, and which
/// feature sections / groups load when the screen attaches.
///
/// Declaring this in the catalog keeps a new map screen a JSON entry plus a
/// few lines of Dart instead of a new copy of the controller glue.
class ScreenConfig extends Equatable {
  const ScreenConfig({
    required this.name,
    this.camera = const MapViewState(),
    this.minZoom,
    this.maxZoom,
    this.features = const [],
    this.groups = const [],
  });

  /// Key under the catalog's `screens` object.
  final String name;

  /// Initial camera. Ignored when the screen supplies its own state.
  final MapViewState camera;

  final double? minZoom;
  final double? maxZoom;

  /// Feature sections this screen may load. Empty means every feature.
  final List<String> features;

  /// Catalog groups loaded at attach time. Empty means eager layers only.
  final List<String> groups;

  /// Whether a layer from [feature] belongs on this screen.
  bool includesFeature(String feature) =>
      features.isEmpty || features.contains(feature);

  /// Whether [group] is loaded eagerly by this screen.
  bool loadsGroup(String group) => groups.contains(group);

  /// Resolved camera centre, defaulting to [MapViewState]'s default.
  MapPoint get center => camera.center;

  @override
  List<Object?> get props => [name, camera, minZoom, maxZoom, features, groups];
}
