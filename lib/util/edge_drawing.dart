import 'dart:math';

import 'package:flutter/material.dart';

import '../model/graph_models.dart';

/// Geometria e disegno delle frecce, condivisi da canvas, export PNG e SVG.
class EdgeDrawing {
  static const double _arrowSize = 12.0;

  static double strokeWidth(AggregatedEdge edge) => edge.count > 1 ? 3.0 : 2.0;

  static Rect rectOf(GraphNode node) => node.position & node.size;

  /// Taglia il percorso sul bordo dei due nodi che collega.
  static List<Offset> trim(List<Offset> points, Rect source, Rect target) {
    final untilTarget = trimStart(points.reversed.toList(), target);
    return trimStart(untilTarget.reversed.toList(), source);
  }

  /// Elimina il tratto iniziale del percorso che si trova dentro [rect].
  static List<Offset> trimStart(List<Offset> points, Rect rect) {
    final exit = points.indexWhere((p) => !rect.contains(p));
    if (exit <= 0) return points;

    var inside = points[exit - 1];
    var outside = points[exit];
    for (int i = 0; i < 16; i++) {
      final middle = (inside + outside) / 2;
      if (rect.contains(middle)) {
        inside = middle;
      } else {
        outside = middle;
      }
    }
    return [outside, ...points.skip(exit)];
  }

  static Offset midpoint(List<Offset> points) {
    double length = 0;
    for (int i = 1; i < points.length; i++) {
      length += (points[i] - points[i - 1]).distance;
    }

    double remaining = length / 2;
    for (int i = 1; i < points.length; i++) {
      final segment = (points[i] - points[i - 1]).distance;
      if (segment > 0 && segment >= remaining) {
        return Offset.lerp(points[i - 1], points[i], remaining / segment)!;
      }
      remaining -= segment;
    }
    return points.last;
  }

  /// I tre vertici della punta in fondo al percorso, vuoto se non ha direzione.
  static List<Offset> arrowhead(List<Offset> points) {
    final tip = points.last;
    final from = points.reversed
        .where((p) => (tip - p).distance > 0.01)
        .firstOrNull;
    if (from == null) return const [];

    final angle = (tip - from).direction;
    return [
      tip,
      tip - Offset.fromDirection(angle - pi / 6, _arrowSize),
      tip - Offset.fromDirection(angle + pi / 6, _arrowSize),
    ];
  }

  static Path dashed(Path source, double dashWidth, double dashSpace) {
    final result = Path();
    for (final metric in source.computeMetrics()) {
      for (
        double distance = 0;
        distance < metric.length;
        distance += dashWidth + dashSpace
      ) {
        result.addPath(
          metric.extractPath(distance, distance + dashWidth),
          Offset.zero,
        );
      }
    }
    return result;
  }

  /// Disegna una freccia il cui percorso è già stato tagliato con [trim].
  static void paint(
    Canvas canvas,
    AggregatedEdge edge,
    List<Offset> points, {
    double opacity = 1.0,
    bool isSelected = false,
  }) {
    final path = Path()..addPolygon(points, false);
    final color = edge.color.withValues(alpha: opacity);
    final width = strokeWidth(edge);

    Paint stroke(Color color, double width) => Paint()
      ..color = color
      ..strokeWidth = width
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    if (isSelected) {
      canvas.drawPath(
        path,
        stroke(Colors.blue.withValues(alpha: 0.15), width + 10),
      );
    }

    canvas.drawPath(
      edge.borderStyle == BorderStyleType.dashed ? dashed(path, 6, 4) : path,
      stroke(color, width),
    );

    if (edge.showTargetArrow) paintArrowhead(canvas, points, color);
    if (edge.showSourceArrow) {
      paintArrowhead(canvas, points.reversed.toList(), color);
    }

    final label = edge.label;
    if (label != null && label.isNotEmpty) {
      _paintLabel(canvas, midpoint(points), label, color);
    }
  }

  static void paintArrowhead(Canvas canvas, List<Offset> points, Color color) {
    final vertices = arrowhead(points);
    if (vertices.isEmpty) return;
    canvas.drawPath(Path()..addPolygon(vertices, true), Paint()..color = color);
  }

  static void _paintLabel(
    Canvas canvas,
    Offset center,
    String text,
    Color color,
  ) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.bold,
          backgroundColor: Colors.white.withValues(alpha: 0.8),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(
      canvas,
      center - Offset(painter.width / 2, painter.height / 2),
    );
    painter.dispose();
  }
}
