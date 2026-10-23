import 'package:equatable/equatable.dart';

import 'map_point.dart';
import 'selected_feature.dart';

/// One resolved tap: the coordinates the user tapped, plus the topmost
/// tappable feature found there.
///
/// [feature] is null when the tap hit no tappable, rendered feature — the tap
/// itself still happened, so callers (e.g. measure mode) must not treat a null
/// feature as "no tap".
class MapTapResult extends Equatable {
  const MapTapResult({required this.point, this.feature});

  final MapPoint point;
  final SelectedFeature? feature;

  @override
  List<Object?> get props => [point, feature];
}
