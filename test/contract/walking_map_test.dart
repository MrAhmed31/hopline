import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hopline/domain/shared_location.dart';
import 'package:hopline/routing/walking_map.dart';

void main() {
  test('location coordinates round-trip and malformed pins are refused', () {
    final point = SharedLocation.fromCoordinates(33.7138599, 73.0245564)!;
    expect(point.message, 'geo:33.713860,73.024556');
    expect(SharedLocation.fromMessage(point.message)?.message, point.message);
    for (final bad in [
      'geo:NaN,0',
      'geo:0,Infinity',
      'geo:91,0',
      'geo:0,181',
      'geo:33,73?query=other',
      'Meet at geo:33,73',
    ]) {
      expect(SharedLocation.fromMessage(bad), isNull, reason: bad);
    }
  });

  test(
    'walking directions follow a connected path and respect one-way links',
    () {
      final map = WalkingMap.decode('''
      {"bounds":[-1,-1,1,1],
       "nodes":[[0,0],[0,0.001],[0.001,0.001],[0.001,0.002]],
       "paths":[[0,1,"East Path",1],[1,2,"North Path",0],[2,3,"Upper Path",0]]}
    ''');
      final origin = SharedLocation.fromCoordinates(0, 0.0005)!;
      final destination = SharedLocation.fromCoordinates(0.001, 0.0015)!;
      final route = map.route(origin, destination)!;
      expect(route.meters, closeTo(222, 1));
      expect(route.steps.map((step) => step.instruction), [
        'Head east on East Path',
        'Turn left onto North Path',
        'Turn right onto Upper Path',
      ]);
      expect(map.route(destination, origin), isNull);
      expect(
        map.route(origin, SharedLocation.fromCoordinates(0.002, 0.002)!),
        isNull,
      );
    },
  );

  test(
    'bundled data routes between two points near Air University offline',
    () {
      final map = WalkingMap.decode(File(WalkingMap.asset).readAsStringSync());
      final origin = SharedLocation.fromMessage('geo:33.7136523,73.0256848')!;
      final destination = SharedLocation.fromMessage(
        'geo:33.7138599,73.0245564',
      )!;
      final route = map.route(origin, destination);
      expect(route, isNotNull);
      expect(route!.meters, greaterThan(0));
      expect(route.points.first.coordinates, origin.coordinates);
      expect(route.points.last.coordinates, destination.coordinates);
      expect(map.covers(SharedLocation.fromCoordinates(0, 0)!), isFalse);
    },
  );
}
