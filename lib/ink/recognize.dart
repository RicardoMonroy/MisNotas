import 'dart:math' as math;
import 'dart:ui';

import '../model/elements.dart';

/// Convierte un trazo a mano en una figura limpia, o null si no se parece a nada.
/// Reconoce: línea, círculo, elipse, rectángulo, triángulo.
ShapeElement? recognizeShape(List<Offset> pts, Color color, double width) {
  if (pts.length < 4) return null;
  var bounds = Rect.fromPoints(pts.first, pts.first);
  for (final p in pts) {
    bounds = bounds.expandToInclude(Rect.fromPoints(p, p));
  }
  final diag = math.max(bounds.size.longestSide, 1.0);
  if (diag < 12) return null;

  // Línea: todos los puntos cerca del segmento extremo-extremo.
  final first = pts.first, last = pts.last;
  final span = (last - first).distance;
  if (span > diag * 0.7) {
    final maxDev = pts.map((p) => distToSegment(p, first, last)).reduce(math.max);
    if (maxDev < span * 0.08) {
      return ShapeElement(type: ShapeType.line, pts: [first, last], color: color, width: width);
    }
  }

  // Figuras cerradas: el final vuelve cerca del inicio.
  if (span > diag * 0.3) return null;

  final corners = _simplifyClosed(pts, diag * 0.08);
  if (corners.length == 3) {
    return ShapeElement(type: ShapeType.triangle, pts: corners, color: color, width: width);
  }
  if (corners.length == 4 && _isAxisAlignedRect(corners, bounds)) {
    return ShapeElement(type: ShapeType.rect, pts: [bounds.topLeft, bounds.bottomRight], color: color, width: width);
  }

  // Elipse/círculo: distancia normalizada al centro aproximadamente constante.
  final c = bounds.center;
  final rx = bounds.width / 2, ry = bounds.height / 2;
  if (rx < 1 || ry < 1) return null;
  final devs = pts.map((p) {
    final d = math.sqrt(math.pow((p.dx - c.dx) / rx, 2) + math.pow((p.dy - c.dy) / ry, 2));
    return (d - 1).abs();
  });
  if (devs.reduce((a, b) => a + b) / pts.length > 0.18) return null;
  if ((rx - ry).abs() / math.max(rx, ry) < 0.15) {
    final r = (rx + ry) / 2;
    return ShapeElement(type: ShapeType.circle, pts: [c, c + Offset(r, 0)], color: color, width: width);
  }
  return ShapeElement(type: ShapeType.ellipse, pts: [bounds.topLeft, bounds.bottomRight], color: color, width: width);
}

bool _isAxisAlignedRect(List<Offset> corners, Rect bounds) {
  final tol = bounds.size.longestSide * 0.2;
  final targets = [bounds.topLeft, bounds.topRight, bounds.bottomRight, bounds.bottomLeft];
  return targets.every((t) => corners.any((c) => (c - t).distance < tol));
}

/// Ramer–Douglas–Peucker sobre un contorno cerrado → vértices.
List<Offset> _simplifyClosed(List<Offset> pts, double eps) {
  // Partir el contorno por el punto más lejano al inicio para que el
  // inicio/fin (casi coincidentes) no cuenten como vértice extra.
  var far = 0;
  for (var i = 1; i < pts.length; i++) {
    if ((pts[i] - pts.first).distance > (pts[far] - pts.first).distance) far = i;
  }
  final a = _rdp(pts.sublist(0, far + 1), eps);
  final b = _rdp([...pts.sublist(far), pts.first], eps);
  final out = [...a, ...b.sublist(1, b.length - 1)];
  // Fusionar vértices muy próximos.
  final merged = <Offset>[];
  for (final p in out) {
    if (merged.isEmpty || (p - merged.last).distance > eps * 1.5) merged.add(p);
  }
  if (merged.length > 2 && (merged.first - merged.last).distance <= eps * 1.5) merged.removeLast();
  return merged;
}

List<Offset> _rdp(List<Offset> pts, double eps) {
  if (pts.length < 3) return pts;
  var idx = 0;
  var maxD = 0.0;
  for (var i = 1; i < pts.length - 1; i++) {
    final d = distToSegment(pts[i], pts.first, pts.last);
    if (d > maxD) {
      maxD = d;
      idx = i;
    }
  }
  if (maxD <= eps) return [pts.first, pts.last];
  final left = _rdp(pts.sublist(0, idx + 1), eps);
  final right = _rdp(pts.sublist(idx), eps);
  return [...left.sublist(0, left.length - 1), ...right];
}
