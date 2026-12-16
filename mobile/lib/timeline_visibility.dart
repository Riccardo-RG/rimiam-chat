import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// A previous bottom bookmark places newer rows below the fold. Use spare
/// space above it only when the entire conversation fits. Requiring both
/// ends to be built avoids trusting the estimated extent of a long sliver.
void restoreConversationPosition(
  ScrollController scroll,
  Map<String, BuildContext> built,
  GlobalKey viewport, {
  required String? firstId,
  required String? lastId,
  required bool bottom,
  required int offset,
}) {
  if (!scroll.hasClients) return;
  final p = scroll.position;
  if (bottom && p.maxScrollExtent > 0 && built[lastId]?.mounted == true) {
    final first = visibleConversationRows(built, viewport).firstOrNull;
    if (first != null &&
        first.id == firstId &&
        first.y + p.pixels >= p.maxScrollExtent) {
      scroll.jumpTo(p.maxScrollExtent);
      return;
    }
  }
  scroll.jumpTo(
    (-offset).toDouble().clamp(p.minScrollExtent, p.maxScrollExtent),
  );
}

/// Slivers also build rows in an off-screen cache. Only count a row once
/// enough of its actual painted height is inside this particular viewport.
List<({String id, double y})> visibleConversationRows(
  Map<String, BuildContext> built,
  GlobalKey viewportKey,
) {
  final viewport = viewportKey.currentContext?.findRenderObject();
  if (viewport is! RenderBox || !viewport.attached || !viewport.hasSize)
    return [];
  final visible = <({String id, double y})>[];
  built.removeWhere((_, context) => !context.mounted);
  for (final entry in built.entries) {
    final row = entry.value.findRenderObject();
    if (row is! RenderBox || !row.attached || !row.hasSize) continue;
    final y = row.localToGlobal(Offset.zero, ancestor: viewport).dy;
    final overlap =
        math.min(viewport.size.height, y + row.size.height) - math.max(0.0, y);
    if (overlap > 0 && overlap >= math.min(row.size.height / 2, 32.0)) {
      visible.add((id: entry.key, y: y));
    }
  }
  return visible..sort((a, b) => a.y.compareTo(b.y));
}
