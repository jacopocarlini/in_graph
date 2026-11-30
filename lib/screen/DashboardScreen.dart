import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../provider/graph_provider.dart';
import '../service/supabase_service.dart';
import '../widget/UserAvatar.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<GraphProvider>();
    final diagrams = provider.userDiagrams;

    return Scaffold(
      appBar: AppBar(
        title: const Text('My Diagrams'),
        actions: [
          if (!provider.isPro)
            TextButton.icon(
              onPressed: () {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Payment not yet implemented')),
                );
              },
              icon: const Icon(Icons.star, color: Colors.orange),
              label: const Text('Upgrade PRO', style: TextStyle(color: Colors.orange)),
            ),
          const SizedBox(width: 8),
          PopupMenuButton<String>(
            onSelected: (value) {
              if (value == 'logout') {
                provider.logout();
              } else if (value == 'settings') {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Account settings not yet implemented')),
                );
              }
            },
            icon: UserAvatar(
              name: CollaborationManager.myName,
              color: CollaborationManager.myColor,
              isMe: true,
            ),
            itemBuilder: (context) => [
              PopupMenuItem(
                enabled: false,
                child: Text(
                  provider.isPro ? 'Profile: PRO' : 'Profile: FREE',
                  style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.black),
                ),
              ),
              const PopupMenuDivider(),
              const PopupMenuItem(
                value: 'settings',
                child: ListTile(
                  leading: Icon(Icons.settings),
                  title: Text('Account Settings'),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                ),
              ),
              const PopupMenuItem(
                value: 'logout',
                child: ListTile(
                  leading: Icon(Icons.logout),
                  title: Text('Logout'),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                ),
              ),
            ],
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: Column(
        children: [
          if (!provider.isPro)
            Container(
              width: double.infinity,
              color: Colors.blue.shade50,
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  const Icon(Icons.info_outline, color: Colors.blue),
                  const SizedBox(width: 16),
                  const Expanded(
                    child: Text('Free users can create only 1 diagram. Upgrade to PRO for unlimited cloud storage!'),
                  ),
                ],
              ),
            ),
          Expanded(
            child: provider.isLoadingDiagrams
                ? const Center(child: CircularProgressIndicator())
                : diagrams.isEmpty
                    ? const Center(child: Text('No saved diagrams.'))
                    : ListView.builder(
                    itemCount: diagrams.length,
                    itemBuilder: (context, index) {
                      final diag = diagrams[index];
                      return ListTile(
                        leading: const Icon(Icons.account_tree),
                        title: Text('Diagram ${diag['id']}'),
                        subtitle: Text('Last updated: ${diag['updated_at']}'),
                        onTap: () async {
                          provider.loadGraph(diag['id']);
                          await Navigator.pushNamed(context, '/graph/${diag['id']}');
                          provider.fetchUserDiagrams();
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          if (provider.canCreateMoreDiagrams) {
            try {
              await provider.createNewDiagram();
              if (context.mounted) {
                await Navigator.pushNamed(context, '/graph/${provider.currentGraphId}');
                provider.fetchUserDiagrams();
              }
            } catch (e) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Error: ${e.toString()}'),
                    backgroundColor: Colors.redAccent,
                  ),
                );
              }
            }
          } else {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Free plan limit reached (1 diagram). Upgrade to PRO to create more.'),
                backgroundColor: Colors.redAccent,
              ),
            );
          }
        },
        label: const Text('New Diagram'),
        icon: const Icon(Icons.add),
      ),
    );
  }
}
