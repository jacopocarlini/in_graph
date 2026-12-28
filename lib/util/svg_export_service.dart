import 'dart:math';
import 'package:flutter/material.dart';
import '../model/graph_models.dart';
import '../provider/graph_provider.dart';
import 'edge_drawing.dart';

class SvgExportService {
  static const double _padding = 60.0;

  static String exportAsSvg(GraphProvider provider) {
    final nodes = provider.visibleNodes;
    final aggregatedEdges = provider.getAggregatedEdges();

    if (nodes.isEmpty) {
      return '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100"></svg>';
    }

    // 1. Calcola bounding box
    double minX = double.infinity;
    double minY = double.infinity;
    double maxX = double.negativeInfinity;
    double maxY = double.negativeInfinity;

    for (final node in nodes) {
      minX = min(minX, node.position.dx);
      minY = min(minY, node.position.dy);
      maxX = max(maxX, node.position.dx + node.size.width);
      maxY = max(maxY, node.position.dy + node.size.height);
    }

    // Spazio per testo sotto
    maxY += 40;

    final width = maxX - minX + (_padding * 2);
    final height = maxY - minY + (_padding * 2);
    final offsetX = minX - _padding;
    final offsetY = minY - _padding;

    final buffer = StringBuffer();
    buffer.write(
      '<svg xmlns="http://www.w3.org/2000/svg" width="$width" height="$height" viewBox="0 0 $width $height">',
    );

    // Font Material Icons via @font-face per rendere le icone
    buffer.write('<defs>');
    buffer.write('<style>');
    buffer.write(
      '@font-face { font-family: "Material Icons"; font-style: normal; font-weight: 400; src: url(https://fonts.gstatic.com/s/materialicons/v142/flUhRq6tzZclQEJ-Vdg-IuiaDsNc.woff2) format("woff2"); }',
    );
    buffer.write(
      '.material-icon { font-family: "Material Icons"; font-weight: normal; font-style: normal; font-size: 24px; display: inline-block; direction: ltr; -webkit-font-smoothing: antialiased; text-rendering: optimizeLegibility; }',
    );
    buffer.write('</style>');
    buffer.write('</defs>');

    buffer.write('<rect width="100%" height="100%" fill="white" />');
    buffer.write('<g transform="translate(${-offsetX}, ${-offsetY})">');

    // 2. Prima i container (sfondo)
    for (final node in nodes.where((n) => n.isContainer && !n.isCollapsed)) {
      _writeNodeSvg(buffer, node);
    }

    // 3. Disegna gli Edge (Archi) — sopra i container, sotto i nodi normali
    _writeEdgesSvg(buffer, provider, aggregatedEdges);

    // 4. Poi i nodi normali e i container collassati (in primo piano)
    for (final node in nodes.where((n) => !n.isContainer || n.isCollapsed)) {
      _writeNodeSvg(buffer, node);
    }

    buffer.write('</g>');
    buffer.write('</svg>');

    return buffer.toString();
  }

  static void _writeNodeSvg(StringBuffer buffer, GraphNode node) {
    final colorHex = _hex(node.color);

    // Box
    buffer.write(
      '<rect x="${node.position.dx}" y="${node.position.dy}" width="${node.size.width}" height="${node.size.height}" rx="16" ry="16" fill="white" stroke="$colorHex" stroke-width="1.5" ',
    );
    if (node.borderStyle == BorderStyleType.dashed) {
      buffer.write('stroke-dasharray="5,3" ');
    }
    buffer.write('/>');

    if (node.isTable) {
      buffer.write(
        '<path d="M${node.position.dx + 16} ${node.position.dy} H${node.position.dx + node.size.width - 16} Q${node.position.dx + node.size.width} ${node.position.dy} ${node.position.dx + node.size.width} ${node.position.dy + 16} V${node.position.dy + GraphNode.tableHeaderHeight} H${node.position.dx} V${node.position.dy + 16} Q${node.position.dx} ${node.position.dy} ${node.position.dx + 16} ${node.position.dy} Z" fill="$colorHex" fill-opacity="0.12"/>',
      );
      buffer.write(
        '<text x="${node.position.dx + 12}" y="${node.position.dy + 27}" font-family="sans-serif" font-size="13" font-weight="bold" fill="#222">${_escapeXml(node.name)}</text>',
      );

      if (node.isTableExpanded) {
        var rowTop = node.position.dy + GraphNode.tableHeaderHeight;
        final dividerX = node.position.dx + node.size.width * 0.6;
        buffer.write(
          '<rect x="${node.position.dx}" y="$rowTop" width="${node.size.width}" height="${GraphNode.tableColumnHeaderHeight}" fill="#f5f5f5"/>',
        );
        buffer.write(
          '<text x="${node.position.dx + 10}" y="${rowTop + 19}" font-family="sans-serif" font-size="12" font-weight="bold" fill="#666">Name</text>',
        );
        buffer.write(
          '<text x="${dividerX + 8}" y="${rowTop + 19}" font-family="sans-serif" font-size="12" font-weight="bold" fill="#666">Type</text>',
        );
        buffer.write(
          '<path d="M${node.position.dx} $rowTop H${node.position.dx + node.size.width}" stroke="#e0e0e0"/>',
        );
        rowTop += GraphNode.tableColumnHeaderHeight;
        for (final field in node.tableFields) {
          buffer.write(
            '<text x="${node.position.dx + 10}" y="${rowTop + 20}" font-family="sans-serif" font-size="12" fill="#222">${_escapeXml(field.name)}</text>',
          );
          buffer.write(
            '<text x="${dividerX + 8}" y="${rowTop + 20}" font-family="sans-serif" font-size="12" fill="#222">${_escapeXml(field.type)}</text>',
          );
          rowTop += GraphNode.tableFieldRowHeight;
          buffer.write(
            '<path d="M${node.position.dx} $rowTop H${node.position.dx + node.size.width}" stroke="#e0e0e0"/>',
          );
        }
        buffer.write(
          '<path d="M$dividerX ${node.position.dy + GraphNode.tableHeaderHeight} V${node.position.dy + node.size.height}" stroke="#e0e0e0"/>',
        );
      }
      return;
    }

    // Nome: accanto all'icona nei container aperti, altrimenti sotto il box
    final titlePosition = node.isContainer && !node.isCollapsed
        ? 'x="${node.position.dx + 40}" y="${node.position.dy + 25}"'
        : 'x="${node.position.dx + node.size.width / 2}" y="${node.position.dy + node.size.height + 20}" text-anchor="middle"';
    buffer.write(
      '<text $titlePosition font-family="sans-serif" font-size="13" font-weight="bold" fill="#222">${_escapeXml(node.name)}</text>',
    );

    // Icona Material Icons
    if (node.icon != null) {
      final iconChar = String.fromCharCode(node.icon!.codePoint);
      final isExpandedContainer = node.isContainer && !node.isCollapsed;
      final iconSize = isExpandedContainer ? 20.0 : 32.0;
      final iconX = isExpandedContainer
          ? node.position.dx + 12
          : node.position.dx + node.size.width / 2;
      final iconY = isExpandedContainer
          ? node.position.dy + 12 + iconSize
          : node.position.dy + node.size.height / 2 + iconSize / 2;

      final anchor = isExpandedContainer ? 'start' : 'middle';
      buffer.write(
        '<text x="$iconX" y="$iconY" text-anchor="$anchor" font-family="Material Icons" font-size="$iconSize" fill="$colorHex">$iconChar</text>',
      );
    }
  }

  static void _writeEdgesSvg(
    StringBuffer buffer,
    GraphProvider provider,
    List<AggregatedEdge> aggregatedEdges,
  ) {
    for (final edge in aggregatedEdges) {
      final path = provider.getEdgePath(edge);
      if (path.isEmpty) continue;
      final points = EdgeDrawing.trim(
        path,
        EdgeDrawing.rectOf(provider.nodesMap[edge.sourceId]!),
        EdgeDrawing.rectOf(provider.nodesMap[edge.targetId]!),
      );

      final colorHex = _hex(edge.color);
      buffer.write(
        '<polyline points="${_points(points)}" fill="none" stroke="$colorHex" stroke-width="${EdgeDrawing.strokeWidth(edge)}" stroke-linecap="round" ',
      );
      if (edge.borderStyle == BorderStyleType.dashed) {
        buffer.write('stroke-dasharray="6,4" ');
      }
      buffer.write('/>');

      if (edge.showTargetArrow) _writeArrowhead(buffer, points, colorHex);
      if (edge.showSourceArrow) {
        _writeArrowhead(buffer, points.reversed.toList(), colorHex);
      }

      final label = edge.label;
      if (label != null && label.isNotEmpty) {
        final center = EdgeDrawing.midpoint(points);
        final width = label.length * 7 + 4;
        buffer.write(
          '<rect x="${center.dx - width / 2}" y="${center.dy - 8}" width="$width" height="16" fill="white" opacity="0.85" rx="2"/>',
        );
        buffer.write(
          '<text x="${center.dx}" y="${center.dy + 4}" text-anchor="middle" font-family="sans-serif" font-size="12" font-weight="bold" fill="$colorHex">${_escapeXml(label)}</text>',
        );
      }
    }
  }

  static void _writeArrowhead(
    StringBuffer buffer,
    List<Offset> points,
    String color,
  ) {
    final vertices = EdgeDrawing.arrowhead(points);
    if (vertices.isEmpty) return;
    buffer.write('<polygon points="${_points(vertices)}" fill="$color" />');
  }

  static String _points(List<Offset> points) =>
      points.map((p) => '${p.dx},${p.dy}').join(' ');

  static String _hex(Color color) =>
      '#${color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}';

  static String _escapeXml(String input) {
    return input
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }
}
