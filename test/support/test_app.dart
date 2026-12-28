import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_graph/main.dart';
import 'package:in_graph/provider/graph_provider.dart';
import 'package:provider/provider.dart';

/// L'app completa, con lo stesso provider che crea main().
Widget testApp([GraphProvider? provider]) => ChangeNotifierProvider(
  key: UniqueKey(),
  create: (_) => provider ?? GraphProvider(),
  child: const MainGraphApp(),
);

void useScreen(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}
