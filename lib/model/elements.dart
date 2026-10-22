import 'dart:math' as math;
import 'dart:typed_data';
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

  /// [assets]: archivos binarios del cuaderno (imágenes) por id.
  static PageElement? fromJson(Map<String, dynamic> j, Map<String, Uint8List> assets) => switch (j['t']) {
        'shape' => ShapeElement.fromJson(j),
        'text' => TextElement.fromJson(j),
        'image' when assets.containsKey(j['id']) => ImageElement.fromJson(j, assets[j['id']]!),
        _ => null, // tipo desconocido (versión más nueva) o imagen perdida: se ignora
      };
}

/// Texto con fórmulas: lo que va entre `$…$` se compone como LaTeX.
/// [size] es el tamaño compuesto (lo actualiza el rasterizador; se guarda para
/// conocer los límites antes de componer).
class TextElement extends PageElement {
  TextElement({required this.pos, required this.text, required this.fontSize, required this.color, this.note = false, Size? size})
      : size = size ?? Size(math.max(fontSize, text.length * fontSize * 0.55), fontSize * 1.4);

  final Offset pos;
  final String text;
  final double fontSize;
  final Color color;

  /// Nota adhesiva: se compone sobre un recuadro amarillo.
  final bool note;
  Size size;

  /// Ancho máximo antes de partir líneas.
  static const maxWidth = 480.0;

  @override
  Rect get bounds => pos & size;

  @override
  bool hitTest(Offset p, double tolerance) => bounds.inflate(tolerance).contains(p);

  TextElement copyWith({String? text, double? fontSize, Color? color}) => TextElement(
        pos: pos,
        text: text ?? this.text,
        fontSize: fontSize ?? this.fontSize,
        color: color ?? this.color,
        note: note,
        size: text == null && fontSize == null ? size : null,
      );

  @override
  TextElement transformed({Offset delta = Offset.zero, double scale = 1, Offset anchor = Offset.zero, Color? color}) =>
      TextElement(
        pos: anchor + (pos - anchor) * scale + delta,
        text: text,
        fontSize: fontSize * scale,
        color: color ?? this.color,
        note: note,
        size: size * scale,
      );

  @override
  Map<String, dynamic> toJson() => {
        't': 'text',
        'x': pos.dx,
        'y': pos.dy,
        'text': text,
        'fs': fontSize,
        'c': color.toARGB32(),
        if (note) 'note': true,
        'w': size.width,
        'h': size.height,
      };

  factory TextElement.fromJson(Map<String, dynamic> j) => TextElement(
        pos: Offset((j['x'] as num).toDouble(), (j['y'] as num).toDouble()),
        text: j['text'] as String,
        fontSize: (j['fs'] as num).toDouble(),
        color: Color(j['c'] as int),
        note: j['note'] as bool? ?? false,
        size: j['w'] == null ? null : Size((j['w'] as num).toDouble(), (j['h'] as num).toDouble()),
      );
}

/// Imagen insertada. Los bytes se guardan aparte en el ZIP (assets/[id]).
class ImageElement extends PageElement {
  ImageElement({required this.id, required this.bytes, required this.rect});

  final String id;
  final Uint8List bytes;
  final Rect rect;

  static String newId() =>
      '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${math.Random().nextInt(1 << 30).toRadixString(36)}';

  @override
  Rect get bounds => rect;

  @override
  bool hitTest(Offset p, double tolerance) => rect.inflate(tolerance).contains(p);

  @override
  ImageElement transformed({Offset delta = Offset.zero, double scale = 1, Offset anchor = Offset.zero, Color? color}) =>
      ImageElement(
        id: id,
        bytes: bytes,
        rect: Rect.fromLTWH(
          anchor.dx + (rect.left - anchor.dx) * scale + delta.dx,
          anchor.dy + (rect.top - anchor.dy) * scale + delta.dy,
          rect.width * scale,
          rect.height * scale,
        ),
      );

  @override
  Map<String, dynamic> toJson() => {
        't': 'image',
        'id': id,
        'r': [rect.left, rect.top, rect.width, rect.height],
      };

  factory ImageElement.fromJson(Map<String, dynamic> j, Uint8List bytes) {
    final r = (j['r'] as List).cast<num>();
    return ImageElement(
      id: j['id'] as String,
      bytes: bytes,
      rect: Rect.fromLTWH(r[0].toDouble(), r[1].toDouble(), r[2].toDouble(), r[3].toDouble()),
    );
  }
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
