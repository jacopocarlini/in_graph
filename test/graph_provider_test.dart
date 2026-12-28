import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_graph/model/graph_models.dart';
import 'package:in_graph/provider/graph_provider.dart';
import 'package:in_graph/util/yaml_service.dart';

import 'support/graph_fixtures.dart';

void main() {
  late GraphProvider provider;

  setUp(() => provider = GraphProvider());
  tearDown(() => provider.dispose());

  void drawEdge(Offset from, Offset to) {
    provider
      ..setTool(ToolType.edge)
      ..handlePointerDown(from)
      ..handlePointerMove(to, to - from)
      ..handlePointerUp(to);
  }

  group('edges', () {
    test('a new edge is selected with the id the canvas draws', () {
      provider.loadFromGraphData([box('a', 0, 0), box('b', 300, 0)], []);

      drawEdge(const Offset(40, 40), const Offset(340, 40));

      expect(provider.edges, hasLength(1));
      expect(provider.selectedEdgeIds, [
        provider.getAggregatedEdges().single.id,
      ]);
    });

    test('clicking a node inside a container does not connect them', () {
      provider.loadFromGraphData([
        box('c', 0, 0, w: 300, h: 200, container: true),
        box('n', 50, 50, parent: 'c'),
      ], []);

      drawEdge(const Offset(80, 80), const Offset(80, 80));

      expect(provider.edges, isEmpty);
    });

    test('nodes hidden in a collapsed container are not edge targets', () {
      provider.loadFromGraphData([
        box('a', 0, 0),
        box('c', 300, 0, container: true, collapsed: true),
        box('hidden', 300, 0, parent: 'c'),
      ], []);

      drawEdge(const Offset(40, 40), const Offset(340, 40));

      expect(provider.edges.single.targetId, 'c');
    });
  });

  group('selection', () {
    test('the selection rectangle ignores hidden nodes', () {
      provider.loadFromGraphData([
        box('c', 500, 500, container: true, collapsed: true),
        box('hidden', 0, 0, parent: 'c'),
      ], []);

      provider.updateSelectionFromRect(const Rect.fromLTWH(-10, -10, 200, 200));

      expect(provider.selection, isEmpty);
    });

    test('moving several containers moves all their children', () {
      provider.loadFromGraphData([
        box('c1', 0, 0, container: true, collapsed: true),
        box('n1', 20, 20, parent: 'c1'),
        box('c2', 200, 0, container: true, collapsed: true),
        box('n2', 220, 20, parent: 'c2'),
      ], []);
      provider.updateSelectionFromRect(const Rect.fromLTWH(-10, -10, 400, 200));

      provider.moveNode('c1', const Offset(10, 0));

      expect(provider.nodesMap['n1']!.position, const Offset(30, 20));
      expect(provider.nodesMap['n2']!.position, const Offset(230, 20));
    });

    test('deleting a container keeps its children in the tree', () {
      provider.loadFromGraphData([
        box('c', 0, 0, w: 300, h: 200, container: true),
        box('n', 50, 50, parent: 'c'),
      ], []);

      provider
        ..setSelection('c')
        ..deleteSelected();

      expect(provider.nodes.single.id, 'n');
      expect(provider.nodes.single.parentId, isNull);
    });
  });

  group('copy and paste', () {
    test('copying a container also copies its content and edges', () {
      provider.loadFromGraphData(
        [
          box('c', 0, 0, w: 400, h: 200, container: true),
          box('a', 20, 50, parent: 'c'),
          box('b', 200, 50, parent: 'c'),
        ],
        [link('a', 'b')],
      );

      provider
        ..setSelection('c')
        ..copySelected()
        ..paste();

      expect(provider.nodes, hasLength(6));
      expect(provider.edges, hasLength(2));
    });

    test('pasting twice does not stack the copies', () {
      provider.loadFromGraphData([box('a', 0, 0)], []);

      provider
        ..setSelection('a')
        ..copySelected()
        ..paste()
        ..paste();

      expect(provider.nodes.map((n) => n.position).toSet(), hasLength(3));
      expect(provider.nodes.map((n) => n.id).toSet(), hasLength(3));
    });

    test('pasted edges are selected with the id the canvas draws', () {
      provider.loadFromGraphData(
        [box('a', 0, 0), box('b', 300, 0)],
        [link('a', 'b')],
      );

      provider
        ..updateSelectionFromRect(const Rect.fromLTWH(-50, -50, 600, 300))
        ..copySelected()
        ..paste();

      final drawn = provider.getAggregatedEdges().map((e) => e.id);
      expect(provider.selectedEdgeIds, hasLength(1));
      expect(drawn, contains(provider.selectedEdgeIds.single));
    });
  });

  group('resize', () {
    test('follows the pointer regardless of the zoom', () {
      provider
        ..loadFromGraphData([
          box('c', 0, 0, w: 300, h: 200, container: true),
        ], [])
        ..setZoomScale(2)
        ..setSelection('c')
        ..handlePointerDown(const Offset(300, 100))
        ..handlePointerMove(const Offset(350, 100), const Offset(50, 0));

      expect(provider.nodes.single.size, const Size(350, 200));
    });

    test('does not drift after hitting the minimum size', () {
      provider
        ..loadFromGraphData([
          box('c', 0, 0, w: 300, h: 200, container: true),
        ], [])
        ..setSelection('c')
        ..handlePointerDown(const Offset(300, 100))
        ..handlePointerMove(const Offset(50, 100), const Offset(-250, 0))
        ..handlePointerMove(const Offset(300, 100), const Offset(250, 0));

      expect(provider.nodes.single.size, const Size(300, 200));
    });
  });

  test('expanding a container imported without oldSize restores a size', () {
    provider.loadFromGraphData([
      box('c', 0, 0, container: true, collapsed: true),
    ], []);

    provider.toggleCollapse('c');

    expect(provider.nodes.single.size, GraphNode.defaultContainerSize);
  });

  test('nodes created in the same instant get different ids', () {
    for (var i = 0; i < 20; i++) {
      provider
        ..setTool(ToolType.node)
        ..handlePointerDown(Offset(i * 200, 0))
        ..handlePointerUp(Offset(i * 200, 0));
    }

    expect(provider.nodes.map((n) => n.id).toSet(), hasLength(20));
  });

  test('hand-written YAML with numeric ids and names can be imported', () {
    final graph = YamlService.decodeGraph('''
nodes:
  - {id: 1, name: 2024, position: {dx: 0, dy: 0}, size: {width: 80, height: 80}}
  - {id: 2, position: {dx: 200, dy: 0}, size: {width: 80, height: 80}}
edges:
  - {id: 9, sourceId: 1, targetId: 2, label: 3}
''');

    expect((graph['nodes']!.first as GraphNode).name, '2024');
    expect((graph['edges']!.single as GraphEdge).sourceId, '1');
    expect((graph['edges']!.single as GraphEdge).label, '3');
  });
}
