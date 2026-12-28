import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:in_graph/provider/graph_provider.dart';
import 'package:in_graph/util/png_export_service.dart';

import 'support/graph_fixtures.dart';

void main() {
  Future<ui.Image> export(WidgetTester tester, GraphProvider provider) async {
    final image = await tester.runAsync(() async {
      final bytes = await PngExportService.captureAsPng(provider);
      final codec = await ui.instantiateImageCodec(bytes!);
      return (await codec.getNextFrame()).image;
    });
    return image!;
  }

  testWidgets('PNG export renders the graph at double resolution', (
    tester,
  ) async {
    final provider = GraphProvider()
      ..loadFromGraphData(
        [box('a', 0, 0), box('b', 300, 0)],
        [link('a', 'b')],
      );

    final image = await export(tester, provider);

    // Contenuto 380x120 (con il testo) più 60 di margine per lato, per 2
    expect((image.width, image.height), (1000, 480));
    provider.dispose();
  });

  testWidgets('PNG export of a huge graph is scaled down', (tester) async {
    final provider = GraphProvider()
      ..loadFromGraphData([box('a', 0, 0), box('b', 200000, 0)], []);

    final image = await export(tester, provider);

    expect(image.width, lessThanOrEqualTo(16000));
    provider.dispose();
  });
}
