import 'dart:ui' show Offset;

import 'package:equatable/equatable.dart';

import 'map_point.dart';
import 'selected_feature.dart';

/// One resolved tap: the geographic coordinates, the view-local screen
/// position, plus the topmost tappable feature found there.
///
/// [screenPoint] is in logical pixels relative to the `MapView`'s top-left, so
/// it can be used directly by widgets layered over the same view (e.g. a
/// `Positioned` info card). On Android the native controller reports physical
/// pixels, so the kit divides by the device pixel ratio.
///
/// [feature] is null when the tap hit no tappable, rendered feature — the tap
/// itself still happened, so callers (e.g. measure mode) must not treat a null
/// feature as "no tap".
class MapTapResult extends Equatable {
  const MapTapResult({
    required this.point,
    required this.screenPoint,
    this.feature,
  });

  final MapPoint point;
  final Offset screenPoint;
  final SelectedFeature? feature;

  @override
  List<Object?> get props => [point, screenPoint, feature];
}
