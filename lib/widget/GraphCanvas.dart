import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../model/graph_models.dart';
import '../provider/graph_provider.dart';
import 'NodeWidget.dart';
import '../util/edge_painter.dart';
import 'PropertySidebar.dart';
import '../service/supabase_service.dart';

class RemoteCursorWidget extends StatelessWidget {
  final UserPresence presence;
  const RemoteCursorWidget({Key? key, required this.presence})
    : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: presence.position.dx,
      top: presence.position.dy,
      child: IgnorePointer(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.navigation, color: presence.color, size: 24),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              decoration: BoxDecoration(
                color: presence.color,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                presence.name,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class NodeWidgetById extends StatelessWidget {
  final String id;
  const NodeWidgetById({Key? key, required this.id}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Selector<GraphProvider, GraphNode?>(
      selector: (_, p) => p.nodesMap[id],
      builder: (context, node, _) {
        if (node == null) return const SizedBox.shrink();
        return NodeWidget(node: node);
      },
    );
  }
}

class GraphCanvas extends StatefulWidget {
  const GraphCanvas({super.key});

  @override
  State<GraphCanvas> createState() => _GraphCanvasState();
}

class _GraphCanvasState extends State<GraphCanvas> {
  static const double _canvasSize = 10000;

  final TransformationController _transformController =
      TransformationController();

  final ValueNotifier<int> _zoomNotifier = ValueNotifier<int>(100);

  @override
  void initState() {
    super.initState();
    _transformController.addListener(_handleTransformChanged);

    // Aspetta che il layout sia costruito, poi centra la telecamera
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _centerCanvas();
    });
  }

  /// Dimensione dell'area visibile, esclusa la toolbar.
  Size get _viewportSize => context.size ?? MediaQuery.sizeOf(context);

  void _centerCanvas() {
    final size = _viewportSize;
    _transformController.value = Matrix4.translationValues(
      (size.width - _canvasSize) / 2,
      (size.height - _canvasSize) / 2,
      0,
    );
  }

  void _handleTransformChanged() {
    final Matrix4 matrix = _transformController.value;
    final double scale = sqrt(
      matrix.entry(0, 0) * matrix.entry(0, 0) +
          matrix.entry(1, 0) * matrix.entry(1, 0),
    );
    double percentage = scale * 100;
    _zoomNotifier.value = percentage.round();
  }

  void _handleZoom(bool zoomIn) {
    final Matrix4 matrix = _transformController.value;

    final double currentScale = sqrt(
      matrix.entry(0, 0) * matrix.entry(0, 0) +
          matrix.entry(1, 0) * matrix.entry(1, 0),
    );

    // 1. Calcoliamo il nuovo target e il delta
    double targetScale = zoomIn ? currentScale * 1.2 : currentScale * 0.8;
    targetScale = targetScale.clamp(0.3, 3.0);
    if (targetScale == currentScale) return;

    final double scaleChange = targetScale / currentScale;

    // 2. Il centro dell'area visibile resta fermo durante lo zoom
    final center = _viewportSize.center(Offset.zero);

    // 3. Costruiamo la matrice di zoom attorno al pivot
    // Questo equivale a: sposta il centro a 0,0 -> scala -> riporta il centro dov'era
    final Matrix4 zoomMatrix = Matrix4.identity()
      ..translateByDouble(center.dx, center.dy, 0, 1)
      ..scaleByDouble(scaleChange, scaleChange, 1, 1)
      ..translateByDouble(-center.dx, -center.dy, 0, 1);

    // 4. Moltiplichiamo la matrice di zoom PER la matrice attuale (pre-moltiplicazione)
    _transformController.value = zoomMatrix * matrix;

    // 5. Aggiorniamo il provider
    context.read<GraphProvider>().setZoomScale(targetScale);
  }

  @override
  void dispose() {
    _transformController.removeListener(_handleTransformChanged);
    _transformController.dispose();
    _zoomNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Usiamo read per il riferimento al provider, ma Selector/select per i dati che cambiano
    final provider = context.read<GraphProvider>();

    // Ascoltiamo solo il cambio del tool per l'InteractiveViewer
    final canPan = context.select<GraphProvider, bool>((p) => p.canPanCanvas);

    return Scaffold(
      body: Row(
        children: [
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: Focus(
                    focusNode: provider.canvasFocusNode,
                    autofocus: true,
                    onKeyEvent: (node, event) {
                      return handleShortcut(node, event, provider);
                    }, // I tuoi shortcut
                    child: InteractiveViewer(
                      transformationController: _transformController,
                      // panEnabled a true permette SEMPRE il pan tramite trackpad
                      panEnabled: true,
                      trackpadScrollCausesScale: false,
                      scaleEnabled: true,
                      minScale: 0.3,
                      maxScale: 3.0,
                      constrained: false,
                      boundaryMargin: const EdgeInsets.all(_canvasSize),
                      child: GestureDetector(
                        // Se non siamo in modalita 'pan', consumiamo l'evento di drag (mouse)
                        // così l'InteractiveViewer non sposta la telecamera col mouse.
                        // Gli eventi del trackpad invece bypassano la gesture arena e
                        // vengono comunque gestiti dall'InteractiveViewer!
                        onPanDown: canPan ? null : (_) {},
                        onPanUpdate: canPan ? null : (_) {},
                        child: Listener(
                          // IL CUORE DELL'INPUT CENTRALIZZATO
                          onPointerDown: (event) {
                            if (!provider.canvasFocusNode.hasFocus) {
                              provider.canvasFocusNode.requestFocus();
                            }
                            provider.handlePointerDown(event.localPosition);
                          },
                          onPointerMove: (event) {
                            provider.handlePointerMove(
                              event.localPosition,
                              event.localDelta,
                            );
                            provider.broadcastCursor(event.localPosition);
                          },
                          onPointerUp: (event) {
                            final message = provider.handlePointerUp(
                              event.localPosition,
                            );
                            if (message) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('The edge already exists'),
                                  duration: Duration(seconds: 2),
                                ),
                              );
                            }
                            provider.broadcastCursor(event.localPosition);
                          },
                          onPointerCancel: (_) =>
                              provider.handlePointerCancel(),
                          onPointerHover: (event) {
                            provider.updateCurrentPosition(event.localPosition);
                            provider.broadcastCursor(event.localPosition);
                          },
                          child: Selector<GraphProvider, SystemMouseCursor>(
                            selector: (_, p) => buildCursor(p),
                            builder: (context, cursor, child) {
                              return MouseRegion(cursor: cursor, child: child!);
                            },
                            child: RepaintBoundary(
                              key: provider.canvasBoundaryKey,
                              child: SizedBox(
                                width: _canvasSize,
                                height: _canvasSize,
                                child: Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    Selector<GraphProvider, List<String>>(
                                      selector: (_, p) => p.visibleNodes
                                          .map((n) => n.id)
                                          .toList(),
                                      builder: (context, nodeIds, _) {
                                        return Stack(
                                          clipBehavior: Clip.none,
                                          children: nodeIds.map((id) {
                                            return NodeWidgetById(
                                              key: ValueKey(id),
                                              id: id,
                                            );
                                          }).toList(),
                                        );
                                      },
                                    ),
                                    Positioned.fill(
                                      child: IgnorePointer(
                                        child: RepaintBoundary(
                                          child: CustomPaint(
                                            painter: EdgePainter(
                                              provider: provider,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    // Ghost e SelectionRect devono essere Selector granulari
                                    Selector<
                                      GraphProvider,
                                      ({ToolType tool, Offset? pos})
                                    >(
                                      selector: (_, p) => (
                                        tool: p.activeTool,
                                        pos: p.currentPosition,
                                      ),
                                      builder: (context, data, _) {
                                        if (data.pos != null &&
                                            (data.tool == ToolType.node ||
                                                data.tool ==
                                                    ToolType.container ||
                                                data.tool == ToolType.table)) {
                                          return buildGhost(
                                            data.tool,
                                            provider,
                                          );
                                        }
                                        return const SizedBox.shrink();
                                      },
                                    ),
                                    Selector<
                                      GraphProvider,
                                      ({Offset? start, Offset? current})
                                    >(
                                      selector: (_, p) => (
                                        start: p.startPosition,
                                        current: p.currentPosition,
                                      ),
                                      builder: (context, data, _) {
                                        if (data.start != null &&
                                            data.current != null) {
                                          return buildRectSelection(
                                            data.start!,
                                            data.current!,
                                          );
                                        }
                                        return const SizedBox.shrink();
                                      },
                                    ),
                                    Selector<GraphProvider, List<UserPresence>>(
                                      // Chi non ha ancora mosso il mouse non
                                      // ha una posizione da mostrare
                                      selector: (_, p) => p.remoteUsers.values
                                          .where(
                                            (u) => u.position != Offset.zero,
                                          )
                                          .toList(),
                                      builder: (context, users, _) {
                                        return Stack(
                                          children: users
                                              .map(
                                                (u) => RemoteCursorWidget(
                                                  key: ValueKey(u.id),
                                                  presence: u,
                                                ),
                                              )
                                              .toList(),
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                buildZoomChip(provider),
              ],
            ),
          ),
          const PropertySidebar(),
        ],
      ),
    );
  }

  SystemMouseCursor buildCursor(GraphProvider provider) {
    if (provider.interactionMode == InteractionMode.panning) {
      return SystemMouseCursors.grabbing;
    }
    if (provider.activeTool == ToolType.edge) {
      return SystemMouseCursors.precise;
    }
    if (provider.activeTool == ToolType.explorer) {
      return SystemMouseCursors.help;
    }
    return provider.activeTool == ToolType.pan
        ? SystemMouseCursors.grab
        : SystemMouseCursors.basic;
  }

  KeyEventResult handleShortcut(
    FocusNode node,
    KeyEvent event,
    GraphProvider provider,
  ) {
    // Se il focus è su un campo di testo i tasti servono a scrivere
    if (!node.hasPrimaryFocus) return KeyEventResult.ignored;

    if (event is KeyUpEvent) {
      if (event.logicalKey == LogicalKeyboardKey.space) {
        provider.setTool(ToolType.pointer);
      }
    }
    if (event is KeyDownEvent) {
      final isControlPressed =
          HardwareKeyboard.instance.isControlPressed ||
          HardwareKeyboard.instance.isMetaPressed;

      if (isControlPressed && event.logicalKey == LogicalKeyboardKey.keyC) {
        provider.copySelected();
        return KeyEventResult.handled;
      }

      if (isControlPressed && event.logicalKey == LogicalKeyboardKey.keyV) {
        provider.paste();
        return KeyEventResult.handled;
      }

      if (event.logicalKey == LogicalKeyboardKey.space) {
        provider.setTool(ToolType.pan);
      }
      if (event.logicalKey == LogicalKeyboardKey.escape) {
        provider.setTool(ToolType.pointer);
      }
      if ((event.logicalKey == LogicalKeyboardKey.backspace ||
          event.logicalKey == LogicalKeyboardKey.delete)) {
        provider.deleteSelected();
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.digit1 ||
          event.logicalKey == LogicalKeyboardKey.numpad1) {
        provider.setTool(ToolType.pointer);
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.digit2 ||
          event.logicalKey == LogicalKeyboardKey.numpad2) {
        provider.setTool(ToolType.pan);
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.digit3 ||
          event.logicalKey == LogicalKeyboardKey.numpad3) {
        provider.setTool(ToolType.node);
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.digit4 ||
          event.logicalKey == LogicalKeyboardKey.numpad4) {
        provider.setTool(ToolType.container);
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.digit5 ||
          event.logicalKey == LogicalKeyboardKey.numpad5) {
        provider.setTool(ToolType.table);
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.digit6 ||
          event.logicalKey == LogicalKeyboardKey.numpad6) {
        provider.setTool(ToolType.edge);
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.digit7 ||
          event.logicalKey == LogicalKeyboardKey.numpad7) {
        provider.setTool(ToolType.explorer);
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  Positioned buildZoomChip(GraphProvider provider) {
    return Positioned(
      bottom: 24,
      right: 24,
      child: Center(
        child: Card(
          elevation: 4,
          color: const Color(0xFFFFFFFF),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.remove),
                  onPressed: () => _handleZoom(false),
                  tooltip: "Zoom Out",
                ),
                // Indicatore percentuale attuale
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8.0),
                  child: ValueListenableBuilder<int>(
                    valueListenable: _zoomNotifier,
                    builder: (context, zoom, _) {
                      return Text(
                        "$zoom%",
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      );
                    },
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.add),
                  onPressed: () => _handleZoom(true),
                  tooltip: "Zoom In",
                ),
                const SizedBox(width: 4),
                IconButton(
                  icon: const Icon(Icons.center_focus_strong),
                  iconSize: 20,
                  onPressed: () {
                    _centerCanvas();
                    provider.setZoomScale(1.0);
                  },
                  tooltip: "Reset Zoom",
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  NodeWidget buildGhost(ToolType activeTool, GraphProvider provider) {
    final isContainer = activeTool == ToolType.container;
    final isTable = activeTool == ToolType.table;
    Size previewSize = isContainer
        ? GraphNode.defaultContainerSize
        : isTable
        ? Size(
            GraphNode.defaultTableSize.width,
            GraphNode.tableExpandedHeight(0),
          )
        : GraphNode.defaultNodeSize;

    return NodeWidget(
      isGhost: true,
      node: GraphNode(
        id: 'temp_ghost',
        name: '',
        size: previewSize,
        isContainer: isContainer,
        isTable: isTable,
        position: Offset(
          provider.currentPosition!.dx - previewSize.width / 2,
          provider.currentPosition!.dy - previewSize.height / 2,
        ),
      ),
    );
  }

  Positioned buildRectSelection(Offset start, Offset current) {
    return Positioned.fromRect(
      rect: Rect.fromPoints(start, current),
      child: RepaintBoundary(
        child: Container(
          decoration: BoxDecoration(
            color: Colors.blue.withValues(alpha: 0.1),
            border: Border.all(
              color: Colors.blue,
              width: 1.0 / _transformController.value.getMaxScaleOnAxis(),
            ),
          ),
        ),
      ),
    );
  }
}
