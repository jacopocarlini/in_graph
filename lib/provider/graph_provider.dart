import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../model/graph_models.dart';
import '../util/edge_routing_service.dart';
import '../service/supabase_service.dart';

enum InteractionMode {
  idle,
  tool,
  panning,
  clicking,
  draggingNode,
  resizingNode,
  rectSelecting,
  creatingEdge,
}

/// Posizione di una freccia tra quelle collegate agli stessi nodi: serve a
/// distribuirle lungo il bordo senza sovrapporle.
typedef _EdgeSlot = ({int source, int target, int lane});

class GraphProvider extends ChangeNotifier {
  static const _uuid = Uuid();

  // ==========================================
  // VARIABILI DI STATO
  // ==========================================
  InteractionMode _interactionMode = InteractionMode.idle;

  final List<GraphNode> _nodes = [];
  Map<String, GraphNode> _nodesMap = {};
  final List<GraphEdge> _edges = [];

  ToolType _activeTool = ToolType.pointer;
  List<String> _selectionNodes = [];
  List<String> _selectedEdges = [];

  Offset? _startPosition;
  Offset? _currentPosition;
  double? _zoomScale;
  bool _isTextEdit = false;

  String? _draftEdgeSourceId;
  Offset? _draftEdgeTarget;
  Alignment? _activeResizeHandle;
  Rect _resizeStartRect = Rect.zero;
  Offset _resizeDelta = Offset.zero;
  String? _interactingNodeId;
  String? _hoveredNodeId;

  // ==========================================
  // APPUNTI (CLIPBOARD)
  // ==========================================
  List<GraphNode> _clipboardNodes = [];
  List<GraphEdge> _clipboardEdges = [];
  int _pasteCount = 0;

  // ==========================================
  // COLLABORAZIONE
  // ==========================================
  String? _currentGraphId;
  RealtimeChannel? _channel;
  final Map<String, UserPresence> _remoteUsers = {};

  static const _broadcastInterval = Duration(milliseconds: 100);
  static const _cursorInterval = Duration(milliseconds: 50);
  static const _saveInterval = Duration(milliseconds: 800);
  Timer? _broadcastTimer;
  Timer? _cursorTimer;
  Timer? _saveTimer;
  Offset? _pendingCursor;
  bool _isDisposed = false;

  Map<String, UserPresence> get remoteUsers => _remoteUsers;
  String? get currentGraphId => _currentGraphId;

  void _setupRealtime(String graphId) {
    final previous = _channel;
    if (previous != null) SupabaseService.client.removeChannel(previous);

    final channel = SupabaseService.client.channel('graph_$graphId');
    _channel = channel;

    channel
        .onBroadcast(
          event: 'cursor',
          callback: (payload) {
            final presence = UserPresence.fromJson(payload);
            if (presence.id == CollaborationManager.myId) return;
            _remoteUsers[presence.id] = presence;
            notifyListeners();
          },
        )
        .onBroadcast(event: 'graph_update', callback: applyRemoteGraph)
        .onPresenceSync((_) {
          final online = {
            for (final state in channel.presenceState())
              for (final presence in state.presences)
                if (presence.payload['id'] != CollaborationManager.myId)
                  presence.payload['id'] as String: presence.payload,
          };
          _remoteUsers.removeWhere((id, _) => !online.containsKey(id));
          online.forEach((id, payload) {
            _remoteUsers.putIfAbsent(id, () => UserPresence.fromJson(payload));
          });
          notifyListeners();
        })
        .subscribe((status, [error]) async {
          if (status == RealtimeSubscribeStatus.subscribed) {
            await channel.track({
              'id': CollaborationManager.myId,
              'name': CollaborationManager.myName,
              'color': CollaborationManager.myColor.toARGB32(),
            });
          }
        });
  }

  void broadcastCursor(Offset position) {
    if (_channel == null) return;
    _pendingCursor = position;
    _cursorTimer ??= Timer(_cursorInterval, () {
      _cursorTimer = null;
      _channel?.sendBroadcastMessage(
        event: 'cursor',
        payload: UserPresence(
          id: CollaborationManager.myId,
          name: CollaborationManager.myName,
          color: CollaborationManager.myColor,
          position: _pendingCursor!,
        ).toJson(),
      );
    });
  }

  Map<String, dynamic> _toMap() => {
    'nodes': _nodes.map((n) => n.toMap()).toList(),
    'edges': _edges.map((e) => e.toMap()).toList(),
  };

  /// Raggruppa le modifiche ravvicinate: durante un drag arrivano decine di
  /// eventi al secondo e ognuno invierebbe e salverebbe l'intero grafo.
  void _scheduleSync() {
    if (_channel == null) return;
    _broadcastTimer ??= Timer(_broadcastInterval, _flushBroadcast);
    _saveTimer ??= Timer(_saveInterval, _flushSave);
  }

  void _flushBroadcast() {
    if (_broadcastTimer == null) return;
    _broadcastTimer!.cancel();
    _broadcastTimer = null;
    _channel?.sendBroadcastMessage(event: 'graph_update', payload: _toMap());
  }

  Future<void> _flushSave() async {
    if (_saveTimer == null) return;
    _saveTimer!.cancel();
    _saveTimer = null;
    try {
      await _writeToDatabase(_currentGraphId!);
    } catch (e) {
      debugPrint('Error saving to DB: $e');
    }
  }

  Future<void> _writeToDatabase(String graphId) =>
      SupabaseService.client.from('shared_graphs').upsert({
        'id': graphId,
        'data': _toMap(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });

  /// Ritorna l'id del grafo condiviso, oppure null se il salvataggio fallisce.
  Future<String?> createShareLink() async {
    try {
      final id = _currentGraphId ?? _uuid.v4();
      await _writeToDatabase(id);
      if (_isDisposed) return null;
      _currentGraphId = id;
      if (_channel == null) _setupRealtime(id);
      return id;
    } catch (e) {
      debugPrint('Error creating share link: $e');
      return null;
    }
  }

  /// Ritorna false se il grafo non esiste o non è raggiungibile.
  Future<bool> loadGraph(String graphId) async {
    try {
      final response = await SupabaseService.client
          .from('shared_graphs')
          .select('data')
          .eq('id', graphId)
          .single();
      if (_isDisposed) return false;

      applyRemoteGraph(response['data'] as Map);
      _currentGraphId = graphId;
      _setupRealtime(graphId);
      return true;
    } catch (e) {
      debugPrint('Error loading graph: $e');
      return false;
    }
  }

  /// Sostituisce il grafo con quello ricevuto, senza ritrasmetterlo.
  void applyRemoteGraph(Map<dynamic, dynamic> data) {
    // Le modifiche locali in attesa vanno inviate prima di essere sovrascritte.
    _flushBroadcast();

    // Il parsing avviene prima della sostituzione: dati malformati non devono
    // svuotare il grafo corrente.
    final nodes = [
      for (final n in data['nodes'] as List? ?? const [])
        GraphNode.fromMap(n as Map),
    ];
    final edges = [
      for (final e in data['edges'] as List? ?? const [])
        GraphEdge.fromMap(e as Map),
    ];
    _replaceGraph(nodes, edges);
    notifyListeners();
  }

  void _replaceGraph(List<GraphNode> nodes, List<GraphEdge> edges) {
    _nodes
      ..clear()
      ..addAll(nodes);
    _edges
      ..clear()
      ..addAll(edges);
    _nodesMap = {for (final n in _nodes) n.id: n};
    _removeInvalidParents();
    _invalidateCache();
    _pruneSelection();
  }

  /// Rimuove i riferimenti a padri inesistenti e i cicli (A in B, B in A).
  void _removeInvalidParents() {
    for (int i = 0; i < _nodes.length; i++) {
      final node = _nodes[i];
      if (node.parentId == null) continue;
      if (!_nodesMap.containsKey(node.parentId) ||
          _ancestorsOf(node.id).any((a) => a.parentId == node.id) ||
          node.parentId == node.id) {
        _replaceNodeAt(i, node.copyWith(clearParent: true));
      }
    }
  }

  @override
  void notifyListeners() {
    if (!_isDisposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _flushBroadcast();
    _flushSave();
    _isDisposed = true;
    _cursorTimer?.cancel();
    final channel = _channel;
    _channel = null;
    if (channel != null) SupabaseService.client.removeChannel(channel);
    canvasFocusNode.dispose();
    super.dispose();
  }

  // ==========================================
  // CACHE E OTTIMIZZAZIONI
  // ==========================================
  List<AggregatedEdge>? _cachedAggregatedEdges;
  List<GraphNode>? _cachedVisibleNodes;
  ({Set<String> nodes, Set<String> edges})? _cachedExplorer;
  final Map<String, _EdgeSlot> _edgeSlots = {};
  final Map<String, int> _portCounts = {};
  final Map<String, List<Offset>> _edgePathCache = {};

  void _invalidateCache({bool pathsOnly = false}) {
    _edgePathCache.clear();
    _cachedVisibleNodes = null;
    if (!pathsOnly) {
      _cachedAggregatedEdges = null;
      _cachedExplorer = null;
    }
  }

  void _replaceNodeAt(int index, GraphNode node) {
    _nodes[index] = node;
    _nodesMap[node.id] = node;
    _cachedVisibleNodes = null;
  }

  /// Applica [change] al nodo e notifica. Ritorna senza effetti se non esiste.
  void _updateNode(
    String id,
    GraphNode Function(GraphNode node) change, {
    bool affectsPaths = false,
  }) {
    final index = _nodes.indexWhere((n) => n.id == id);
    if (index == -1) return;
    _replaceNodeAt(index, change(_nodes[index]));
    if (affectsPaths) _invalidateCache(pathsOnly: true);
    _notifyAndBroadcast();
  }

  /// Antenati del nodo, dal padre in su. Si ferma se incontra un ciclo.
  Iterable<GraphNode> _ancestorsOf(String nodeId) sync* {
    final visited = {nodeId};
    var parentId = _nodesMap[nodeId]?.parentId;
    while (parentId != null && visited.add(parentId)) {
      final parent = _nodesMap[parentId];
      if (parent == null) return;
      yield parent;
      parentId = parent.parentId;
    }
  }

  Set<String> _withDescendants(Iterable<String> ids) {
    final children = <String, List<String>>{};
    for (final node in _nodes) {
      final parentId = node.parentId;
      if (parentId != null) (children[parentId] ??= []).add(node.id);
    }

    final result = <String>{};
    final pending = [...ids];
    while (pending.isNotEmpty) {
      final id = pending.removeLast();
      if (result.add(id)) pending.addAll(children[id] ?? const []);
    }
    return result;
  }

  /// Tutti i nodi delle gerarchie a cui appartengono [ids].
  Set<String> hierarchyOf(Iterable<String> ids) =>
      _withDescendants(ids.map((id) => _ancestorsOf(id).lastOrNull?.id ?? id));

  /// Porta i nodi in fondo alla lista, cioè in primo piano.
  void _bringToFront(Set<String> ids) {
    final front = _nodes.where((n) => ids.contains(n.id)).toList();
    if (front.isEmpty) return;
    _nodes
      ..removeWhere((n) => ids.contains(n.id))
      ..addAll(front);
    _invalidateCache(pathsOnly: true);
  }

  bool get _isInteracting =>
      _interactionMode == InteractionMode.draggingNode ||
      _interactionMode == InteractionMode.resizingNode ||
      _interactionMode == InteractionMode.rectSelecting ||
      _interactionMode == InteractionMode.creatingEdge;

  /// GlobalKey usata dal GraphCanvas per identificare il RepaintBoundary del canvas.
  /// La toolbar la usa per catturare il PNG dell'intero grafo.
  final GlobalKey canvasBoundaryKey = GlobalKey();

  /// Focus del canvas: le scorciatoie sono attive solo quando lo possiede.
  final FocusNode canvasFocusNode = FocusNode(debugLabel: 'GraphCanvas');

  // Controlla se la telecamera può muoversi: solo se il tool attivo è il PAN
  bool get canPanCanvas => _activeTool == ToolType.pan;

  InteractionMode get interactionMode => _interactionMode;

  // ==========================================
  // GETTER GENERALI
  // ==========================================
  Offset? get currentPosition => _currentPosition;

  List<GraphNode> get nodes => _nodes;

  Map<String, GraphNode> get nodesMap => _nodesMap;

  List<GraphEdge> get edges => _edges;

  ToolType get activeTool => _activeTool;

  List<String> get selection => _selectionNodes;

  List<String> get selectedEdgeIds => _selectedEdges;

  Offset? get startPosition => _startPosition;

  bool get isTextEdit => _isTextEdit;

  double get zoomScale => _zoomScale ?? 1.0;

  String? get hoveredNodeId => _hoveredNodeId;

  TempEdge? get tempEdge {
    if (_draftEdgeSourceId != null && _draftEdgeTarget != null) {
      return TempEdge(
        sourceId: _draftEdgeSourceId!,
        currentPosition: _draftEdgeTarget!,
      );
    }
    return null;
  }

  bool get isCreatingEdge => _draftEdgeSourceId != null;

  String? get draftEdgeSourceId => _draftEdgeSourceId;

  Offset? get draftEdgeTarget => _draftEdgeTarget;

  void _notifyAndBroadcast() {
    notifyListeners();
    _scheduleSync();
  }

  // ==========================================
  // GESTIONE CANVAS E STATO GLOBALE
  // ==========================================
  void setTool(ToolType tool) {
    _activeTool = tool;
    _draftEdgeSourceId = null;
    _draftEdgeTarget = null;
    _setHoveredNode(null);
    clearSelection();
  }

  void setZoomScale(double zoomScale) {
    _zoomScale = zoomScale;
    notifyListeners();
  }

  void updateCurrentPosition(Offset position) {
    if (_currentPosition == position) return;
    _currentPosition = position;
    final hoverChanged = _updateHoverState(position);
    final shouldUpdateGhost =
        _activeTool == ToolType.node ||
        _activeTool == ToolType.container ||
        _activeTool == ToolType.table;

    if (hoverChanged || shouldUpdateGhost) {
      notifyListeners();
    }
  }

  bool _updateHoverState(Offset position) {
    // Gestione Hover per il tool Edge o Explorer
    final tracksHover =
        _activeTool == ToolType.edge || _activeTool == ToolType.explorer;
    return _setHoveredNode(tracksHover ? _hitTestNodes(position)?.id : null);
  }

  bool _setHoveredNode(String? id) {
    if (_hoveredNodeId == id) return false;
    _hoveredNodeId = id;
    _cachedExplorer = null;
    return true;
  }

  // ==========================================
  // GESTIONE SELEZIONE E RIMOZIONE
  // ==========================================
  void setSelection(String id) {
    _selectionNodes = [id];
    _isTextEdit = false;
    _selectedEdges.clear();
    notifyListeners();
  }

  void clearSelection() {
    _selectionNodes.clear();
    _selectedEdges.clear();
    notifyListeners();
  }

  /// Toglie dalla selezione gli elementi che non esistono o non si vedono più.
  void _pruneSelection() {
    final visibleIds = visibleNodes.map((n) => n.id).toSet();
    final edgeIds = getAggregatedEdges().map((e) => e.id).toSet();
    _selectionNodes = _selectionNodes.where(visibleIds.contains).toList();
    _selectedEdges = _selectedEdges.where(edgeIds.contains).toList();
  }

  bool trySelectEdgeAt(Offset localPosition) {
    _selectedEdges.clear();

    final aggregatedEdges = getAggregatedEdges();
    String? bestEdgeId;

    for (var edge in aggregatedEdges) {
      final points = getEdgePath(edge);

      // Usiamo una soglia di hit-test un po' più generosa (16.0 pixel)
      if (EdgeRoutingService.isPointNearEdge(localPosition, points, 16.0)) {
        bestEdgeId = edge.id;
        break;
      }
    }

    if (bestEdgeId != null) {
      _selectedEdges.add(bestEdgeId);
      _selectionNodes.clear();
      notifyListeners();
      return true;
    }

    notifyListeners();
    return false;
  }

  void updateSelectionFromRect(Rect selectionRect) {
    if (_selectInRect(selectionRect)) notifyListeners();
  }

  bool _selectInRect(Rect area) {
    final nodeIds = [
      for (final node in visibleNodes)
        if (area.left <= node.position.dx &&
            area.top <= node.position.dy &&
            area.right >= node.position.dx + node.size.width &&
            area.bottom >= node.position.dy + node.size.height)
          node.id,
    ];
    final edgeIds = [
      for (final edge in getAggregatedEdges())
        if (getEdgePath(edge) case final points
            when points.isNotEmpty && points.every(area.contains))
          edge.id,
    ];

    if (listEquals(nodeIds, _selectionNodes) &&
        listEquals(edgeIds, _selectedEdges)) {
      return false;
    }
    _selectionNodes = nodeIds;
    _selectedEdges = edgeIds;
    return true;
  }

  void deleteSelected() {
    if (_selectionNodes.isEmpty && _selectedEdges.isEmpty) return;

    final deletedIds = _selectionNodes.toSet();
    final selectedEdges = _selectedEdges.toSet();

    // Gli edge selezionati sono quelli aggregati: risaliamo a quelli reali.
    _edges.removeWhere(
      (edge) =>
          deletedIds.contains(edge.sourceId) ||
          deletedIds.contains(edge.targetId) ||
          selectedEdges.contains(_visibleEdgeKey(edge)),
    );

    // I figli rimasti passano al primo antenato non eliminato.
    for (int i = 0; i < _nodes.length; i++) {
      final node = _nodes[i];
      if (deletedIds.contains(node.id) || !deletedIds.contains(node.parentId)) {
        continue;
      }
      final newParent = _ancestorsOf(
        node.id,
      ).where((a) => !deletedIds.contains(a.id)).firstOrNull;
      _replaceNodeAt(
        i,
        node.copyWith(parentId: newParent?.id, clearParent: newParent == null),
      );
    }

    _nodes.removeWhere((node) => deletedIds.contains(node.id));
    deletedIds.forEach(_nodesMap.remove);

    _selectionNodes = [];
    _selectedEdges = [];
    _invalidateCache();
    _notifyAndBroadcast();
  }

  // ==========================================
  // GESTIONE COPIA E INCOLLA
  // ==========================================
  void copySelected() {
    if (_selectionNodes.isEmpty) return;

    // Un container si copia insieme al suo contenuto.
    final copiedIds = _withDescendants(_selectionNodes);
    final selectedEdges = _selectedEdges.toSet();

    _clipboardNodes = _nodes.where((n) => copiedIds.contains(n.id)).toList();

    // Archi tra nodi copiati, più quelli selezionati che toccano un nodo copiato
    _clipboardEdges = _edges.where((e) {
      final hasSource = copiedIds.contains(e.sourceId);
      final hasTarget = copiedIds.contains(e.targetId);
      return (hasSource && hasTarget) ||
          ((hasSource || hasTarget) &&
              selectedEdges.contains(_visibleEdgeKey(e)));
    }).toList();
    _pasteCount = 0;
  }

  void paste() {
    if (_clipboardNodes.isEmpty) return;

    // Ogni incolla si sposta un po' di più, per non sovrapporre le copie
    _pasteCount++;
    final pasteOffset = const Offset(40, 40) * _pasteCount.toDouble();
    final idMapping = {
      for (final node in _clipboardNodes) node.id: 'node_${_uuid.v4()}',
    };

    final pastedNodes = _clipboardNodes.map((node) {
      final parentId = idMapping[node.parentId] ?? node.parentId;
      return node.copyWith(
        id: idMapping[node.id],
        position: node.position + pasteOffset,
        parentId: parentId,
        clearParent: parentId == null,
      );
    }).toList();
    _nodes.addAll(pastedNodes);
    for (final node in pastedNodes) {
      _nodesMap[node.id] = node;
    }

    final pastedEdges = _clipboardEdges
        .map(
          (edge) => edge.copyWith(
            id: 'edge_${_uuid.v4()}',
            sourceId: idMapping[edge.sourceId],
            targetId: idMapping[edge.targetId],
          ),
        )
        // Il nodo non copiato all'altro capo può essere stato eliminato
        .where(
          (e) =>
              _nodesMap.containsKey(e.sourceId) &&
              _nodesMap.containsKey(e.targetId),
        )
        .toList();
    _edges.addAll(pastedEdges);

    _recalculateHierarchyBasedOnGeometry();
    _invalidateCache();
    _selectionNodes = pastedNodes.map((n) => n.id).toList();
    _selectedEdges = pastedEdges.map(_visibleEdgeKey).toSet().toList();
    _pruneSelection();
    _notifyAndBroadcast();
  }

  // ==========================================
  // METODI DI IMPORTAZIONE
  // ==========================================
  void loadFromGraphData(List<GraphNode> newNodes, List<GraphEdge> newEdges) {
    _selectionNodes = [];
    _selectedEdges = [];
    _draftEdgeSourceId = null;
    _draftEdgeTarget = null;
    _replaceGraph(newNodes, newEdges);
    _notifyAndBroadcast();
  }

  // ==========================================
  // NODI
  // ==========================================
  /// Nodi non nascosti da un container collassato, dallo sfondo al primo piano.
  List<GraphNode> get visibleNodes => _cachedVisibleNodes ??= List.unmodifiable(
    _nodes.where((n) => !_isHidden(n.id)),
  );

  bool _isHidden(String nodeId) =>
      _ancestorsOf(nodeId).any((parent) => parent.isCollapsed);

  void setIsTextEdit(bool isTextEdit) {
    if (_isTextEdit == isTextEdit) return;
    _isTextEdit = isTextEdit;
    notifyListeners();
  }

  /// Termina la modifica di un testo e riattiva le scorciatoie del canvas.
  void endTextEdit() {
    setIsTextEdit(false);
    if (canvasFocusNode.context != null) {
      canvasFocusNode.requestFocus();
    } else {
      FocusManager.instance.primaryFocus?.unfocus();
    }
  }

  void addNode(GraphNode node) {
    _nodes.add(node);
    _nodesMap[node.id] = node;
    _invalidateCache();
    _notifyAndBroadcast();
  }

  void updateNameNode(String id, String name) =>
      _updateNode(id, (node) => node.copyWith(name: name));

  void addTableField(String nodeId) {
    final node = _nodesMap[nodeId];
    if (node == null || !node.isTable) return;
    updateTableFields(nodeId, [
      ...node.tableFields,
      const GraphTableField(name: 'New field', type: 'text'),
    ]);
  }

  void updateTableField(String nodeId, int fieldIndex, GraphTableField field) {
    final node = _nodesMap[nodeId];
    if (node == null ||
        !node.isTable ||
        fieldIndex < 0 ||
        fieldIndex >= node.tableFields.length) {
      return;
    }

    final fields = [...node.tableFields];
    fields[fieldIndex] = field;
    updateTableFields(nodeId, fields);
  }

  /// Cambia solo il nome o solo il tipo, partendo dal valore attuale del campo:
  /// i widget possono averne uno superato se non sono ancora stati ridisegnati.
  void editTableField(
    String nodeId,
    int fieldIndex, {
    String? name,
    String? type,
  }) {
    final field = _nodesMap[nodeId]?.tableFields.elementAtOrNull(fieldIndex);
    if (field == null) return;
    updateTableField(
      nodeId,
      fieldIndex,
      GraphTableField(name: name ?? field.name, type: type ?? field.type),
    );
  }

  void removeTableField(String nodeId, int fieldIndex) {
    final node = _nodesMap[nodeId];
    if (node == null ||
        !node.isTable ||
        fieldIndex < 0 ||
        fieldIndex >= node.tableFields.length) {
      return;
    }

    final fields = [...node.tableFields]..removeAt(fieldIndex);
    updateTableFields(nodeId, fields);
  }

  void updateTableFields(String nodeId, List<GraphTableField> fields) {
    if (_nodesMap[nodeId]?.isTable != true) return;
    _updateNode(
      nodeId,
      (node) => node.copyWith(
        tableFields: List.unmodifiable(fields),
        size: node.isTableExpanded
            ? Size(
                node.size.width,
                GraphNode.tableExpandedHeight(fields.length),
              )
            : node.size,
      ),
      affectsPaths: true,
    );
  }

  void toggleTableExpansion(String nodeId) {
    if (_nodesMap[nodeId]?.isTable != true) return;
    _updateNode(nodeId, (node) {
      final isExpanded = !node.isTableExpanded;
      return node.copyWith(
        isTableExpanded: isExpanded,
        size: Size(
          node.size.width,
          isExpanded
              ? GraphNode.tableExpandedHeight(node.tableFields.length)
              : GraphNode.tableCollapsedHeight,
        ),
      );
    }, affectsPaths: true);
  }

  void updateNodeIcon(
    String id, {
    IconData? icon,
    String? iconAssetPath,
    bool clearIcon = false,
    bool clearIconAsset = false,
  }) => _updateNode(
    id,
    (node) => node.copyWith(
      icon: icon,
      iconAssetPath: iconAssetPath,
      clearIcon: clearIcon,
      clearIconAsset: clearIconAsset,
    ),
  );

  void updateNodeColor(String id, Color color) =>
      _updateNode(id, (node) => node.copyWith(color: color));

  void updateNodeBorderStyle(String id, BorderStyleType borderStyle) =>
      _updateNode(id, (node) => node.copyWith(borderStyle: borderStyle));

  /// [id] può essere un arco reale o uno aggregato: nel secondo caso la
  /// modifica vale per tutti gli archi che rappresenta.
  void _updateEdges(String id, GraphEdge Function(GraphEdge edge) change) {
    var changed = false;
    for (int i = 0; i < _edges.length; i++) {
      if (_edges[i].id == id || _visibleEdgeKey(_edges[i]) == id) {
        _edges[i] = change(_edges[i]);
        changed = true;
      }
    }
    if (!changed) return;
    _invalidateCache();
    _notifyAndBroadcast();
  }

  void updateEdgeColor(String id, Color color) =>
      _updateEdges(id, (edge) => edge.copyWith(color: color));

  void updateEdgeBorderStyle(String id, BorderStyleType style) =>
      _updateEdges(id, (edge) => edge.copyWith(borderStyle: style));

  void updateEdgeLabel(String id, String label) =>
      _updateEdges(id, (edge) => edge.copyWith(label: label));

  void updateEdgeArrows(String id, {bool? showSource, bool? showTarget}) =>
      _updateEdges(
        id,
        (edge) => edge.copyWith(
          showSourceArrow: showSource,
          showTargetArrow: showTarget,
        ),
      );

  void resizeNode(String id, Size newSize) => _updateNode(
    id,
    (node) => node.copyWith(
      size: Size(
        max(newSize.width, _minContainerSize.width),
        max(newSize.height, _minContainerSize.height),
      ),
    ),
    affectsPaths: true,
  );

  /// Sposta il nodo, o tutta la selezione se ne fa parte, con i discendenti.
  void moveNode(String id, Offset delta) {
    final movedIds = _withDescendants(
      _selectionNodes.contains(id) ? _selectionNodes : [id],
    );
    for (int i = 0; i < _nodes.length; i++) {
      final node = _nodes[i];
      if (movedIds.contains(node.id)) {
        _replaceNodeAt(i, node.copyWith(position: node.position + delta));
      }
    }

    // In primo piano già durante il drag
    _bringToFront(movedIds);
    _invalidateCache(pathsOnly: true);
    _notifyAndBroadcast();
  }

  Rect _getEffectiveRect(GraphNode node) {
    return Rect.fromLTWH(
      node.position.dx,
      node.position.dy,
      node.size.width,
      node.size.height,
    );
  }

  // ==========================================
  // GESTIONE CONTAINER (DRAG, DROP, COLLAPSE)
  // ==========================================
  void handleNodeDrop(String nodeId) {
    // Un semplice click passa di qui senza cambiare nulla: in quel caso
    // evitiamo di trasmettere e salvare il grafo.
    final before = [..._nodes];
    _bringToFront(_withDescendants([nodeId]));
    _recalculateHierarchyBasedOnGeometry();
    if (!listEquals(before, _nodes)) _notifyAndBroadcast();
  }

  void updateContainerChildren(String containerId) {
    _recalculateHierarchyBasedOnGeometry();
    _notifyAndBroadcast();
  }

  /// Riordina i nodi in modo che ogni padre stia sotto i propri figli.
  void _enforceParentChildZOrder() {
    final sorted = <GraphNode>[];
    final placed = <String>{};
    final waiting = <String, List<GraphNode>>{};

    void place(GraphNode node) {
      sorted.add(node);
      placed.add(node.id);
      waiting.remove(node.id)?.forEach(place);
    }

    for (final node in _nodes) {
      final parentId = node.parentId;
      if (parentId == null ||
          placed.contains(parentId) ||
          !_nodesMap.containsKey(parentId)) {
        place(node);
      } else {
        (waiting[parentId] ??= []).add(node);
      }
    }

    // Con un ciclo qualche nodo resterebbe in attesa: meglio non toccare nulla
    if (sorted.length != _nodes.length) return;
    _nodes
      ..clear()
      ..addAll(sorted);
    _invalidateCache(pathsOnly: true);
  }

  void _bringOverlappingNodesToFront(String containerId) {
    final container = _nodesMap[containerId];
    if (container == null) return;

    final containerRect = _getEffectiveRect(container);
    final ancestorIds = _ancestorsOf(containerId).map((a) => a.id).toSet();
    final overlappingIds = [
      for (final n in _nodes)
        if (n.id != containerId &&
            n.parentId != containerId &&
            !ancestorIds.contains(n.id) &&
            containerRect.overlaps(_getEffectiveRect(n)))
          n.id,
    ];
    if (overlappingIds.isNotEmpty) {
      _bringToFront(_withDescendants(overlappingIds));
    }
  }

  void toggleCollapse(String nodeId) {
    final index = _nodes.indexWhere((n) => n.id == nodeId);
    if (index == -1) return;

    final node = _nodes[index];
    _replaceNodeAt(
      index,
      node.isCollapsed
          ? node.copyWith(
              isCollapsed: false,
              size: node.oldSize ?? GraphNode.defaultContainerSize,
            )
          : node.copyWith(
              isCollapsed: true,
              size: GraphNode.defaultNodeSize,
              oldSize: node.size,
            ),
    );
    _invalidateCache();
    _pruneSelection();
    _notifyAndBroadcast();
  }

  // ==========================================
  // GESTIONE EDGE (ARCHI)
  // ==========================================
  /// Il container collassato più esterno che nasconde il nodo, o il nodo stesso.
  String _getVisibleEndpoint(String nodeId) =>
      _ancestorsOf(nodeId).where((a) => a.isCollapsed).lastOrNull?.id ?? nodeId;

  /// Id dell'arco aggregato (quello disegnato) che rappresenta [edge].
  String _visibleEdgeKey(GraphEdge edge) =>
      '${_getVisibleEndpoint(edge.sourceId)}->'
      '${_getVisibleEndpoint(edge.targetId)}';

  List<AggregatedEdge> getAggregatedEdges() {
    if (_cachedAggregatedEdges != null) return _cachedAggregatedEdges!;

    final groups = <String, List<GraphEdge>>{};
    for (final edge in _edges) {
      (groups[_visibleEdgeKey(edge)] ??= []).add(edge);
    }

    final aggregated = <AggregatedEdge>[];
    _edgeSlots.clear();
    _portCounts.clear();
    for (final MapEntry(key: id, value: group) in groups.entries) {
      final edge = group.first;
      final sourceId = _getVisibleEndpoint(edge.sourceId);
      final targetId = _getVisibleEndpoint(edge.targetId);
      if (sourceId == targetId) continue;

      final sourceSlot = _portCounts[sourceId] ?? 0;
      final targetSlot = _portCounts[targetId] ?? 0;
      _portCounts[sourceId] = sourceSlot + 1;
      _portCounts[targetId] = targetSlot + 1;
      _edgeSlots[id] = (
        source: sourceSlot,
        target: targetSlot,
        lane: aggregated.length % 6,
      );
      aggregated.add(
        AggregatedEdge(
          id: id,
          sourceId: sourceId,
          targetId: targetId,
          count: group.length,
          label: edge.label,
          color: edge.color,
          borderStyle: edge.borderStyle,
          showSourceArrow: edge.showSourceArrow,
          showTargetArrow: edge.showTargetArrow,
        ),
      );
    }
    return _cachedAggregatedEdges = aggregated;
  }

  /// Scostamento della freccia dal centro del nodo, per non sovrapporla alle
  /// altre collegate allo stesso lato.
  static Offset _portOffset(Size size, int slot, int total, bool horizontal) {
    if (total <= 1) return Offset.zero;
    final side = horizontal ? size.height : size.width;
    final step = (side * 0.7 / (total - 1)).clamp(20.0, 25.0);
    final shift = (slot - (total - 1) / 2) * step;
    return horizontal ? Offset(0, shift) : Offset(shift, 0);
  }

  List<Offset> getEdgePath(AggregatedEdge edge) {
    final cached = _edgePathCache[edge.id];
    if (cached != null) return cached;

    getAggregatedEdges(); // Garantisce che gli slot siano aggiornati
    final source = _nodesMap[edge.sourceId];
    final target = _nodesMap[edge.targetId];
    final slot = _edgeSlots[edge.id];
    if (source == null || target == null || slot == null) return const [];

    final sRect = _getEffectiveRect(source);
    final tRect = _getEffectiveRect(target);
    final distance = tRect.center - sRect.center;
    final horizontal = distance.dx.abs() > distance.dy.abs();
    final virtualSRect = sRect.shift(
      _portOffset(
        source.size,
        slot.source,
        _portCounts[source.id]!,
        horizontal,
      ),
    );
    final virtualTRect = tRect.shift(
      _portOffset(
        target.size,
        slot.target,
        _portCounts[target.id]!,
        horizontal,
      ),
    );

    if (_isInteracting || !EdgeRoutingService.heavyCalculationEnabled) {
      final points = EdgeRoutingService.fastPath(virtualSRect, virtualTRect);
      // Durante un'interazione il percorso è provvisorio
      if (!_isInteracting) _edgePathCache[edge.id] = points;
      return points;
    }

    final ancestorIds = {
      for (final a in _ancestorsOf(source.id)) a.id,
      for (final a in _ancestorsOf(target.id)) a.id,
    };
    return _edgePathCache[edge.id] =
        EdgeRoutingService.calculateOrthogonalPoints(
          virtualSRect,
          virtualTRect,
          obstacles: [
            for (final node in visibleNodes)
              if (node.id != source.id &&
                  node.id != target.id &&
                  !ancestorIds.contains(node.id))
                _getEffectiveRect(node),
          ],
          laneOffset: slot.lane * 20.0,
        );
  }

  void startEdge(String sourceNodeId) {
    _draftEdgeSourceId = sourceNodeId;
    _draftEdgeTarget = null;
    notifyListeners();
  }

  void updateDraftEdge(Offset pointerPosition) {
    if (!isCreatingEdge) return;
    _draftEdgeTarget = pointerPosition;
    _updateHoverState(pointerPosition);
    notifyListeners();
  }

  /// Ritorna true se i due nodi erano già collegati.
  bool finishEdge(Offset position) {
    final sourceId = _draftEdgeSourceId;
    if (sourceId == null) return false;

    _draftEdgeSourceId = null;
    _draftEdgeTarget = null;

    final targetId = _hitTestNodes(position)?.id;
    if (targetId == null || targetId == sourceId) {
      notifyListeners();
      return false;
    }

    final alreadyExists = _edges.any(
      (e) =>
          (e.sourceId == sourceId && e.targetId == targetId) ||
          (e.sourceId == targetId && e.targetId == sourceId),
    );
    if (alreadyExists) {
      notifyListeners();
      return true;
    }

    final newEdge = GraphEdge(
      id: 'edge_${_uuid.v4()}',
      sourceId: sourceId,
      targetId: targetId,
    );
    _edges.add(newEdge);
    _invalidateCache();
    _selectionNodes = [];
    _selectedEdges = [_visibleEdgeKey(newEdge)];
    _notifyAndBroadcast();
    return false;
  }

  bool isAncestor(String ancestorId, String childId) =>
      _ancestorsOf(childId).any((a) => a.id == ancestorId);

  GraphNode? _hitTestNodes(Offset position) {
    for (var node in visibleNodes.reversed) {
      if (_getEffectiveRect(node).contains(position)) return node;
    }
    return null;
  }

  /// Ritorna solo il nodo non-container più in alto colpito dalla posizione.
  GraphNode? _hitTestNonContainerNodes(Offset position) {
    for (var node in visibleNodes.reversed) {
      if (!node.isContainer && _getEffectiveRect(node).contains(position)) {
        return node;
      }
    }
    return null;
  }

  /// Ritorna solo il container più in alto colpito dalla posizione.
  GraphNode? _hitTestContainerNodes(Offset position) {
    for (var node in visibleNodes.reversed) {
      if (node.isContainer && _getEffectiveRect(node).contains(position)) {
        return node;
      }
    }
    return null;
  }

  Alignment? _hitTestResizeHandles(Offset position) {
    if (_selectionNodes.isEmpty) return null;
    final node = _nodesMap[_selectionNodes.first];
    if (node == null || !node.isContainer || node.isCollapsed) return null;

    // Stessa fascia sensibile disegnata da NodeWidget attorno al bordo
    const tolerance = 10.0;
    final rect = _getEffectiveRect(node);
    if (!rect.inflate(tolerance).contains(position)) return null;

    double side(double value, double start, double end) {
      if (value < start + tolerance) return -1;
      if (value >= end - tolerance) return 1;
      return 0;
    }

    final handle = Alignment(
      side(position.dx, rect.left, rect.right),
      side(position.dy, rect.top, rect.bottom),
    );
    return handle == Alignment.center ? null : handle;
  }

  // ==========================================
  // GESTIONE LAYER (Z-INDEX)
  // ==========================================
  void reorderNodes(int oldVisualIndex, int newVisualIndex) {
    // 1. Compensazione standard di Flutter per la UI quando si trascina verso il basso
    if (oldVisualIndex < newVisualIndex) {
      newVisualIndex -= 1;
    }

    final int N = _nodes.length;

    // 2. Traduciamo gli indici visuali (dove 0 è il primo piano)
    // negli indici reali (dove N-1 è il primo piano)
    int actualOldIndex = N - 1 - oldVisualIndex;
    int actualNewIndex = N - 1 - newVisualIndex;

    // 3. Eseguiamo lo spostamento nella lista reale
    final GraphNode node = _nodes.removeAt(actualOldIndex);
    _nodes.insert(actualNewIndex, node);

    // Un container davanti ai propri figli li coprirebbe
    _enforceParentChildZOrder();
    _invalidateCache(pathsOnly: true);
    _notifyAndBroadcast();
  }

  void handlePointerDown(Offset position) {
    if (_activeTool == ToolType.pan) {
      _interactionMode = InteractionMode.panning;
      _isTextEdit = false;
      notifyListeners();
      return;
    }

    _interactionMode = InteractionMode.clicking;

    if (_activeTool == ToolType.node ||
        _activeTool == ToolType.container ||
        _activeTool == ToolType.table) {
      _isTextEdit = false;
      _createNewNodeAt(position);
      return;
    }

    if (_activeTool == ToolType.edge) {
      _isTextEdit = false;
      final node = _hitTestNodes(position);
      if (node != null) {
        startEdge(node.id);
        updateDraftEdge(position);
        _interactionMode = InteractionMode.creatingEdge;
      }
      return;
    }

    if (_activeTool == ToolType.pointer) {
      final handle = _hitTestResizeHandles(position);
      if (handle != null) {
        _isTextEdit = false;
        _interactionMode = InteractionMode.resizingNode;
        _activeResizeHandle = handle;
        _interactingNodeId = _selectionNodes.first;
        _resizeStartRect = _getEffectiveRect(_nodesMap[_interactingNodeId]!);
        _resizeDelta = Offset.zero;
        return;
      }

      // PRIORITÀ 1: nodi non-container (icone/nodi foglia)
      final nonContainerNode = _hitTestNonContainerNodes(position);
      if (nonContainerNode != null) {
        _interactionMode = InteractionMode.draggingNode;
        _interactingNodeId = nonContainerNode.id;
        if (!selection.contains(nonContainerNode.id)) {
          setSelection(nonContainerNode.id);
          _isTextEdit = false;
        }
        return;
      }

      // PRIORITÀ 2: frecce (anche quelle dentro container)
      if (trySelectEdgeAt(position)) {
        _isTextEdit = false;
        return;
      }

      // PRIORITÀ 3: container
      final containerNode = _hitTestContainerNodes(position);
      if (containerNode != null) {
        _interactionMode = InteractionMode.draggingNode;
        _interactingNodeId = containerNode.id;
        if (!selection.contains(containerNode.id)) {
          setSelection(containerNode.id);
          _isTextEdit = false;
        }
        return;
      }

      _isTextEdit = false;
      clearSelection();
      _interactionMode = InteractionMode.rectSelecting;
      _startPosition = position;
      _currentPosition = null;
    }
  }

  void handlePointerMove(Offset position, Offset delta) {
    switch (_interactionMode) {
      case InteractionMode.draggingNode:
        if (delta != Offset.zero) moveNode(_interactingNodeId!, delta);
      case InteractionMode.resizingNode:
        _applyResize(delta);
      case InteractionMode.creatingEdge:
        updateDraftEdge(position);
      case InteractionMode.rectSelecting:
        final start = _startPosition;
        if (start == null) return;
        _currentPosition = position;
        _selectInRect(Rect.fromPoints(start, position));
        notifyListeners();
      case InteractionMode.idle:
      case InteractionMode.tool:
      case InteractionMode.panning:
      case InteractionMode.clicking:
        break;
    }
  }

  bool handlePointerUp(Offset position) {
    bool message = false;
    if (_interactionMode == InteractionMode.creatingEdge) {
      message = finishEdge(position);
    } else if (_interactionMode == InteractionMode.draggingNode &&
        _interactingNodeId != null) {
      handleNodeDrop(_interactingNodeId!);
    } else if (_interactionMode == InteractionMode.resizingNode &&
        _interactingNodeId != null) {
      updateContainerChildren(_interactingNodeId!);
    }
    _endInteraction();
    return message;
  }

  /// Il sistema ha interrotto il gesto (es. passaggio a un'altra app).
  void handlePointerCancel() {
    _draftEdgeSourceId = null;
    _draftEdgeTarget = null;
    _endInteraction();
  }

  void _endInteraction() {
    _interactionMode = InteractionMode.idle;
    _activeResizeHandle = null;
    _interactingNodeId = null;
    _startPosition = null;
    notifyListeners();
  }

  static const _minContainerSize = Size(150, 100);

  /// [delta] è già in coordinate del canvas, quindi non va diviso per lo zoom.
  void _applyResize(Offset delta) {
    final handle = _activeResizeHandle;
    final index = _nodes.indexWhere((n) => n.id == _interactingNodeId);
    if (handle == null || index == -1) return;

    // Partiamo sempre dal rettangolo iniziale: accumulando sulle dimensioni
    // già limitate al minimo, il bordo si staccherebbe dal puntatore.
    _resizeDelta += delta;
    final start = _resizeStartRect;
    final width = max(
      start.width + handle.x * _resizeDelta.dx,
      _minContainerSize.width,
    );
    final height = max(
      start.height + handle.y * _resizeDelta.dy,
      _minContainerSize.height,
    );

    _replaceNodeAt(
      index,
      _nodes[index].copyWith(
        size: Size(width, height),
        position: Offset(
          handle.x < 0 ? start.right - width : start.left,
          handle.y < 0 ? start.bottom - height : start.top,
        ),
      ),
    );
    _bringOverlappingNodesToFront(_interactingNodeId!);
    _invalidateCache(pathsOnly: true);
    _notifyAndBroadcast();
  }

  void _createNewNodeAt(Offset position) {
    final isContainer = _activeTool == ToolType.container;
    final isTable = _activeTool == ToolType.table;
    final nodeSize = isContainer
        ? GraphNode.defaultContainerSize
        : isTable
        ? GraphNode.defaultTableSize
        : GraphNode.defaultNodeSize;
    final centeredPosition = Offset(
      position.dx - nodeSize.width / 2,
      position.dy - nodeSize.height / 2,
    );
    final nodeToAdd = GraphNode(
      id: 'node_${_uuid.v4()}',
      name: isContainer
          ? 'New Container'
          : isTable
          ? 'New Table'
          : 'New Node',
      position: centeredPosition,
      size: isTable
          ? Size(nodeSize.width, GraphNode.tableExpandedHeight(0))
          : nodeSize,
      oldSize: isContainer ? nodeSize : null,
      isContainer: isContainer,
      isTable: isTable,
    );
    addNode(nodeToAdd);
    // Un container adotta i nodi che copre, un nodo entra nel container sotto
    _recalculateHierarchyBasedOnGeometry();
    setTool(ToolType.pointer);
    setSelection(nodeToAdd.id);
  }

  void handleToolChange(ToolType tool) {
    _startPosition = null;
    _currentPosition = null;
    setTool(tool);
  }

  void _recalculateHierarchyBasedOnGeometry() {
    // I nodi nascosti mantengono il padre e non possono adottare: un container
    // collassato finirebbe altrimenti dentro uno dei suoi figli.
    final visibleIds = visibleNodes.map((n) => n.id).toSet();
    final containers = [
      for (int i = 0; i < _nodes.length; i++)
        if (_nodes[i].isContainer &&
            !_nodes[i].isCollapsed &&
            visibleIds.contains(_nodes[i].id))
          (index: i, id: _nodes[i].id, rect: _getEffectiveRect(_nodes[i])),
    ];
    double areaOf(Rect rect) => rect.width * rect.height;

    for (int i = 0; i < _nodes.length; i++) {
      final node = _nodes[i];
      if (!visibleIds.contains(node.id)) continue;

      final rect = _getEffectiveRect(node);
      final area = areaOf(rect);
      String? newParentId;
      double minArea = double.infinity;

      for (final container in containers) {
        final containerArea = areaOf(container.rect);
        // Il padre deve essere più grande o, a parità, più in basso: così due
        // container identici non si adottano a vicenda.
        final canContain =
            containerArea > area ||
            (containerArea == area && container.index < i);
        if (!canContain || containerArea >= minArea) continue;

        final bounds = container.rect.inflate(0.5);
        if (bounds.contains(rect.topLeft) &&
            bounds.contains(rect.bottomRight)) {
          minArea = containerArea;
          newParentId = container.id;
        }
      }

      if (newParentId != node.parentId) {
        _replaceNodeAt(
          i,
          node.copyWith(
            parentId: newParentId,
            clearParent: newParentId == null,
          ),
        );
      }
    }
    _enforceParentChildZOrder();
    _invalidateCache();
  }

  // ==========================================
  // EXPLORER
  // ==========================================
  Set<String> get explorerActiveNodes => _explorer.nodes;

  Set<String> get explorerActiveEdges => _explorer.edges;

  /// Nodo sotto il puntatore (con i discendenti), vicini e archi che li uniscono.
  ({Set<String> nodes, Set<String> edges}) get _explorer {
    final hoveredId = _hoveredNodeId;
    if (_activeTool != ToolType.explorer || hoveredId == null) {
      return (nodes: const {}, edges: const {});
    }
    return _cachedExplorer ??= _computeExplorer(hoveredId);
  }

  ({Set<String> nodes, Set<String> edges}) _computeExplorer(String hoveredId) {
    final group = _withDescendants([hoveredId]);
    final nodes = {...group};
    final edges = <String>{};
    for (final edge in _edges.followedBy(getAggregatedEdges())) {
      final fromGroup = group.contains(edge.sourceId);
      final toGroup = group.contains(edge.targetId);
      if (fromGroup) nodes.add(edge.targetId);
      if (toGroup) nodes.add(edge.sourceId);
      if (fromGroup || toGroup) edges.add(edge.id);
    }
    return (nodes: nodes, edges: edges);
  }
}
