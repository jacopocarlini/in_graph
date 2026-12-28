import 'package:flutter/material.dart';
import 'package:in_graph/screen/EditorScreen.dart';
import 'package:provider/provider.dart';
import 'provider/graph_provider.dart';
import 'service/supabase_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Senza collaborazione l'editor resta comunque utilizzabile
  try {
    await SupabaseService.initialize();
  } catch (e) {
    debugPrint('Error initializing Supabase: $e');
  }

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
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();

  @override
  void initState() {
    super.initState();
    // Gestione caricamento grafo da URL
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final graphId = Uri.base.queryParameters['v'];
      if (graphId == null) return;
      final loaded = await context.read<GraphProvider>().loadGraph(graphId);
      if (!loaded) {
        _messengerKey.currentState?.showSnackBar(
          const SnackBar(content: Text('Unable to load the shared graph')),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      scaffoldMessengerKey: _messengerKey,
      title: 'In Graph Editor',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
        scaffoldBackgroundColor: const Color(0xFFFAFAFA),
        useMaterial3: true,
      ),
      home: const EditorScreen(),
    );
  }
}
