import 'dart:math' show Point;

import 'package:flutter_test/flutter_test.dart';
import 'package:map_forge/map_forge.dart';

void main() {
  group('MapPoint', () {
    test('value equality and fromLatLong helper', () {
      const a = MapPoint(latitude: 25.5, longitude: 93.7);
      expect(a, MapPoint.fromLatLong(25.5, 93.7));
      expect(a, isNot(const MapPoint(latitude: 25.5, longitude: 93.8)));
    });
  });

  group('MapBoundingBox', () {
    test('value equality', () {
      const a = MapBoundingBox(west: 1, south: 2, east: 3, north: 4);
      expect(a, const MapBoundingBox(west: 1, south: 2, east: 3, north: 4));
    });
  });

  group('MapViewState', () {
    test('copyWith replaces only given fields', () {
      const state = MapViewState();
      final moved = state.copyWith(zoom: 12);
      expect(moved.zoom, 12);
      expect(moved.center, state.center);
      expect(moved, isNot(state));
    });
  });

  group('SelectedFeature', () {
    const point = MapPoint(latitude: 25.6, longitude: 94.1);

    test('title prefers name-like properties, falls back to layer label', () {
      expect(
        const SelectedFeature(
          layerId: 'villages_layer',
          layerLabel: 'Villages',
          point: point,
          properties: {'name': 'Akahuto'},
        ).title,
        'Akahuto',
      );
      expect(
        const SelectedFeature(
          layerId: 'villages_layer',
          layerLabel: 'Villages',
          point: point,
          properties: {'Vill_Name': 'Akahuto'},
        ).title,
        'Villages',
      );
      expect(
        const SelectedFeature(layerId: 'nh_layer', point: point).displayLabel,
        'nh_layer',
      );
    });

    test('carries the tap coordinates', () {
      const feature = SelectedFeature(layerId: 'nh_layer', point: point);
      expect(feature.point, point);
    });
  });

  group('MapTapResult', () {
    test('always carries a point and screen position, feature is optional', () {
      const point = MapPoint(latitude: 1, longitude: 2);
      const result = MapTapResult(point: point, screenPoint: Offset(10, 20));
      expect(result.feature, isNull);
      expect(result.point, point);
      expect(result.screenPoint, const Offset(10, 20));
    });
  });

  group('MapView.logicalTapPoint', () {
    test('keeps logical points unchanged when the scale is 1', () {
      expect(
        MapView.logicalTapPoint(const Point(100, 50), scale: 1),
        const Offset(100, 50),
      );
    });

    test('converts Android physical pixels to logical points', () {
      expect(
        MapView.logicalTapPoint(const Point(300, 150), scale: 3),
        const Offset(100, 50),
      );
    });
  });

  group('MapCommand', () {
    test('command values carry their payloads', () {
      const target = MapPoint(latitude: 1, longitude: 2);
      const cmd = AnimateTo(target: target, zoom: 10);
      expect(cmd.target, target);
      expect(cmd.zoom, 10);
      expect(const MoveTo(target: target).target, target);
    });
  });
}
