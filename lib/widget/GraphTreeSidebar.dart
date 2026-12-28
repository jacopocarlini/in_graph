import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../model/graph_models.dart';
import '../provider/graph_provider.dart';
import 'node_icon.dart';

class GraphTreeSidebar extends StatefulWidget {
  const GraphTreeSidebar({Key? key}) : super(key: key);

  @override
  State<GraphTreeSidebar> createState() => _GraphTreeSidebarState();
}

class _GraphTreeSidebarState extends State<GraphTreeSidebar> {
  bool _isCollapsed = false;

  @override
  Widget build(BuildContext context) {
    if (_isCollapsed) {
      return Container(
        width: 48,
        decoration: BoxDecoration(
          color: Colors.grey.shade50,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.1),
              blurRadius: 8,
              offset: const Offset(2, 0),
            ),
          ],
          border: Border(
            right: BorderSide(color: Colors.grey.shade200, width: 1),
          ),
        ),
        child: Column(
          children: [
            const SizedBox(height: 8),
            IconButton(
              icon: const Icon(Icons.keyboard_double_arrow_right),
              onPressed: () => setState(() => _isCollapsed = false),
              tooltip: 'Expand structure',
            ),
          ],
        ),
      );
    }

    // Ricostruiamo solo se cambia ciò che l'albero mostra: spostare un nodo
    // notifica a ogni movimento del mouse ma qui non ha effetti.
    final provider = context.read<GraphProvider>();
    context.select<GraphProvider, Object>(
      (p) => [
        for (final n in p.nodes)
          (
            n.id,
            n.name,
            n.parentId,
            n.isCollapsed,
            n.icon,
            n.iconAssetPath,
            n.color,
          ),
      ],
    );
    final selection = context.select<GraphProvider, Set<String>>(
      (p) => p.selection.toSet(),
    );

    // Figli raggruppati per padre; i nodi radice hanno chiave null
    final childrenOf = <String?, List<GraphNode>>{};
    for (final node in provider.nodes) {
      (childrenOf[node.parentId] ??= []).add(node);
    }
    final rootNodes = childrenOf[null] ?? const <GraphNode>[];

    return Container(
      width: 260, // Larghezza della sidebar laterale
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.1),
            blurRadius: 8,
            offset: const Offset(2, 0),
          ),
        ],
        border: Border(
          right: BorderSide(color: Colors.grey.shade200, width: 1),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Intestazione della Sidebar
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Row(
              children: [
                Icon(
                  Icons.account_tree_outlined,
                  color: Colors.blue.shade700,
                  size: 20,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Structure',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                      color: Colors.black87,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.keyboard_double_arrow_left, size: 20),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  onPressed: () => setState(() => _isCollapsed = true),
                  tooltip: 'Collapse',
                ),
              ],
            ),
          ),
          const Divider(height: 1),

          // Lista ad albero dei nodi radice
          Expanded(
            child: rootNodes.isEmpty
                ? const Center(
                    child: Text(
                      'No items in the graph',
                      style: TextStyle(color: Colors.grey, fontSize: 13),
                    ),
                  )
                : ListView.builder(
                    itemCount: rootNodes.length,
                    itemBuilder: (context, index) {
                      // Avviamo la renderizzazione ricorsiva partendo dal livello 0 (Root)
                      return _buildTreeItem(
                        rootNodes[index],
                        0,
                        provider,
                        childrenOf,
                        selection,
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  // METODO RICORSIVO: Disegna il nodo corrente e richiama se stesso per i suoi figli
  Widget _buildTreeItem(
    GraphNode node,
    int depth,
    GraphProvider provider,
    Map<String?, List<GraphNode>> childrenOf,
    Set<String> selection,
  ) {
    final isSelected = selection.contains(node.id);
    final children = childrenOf[node.id] ?? const <GraphNode>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // La riga del singolo elemento
        InkWell(
          onTap: () {
            // Cliccando sull'elemento nell'albero, lo selezioniamo nel Canvas
            provider.setSelection(node.id);
          },
          child: Container(
            // Colore di sfondo se selezionato
            color: isSelected
                ? Colors.blue.withValues(alpha: 0.08)
                : Colors.transparent,
            padding: EdgeInsets.only(
              // INDENTAZIONE DINAMICA: Più è profondo il nodo, più spazio lasciamo a sinistra
              left: 12.0 + (depth * 18.0),
              top: 6.0,
              bottom: 6.0,
              right: 8.0,
            ),
            child: Row(
              children: [
                // Icona di espansione/collasso SOLO per i container che hanno figli
                if (node.isContainer)
                  GestureDetector(
                    onTap: () => provider.toggleCollapse(node.id),
                    child: Padding(
                      padding: const EdgeInsets.only(right: 4.0),
                      child: Icon(
                        node.isCollapsed
                            ? Icons.keyboard_arrow_right_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        size: 18,
                        color: Colors.grey.shade500,
                      ),
                    ),
                  )
                else
                  const SizedBox(
                    width: 22,
                  ), // Spazio vuoto compensativo per i nodi normali senza freccia
                // Icona del tipo di nodo (Cartella/Widget)
                NodeIcon(
                  materialIcon:
                      node.icon ??
                      (node.isTable
                          ? Icons.table_chart_outlined
                          : node.isContainer
                          ? (node.isCollapsed
                                ? Icons.folder_rounded
                                : Icons.folder_open_rounded)
                          : Icons.widgets_outlined),
                  iconAssetPath: node.iconAssetPath,
                  size: 18,
                  color: isSelected ? Colors.blue : node.color,
                ),
                const SizedBox(width: 8),

                // Nome del nodo
                Expanded(
                  child: Text(
                    node.name.trim().isEmpty
                        ? (node.isTable
                              ? 'Table'
                              : node.isContainer
                              ? 'Container'
                              : 'Node')
                        : node.name,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: isSelected
                          ? FontWeight.bold
                          : FontWeight.normal,
                      color: isSelected ? Colors.blue.shade800 : Colors.black87,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),

        // SEZIONE RICORSIVA: Se l'elemento è un container, NON è collassato e ha dei figli,
        // mappiamo i suoi figli eseguendo nuovamente questa funzione con depth + 1
        if (node.isContainer && !node.isCollapsed && children.isNotEmpty)
          for (final child in children)
            _buildTreeItem(child, depth + 1, provider, childrenOf, selection),
      ],
    );
  }
}
