import 'package:flutter/material.dart';
import '../provider/graph_provider.dart';
import '../model/graph_models.dart';
import 'edge_drawing.dart';

class EdgePainter extends CustomPainter {
  final GraphProvider provider;

  EdgePainter({required this.provider}) : super(repaint: provider);

  @override
  void paint(Canvas canvas, Size size) {
    final isExploring =
        provider.activeTool == ToolType.explorer &&
        provider.hoveredNodeId != null;
    final activeEdges = provider.explorerActiveEdges;
    final selectedEdges = provider.selectedEdgeIds.toSet();

    for (final edge in provider.getAggregatedEdges()) {
      final points = provider.getEdgePath(edge);
      if (points.isEmpty) continue;

      EdgeDrawing.paint(
        canvas,
        edge,
        EdgeDrawing.trim(
          points,
          EdgeDrawing.rectOf(provider.nodesMap[edge.sourceId]!),
          EdgeDrawing.rectOf(provider.nodesMap[edge.targetId]!),
        ),
        opacity: isExploring && !activeEdges.contains(edge.id) ? 0.2 : 1.0,
        isSelected: selectedEdges.contains(edge.id),
      );
    }

    _paintDraftEdge(canvas);
  }

  /// La freccia provvisoria che segue il puntatore mentre la si crea.
  void _paintDraftEdge(Canvas canvas) {
    final draft = provider.tempEdge;
    final source = provider.nodesMap[draft?.sourceId];
    if (draft == null || source == null) return;

    final sourceRect = EdgeDrawing.rectOf(source);
    // Finché il puntatore è sul nodo non c'è ancora nulla da mostrare
    if (sourceRect.contains(draft.currentPosition)) return;

    final points = EdgeDrawing.trimStart([
      sourceRect.center,
      draft.currentPosition,
    ], sourceRect);
    final color = Colors.blue.withValues(alpha: 0.6);
    canvas.drawPath(
      Path()..addPolygon(points, false),
      Paint()
        ..color = color
        ..strokeWidth = 2.0
        ..style = PaintingStyle.stroke,
    );
    EdgeDrawing.paintArrowhead(canvas, points, color);
  }

  @override
  bool shouldRepaint(covariant EdgePainter oldDelegate) =>
      oldDelegate.provider != provider;
}
