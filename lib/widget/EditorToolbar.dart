import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';
import '../model/graph_models.dart';
import '../provider/graph_provider.dart';
import '../service/supabase_service.dart';

import '../util/file_export_service.dart';
import '../util/yaml_service.dart';
import '../util/png_export_service.dart';
import '../util/svg_export_service.dart';

class EditorToolbar extends StatelessWidget {
  const EditorToolbar({super.key});

  @override
  Widget build(BuildContext context) {
    // select e non watch: il provider notifica a ogni movimento del mouse
    final provider = context.read<GraphProvider>();
    final activeTool = context.select<GraphProvider, ToolType>(
      (p) => p.activeTool,
    );

    return Container(
      color: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Stack(
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: const _CollaboratorsList(),
          ),
          Align(
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _ToolButton(
                  icon: Icons.near_me_outlined,
                  label: 'Pointer',
                  shortcut: '1',
                  isActive: activeTool == ToolType.pointer,
                  onTap: () => provider.handleToolChange(ToolType.pointer),
                ),
                _ToolButton(
                  icon: Icons.pan_tool_outlined,
                  label: 'Pan',
                  shortcut: '2',
                  isActive: activeTool == ToolType.pan,
                  onTap: () => provider.handleToolChange(ToolType.pan),
                ),
                const VerticalDivider(width: 32, indent: 16, endIndent: 16),
                _ToolButton(
                  icon: Icons.crop_square,
                  label: 'Node',
                  shortcut: '3',
                  isActive: activeTool == ToolType.node,
                  onTap: () => provider.handleToolChange(ToolType.node),
                ),
                _ToolButton(
                  icon: Icons.grid_view,
                  label: 'Container',
                  shortcut: '4',
                  isActive: activeTool == ToolType.container,
                  onTap: () => provider.handleToolChange(ToolType.container),
                ),
                _ToolButton(
                  icon: Icons.table_chart_outlined,
                  label: 'Table',
                  shortcut: '5',
                  isActive: activeTool == ToolType.table,
                  onTap: () => provider.handleToolChange(ToolType.table),
                ),
                _ToolButton(
                  icon: Icons.arrow_right_alt_rounded,
                  label: 'Edge',
                  shortcut: '6',
                  isActive: activeTool == ToolType.edge,
                  onTap: () => provider.handleToolChange(ToolType.edge),
                ),
                const VerticalDivider(width: 32, indent: 16, endIndent: 16),
                _ToolButton(
                  icon: Symbols.graph_5,
                  label: 'Explorer',
                  shortcut: '7',
                  isActive: activeTool == ToolType.explorer,
                  onTap: () => provider.handleToolChange(ToolType.explorer),
                ),
              ],
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _ShareButton(provider: provider),
                const SizedBox(width: 8),
                _ExportImportMenu(provider: provider),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CollaboratorsList extends StatelessWidget {
  const _CollaboratorsList();

  @override
  Widget build(BuildContext context) {
    final users = context
        .select<GraphProvider, List<({String name, Color color})>>(
          (p) => [
            for (final u in p.remoteUsers.values)
              (name: u.name, color: u.color),
          ],
        );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _UserAvatar(
          name: CollaborationManager.myName,
          color: CollaborationManager.myColor,
          isMe: true,
        ),
        ...users.map(
          (u) => Padding(
            padding: const EdgeInsets.only(left: 4.0),
            child: _UserAvatar(name: u.name, color: u.color),
          ),
        ),
      ],
    );
  }
}

class _UserAvatar extends StatelessWidget {
  final String name;
  final Color color;
  final bool isMe;

  const _UserAvatar({
    required this.name,
    required this.color,
    this.isMe = false,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: isMe ? "$name (Tu)" : name,
      child: Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: color, width: 2),
        ),
        child: CircleAvatar(
          radius: 16,
          backgroundColor: color.withValues(alpha: 0.2),
          child: Text(
            name.isEmpty ? '?' : name.characters.first.toUpperCase(),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ),
      ),
    );
  }
}

class _ShareButton extends StatefulWidget {
  final GraphProvider provider;
  const _ShareButton({required this.provider});

  @override
  State<_ShareButton> createState() => _ShareButtonState();
}

class _ShareButtonState extends State<_ShareButton> {
  bool _isLoading = false;

  @override
  Widget build(BuildContext context) {
    return _isLoading
        ? const SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : FilledButton.icon(
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              setState(() => _isLoading = true);
              final id = await widget.provider.createShareLink();
              if (!mounted) return;
              setState(() => _isLoading = false);

              if (id == null) {
                messenger.showSnackBar(
                  const SnackBar(
                    content: Text('Impossibile condividere il grafo'),
                  ),
                );
                return;
              }
              final link = Uri.base.replace(queryParameters: {'v': id});
              await Clipboard.setData(
                ClipboardData(text: link.removeFragment().toString()),
              );
              messenger.showSnackBar(
                const SnackBar(content: Text('Link di condivisione copiato!')),
              );
            },
            style: FilledButton.styleFrom(
              backgroundColor: Colors.blue,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            ),
            icon: const Icon(Icons.share, size: 18),
            label: const Text('Condividi'),
          );
  }
}

class _ExportImportMenu extends StatelessWidget {
  final GraphProvider provider;

  const _ExportImportMenu({required this.provider});

  Future<void> _run(String value) async {
    if (value == 'export_yaml') {
      final yaml = YamlService.encodeGraph(provider.nodes, provider.edges);
      await FileExportService.saveStringFile(
        content: yaml,
        fileName: 'graph.yaml',
        extension: 'yaml',
      );
    } else if (value == 'import_yaml') {
      final yaml = await FileExportService.pickAndReadFile(
        allowedExtensions: ['yaml', 'yml'],
      );
      if (yaml != null) {
        final data = YamlService.decodeGraph(yaml);
        provider.loadFromGraphData(
          data['nodes'] as List<GraphNode>,
          data['edges'] as List<GraphEdge>,
        );
      }
    } else if (value == 'export_png') {
      final bytes = await PngExportService.captureAsPng(
        provider,
        pixelRatio: 2.0,
      );
      if (bytes != null) {
        await FileExportService.saveBytesFile(
          bytes: bytes,
          fileName: 'graph.png',
          extension: 'png',
        );
      }
    } else if (value == 'export_svg') {
      final svg = SvgExportService.exportAsSvg(provider);
      await FileExportService.saveStringFile(
        content: svg,
        fileName: 'graph.svg',
        extension: 'svg',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      icon: const Icon(Icons.import_export),
      tooltip: 'Export/Import',
      onSelected: (value) async {
        final messenger = ScaffoldMessenger.of(context);
        try {
          await _run(value);
        } catch (e) {
          debugPrint('Export/import failed: $e');
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                value == 'import_yaml'
                    ? 'The file is not a valid graph'
                    : 'Export failed',
              ),
            ),
          );
        }
      },
      itemBuilder: (context) => [
        const PopupMenuItem(
          value: 'export_yaml',
          child: ListTile(
            leading: Icon(Icons.save_alt),
            title: Text('Export YAML'),
            dense: true,
          ),
        ),
        const PopupMenuItem(
          value: 'import_yaml',
          child: ListTile(
            leading: Icon(Icons.upload_file),
            title: Text('Import YAML'),
            dense: true,
          ),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem(
          value: 'export_png',
          child: ListTile(
            leading: Icon(Icons.image_outlined),
            title: Text('Export PNG'),
            dense: true,
          ),
        ),
      ],
    );
  }
}

class _ToolButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final String shortcut;
  final bool isActive;
  final VoidCallback onTap;

  const _ToolButton({
    required this.icon,
    required this.label,
    required this.isActive,
    required this.onTap,
    required this.shortcut,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4.0),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(
            color: isActive ? Colors.blue.shade50 : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isActive ? Colors.blue.shade200 : Colors.transparent,
              width: 1.5,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                color: isActive
                    ? Colors.blue.shade700
                    : Colors.blueGrey.shade600,
                size: 24,
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
                  color: isActive
                      ? Colors.blue.shade700
                      : Colors.blueGrey.shade600,
                ),
              ),
              Text(
                shortcut,
                style: TextStyle(
                  fontSize: 8,
                  fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
                  color: isActive
                      ? Colors.blue.shade700
                      : Colors.blueGrey.shade600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
