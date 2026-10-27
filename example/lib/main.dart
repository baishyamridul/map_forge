import 'dart:async';

import 'package:flutter/material.dart';
import 'package:map_forge/map_forge.dart';

void main() => runApp(const ExampleApp());

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MapForge example',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF0F766E),
        useMaterial3: true,
      ),
      home: const MapScreen(),
    );
  }
}

/// One map screen in ~15 lines: a controller scoped to the catalog's
/// `nagaland` screen, the high-level view, and an overlay panel.
///
/// Everything else — camera, layer loading, tap resolution, toggles, opacity —
/// is driven by the controller. Adding a second screen is a new `screens` entry
/// plus a `MapForgeController(screen: ...)`.
class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  late final MapForgeController _map;
  MapTapResult? _lastTap;

  @override
  void initState() {
    super.initState();
    _map = MapForgeController(
      catalog: AssetLayerCatalog(
        catalogPath: 'assets/map/catalog.v1.json',
        // Turn on while authoring the catalog: unknown keys fail at load
        // instead of being ignored.
        // strictKeys: true,
      ),
      screen: 'nagaland',
    );
    // Seeds the screen camera before the native map exists.
    unawaited(_map.load());
  }

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('MapForge · ${_map.screen ?? 'catalog'}'),
        actions: [
          IconButton(
            tooltip: 'Reset camera',
            onPressed: _map.resetCamera,
            icon: const Icon(Icons.my_location),
          ),
        ],
      ),
      body: MapForgeView(
        controller: _map,
        onTap: (result) => setState(() => _lastTap = result),
        onLongPress: (result) => ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text('Long press at ${_coords(result.point)}')),
          ),
        overlay: (context, map) => Stack(
          children: [
            Positioned(
              top: 12,
              left: 12,
              right: 12,
              child: _TapCard(
                result: _lastTap,
                onClose: () => setState(() => _lastTap = null),
              ),
            ),
            Positioned(
              right: 12,
              bottom: 12,
              child: _LayerPanel(controller: map),
            ),
            Positioned(
              left: 12,
              bottom: 12,
              child: _CameraPad(controller: map),
            ),
          ],
        ),
      ),
    );
  }
}

String _coords(MapPoint point) =>
    '${point.latitude.toStringAsFixed(4)}, '
    '${point.longitude.toStringAsFixed(4)}';

/// Shows the tapped feature with its typed GeoJSON properties.
class _TapCard extends StatelessWidget {
  const _TapCard({required this.result, required this.onClose});

  final MapTapResult? result;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final result = this.result;
    final feature = result?.feature;

    return Card(
      elevation: 3,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        child: result == null
            ? Row(
                children: [
                  const Icon(Icons.touch_app_outlined),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Tap a town circle. Long-press anywhere for coordinates.',
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          feature?.title ?? 'No feature here',
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Dismiss',
                        visualDensity: VisualDensity.compact,
                        onPressed: onClose,
                        icon: const Icon(Icons.close, size: 18),
                      ),
                    ],
                  ),
                  if (feature != null) ...[
                    Text(
                      [
                        feature.displayLabel,
                        feature.layerId,
                        if (feature.featureId != null) '#${feature.featureId}',
                      ].join(' · '),
                      style: theme.textTheme.labelSmall,
                    ),
                    const SizedBox(height: 6),
                    for (final entry in feature.properties.entries.take(4))
                      Text(
                        '${entry.key}: ${entry.value}',
                        style: theme.textTheme.bodySmall,
                      ),
                  ],
                  const SizedBox(height: 6),
                  Text(
                    _coords(result.point),
                    style: theme.textTheme.labelSmall,
                  ),
                ],
              ),
      ),
    );
  }
}

/// Lists this screen's layers with a visibility switch and, when the kind has
/// one, an opacity slider. Both go straight through the controller.
class _LayerPanel extends StatelessWidget {
  const _LayerPanel({required this.controller});

  final MapForgeController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final layers = controller.layers;
    return Card(
      elevation: 3,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 260, maxHeight: 340),
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: Text('Layers', style: theme.textTheme.titleSmall),
              ),
              for (final def in layers)
                _LayerTile(controller: controller, def: def),
              if (controller.failures.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: Text(
                    '${controller.failures.length} layer(s) failed',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LayerTile extends StatelessWidget {
  const _LayerTile({required this.controller, required this.def});

  final MapForgeController controller;
  final LayerDefinition def;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final visible = controller.isVisible(def.id);
    final opacity = controller.opacityOf(def.id);
    final failure = controller.failureFor(def.id);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          title: Text(def.label ?? def.id, style: theme.textTheme.bodyMedium),
          subtitle: failure == null
              ? null
              : Text(
                  '$failure',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
          value: visible,
          onChanged: def.toggleable
              ? (value) => controller.setLayerVisible(def.id, value)
              : null,
        ),
        if (def.supportsOpacity && opacity != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Row(
              children: [
                const Icon(Icons.opacity, size: 16),
                Expanded(
                  child: Slider(
                    value: opacity.clamp(0.0, 1.0),
                    onChanged: (value) =>
                        controller.setLayerOpacity(def.id, value),
                  ),
                ),
                SizedBox(
                  width: 36,
                  child: Text(
                    '${(opacity * 100).round()}%',
                    textAlign: TextAlign.right,
                    style: theme.textTheme.labelSmall,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Camera intents, all emitted as commands — no native controller access.
class _CameraPad extends StatelessWidget {
  const _CameraPad({required this.controller});

  final MapForgeController controller;

  @override
  Widget build(BuildContext context) {
    double zoomBy(double delta) => (controller.state.zoom + delta).clamp(
      controller.minZoom,
      controller.maxZoom,
    );

    return Card(
      elevation: 3,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Zoom in',
            onPressed: () => controller.control(zoom: zoomBy(1)),
            icon: const Icon(Icons.add),
          ),
          IconButton(
            tooltip: 'Zoom out',
            onPressed: () => controller.control(zoom: zoomBy(-1)),
            icon: const Icon(Icons.remove),
          ),
          IconButton(
            tooltip: 'Fly to Kohima',
            onPressed: () => controller.animateTo(
              target: const MapPoint(latitude: 25.6751, longitude: 94.1115),
              zoom: 12,
            ),
            icon: const Icon(Icons.place_outlined),
          ),
        ],
      ),
    );
  }
}
