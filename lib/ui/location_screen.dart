import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:hopline/domain/shared_location.dart';
import 'package:hopline/radio/location_platform.dart';
import 'package:hopline/routing/walking_map.dart';
import 'package:material_ui/material_ui.dart';

class LocationScreen extends StatefulWidget {
  const LocationScreen({super.key, required this.destination});

  final SharedLocation destination;

  @override
  State<LocationScreen> createState() => _LocationScreenState();
}

class _LocationScreenState extends State<LocationScreen> {
  Future<WalkingMap>? _map;
  StreamSubscription<SharedLocation>? _updates;
  SharedLocation? _position;
  WalkingRoute? _route;
  String? _status;
  bool _starting = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _map ??= DefaultAssetBundle.of(context)
        .loadString(WalkingMap.asset)
        .then(WalkingMap.decode);
  }

  @override
  void dispose() {
    unawaited(_updates?.cancel());
    super.dispose();
  }

  Future<void> _start(WalkingMap map) async {
    setState(() {
      _starting = true;
      _status = 'Getting your GPS location…';
    });
    try {
      final fixes = await LocationPlatform.updates();
      if (!mounted) return;
      _updates = fixes.listen(
        (position) {
          final route = map.route(position, widget.destination);
          setState(() {
            _position = position;
            _route = route;
            if (walkingDistance(position, widget.destination) <= 15) {
              _status = 'Near the shared pin.';
            } else if (route == null) {
              _status = map.covers(position)
                  ? 'No connected walking path near both pins.'
                  : 'You are outside the E-9 walking map.';
            } else if (route.meters < 5) {
              _status = 'The pin is beyond the end of the mapped path.';
            } else {
              _status = null;
            }
          });
        },
        onError: (Object error) {
          _stop(
            error is PlatformException ? error.message : 'GPS is unavailable.',
          );
        },
        onDone: () => _stop('GPS paused. Start walking directions to resume.'),
      );
    } on PlatformException catch (error) {
      _stop(error.message ?? 'GPS is unavailable.');
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  void _stop([String? status]) {
    unawaited(_updates?.cancel());
    _updates = null;
    if (!mounted) return;
    setState(() {
      _status = status;
      _position = null;
      _route = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final destination = widget.destination;
    return Scaffold(
      appBar: AppBar(title: const Text('Shared location')),
      body: SafeArea(
        child: FutureBuilder(
          future: _map,
          builder: (context, snapshot) {
            final map = snapshot.data;
            if (map == null && !snapshot.hasError) {
              return const Center(child: CircularProgressIndicator());
            }
            final covered = map?.covers(destination) ?? false;
            final scheme = Theme.of(context).colorScheme;
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                SelectableText(
                  destination.coordinates,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                if (covered) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: ColoredBox(
                      color: scheme.surfaceContainerHigh,
                      child: InteractiveViewer(
                        maxScale: 6,
                        child: Semantics(
                          label: 'Offline walking map of Air University E-9',
                          child: SizedBox(
                            height: 265,
                            width: double.infinity,
                            child: CustomPaint(
                              painter: _MapPainter(
                                map: map!,
                                destination: destination,
                                position: _position,
                                route: _route,
                                colors: scheme,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Air University E-9 · North up\n© OpenStreetMap contributors\n'
                    'openstreetmap.org/copyright',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  if (LocationPlatform.isSupported)
                    FilledButton.icon(
                      onPressed: _starting
                          ? null
                          : (_updates == null ? () => _start(map) : _stop),
                      icon: Icon(
                        _updates == null ? Icons.directions_walk : Icons.stop,
                      ),
                      label: Text(
                        _updates == null
                            ? 'Start walking directions'
                            : 'Stop directions',
                      ),
                    ),
                  if (_status case final status?)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(status),
                    )
                  else if (_route case final route?)
                    _Instructions(route: route),
                ] else
                  Text(
                    snapshot.hasError
                        ? 'The offline walking map could not be loaded.'
                        : 'This pin is outside the Air University E-9 walking map.',
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Instructions extends StatelessWidget {
  const _Instructions({required this.route});

  final WalkingRoute route;

  @override
  Widget build(BuildContext context) {
    final steps = route.steps;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        Text('${route.meters.round()} m to the end of the mapped route'),
        for (final step in steps)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.directions_walk),
            title: Text(step.instruction),
            trailing: Text('${step.meters.round()} m'),
          ),
      ],
    );
  }
}

class _MapPainter extends CustomPainter {
  const _MapPainter({
    required this.map,
    required this.destination,
    required this.position,
    required this.route,
    required this.colors,
  });

  final WalkingMap map;
  final SharedLocation destination;
  final SharedLocation? position;
  final WalkingRoute? route;
  final ColorScheme colors;

  @override
  void paint(Canvas canvas, Size size) {
    final focus = route?.points ?? [destination];
    var left = 0.0, right = 0.0, top = 0.0, bottom = 0.0;
    for (final point in focus) {
      final offset = mapOffset(destination, point);
      left = math.min(left, offset.x);
      right = math.max(right, offset.x);
      top = math.max(top, offset.y);
      bottom = math.min(bottom, offset.y);
    }
    final scale = math.max(
      0.01,
      math.min(
        (size.width - 44) / math.max(right - left, 350),
        (size.height - 44) / math.max(top - bottom, 300),
      ),
    );
    Offset project(SharedLocation point) {
      final offset = mapOffset(destination, point);
      return Offset(
        size.width / 2 + (offset.x - (left + right) / 2) * scale,
        size.height / 2 - (offset.y - (top + bottom) / 2) * scale,
      );
    }

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final paths = Path();
    final vertices = map.nodes.map(project).toList();
    for (final segment in map.segments) {
      final start = vertices[segment.from];
      final end = vertices[segment.to];
      paths.moveTo(start.dx, start.dy);
      paths.lineTo(end.dx, end.dy);
    }
    canvas.drawPath(
      paths,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = colors.outline
        ..strokeWidth = 1.3,
    );
    if (route case final active?) {
      final line = Path()
        ..addPolygon(active.points.map(project).toList(), false);
      canvas.drawPath(
        line,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 4
          ..color = colors.primary,
      );
    }
    if (position case final current?) {
      canvas.drawCircle(project(current), 5, Paint()..color = colors.primary);
    }
    canvas.drawCircle(project(destination), 7, Paint()..color = colors.error);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MapPainter oldDelegate) =>
      map != oldDelegate.map ||
      destination != oldDelegate.destination ||
      position != oldDelegate.position ||
      route != oldDelegate.route ||
      colors != oldDelegate.colors;
}
