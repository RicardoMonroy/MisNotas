import 'dart:math' as math;
import 'dart:ui';

/// Todas las medidas del documento están en puntos PDF (1/72 pulgada).
const double mm = 72 / 25.4;

class PageFormat {
  const PageFormat(this.key, this.label, this.width, this.height);
  final String key;
  final String label;
  final double width;
  final double height;

  static const all = [
    PageFormat('a4', 'A4', 595.28, 841.89),
    PageFormat('letter', 'Carta', 612, 792),
    PageFormat('a5', 'A5', 419.53, 595.28),
    PageFormat('board', 'Pizarra 16:9', 960, 540),
  ];

  static PageFormat byKey(String key) =>
      all.firstWhere((f) => f.key == key, orElse: () => all.first);
}

enum PaperPattern {
  blank('Blanco'),
  lined('Rayado'),
  grid5('Cuadrícula 5 mm'),
  grid10('Cuadrícula 1 cm'),
  dots('Puntos'),
  millimeter('Milimétrico'),
  cartesian('Plano cartesiano'),
  isometric('Isométrico'),
  staff('Pentagrama');

  const PaperPattern(this.label);
  final String label;
}

class PaperStyle {
  const PaperStyle({
    this.format = 'a4',
    this.landscape = false,
    this.pattern = PaperPattern.grid5,
    this.dark = false,
    this.marginMm = 0,
  });

  final String format;
  final bool landscape;
  final PaperPattern pattern;
  final bool dark;
  final double marginMm;

  static const margins = [0.0, 15.0, 25.0];

  Size get size {
    final f = PageFormat.byKey(format);
    return landscape ? Size(f.height, f.width) : Size(f.width, f.height);
  }

  Color get background => dark ? const Color(0xFF1E2124) : const Color(0xFFFFFFFF);

  PaperStyle copyWith({
    String? format,
    bool? landscape,
    PaperPattern? pattern,
    bool? dark,
    double? marginMm,
  }) =>
      PaperStyle(
        format: format ?? this.format,
        landscape: landscape ?? this.landscape,
        pattern: pattern ?? this.pattern,
        dark: dark ?? this.dark,
        marginMm: marginMm ?? this.marginMm,
      );

  Map<String, dynamic> toJson() => {
        'format': format,
        'landscape': landscape,
        'pattern': pattern.name,
        'dark': dark,
        'margin': marginMm,
      };

  factory PaperStyle.fromJson(Map<String, dynamic> j) => PaperStyle(
        format: j['format'] as String? ?? 'a4',
        landscape: j['landscape'] as bool? ?? false,
        pattern: PaperPattern.values.asNameMap()[j['pattern']] ?? PaperPattern.grid5,
        dark: j['dark'] as bool? ?? false,
        marginMm: (j['margin'] as num?)?.toDouble() ?? 0,
      );
}

enum LineRole { minor, mid, major, axis, margin }

/// Color de cada tipo de línea según fondo claro u oscuro.
Color lineColor(LineRole role, bool dark) => switch ((role, dark)) {
      (LineRole.minor, false) => const Color(0x2E2F6FEB),
      (LineRole.minor, true) => const Color(0x26FFFFFF),
      (LineRole.mid, false) => const Color(0x4D2F6FEB),
      (LineRole.mid, true) => const Color(0x40FFFFFF),
      (LineRole.major, false) => const Color(0x802F6FEB),
      (LineRole.major, true) => const Color(0x66FFFFFF),
      (LineRole.axis, false) => const Color(0xCC1F2328),
      (LineRole.axis, true) => const Color(0xCCFFFFFF),
      (LineRole.margin, _) => const Color(0x99D1242F),
    };

double lineWidth(LineRole role) => switch (role) {
      LineRole.minor => 0.5,
      LineRole.mid => 0.6,
      LineRole.major => 0.8,
      LineRole.axis => 1.2,
      LineRole.margin => 0.8,
    };

/// Genera la geometría del papel dentro de [area]. Las líneas pueden salirse
/// de [area]: quien dibuja debe recortar a [area].
/// [origin] fija la alineación de la cuadrícula y el centro del plano cartesiano.
void paperGeometry(
  PaperPattern pattern,
  Rect area,
  Offset origin, {
  required void Function(Offset a, Offset b, LineRole role) line,
  required void Function(Offset c, double r) dot,
}) {
  void grid(double step, LineRole Function(int i) roleOf) {
    final i0 = ((area.left - origin.dx) / step).floor();
    final i1 = ((area.right - origin.dx) / step).ceil();
    for (var i = i0; i <= i1; i++) {
      final x = origin.dx + i * step;
      line(Offset(x, area.top), Offset(x, area.bottom), roleOf(i));
    }
    final j0 = ((area.top - origin.dy) / step).floor();
    final j1 = ((area.bottom - origin.dy) / step).ceil();
    for (var j = j0; j <= j1; j++) {
      final y = origin.dy + j * step;
      line(Offset(area.left, y), Offset(area.right, y), roleOf(j));
    }
  }

  switch (pattern) {
    case PaperPattern.blank:
      break;
    case PaperPattern.lined:
      const step = 8 * mm;
      final j0 = ((area.top - origin.dy) / step).ceil();
      for (var y = origin.dy + j0 * step; y <= area.bottom; y += step) {
        line(Offset(area.left, y), Offset(area.right, y), LineRole.mid);
      }
    case PaperPattern.grid5:
      grid(5 * mm, (_) => LineRole.minor);
    case PaperPattern.grid10:
      grid(10 * mm, (_) => LineRole.mid);
    case PaperPattern.millimeter:
      grid(1 * mm, (i) => i % 10 == 0 ? LineRole.major : i % 5 == 0 ? LineRole.mid : LineRole.minor);
    case PaperPattern.cartesian:
      grid(5 * mm, (_) => LineRole.minor);
      if (area.left <= origin.dx && origin.dx <= area.right) {
        line(Offset(origin.dx, area.top), Offset(origin.dx, area.bottom), LineRole.axis);
      }
      if (area.top <= origin.dy && origin.dy <= area.bottom) {
        line(Offset(area.left, origin.dy), Offset(area.right, origin.dy), LineRole.axis);
      }
    case PaperPattern.dots:
      const step = 5 * mm;
      final i0 = ((area.left - origin.dx) / step).ceil();
      final j0 = ((area.top - origin.dy) / step).ceil();
      for (var x = origin.dx + i0 * step; x <= area.right; x += step) {
        for (var y = origin.dy + j0 * step; y <= area.bottom; y += step) {
          dot(Offset(x, y), 0.9);
        }
      }
    case PaperPattern.isometric:
      // Rejilla de triángulos equiláteros: horizontales + rectas a ±60°.
      const side = 6 * mm;
      final h = side * math.sqrt(3) / 2;
      final j0 = ((area.top - origin.dy) / h).floor();
      final j1 = ((area.bottom - origin.dy) / h).ceil();
      for (var j = j0; j <= j1; j++) {
        final y = origin.dy + j * h;
        line(Offset(area.left, y), Offset(area.right, y), LineRole.minor);
      }
      final tan60 = math.sqrt(3);
      final dx = area.height / tan60;
      final i0 = ((area.left - dx - origin.dx) / side).floor();
      final i1 = ((area.right + dx - origin.dx) / side).ceil();
      for (var i = i0; i <= i1; i++) {
        // Recta que pasa por (x0, origin.dy) con pendiente ±60°.
        final x0 = origin.dx + i * side;
        final top = x0 + (area.top - origin.dy) / tan60;
        final bottom = x0 + (area.bottom - origin.dy) / tan60;
        line(Offset(top, area.top), Offset(bottom, area.bottom), LineRole.minor);
        final top2 = x0 - (area.top - origin.dy) / tan60;
        final bottom2 = x0 - (area.bottom - origin.dy) / tan60;
        line(Offset(top2, area.top), Offset(bottom2, area.bottom), LineRole.minor);
      }
    case PaperPattern.staff:
      const gap = 2 * mm, block = 4 * gap + 12 * mm;
      final k0 = ((area.top - origin.dy) / block).floor();
      for (var y0 = origin.dy + k0 * block; y0 <= area.bottom; y0 += block) {
        for (var l = 0; l < 5; l++) {
          final y = y0 + 10 * mm + l * gap;
          line(Offset(area.left, y), Offset(area.right, y), LineRole.mid);
        }
      }
  }
}

/// Área con patrón de una página (respeta márgenes) y su origen de alineación.
({Rect area, Offset origin}) pageInnerArea(PaperStyle s, [Size? pageSize]) {
  final size = pageSize ?? s.size;
  final m = s.marginMm * mm;
  final area = Rect.fromLTRB(m, m, size.width - m, size.height - m);
  final origin = switch (s.pattern) {
    PaperPattern.cartesian => Offset(
        area.left + ((area.width / 2) / (5 * mm)).round() * 5 * mm,
        area.top + ((area.height / 2) / (5 * mm)).round() * 5 * mm,
      ),
    _ => area.topLeft,
  };
  return (area: area, origin: origin);
}

/// Dibuja el papel de una página completa (fondo, patrón, línea de margen).
/// [background]: página de PDF ya rasterizada que sustituye al color de fondo.
void paintPagePaper(Canvas canvas, PaperStyle s, {Size? pageSize, Image? background}) {
  final size = pageSize ?? s.size;
  canvas.drawRect(Offset.zero & size, Paint()..color = s.background);
  if (background != null) {
    canvas.drawImageRect(
      background,
      Rect.fromLTWH(0, 0, background.width.toDouble(), background.height.toDouble()),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.medium,
    );
  }
  final (:area, :origin) = pageInnerArea(s, size);
  paintPattern(canvas, s.pattern, s.dark, area, origin);
  if (s.marginMm > 0 && s.pattern == PaperPattern.lined) {
    canvas.drawLine(
      Offset(area.left, 0),
      Offset(area.left, size.height),
      Paint()
        ..color = lineColor(LineRole.margin, s.dark)
        ..strokeWidth = lineWidth(LineRole.margin),
    );
  }
}

void paintPattern(Canvas canvas, PaperPattern pattern, bool dark, Rect area, Offset origin) {
  canvas.save();
  canvas.clipRect(area);
  final paint = Paint();
  paperGeometry(
    pattern,
    area,
    origin,
    line: (a, b, role) => canvas.drawLine(
      a,
      b,
      paint
        ..color = lineColor(role, dark)
        ..strokeWidth = lineWidth(role),
    ),
    dot: (c, r) => canvas.drawCircle(c, r, paint..color = lineColor(LineRole.major, dark)),
  );
  canvas.restore();
}
