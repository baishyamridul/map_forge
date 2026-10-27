import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:map_forge/map_forge.dart';

/// Keeps the bundled example honest: the catalog is parsed with the same code
/// the app uses, so a broken asset fails CI instead of the demo.
void main() {
  test('example catalog parses and declares its screen', () {
    final file = File('example/assets/map/catalog.v1.json');
    expect(file.existsSync(), isTrue, reason: 'missing example catalog');

    final parsed = AssetLayerCatalog.parseCatalog(
      catalogDoc: jsonDecode(file.readAsStringSync()),
      strictKeys: true,
    );

    expect(parsed.definitions.map((d) => d.id), [
      'districts_fill',
      'districts_border',
      'towns_circles',
    ]);

    final screen = parsed.screens['nagaland'];
    expect(screen, isNotNull);
    expect(screen!.camera.zoom, 8.5);
    expect(screen.center.latitude, 25.7);
    expect(screen.center.longitude, 94.1);
    expect(screen.minZoom, 5);
    expect(screen.maxZoom, 16);
    expect(screen.features, ['nagaland']);
    // Variable substitution reaches screen values.
    expect(screen.groups, ['places']);

    final towns = parsed.definitions.last;
    expect(towns.eager, isTrue);
    expect(towns.tappable, isTrue);
    expect(towns.label, 'Towns');
    expect(towns.source, isA<GeoJsonSource>());
  });
}
