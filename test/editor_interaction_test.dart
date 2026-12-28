import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_graph/model/graph_models.dart';
import 'package:in_graph/provider/graph_provider.dart';
import 'package:in_graph/util/svg_export_service.dart';

import 'support/graph_fixtures.dart';
import 'support/test_app.dart';

void main() {
  late GraphProvider provider;

  setUp(() => provider = GraphProvider());

  Future<void> pumpEditor(WidgetTester tester) async {
    useScreen(tester, const Size(1920, 1080));
    await tester.pumpWidget(testApp(provider));
    await tester.pumpAndSettle();
  }

  GraphNode table() => GraphNode(
    id: 't',
    name: 'users',
    position: const Offset(4900, 4900),
    size: Size(260, GraphNode.tableExpandedHeight(1)),
    isTable: true,
    tableFields: const [GraphTableField(name: 'email', type: 'text')],
  );

  testWidgets('typing in a field reached with Tab never triggers shortcuts', (
    tester,
  ) async {
    provider.addNode(table());
    await pumpEditor(tester);
    provider.setSelection('t');
    await tester.pump();

    // Il focus arriva senza un tap, come succede con Tab.
    await tester.showKeyboard(find.byKey(const ValueKey('t-field-0-name')));
    await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pump();

    expect(provider.nodes, hasLength(1));
    expect(provider.activeTool, ToolType.pointer);
  });

  testWidgets('editing name and type in the same frame keeps both', (
    tester,
  ) async {
    provider.addNode(table());
    await pumpEditor(tester);

    TextField field(String key) => tester.widget<TextField>(
      find.descendant(
        of: find.byKey(ValueKey(key)),
        matching: find.byType(TextField),
      ),
    );
    final name = field('t-field-0-name');
    final type = field('t-field-0-type');
    name.onChanged!('id');
    type.onChanged!('uuid');

    final saved = provider.nodes.single.tableFields.single;
    expect((saved.name, saved.type), ('id', 'uuid'));
  });

  testWidgets('shortcuts work again after confirming a field with Enter', (
    tester,
  ) async {
    provider.addNode(table());
    await pumpEditor(tester);

    await tester.tap(find.byKey(const ValueKey('t-field-0-name')));
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
    await tester.pump();

    expect(provider.activeTool, ToolType.node);
  });

  testWidgets('shortcuts work after clicking away from a field', (
    tester,
  ) async {
    provider.addNode(table());
    await pumpEditor(tester);

    await tester.tap(find.byKey(const ValueKey('t-field-0-name')));
    await tester.pump();
    await tester.tapAt(const Offset(500, 900));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
    await tester.pump();

    expect(provider.activeTool, ToolType.node);
  });

  testWidgets('replacing the graph while a node is selected does not crash', (
    tester,
  ) async {
    provider.addNode(table());
    await pumpEditor(tester);
    provider.setSelection('t');
    await tester.pump();

    provider.applyRemoteGraph({'nodes': [], 'edges': []});
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(provider.selection, isEmpty);
  });

  testWidgets('a layer can be dragged one position down', (tester) async {
    provider.loadFromGraphData([
      box('c', 4900, 4900, w: 400, h: 300, container: true),
      box('a', 4920, 4960, parent: 'c'),
      box('b', 5100, 4960, parent: 'c'),
    ], []);
    await pumpEditor(tester);
    provider.setSelection('b');
    await tester.pumpAndSettle();

    final list = tester.widget<ReorderableListView>(
      find.byType(ReorderableListView),
    );
    // L'ordine visivo è b, a, c: portiamo b sotto a.
    list.onReorder!(0, 2);
    await tester.pump();

    expect(provider.nodes.map((n) => n.id), ['c', 'b', 'a']);
  });

  test('SVG arrowheads end on the border of the target node', () {
    provider.loadFromGraphData(
      [box('a', 0, 0), box('b', 300, 0)],
      [link('a', 'b')],
    );

    final svg = SvgExportService.exportAsSvg(provider);
    final tip = RegExp(r'<polygon points="([\d.]+),').firstMatch(svg)!;

    expect(double.parse(tip.group(1)!), closeTo(300, 0.5));
    provider.dispose();
  });
}
