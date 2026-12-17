import 'package:flutter/material.dart';

import '../controller/map_forge_controller.dart';
import '../models/map_tap_result.dart';
import '../state/map_view_state.dart';
import 'map_view.dart';

/// Screen-level map widget: one [MapForgeController] in, a fully wired map
/// out.
///
/// Owns nothing itself — the controller must outlive the widget and be
/// disposed by its owner. Camera changes flow through the controller, layer
/// setup happens on first style load, and taps/long-presses are resolved
/// against catalog-ordered tappable layers.
///
/// ```dart
/// MapForgeView(
///   controller: map, // MapForgeController(catalog: catalog, screen: 'school')
///   onTap: (result) => showFeatureSheet(result.feature, result.screenPoint),
///   overlay: (context, map) => LayerPanel(controller: map),
/// )
/// ```
class MapForgeView extends StatefulWidget {
  const MapForgeView({
    super.key,
    required this.controller,
    this.styleString = 'https://demotiles.maplibre.org/style.json',
    this.onTap,
    this.onLongPress,
    this.overlay,
    this.onMapInitialized,
    this.onMapReady,
    this.tapTolerance = 10.0,
    this.myLocationEnabled = true,
    this.compassEnabled = true,
  });

  /// Per-screen controller. Not disposed by this widget.
  final MapForgeController controller;

  final String styleString;

  /// Resolved tap: point, view-local screen point, topmost feature (or null).
  final ValueChanged<MapTapResult>? onTap;

  /// Resolved long-press, same contract as [onTap].
  final ValueChanged<MapTapResult>? onLongPress;

  /// Widgets layered over the map (legend, layer panel, info card). Rebuilt
  /// whenever the controller notifies, so toggles and opacity changes render
  /// without the screen managing listeners.
  final Widget Function(BuildContext context, MapForgeController controller)?
  overlay;

  /// Raw controller hook for advanced screens that need the native object.
  final OnMapInitialized? onMapInitialized;

  /// Called after the style loaded and the controller attached its catalog
  /// layers. Use it to add runtime layers.
  final OnMapInitialized? onMapReady;

  final double tapTolerance;

  final bool myLocationEnabled;

  /// Shows the native compass while the map is rotated.
  final bool compassEnabled;

  @override
  State<MapForgeView> createState() => _MapForgeViewState();
}

class _MapForgeViewState extends State<MapForgeView> {
  late MapViewState _camera;

  @override
  void initState() {
    super.initState();
    _camera = widget.controller.state;
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(covariant MapForgeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      oldWidget.controller.detach();
      _camera = widget.controller.state;
      widget.controller.addListener(_onControllerChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    widget.controller.detach();
    super.dispose();
  }

  /// Rebuilds only when the camera actually moved. Layer notifications are
  /// handled by the overlay's own `ListenableBuilder`, so toggling a layer
  /// never rebuilds the platform view.
  void _onControllerChanged() {
    final next = widget.controller.state;
    if (next == _camera || !mounted) return;
    setState(() => _camera = next);
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final overlay = widget.overlay;
    return Stack(
      children: [
        MapView(
          // A new controller means a new native map: recreating the platform
          // view guarantees onMapReady fires and the new controller attaches
          // instead of inheriting the previous screen's layers.
          key: ObjectKey(controller),
          styleString: widget.styleString,
          mapViewState: _camera,
          mapCommand: controller.commands,
          minZoom: controller.minZoom,
          maxZoom: controller.maxZoom,
          layerService: controller.layerService,
          onMapInitialized: widget.onMapInitialized,
          onMapReady: (native) => controller.attach(native).then((_) {
            if (mounted) widget.onMapReady?.call(native);
          }),
          onMapViewState: controller.cameraChanged,
          onTapResolved: widget.onTap,
          onLongPressResolved: widget.onLongPress,
          tapTolerance: widget.tapTolerance,
          myLocationEnabled: widget.myLocationEnabled,
          compassEnabled: widget.compassEnabled,
        ),
        if (overlay != null)
          Positioned.fill(
            child: ListenableBuilder(
              listenable: controller,
              builder: (context, _) => overlay(context, controller),
            ),
          ),
      ],
    );
  }
}
