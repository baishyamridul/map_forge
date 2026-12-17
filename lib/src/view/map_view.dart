import 'dart:async';
import 'dart:math' show Point, max;

import 'package:flutter/material.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../commands/map_commands.dart';
import '../layers/map_layer_service.dart';
import '../models/map_point.dart';
import '../models/map_tap_result.dart';
import '../models/selected_feature.dart';
import '../state/map_view_state.dart';

typedef OnMapInitialized = void Function(MapLibreMapController controller);

/// Raw MapLibre view: owns the native controller, translates the inbound
/// [MapCommand] stream into camera moves, and reports camera state outward.
///
/// Taps can be forwarded raw ([MapView.onMapTap]) or resolved into the
/// topmost tappable feature ([MapView.onTapResolved]). Selection state, mode
/// routing, and layer setup still belong to the owning feature's Cubit; this
/// widget only resolves geometry.
///
/// Layer setup lives in [MapLayerService] (driven by the screen Cubit), not
/// here — this widget only forwards `onMapReady` once the style loads.
class MapView extends StatefulWidget {
  final String styleString;
  final OnMapInitialized? onMapInitialized;
  final MapViewState mapViewState;
  final Stream<MapCommand> mapCommand;

  final ValueChanged<MapViewState> onMapViewState;
  final double minZoom;
  final double maxZoom;

  final OnMapInitialized? onMapReady;

  /// Raw tap events, forwarded untouched when [onTapResolved] is not set.
  /// Ignored otherwise so a tap is never handled twice.
  final OnMapClickCallback? onMapTap;

  /// Performs tap resolution. Required for [onTapResolved]; when absent the
  /// widget forwards raw taps through [onMapTap].
  final MapLayerService? layerService;

  /// Resolved tap callback: always carries the tap coordinates, plus the
  /// topmost tappable feature (or null when the tap hit nothing).
  ///
  /// Resolution is asynchronous but strictly ordered: taps are delivered in
  /// the order they occurred. Takes precedence over [onMapTap].
  final ValueChanged<MapTapResult>? onTapResolved;

  /// Raw long-press events, forwarded untouched when [onLongPressResolved]
  /// is not set.
  final OnMapClickCallback? onMapLongPress;

  /// Resolved long-press callback, same contract as [onTapResolved].
  final ValueChanged<MapTapResult>? onLongPressResolved;

  /// Tap hit radius in logical pixels. Scaled by the device pixel ratio on
  /// Android, whose controller reports physical pixels; iOS reports points.
  final double tapTolerance;

  /// Enables the native location component. The app still owns the permission
  /// request and any controls.
  final bool myLocationEnabled;

  /// Shows the native compass while the map is rotated.
  final bool compassEnabled;

  const MapView({
    super.key,
    this.styleString = "https://demotiles.maplibre.org/style.json",
    this.onMapInitialized,
    this.onMapReady,
    required this.mapViewState,
    required this.mapCommand,
    required this.onMapViewState,
    this.minZoom = 4.0,
    this.maxZoom = 22.0,
    this.onMapTap,
    this.layerService,
    this.onTapResolved,
    this.onMapLongPress,
    this.onLongPressResolved,
    this.tapTolerance = 10.0,
    this.myLocationEnabled = true,
    this.compassEnabled = true,
  });

  @override
  State<MapView> createState() => _MapViewState();

  /// Converts a native tap point into logical view coordinates relative to
  /// this widget's top-left. [scale] is the device pixel ratio on Android and
  /// 1 elsewhere (see `_MapViewState._tapScale`).
  @visibleForTesting
  static Offset logicalTapPoint(Point<double> point, {required double scale}) {
    return Offset(point.x / scale, point.y / scale);
  }
}

class _MapViewState extends State<MapView> {
  MapLibreMapController? _mapController;

  StreamSubscription<MapCommand>? _mapCommand;

  /// Resolutions run in tap order: a slow query delays later taps instead of
  /// dropping them, so a fast measure sequence keeps every point.
  Future<void> _tapQueue = Future.value();

  /// True while the native location component drives the camera; parent
  /// camera snapshots are then echoes of the follow animation, not intents.
  bool _userTracking = false;

  @override
  void initState() {
    super.initState();
    _mapCommand = widget.mapCommand.listen(_handleMapCommands);
  }

  @override
  void dispose() {
    _mapCommand?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant MapView oldWidget) {
    super.didUpdateWidget(oldWidget);

    // Re-subscribe when the parent swaps streams (e.g. navigating between map
    // screens); otherwise the widget keeps listening to the old screen's
    // stream and its controls silently stop working.
    if (widget.mapCommand != oldWidget.mapCommand) {
      _mapCommand?.cancel();
      _mapCommand = widget.mapCommand.listen(_handleMapCommands);
    }

    final controller = _mapController;
    if (controller == null) return;

    if (widget.styleString != oldWidget.styleString) {
      unawaited(controller.setStyle(widget.styleString));
    }

    if (widget.mapViewState != oldWidget.mapViewState) {
      _syncCamera(widget.mapViewState);
    }
  }

  /// Applies an externally pushed camera snapshot. Compares against the live
  /// native camera first, so the snapshot echoed by `onMapViewState` does not
  /// bounce back into another camera move. Ignored while the location
  /// component owns the camera, otherwise a stale echo would rewind the
  /// follow animation.
  void _syncCamera(MapViewState next) {
    final controller = _mapController;
    if (controller == null || _userTracking) return;
    final live = controller.cameraPosition;
    if (live != null && _sameCamera(live, next)) return;
    unawaited(
      controller.moveCamera(
        CameraUpdate.newCameraPosition(next.cameraPosition),
      ),
    );
  }

  static bool _sameCamera(CameraPosition live, MapViewState next) {
    const epsilon = 1e-6;
    return (live.zoom - next.zoom).abs() < epsilon &&
        (live.tilt - next.tilt).abs() < epsilon &&
        (live.bearing - next.bearing).abs() < epsilon &&
        (live.target.latitude - next.center.latitude).abs() < epsilon &&
        (live.target.longitude - next.center.longitude).abs() < epsilon;
  }

  /// Resolves a tap into the topmost tappable feature. Without a resolver the
  /// raw event is forwarded unchanged. The tap itself is always delivered —
  /// a null [MapTapResult.feature] only means the map was empty.
  Future<void> _handleTap(Point<double> point, LatLng latLng) {
    return _handlePress(
      point,
      latLng,
      resolved: widget.onTapResolved,
      raw: widget.onMapTap,
    );
  }

  /// Long-press counterpart of [_handleTap].
  Future<void> _handleLongPress(Point<double> point, LatLng latLng) {
    return _handlePress(
      point,
      latLng,
      resolved: widget.onLongPressResolved,
      raw: widget.onMapLongPress,
    );
  }

  Future<void> _handlePress(
    Point<double> point,
    LatLng latLng, {
    required ValueChanged<MapTapResult>? resolved,
    required OnMapClickCallback? raw,
  }) {
    if (resolved == null) {
      raw?.call(point, latLng);
      return Future.value();
    }
    _tapQueue = _tapQueue
        .then((_) => _resolveTap(point, latLng, resolved))
        .catchError((_) {});
    return _tapQueue;
  }

  Future<void> _resolveTap(
    Point<double> point,
    LatLng latLng,
    ValueChanged<MapTapResult> onTapResolved,
  ) async {
    final mapPoint = MapPoint(
      latitude: latLng.latitude,
      longitude: latLng.longitude,
    );
    final scale = _tapScale();
    final screenPoint = MapView.logicalTapPoint(point, scale: scale);
    final controller = _mapController;
    final service = widget.layerService;

    SelectedFeature? feature;
    if (controller != null && service != null) {
      final tolerance = widget.tapTolerance * scale;
      final rect = Rect.fromLTRB(
        point.x - tolerance,
        point.y - tolerance,
        point.x + tolerance,
        point.y + tolerance,
      );
      try {
        feature = await service.featureAt(
          controller,
          point: mapPoint,
          rect: rect,
        );
      } catch (_) {
        // Resolution must never swallow the tap itself.
      }
    }

    if (!mounted) return;
    onTapResolved(
      MapTapResult(point: mapPoint, screenPoint: screenPoint, feature: feature),
    );
  }

  /// Android's controller reports physical pixels, so both the hit tolerance
  /// and the reported screen point are scaled by the device pixel ratio; iOS
  /// reports points, where the raw value already applies.
  double _tapScale() {
    final isAndroid = Theme.of(context).platform == TargetPlatform.android;
    return isAndroid ? MediaQuery.devicePixelRatioOf(context) : 1.0;
  }

  @override
  Widget build(BuildContext context) {
    return MapLibreMap(
      styleString: widget.styleString,
      onMapCreated: (controller) {
        _mapController = controller;
        widget.onMapInitialized?.call(controller);
      },
      onStyleLoadedCallback: _onStyleLoaded,
      minMaxZoomPreference: MinMaxZoomPreference(
        widget.minZoom,
        widget.maxZoom,
      ),
      initialCameraPosition: CameraPosition(
        target: widget.mapViewState.center.latLng,
        zoom: widget.mapViewState.zoom,
        tilt: widget.mapViewState.tilt,
        bearing: widget.mapViewState.bearing,
      ),
      onCameraIdle: _onCameraChanged,
      onMapClick: _handleTap,
      onMapLongClick: _handleLongPress,
      trackCameraPosition: true,
      myLocationEnabled: widget.myLocationEnabled,
      compassEnabled: widget.compassEnabled,
      tiltGesturesEnabled: true,
      rotateGesturesEnabled: true,
      logoEnabled: false,
      featureTapsTriggersMapClick: true,
    );
  }

  /// Translates one [MapCommand] from the Cubit's broadcast stream into a
  /// native camera call. Silently drops commands arriving before
  /// `onMapCreated` has supplied a controller.
  Future<void> _handleMapCommands(MapCommand mapCommand) async {
    final controller = _mapController;
    if (controller == null) return;

    switch (mapCommand) {
      case AnimateTo():
        await controller.animateCamera(
          CameraUpdate.newCameraPosition(
            CameraPosition(
              target: mapCommand.target.latLng,
              zoom: mapCommand.zoom,
              tilt: mapCommand.tilt ?? controller.cameraPosition?.tilt ?? 0.0,
              bearing:
                  mapCommand.bearing ??
                  controller.cameraPosition?.bearing ??
                  0.0,
            ),
          ),
        );

      case MoveTo():
        await controller.moveCamera(
          CameraUpdate.newLatLng(mapCommand.target.latLng),
        );

      case ControlChanges():
        // instead of the widget snapshot to avoid stale mid-glide targets.
        await controller.animateCamera(
          CameraUpdate.newCameraPosition(
            CameraPosition(
              target:
                  _mapController?.cameraPosition?.target ??
                  widget.mapViewState.center.latLng,
              tilt:
                  mapCommand.tilt ??
                  _mapController?.cameraPosition?.tilt ??
                  widget.mapViewState.tilt,
              zoom:
                  mapCommand.zoom ??
                  _mapController?.cameraPosition?.zoom ??
                  widget.mapViewState.zoom,
              bearing:
                  mapCommand.bearing ??
                  _mapController?.cameraPosition?.bearing ??
                  widget.mapViewState.bearing,
            ),
          ),
        );
      case ResetCamera():
        await controller.moveCamera(
          CameraUpdate.newCameraPosition(
            CameraPosition(
              target: mapCommand.mapViewState.center.latLng,
              tilt: mapCommand.mapViewState.tilt,
              zoom: mapCommand.mapViewState.zoom,
              bearing: mapCommand.mapViewState.bearing,
            ),
          ),
        );
        break;
      case TrackUserLocation():
        await _setUserTracking(controller, mapCommand.enabled);
        break;
    }
  }

  /// Closest zoom applied when focusing the user; an already closer camera
  /// keeps its zoom so a manual zoom-in is never thrown away.
  static const double _userFocusZoom = 15;

  /// Drives the native location tracking mode. Enabling also jumps the camera
  /// to the last known fix so the map focuses on the device immediately,
  /// while tracking mode keeps recentering it as new fixes arrive.
  ///
  /// Failures (missing permission, location services disabled) are swallowed
  /// with a log: the map keeps working, and the host app owns permission
  /// prompts and messaging.
  Future<void> _setUserTracking(
    MapLibreMapController controller,
    bool enabled,
  ) async {
    try {
      await controller.updateMyLocationTrackingMode(
        enabled ? MyLocationTrackingMode.tracking : MyLocationTrackingMode.none,
      );
      _userTracking = enabled;
      if (!enabled) return;

      // Tracking only recenters once a fix arrives; a cached fix makes the
      // button feel immediate and gives the animation a starting point.
      final target = await controller.requestMyLocationLatLng();
      if (target == null) return;

      final live = controller.cameraPosition;
      final zoom = max(
        live?.zoom ?? widget.mapViewState.zoom,
        _userFocusZoom,
      ).toDouble();
      await controller.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: target,
            zoom: zoom,
            tilt: live?.tilt ?? widget.mapViewState.tilt,
            bearing: live?.bearing ?? widget.mapViewState.bearing,
          ),
        ),
      );
    } catch (error) {
      debugPrint('map_forge: user tracking unavailable: $error');
    }
  }

  /// Reads the live native camera position on every camera-idle event and
  /// forwards it as [MapViewState], keeping the Cubit's snapshot (and hence
  /// the zoom/tilt/bearing buttons) in sync with gesture-driven moves.
  Future<void> _onCameraChanged() async {
    final controller = _mapController;
    if (controller == null) return;
    final cameraPosition = controller.cameraPosition;

    if (cameraPosition?.target == null) return;

    final newState = MapViewState(
      center: MapPoint(
        latitude: cameraPosition!.target.latitude,
        longitude: cameraPosition.target.longitude,
      ),
      zoom: cameraPosition.zoom,
      tilt: cameraPosition.tilt,
      bearing: cameraPosition.bearing,
    );

    widget.onMapViewState(newState);
  }

  Future<void>? _styleSetupFuture;

  /// Coalesces rapid style-loaded callbacks: only one [_setupStyle] runs at
  /// a time, and the guard resets when it completes so later reloads re-run.
  void _onStyleLoaded() {
    _styleSetupFuture ??= _setupStyle().whenComplete(() {
      _styleSetupFuture = null;
    });
  }

  /// Forwards the ready controller to the parent exactly once per style
  /// load. Layer setup itself is the Cubit's job (see `ensureBaseLayers`),
  /// triggered from the parent's `onMapReady` callback.
  Future<void> _setupStyle() async {
    final controller = _mapController;
    if (controller == null) return;
    widget.onMapReady?.call(controller);
  }
}
