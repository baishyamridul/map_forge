import 'package:equatable/equatable.dart';

/// A tapped map feature: which layer it came from plus its stringified
/// GeoJSON properties. Produced by [MapView] tap resolution, consumed by
/// screen cubits as selection state.
class SelectedFeature extends Equatable {
  const SelectedFeature({required this.layerId, this.properties = const {}});

  final String layerId;
  final Map<String, String> properties;

  /// Human title: feature `name`/`Vill_Name`-style keys win, else the layer.
  String get title {
    for (final key in const ['name', 'Vill_Name', 'full_id', 'title']) {
      final value = properties[key];
      if (value != null && value.isNotEmpty) return value;
    }
    return layerId;
  }

  @override
  List<Object?> get props => [layerId, properties];
}
