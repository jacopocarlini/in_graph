import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../model/graph_models.dart';
import '../provider/graph_provider.dart';
import 'edge_drawing.dart';

class PngExportService {
  static const double _padding = 60.0;

  // Oltre questi limiti la creazione dell'immagine fallisce su molte GPU
  static const double _maxSide = 16000;
  static const double _maxPixels = 100e6;

  /// Crea un PNG renderizzando manualmente nodi ed archi su un Canvas.
  /// Questo evita i limiti di memoria del RepaintBoundary su canvas giganti.
  static Future<Uint8List?> captureAsPng(
    GraphProvider provider, {
    double pixelRatio = 2.0,
  }) async {
    final nodes = provider.visibleNodes;
    final edges = provider.getAggregatedEdges();

    if (nodes.isEmpty) return null;

    // 1. Calcola la bounding box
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

    // Aggiungi spazio per il testo sotto i nodi
    maxY += 40;

    final contentRect = Rect.fromLTRB(
      minX - _padding,
      minY - _padding,
      maxX + _padding,
      maxY + _padding,
    );

    // I grafi enormi vengono esportati a risoluzione ridotta
    pixelRatio = [
      pixelRatio,
      _maxSide / contentRect.longestSide,
      sqrt(_maxPixels / (contentRect.width * contentRect.height)),
    ].reduce(min);

    final width = contentRect.width * pixelRatio;
    final height = contentRect.height * pixelRatio;

    // 2. Inizia la registrazione del disegno
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    // Scala tutto in base al pixelRatio
    canvas.scale(pixelRatio);
    // Trasla per centrare il contenuto (portiamo minX, minY a 0,0 con padding)
    canvas.translate(-contentRect.left, -contentRect.top);

    // Sfondo bianco
    final paintBg = Paint()..color = Colors.white;
    canvas.drawRect(contentRect, paintBg);

    final svgPictureCache = <String, PictureInfo?>{};

    // 3. Prima i container (sfondo)
    for (final node in nodes.where((n) => n.isContainer && !n.isCollapsed)) {
      await _drawNode(canvas, node, svgPictureCache);
    }

    // 4. Poi gli Edges (sopra i container, sotto i nodi normali)
    _drawEdges(canvas, provider, edges);

    // 5. Infine i nodi normali (e i container collassati)
    for (final node in nodes.where((n) => !n.isContainer || n.isCollapsed)) {
      await _drawNode(canvas, node, svgPictureCache);
    }

    // 5. Genera l'immagine
    final picture = recorder.endRecording();
    final img = await picture.toImage(width.round(), height.round());
    final byteData = await img.toByteData(format: ui.ImageByteFormat.png);

    for (final info in svgPictureCache.values) {
      info?.picture.dispose();
    }

    img.dispose();
    picture.dispose();

    return byteData?.buffer.asUint8List();
  }

  static Future<void> _drawNode(
    Canvas canvas,
    GraphNode node,
    Map<String, PictureInfo?> svgPictureCache,
  ) async {
    final rect = Rect.fromLTWH(
      node.position.dx,
      node.position.dy,
      node.size.width,
      node.size.height,
    );

    // Box
    final paint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;

    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(16));
    canvas.drawRRect(rrect, paint);

    // Border
    final borderPaint = Paint()
      ..color = node.color
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    if (node.borderStyle == BorderStyleType.dashed) {
      canvas.drawPath(
        EdgeDrawing.dashed(Path()..addRRect(rrect), 5, 3),
        borderPaint,
      );
    } else {
      canvas.drawRRect(rrect, borderPaint);
    }

    if (node.isTable) {
      _drawTable(canvas, node);
      return;
    }

    // Icona del nodo (Material oppure SVG selezionata)
    await _drawNodeIcon(canvas, node, svgPictureCache);

    // Text
    final showTextBelow =
        !node.isTable && (!node.isContainer || node.isCollapsed);
    final namePainter = TextPainter(
      text: TextSpan(
        text: node.name,
        style: const TextStyle(
          color: Colors.black87,
          fontWeight: FontWeight.bold,
          fontSize: 13,
        ),
      ),
      textAlign: showTextBelow ? TextAlign.center : TextAlign.left,
      textDirection: TextDirection.ltr,
    );

    if (showTextBelow) {
      namePainter.layout(maxWidth: node.size.width + 60);
      final shift = (node.size.width - namePainter.width) / 2;
      namePainter.paint(
        canvas,
        Offset(
          node.position.dx + shift,
          node.position.dy + node.size.height + 4,
        ),
      );
    } else {
      namePainter.layout(maxWidth: node.size.width - 60);
      namePainter.paint(
        canvas,
        Offset(node.position.dx + 40, node.position.dy + 12),
      );
    }
  }

  static void _drawTable(Canvas canvas, GraphNode node) {
    final left = node.position.dx;
    final top = node.position.dy;
    final width = node.size.width;
    final headerRect = Rect.fromLTWH(
      left,
      top,
      width,
      GraphNode.tableHeaderHeight,
    );
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        headerRect,
        topLeft: const Radius.circular(14),
        topRight: const Radius.circular(14),
      ),
      Paint()..color = node.color.withValues(alpha: 0.12),
    );
    _drawTableText(
      canvas,
      node.name,
      Offset(left + 12, top + 13),
      width - 48,
      bold: true,
    );

    if (!node.isTableExpanded) return;

    var rowTop = top + GraphNode.tableHeaderHeight;
    final dividerX = left + width * 0.6;
    final columnHeaderRect = Rect.fromLTWH(
      left,
      rowTop,
      width,
      GraphNode.tableColumnHeaderHeight,
    );
    canvas.drawRect(columnHeaderRect, Paint()..color = const Color(0xFFF5F5F5));
    _drawTableText(
      canvas,
      'Name',
      Offset(left + 10, rowTop + 7),
      dividerX - left - 16,
      bold: true,
    );
    _drawTableText(
      canvas,
      'Type',
      Offset(dividerX + 8, rowTop + 7),
      left + width - dividerX - 12,
      bold: true,
    );
    canvas.drawLine(
      Offset(dividerX, rowTop),
      Offset(dividerX, rowTop + GraphNode.tableColumnHeaderHeight),
      Paint()..color = const Color(0xFFE0E0E0),
    );
    rowTop += GraphNode.tableColumnHeaderHeight;

    for (final field in node.tableFields) {
      _drawTableText(
        canvas,
        field.name,
        Offset(left + 10, rowTop + 8),
        dividerX - left - 16,
      );
      _drawTableText(
        canvas,
        field.type,
        Offset(dividerX + 8, rowTop + 8),
        left + width - dividerX - 12,
      );
      canvas.drawLine(
        Offset(dividerX, rowTop),
        Offset(dividerX, rowTop + GraphNode.tableFieldRowHeight),
        Paint()..color = const Color(0xFFE0E0E0),
      );
      rowTop += GraphNode.tableFieldRowHeight;
      canvas.drawLine(
        Offset(left, rowTop),
        Offset(left + width, rowTop),
        Paint()..color = const Color(0xFFE0E0E0),
      );
    }
  }

  static void _drawTableText(
    Canvas canvas,
    String text,
    Offset offset,
    double maxWidth, {
    bool bold = false,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: Colors.black87,
          fontSize: 12,
          fontWeight: bold ? FontWeight.w600 : FontWeight.normal,
        ),
      ),
      maxLines: 1,
      ellipsis: '...',
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: maxWidth);
    painter.paint(canvas, offset);
  }

  static Future<void> _drawNodeIcon(
    Canvas canvas,
    GraphNode node,
    Map<String, PictureInfo?> svgPictureCache,
  ) async {
    final iconSize = node.isContainer && !node.isCollapsed ? 20.0 : 32.0;
    final iconX = node.isContainer && !node.isCollapsed
        ? node.position.dx + 10
        : node.position.dx + (node.size.width - iconSize) / 2;
    final iconY = node.isContainer && !node.isCollapsed
        ? node.position.dy + 10
        : node.position.dy + (node.size.height - iconSize) / 2;

    final assetPath = node.iconAssetPath;
    if (assetPath == null || assetPath.isEmpty) {
      _drawMaterialIcon(canvas, node, iconX, iconY, iconSize);
      return;
    }

    final cachedInfo = svgPictureCache.containsKey(assetPath)
        ? svgPictureCache[assetPath]
        : await _loadSvgPicture(assetPath, svgPictureCache);

    if (cachedInfo == null ||
        cachedInfo.size.width <= 0 ||
        cachedInfo.size.height <= 0) {
      _drawMaterialIcon(canvas, node, iconX, iconY, iconSize);
      return;
    }

    final scaleX = iconSize / cachedInfo.size.width;
    final scaleY = iconSize / cachedInfo.size.height;

    canvas.save();
    canvas.translate(iconX, iconY);
    canvas.scale(scaleX, scaleY);
    canvas.drawPicture(cachedInfo.picture);
    canvas.restore();
  }

  static Future<PictureInfo?> _loadSvgPicture(
    String path,
    Map<String, PictureInfo?> cache,
  ) async {
    try {
      final isNetwork =
          path.startsWith('http://') || path.startsWith('https://');
      final loader = isNetwork ? SvgNetworkLoader(path) : SvgAssetLoader(path);
      final pictureInfo = await vg.loadPicture(loader, null);
      cache[path] = pictureInfo;
      return pictureInfo;
    } catch (_) {
      cache[path] = null;
      return null;
    }
  }

  static void _drawMaterialIcon(
    Canvas canvas,
    GraphNode node,
    double iconX,
    double iconY,
    double iconSize,
  ) {
    final iconData =
        node.icon ?? (node.isContainer ? Icons.folder : Icons.widgets);
    final textPainter = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(iconData.codePoint),
        style: TextStyle(
          fontSize: iconSize,
          fontFamily: iconData.fontFamily,
          package: iconData.fontPackage,
          color: node.color,
        ),
      ),
      textDirection: TextDirection.ltr,
    );
    textPainter.layout();
    textPainter.paint(canvas, Offset(iconX, iconY));
  }

  static void _drawEdges(
    Canvas canvas,
    GraphProvider provider,
    List<AggregatedEdge> edges,
  ) {
    for (final edge in edges) {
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
      );
    }
  }
}
