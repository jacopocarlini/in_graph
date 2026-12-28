import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:in_graph/util/edge_routing_service.dart';

void main() {
  const source = Rect.fromLTWH(0, 0, 100, 100);
  const target = Rect.fromLTWH(300, 200, 100, 100);
  const obstacle = Rect.fromLTWH(130, 30, 140, 240);

  test('uses the fast route by default', () {
    expect(EdgeRoutingService.heavyCalculationEnabled, isFalse);
    expect(
      EdgeRoutingService.calculateOrthogonalPoints(
        source,
        target,
        obstacles: [obstacle],
      ),
      const [Offset(50, 50), Offset(50, 250), Offset(350, 250)],
    );
  }, skip: EdgeRoutingService.heavyCalculationEnabled);

  test('uses obstacle-aware routing when enabled', () {
    final points = EdgeRoutingService.calculateOrthogonalPoints(
      source,
      target,
      obstacles: [obstacle],
    );

    expect(points.length, greaterThan(3));
  }, skip: !EdgeRoutingService.heavyCalculationEnabled);
}
