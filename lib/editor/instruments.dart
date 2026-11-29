import 'dart:math' as math;

import 'package:flutter/painting.dart';

import '../model/elements.dart';
import '../model/paper.dart';

enum InstrumentType {
  ruler('Regla'),
  setSquare('Escuadra'),
  protractor('Transportador');

  const InstrumentType(this.label);
  final String label;
}

/// Instrumento virtual flotante en coordenadas de mundo. Se mueve y gira;
/// los trazos que empiezan junto a un borde recto se ajustan a ese borde.
class Instrument {
  Instrument(this.type, this.center, [this.angle = 0]);

  final InstrumentType type;
  Offset center;
  double angle;

  static const _rulerLen = 200 * mm, _rulerW = 22 * mm;
  static const _leg = 120 * mm;
  static const _radius = 65 * mm;

  /// Contorno en coordenadas locales (centro en el origen, sin girar).
  List<Offset> get _localOutline => switch (type) {
        InstrumentType.ruler => const [
            Offset(-_rulerLen / 2, -_rulerW / 2),
            Offset(_rulerLen / 2, -_rulerW / 2),
            Offset(_rulerLen / 2, _rulerW / 2),
            Offset(-_rulerLen / 2, _rulerW / 2),
          ],
        // Ángulo recto abajo a la izquierda; centro aproximado en el baricentro.
        InstrumentType.setSquare => const [
            Offset(-_leg / 3, _leg / 3),
            Offset(_leg * 2 / 3, _leg / 3),
            Offset(-_leg / 3, -_leg * 2 / 3),
          ],
        // Semicírculo: el centro geométrico es el centro del diámetro.
        InstrumentType.protractor => [
            for (var i = 0; i <= 90; i++) Offset.fromDirection(math.pi + i * math.pi / 90, _radius),
          ],
      };

  /// Bordes rectos que atraen el trazo (coordenadas locales).
  List<(Offset, Offset)> get _localEdges {
    final o = _localOutline;
    return switch (type) {
      InstrumentType.ruler => [(o[0], o[1]), (o[3], o[2])],
      InstrumentType.setSquare => [(o[0], o[1]), (o[1], o[2]), (o[2], o[0])],
      InstrumentType.protractor => [(const Offset(-_radius, 0), const Offset(_radius, 0))],
    };
  }

  Offset get _localHandle => switch (type) {
        InstrumentType.ruler => const Offset(_rulerLen / 2 - 8 * mm, 0),
        InstrumentType.setSquare => const Offset(_leg * 2 / 3 - 16 * mm, _leg / 3 - 6 * mm),
        InstrumentType.protractor => const Offset(0, -_radius + 9 * mm),
      };

  Offset toWorld(Offset local) =>
      center + Offset(local.dx * math.cos(angle) - local.dy * math.sin(angle), local.dx * math.sin(angle) + local.dy * math.cos(angle));

  Offset toLocal(Offset world) {
    final d = world - center;
    return Offset(d.dx * math.cos(-angle) - d.dy * math.sin(-angle), d.dx * math.sin(-angle) + d.dy * math.cos(-angle));
  }

  Path get outline => Path()..addPolygon([for (final p in _localOutline) toWorld(p)], true);

  Offset get handle => toWorld(_localHandle);

  bool contains(Offset world) => outline.contains(world);

  /// Borde recto más cercano a [p] si está a menos de [tolerance].
  (Offset, Offset)? edgeNear(Offset p, double tolerance) {
    (Offset, Offset)? best;
    var bestD = tolerance;
    for (final (a, b) in _localEdges) {
      final wa = toWorld(a), wb = toWorld(b);
      final d = distToSegment(p, wa, wb);
      if (d <= bestD) {
        bestD = d;
        best = (wa, wb);
      }
    }
    return best;
  }

  /// Proyección de [p] sobre el segmento [edge].
  static Offset project(Offset p, (Offset, Offset) edge) {
    final (a, b) = edge;
    final ab = b - a;
    final t = (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / ab.distanceSquared).clamp(0.0, 1.0);
    return a + ab * t;
  }

  /// Ángulo en grados (0–359) para mostrarlo.
  int get degrees => ((-angle * 180 / math.pi) % 360).round() % 360;

  /// [dark]: papel oscuro (pizarra), marcas claras para que se vean.
  void paint(Canvas canvas, double viewScale, {bool dark = false}) {
    final markColor = dark ? const Color(0xCCF5F5F5) : const Color(0xCC1F2328);
    final body = outline;
    canvas.drawPath(body, Paint()..color = const Color(0x1F2F6FEB));
    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2 / viewScale
        ..color = const Color(0xB32F6FEB),
    );
    final tick = Paint()
      ..strokeWidth = 0.8 / viewScale
      ..color = markColor;

    void label(String text, Offset localPos, double rotation) {
      final tp = TextPainter(
        text: TextSpan(text: text, style: TextStyle(fontFamily: 'Roboto', fontSize: 8, color: markColor)),
        textDirection: TextDirection.ltr,
      )..layout();
      canvas.save();
      final w = toWorld(localPos);
      canvas.translate(w.dx, w.dy);
      canvas.rotate(angle + rotation);
      tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
      canvas.restore();
    }

    switch (type) {
      case InstrumentType.ruler:
        // Milímetros en el borde superior, números cada centímetro.
        for (var i = 0; i <= 200; i++) {
          final x = -_rulerLen / 2 + i * mm;
          final len = i % 10 == 0 ? 4 * mm : (i % 5 == 0 ? 2.8 * mm : 1.6 * mm);
          canvas.drawLine(toWorld(Offset(x, -_rulerW / 2)), toWorld(Offset(x, -_rulerW / 2 + len)), tick);
          if (i % 10 == 0) label('${i ~/ 10}', Offset(x, -_rulerW / 2 + 6.5 * mm), 0);
        }
      case InstrumentType.setSquare:
        // Centímetros en los catetos.
        for (var i = 0; i <= 110; i += 1) {
          final len = i % 10 == 0 ? 3 * mm : 1.5 * mm;
          canvas.drawLine(toWorld(Offset(-_leg / 3 + i * mm, _leg / 3)), toWorld(Offset(-_leg / 3 + i * mm, _leg / 3 - len)), tick);
          canvas.drawLine(toWorld(Offset(-_leg / 3, _leg / 3 - i * mm)), toWorld(Offset(-_leg / 3 + len, _leg / 3 - i * mm)), tick);
        }
      case InstrumentType.protractor:
        for (var d = 0; d <= 180; d++) {
          final dir = math.pi + d * math.pi / 180;
          final len = d % 10 == 0 ? 6 * mm : (d % 5 == 0 ? 4 * mm : 2 * mm);
          canvas.drawLine(toWorld(Offset.fromDirection(dir, _radius)), toWorld(Offset.fromDirection(dir, _radius - len)), tick);
          if (d % 10 == 0) label('$d', Offset.fromDirection(dir, _radius - 9 * mm), dir + math.pi / 2);
        }
        canvas.drawCircle(center, 1.5 / viewScale + 1, tick);
        canvas.drawLine(toWorld(const Offset(0, -4 * mm)), center, tick);
    }

    // Manija de giro y ángulo actual.
    canvas.drawCircle(handle, 9 / viewScale, Paint()..color = const Color(0xFF2F6FEB));
    canvas.drawCircle(handle, 5 / viewScale, Paint()..color = const Color(0xFFFFFFFF));
    final tp = TextPainter(
      text: TextSpan(text: '$degrees°', style: TextStyle(fontFamily: 'Roboto', fontSize: 12 / viewScale, color: const Color(0xFF2F6FEB))),
      textDirection: TextDirection.ltr,
    )..layout();
    final at = toWorld(switch (type) {
      InstrumentType.ruler => const Offset(0, 4 * mm),
      InstrumentType.setSquare => Offset.zero,
      InstrumentType.protractor => const Offset(0, -_radius / 2.6),
    });
    tp.paint(canvas, at - Offset(tp.width / 2, tp.height / 2));
  }
}
