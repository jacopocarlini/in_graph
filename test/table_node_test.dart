import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_graph/model/graph_models.dart';
import 'package:in_graph/provider/graph_provider.dart';
import 'package:in_graph/util/svg_export_service.dart';
import 'package:in_graph/widget/NodeWidget.dart';
import 'package:provider/provider.dart';

GraphNode _tableNode() => GraphNode(
  id: 'table-1',
  name: 'customers',
  position: const Offset(20, 20),
  size: Size(
    GraphNode.defaultTableSize.width,
    GraphNode.tableExpandedHeight(1),
  ),
  isTable: true,
  tableFields: const [GraphTableField(name: 'email', type: 'varchar')],
);

void main() {
  test('table nodes and fields survive serialization', () {
    final restored = GraphNode.fromMap(_tableNode().toMap());

    expect(restored.isTable, isTrue);
    expect(restored.isTableExpanded, isTrue);
    expect(restored.tableFields, hasLength(1));
    expect(restored.tableFields.single.name, 'email');
    expect(restored.tableFields.single.type, 'varchar');
  });

  test('table tool creates an expanded table node', () {
    final provider = GraphProvider()
      ..handleToolChange(ToolType.table)
      ..handlePointerDown(const Offset(200, 150));

    expect(provider.nodes, hasLength(1));
    expect(provider.nodes.single.isTable, isTrue);
    expect(provider.nodes.single.isTableExpanded, isTrue);
    expect(provider.nodes.single.name, 'New Table');
    expect(provider.nodes.single.size.height, GraphNode.tableExpandedHeight(0));
    provider.dispose();
  });

  test('provider manages table fields and expanded dimensions', () {
    final provider = GraphProvider()..addNode(_tableNode());

    provider.addTableField('table-1');
    expect(provider.nodes.single.tableFields, hasLength(2));
    expect(provider.nodes.single.size.height, GraphNode.tableExpandedHeight(2));

    provider.updateTableField(
      'table-1',
      1,
      const GraphTableField(name: 'active', type: 'boolean'),
    );
    expect(provider.nodes.single.tableFields.last.name, 'active');

    provider.toggleTableExpansion('table-1');
    expect(provider.nodes.single.isTableExpanded, isFalse);
    expect(provider.nodes.single.size.height, GraphNode.tableCollapsedHeight);

    provider.removeTableField('table-1', 0);
    expect(provider.nodes.single.tableFields, hasLength(1));
    expect(provider.nodes.single.size.height, GraphNode.tableCollapsedHeight);

    provider.toggleTableExpansion('table-1');
    expect(provider.nodes.single.size.height, GraphNode.tableExpandedHeight(1));
    provider.dispose();
  });

  test('SVG export includes table field names and types', () {
    final provider = GraphProvider()..addNode(_tableNode());

    final svg = SvgExportService.exportAsSvg(provider);

    expect(svg, contains('customers'));
    expect(svg, contains('email'));
    expect(svg, contains('varchar'));
    provider.dispose();
  });

  testWidgets('table name and fields can be edited directly on the canvas', (
    tester,
  ) async {
    final provider = GraphProvider()..addNode(_tableNode());

    await tester.pumpWidget(
      ChangeNotifierProvider<GraphProvider>.value(
        value: provider,
        child: MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                ListenableBuilder(
                  listenable: provider,
                  builder: (context, _) =>
                      NodeWidget(node: provider.nodes.single, onTapOut: () {}),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.enterText(
      find.byKey(const ValueKey('table-1-table-name')),
      'accounts',
    );
    expect(provider.nodes.single.name, 'accounts');

    await tester.enterText(
      find.byKey(const ValueKey('table-1-field-0-name')),
      'account_id',
    );
    expect(provider.nodes.single.tableFields.single.name, 'account_id');

    await tester.enterText(
      find.byKey(const ValueKey('table-1-field-0-type')),
      'uuid',
    );
    expect(provider.nodes.single.tableFields.single.type, 'uuid');

    await tester.tap(find.byKey(const ValueKey('table-1-add-field')));
    await tester.pump();
    expect(provider.nodes.single.tableFields, hasLength(2));
    provider.dispose();
  });

  testWidgets('table fields can be collapsed from the canvas', (tester) async {
    final provider = GraphProvider()..addNode(_tableNode());

    await tester.pumpWidget(
      ChangeNotifierProvider<GraphProvider>.value(
        value: provider,
        child: MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                ListenableBuilder(
                  listenable: provider,
                  builder: (context, _) =>
                      NodeWidget(node: provider.nodes.single, onTapOut: () {}),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.text('email'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('table-1-table-toggle')));
    await tester.pump();
    expect(provider.nodes.single.isTableExpanded, isFalse);
    expect(find.text('email'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('table-1-table-toggle')));
    await tester.pump();
    expect(provider.nodes.single.isTableExpanded, isTrue);
    expect(find.text('email'), findsOneWidget);
    provider.dispose();
  });
}
