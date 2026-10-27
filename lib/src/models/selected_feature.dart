import 'package:equatable/equatable.dart';

import 'map_point.dart';

/// A tapped map feature: which layer it came from, where the user tapped, and
/// its GeoJSON properties. Produced by [MapLayerService.featureAt] and
/// delivered through `MapView.onTapResolved` / `MapForgeView.onTap`.
///
/// Property values keep their JSON types (numbers stay numbers, booleans stay
/// booleans) so screens do not have to re-parse `'42'` into `42`.
class SelectedFeature extends Equatable {
  const SelectedFeature({
    required this.layerId,
    required this.point,
    this.layerLabel,
    this.featureId,
    this.properties = const {},
  });

  final String layerId;

  /// Presentation-friendly layer name from the catalog, when declared.
  final String? layerLabel;

  /// Native feature id when the source exposes one (`promoteId`/GeoJSON `id`).
  final Object? featureId;

  /// Geographic coordinates of the tap that selected this feature.
  final MapPoint point;

  /// Raw GeoJSON properties, types preserved.
  final Map<String, Object?> properties;

  /// Catalog label when present, otherwise the raw layer id.
  String get displayLabel {
    final label = layerLabel;
    return label == null || label.isEmpty ? layerId : label;
  }

  /// Human title: an explicit `name`/`title` property wins, else the layer.
  String get title {
    for (final key in const ['name', 'title']) {
      final value = properties[key];
      if (value == null) continue;
      final text = '$value';
      if (text.isNotEmpty) return text;
    }
    return displayLabel;
  }

  @override
  List<Object?> get props => [
    layerId,
    layerLabel,
    featureId,
    point,
    properties,
    displayLabel,
  ];
}
