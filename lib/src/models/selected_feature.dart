import 'package:equatable/equatable.dart';

import 'map_point.dart';

/// A tapped map feature: which layer it came from, where the user tapped, and
/// its stringified GeoJSON properties. Produced by [MapLayerService.featureAt]
/// and delivered through `MapView.onTapResolved`.
class SelectedFeature extends Equatable {
  const SelectedFeature({
    required this.layerId,
    required this.point,
    this.layerLabel,
    this.properties = const {},
  });

  final String layerId;

  /// Presentation-friendly layer name from the catalog, when declared.
  final String? layerLabel;

  /// Geographic coordinates of the tap that selected this feature.
  final MapPoint point;

  final Map<String, String> properties;

  /// Catalog label when present, otherwise the raw layer id.
  String get displayLabel {
    final label = layerLabel;
    return label == null || label.isEmpty ? layerId : label;
  }

  /// Human title: an explicit `name`/`title` property wins, else the layer.
  String get title {
    for (final key in const ['name', 'title']) {
      final value = properties[key];
      if (value != null && value.isNotEmpty) return value;
    }
    return displayLabel;
  }

  @override
  List<Object?> get props => [layerId, layerLabel, point, properties, displayLabel];
}
