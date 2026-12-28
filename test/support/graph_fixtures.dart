import 'package:flutter/material.dart';
import 'package:in_graph/model/graph_models.dart';

GraphNode box(
  String id,
  double x,
  double y, {
  double w = 80,
  double h = 80,
  bool container = false,
  bool collapsed = false,
  String? parent,
}) => GraphNode(
  id: id,
  name: id,
  position: Offset(x, y),
  size: Size(w, h),
  isContainer: container,
  isCollapsed: collapsed,
  parentId: parent,
);

GraphEdge link(String source, String target) =>
    GraphEdge(id: 'edge-$source-$target', sourceId: source, targetId: target);
