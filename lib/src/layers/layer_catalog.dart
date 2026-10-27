import '../models/screen_config.dart';
import 'layer_definition.dart';

/// Source of [LayerDefinition]s. Asset-backed by default
/// ([AssetLayerCatalog]); a remote implementation can slot in later without
/// touching [MapLayerService] or callers.
abstract interface class LayerCatalog {
  /// Loads and validates every [LayerDefinition], joining layers with their
  /// shared sources. Results may be cached by the implementation.
  Future<List<LayerDefinition>> load();
}

/// Optional capability for catalogs that also describe screens.
///
/// Kept separate from [LayerCatalog] so existing catalogs keep compiling;
/// [MapForgeController] checks for it at runtime.
abstract interface class ScreenCatalog {
  /// Returns the named screen config, or null when the catalog has none.
  Future<ScreenConfig?> screen(String name);
}
