import 'package:flutter/material.dart';
import 'package:in_graph/screen/EditorScreen.dart';
import 'package:in_graph/screen/AuthScreen.dart';
import 'package:in_graph/screen/DashboardScreen.dart';
import 'package:provider/provider.dart';
import 'provider/graph_provider.dart';
import 'service/supabase_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  await SupabaseService.initialize();

  runApp(
    ChangeNotifierProvider(
      create: (context) => GraphProvider(),
      child: const MainGraphApp(),
    ),
  );
}

class MainGraphApp extends StatefulWidget {
  const MainGraphApp({super.key});

  @override
  State<MainGraphApp> createState() => _MainGraphAppState();
}

class _MainGraphAppState extends State<MainGraphApp> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final provider = Provider.of<GraphProvider>(context, listen: false);
      provider.initializeUser();
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'In Graph Editor',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
        scaffoldBackgroundColor: const Color(0xFFFAFAFA),
        useMaterial3: true,
      ),
      onGenerateRoute: (settings) {
        final uri = Uri.parse(settings.name ?? '/');
        
        // Handle /graph/:id
        if (uri.pathSegments.length == 2 && uri.pathSegments.first == 'graph') {
          final id = uri.pathSegments[1];
          return MaterialPageRoute(
            settings: settings,
            builder: (context) {
              return Consumer<GraphProvider>(
                builder: (context, provider, _) {
                  if (provider.user == null) return const AuthScreen();
                  
                  return _GraphLoader(graphId: id);
                },
              );
            },
          );
        }

        // Default routes
        return MaterialPageRoute(
          settings: settings,
          builder: (context) {
            return Consumer<GraphProvider>(
              builder: (context, provider, _) {
                if (provider.user == null) {
                  return const AuthScreen();
                }
                return DashboardScreen();
              },
            );
          },
        );
      },
    );
  }
}

class _GraphLoader extends StatefulWidget {
  final String graphId;
  const _GraphLoader({required this.graphId});

  @override
  State<_GraphLoader> createState() => _GraphLoaderState();
}

class _GraphLoaderState extends State<_GraphLoader> {
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_GraphLoader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.graphId != widget.graphId) {
      _load();
    }
  }

  Future<void> _load() async {
    final provider = context.read<GraphProvider>();
    if (provider.currentGraphId != widget.graphId) {
      setState(() => _isLoading = true);
      await provider.loadGraph(widget.graphId);
    }
    if (mounted) {
      setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    return const EditorScreen();
  }
}
