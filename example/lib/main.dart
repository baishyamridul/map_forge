import 'dart:async';

import 'package:flutter/material.dart';
import 'package:map_forge/map_forge.dart';

void main() => runApp(const ExampleApp());

/// Minimal standalone embedding: a [MapView] with a hardcoded camera,
/// a command stream, and snapshot/tap logging. No backend, no DI.
class ExampleApp extends StatefulWidget {
  const ExampleApp({super.key});

  @override
  State<ExampleApp> createState() => _ExampleAppState();
}

class _ExampleAppState extends State<ExampleApp> {
  final _commands = StreamController<MapCommand>.broadcast();

  @override
  void dispose() {
    _commands.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        appBar: AppBar(title: const Text('MapForge example')),
        body: MapView(
          mapViewState: const MapViewState(),
          mapCommand: _commands.stream,
          onMapViewState: (snapshot) => debugPrint('camera: $snapshot'),
          onMapTap: (point, _) {
            _commands.add(
              const AnimateTo(
                target: MapPoint(latitude: 25.55, longitude: 93.75),
                zoom: 10,
              ),
            );
          },
        ),
        floatingActionButton: FloatingActionButton(
          tooltip: 'Zoom in',
          onPressed: () => _commands.add(
            const ControlChanges(zoom: 10, tilt: null, bearing: null),
          ),
          child: const Icon(Icons.add),
        ),
      ),
    );
  }
}
