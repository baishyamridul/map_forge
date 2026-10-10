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
    test('title prefers name-like properties, falls back to layer', () {
      expect(
        const SelectedFeature(
          layerId: 'villages_layer',
          properties: {'Vill_Name': 'Akahuto'},
        ).title,
        'Akahuto',
      );
      expect(const SelectedFeature(layerId: 'nh_layer').title, 'nh_layer');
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
