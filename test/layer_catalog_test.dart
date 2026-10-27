import 'package:flutter_test/flutter_test.dart';
import 'package:map_forge/map_forge.dart';

void main() {
  group('joinCatalog', () {
    Map<String, dynamic> doc({
      Map<String, dynamic> sharedSources = const {},
      Map<String, dynamic>? featureSections,
    }) => {
      'variables': {'tileHost': 'https://tiles.example'},
      'shared': {'sources': sharedSources},
      'features': featureSections ?? {},
    };

    Map<String, dynamic> geojsonSource() => {
      'type': 'geojson',
      'data': '{tileHost}/data.geojson',
    };

    Map<String, dynamic> layer(String id, String sourceId) => {
      'id': id,
      'sourceId': sourceId,
      'group': 'overlays',
      'kind': 'circle',
      'paint': {'circleRadius': 4.0},
    };

    Map<String, dynamic> heatLayer(
      String id,
      String sourceId,
      dynamic weight,
    ) => {
      'id': id,
      'sourceId': sourceId,
      'group': 'overlays',
      'kind': 'heatmap',
      'paint': {'heatmapWeight': weight},
    };

    Map<String, dynamic> fillLayer(String id, String sourceId, dynamic color) =>
        {
          'id': id,
          'sourceId': sourceId,
          'group': 'overlays',
          'kind': 'fill',
          'paint': {'fillColor': color, 'fillOpacity': 0.55},
        };

    Map<String, dynamic> featureSection({
      Map<String, dynamic> sources = const {},
      required List<Map<String, dynamic>> layers,
    }) => {'sources': sources, 'layers': layers};

    test('joins feature layers with shared sources', () {
      final defs = AssetLayerCatalog.joinCatalog(
        catalogDoc: doc(
          sharedSources: {'shared': geojsonSource()},
          featureSections: {
            'map': featureSection(
              layers: [layer('a', 'shared'), layer('b', 'shared')],
            ),
          },
        ),
      );

      expect(defs.map((d) => d.id), ['a', 'b']);
      expect(defs[0].source, defs[1].source);
      expect(
        (defs[0].source as dynamic).toString(),
        contains('https://tiles.example/data.geojson'),
      );
    });

    test('stamps the owning feature on each definition', () {
      final defs = AssetLayerCatalog.joinCatalog(
        catalogDoc: doc(
          sharedSources: {'shared': geojsonSource()},
          featureSections: {
            'map': featureSection(layers: [layer('a', 'shared')]),
          },
        ),
      );

      expect(defs.single.feature, 'map');
    });

    test('two features share one villages-like source object', () {
      final defs = AssetLayerCatalog.joinCatalog(
        catalogDoc: doc(
          sharedSources: {'villages': geojsonSource()},
          featureSections: {
            'map': featureSection(layers: [layer('circles', 'villages')]),
            'school': featureSection(layers: [layer('labels', 'villages')]),
          },
        ),
      );

      expect(defs.map((d) => d.id), ['circles', 'labels']);
      expect(defs[0].source, same(defs[1].source));
    });

    test('rejects cross-feature source references', () {
      expect(
        () => AssetLayerCatalog.joinCatalog(
          catalogDoc: doc(
            featureSections: {
              'map': featureSection(
                sources: {'nh': geojsonSource()},
                layers: [layer('line', 'nh')],
              ),
              'school': featureSection(layers: [layer('sneaky', 'nh')]),
            },
          ),
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('school'),
          ),
        ),
      );
    });

    test('rejects sources shadowing shared ids', () {
      expect(
        () => AssetLayerCatalog.joinCatalog(
          catalogDoc: doc(
            sharedSources: {'shared': geojsonSource()},
            featureSections: {
              'map': featureSection(
                sources: {'shared': geojsonSource()},
                layers: [layer('a', 'shared')],
              ),
            },
          ),
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects layers referencing unknown sources', () {
      expect(
        () => AssetLayerCatalog.joinCatalog(
          catalogDoc: doc(
            featureSections: {
              'map': featureSection(layers: [layer('a', 'missing')]),
            },
          ),
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects duplicate layer ids within one feature', () {
      expect(
        () => AssetLayerCatalog.joinCatalog(
          catalogDoc: doc(
            sharedSources: {'shared': geojsonSource()},
            featureSections: {
              'map': featureSection(
                layers: [layer('a', 'shared'), layer('a', 'shared')],
              ),
            },
          ),
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('allows the same layer id in different features', () {
      final defs = AssetLayerCatalog.joinCatalog(
        catalogDoc: doc(
          sharedSources: {'shared': geojsonSource()},
          featureSections: {
            'map': featureSection(layers: [layer('a', 'shared')]),
            'school': featureSection(layers: [layer('a', 'shared')]),
          },
        ),
      );

      expect(defs.map((d) => '${d.feature}:${d.id}'), ['map:a', 'school:a']);
    });

    test('rasterTiles scheme parses xyz/tms and defaults to xyz', () {
      Map<String, dynamic> rasterSource([dynamic scheme]) => {
        'type': 'rasterTiles',
        'tiles': ['{tileHost}/{z}/{x}/{y}.png'],
        'scheme': ?scheme,
      };
      Map<String, dynamic> rasterLayer(String id, String sourceId) => {
        'id': id,
        'sourceId': sourceId,
        'group': 'base',
        'kind': 'raster',
      };
      List<LayerDefinition> parse(Map<String, dynamic> source) =>
          AssetLayerCatalog.joinCatalog(
            catalogDoc: doc(
              sharedSources: {'sat': source},
              featureSections: {
                'map': featureSection(
                  layers: [rasterLayer('sat_layer', 'sat')],
                ),
              },
            ),
          );

      String schemeOf(Map<String, dynamic> source) =>
          (parse(source).single.source as RasterTilesSource).scheme ?? '';

      expect(schemeOf(rasterSource()), 'xyz');
      expect(schemeOf(rasterSource('xyz')), 'xyz');
      expect(schemeOf(rasterSource('tms')), 'tms');
    });

    test('rasterTiles scheme rejects invalid values', () {
      Map<String, dynamic> rasterLayer(String id, String sourceId) => {
        'id': id,
        'sourceId': sourceId,
        'group': 'base',
        'kind': 'raster',
      };
      for (final bad in ['garbage', 'XYZ', 'TMS', '', 42, true]) {
        expect(
          () => AssetLayerCatalog.joinCatalog(
            catalogDoc: doc(
              sharedSources: {
                'sat': {
                  'type': 'rasterTiles',
                  'tiles': ['https://tiles.example/{z}/{x}/{y}.png'],
                  'scheme': bad,
                },
              },
              featureSections: {
                'map': featureSection(
                  layers: [rasterLayer('sat_layer', 'sat')],
                ),
              },
            ),
          ),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              contains('scheme'),
            ),
          ),
          reason: 'scheme $bad',
        );
      }
    });

    test('heatmapWeight accepts numbers and expressions', () {
      List<LayerDefinition> parse(dynamic weight) =>
          AssetLayerCatalog.joinCatalog(
            catalogDoc: doc(
              sharedSources: {'shared': geojsonSource()},
              featureSections: {
                'map': featureSection(
                  layers: [heatLayer('h', 'shared', weight)],
                ),
              },
            ),
          );

      expect(parse(0.8).single.heatmapWeight, 0.8);
      expect(
        parse([
          "interpolate",
          ["linear"],
          ["get", "pop2"],
          0,
          0,
          500000,
          1.0,
        ]).single.heatmapWeight,
        [
          "interpolate",
          ["linear"],
          ["get", "pop2"],
          0,
          0,
          500000,
          1.0,
        ],
      );
    });

    test('heatmapWeight rejects garbage values', () {
      for (final bad in [
        'heavy',
        true,
        [],
        [42],
        {'op': 'get'},
      ]) {
        expect(
          () => AssetLayerCatalog.joinCatalog(
            catalogDoc: doc(
              sharedSources: {'shared': geojsonSource()},
              featureSections: {
                'map': featureSection(layers: [heatLayer('h', 'shared', bad)]),
              },
            ),
          ),
          throwsA(isA<FormatException>()),
          reason: 'weight $bad',
        );
      }
    });
    test('fillColor accepts strings and expressions', () {
      List<LayerDefinition> parse(dynamic color) =>
          AssetLayerCatalog.joinCatalog(
            catalogDoc: doc(
              sharedSources: {'shared': geojsonSource()},
              featureSections: {
                'map': featureSection(
                  layers: [fillLayer('f', 'shared', color)],
                ),
              },
            ),
          );

      expect(parse('#22c55e').single.fillColor, '#22c55e');
      expect(
        parse([
          "interpolate",
          ["linear"],
          ["get", "pop"],
          0,
          "#22c55e",
        ]).single.fillColor,
        [
          "interpolate",
          ["linear"],
          ["get", "pop"],
          0,
          "#22c55e",
        ],
      );
      for (final bad in [
        '',
        true,
        42,
        [],
        [42],
        {'op': 'get'},
      ]) {
        expect(
          () => AssetLayerCatalog.joinCatalog(
            catalogDoc: doc(
              sharedSources: {'shared': geojsonSource()},
              featureSections: {
                'map': featureSection(layers: [fillLayer('f', 'shared', bad)]),
              },
            ),
          ),
          throwsA(isA<FormatException>()),
          reason: 'color $bad',
        );
      }
    });
  });

  group('label and toggleable', () {
    List<LayerDefinition> parse(Map<String, dynamic> layer) =>
        AssetLayerCatalog.joinCatalog(
          catalogDoc: {
            'shared': {
              'sources': {
                'shared': {
                  'type': 'geojson',
                  'data': 'https://tiles.example/data.geojson',
                },
              },
            },
            'features': {
              'map': {
                'layers': [
                  {
                    'id': 'a',
                    'sourceId': 'shared',
                    'group': 'overlays',
                    'kind': 'circle',
                    ...layer,
                  },
                ],
              },
            },
          },
        );

    test('defaults to toggleable with no label', () {
      final def = parse({}).single;
      expect(def.toggleable, isTrue);
      expect(def.label, isNull);
    });

    test('honors explicit label and toggleable false', () {
      final def = parse({'label': 'Maize Cover', 'toggleable': false}).single;
      expect(def.label, 'Maize Cover');
      expect(def.toggleable, isFalse);
    });

    test('tappable defaults true and honors explicit false', () {
      expect(parse({}).single.tappable, isTrue);
      expect(parse({'tappable': false}).single.tappable, isFalse);
    });
  });

  group('LayerDefinition.copyWith', () {
    test('preserves heatmap ramp and intensity on opacity repaint', () {
      const def = LayerDefinition(
        id: 'h',
        sourceId: 's',
        group: 'overlays',
        feature: 'map',
        kind: LayerKind.heatmap,
        heatmapColor: [
          'interpolate',
          ['linear'],
          ['heatmap-density'],
          0,
          'transparent',
        ],
        heatmapIntensity: 1.2,
        heatmapOpacity: 1.0,
      );
      final repainted = def.copyWith(heatmapOpacity: 0.5);
      expect(repainted.heatmapOpacity, 0.5);
      expect(repainted.heatmapColor, def.heatmapColor);
      expect(repainted.heatmapIntensity, 1.2);
    });

    test('repaints line, circle, symbol and fill paint', () {
      const def = LayerDefinition(
        id: 'l',
        sourceId: 's',
        group: 'overlays',
        feature: 'map',
        kind: LayerKind.line,
      );
      final repainted = def.copyWith(
        lineColor: '#ff0000',
        lineWidth: 5,
        lineOpacity: 0.3,
        label: 'Roads',
        tappable: false,
      );
      expect(repainted.lineColor, '#ff0000');
      expect(repainted.lineWidth, 5);
      expect(repainted.lineOpacity, 0.3);
      expect(repainted.label, 'Roads');
      expect(repainted.tappable, isFalse);
    });
  });

  group('screens', () {
    Map<String, dynamic> catalog({
      Map<String, dynamic>? screens,
      Map<String, dynamic> variables = const {
        'tileHost': 'https://tiles.example',
      },
      Map<String, dynamic>? extraLayer,
    }) => {
      'variables': variables,
      'shared': {
        'sources': {
          'shared': {'type': 'geojson', 'data': '{tileHost}/data.geojson'},
        },
      },
      'features': {
        'school': {
          'layers': [
            {
              'id': 'a',
              'sourceId': 'shared',
              'group': 'base',
              'kind': 'circle',
              ...?extraLayer,
            },
          ],
        },
      },
      'screens': ?screens,
    };

    ParsedCatalog parse(Map<String, dynamic> doc, {bool strictKeys = false}) =>
        AssetLayerCatalog.parseCatalog(catalogDoc: doc, strictKeys: strictKeys);

    test('parses camera, zoom bounds, features and groups', () {
      final parsed = parse(
        catalog(
          screens: {
            'school': {
              'camera': {
                'center': [93.75, 25.55],
                'zoom': 12,
                'tilt': 30,
                'bearing': 45,
              },
              'minZoom': 6,
              'maxZoom': 18,
              'features': ['school'],
              'groups': ['base', 'overlays'],
            },
          },
        ),
      );

      final screen = parsed.screens['school']!;
      expect(screen.name, 'school');
      expect(screen.center.latitude, 25.55);
      expect(screen.center.longitude, 93.75);
      expect(screen.camera.zoom, 12);
      expect(screen.camera.tilt, 30);
      expect(screen.camera.bearing, 45);
      expect(screen.minZoom, 6);
      expect(screen.maxZoom, 18);
      expect(screen.includesFeature('school'), isTrue);
      expect(screen.includesFeature('map'), isFalse);
      expect(screen.loadsGroup('overlays'), isTrue);
      expect(screen.loadsGroup('other'), isFalse);
      expect(parsed.definitions.single.id, 'a');
    });

    test('absent screens means no screen configs', () {
      final parsed = parse(catalog());
      expect(parsed.screens, isEmpty);
      expect(parsed.definitions.single.id, 'a');
    });

    test('empty camera falls back to MapViewState defaults', () {
      final screen = parse(catalog(screens: {'school': <String, dynamic>{}}))
          .screens['school']!;
      expect(screen.camera, const MapViewState());
      expect(screen.features, isEmpty);
      expect(screen.groups, isEmpty);
      expect(screen.includesFeature('anything'), isTrue);
    });

    test('substitutes variables inside screen values', () {
      final screen = parse(
        catalog(
          variables: {'tileHost': 'https://tiles.example', 'baseGroup': 'base'},
          screens: {
            'school': {
              'features': ['{baseGroup}'],
              'groups': ['{baseGroup}', 'overlays'],
            },
          },
        ),
      ).screens['school']!;

      expect(screen.features, ['base']);
      expect(screen.groups, ['base', 'overlays']);
    });

    test('rejects malformed camera centers', () {
      for (final center in [
        'lng,lat',
        [1],
        [1, 2, 3],
        ['a', 2],
        [1, null],
      ]) {
        expect(
          () => parse(
            catalog(
              screens: {
                'school': {
                  'camera': {'center': center},
                },
              },
            ),
          ),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              contains('camera.center'),
            ),
          ),
          reason: 'center $center',
        );
      }
    });

    test('rejects non-numeric camera and zoom values', () {
      for (final field in ['zoom', 'tilt', 'bearing']) {
        expect(
          () => parse(
            catalog(
              screens: {
                'school': {
                  'camera': {field: 'twelve'},
                },
              },
            ),
          ),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              contains(field),
            ),
          ),
          reason: field,
        );
      }
      expect(
        () => parse(
          catalog(
            screens: {
              'school': {'minZoom': 'six'},
            },
          ),
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('minZoom'),
          ),
        ),
      );
    });

    test('rejects non-string feature/group lists', () {
      expect(
        () => parse(
          catalog(
            screens: {
              'school': {'features': 'school'},
            },
          ),
        ),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => parse(
          catalog(
            screens: {
              'school': {
                'groups': [1, 2],
              },
            },
          ),
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects a non-object screens node or screen entry', () {
      expect(
        () => parse(catalog(screens: null)..['screens'] = 'nope'),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => parse(catalog(screens: {'school': 'nope'})),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('strictKeys', () {
    Map<String, dynamic> catalog({
      Map<String, dynamic>? layer,
      Map<String, dynamic>? source,
      Map<String, dynamic>? screen,
    }) => {
      'shared': {
        'sources': {
          'shared': {
            'type': 'geojson',
            'data': 'https://tiles.example/data.geojson',
            ...?source,
          },
        },
      },
      'features': {
        'map': {
          'layers': [
            {
              'id': 'a',
              'sourceId': 'shared',
              'group': 'overlays',
              'kind': 'circle',
              ...?layer,
            },
          ],
        },
      },
      if (screen != null) 'screens': {'map': screen},
    };

    ParsedCatalog parse(Map<String, dynamic> doc, {required bool strictKeys}) =>
        AssetLayerCatalog.parseCatalog(catalogDoc: doc, strictKeys: strictKeys);

    test('ignores unknown keys by default', () {
      final parsed = parse(
        catalog(
          layer: {'lineColour': '#fff'},
          source: {'attributionUrl': 'x'},
          screen: {'cameraa': {}},
        ),
        strictKeys: false,
      );
      expect(parsed.definitions.single.id, 'a');
      expect(parsed.screens['map'], isNotNull);
    });

    test('rejects unknown layer keys when enabled', () {
      expect(
        () => parse(catalog(layer: {'lineColour': '#fff'}), strictKeys: true),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('lineColour'),
          ),
        ),
      );
    });

    test('rejects unknown paint keys when enabled', () {
      expect(
        () => parse(
          catalog(
            layer: {
              'paint': {'circleRadius': 4, 'circleRadii': 8},
            },
          ),
          strictKeys: true,
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('circleRadii'),
          ),
        ),
      );
    });

    test('rejects unknown source keys when enabled', () {
      expect(
        () => parse(catalog(source: {'attributionUrl': 'x'}), strictKeys: true),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('attributionUrl'),
          ),
        ),
      );
    });

    test('rejects unknown screen keys when enabled', () {
      expect(
        () => parse(catalog(screen: {'cameraa': {}}), strictKeys: true),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('cameraa'),
          ),
        ),
      );
    });

    test('rejects unknown camera keys when enabled', () {
      expect(
        () => parse(
          catalog(
            screen: {
              'camera': {'zoomm': 12},
            },
          ),
          strictKeys: true,
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('zoomm'),
          ),
        ),
      );
    });

    test('accepts a fully known catalog when enabled', () {
      final parsed = parse(
        catalog(
          layer: {
            'paint': {'circleRadius': 4, 'circleColor': '#fff'},
            'label': 'Villages',
            'tappable': true,
          },
          source: {'attribution': 'Example'},
          screen: {
            'camera': {
              'center': [93.75, 25.55],
              'zoom': 12,
            },
            'minZoom': 6,
            'maxZoom': 18,
            'features': ['map'],
            'groups': ['overlays'],
          },
        ),
        strictKeys: true,
      );
      expect(parsed.screens['map']!.camera.zoom, 12);
    });
  });
}
