import 'package:flutter_test/flutter_test.dart';
import 'package:in_graph/provider/graph_provider.dart';

import 'support/graph_fixtures.dart';

// Prima dei fix questi scenari bloccavano l'app in un ciclo infinito.
void main() {
  test('two containers with the same bounds do not adopt each other', () {
    final provider = GraphProvider();
    for (var i = 0; i < 2; i++) {
      provider.addNode(box('c$i', 0, 0, w: 300, h: 200, container: true));
    }

    provider.updateContainerChildren('c0');

    expect(provider.nodesMap['c0']!.parentId, isNull);
    expect(provider.nodesMap['c1']!.parentId, 'c0');
  });

  test('a collapsed container is not adopted by its own hidden child', () {
    final provider = GraphProvider()
      ..loadFromGraphData([
        box('outer', 100, 100, container: true, collapsed: true),
        box('inner', 50, 50, w: 400, h: 400, container: true, parent: 'outer'),
      ], []);

    provider.updateContainerChildren('outer');

    expect(provider.nodesMap['outer']!.parentId, isNull);
    expect(provider.nodesMap['inner']!.parentId, 'outer');
  });

  test('imported parent cycles do not hang the editor', () {
    final provider = GraphProvider()
      ..loadFromGraphData([
        box('a', 0, 0, container: true, parent: 'b'),
        box('b', 500, 0, container: true, parent: 'a'),
      ], []);

    provider.updateContainerChildren('a');

    expect(provider.nodes, hasLength(2));
    expect(provider.visibleNodes, hasLength(2));
    expect(provider.nodesMap['a']!.parentId, isNull);
  });

  test('parents stay below their children', () {
    final provider = GraphProvider()
      ..loadFromGraphData([
        box('child', 20, 20),
        box('other', 600, 600),
        box('parent', 0, 0, w: 300, h: 200, container: true),
      ], []);

    provider.updateContainerChildren('parent');

    final ids = provider.nodes.map((n) => n.id).toList();
    expect(ids.indexOf('parent'), lessThan(ids.indexOf('child')));
    expect(provider.nodesMap['child']!.parentId, 'parent');
  });
}
