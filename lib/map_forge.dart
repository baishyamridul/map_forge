/// Reusable MapLibre map kit: view + layer pipeline.
///
/// The [MapView] widget owns the native controller; camera intent flows in
/// as [MapCommand]s over a stream, camera snapshots and raw tap/style events
/// flow out through callbacks. Layers are data-driven: [LayerCatalog] /
/// [AssetLayerCatalog] parse a grouped JSON document into [LayerDefinition]s
/// and [MapLayerService] applies them. The catalog JSON itself stays in the
/// owning app — only the parser and service live here.
library;

export 'src/commands/map_commands.dart';
export 'src/controller/map_forge_controller.dart';
export 'src/layers/asset_layer_catalog.dart';
export 'src/layers/layer_catalog.dart';
export 'src/layers/layer_definition.dart';
export 'src/layers/map_layer_service.dart';
export 'src/logging/map_logger.dart';
export 'src/models/map_bounding_box.dart';
export 'src/models/map_point.dart';
export 'src/models/map_tap_result.dart';
export 'src/models/screen_config.dart';
export 'src/models/selected_feature.dart';
export 'src/state/map_view_state.dart';
export 'src/view/map_forge_view.dart';
export 'src/view/map_view.dart';
