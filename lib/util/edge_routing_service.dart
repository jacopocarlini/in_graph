import 'dart:math';
import 'package:flutter/material.dart';

class EdgeRoutingService {
  static const bool heavyCalculationEnabled = bool.fromEnvironment(
    'HEAVY_ARROW_CALCULATION',
    defaultValue: false,
  );

  static List<Offset> calculateOrthogonalPoints(
    Rect source,
    Rect target, {
    List<Rect> obstacles = const [],
    double margin = 20.0,
    double laneOffset = 0.0, // === NUOVO: Definisce la "corsia" parallela ===
  }) {
    if (!heavyCalculationEnabled) {
      return fastPath(source, target);
    }

    final start = source.center;
    final end = target.center;

    // Il margine effettivo cresce in base alla corsia assegnata alla freccia
    final double effectiveMargin = margin + laneOffset;

    Set<double> xs = {start.dx, end.dx};
    Set<double> ys = {start.dy, end.dy};

    for (var obs in obstacles) {
      xs.addAll([obs.left - effectiveMargin, obs.right + effectiveMargin]);
      ys.addAll([obs.top - effectiveMargin, obs.bottom + effectiveMargin]);
    }

    final minX = xs.reduce(min) - effectiveMargin * 2;
    final maxX = xs.reduce(max) + effectiveMargin * 2;
    final minY = ys.reduce(min) - effectiveMargin * 2;
    final maxY = ys.reduce(max) + effectiveMargin * 2;
    xs.addAll([minX, maxX]);
    ys.addAll([minY, maxY]);

    final path = _findPath(
      start,
      end,
      xs.toList()..sort(),
      ys.toList()..sort(),
      obstacles,
      margin,
    );
    return path == null ? fastPath(source, target) : _simplifyPath(path);
  }

  /// A* sulla griglia formata dalle coordinate [xs] e [ys] (ordinate).
  static List<Offset>? _findPath(
    Offset start,
    Offset end,
    List<double> xs,
    List<double> ys,
    List<Rect> obstacles,
    double margin,
  ) {
    final columns = xs.length;
    Offset pointOf(int cell) => Offset(xs[cell % columns], ys[cell ~/ columns]);

    final startCell = ys.indexOf(start.dy) * columns + xs.indexOf(start.dx);
    final endCell = ys.indexOf(end.dy) * columns + xs.indexOf(end.dx);

    final costs = <int, double>{startCell: 0};
    final parents = <int, int>{};
    final closed = <int>{};
    final open = _MinHeap()..add(startCell, (end - start).distance);

    while (open.isNotEmpty) {
      final current = open.removeFirst();
      if (current == endCell) {
        final path = [pointOf(current)];
        for (int? c = parents[current]; c != null; c = parents[c]) {
          path.add(pointOf(c));
        }
        return path.reversed.toList();
      }
      if (!closed.add(current)) continue;

      final x = current % columns;
      final y = current ~/ columns;
      final point = pointOf(current);
      final parent = parents[current];

      for (final next in [
        if (x > 0) current - 1,
        if (x < columns - 1) current + 1,
        if (y > 0) current - columns,
        if (y < ys.length - 1) current + columns,
      ]) {
        if (closed.contains(next)) continue;

        // Collisioni con il margine base di sicurezza, non quello della corsia
        final nextPoint = pointOf(next);
        if (_segmentIntersectsObstacles(point, nextPoint, obstacles, margin)) {
          continue;
        }

        var cost = costs[current]! + (point - nextPoint).distance;
        // Ogni curva ha un costo, per preferire i percorsi più dritti
        if (parent != null && next - current != current - parent) cost += 10.0;

        if (cost < (costs[next] ?? double.infinity)) {
          costs[next] = cost;
          parents[next] = current;
          open.add(next, cost + (nextPoint - end).distance);
        }
      }
    }
    return null;
  }

  static bool _segmentIntersectsObstacles(
    Offset p1,
    Offset p2,
    List<Rect> obstacles,
    double margin,
  ) {
    final isVertical = (p1.dx - p2.dx).abs() < 0.1;
    final isHorizontal = (p1.dy - p2.dy).abs() < 0.1;
    final safeMargin =
        margin * 0.8; // Permette alle corsie di viaggiare vicino ai nodi

    for (var rect in obstacles) {
      final expandedRect = Rect.fromLTRB(
        rect.left - safeMargin,
        rect.top - safeMargin,
        rect.right + safeMargin,
        rect.bottom + safeMargin,
      );

      if (isVertical) {
        double minY = min(p1.dy, p2.dy);
        double maxY = max(p1.dy, p2.dy);
        if (p1.dx > expandedRect.left &&
            p1.dx < expandedRect.right &&
            minY < expandedRect.bottom &&
            maxY > expandedRect.top)
          return true;
      } else if (isHorizontal) {
        double minX = min(p1.dx, p2.dx);
        double maxX = max(p1.dx, p2.dx);
        if (p1.dy > expandedRect.top &&
            p1.dy < expandedRect.bottom &&
            minX < expandedRect.right &&
            maxX > expandedRect.left)
          return true;
      }
    }
    return false;
  }

  static List<Offset> _simplifyPath(List<Offset> path) {
    if (path.length <= 2) return path;
    List<Offset> simplified = [path.first];

    for (int i = 1; i < path.length - 1; i++) {
      final prev = simplified.last;
      final curr = path[i];
      final next = path[i + 1];

      // Rimuove i punti inutili senza deformare la linea calcolata da A*
      final isCollinear =
          ((prev.dx - curr.dx).abs() < 0.1 &&
              (curr.dx - next.dx).abs() < 0.1) ||
          ((prev.dy - curr.dy).abs() < 0.1 && (curr.dy - next.dy).abs() < 0.1);
      if (!isCollinear) {
        simplified.add(curr);
      }
    }
    simplified.add(path.last);
    return simplified;
  }

  static List<Offset> fastPath(Rect source, Rect target) {
    return [
      source.center,
      Offset(source.center.dx, target.center.dy),
      target.center,
    ];
  }

  static Path calculateOrthogonalPath(
    Rect source,
    Rect target, {
    List<Rect> obstacles = const [],
    double laneOffset = 0.0,
  }) {
    final points = calculateOrthogonalPoints(
      source,
      target,
      obstacles: obstacles,
      laneOffset: laneOffset,
    );
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (int i = 1; i < points.length; i++)
      path.lineTo(points[i].dx, points[i].dy);
    return path;
  }

  static bool isPointNearEdge(
    Offset click,
    List<Offset> points,
    double threshold,
  ) {
    for (int i = 0; i < points.length - 1; i++) {
      final p1 = points[i];
      final p2 = points[i + 1];
      if ((p1.dy - p2.dy).abs() < 0.1) {
        final minX = min(p1.dx, p2.dx);
        final maxX = max(p1.dx, p2.dx);
        if (click.dx >= minX - threshold &&
            click.dx <= maxX + threshold &&
            (click.dy - p1.dy).abs() <= threshold)
          return true;
      } else if ((p1.dx - p2.dx).abs() < 0.1) {
        final minY = min(p1.dy, p2.dy);
        final maxY = max(p1.dy, p2.dy);
        if (click.dy >= minY - threshold &&
            click.dy <= maxY + threshold &&
            (click.dx - p1.dx).abs() <= threshold)
          return true;
      }
    }
    return false;
  }
}

/// Coda di priorità minima per l'A*.
class _MinHeap {
  final List<({int cell, double priority})> _items = [];

  bool get isNotEmpty => _items.isNotEmpty;

  void add(int cell, double priority) {
    _items.add((cell: cell, priority: priority));
    var i = _items.length - 1;
    while (i > 0) {
      final parent = (i - 1) ~/ 2;
      if (_items[parent].priority <= _items[i].priority) break;
      _swap(i, parent);
      i = parent;
    }
  }

  int removeFirst() {
    final first = _items.first.cell;
    final last = _items.removeLast();
    if (_items.isEmpty) return first;

    _items[0] = last;
    var i = 0;
    while (true) {
      final left = 2 * i + 1;
      final right = left + 1;
      var smallest = i;
      if (left < _items.length &&
          _items[left].priority < _items[smallest].priority) {
        smallest = left;
      }
      if (right < _items.length &&
          _items[right].priority < _items[smallest].priority) {
        smallest = right;
      }
      if (smallest == i) return first;
      _swap(i, smallest);
      i = smallest;
    }
  }

  void _swap(int a, int b) {
    final item = _items[a];
    _items[a] = _items[b];
    _items[b] = item;
  }
}
