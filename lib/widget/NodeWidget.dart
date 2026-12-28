import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../model/graph_models.dart';
import '../provider/graph_provider.dart';
import '../util/edge_drawing.dart';
import 'node_icon.dart';

class NodeWidget extends StatefulWidget {
  final GraphNode node;
  final bool isGhost;
  final VoidCallback? onTapOut;

  const NodeWidget({
    Key? key,
    required this.node,
    this.isGhost = false,
    this.onTapOut,
  }) : super(key: key);

  @override
  State<NodeWidget> createState() => _NodeWidgetState();
}

class _NodeWidgetState extends State<NodeWidget> {
  late TextEditingController _nameController;
  final FocusNode _textFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.node.name);
  }

  @override
  void didUpdateWidget(covariant NodeWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.node.name != widget.node.name &&
        _nameController.text != widget.node.name) {
      _nameController.text = widget.node.name;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _textFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    var node = widget.node;

    final isSelected = context.select<GraphProvider, bool>(
      (p) => p.selection.contains(node.id),
    );
    final activeTool = context.select<GraphProvider, ToolType>(
      (p) => p.activeTool,
    );
    final isHovered = context.select<GraphProvider, bool>(
      (p) => p.hoveredNodeId == node.id && p.activeTool == ToolType.edge,
    );
    final opacity = context.select<GraphProvider, double>(
      (p) => _calculateOpacity(p, node),
    );

    final targetWidth = node.size.width;
    final targetHeight = node.size.height;

    final showTextBelow =
        !node.isTable && (!node.isContainer || node.isCollapsed);

    // Determina se mostrare le maniglie di ridimensionamento
    final showResizeHandles =
        isSelected && node.isContainer && !node.isCollapsed;

    return Stack(
      clipBehavior: Clip.none, // Fondamentale per far "sbordare" le maniglie
      children: [
        Positioned(
          left: node.position.dx,
          top: node.position.dy,
          child: Opacity(
            opacity: opacity,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // Il Box del Nodo/Container
                Container(
                  width: targetWidth,
                  height: targetHeight,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: node.borderStyle == BorderStyleType.solid
                        ? Border.all(color: node.color, width: 1.5)
                        : null,
                  ),
                  child: node.borderStyle == BorderStyleType.dashed
                      ? CustomPaint(
                          painter: DashedBorderPainter(
                            color: node.color,
                            strokeWidth: 1.5,
                            borderRadius: 16,
                          ),
                          child: buildNode(node, context),
                        )
                      : buildNode(node, context),
                ),

                // Rettangolo di selezione esterno (Blue Glow/Border)
                if (isSelected || isHovered)
                  Positioned(
                    left: -3,
                    top: -3,
                    right: -3,
                    bottom: -3,
                    child: IgnorePointer(
                      child: Container(
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: Colors.blue.withValues(alpha: 0.6),
                            width: 2.0,
                          ),
                          borderRadius: BorderRadius.circular(19),
                        ),
                      ),
                    ),
                  ),

                // ==========================================
                // NUOVO: Maniglie e Cursori di Resize
                // ==========================================
                if (showResizeHandles && activeTool == ToolType.pointer)
                  Positioned.fill(
                    // Chiamiamo il nuovo metodo
                    child: _buildContinuousResizeHandles(
                      targetWidth,
                      targetHeight,
                    ),
                  ),
              ],
            ),
          ),
        ),

        // Testo in basso
        if (showTextBelow) ...[
          Positioned(
            left: node.position.dx - 30,
            top: node.position.dy + targetHeight + 4,
            child: SizedBox(
              width: targetWidth + 60,
              child: _buildTextField(context),
            ),
          ),
        ],
      ],
    );
  }

  // ==========================================
  // METODI HELPER DA AGGIUNGERE ALLA CLASSE
  // ==========================================

  double _calculateOpacity(GraphProvider provider, GraphNode node) {
    if (widget.isGhost) return 0.5;
    if (provider.activeTool == ToolType.explorer &&
        provider.hoveredNodeId != null) {
      if (!provider.explorerActiveNodes.contains(node.id)) {
        return 0.2;
      }
    }
    return 1.0;
  }

  Widget _buildContinuousResizeHandles(double w, double h) {
    // Spessore dell'area sensibile invisibile lungo il bordo
    const double thickness = 20.0;
    const double halfThickness = thickness / 2;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        // ------------------------------------------
        // 1. LE BARRE DEI BORDI (Lati)
        // ------------------------------------------

        // Bordo Ovest (Left)
        _buildEdgeBar(
          left: -halfThickness,
          top: halfThickness,
          // Inset di metà spessore per non sovrapporsi agli angoli
          width: thickness,
          height: h - thickness,
          cursor: SystemMouseCursors.resizeLeftRight,
        ),
        // Bordo Est (Right)
        _buildEdgeBar(
          left: w - halfThickness,
          top: halfThickness,
          width: thickness,
          height: h - thickness,
          cursor: SystemMouseCursors.resizeLeftRight,
        ),
        // Bordo Nord (Top)
        _buildEdgeBar(
          left: halfThickness,
          top: -halfThickness,
          width: w - thickness,
          height: thickness,
          cursor: SystemMouseCursors.resizeUpDown,
        ),
        // Bordo Sud (Bottom)
        _buildEdgeBar(
          left: halfThickness,
          top: h - halfThickness,
          width: w - thickness,
          height: thickness,
          cursor: SystemMouseCursors.resizeUpDown,
        ),

        // ------------------------------------------
        // 2. GLI ANGOLI (Sopra le barre)
        // Manteniamo dei quadrati specifici negli angoli per mostrare
        // i cursori diagonali corretti.
        // ------------------------------------------

        // Top-Left
        _buildCornerHandle(
          -halfThickness,
          -halfThickness,
          thickness,
          SystemMouseCursors.resizeUpLeftDownRight,
        ),
        // Top-Right
        _buildCornerHandle(
          w - halfThickness,
          -halfThickness,
          thickness,
          SystemMouseCursors.resizeUpRightDownLeft,
        ),
        // Bottom-Left
        _buildCornerHandle(
          -halfThickness,
          h - halfThickness,
          thickness,
          SystemMouseCursors.resizeUpRightDownLeft,
        ),
        // Bottom-Right
        _buildCornerHandle(
          w - halfThickness,
          h - halfThickness,
          thickness,
          SystemMouseCursors.resizeUpLeftDownRight,
        ),
      ],
    );
  }

  // Helper per creare una barra perimetrale
  Widget _buildEdgeBar({
    required double left,
    required double top,
    required double width,
    required double height,
    required SystemMouseCursor cursor,
  }) {
    return Positioned(
      left: left,
      top: top,
      child: MouseRegion(
        cursor: cursor,
        child: Container(
          width: width,
          height: height,
          color: Colors.transparent, // Invisibile ma capta il mouse
        ),
      ),
    );
  }

  // Helper per creare l'angolo sensibile (uguale a prima ma trasparente)
  Widget _buildCornerHandle(
    double left,
    double top,
    double size,
    SystemMouseCursor cursor,
  ) {
    return Positioned(
      left: left,
      top: top,
      child: MouseRegion(
        cursor: cursor,
        child: Container(width: size, height: size, color: Colors.transparent),
      ),
    );
  }

  Widget buildExpanded(GraphNode node, BuildContext context) {
    final targetWidth = node.isCollapsed
        ? GraphNode.defaultNodeSize.width
        : node.size.width;

    return Stack(
      children: [
        Positioned(
          top: 4,
          left: 4,
          // RIMOSSO "right: 4": ora lasciamo la Row libera di stringersi sul contenuto
          child: Row(
            mainAxisSize: MainAxisSize.min,
            // Costringe la Row a stringersi al minimo
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                onTap: () {
                  context.read<GraphProvider>().toggleCollapse(node.id);
                },
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: const BoxDecoration(
                    color: Colors.transparent,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    node.isCollapsed ? Icons.unfold_more : Icons.unfold_less,
                    size: 18,
                    color: Colors.grey.shade600,
                  ),
                ),
              ),
              const SizedBox(width: 4),

              NodeIcon(
                materialIcon: node.icon,
                iconAssetPath: node.iconAssetPath,
                size: 20,
                color: node.color,
              ),

              const SizedBox(width: 8),

              // FIX: IntrinsicWidth stringe il TextField attorno al suo testo
              IntrinsicWidth(
                child: ConstrainedBox(
                  // Consiglio: metti dei limiti (constraints) di sicurezza
                  constraints: BoxConstraints(
                    minWidth: 60,
                    // Evita che il TextField diventi invisibile se cancelli tutto il testo
                    maxWidth:
                        targetWidth -
                        60, // Evita che uscendo dal box rompa il layout
                  ),
                  child: _buildTextField(context),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget buildNode(GraphNode node, BuildContext context) {
    if (node.isTable) {
      return _buildTable(node, context);
    }

    if (node.isContainer && !node.isCollapsed) {
      return buildExpanded(node, context);
    } else {
      return buildCollapse(node, context);
    }
  }

  Widget _buildTable(GraphNode node, BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: GraphNode.tableHeaderHeight,
          padding: const EdgeInsets.only(left: 10, right: 4),
          decoration: BoxDecoration(
            color: node.color.withValues(alpha: 0.12),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
          ),
          child: Row(
            children: [
              Icon(Icons.table_chart_outlined, size: 18, color: node.color),
              const SizedBox(width: 8),
              Expanded(
                child: _InlineNodeTextEditor(
                  key: ValueKey('${node.id}-table-name'),
                  value: node.name,
                  hint: 'Table',
                  style: const TextStyle(
                    color: Colors.black87,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                  onChanged: (value) => context
                      .read<GraphProvider>()
                      .updateNameNode(node.id, value),
                ),
              ),
              IconButton(
                key: ValueKey('${node.id}-table-toggle'),
                tooltip: node.isTableExpanded
                    ? 'Collapse table'
                    : 'Expand table',
                onPressed: () =>
                    context.read<GraphProvider>().toggleTableExpansion(node.id),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 32,
                  height: 32,
                ),
                icon: Icon(
                  node.isTableExpanded ? Icons.expand_less : Icons.expand_more,
                  size: 20,
                  color: Colors.grey.shade700,
                ),
              ),
            ],
          ),
        ),
        if (node.isTableExpanded) ...[
          _buildTableRow(node: node, index: -1, field: null, isHeader: true),
          ...node.tableFields.asMap().entries.map(
            (entry) => _buildTableRow(
              node: node,
              index: entry.key,
              field: entry.value,
            ),
          ),
          SizedBox(
            height: GraphNode.tableAddFieldRowHeight,
            child: TextButton.icon(
              key: ValueKey('${node.id}-add-field'),
              onPressed: () =>
                  context.read<GraphProvider>().addTableField(node.id),
              icon: const Icon(Icons.add, size: 16),
              label: const Text('Add field'),
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
                textStyle: const TextStyle(fontSize: 12),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildTableRow({
    required GraphNode node,
    required int index,
    required GraphTableField? field,
    bool isHeader = false,
  }) {
    final color = isHeader ? Colors.grey.shade100 : Colors.white;
    final textStyle = TextStyle(
      color: isHeader ? Colors.black54 : Colors.black87,
      fontSize: 12,
      fontWeight: isHeader ? FontWeight.w600 : FontWeight.normal,
    );

    return Container(
      height: isHeader
          ? GraphNode.tableColumnHeaderHeight
          : GraphNode.tableFieldRowHeight,
      decoration: BoxDecoration(
        color: color,
        border: Border(top: BorderSide(color: Colors.grey.shade200)),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: isHeader
                  ? Text('Name', style: textStyle)
                  : _InlineNodeTextEditor(
                      key: ValueKey('${node.id}-field-$index-name'),
                      value: field!.name,
                      hint: 'Field name',
                      style: textStyle,
                      onChanged: (value) => context
                          .read<GraphProvider>()
                          .editTableField(node.id, index, name: value),
                    ),
            ),
          ),
          Container(width: 1, color: Colors.grey.shade200),
          Expanded(
            flex: 2,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: isHeader
                  ? Text('Type', style: textStyle)
                  : _InlineNodeTextEditor(
                      key: ValueKey('${node.id}-field-$index-type'),
                      value: field!.type,
                      hint: 'Type',
                      style: textStyle,
                      onChanged: (value) => context
                          .read<GraphProvider>()
                          .editTableField(node.id, index, type: value),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Stack buildCollapse(GraphNode node, BuildContext context) {
    return Stack(
      children: [
        // Icona principale al centro del box
        Center(
          child: NodeIcon(
            materialIcon: node.icon,
            iconAssetPath: node.iconAssetPath,
            size: 32,
            color: node.color,
          ),
        ),
        if (node.isContainer)
          Positioned(
            top: 4,
            left: 4,
            child: Row(
              children: [
                GestureDetector(
                  onTap: () {
                    // Assicurati di avere questo metodo nel tuo provider per gestire il collapse
                    context.read<GraphProvider>().toggleCollapse(node.id);
                  },
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: const BoxDecoration(
                      color: Colors.transparent,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      node.isCollapsed ? Icons.unfold_more : Icons.unfold_less,
                      size: 18,
                      color: Colors.grey.shade600,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildTextField(BuildContext context) {
    final provider = context.read<GraphProvider>();
    var containerCollapsed =
        (widget.node.isContainer && !widget.node.isCollapsed) ||
        widget.node.isTable;
    return TextField(
      controller: _nameController,
      onTap: () => provider.setIsTextEdit(true),
      onTapOutside: (_) {
        provider.endTextEdit();
        widget.onTapOut?.call();
      },
      onSubmitted: (_) => provider.endTextEdit(),
      onChanged: (val) => provider.updateNameNode(widget.node.id, val),
      focusNode: _textFocusNode,
      textAlign: containerCollapsed ? TextAlign.left : TextAlign.center,
      maxLines: null,
      decoration: InputDecoration(
        isDense: true,
        contentPadding: EdgeInsets.zero,
        border: InputBorder.none,
        hintText: widget.node.isTable
            ? 'Table'
            : widget.node.isContainer
            ? 'Container'
            : 'Node',
        // FIX: Hint text in grigio chiaro
        hintStyle: TextStyle(
          color: Colors.grey.shade400, // Colore grigio chiaro per l'hint
          fontWeight: FontWeight.normal,
        ),
      ),
      style: const TextStyle(
        color: Colors.black87,
        fontWeight: FontWeight.bold,
        fontSize: 13,
      ),
    );
  }
}

class _InlineNodeTextEditor extends StatefulWidget {
  final String value;
  final String hint;
  final TextStyle style;
  final ValueChanged<String> onChanged;

  const _InlineNodeTextEditor({
    super.key,
    required this.value,
    required this.hint,
    required this.style,
    required this.onChanged,
  });

  @override
  State<_InlineNodeTextEditor> createState() => _InlineNodeTextEditorState();
}

class _InlineNodeTextEditorState extends State<_InlineNodeTextEditor> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.value);
  }

  @override
  void didUpdateWidget(covariant _InlineNodeTextEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value && _controller.text != widget.value) {
      _controller.value = TextEditingValue(
        text: widget.value,
        selection: TextSelection.collapsed(offset: widget.value.length),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.read<GraphProvider>();
    return TextField(
      controller: _controller,
      maxLines: 1,
      style: widget.style,
      decoration: InputDecoration(
        hintText: widget.hint,
        hintStyle: widget.style.copyWith(color: Colors.grey.shade400),
        isDense: true,
        contentPadding: EdgeInsets.zero,
        border: InputBorder.none,
      ),
      onTap: () => provider.setIsTextEdit(true),
      onTapOutside: (_) => provider.endTextEdit(),
      onSubmitted: (_) => provider.endTextEdit(),
      onChanged: widget.onChanged,
    );
  }
}

class DashedBorderPainter extends CustomPainter {
  final Color color;
  final double strokeWidth;
  final double borderRadius;
  final double dashWidth;
  final double dashSpace;

  DashedBorderPainter({
    required this.color,
    this.strokeWidth = 1.0,
    this.borderRadius = 0,
    this.dashWidth = 5.0,
    this.dashSpace = 3.0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke;

    final RRect rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, size.width, size.height),
      Radius.circular(borderRadius),
    );

    final Path path = Path()..addRRect(rrect);

    canvas.drawPath(EdgeDrawing.dashed(path, dashWidth, dashSpace), paint);
  }

  @override
  bool shouldRepaint(covariant DashedBorderPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.borderRadius != borderRadius;
  }
}
