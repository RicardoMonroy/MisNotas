import 'dart:math' as math;
import 'dart:ui';

import 'paper.dart';

/// Objeto de página que no es tinta: figuras, textos, imágenes.
/// Inmutable: editar crea uno nuevo (igual que [Stroke]).
sealed class PageElement {
  const PageElement();

  Rect get bounds;
  bool hitTest(Offset p, double tolerance);
  PageElement transformed({Offset delta = Offset.zero, double scale = 1, Offset anchor = Offset.zero, Color? color});
  Map<String, dynamic> toJson();

  static PageElement? fromJson(Map<String, dynamic> j) => switch (j['t']) {
        'shape' => ShapeElement.fromJson(j),
        _ => null, // tipo desconocido (versión más nueva): se ignora
      };
}

enum ShapeType {
  line('Línea'),
  arrow('Flecha'),
  rect('Rectángulo'),
  ellipse('Elipse'),
  circle('Círculo'),
  triangle('Triángulo'),
  axes('Ejes');

  const ShapeType(this.label);
  final String label;
}

/// Puntos de control según el tipo:
/// line/arrow: extremos · rect/ellipse/axes: esquinas opuestas ·
/// circle: centro + punto del borde · triangle (o polígono reconocido): vértices.
class ShapeElement extends PageElement {
  const ShapeElement({required this.type, required this.pts, required this.color, required this.width});

  final ShapeType type;
  final List<Offset> pts;
  final Color color;
  final double width;

  factory ShapeElement.create(ShapeType type, Offset a, Offset b, Color color, double width) {
    final pts = switch (type) {
      ShapeType.triangle => [Offset(a.dx, b.dy), b, Offset((a.dx + b.dx) / 2, a.dy)],
      _ => [a, b],
    };
    return ShapeElement(type: type, pts: pts, color: color, width: width);
  }

  /// Igual que [create] pero arrastrando de nuevo el segundo punto.
  ShapeElement resizedFrom(Offset a, Offset b) => ShapeElement.create(type, a, b, color, width);

  ShapeElement withPoint(int i, Offset p) =>
      ShapeElement(type: type, pts: [...pts]..[i] = p, color: color, width: width);

  /// Geometría como polilíneas: la usan el dibujo, la exportación a PDF y el hitTest.
  List<List<Offset>> polylines() {
    switch (type) {
      case ShapeType.line:
        return [pts];
      case ShapeType.arrow:
        return [pts, _arrowHead(pts[0], pts[1])];
      case ShapeType.rect:
        final r = Rect.fromPoints(pts[0], pts[1]);
        return [
          [r.topLeft, r.topRight, r.bottomRight, r.bottomLeft, r.topLeft],
        ];
      case ShapeType.triangle:
        return [
          [...pts, pts.first],
        ];
      case ShapeType.ellipse:
        final r = Rect.fromPoints(pts[0], pts[1]);
        return [_ellipse(r.center, r.width / 2, r.height / 2)];
      case ShapeType.circle:
        final radius = (pts[1] - pts[0]).distance;
        return [_ellipse(pts[0], radius, radius)];
      case ShapeType.axes:
        final r = Rect.fromPoints(pts[0], pts[1]);
        final c = r.center;
        final lines = <List<Offset>>[
          [Offset(r.left, c.dy), Offset(r.right, c.dy)],
          [Offset(c.dx, r.bottom), Offset(c.dx, r.top)],
          _arrowHead(Offset(r.left, c.dy), Offset(r.right, c.dy)),
          _arrowHead(Offset(c.dx, r.bottom), Offset(c.dx, r.top)),
        ];
        // Marcas cada 5 mm desde el origen.
        const step = 5 * mm, t = 2.0;
        for (var x = c.dx + step; x < r.right - step; x += step) {
          lines.add([Offset(x, c.dy - t), Offset(x, c.dy + t)]);
        }
        for (var x = c.dx - step; x > r.left; x -= step) {
          lines.add([Offset(x, c.dy - t), Offset(x, c.dy + t)]);
        }
        for (var y = c.dy - step; y > r.top + step; y -= step) {
          lines.add([Offset(c.dx - t, y), Offset(c.dx + t, y)]);
        }
        for (var y = c.dy + step; y < r.bottom; y += step) {
          lines.add([Offset(c.dx - t, y), Offset(c.dx + t, y)]);
        }
        return lines;
    }
  }

  List<Offset> _arrowHead(Offset from, Offset to) {
    final d = to - from;
    if (d.distance == 0) return [to];
    final len = math.max(8.0, width * 4);
    final angle = d.direction;
    Offset wing(double a) => to - Offset.fromDirection(angle + a, len);
    return [wing(0.45), to, wing(-0.45)];
  }

  static List<Offset> _ellipse(Offset c, double rx, double ry) => [
        for (var i = 0; i <= 72; i++)
          c + Offset(rx * math.cos(i * math.pi / 36), ry * math.sin(i * math.pi / 36)),
      ];

  Path path() {
    final p = Path();
    for (final line in polylines()) {
      p.addPolygon(line, false);
    }
    return p;
  }

  @override
  Rect get bounds {
    Rect? r;
    for (final line in polylines()) {
      for (final pt in line) {
        final b = Rect.fromLTWH(pt.dx, pt.dy, 0, 0);
        r = r == null ? b : r.expandToInclude(b);
      }
    }
    return (r ?? Rect.zero).inflate(width / 2);
  }

  @override
  bool hitTest(Offset p, double tolerance) {
    final tol = tolerance + width / 2;
    if (!bounds.inflate(tol).contains(p)) return false;
    for (final line in polylines()) {
      for (var i = 1; i < line.length; i++) {
        if (distToSegment(p, line[i - 1], line[i]) <= tol) return true;
      }
    }
    return false;
  }

  @override
  ShapeElement transformed({Offset delta = Offset.zero, double scale = 1, Offset anchor = Offset.zero, Color? color}) =>
      ShapeElement(
        type: type,
        pts: [for (final p in pts) anchor + (p - anchor) * scale + delta],
        color: color ?? this.color,
        width: width * scale,
      );

  @override
  Map<String, dynamic> toJson() => {
        't': 'shape',
        'type': type.name,
        'pts': [for (final p in pts) ...[p.dx, p.dy]],
        'c': color.toARGB32(),
        'w': width,
      };

  factory ShapeElement.fromJson(Map<String, dynamic> j) {
    final raw = (j['pts'] as List).cast<num>();
    return ShapeElement(
      type: ShapeType.values.asNameMap()[j['type']] ?? ShapeType.line,
      pts: [for (var i = 0; i + 1 < raw.length; i += 2) Offset(raw[i].toDouble(), raw[i + 1].toDouble())],
      color: Color(j['c'] as int),
      width: (j['w'] as num).toDouble(),
    );
  }
}

double distToSegment(Offset p, Offset a, Offset b) {
  final ab = b - a;
  final len2 = ab.distanceSquared;
  if (len2 == 0) return (p - a).distance;
  final t = (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / len2).clamp(0.0, 1.0);
  return (p - (a + ab * t)).distance;
}
