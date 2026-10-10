/// Reusable MapLibre map view component with command-stream camera control.
///
/// The [MapView] widget owns the native controller; camera intent flows in
/// as [MapCommand]s over a stream, camera snapshots and raw tap/style events
/// flow out through callbacks. Styling, layers, and selection state belong
/// to the owning app, never to this package.
library;

export 'src/commands/map_commands.dart';
export 'src/models/map_bounding_box.dart';
export 'src/models/map_point.dart';
export 'src/models/selected_feature.dart';
export 'src/state/map_view_state.dart';
export 'src/view/map_view.dart';
