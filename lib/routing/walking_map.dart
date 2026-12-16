import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;

import 'package:hopline/domain/shared_location.dart';

const _metersPerDegree = 111195.0;
const _maxSnapDistance = 45.0;

typedef WalkingSegment = ({int from, int to, String name, int direction});
typedef WalkingStep = ({String instruction, double meters});
typedef _Edge = ({int to, String name});
typedef _Snap = ({
  WalkingSegment segment,
  double fraction,
  SharedLocation point,
});

/// Projects coordinates in the small campus map into local meters.
({double x, double y}) mapOffset(SharedLocation origin, SharedLocation point) {
  final latitudeScale = math.cos(origin.latitude * math.pi / 180);
  return (
    x: (point.longitude - origin.longitude) * latitudeScale * _metersPerDegree,
    y: (point.latitude - origin.latitude) * _metersPerDegree,
  );
}

double walkingDistance(SharedLocation a, SharedLocation b) {
  final offset = mapOffset(a, b);
  return math.sqrt(offset.x * offset.x + offset.y * offset.y);
}

class WalkingMap {
  WalkingMap._(this.nodes, this.segments, this._bounds) {
    for (final segment in segments) {
      if (segment.direction >= 0) {
        (_edges[segment.from] ??= []).add((to: segment.to, name: segment.name));
      }
      if (segment.direction <= 0) {
        (_edges[segment.to] ??= []).add((to: segment.from, name: segment.name));
      }
    }
  }

  static const asset = 'assets/maps/air-university-e9.json';

  factory WalkingMap.decode(String json) {
    final data = jsonDecode(json) as Map<String, dynamic>;
    return WalkingMap._(
      (data['nodes'] as List).map((raw) {
        final pair = raw as List;
        return SharedLocation.fromCoordinates(
          (pair[0] as num).toDouble(),
          (pair[1] as num).toDouble(),
        )!;
      }).toList(),
      (data['paths'] as List).map((raw) {
        final path = raw as List;
        return (
          from: path[0] as int,
          to: path[1] as int,
          name: path[2] as String,
          direction: path[3] as int,
        );
      }).toList(),
      (data['bounds'] as List).cast<num>(),
    );
  }

  final List<SharedLocation> nodes;
  final List<WalkingSegment> segments;
  final List<num> _bounds;
  final _edges = <int, List<_Edge>>{};

  bool covers(SharedLocation point) =>
      point.latitude >= _bounds[0] &&
      point.longitude >= _bounds[1] &&
      point.latitude <= _bounds[2] &&
      point.longitude <= _bounds[3];

  _Snap? _snap(SharedLocation point) {
    if (!covers(point)) {
      return null;
    }
    var closest = _maxSnapDistance;
    _Snap? match;
    for (final segment in segments) {
      final a = nodes[segment.from];
      final b = nodes[segment.to];
      final line = mapOffset(a, b);
      final delta = mapOffset(a, point);
      final denominator = line.x * line.x + line.y * line.y;
      if (denominator == 0) {
        continue;
      }
      final fraction = ((delta.x * line.x + delta.y * line.y) / denominator)
          .clamp(0.0, 1.0);
      final projected = SharedLocation.fromCoordinates(
        a.latitude + fraction * (b.latitude - a.latitude),
        a.longitude + fraction * (b.longitude - a.longitude),
      )!;
      final distance = walkingDistance(point, projected);
      if (distance < closest) {
        closest = distance;
        match = (segment: segment, fraction: fraction, point: projected);
      }
    }
    return match;
  }

  WalkingRoute? route(SharedLocation origin, SharedLocation destination) {
    final start = _snap(origin);
    final end = _snap(destination);
    if (start == null || end == null) {
      return null;
    }
    final startId = nodes.length;
    final endId = startId + 1;
    SharedLocation point(int id) {
      if (id == startId) return start.point;
      if (id == endId) return end.point;
      return nodes[id];
    }

    final links = <int, List<_Edge>>{};
    void add(int from, int to, String name) {
      (links[from] ??= []).add((to: to, name: name));
    }

    if (start.segment.direction >= 0 || start.fraction == 1) {
      add(startId, start.segment.to, start.segment.name);
    }
    if (start.segment.direction <= 0 || start.fraction == 0) {
      add(startId, start.segment.from, start.segment.name);
    }
    if (end.segment.direction >= 0 || end.fraction == 0) {
      add(end.segment.from, endId, end.segment.name);
    }
    if (end.segment.direction <= 0 || end.fraction == 1) {
      add(end.segment.to, endId, end.segment.name);
    }
    if (start.segment == end.segment &&
        (start.fraction == end.fraction ||
            (start.fraction < end.fraction && start.segment.direction >= 0) ||
            (start.fraction > end.fraction && start.segment.direction <= 0))) {
      add(startId, endId, start.segment.name);
    }

    final distances = <int, double>{startId: 0};
    final previous = <int, ({int from, String name})>{};
    final queue = SplayTreeMap<double, List<int>>()..[0] = [startId];
    while (queue.isNotEmpty) {
      final distance = queue.firstKey()!;
      final pending = queue[distance]!;
      final id = pending.removeLast();
      if (pending.isEmpty) queue.remove(distance);
      if (distance != distances[id]) continue;
      if (id == endId) break;
      for (final edge in [...?_edges[id], ...?links[id]]) {
        final nextDistance =
            distance + walkingDistance(point(id), point(edge.to));
        if (nextDistance >= (distances[edge.to] ?? double.infinity)) continue;
        distances[edge.to] = nextDistance;
        previous[edge.to] = (from: id, name: edge.name);
        (queue[nextDistance] ??= []).add(edge.to);
      }
    }
    if (!previous.containsKey(endId)) {
      return null;
    }

    final points = [end.point];
    final names = <String>[];
    for (var id = endId; id != startId;) {
      final edge = previous[id]!;
      if (walkingDistance(point(id), point(edge.from)) > 0.02) {
        names.add(edge.name);
        points.add(point(edge.from));
      }
      id = edge.from;
    }
    return WalkingRoute._(points.reversed.toList(), names.reversed.toList());
  }
}

class WalkingRoute {
  WalkingRoute._(this.points, List<String> names)
    : steps = _steps(points, names);

  final List<SharedLocation> points;
  final List<WalkingStep> steps;
  double get meters => steps.fold(0.0, (total, step) => total + step.meters);

  static List<WalkingStep> _steps(
    List<SharedLocation> points,
    List<String> names,
  ) {
    if (names.isEmpty) return [];
    double bearing(int index) {
      final offset = mapOffset(points[index], points[index + 1]);
      return (math.atan2(offset.x, offset.y) * 180 / math.pi + 360) % 360;
    }

    String street(String name) => name.isEmpty ? '' : ' onto $name';
    const compass = [
      'north',
      'northeast',
      'east',
      'southeast',
      'south',
      'southwest',
      'west',
      'northwest',
    ];
    final steps = <WalkingStep>[];
    var heading = bearing(0);
    var instruction =
        'Head ${compass[(heading / 45).round() % 8]}'
        '${names.first.isEmpty ? '' : ' on ${names.first}'}';
    var meters = walkingDistance(points[0], points[1]);
    for (var index = 1; index < names.length; index++) {
      final next = bearing(index);
      final angle = (next - heading + 540) % 360 - 180;
      final changedStreet =
          names[index].isNotEmpty && names[index] != names[index - 1];
      if (angle.abs() >= 35 || changedStreet) {
        steps.add((instruction: instruction, meters: meters));
        final turn = switch (angle) {
          < -150 || > 150 => 'Turn around',
          <= -35 => 'Turn left',
          >= 35 => 'Turn right',
          _ => 'Continue',
        };
        instruction = '$turn${street(names[index])}';
        meters = 0;
      }
      meters += walkingDistance(points[index], points[index + 1]);
      heading = next;
    }
    return [...steps, (instruction: instruction, meters: meters)];
  }
}
